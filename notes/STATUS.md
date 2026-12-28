# Xiaomi Pad 6 Pro (`liuqin` / SM8475) — Kernel Porting Status

## Current Verified Baselines

| Branch | Kernel Release | Target Userspace | Status |
| --- | --- | --- | --- |
| **`liuqin-7.3`** (primary) | `7.3.6` (`android18-7.3-lts`, HEAD `3410e26a38`) | Stock HyperOS 3 / Android 15 + **LineageOS 24.0 (Android 17 DSU)** + Android 18 Beta 2 GSI | ✅ **All subsystems + SELinux Enforcing + ZERO-hsh pure-Enforcing LineageOS 24.0 native vendor_dlkm + 20/20 P1 & 13/30 P2 cleared** |
| **`liuqin-6.12`** (reference) | `6.12.122` (`android16-6.12-lts`) | Stock HyperOS 3 / Android 15 + Android 17 QPR2 GSI | ✅ **All subsystems + GKI BTF/BPF verified** |

## Subsystem Matrix (`liuqin-7.3` @ `3410e26a38`)

| Subsystem | Status | Verified Details |
| --- | :---: | --- |
| **Core / UFS / USB / TEE / SELinux** | ✅ | UFS 6 LUN + ICE `wrappedkey_v0` `/data` decryption; native `a600000.dwc3` (with active-peripheral suspend guard preventing screen-off ADB drops) + `adbd`; **SELinux Enforcing**; GKI BTF/BPF; `/sys/devices/soc0/{subset_parts,sku}`; built-in `/dev/smcinvoke` (`0660 system drmrpc`, `ssgtzd: served new env`, 2-arg `CB_RSP` + `out_paddr` + 0 UBSAN) |
| **Memory / DMA-Heap / SMMU** | ✅ | `/dev/dma_heap/qcom,display` bound to 164 MiB `non-secure-display-region` CMA; secure `qcom,iommu-vmid` pagetables extended to `smmu_sde_sec` & `fastrpc_compute_cb9`; `mem_buf_stub` `STATIC_VM` ACL blocks HLOS mmap/vmap/CMO; MGLRU (`0x0003`); `SMMU_FAULT=0` |
| **Power & Thermal Interface** | ✅ | PSCI `cpuidle` across all 8 cores, `qcom_stats`, all idle GDSCs & RPMh power domains collapse to `off-0`; built-in `mi_thermal_interface` exposes `/sys/class/thermal/thermal_message` (24 attrs, `board_sensor=VIRTUAL-SENSOR`) and `power_save` (2 attrs) with `freq_qos` `cpu_limits` & `panel_event_notifier` |
| **Display (`msm_drm.ko`)** | ✅ | Dual-DSI 1800×2880@120Hz DSC on HyperOS 3 & LineageOS 24.0; `is_backlight_set_skip()` LP1/LP2 gating; repeated sleep (`mdss_gdsc off-0`) ↔ wake cycles with `DSI_ERR=0`; unused mainline `mdss_dp0` kept disabled under Route A |
| **GPU (`msm_kgsl`)** | ✅ | Adreno 730v3 with per-process SMMU pagetables, `CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`, CX-scoped `adreno_smmu` runtime PM (`gpu_cx_gdsc off-0`, `GPU_CX_TO=0`, `GPU_FAULT=0`) |
| **Touch & Stylus (`nt36523` + `xiaomi_touch`)** | ✅ | Novatek NT36532 SPI touch + stylus via `drm_panel_follower`: 109B full frame + per-finger pressure (`point_data[99+i]`), WDT 0xFD/0xFE async recovery, `SCHED_FIFO(99)` IRQ thread + 5000ms wakeup; `spi-geni` `dmaengine_pause`/`resume` + 250ms autosuspend + `qcom,rt`; `gpi` ARM64 `readl`/`writel` + `wmb()` doorbell barriers + unlink-before-callback (**2,117 touch IRQs: `SPI_TO=0`, `GPI_ERR=0`**); built-in `xiaomi_touch` (`/dev/xiaomi-touch` dual HyperOS 3 + LineageOS 24 ioctl ABI, `/sys/class/touch/touch_dev/*`, `/proc/last_touch_events`) |
| **Wi-Fi 6 & Bluetooth (`qca6490`)** | ✅ | PCIe RC0 with `GCC_PCIE_0_PHY_BCR` + dynamic `#iommu-cells` `iommu-map`; 5 GHz 160 MHz **2401.9 Mbps** (HE-MCS 11), 0% packet loss; clean `IDLE_SHUTDOWN`/`IDLE_RESTART` (0 NAPI WARN / 0 UBSAN); `qrtr-mhi` `.pm=NULL` + `pci-msm` DRV `ep_connected`/SSR race fixes; BT `ttyHS0` 3.2 Mbps `state: ON` |
| **Audio (4×CS35L41 + MBHC)** | ✅ | AudioReach + 4×CS35L41 Halo DSP (`waipio-mtp-snd-card`), tertiary TDM + microphones; `wcd-mbhc-v2` wired to GPIO12 `qcom,uart-audio-sw-gpio` for USB-C analog headset switching |
| **Camera + EVA + Synx + Flash** | ✅ | `camera.ko` + `msm-eva.ko` (`/dev/cvp`) + `synx-driver.ko` + `leds-qti-flash.ko`; 6 camera devices (50MP/20MP HDR preview, JPEG capture, PM8350C flash); stock CRM (5000ms) / IFE (600ms) / CSIDv2 (600ms) timeouts & `synx` `CAMERA_ID_TBL` refcount restored |
| **Video Codec (`msm_video`)** | ✅ | IRIS2 `/dev/video32,33`, hardware C2 H.264/HEVC encode (`screenrecord`) & decode |
| **Battery & Sensors** | ✅ | Built-in `CONFIG_BATTERY_QCOM_BATTMGR` disabled so `qti_battery_charger_main_m81.ko` is sole `pmic_glink` owner 32778 (`BATTMGR_SPAM=0`, `authentic=1`, `AC/USB powered: true`); SLPI/ADSP/CDSP all `running`; 70 SSC sensors; `adsprpc` SSR `FASTRPC_DSP_SSR` queuing fixed |

## Build & Boot (`liuqin-7.3`)

```bash
cp notes/routeA-ack7.3.config out/ack-7.3/.config
./tools/build-ack73.sh
./tools/build-desktop-ack73.sh

adb reboot bootloader
fastboot boot tmpdev/ack7.3/boot-desktop-ack73.img
```

See [`RETROSPECTIVE-ACK73-FULL-REPORT.md`](RETROSPECTIVE-ACK73-FULL-REPORT.md) for the full architecture report, [`DEEPSEEK-IDA-AUDIT-REPORT.md`](DEEPSEEK-IDA-AUDIT-REPORT.md) for the 310-module IDA audit & 20/20 P1 closure table, and [`STOCK-310-KO-MATRIX.md`](STOCK-310-KO-MATRIX.md) for the complete 310-module breakdown.
