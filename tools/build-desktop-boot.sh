#!/bin/bash
# Pack the "desktop" boot image (HyperOS 3 userspace + native adbd, display &
# AudioReach modules auto-loaded) for Xiaomi Pad 6 Pro (liuqin / SM8475).
#
#   ramdisk : tmpdev/desktop-ramdisk/      (persistent replacement of /tmp/h_adb)
#   kernel  : out/ack-6.12/arch/arm64/boot/Image   (built by tools/build-boot.sh)
#   dtb     : tmpdev/boot-routeA.sym.dtb           (built by tools/build-boot.sh)
#   output  : tmpdev/boot-desktop.img      (or $1)
#
# Steps: 1) copy+strip the .ko the ramdisk auto-loads (display + AudioReach IPC
#           + cnss2/cfg80211/qcacld WLAN stack
#           + qcom_dma_heaps; order mirrors MODS[] in desktop-ramdisk/host/hsh.c)
#        2) verify every module's vermagic == kernel.release (a mismatch means
#           the module was built against another kernel tree state -> rebuild it)
#        3) cpio+gzip tmpdev/desktop-ramdisk -> tmpdev/desktop-ramdisk.cpio.gz
#        4) mkimg.py -> boot v2 image (boot header cmdline ALWAYS empty "")
#
# Usage:   ./tools/build-desktop-boot.sh [out.img]
#
# If vermagic mismatches, rebuild (after kernel source/.config changes):
#   unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH
#   ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- /usr/bin/make MAKE=/usr/bin/make \
#     -C src/ack-6.12 O=$PWD/out/ack-6.12 CC=aarch64-linux-gnu-gcc -j$(nproc) \
#     drivers/gpu/drm/display/drm_display_helper.ko techpack/display/msm/msm_drm.ko \
#     drivers/dma-buf/heaps/qcom_dma_heaps.ko \
#     drivers/power/supply/qti_battery_charger_main_m81.ko
#   # audio stack is an external-module build (see notes/m2-port-log.md §12):
#   ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- /usr/bin/make MAKE=/usr/bin/make \
#     -C src/ack-6.12 O=$PWD/out/ack-6.12 CC=aarch64-linux-gnu-gcc -j$(nproc) \
#     M=$PWD/src/ack-6.12/techpack/audio AUDIO_ROOT=$PWD/src/ack-6.12/techpack/audio \
#     KERNEL_SRC=$PWD/src/ack-6.12 MODNAME=audio_dlkm CONFIG_SND_SOC_WAIPIO=m modules
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC=$ROOT/src/ack-6.12
OUT=$ROOT/out/ack-6.12
TMP=$ROOT/tmpdev
RD=$TMP/desktop-ramdisk
OUT_IMG="$(realpath -m "${1:-$TMP/boot-desktop.img}")"

# Strip AppImage environment variables so GNU make sub-makes run cleanly.
unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH || true

[ -f "$OUT/arch/arm64/boot/Image" ] || { echo "ERROR: $OUT/arch/arm64/boot/Image missing (run tools/build-boot.sh)" >&2; exit 1; }
[ -f "$TMP/boot-routeA.sym.dtb" ]   || { echo "ERROR: $TMP/boot-routeA.sym.dtb missing (run tools/build-boot.sh)" >&2; exit 1; }
[ -x "$RD/init" ]                    || { echo "ERROR: ramdisk dir incomplete: $RD" >&2; exit 1; }

REL=$(cat "$OUT/include/config/kernel.release")
WANT_VM="$REL SMP preempt mod_unload modversions aarch64"
echo "==> kernel release: $REL"

AUD=$SRC/techpack/audio
# name=path ; order mirrors MODS[] in desktop-ramdisk/host/hsh.c (display first,
# then the AudioReach IPC chain in modprobe dependency order).
MODULES=(
	"drm_display_helper.ko=$OUT/drivers/gpu/drm/display/drm_display_helper.ko"
	"msm_drm.ko=$OUT/techpack/display/msm/msm_drm.ko"
	"snd_event_dlkm.ko=$AUD/soc/snd_event_dlkm.ko"
	"q6_pdr_dlkm.ko=$AUD/dsp/q6_pdr_dlkm.ko"
	"q6_notifier_dlkm.ko=$AUD/dsp/q6_notifier_dlkm.ko"
	"audpkt_ion_dlkm.ko=$AUD/dsp/audpkt_ion_dlkm.ko"
	"gpr_dlkm.ko=$AUD/ipc/gpr_dlkm.ko"
	"spf_core_dlkm.ko=$AUD/dsp/spf_core_dlkm.ko"
	"audio_pkt_dlkm.ko=$AUD/ipc/audio_pkt_dlkm.ko"
	"q6_dlkm.ko=$AUD/dsp/q6_dlkm.ko"
	"audio_prm_dlkm.ko=$AUD/dsp/audio_prm_dlkm.ko"
	"swr_dlkm.ko=$AUD/soc/swr_dlkm.ko"
	"swr_ctrl_dlkm.ko=$AUD/soc/swr_ctrl_dlkm.ko"
	"wcd_core_dlkm.ko=$AUD/asoc/codecs/wcd_core_dlkm.ko"
	"mbhc_dlkm.ko=$AUD/asoc/codecs/mbhc_dlkm.ko"
	"wcd9xxx_dlkm.ko=$AUD/asoc/codecs/wcd9xxx_dlkm.ko"
	"stub_dlkm.ko=$AUD/asoc/codecs/stub_dlkm.ko"
	"wcd937x_dlkm.ko=$AUD/asoc/codecs/wcd937x/wcd937x_dlkm.ko"
	"wcd938x_dlkm.ko=$AUD/asoc/codecs/wcd938x/wcd938x_dlkm.ko"
	"wcd938x_slave_dlkm.ko=$AUD/asoc/codecs/wcd938x/wcd938x_slave_dlkm.ko"
	"wsa883x_dlkm.ko=$AUD/asoc/codecs/wsa883x/wsa883x_dlkm.ko"
	"lpass_cdc_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_dlkm.ko"
	"lpass_cdc_rx_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_rx_macro_dlkm.ko"
	"lpass_cdc_tx_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_tx_macro_dlkm.ko"
	"lpass_cdc_va_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_va_macro_dlkm.ko"
	"lpass_cdc_wsa_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_wsa_macro_dlkm.ko"
	"lpass_cdc_wsa2_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_wsa2_macro_dlkm.ko"
	"cs35l41_dlkm.ko=$AUD/asoc/codecs/cs35l41/cs35l41_dlkm.ko"
	"machine_dlkm.ko=$AUD/asoc/machine_dlkm.ko"
	"pinctrl_lpi_dlkm.ko=$AUD/soc/pinctrl_lpi_dlkm.ko"
	"ucsi_glink.ko=$OUT/drivers/usb/typec/ucsi/ucsi_glink.ko"
	"fsa4480.ko=$OUT/drivers/usb/typec/mux/fsa4480.ko"
	"pci-msm-drv.ko=$OUT/drivers/pci/controller/pci-msm-drv.ko"
	"mhi.ko=$OUT/drivers/bus/mhi/core/mhi.ko"
	"qrtr-mhi.ko=$OUT/net/qrtr/qrtr-mhi.ko"
	"qcom_ramdump.ko=$OUT/drivers/soc/qcom/qcom_ramdump.ko"
	"frpc-adsprpc.ko=$OUT/drivers/char/frpc-adsprpc.ko"
	"sensors_ssc.ko=$OUT/drivers/soc/qcom/sensors_ssc.ko"
	"qcom_ipc_lite.ko=$OUT/drivers/media/platform/msm/synx/qcom_ipc_lite.ko"
	"synx-driver.ko=$OUT/drivers/media/platform/msm/synx/synx-driver.ko"
	"qti_battery_charger_main_m81.ko=$OUT/drivers/power/supply/qti_battery_charger_main_m81.ko"
	"leds-qti-flash.ko=$OUT/drivers/leds/leds-qti-flash.ko"
	"camera.ko=$SRC/techpack/camera/camera.ko"
	"msm_video.ko=$SRC/techpack/video/msm_video.ko"
	"msm-eva.ko=$SRC/techpack/eva/msm/msm-eva.ko"
	"cnss_prealloc.ko=$OUT/drivers/net/wireless/cnss_prealloc/cnss_prealloc.ko"
	"cnss_utils.ko=$OUT/drivers/net/wireless/cnss_utils/cnss_utils.ko"
	"cnss_plat_ipc_qmi_svc.ko=$OUT/drivers/net/wireless/cnss_utils/cnss_plat_ipc_qmi_svc.ko"
	"wlan_firmware_service.ko=$OUT/drivers/net/wireless/cnss_utils/wlan_firmware_service.ko"
	"cnss_nl.ko=$OUT/drivers/net/wireless/cnss_genl/cnss_nl.ko"
	"mi_cnss_statistic.ko=$OUT/drivers/net/wireless/mi_cnss_statistic/mi_cnss_statistic.ko"
	"cnss2.ko=$OUT/drivers/net/wireless/cnss2/cnss2.ko"
	"cfg80211.ko=$OUT/net/wireless/cfg80211.ko"
	"qca_cld3_qca6490.ko=$SRC/techpack/wlan/qcacld-3.0/qca_cld3_qca6490.ko"
	"qcom_dma_heaps.ko=$OUT/drivers/dma-buf/heaps/qcom_dma_heaps.ko"
	"spi-geni-qcom.ko=$OUT/drivers/spi/spi-geni-qcom.ko"
)

fail=0
echo "==> Copying + stripping modules into $RD"
for ent in "${MODULES[@]}"; do
	name=${ent%%=*}
	src=${ent#*=}
	if [ ! -f "$src" ]; then
		echo "ERROR: module not built: $src" >&2
		fail=1
		continue
	fi
	aarch64-linux-gnu-strip --strip-unneeded -o "$RD/$name" "$src"
	vm=$(modinfo -F vermagic "$RD/$name" | head -1)
	if [ "$vm" = "$WANT_VM" ]; then
		printf "    %-22s %8d bytes  vermagic ok\n" "$name" "$(stat -c %s "$RD/$name")"
	else
		printf "    %-22s VERMAGIC MISMATCH\n        got : %s\n        want: %s\n" "$name" "$vm" "$WANT_VM" >&2
		fail=1
	fi
done
if [ "$fail" != 0 ]; then
	echo "ERROR: module vermagic mismatch or missing module -> rebuild it (commands in this script's header)" >&2
	exit 1
fi

echo "==> Packing ramdisk"
(cd "$RD" && find . | cpio -o -H newc 2>/dev/null | gzip -9) > "$TMP/desktop-ramdisk.cpio.gz"

echo "==> Packing boot image (empty header cmdline): $OUT_IMG"
# mkimg.py looks up boot_a.img + ../out/ack-6.12/arch/arm64/boot/Image relative to CWD
(cd "$TMP" && python3 mkimg.py boot-routeA.sym.dtb "$OUT_IMG" "" desktop-ramdisk.cpio.gz)
md5sum "$OUT_IMG"
