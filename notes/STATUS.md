# Xiaomi Pad 6 Pro (`liuqin` / SM8475) — Kernel Porting Status

## Current Verified Baselines

| Branch | Kernel Release | Target Userspace | Status |
| --- | --- | --- | --- |
| **`liuqin-7.3`** (primary) | `7.3.6` (`android18-7.3-lts` + 149 commits) | Stock HyperOS 3 / Android 15 + Android 18 Beta 2 GSI verified | ✅ **All subsystems + SELinux Enforcing + GKI BTF/BPF + WLAN NAPI/UBSAN clean** |
| **`liuqin-6.12`** (reference) | `6.12.122` (`android16-6.12-lts` + 117 commits) | Stock HyperOS 3 / Android 15 + Android 17 QPR2 GSI verified | ✅ **All subsystems + GKI BTF/BPF verified** |

## Subsystem Matrix (`liuqin-7.3`)

| Subsystem | Status | Verified Details |
| --- | :---: | --- |
| **Core / UFS / USB / SELinux** | ✅ | UFS 6 LUN + ICE `wrappedkey_v0` `/data` decryption; native `a600000.dwc3` + `adbd`; automatic transition to **SELinux Enforcing** without modifying `/vendor` or `/odm` |
| **Power & Memory** | ✅ | PSCI `cpuidle` (`psci_idle` across all 8 cores), MGLRU (`0x0003`), `qcom_stats`, all idle GDSCs & RPMh power domains collapse to `off-0` on screen sleep |
| **Display (`msm_drm.ko`)** | ✅ | Dual-DSI 1800×2880@120Hz DSC, repeated sleep (`mdss_gdsc off-0`) ↔ wake cycles with `VBIF_AXI_HALT_CTRL0=0` and `DSI_ERR=0` |
| **GPU (`msm_kgsl`)** | ✅ | Adreno 730v3 with per-process SMMU pagetables, `CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`, CX-scoped `adreno_smmu` runtime PM (`gpu_cx_gdsc off-0`, `GPU_CX_TO=0`, `GPU_FAULT=0`) |
| **Touch & Stylus (`nt36523`)** | ✅ | Novatek NT36532 SPI touch + stylus attached via `drm_panel_follower` |
| **Wi-Fi 6 & Bluetooth (`qca6490`)** | ✅ | PCIe RC0 with `GCC_PCIE_0_PHY_BCR` + dynamic `#iommu-cells` `iommu-map`; 5 GHz 160 MHz **2401.9 Mbps** (HE-MCS 11), 0% packet loss; clean `IDLE_SHUTDOWN`/`IDLE_RESTART` (0 NAPI WARN / 0 UBSAN); BT `ttyHS0` 3.2 Mbps `state: ON` |
| **Audio (4×CS35L41)** | ✅ | AudioReach + 4×CS35L41 Halo DSP (`waipio-mtp-snd-card`), tertiary TDM + microphones |
| **Camera + EVA + Flash** | ✅ | `camera.ko` + `msm-eva.ko` (`/dev/cvp`) + `leds-qti-flash.ko`; 50MP/20MP HDR live preview, JPEG capture, PM8350C torch/flash, concurrent with Wi-Fi 6 & BT |
| **Video Codec (`msm_video`)** | ✅ | IRIS2 `/dev/video32,33`, hardware C2 H.264/HEVC encode (`screenrecord`) & decode |
| **Battery & Sensors** | ✅ | `qti_battery_charger_main_m81.ko` (`xm_battmngr`, `authentic=1`); SLPI/ADSP/CDSP all `running`; 70 SSC sensors |

## Build & Boot (`liuqin-7.3`)

```bash
cp notes/routeA-ack7.3.config out/ack-7.3/.config
./tools/build-ack73.sh
./tools/build-desktop-ack73.sh

adb reboot bootloader
fastboot boot tmpdev/ack7.3/boot-desktop-ack73.img
```

See [`RETROSPECTIVE-ACK73-FULL-REPORT.md`](RETROSPECTIVE-ACK73-FULL-REPORT.md) for the full architecture and engineering report, and [`STOCK-310-KO-MATRIX.md`](STOCK-310-KO-MATRIX.md) for the complete 310-module breakdown.
