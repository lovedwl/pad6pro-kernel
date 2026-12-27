# Xiaomi Pad 6 Pro (`liuqin` / SM8475) — ACK 6.12 & ACK 7.3.6 Kernel Bring-up (HyperOS 3 / LineageOS 24 Android 17)

[中文说明](#中文说明) | [English](#english)

---

<a id="中文说明"></a>
## 中文说明

本项目在 **Xiaomi Pad 6 Pro (`liuqin`, Snapdragon 8+ Gen 1 / SM8475)** 上，**完整保留出厂 HyperOS 3 / Android 15 的 `/vendor`、`/odm`、`/system` 分区及闭源 HAL `.so` 原样不动**，将 Linux 内核从原厂 5.10 跨代升级至 **ACK 6.12 (`6.12.122`)** 与 **ACK 7.3 (`android18-7.3-lts` / `7.3.6`)**，并已进一步在 **LineageOS 24.0 (`android-17.0.0_r1` / Android 17)** 零刷机 6 分区 DSU 与 **Android 18 Beta 2 GSI** 上真机全栈点亮验收通过。

### 配套内核源码仓库
- **内核仓库**：`android_kernel_xiaomi_liuqin`
  - 分支 **`liuqin-7.3`**（当前主线，基于 `android18-7.3-lts` / `7.3.6`，**310 模块 IDA 深度审计 20/20 P1 + 13/30 P2 清零**，推荐）
  - 分支 **`liuqin-6.12`**（长期参考基线，基于 `android16-6.12-lts` / `6.12.122`）
- **本仓库 (`pad6pro-kernel`)**：构建/打包脚本 (`tools/`)、黄金 `.config` (`notes/routeA-*.config`)、ramdisk 加载器 (`tools/ramdisk/hsh.c`)、DT bootargs overlay (`tools/dts/`) 以及完整工程复盘与 310 模块 IDA 审计文档 (`notes/`)。

### 核心架构：Route A（Mainline 底座 + 按需移植 Vendor ABI）
1. **底层基础设施 100% 走主线驱动与主线 DT**（GCC/GPUCC/DISPCC/CAMCC/VIDEOCC、RPMh、SPMI、PMIC、GENI I2C/SPI/UART、GPI DMA、ICC、ARM SMMU、UFS、USB DWC3、eUSB2/QMP PHY），通过 `abl-dtb-ids.py` + `abl-symbols.py --sink-phandle` 吸收 ABL 运行时叠加的旧 `dtbo`。
2. **上层私有 ABI 按子系统精选移植**：从原厂 310 个 `.ko` 精简为 **56 个加载 `.ko` + 7 个内置 vendor 驱动**（显示、GPU、触控/手写笔、`xiaomi_touch`、4×CS35L41 AudioReach、Wi-Fi 6 / BT、电池认证、DSP/传感器、IRIS2 视频编解码、Spectra 相机 + EVA、`qseecom` + `smcinvoke`、`mi_thermal_interface`）。

### ACK 7.3.6 (`liuqin-7.3`) 真机实测状态

| 子系统 | 状态 | 实测详情 |
| --- | :---: | --- |
| **底座 / 存储 / USB / TEE** | ✅ | UFS 6 LUN + ICE `wrappedkey_v0` 解密 `/data`、原生 `a600000.dwc3` + `adbd`、**SELinux Enforcing**、Android 17/18 GKI BTF/BPF、`/dev/smcinvoke`（`ssgtzd: served new env`，Widevine L1 通道就绪） |
| **内存 / DMA-Heap / SMMU** | ✅ | `/dev/dma_heap/qcom,display`（164 MiB CMA）、`smmu_sde_sec` + `fastrpc_compute_cb9` 安全页表共享、`mem_buf_stub` `STATIC_VM` ACL 防 XPU、MGLRU (`0x0003`)、`SMMU_FAULT=0` |
| **电源管理 / 温控接口** | ✅ | PSCI `cpuidle` 全 8 核深睡、`qcom_stats`、息屏全 GDSC/RPMh 域落 `off-0`；内置 `mi_thermal_interface` 导出 `thermal_message`（24 属性）与 `power_save`（2 属性） |
| **显示 & 息屏唤醒** | ✅ | `msm_drm.ko` 双 DSI 1800×2880@120Hz DSC、HyperOS 3 & LineageOS 24.0 零闪烁、LP1/LP2 背光门控、多轮息屏 (`mdss_gdsc off-0`) ↔ 唤醒正常、`DSI_ERR=0` |
| **GPU & 游戏渲染** | ✅ | Adreno 730v3 (`msm_kgsl`)、`CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`、`gpu_cx_gdsc off-0`、`GPU_CX_TO=0`、`GPU_FAULT=0` |
| **触控 & 手写笔** | ✅ | `nt36523` / NT36532 109B 帧逐指压感 + WDT 自恢复 + `SCHED_FIFO(99)` + GPI ARM64 DMA 屏障修复（2,117 次触摸 **`SPI_TO=0` / `GPI_ERR=0`**）；内置 `xiaomi_touch`（`/dev/xiaomi-touch`、`/sys/class/touch/touch_dev/*`、`/proc/last_touch_events`） |
| **Wi-Fi 6 & 蓝牙** | ✅ | `qca_cld3_qca6490` 5GHz 160MHz **2401.9 Mbps** 0% 丢包、`IDLE_SHUTDOWN`/`IDLE_RESTART` 0 WARN/UBSAN、`qrtr-mhi`/`pci-msm` 休眠竞态修复；蓝牙 `ttyHS0` 3.2 Mbps `state: ON` |
| **音频 (4×CS35L41 + MBHC)** | ✅ | AudioReach + 4 颗 CS35L41 Halo DSP (`waipio-mtp-snd-card`) 外放与麦克风正常；`wcd-mbhc-v2` 接通 USB-C 模拟耳机 GPIO12 物理开关 |
| **相机 + EVA + Synx + 闪光灯** | ✅ | `camera.ko` + `msm-eva.ko` (`/dev/cvp`) 6 路摄像头（50MP/20MP HDR 预览 + 拍照落盘 + PM8350C 闪光灯并发），CRM/IFE/CSIDv2 原厂超时与 `synx` 引用计数修复 |
| **视频编解码** | ✅ | `msm_video.ko` (`/dev/video32,33`) IRIS2 硬件 C2 H.264/HEVC 编解码 |
| **电池与传感器** | ✅ | `qti_battery_charger_main_m81.ko` 独占 `pmic_glink` owner 32778（`BATTMGR_SPAM=0`、`authentic=1`、`AC/USB powered: true`）；SLPI/ADSP/CDSP 全 `running`、70 个 SSC 传感器 + FastRPC SSR 通知补齐 |

### 推荐阅读文档
- **全景工程复盘与架构报告**（历程、踩坑、Stub/妥协透明清单、Android 15↔7.3 鸿沟与新特性）：[`notes/RETROSPECTIVE-ACK73-FULL-REPORT.md`](notes/RETROSPECTIVE-ACK73-FULL-REPORT.md)
- **原厂 310 模块 IDA Pro 9.1 深度审计与 20/20 P1 闭环报告**：[`notes/DEEPSEEK-IDA-AUDIT-REPORT.md`](notes/DEEPSEEK-IDA-AUDIT-REPORT.md)
- **原厂 310 个 `.ko` 全景逐项对照矩阵**：[`notes/STOCK-310-KO-MATRIX.md`](notes/STOCK-310-KO-MATRIX.md)
- **当前基线状态与验证记录**：[`notes/STATUS.md`](notes/STATUS.md)
- **崩溃捕获与看门狗硬件调研**：[`notes/PSTORE-CRASH-CAPTURE-DECISION.md`](notes/PSTORE-CRASH-CAPTURE-DECISION.md) · [`notes/WATCHDOG-RECOVERY-OPTIONS.md`](notes/WATCHDOG-RECOVERY-OPTIONS.md)

### 快速构建与临时启动（不刷写分区）

> ⚠️ **安全警告**：务必先用一次性 `fastboot boot` 验证，**切勿在未验证前 `fastboot flash` 分区**。本机非安全侧无硬件 watchdog，修改 `.config` 或首次启动请在设备旁操作以便必要时手动长按电源键 10 秒重启。

```bash
# 1. 克隆本仓库与内核仓库 + ABL DT 工具
git clone https://github.com/lovedwl/pad6pro-kernel.git
cd pad6pro-kernel
mkdir -p src out/ack-7.3 tmpdev/ack7.3
git clone -b liuqin-7.3 https://github.com/lovedwl/android_kernel_xiaomi_liuqin.git src/ack-7.3
git clone https://github.com/yzddmr6/xiaomipad-6pro-mainline.git src/device

# 2. 准备黄金 .config 并全量构建 ACK 7.3 桌面镜像
cp notes/routeA-ack7.3.config out/ack-7.3/.config
./tools/build-ack73.sh
./tools/build-desktop-ack73.sh

# 3. 一次性 fastboot boot 测试（不改动 UFS 任何分区）
adb reboot bootloader
fastboot boot tmpdev/ack7.3/boot-desktop-ack73.img
```

### 后续路线图（Roadmap）
在已经打通 **`android18-7.3-lts` (`7.3.6`)** 内核底座并完成 310 模块 IDA 审计 20/20 P1 清零的基础上：
- [x] **Phase 1a — LineageOS 24.0 (Android 17) + ACK 7.3.6 零刷机 DSU 点亮**：源码构建完整 6 分区 DSU 并点亮 1800×2880@120Hz 桌面（`SELinux Enforcing`、免弹窗 ADB、全子系统就绪），配套同步/重打工具 `tools/sync-ack73-to-lineage24.sh` 与 `tools/repack-los24-dsu-boot.sh`；
- [x] **Phase 1b — 零 `hsh` 原生 `vendor_dlkm` 模块迁移（已达成 ✅）**：56 个 `.ko` 全部由原生 `vendor_modprobe.sh` 自动加载，ramdisk 缩至 1.5 MB（纯 Android 17 `/init` + `fstab.*`），实现从 `0.000s` 起全程纯 `SELinux Enforcing`；
- [ ] **Phase 2 — 渐进式 AIDL HAL 升级**：把轻型与开源 HAL（Wi-Fi、Bluetooth、USB、Power、Thermal、Health、Display Composer3 / Allocator v2 / Mapper5、Video C2）升级至原生 AIDL；
- [ ] **Phase 3 — 释放 ACK 7.3 满血特性**：摆脱 HyperOS `libutils` 39-bit 指针限制，解放 **`CONFIG_ARM64_VA_BITS=48`**、纯 **cgroup v2**、**`nftables`**，并补齐 USB3 / DP AltMode / PD 快充与 `dwc3-qcom` 活跃连接休眠保护；
- [ ] **Phase 4 — 面向 Android 18**：待 Android 18 AOSP 正式发布后，直接基于现有 `liuqin-7.3` (`android18-7.3-lts`) 内核平滑跟进升级。

---

<a id="english"></a>
## English

Upgrading the Linux kernel of **Xiaomi Pad 6 Pro (`liuqin`, SM8475 / Snapdragon 8+ Gen 1)** from stock 5.10 to **ACK 6.12 (`6.12.122`)** and **ACK 7.3 (`android18-7.3-lts` / `7.3.6`)** while keeping the stock **HyperOS 3 / Android 15 `/vendor`, `/odm`, and `/system` partitions completely untouched** — and additionally verified booting full **LineageOS 24.0 (`android-17.0.0_r1` / Android 17)** via 6-partition DSU and **Android 18 Beta 2 GSI**.

### Repositories
- **Kernel source**: `android_kernel_xiaomi_liuqin`
  - Branch `liuqin-7.3` (primary, based on `android18-7.3-lts` / `7.3.6`, **20/20 P1 + 13/30 P2 fixes from the 310-module IDA Pro audit resolved**)
  - Branch `liuqin-6.12` (reference baseline, based on `android16-6.12-lts` / `6.12.122`)
- **Tooling & docs** (`pad6pro-kernel`, this repo): build/packaging scripts, verified `.config` files, LineageOS 24 sync/DSU repack helpers, ramdisk helper (`tools/ramdisk/hsh.c`), bootargs DT overlay, and full engineering retrospectives & IDA audit reports.

### Architecture (Route A)
- **Mainline Linux 6.12 / 7.3 foundation**: DT, GCC/GPUCC/DISPCC/CAMCC/VIDEOCC, RPMh, SPMI, PMIC, GENI I2C/SPI/UART, GPI DMA (with ARM64 MMIO/TRE barriers + hard-IRQ IEOB drain), ICC, ARM SMMU (with secure `qcom,iommu-vmid` pagetables), UFS, USB DWC3 (`a600000.dwc3`), eUSB2/QMP PHY, PSCI `cpuidle`, MGLRU, GKI BTF/BPF, and SELinux Enforcing.
- **Selective vendor ABI layer**: 56 loadable `.ko` modules + 7 built-in vendor drivers (Display `msm_drm`, Adreno 730 `msm_kgsl`, NT36532 109B-frame touch/pen + `xiaomi_touch`, 4×CS35L41 AudioReach + USB-C analog GPIO12 mux, QCA6490 Wi-Fi 6 @ 2401.9 Mbps + BT 3.2 Mbps, IRIS2 `msm_video` C2, Spectra `camera` + `msm-eva` + `synx` + PM8350C flash, battery auth, `qseecom` + `smcinvoke`, `mi_thermal_interface`, SLPI/ADSP/CDSP + 70 SSC sensors).

### Roadmap
- [x] **Phase 1a — LineageOS 24.0 (Android 17) + ACK 7.3.6 DSU bring-up**: full 6-partition DSU desktop verified at 1800×2880@120Hz with SELinux Enforcing and all 20/20 IDA-audit P1 items resolved.
- [x] **Phase 1b — Native `vendor_dlkm` module loading (Done ✅)**: all 56 `.ko` modules loaded natively via `vendor_modprobe.sh` with a 1.5 MB pure Android 17 ramdisk (zero `hsh`/`busybox`) and pure `SELinux Enforcing` from `t = 0.000s`.
- [ ] **Phase 2 — Progressive AIDL HAL migration**: replace legacy API-31 HIDL services with modern open-source AIDL HALs.
- [ ] **Phase 3 — Unlock full Linux 7.3 capabilities**: enable **`CONFIG_ARM64_VA_BITS=48`**, pure **cgroup v2**, **`nftables`**, USB3 / DP AltMode / PD fast-charge validation, and active-USB suspend guard.
- [ ] **Phase 4 — Android 18 readiness**: rebase directly onto Android 18 AOSP on top of `android18-7.3-lts`.

### Credits & License
- Upstream Android Common Kernel (`android16-6.12-lts`, `android18-7.3-lts`)
- CodeLinaro (`msm-5.10`, `display-drivers`, `audio-kernel-ar`, `camera-kernel`, `video-driver`, `eva-kernel`, `qcacld-3.0`)
- Xiaomi `Xiaomi_Kernel_OpenSource` (`liuqin-t-oss`)
- `yzddmr6/linux-sm8450-liuqin` & `yzddmr6/xiaomipad-6pro-mainline` (mainline SM8475 DTS & ABL dtbo absorption scripts)
- Kernel sources and build tooling are licensed under **GPL-2.0** (see [`LICENSE`](LICENSE)).
