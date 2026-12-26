// hsh -- pre-SwitchRoot helper.
//
// Problem: AOSP SwitchRoot() does  mount --move /system /  +  chroot(".")
// and a chroot only changes init's own fs->root.  Processes forked by our
// harness keep their old root (the initramfs rootfs, wiped by FreeRamdisk),
// so they never see /system/bin/sh.  Verified in fs13 (polling watcher: 0 hits).
//
// Fix: keep a dirfd to the procfs we mounted (the fd survives our own
// `umount -l /proc`, and init's own /proc mount does not disturb it), then
// openat(pf, "1/root") -- /proc/1/root is a magic link that resolves to
// init's CURRENT root -- fchdir+chroot into it.
//
// Right after SwitchRoot the Android dynamic linker is not usable yet
// (it lives behind /apex/com.android.runtime, mounted by apexd-bootstrap).
// So:  (1) try to set vendor.all.modules.ready=1 over the property socket,
//      (2) probe exec /system/bin/sh until it works,
//      (3) fall back to a busybox copied into the new root's /dev (tmpfs).
// Then serve a shell on TCP 2340 (as UID 0, permissive SELinux).
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/un.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static void klog(const char *fmt, ...) {
    char buf[512];
    int n = snprintf(buf, sizeof(buf), "<6>[BRINGUP] hsh: ");
    va_list ap;
    va_start(ap, fmt);
    n += vsnprintf(buf + n, sizeof(buf) - n, fmt, ap);
    va_end(ap);
    if (n > (int)sizeof(buf) - 2) n = (int)sizeof(buf) - 2;
    buf[n++] = '\n';
    int f = open("/dev/kmsg", O_WRONLY);
    if (f >= 0) { ssize_t r = write(f, buf, n); (void)r; close(f); }
}

static void msleep(int ms) {
    struct timespec ts = { ms / 1000, (long)(ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
}

/* Persistent logger for WiFi postboot experiments: survives a later hard hang
 * + reboot back to stock because it lives on /data/local/tmp. */
static void wlog(const char *fmt, ...) {
    char msg[448];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof(msg), fmt, ap);
    va_end(ap);
    klog("wifi-post: %s", msg);
    int fd = open("/data/local/tmp/wifi-post.log", O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        char line[512];
        int n = snprintf(line, sizeof(line), "[%ld] %s\n", (long)time(NULL), msg);
        if (n > (int)sizeof(line)) n = (int)sizeof(line);
        (void)write(fd, line, (size_t)n);
        fsync(fd);
        close(fd);
    }
}

static void run_prog_av(char *const av[]) {
    pid_t p = fork();
    if (p == 0) {
        static char *const env[] = {
            "PATH=/system/bin:/system/xbin:/system_ext/bin:/vendor/bin:/vendor/xbin:/product/bin:/odm/bin:/apex/com.android.runtime/bin",
            "HOME=/data/local/tmp",
            "ANDROID_ROOT=/system",
            "ANDROID_DATA=/data",
            "ANDROID_ART_ROOT=/apex/com.android.art",
            "ANDROID_I18N_ROOT=/apex/com.android.i18n",
            "ANDROID_TZDATA_ROOT=/apex/com.android.tzdata",
            "ANDROID_RUNTIME_ROOT=/apex/com.android.runtime",
            NULL
        };
        execve(av[0], av, env);
        _exit(127);
    }
    if (p < 0) { wlog("fork for %s failed: %s", av[0], strerror(errno)); return; }
    int st = 0;
    while (waitpid(p, &st, 0) < 0 && errno == EINTR) {}
    wlog("exec %s status=0x%x", av[0], st);
}

static void dump_kmsg_snapshot(const char *path) {
    int kfd = open("/dev/kmsg", O_RDONLY | O_NONBLOCK);
    if (kfd < 0) return;
    char *buf = malloc(4 * 1024 * 1024);
    if (!buf) { close(kfd); return; }
    size_t total = 0, cap = 4 * 1024 * 1024;
    for (;;) {
        ssize_t r = read(kfd, buf + total, 8192);
        if (r <= 0) break;
        if (total + 8192 >= cap) break;
        total += (size_t)r;
        /* /dev/kmsg returns one record per read(); keep reading until EAGAIN,
         * but cap buffer and compact by moving tail down periodically. */
        if (total > cap / 2) {
            /* keep latter half of records (recent entries are most relevant) */
            size_t half = total / 2;
            char *nl = memchr(buf + half, '\n', total - half);
            size_t off = nl ? (size_t)(nl - buf) + 1 : half;
            memmove(buf, buf + off, total - off);
            total -= off;
        }
    }
    close(kfd);
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        (void)write(fd, buf, total);
        fsync(fd);
        close(fd);
    }
    free(buf);
}

static char *const SH_ENV[] = {
    "PATH=/system/bin:/system/xbin:/system_ext/bin:/vendor/bin:/vendor/xbin:/product/bin:/odm/bin:/apex/com.android.runtime/bin",
    "HOME=/data/local/tmp",
    "TERM=dumb",
    "ANDROID_ROOT=/system",
    "ANDROID_DATA=/data",
    NULL,
};

static void dump_interp(const char *path) {
    int f = open(path, O_RDONLY);
    if (f < 0) { klog("interp open %s: %s", path, strerror(errno)); return; }
    unsigned char hdr[64];
    if (pread(f, hdr, sizeof(hdr), 0) != (ssize_t)sizeof(hdr)) { close(f); klog("interp short read"); return; }
    unsigned long long phoff = 0; unsigned short phentsize = 0, phnum = 0;
    memcpy(&phoff, hdr + 32, 8);
    memcpy(&phentsize, hdr + 54, 2);
    memcpy(&phnum, hdr + 56, 2);
    char buf[256] = "?";
    for (int i = 0; i < phnum && i < 32; i++) {
        unsigned char ph[64];
        if (phentsize > sizeof(ph)) break;
        if (pread(f, ph, phentsize, (off_t)(phoff + (unsigned long long)i * phentsize)) != (ssize_t)phentsize) break;
        unsigned int type = 0; memcpy(&type, ph, 4);
        if (type == 3) {
            unsigned long long off = 0, sz = 0;
            memcpy(&off, ph + 8, 8); memcpy(&sz, ph + 32, 8);
            if (sz > 0 && sz < sizeof(buf)) {
                ssize_t r = pread(f, buf, sz, (off_t)off);
                if (r > 0) buf[r < (ssize_t)sizeof(buf) ? r : (ssize_t)sizeof(buf) - 1] = 0;
            }
            break;
        }
    }
    close(f);
    klog("interp(%s) = %s access=%d", path, buf, access(buf, X_OK));
}

static void dump_dir(const char *path, int max) {
    DIR *d = opendir(path);
    if (!d) { klog("dir %s: %s", path, strerror(errno)); return; }
    char line[420]; int n = snprintf(line, sizeof(line), "dir %s:", path);
    struct dirent *e; int i = 0;
    while ((e = readdir(d)) && i < max) {
        n += snprintf(line + n, sizeof(line) - n, " %s", e->d_name);
        if (n > (int)sizeof(line) - 64) break;
        i++;
    }
    closedir(d);
    klog("%s", line);
}

struct prop_msg { unsigned cmd; char name[32]; char value[92]; };

static int try_setprop(const char *name, const char *value) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    snprintf(sa.sun_path, sizeof(sa.sun_path), "/dev/socket/property_service");
    if (connect(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        int e = errno;
        close(fd);
        return -e;
    }
    struct prop_msg m;
    memset(&m, 0, sizeof(m));
    m.cmd = 1;  // PROP_MSG_SETPROP
    snprintf(m.name, sizeof(m.name), "%s", name);
    snprintf(m.value, sizeof(m.value), "%s", value);
    ssize_t w = write(fd, &m, sizeof(m));
    unsigned resp = 0xffffffff;
    ssize_t r = read(fd, &resp, sizeof(resp));
    close(fd);
    if (w != (ssize_t)sizeof(m)) return -1000;
    if (r <= 0) return -2000;
    return (int)resp;
}

static int copy_fd_to_file(int srcfd, const char *dst) {
    lseek(srcfd, 0, SEEK_SET);
    int o = open(dst, O_WRONLY | O_CREAT | O_TRUNC, 0755);
    if (o < 0) return -errno;
    char buf[65536];
    ssize_t r;
    while ((r = read(srcfd, buf, sizeof(buf))) > 0) {
        ssize_t off = 0;
        while (off < r) {
            ssize_t w = write(o, buf + off, r - off);
            if (w <= 0) { int e = errno; close(o); return -e; }
            off += w;
        }
    }
    close(o);
    chmod(dst, 0755);
    return (int)r;
}


// ---------------------------------------------------------------------------
// Protect /data (235 GB, irreplaceable): strip the "formattable" fs_mgr flag
// from the *second stage* fstabs (reboot/SwitchRoot makes init read
// /vendor/etc/fstab.qcom from the stock erofs; our hardened ramdisk fstab no
// longer covers that), and shadow the mkfs.* binaries with a script that
// refuses and logs.  Belt and braces: even if some path still wants to mkfs,
// it cannot.
// ---------------------------------------------------------------------------
static size_t strip_formattable(char *buf, size_t len) {
    static const char TOK[] = "formattable";
    const size_t TL = sizeof(TOK) - 1;
    size_t out = 0, i = 0;
    while (i < len) {
        if (i + TL <= len && memcmp(buf + i, TOK, TL) == 0) {
            // check the token boundaries: must be start-of-field (after space/start)
            // or a comma in the options list
            char prev = (i == 0) ? ' ' : buf[i - 1];
            char next = (i + TL < len) ? buf[i + TL] : '\n';
            if ((prev == ' ' || prev == '\t' || prev == '\n' || prev == ',') &&
                (next == ' ' || next == '\t' || next == '\n' || next == ',')) {
                if (next == ',') {
                    i++;  // drop the token plus its trailing comma ("a,formattable,b" -> "a,b")
                } else if (prev == ',') {
                    if (out > 0 && buf[out - 1] == ',') out--;  // "a,formattable" -> "a"
                }
                i += TL;
                continue;
            }
        }
        buf[out++] = buf[i++];
    }
    return out;
}

static int harden_fstab(const char *path) {
    int f = open(path, O_RDONLY);
    if (f < 0) return -errno;
    char *buf = malloc(1 << 20);
    if (!buf) { close(f); return -ENOMEM; }
    ssize_t n = read(f, buf, (1 << 20) - 1);
    close(f);
    if (n <= 0) { free(buf); return -EIO; }
    buf[n] = 0;
    if (!memmem(buf, n, "formattable", 11)) { free(buf); return 1; }  // nothing to do
    size_t m = strip_formattable(buf, (size_t)n);
    const char *tmp = "/dev/.fstab.hardened";
    unlink(tmp);
    int o = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (o < 0) { free(buf); return -errno; }
    ssize_t w = write(o, buf, m);
    close(o);
    free(buf);
    if (w != (ssize_t)m) return -EIO;
    if (mount(tmp, path, NULL, MS_BIND, NULL) != 0) return -errno;
    return 0;
}

static void neuter_mkfs(void) {
    static const char *paths[] = {
        "/system/bin/mkfs.f2fs", "/system/bin/make_f2fs", "/system/bin/sload_f2fs",
        "/system/bin/mkfs.ext4", "/system/bin/mke2fs", "/system/bin/mkfs.vfat",
        "/system/bin/mkfs.exfat", "/system/bin/mkfs.ntfs", "/system/bin/mkfs.f2fs_static",
        NULL
    };
    const char *script = "#!/system/bin/sh\necho \"<6>[BRINGUP] hsh: BLOCKED mkfs call $0 $*\" > /dev/kmsg\nexit 1\n";
    const char *tmp = "/dev/.mkfs.blocked";
    int o = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0755);
    if (o < 0) { klog("neuter_mkfs: tmp open: %s", strerror(errno)); return; }
    if (write(o, script, strlen(script)) < 0) { /* ignore */ }
    close(o);
    chmod(tmp, 0755);
    for (int i = 0; paths[i]; i++) {
        struct stat st;
        if (stat(paths[i], &st) != 0) continue;
        if (mount(tmp, paths[i], NULL, MS_BIND, NULL) != 0)
            klog("neuter %s failed: %s", paths[i], strerror(errno));
        else
            klog("neuter %s OK", paths[i]);
    }
}

static int probe_exec(const char *path, char *const argv[]) {
    pid_t p = fork();
    if (p == 0) {
        execve(path, argv, SH_ENV);
        _exit(111);
    }
    int st = 0;
    waitpid(p, &st, 0);
    return (WIFEXITED(st) && WEXITSTATUS(st) == 0) ? 0 : -1;
}

// ---------------------------------------------------------------------------
// T1: auto-load the Route-A desktop modules (display + AudioReach IPC).
//
// The harness /init used to fork a background loader before exec /init.stock;
// that never worked: the forked child keeps the initramfs fs->root (SwitchRoot
// only moves init's own root), so /vendor/firmware_mnt was never visible, and
// FreeRamdisk() wipes the initramfs (/dev/.mods included) anyway.  Here we are
// already chroot()'ed into init's real root, so we just wait for the firmware
// partition (init mounts it ~4.9 s in) and finit_module() the modules straight
// from the fds opened at startup (before FreeRamdisk unlinks them).
// Order = modprobe dependency order (depends= from modinfo).
// ---------------------------------------------------------------------------
struct mod_ent { const char *file; const char *params; };
static const struct mod_ent MODS[] = {
    /* P1-14: msm_drm/mbhc_dlkm/machine_dlkm now reference the fsa4480
     * vendor API exports, so load ucsi_glink -> fsa4480 before them. */
    { "ucsi_glink.ko", "" },
    { "fsa4480.ko", "" },
    /* display: drm_display_helper -> msm_drm */
    { "drm_display_helper.ko", "" },
    { "msm_drm.ko", "dsi_display0=qcom,mdss_dsi_m81_42_02_0b_dualdsi_dsc_lcd_video:" },
    /* T7 vendor AudioReach stack (HyperOS PAL/AGM).  Order is the module
     * dependency order from modinfo plus the one DT-driven constraint that
     * is not visible there: pinctrl_lpi_dlkm calls msm_common_vote_against_sleep
     * from machine_dlkm, so machine_dlkm must be loaded before it. */
    { "snd_event_dlkm.ko", "" },
    { "q6_pdr_dlkm.ko", "" },
    { "q6_notifier_dlkm.ko", "" },
    { "audpkt_ion_dlkm.ko", "" },
    { "gpr_dlkm.ko", "" },
    { "spf_core_dlkm.ko", "" },
    { "audio_pkt_dlkm.ko", "" },
    { "q6_dlkm.ko", "" },
    { "audio_prm_dlkm.ko", "" },
    { "swr_dlkm.ko", "" },
    { "swr_ctrl_dlkm.ko", "" },
    { "wcd_core_dlkm.ko", "" },
    { "mbhc_dlkm.ko", "" },
    { "wcd9xxx_dlkm.ko", "" },
    { "stub_dlkm.ko", "" },
    { "wcd937x_dlkm.ko", "" },
    { "wcd938x_dlkm.ko", "" },
    { "wcd938x_slave_dlkm.ko", "" },
    { "wsa883x_dlkm.ko", "" },
    { "lpass_cdc_dlkm.ko", "" },
    { "lpass_cdc_rx_macro_dlkm.ko", "" },
    { "lpass_cdc_tx_macro_dlkm.ko", "" },
    { "lpass_cdc_va_macro_dlkm.ko", "" },
    { "lpass_cdc_wsa_macro_dlkm.ko", "" },
    { "lpass_cdc_wsa2_macro_dlkm.ko", "" },
    { "cs35l41_dlkm.ko", "" },
    { "machine_dlkm.ko", "" },
    { "pinctrl_lpi_dlkm.ko", "" },
    /* USB-C: UCSI over pmic-glink (typec port0: role/orientation) and the
     * FSA4480 SBU/AUX mux on i2c5.  pmic_glink_altmode (built-in) waits for
     * both a mode-switch and an orientation-switch on the connector's SBU
     * endpoint, so without these two it stays in deferred probe forever. */
    /* WLAN: vendor pci-msm RC0 -> MHI -> cnss2 (platform half of
     * qca_cld3_qca6490; the host driver itself is not loaded yet).  Order =
     * modinfo depends: pci-msm-drv -> mhi -> cnss2, the cnss_* helpers
     * before cnss2. */
    { "crc8.ko", "" },
    { "pci-msm-drv.ko", "" },
    { "mhi.ko", "" },
    { "qrtr-mhi.ko", "" },
    { "qcom_ramdump.ko", "" },
    /* M3.x-6 fastrpc/adsprpc: vendor drivers/char/adsprpc.c stack */
    { "frpc-adsprpc.ko", "" },
    { "sensors_ssc.ko", "" },
    /* T8 Spectra Titan 680 camera stack (depends: ipc_lite, synx, charger, flash) */
    { "qcom_ipc_lite.ko", "" },
    { "synx-driver.ko", "" },
    { "qti_battery_charger_main_m81.ko", "" },
    { "leds-qti-flash.ko", "" },
    { "camera.ko", "" },
    /* T9 IRIS2 video decoder/encoder + EVA/CVP accelerator */
    { "msm_video.ko", "" },
    { "msm-eva.ko", "" },
    { "cnss_prealloc.ko", "" },
    { "cnss_utils.ko", "" },
    { "cnss_plat_ipc_qmi_svc.ko", "" },
    { "wlan_firmware_service.ko", "" },
    { "cnss_nl.ko", "" },
    { "mi_cnss_statistic.ko", "" },
    /* T6 WLAN: cnss2 -> cfg80211 -> qcacld host driver.  cnss2 waits for
     * fs_ready before powering up the WLAN chip (written below, once
     * /vendor/firmware_mnt is mounted).  qcacld creates /dev/wlan
     * (WLAN_CTRL_NAME=wlan) and brings up wlan0/p2p0/wifi-aware0. */
    { "cnss2.ko", "" },
    { "cfg80211.ko", "" },
    { "qca_cld3_qca6490.ko", "" },
};
#define NMODS ((int)(sizeof(MODS) / sizeof(MODS[0])))
#define WIFI_EARLY_FIRST ((int)NMODS - 3)
static int wifi_early_enabled = 0;

/*
 * Touch (nt36523, built-in) needs the SPI master from spi-geni-qcom.ko.  It is
 * loaded *later*: the NT36532 is a TDDI die shared with the display, and the
 * panel's first init (when techpack msm_drm turns the display on) resets it.
 * Loading the SPI master before that would let the touch probe run first and
 * lose its firmware -- and the probe-time engineering reset blanks the panel
 * anyway (hence novatek,no-eng-reset in the DTS).  So: wait for
 * /sys/class/drm/card0-DSI-1/enabled, then load spi-geni-qcom.
 */
#define SPI_MOD "spi-geni-qcom.ko"
static int spi_modfd = -1;
static int ini_modfd = -1;

static void write_state(const char *path, const char *s) {
    int f = open(path, O_WRONLY);
    if (f < 0) { klog("write %s: %s", path, strerror(errno)); return; }
    ssize_t w = write(f, s, strlen(s));
    int e = errno;
    close(f);
    klog("write %s <- \"%s\" w=%zd (%s)", path, s, w, w < 0 ? strerror(e) : "ok");
}

/* Run Android's setprop binary so the modern property_service protocol and
 * SELinux domain transition are handled properly (the legacy cmd=1 socket
 * message gets no reply from Android 15 init). */
static void run_setprop(const char *key, const char *val) {
    pid_t p = fork();
    if (p == 0) {
        char *av[] = { "/system/bin/setprop", (char *)key, (char *)val, NULL };
        execve(av[0], av, SH_ENV);
        _exit(127);
    }
    if (p < 0) { klog("fork for setprop failed: %s", strerror(errno)); return; }
    int st = 0;
    while (waitpid(p, &st, 0) < 0 && errno == EINTR) {}
    klog("setprop %s %s status=0x%x", key, val, st);
}

/*
 * Vendor daemons built against older minijail policy syntax reference
 * syscall name "fstatat" which is absent from the VNDK APEX v31/v33
 * libminijail.so syscall_table, whereas /system/lib64/libminijail.so's
 * policy handling succeeds (verified: SetUpMinijail yields Seccomp_filters=1
 * with the system library and SIGABRTs on the APEX one). In ld.config.txt's
 * [vendor] section, libminijail.so is linked from namespace.vndk; move it to
 * namespace.system so daemons bind to /system/lib64/libminijail.so.
 * linkerconfig may rewrite ld.config.txt a few times during boot, so run a
 * low-frequency check that only rewrites the file when needed.
 */
static void patch_ld_config_once(void) {
    const char *src = "/linkerconfig/ld.config.txt";
    const char *vnd_pre = "namespace.default.link.vndk.shared_libs = ";
    const char *sys_pre = "namespace.default.link.system.shared_libs = ";
    const char *tok_colon = ":libminijail.so:";
    const char *ins_tok = "libminijail.so:";
    size_t cap = 2 * 1024 * 1024;
    int fd = open(src, O_RDONLY);
    if (fd < 0) return;
    char *buf = malloc(cap);
    if (!buf) { close(fd); return; }
    ssize_t n = 0;
    while (n < (ssize_t)cap) {
        ssize_t r = read(fd, buf + n, (size_t)(cap - n));
        if (r <= 0) break;
        n += r;
    }
    close(fd);
    if (n <= 0 || (size_t)n + 1024 >= cap) { free(buf); return; }
    buf[n] = 0;

    char *vs = strstr(buf, "\n[vendor]\n");
    char *ve = vs ? strstr(vs + 1, "\n[") : NULL;
    if (!vs || !ve) { free(buf); return; }
    size_t sec_off = (size_t)(vs - buf), sec_end = (size_t)(ve - buf);
    int removed = 0, added = 0;

    size_t plen = strlen(vnd_pre);
    for (size_t i = sec_off; i < sec_end && i < (size_t)n; ) {
        char *nl = memchr(buf + i, '\n', (size_t)n - i);
        size_t lend = nl ? (size_t)(nl - buf) : (size_t)n;
        if (lend - i > plen && memcmp(buf + i, vnd_pre, plen) == 0) {
            char *p = memmem(buf + i + plen, lend - (i + plen), tok_colon, strlen(tok_colon));
            if (p) {
                size_t cut = strlen(":libminijail.so");
                size_t poff = (size_t)(p - buf);
                memmove(buf + poff, buf + poff + cut, (size_t)n - poff - cut);
                n -= cut;
                buf[n] = 0;
                removed = 1;
            }
            break;
        }
        if (!nl) break;
        i = (size_t)(nl - buf) + 1;
    }

    vs = buf + sec_off;
    ve = strstr(vs + 1, "\n[");
    sec_end = ve ? (size_t)(ve - buf) : (size_t)n;

    plen = strlen(sys_pre);
    for (size_t i = sec_off; i < sec_end && i < (size_t)n; ) {
        char *nl = memchr(buf + i, '\n', (size_t)n - i);
        size_t lend = nl ? (size_t)(nl - buf) : (size_t)n;
        if (lend - i > plen && memcmp(buf + i, sys_pre, plen) == 0) {
            if (!memmem(buf + i, lend - i, "libminijail.so", 14)) {
                size_t ins = strlen(ins_tok);
                size_t pos = i + plen;
                memmove(buf + pos + ins, buf + pos, (size_t)n - pos);
                memcpy(buf + pos, ins_tok, ins);
                n += ins;
                buf[n] = 0;
                added = 1;
            }
            break;
        }
        if (!nl) break;
        i = (size_t)(nl - buf) + 1;
    }

    if (removed || added) {
        const char *tmp = "/linkerconfig/.ld.config.hsh.tmp";
        int ofd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (ofd >= 0) {
            ssize_t w = write(ofd, buf, (size_t)n);
            close(ofd);
            if (w == n && rename(tmp, src) == 0)
                klog("ld.config patched: libminijail vndk->system (rm=%d add=%d)", removed, added);
            else
                unlink(tmp);
        }
    }
    free(buf);
}

static int get_prop_str(const char *key, char *out, size_t n) {
    int pf[2];
    if (pipe(pf) != 0) return -1;
    pid_t pid = fork();
    if (pid == 0) {
        close(pf[0]);
        dup2(pf[1], STDOUT_FILENO);
        close(pf[1]);
        char *av[] = { "/system/bin/getprop", (char *)key, NULL };
        execve(av[0], av, SH_ENV);
        _exit(127);
    }
    close(pf[1]);
    ssize_t got = 0;
    if (pid < 0) { close(pf[0]); return -1; }
    while (got < (ssize_t)(n - 1)) {
        ssize_t r = read(pf[0], out + got, n - 1 - got);
        if (r <= 0) break;
        got += r;
    }
    close(pf[0]);
    out[got > 0 ? got : 0] = 0;
    int st = 0;
    while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
    while (got > 0 && (out[got-1] == '\n' || out[got-1] == '\r')) out[--got] = 0;
    return got > 0 ? 0 : -1;
}

static void autoload_modules(const int *modfd) {
    int waited = 0;
    while (waited < 500 && access("/vendor/firmware_mnt/image/slpi.mdt", R_OK) != 0) {
        msleep(100);
        waited++;
    }
    klog("modprobe: /vendor/firmware_mnt %s after %d ms",
         waited < 500 ? "ready" : "TIMEOUT", waited * 100);

    /* qcacld fetches WCNSS_qcom_cfg.ini via request_firmware_nowarn with a
     * (NULL dev) pointer, so firmware_class needs the path list explicitly. */
    write_state("/sys/module/firmware_class/parameters/path",
                "/vendor/firmware_mnt/image,/vendor/firmware");

    for (int i = 0; i < NMODS; i++) {
        if (i >= WIFI_EARLY_FIRST && !wifi_early_enabled) continue;
        /* Early PCIe RC0 / MHI / cnss platform loading races with system boot on
         * this board (documented hang/reboot source since STATUS §0.8). Keep all
         * of them out of the boot auto-load path unless explicitly enabled. */
        if (!wifi_early_enabled) {
            const char *f = MODS[i].file;
            if (strcmp(f, "crc8.ko") == 0 ||
                strcmp(f, "pci-msm-drv.ko") == 0 || strcmp(f, "mhi.ko") == 0 ||
                strcmp(f, "qrtr-mhi.ko") == 0 ||
                /* qcom_ramdump is frpc-adsprpc's only dependency: load it with
                 * frpc-adsprpc here instead of keeping it with the WLAN set. */
                strstr(f, "cnss") != NULL || strcmp(f, "wlan_firmware_service.ko") == 0) {
                continue;
            }
        }
        if (modfd[i] < 0) { klog("modprobe: %s missing from ramdisk, skipped", MODS[i].file); wlog("modprobe: %s missing from ramdisk, skipped", MODS[i].file); continue; }
        errno = 0;
        long rc = syscall(SYS_finit_module, modfd[i], MODS[i].params, 0);
        int e = errno;
        if (rc == 0) { klog("modprobe: %s OK", MODS[i].file); wlog("modprobe: %s OK", MODS[i].file); }
        else if (e == EEXIST) { klog("modprobe: %s already loaded", MODS[i].file); wlog("modprobe: %s already loaded", MODS[i].file); }
        else { klog("modprobe: %s FAILED rc=%ld errno=%d (%s)", MODS[i].file, rc, e, strerror(e)); wlog("modprobe: %s FAILED rc=%ld errno=%d (%s)", MODS[i].file, rc, e, strerror(e)); }
    }

    /* T6 WLAN: init.target.rc's early-boot fs_ready write races with cnss2
     * loading here, so assert it ourselves.  Once qcacld has probed and
     * created /dev/wlan, make sure wificond runs with nl80211 present
     * (if it started earlier its netlink manager never initialized) and
     * bounce the vendor Wi-Fi HAL if it already failed at boot. */
    if (wifi_early_enabled) {
        if (access("/sys/kernel/cnss/fs_ready", W_OK) == 0)
            write_state("/sys/kernel/cnss/fs_ready", "1");
        else
            write_state("/sys/devices/platform/soc/b0000000.qcom,cnss-qca6490/fs_ready", "1");
        int w = 0;
        for (; w < 600 && access("/dev/wlan", F_OK) != 0; w++)
            msleep(100);
        klog("modprobe: /dev/wlan %s after %d ms",
             access("/dev/wlan", F_OK) == 0 ? "ready" : "TIMEOUT", w * 100);
        if (access("/dev/wlan", F_OK) == 0) {
            run_setprop("ctl.restart", "wificond");
            msleep(3000);
            run_setprop("ctl.restart", "vendor.wifi_hal_legacy");
        }
    }

    /* AudioReach user-space prerequisites (same as the old /init loader) */
    chmod("/dev/aud_pasthru_adsp", 0666);
    chmod("/dev/msm_audio_ion", 0666);
    if (symlink("/dev/dma_heap/qcom,user-contig", "/dev/dma_heap/qcom,audio-ml") != 0 && errno != EEXIST)
        klog("modprobe: symlink audio-ml: %s", strerror(errno));
    if (symlink("/dev/msm_audio_ion", "/dev/msm_audio_ion_cma") != 0 && errno != EEXIST)
        klog("modprobe: symlink msm_audio_ion_cma: %s", strerror(errno));

    /* bring up SLPI / ADSP / CDSP (firmware now reachable through ueventd) */
    for (int i = 0; i < 3; i++) {
        char p[64];
        snprintf(p, sizeof(p), "/sys/class/remoteproc/remoteproc%d/state", i);
        write_state(p, "start");
    }

    /* touch: load the SPI master only once the display is up (TDDI, see above) */
    {
        int w = 0;
        for (; w < 1200; w++) {            /* up to 120 s */
            int f = open("/sys/class/drm/card0-DSI-1/enabled", O_RDONLY);
            if (f >= 0) {
                char b[32] = {0};
                if (read(f, b, sizeof(b) - 1) > 0 && strstr(b, "enabled"))
                    { close(f); break; }
                close(f);
            }
            msleep(100);
        }
        klog("modprobe: display enabled after %d ms -> loading %s", w * 100, SPI_MOD);
        if (spi_modfd >= 0) {
            errno = 0;
            long rc = syscall(SYS_finit_module, spi_modfd, "", 0);
            int e = errno;
            if (rc == 0) klog("modprobe: %s OK", SPI_MOD);
            else if (e == EEXIST) klog("modprobe: %s already loaded", SPI_MOD);
            else klog("modprobe: %s FAILED rc=%ld errno=%d (%s)", SPI_MOD, rc, e, strerror(e));
        } else {
            klog("modprobe: %s missing from ramdisk, skipped", SPI_MOD);
        }
    }
    klog("modprobe: done");
}

int main(int argc, char **argv) {
    /* Gate T6 early WLAN load behind an optional ramdisk file (default off). */
    int wef = open("/enable-wifi-early", O_RDONLY);
    if (wef >= 0) { close(wef); wifi_early_enabled = 1; }
    /* open the module files while they are still in the initramfs */
    int modfd[NMODS];
    for (int i = 0; i < NMODS; i++) {
        char p[128];
        snprintf(p, sizeof(p), "/%s", MODS[i].file);
        modfd[i] = open(p, O_RDONLY);
    }
    spi_modfd = open("/" SPI_MOD, O_RDONLY);
    ini_modfd = open("/wifi_qcom_cfg.ini", O_RDONLY);

    int pf = open("/proc", O_RDONLY | O_DIRECTORY);
    if (pf < 0) { klog("open /proc failed: %s", strerror(errno)); return 1; }
    int bbfd = open("/bin/busybox", O_RDONLY);
    klog("start pid=%d pf=%d bbfd=%d", (int)getpid(), pf, bbfd);

    int root_fd = -1;
    for (int i = 0; i < 2400; i++) {
        int r = openat(pf, "1/root", O_RDONLY | O_DIRECTORY);
        if (r >= 0) {
            int s = openat(r, "system/bin/sh", O_RDONLY);
            if (s >= 0) { close(s); root_fd = r; klog("found init root after %d ticks fd=%d", i, r); break; }
            if (i % 400 == 0) klog("tick %d: 1/root ok, no system/bin/sh (%s)", i, strerror(errno));
            close(r);
        } else if (i % 400 == 0) klog("tick %d: openat 1/root: %s", i, strerror(errno));
        msleep(50);
    }
    if (root_fd < 0) { klog("GIVE UP: init root never found"); return 1; }

    if (fchdir(root_fd) != 0) { klog("fchdir: %s", strerror(errno)); return 1; }
    if (chroot(".") != 0) { klog("chroot: %s", strerror(errno)); return 1; }
    if (chdir("/") != 0) { klog("chdir /: %s", strerror(errno)); return 1; }
    klog("chrooted uid=%d", (int)getuid());
    dump_dir("/", 20);
    dump_interp("/system/bin/sh");
    {
        static const char *fstabs[] = {
            "/vendor/etc/fstab.qcom", "/vendor/etc/fstab.default", "/vendor/etc/fstab.emmc",
            "/system/etc/fstab.qcom", "/system/etc/fstab.default", "/odm/etc/fstab.qcom",
            "/odm/etc/fstab.default", NULL
        };
        for (int i = 0; fstabs[i]; i++) {
            int rc = harden_fstab(fstabs[i]);
            if (rc != -ENOENT) klog("harden %s rc=%d", fstabs[i], rc);
        }
        neuter_mkfs();
    }

    /* fork the module auto-loader so the prop/exec/shell path is not delayed */
    {
        pid_t mp = fork();
        if (mp == 0) {
            autoload_modules(modfd);
            _exit(0);
        }
        klog("modprobe: loader forked pid=%d", (int)mp);
    }
    /* fork small stability helpers: ld.config libminijail link fix + daemon stop */
    {
        pid_t sp = fork();
        if (sp == 0) {
            prctl(PR_SET_NAME, "hsh-helper");
            int it = 0;
            for (;;) {
                patch_ld_config_once();
                if (access("/dev/socket/property_service", F_OK) == 0 &&
                    access("/system/bin/toolbox", X_OK) == 0) {
                    run_setprop("ctl.stop", "minetd");
                    run_setprop("ctl.stop", "vendor.cnd");
                    run_setprop("sys.init.updatable_crashing", "0");
                    /* ACK 7.3 flattened dwc3-qcom exposes a600000.usb (not a600000.dwc3).
                     * init.qcom.usb.sh hardcodes a600000.dwc3; override so adbd binds. */
                    if (access("/sys/class/udc/a600000.usb", F_OK) == 0 &&
                        access("/sys/class/udc/a600000.dwc3", F_OK) != 0) {
                        char cur[64] = {0};
                        if (get_prop_str("sys.usb.controller", cur, sizeof(cur)) != 0 ||
                            strcmp(cur, "a600000.usb") != 0) {
                            run_setprop("vendor.usb.controller", "a600000.usb");
                            run_setprop("sys.usb.controller", "a600000.usb");
                        }
                        {
                            char udc[64] = {0};
                            int uf = open("/config/usb_gadget/g1/UDC", O_RDONLY);
                            if (uf >= 0) { (void)read(uf, udc, sizeof(udc) - 1); close(uf); }
                            if (udc[0] == '\0' || udc[0] == '\n') {
                                char rdy[16] = {0};
                                if (get_prop_str("sys.usb.ffs.ready", rdy, sizeof(rdy)) == 0 && strcmp(rdy, "1") == 0)
                                    write_state("/config/usb_gadget/g1/UDC", "a600000.usb");
                            }
                        }
                    }
                    int fd = open("/data/local/tmp/hsh-helper-status", O_WRONLY | O_CREAT | O_TRUNC, 0644);
                    if (fd >= 0) {
                        char sb[128];
                        int sl = snprintf(sb, sizeof(sb), "it=%d prop_gate=open\n", it);
                        write(fd, sb, sl);
                        close(fd);
                    }
                }
                it++;
                msleep(it < 30 ? 1000 : 10000);
            }
        }
    }

    /* Post-boot WLAN loader: runs only after sys.boot_completed=1 + 8s grace so
     * early PCIe RC0 / cnss bring-up cannot race with system boot. */
    {
        pid_t wp = fork();
        if (wp == 0) {
            prctl(PR_SET_NAME, "hsh-wifi-post");
            char bc[32];
            int bc_tries = 0;
            for (;;) {
                bc[0] = 0;
                if (get_prop_str("sys.boot_completed", bc, sizeof(bc)) == 0 && strcmp(bc, "1") == 0)
                    break;
                if (++bc_tries > 120) { wlog("bc never became 1, giving up"); _exit(0); }
                msleep(2000);
            }
            wlog("boot_completed=1, grace 8s then loading WLAN modules");
            msleep(8000);
            if (access("/data/local/tmp/disable-wifi-post", F_OK) == 0) {
                wlog("disabled by /data/local/tmp/disable-wifi-post, exiting");
                _exit(0);
            }
            const char *ini_p = "/data/local/tmp/wifi_fw/wlan/qca_cld/qca6490/WCNSS_qcom_cfg.ini";
            if (ini_modfd >= 0) {
                mkdir("/data/local/tmp/wifi_fw", 0755);
                mkdir("/data/local/tmp/wifi_fw/wlan", 0755);
                mkdir("/data/local/tmp/wifi_fw/wlan/qca_cld", 0755);
                mkdir("/data/local/tmp/wifi_fw/wlan/qca_cld/qca6490", 0755);
                char ibuf[16384];
                lseek(ini_modfd, 0, SEEK_SET);
                ssize_t in = read(ini_modfd, ibuf, sizeof(ibuf));
                /* Open with O_TRUNC (without O_CREAT when present) to preserve
                 * existing shell_data_file SELinux label on /data. */
                int ofd = open(ini_p, O_WRONLY | O_TRUNC);
                if (ofd < 0) ofd = open(ini_p, O_WRONLY | O_CREAT | O_TRUNC, 0644);
                if (ofd >= 0 && in > 0) {
                    ssize_t wr = write(ofd, ibuf, (size_t)in);
                    fsync(ofd);
                    wlog("deployed ini from ramdisk (%zd/%zd bytes) wr=%zd", in, sizeof(ibuf), wr);
                } else {
                    wlog("WARNING: write ini failed ofd=%d in=%zd errno=%d", ofd, in, errno);
                }
                if (ofd >= 0) close(ofd);
                chmod(ini_p, 0644);
            }
            if (access(ini_p, R_OK) != 0) {
                wlog("override ini %s not readable (%s), ABORT to protect against 10s IDLE_SHUTDOWN",
                     ini_p, strerror(errno));
                _exit(0);
            }
            write_state("/sys/module/firmware_class/parameters/path",
                        "/data/local/tmp/wifi_fw,/vendor/firmware_mnt/image,/vendor/firmware");
            {
                char fwpath[512] = {0};
                int pf = open("/sys/module/firmware_class/parameters/path", O_RDONLY);
                if (pf >= 0) { (void)read(pf, fwpath, sizeof(fwpath) - 1); close(pf); }
                wlog("firmware_class.path = %s", fwpath);
            }
            int loaded = 0;
            for (int i = 0; i < NMODS; i++) {
                const char *f = MODS[i].file;
                int is_wlan = (i >= WIFI_EARLY_FIRST) ||
                              (strcmp(f, "crc8.ko") == 0 ||
                               strcmp(f, "pci-msm-drv.ko") == 0 || strcmp(f, "mhi.ko") == 0 ||
                               strcmp(f, "qrtr-mhi.ko") == 0 || strcmp(f, "qcom_ramdump.ko") == 0 ||
                               strstr(f, "cnss") != NULL || strcmp(f, "wlan_firmware_service.ko") == 0);
                if (!is_wlan) continue;
                if (modfd[i] < 0) { klog("wifi-post: %s no fd", f); continue; }
                errno = 0;
                long rc = syscall(SYS_finit_module, modfd[i], MODS[i].params, 0);
                int e = errno;
                wlog("finit %s rc=%ld e=%d", f, rc, e);
                loaded++;
                msleep(150);
            }
            if (loaded > 0) {
                if (access("/sys/kernel/cnss/fs_ready", W_OK) == 0)
                    write_state("/sys/kernel/cnss/fs_ready", "1");
                else
                    write_state("/sys/devices/platform/soc/b0000000.qcom,cnss-qca6490/fs_ready", "1");
                int w = 0;
                for (; w < 600 && access("/dev/wlan", F_OK) != 0; w++) msleep(100);
                wlog("/dev/wlan %s after %d ms", access("/dev/wlan", F_OK) == 0 ? "ready" : "TIMEOUT", w * 100);
                dump_kmsg_snapshot("/data/local/tmp/wifi-post-dmesg.txt");
                if (access("/dev/wlan", F_OK) == 0) {
                    run_setprop("ctl.restart", "wificond");
                    msleep(3000);
                    run_setprop("ctl.restart", "vendor.wifi_hal_legacy");
                    wlog("wificond & wifi_hal restarted, waiting 5s for HAL settle (idle timer disabled)");
                    msleep(5000);
                    dump_kmsg_snapshot("/data/local/tmp/wifi-post-dmesg.txt");
                    wlog("turning off airplane_mode_on");
                    char *ap_off[] = { "/system/bin/settings", "put", "global", "airplane_mode_on", "0", NULL };
                    run_prog_av(ap_off);
                    wlog("sending cmd wifi set-wifi-enabled enabled");
                    char *wena[] = { "/system/bin/cmd", "wifi", "set-wifi-enabled", "enabled", NULL };
                    run_prog_av(wena);
                    /* Wait for wlan0 netdev to settle before locking SELinux Enforcing. */
                    for (int nw = 0; nw < 100 && access("/sys/class/net/wlan0", F_OK) != 0; nw++)
                        msleep(100);
                    wlog("wlan0 %s, switching SELinux to Enforcing",
                         access("/sys/class/net/wlan0", F_OK) == 0 ? "up" : "timeout");
                    write_state("/sys/module/kernel/parameters/selinux_force_permissive", "0");
                    write_state("/sys/fs/selinux/enforce", "1");
                    for (int round = 0; round < 4; round++) {
                        msleep(20000);
                        char p[128];
                        snprintf(p, sizeof(p), "/data/local/tmp/wifi-post-dmesg.txt");
                        dump_kmsg_snapshot(p);
                        wlog("snapshot %d written (t=+%ds)", round + 1, (round + 1) * 20);
                    }
                }
            }
            _exit(0);
        }
    }

    // fallback shell: static busybox copied into the new root's /dev (tmpfs)
    int bb_ok = 0;
    if (bbfd >= 0) {
        const char *dst = "/dev/.bb";
        int rc = copy_fd_to_file(bbfd, dst);
        klog("busybox copy -> %s rc=%d", dst, rc);
        if (rc >= 0) bb_ok = 1;
    }
    if (!bb_ok) {
        // try to create our own tmpfs on /mnt
        if (mount("tmpfs", "/mnt", "tmpfs", 0, "mode=0755") == 0) {
            int rc = copy_fd_to_file(bbfd, "/mnt/.bb");
            klog("tmpfs /mnt busybox copy rc=%d", rc);
            if (rc >= 0) bb_ok = 2;
        }
    }

    int prop_done = 0, android_ok = 0;
    for (int i = 0; i < 900; i++) {
        if (!prop_done) {
            int rc = try_setprop("vendor.all.modules.ready", "1");
            if (rc == 0) { klog("setprop vendor.all.modules.ready=1 OK try=%d", i); prop_done = 1; }
            else if (i % 50 == 0) klog("setprop try=%d rc=%d", i, rc);
        }
        if (!android_ok) {
            char *av[] = { "sh", "-c", "exit 0", NULL };
            if (probe_exec("/system/bin/sh", av) == 0) {
                klog("ANDROID SHELL OK after %d probes", i + 1);
                android_ok = 1;
            }
            if (i == 49) { dump_dir("/apex", 10); dump_dir("/system/bin", 14); dump_interp("/system/bin/sh"); }
        }
        if ((android_ok || bb_ok) && (prop_done || i > 100)) break;
        msleep(100);
    }
    klog("state android_ok=%d bb_ok=%d prop_done=%d", android_ok, bb_ok, prop_done);

    int ls = socket(AF_INET, SOCK_STREAM, 0);
    if (ls < 0) { klog("socket: %s", strerror(errno)); return 1; }
    int one = 1;
    setsockopt(ls, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port = htons(2340);
    sa.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(ls, (struct sockaddr *)&sa, sizeof(sa)) != 0) { klog("bind 2340: %s", strerror(errno)); return 1; }
    if (listen(ls, 8) != 0) { klog("listen: %s", strerror(errno)); return 1; }
    klog("listening on 2340 (android_ok=%d bb_ok=%d)", android_ok, bb_ok);

    const char *shell = android_ok ? "/system/bin/sh" : "/dev/.bb";
    signal(SIGCHLD, SIG_IGN);
    signal(SIGPIPE, SIG_IGN);
    for (;;) {
        int c = accept(ls, NULL, NULL);
        if (c < 0) { if (errno == EINTR) continue; klog("accept: %s", strerror(errno)); msleep(200); continue; }
        klog("conn accepted (shell=%s)", shell);
        pid_t p = fork();
        if (p == 0) {
            dup2(c, 0); dup2(c, 1); dup2(c, 2);
            if (c > 2) close(c);
            close(ls);
            setsid();
            if (android_ok) {
                char *av[] = { "sh", NULL };
                execve("/system/bin/sh", av, SH_ENV);
            } else {
                char *av[] = { "sh", NULL };
                execve("/dev/.bb", av, SH_ENV);
            }
            dprintf(2, "hsh: exec %s failed: %s\n", android_ok ? "/system/bin/sh" : "/dev/.bb", strerror(errno));
            _exit(127);
        }
        close(c);
    }
}
