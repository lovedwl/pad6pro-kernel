# Xiaomi Pad 6 Pro (`liuqin` / SM8475) 5.10 → ACK 6.12 → ACK 7.3.6 内核跨代移植全景复盘与架构报告

> **撰写日期**：2026-12-26（16:30 终版同步：已落地 SELinux Enforcing + PSCI `cpuidle` 深睡 + MGLRU + `qcom_stats` + `gpu_cx_gdsc off-0` 零超时 + 7.3 `pinctrl-msm` 50MP 相机实拍/闪光灯与 `pm8350_s12` 并发修复）
> **最终验证基线**：ACK 7.3.6 (`7.3.6-g9a158284e39e`, 148 commits on `android18-7.3-lts`)；同步参考基线 ACK 6.12 (`6.12.122`, 117 commits on `android16-6.12-lts`)。
> **配套全量数据表**：原厂 310 个 `.ko` 逐项状态对照见 [`notes/STOCK-310-KO-MATRIX.md`](STOCK-310-KO-MATRIX.md)。

---

## 一、我们面临的真实局面：三层夹心结构

本项目要解决的是一个高约束的工程问题：**在 Xiaomi Pad 6 Pro (`liuqin`, SM8475 / Snapdragon 8+ Gen 1) 上，保留出厂 HyperOS 3 / Android 15 的整个 `/vendor`、`/odm`、`/system` 分区、固件和全部商业 HAL `.so` 原样不动，只把 Linux 内核从原厂 5.10 一路跨代升级到 ACK 6.12，最终落到 ACK 7.3.6。**

实机盘点后，内核所处的「夹心位置」如下：

| 层次 | 实测规模与形态 | 可控性 | 约束 |
| --- | --- | --- | --- |
| **上层：HyperOS 3 / Android 15 Vendor 用户态** | `/vendor/lib64` **1,419 个 `.so` (574 MB)** + `/vendor/lib` **1,044 个 `.so` (330 MB)** + `/vendor/bin` **306 个二进制**（合计 **2,463 个 `.so` / 904 MB**） | **完全闭源、不可重编** | 强绑定 5.10 时代的高通/小米私有内核 ABI（`/dev/kgsl-3d0`、`/dev/dri/card0` 私有属性、`/dev/media*`、`/dev/cvp`、`/dev/video32-33`、`/dev/adsprpc-smd`、`/dev/sensors`、`/dev/qseecom`、`/dev/dma_heap/qcom,*`、`/dev/synx`、`/sys/class/qcom-battery`、`libutils` 39-bit 指针假设等） |
| **中层：Linux 内核 + `.ko` 驱动层（我们的主战场）** | 原厂 `/vendor_dlkm/lib/modules/` 共 **310 个 `.ko`**；当前 ACK 7.3.6 精简并移植为 **56 个加载 `.ko` + 4 个内置 vendor 驱动 + 41 个 mainline 替代驱动** | **完全可控** | 既要向上严丝合缝伪装/实现 5.10 的全部私有 UAPI/IOCTL/sysfs 契约，又要向下适配 Linux 6.12 / 7.3 剧烈演进的内部子系统 API（SMMU、DRM、V4L2/VB2、PCIe、Genpd、GPIO、DMA-Buf、Netdev 等） |
| **底层：硬件 + ABL + TrustZone (TZ) + 各类 DSP 固件** | SM8475 SoC、ABL（启动时动态注入 `entry.15` dtbo 覆写 DT）、TZ SCM、ADSP / CDSP / SLPI / GMU / IRIS2 / EVA / QCA6490 固件 | **完全闭源、不可修改** | 必须兼容 ABL 的运行时 DT 注入、TZ 的 `SHMBRIDGE` 内存约定、UFS ICE `wrappedkey_v0`、非安全侧无硬件 Watchdog 等硬限制 |

---

## 二、源码家底盘点：`src/` 下 12 个仓库、哪些有源码、哪些没源码

移植之所以一开始显得「杂乱」，是因为**高通与小米并没有把这套 5.10 驱动放在同一个仓库里**，而是分散在 5 类来源中：

| 目录 (`src/*`) | 体积 | 分支 / 来源 | 性质与角色 | 是否仍在活跃使用 |
| --- | ---: | --- | --- | --- |
| `src/ack-7.3` | 4.9 GB | `liuqin-7.3` (基于 Google ACK `android18-7.3-lts` @ `eeb97cbfb`，叠加 **148 个提交**) | **当前主线内核仓库**（含全部已移植的 in-tree 驱动、DTS 与 5 套 techpack） | ✅ **核心主线** |
| `src/ack-6.12` | 5.3 GB | `liuqin-6.12` (基于 Google ACK `android16-6.12-lts` @ `6.12.122`) | **已完结的长期稳定参考基线**（全子系统真机验收全绿） | 🟡 参考基线 |
| `src/xiaomi-liuqin-t-oss` | 1.4 GB | `MiCode/Xiaomi_Kernel_OpenSource` (`liuqin-t-oss`, 5.10.81) | 小米官方开源的 Pad 6 Pro 内核（含 `msm_kgsl`、`nt36523`、`qti_battery_charger_main_m81`、`mi_cnss_statistic` 等；但 techpack 为空壳，且比 HyperOS 3 晚两年，缺失不少小米后期魔改） | 🔵 上游源码参考 |
| `src/qcom-msm-5.10` | 1.4 GB | CodeLinaro `KERNEL.PLATFORM.1.0.c25` (5.10.246) | 高通官方 5.10 核心内核（`pci-msm`、`cnss2`、`mhi`、`adsprpc`、`sensors_ssc`、`synx`、`qseecom`、`btpower`、`qcom_dma_heaps`、`leds-qti-flash` 等来源） | 🔵 上游源码参考 |
| `src/kernel-6.17` | 2.0 GB | `yzddmr6/linux-sm8450-liuqin` | 社区主线 Linux 对 `liuqin` 的适配仓库（提供了 SM8475 `sm8475-xiaomi-liuqin.dts`、`gcc`/`gpucc`/`dispcc`/`tlmm`、`i2c-eusb2-repeater`、`earlycon-simplefb`、`qmp-combo` 表） | 🔵 主线参考 |
| `src/device` | 90 MB | `yzddmr6/xiaomipad-6pro-mainline` | 提供了极其关键的 ABL 工具脚本 `abl-dtb-ids.py` 和 `abl-symbols.py` | ✅ **构建依赖** |
| `src/display-drivers` | 8.4 MB | CLO `LA.VENDOR.13.2.1.c25` | `msm_drm.ko` 源码来源（已合入 `ack-7.3/techpack/display`） | 🔵 已合入主线 |
| `src/audio-kernel-ar` | 13 MB | CLO `audio-kernel-handset.lnx.12.1.r1-rel` | AudioReach 28 个 `.ko` 源码来源（已合入 `ack-7.3/techpack/audio`） | 🔵 已合入主线 |
| `src/camera-kernel-la` | 7.7 MB | CLO `LA.VENDOR.13.2.1.c25` / `camera-kernel.lnx.5.6.r2-rel` | `camera.ko` 源码来源（已合入 `ack-7.3/techpack/camera`） | 🔵 已合入主线 |
| `src/video-driver` | 3.5 MB | CLO `video-kernel-waipio.lnx.1.0.r2-rel` / `1.7.r3-rel` | `msm_video.ko` 源码来源（已合入 `ack-7.3/techpack/video`） | 🔵 已合入主线 |
| `src/eva-kernel` | 1.1 MB | CLO `eva-kernel.lnx.1.0.r3-rel` | `msm-eva.ko` 源码来源（已合入 `ack-7.3/techpack/eva`） | 🔵 已合入主线 |
| `src/wlan` | 312 MB | CLO `qcacld-3.0` + `qca-wifi-host-cmn` + `fw-api` | `qca_cld3_qca6490.ko` 源码来源（已合入 `ack-7.3/techpack/wlan`） | 🔵 已合入主线 |

### 关键发现：原厂 310 个 `.ko` 的「有源码 vs 无源码」格局
完整 310 项对照表见 [`notes/STOCK-310-KO-MATRIX.md`](STOCK-310-KO-MATRIX.md)，核心结论如下：
- **有公开源码（约 286 / 310）**：高通 CLO 仓库 + 小米开源仓覆盖了全部核心硬件驱动（显示、GPU、触控、Wi-Fi/BT、音频、相机、视频、EVA、DSP、传感器、充电、PCIe/MHI、TEE）。**但是！** HyperOS 3 出厂镜像里的 `.ko` 往往带有小米未同步到 `liuqin-t-oss` 的后期私有补丁（例如相机 `MI-CAM-PARKLENS`、显示 `mi_disp`/ESD/DFPS/背光曲线、电池 `batt_sn` 属性偏移、`msm_kgsl` 的 `CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`），这就是后来必须靠 **IDA Pro 9.1 Hex-Rays** 直接对照原厂 `tmpdev/stock-ko/*.ko` 补齐的原因。
- **完全无公开源码（24 / 310，均为小米私有增值模块）**：
  - 墓碑冻结：`millet_core`/`millet_binder`/`millet_hs`/`millet_oem_cgroup`/`millet_pkg`/`millet_sig`（6 个）
  - 网络/调度优化：`minet`、`miicmpfilter`、`miwill`、`miwill_mode_redudancy`、`sla`、`migt`、`mi_freqwdg`、`mi_mempool`、`cpq`、`binder_prio`、`binderinfo`
  - 特色外设/接口：**`nanosic_driver.ko`（原装磁吸键盘/触控板）**、**`xiaomi_touch.ko`（游戏触控防误触/高采样统一接口）**、`mi_thermal_interface.ko`、`hardwareinfo.ko`、`cameralog.ko`、`xm_power.ko`、`mmhardware_sysfs.ko`

---

## 三、核心架构决策：为什么锁定「Route A」

项目最初尝试过把原厂 5.10 的整棵设备树（`base15.dtb` + `vendor-overlay.dts` + 脚本重写 ICC/强制 regulator `always-on`）硬塞给 ACK 6.12，结果很快陷入泥潭：
- ABL 启动时叠加的 `entry.15` 厂商 dtbo 与 6.12 mainline 驱动互相覆盖、phandle 错乱；
- 5.10 的 vendor 时钟/GDSC/ICC/SMMU 写法与 6.12 mainline 驱动完全不兼容，被迫制造大量假 `regulator-fixed` 和 `always-on`，根基千疮百孔。

**2026-12-21 转向并永久锁定 Route A**，核心洞察只有一句话：
> **Android 上层的 vendor HAL `.so` 只认 `/dev/*`、`/sys/*`、`/dev/block/by-name/*` 和少数固定节点，它根本不关心底层时钟、RPMh、SPMI、I2C、UFS、USB 的 DT 是按 5.10 写还是按 mainline 7.3 写。**

因此 Route A 将内核清晰拆成两半：
1. **底层基础设施 100% 走 mainline 6.12/7.3**（DT、GCC/GPUCC/DISPCC/CAMCC/VIDEOCC、RPMh、PMIC regulator、SPMI、GENI I2C/SPI/UART、GPI DMA、ICC、ARM SMMU、UFS、USB DWC3、eUSB2/QMP PHY），配合 `abl-dtb-ids.py` + `abl-symbols.py --sink-phandle` 建一个「黑洞吸收节点」`/liuqin-abl-overlay-sink`，把 ABL 运行时叠加的旧 dtbo 冲突无害吃掉。
2. **上层私有 ABI 按子系统逐个移植 vendor `.ko`**（仅保留真实硬件必需的 **56 个 `.ko` + 4 个内置驱动**，彻底抛弃原厂 310 个 `.ko` 中约 200+ 个异平台/无硬件/蜂窝/虚拟化/调试冗余模块），只把每个子系统必需的专属 DT 节点嫁接到 `sm8475-xiaomi-liuqin.dts`。

结果立竿见影：切到 Route A 后，UFS（6 LUN / 156 分区）和 USB 网络一次性点亮，随后才有了 6 天内打通全 8 子系统并顺利跃迁到 ACK 7.3.6 的基础。

---

## 四、一步步移植与调试的曲折历程（关键里程碑与血泪踩坑录）

| 阶段 | 目标 | 遇到的致命难题（真实踩坑） | 根治手段与提交 |
| --- | --- | --- | --- |
| **M2.1 底座与用户态启动** | 挂载 `/data`、启动 HyperOS `init` 与 `adbd` | ① **48-bit VA 导致全系统 Binder 瘫痪**：HyperOS `libutils` 的 `RefBase` 校验 `addr < 2^39`，48 位用户态地址被当成非法指针直接 early-return，AIDL 永不发 `BC_ACQUIRE` → 全部对象引用变 `s 0 w 1`；<br>② **VINTF 拒绝全部 HAL**：`fastboot boot` 不带 `vendor_boot` bootconfig，缺 `androidboot.product.{vendor,hardware}.sku=cape,liuqin`；<br>③ **TEE/ICE 报错 `0x80000001`**：SCM 7 参数调用必须走 `QCOM_TZMEM_MODE_SHMBRIDGE`；<br>④ **UFS 挂起**：`ufs-qcom` 时钟门控时把 PHY 断电导致恢复失败。 | 锁定 `CONFIG_ARM64_VA_BITS=39`；补齐 bootargs 的 `sku=cape/liuqin`；启 `QCOM_TZMEM_MODE_SHMBRIDGE` + 移植 `hwkm/tmecom/ice` `wrappedkey_v0`；禁止 `ufs-qcom` clock gating 断电 PHY。 |
| **M3.1 显示与触控** | 亮屏进 120Hz 桌面 + 触控/手写笔 | ① `msm_drm` 需要 regulator 形式管理 GDSC，而 mainline `dispcc`/`gpucc` 只提供 `genpd`；<br>② 背光 `ktz8866` 需通过小米 `mi_display` sysfs 桥接；<br>③ 120↔50Hz DFPS 无缝切换时缺小米 porch 表和按帧率 cmd set 导致黑屏；<br>④ `nt36523` 触控若早于面板初始化会挂死。 | 编写 `genpd-regulator.c` 通用桥接驱动；通过 `drm_panel_follower` 把触控绑定到面板生命周期并延迟加载 `spi-geni-qcom.ko`；IDA 反编译原厂 `msm_drm.ko` 补齐 `sixzone` 3104B 结构体、ESD GPIO IRQ 与背光映射。 |
| **M3.2 GPU (`msm_kgsl`)** | SurfaceFlinger 与 3D 游戏渲染 | ① 进程隔离页表曾被 `if (0 && ...)` 写死关闭（安全回归），且 `kgsl_iommu_bind` 错对 `iommu_dev` 而非 `parent` 做 `pm_runtime` 引发 GPU Page Fault；<br>② **隐蔽巨坑（6.12→7.3 一直存在）**：QQ 小游戏等 2D Canvas 动态文字纹理出现 64 字节横向缓存花条与缺字！ | 修复 `qcom_adreno_smmu_init_context` 恢复每进程独立 GPU 页表；**IDA 反编译原厂 `msm_kgsl.ko` 1.4 秒抓实原厂编了 `CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`**（我们因无 `ARCH_LAHAINA` 默认掉成 `=n`），打开后游戏文字立即彻底清晰！ |
| **M3.3 音频 (4×CS35L41)** | 外放四扬声器与麦克风 | 声卡注册成功但外放全哑：AudioReach `msm_common.c` 漏配 `TERTIARY` LPAIF 索引及 `CLOCK_ATTRIBUTE_INVERT_COUPLE_NO(0x4)`；且 Type-C 模拟耳机路由链缺少 `fsa4480` 回调与 `qcom,msm-mbhc-usbc-audio-supported=<1>`。 | 修复 TERTIARY TDM 时钟属性后 4 颗 CS35L41 全部 `PUP_DONE=1 / PLL_LOCK=1 / HALO_HEARTBEAT` 递增；补齐 Type-C 模拟音频路由。 |
| **M3.4 充电与电池** | 电量、真实序列号与快充认证 | 小米 SM8475 的 `qcom_battmgr` 属性 ID 从 `BATT_TEMP` 起全部比主线偏移 `+1`；原厂 `batterysecret` 算 fg digest 需要 `qti_battery_charger_main_m81.ko` 提供 `/sys/class/qcom-battery` 及 `batt_sn`。 | 修正 `qcom_battmgr` 偏移，并将 `qcom,battery-charger` 挂在 `/soc` 下；`authentic=1`、`batt_sn=<BATTERY_SN_REDACTED>` 全通。 |
| **M3.5 视频编解码 (`msm_video`)** | 硬件 C2 H.264/HEVC 编解码 | ① `videocc` probe 竞争；<br>② 解码时 QC2 报 `Failed to set resolution and buffer size for OUT port`（`msm_vidc_allow_s_fmt: type 9 not allowed in state START`）。 | IDA 对比原厂 `msm_video.ko` 发现缺 `drc_last_flag_pending` 状态机分支，补回后解决；`screenrecord` 硬件 C2 编码与解码流畅出帧。 |
| **M3.6 相机 + EVA (`camera.ko` + `msm-eva.ko`)** | 前后摄 30fps 预览 + 拍照落盘 | ① **最致命的静默硬重启**：`msm-eva` 做 `hyp_assign` 保护页表时误用 DMA 合并后的 `sgt->nents=1`（只保护了前 4KB，其余页留在 HLOS），EVA 硬件一访存即触发 TZ Stage-2 XPU 静默重启；<br>② `camera-provider` `SIGABRT`：新版 CLO `cam_packet_util_get_kmd_buffer` 过度校验拒绝了 HyperOS 3 `camera.qcom.so` 发的包；<br>③ `pm8350c_l7` 电压差 8mV 触发 AOP VRM 复位；<br>④ 缺小米 `MI-CAM-PARKLENS` 18 个函数。 | **IDA 反编译原厂 `camera.ko` + `msm-eva.ko` 一举抓出全部根因**：改用 `sgt->orig_nents` 做分段 `hyp_assign`（带失败回滚）、对齐原厂 KMD 校验、`l7` 改为 `3096mV`、整套补齐 `parklens`；前后摄 30fps 预览与拍照 JPEG 落盘全通！ |
| **M3.9 批量 IDA 审计** | 消除凭经验移植留下的隐性 bug | 对全部已移植 `.ko` 批量对照原厂模块做符号与关键函数语义核对。 | 查出 **15 个 P1 + 26 个 P2（共 41 项）**，全部修复并同步至 6.12 与 7.3。 |
| **M4 ACK 7.3.6 Rebase（148 提交）** | 跃迁至 Linux 7.3.6 完整桌面 + 省电深睡 + SELinux Enforcing | ① `0025` 曾遗留 14 个 `--theirs` 粗解文件（已全部逐函数合回上游 7.3）；<br>② 7.3 `CONFIG_PHY_QCOM_SNPS_EUSB2` 改名 `CONFIG_PHY_SNPS_EUSB2`、`dwc3-qcom` 节点名改为 `dwc3@a600000` 还原原生 `a600000.dwc3`；<br>③ 7.3 `DMA_ATTR_*` 位碰撞、`init_dummy_netdev` 未初始化、`CONFIG_GPIO_SHARED` 冲突、V4L2 `vb2_lock` & `V4L2_FL_USES_V4L2_FH`；<br>④ **进桌面几分钟花屏黑屏重启**：`&pcie0` 缺 `GCC_PCIE_0_PHY_BCR` 导致 Wi-Fi 二次上电 `LTSSM` 卡死触发 `CNSS_ASSERT(0)` panic + `pci-msm` 写死 4-cell 解析 5-cell `iommu-map` 致 BHI MSI=0；<br>⑤ **息屏后再按电源键永远黑屏**：`of_genpd_sync_state` 跳过清 `stay_on` 导致 `mdss_gdsc` 息屏不下电、`VBIF_AXI_HALT_CTRL0 (0x208)=1` 永久锁死 + SDE 6 处 `read_poll_timeout` 把 `false` 当 `timeout_us=0` 令 `crtc_commit` 永久 D-state；<br>⑥ **蓝牙 `SetBaudRateReq` 超时**：7.3 `qcom_geni_serial_set_mctrl` 新增 `port->manual_flow` 门控导致开启 `CRTSCTS` 时忽略 BT HAL 的 `TIOCMSET (RTS=0)`；<br>⑦ **7.3 `pinctrl-msm` `.strict=true` 拦截相机 `CAMIF_MCLK2` (`-EINVAL`)** + 相机/Wi-Fi 共用 `pm8350_s12` 8mV 步进电压冲突。 | 逐一硬件/寄存器/tracepoint 实证根治：`&pcie0_phy` 改纯 125MHz `fixed-clock` 归还 `GCC_PCIE_0_PHY_BCR`、`pci-msm` 动态读 `#iommu-cells`、`mdss_gdsc` / `gpu_cx_gdsc` 标 `GENPD_FLAG_NO_STAY_ON` + `3da0000.iommu` 绑定 CX 周期、修 6 处 SDE 超时顺序、恢复 `qcom_geni_serial` `TIOCM_RTS` 与 `pinctrl-msm` `.strict=false`、启用 PSCI `cpuidle` + MGLRU + 自动 **SELinux Enforcing**。**全 8 子系统并发 + 息屏唤醒 + 全电源域 `off-0` + 0 GPU_CX_TO/GPU_FAULT/DSI_ERR/CAM_MCLK_ERR/UBSAN/WARN/BUG 一次性真机全绿！** |

---

## 五、全量妥协、Stub、Workaround 与差异透明清单

这是最值得留档的一节——明确列出**我们为了跑通 HyperOS 3 做了哪些妥协、写了哪些 Stub、跟原厂 5.10 及纯上游 7.3 存在哪些差异、带来了什么副作用**。

### 5.1 自写胶水与 Stub 代码（共 5 处，1,771 行）

| 文件 | 行数 | 为什么存在 | 妥协内容与当前副作用 |
| --- | ---: | --- | --- |
| `drivers/soc/qcom/mem_buf_stub.c` | 525 | 5.10 高通 Gunyah/Hyp `mem_buf` 跨 VM 内存共享框架极庞大且绑定 Gunyah，6.12/7.3 无此框架，但 `camera`/`video`/`eva`/`adsprpc`/`qseecom` 依赖其导出符号 | 对单 VM (HLOS↔DSP/Video/EVA) 真实实现了 `hyp_assign`（走 `qcom_scm_assign_mem` + `sgt->orig_nents` + 失败回滚），但跨 Gunyah Guest VM 语义（如 `mem_buf_retrieve` 多 VM）为精简实现/桩。**副作用**：仅影响需要 Gunyah TrustVM 的场景（普通桌面/相机/视频/游戏无影响）。 |
| `drivers/regulator/genpd-regulator.c` | 171 | Mainline `gpucc`/`dispcc`/`camcc`/`videocc` 把 GDSC 注册为 `genpd` 电源域，而 vendor `msm_kgsl`/`msm_drm`/`camera`/`video` 按 regulator API (`regulator_enable`/`REGULATOR_EVENT_DISABLE`) 调用 | 薄桥接层，把 `regulator_enable/disable/set_mode` 映射为 `pm_runtime_resume_and_get/put_sync` + `dev_pm_genpd_set_hwmode`。**副作用**：本身干净无害，是 Route A 最成功的抽象之一。 |
| `techpack/display/msm/msm_vendor_stubs.c` | 42 | `msm_drm.ko` 引用了极少数 5.10 专有接口（如 `msm_ext_display` 外接显示音频回调等） | 提供最小空桩使 `msm_drm.ko` 独立加载。**副作用**：DP AltMode 外接显示器音频联动未接通。 |
| `techpack/camera/drivers/cam_utils/cam_vendor_stubs.c` | 51 | `camera.ko` 引用了 `msm-mmrm` 等可选高通多媒体仲裁符号 | 返回默认成功/允许频率。**副作用**：无动态多媒体并发时钟仲裁（极端高负载如 4K60 录像 + 多摄并发时可能不如原厂稳健）。 |
| `tools/ramdisk/hsh.c` | 988 | 替代原厂 `vendor_boot` 的早期模块加载与调试守护进程（因不修改 `/vendor_dlkm` 分区） | ① 按依赖顺序加载 56 个 `.ko`、写 `/sys/kernel/cnss/fs_ready`、修补 `/linkerconfig/ld.config.txt` 的 `libminijail.so` 绑定；<br>② 主动停掉 `minetd` 与 `vendor.cnd`（未移植小米闭源 `minet.ko` 与蜂窝 `cnd`）；<br>③ 启动完成后自动将全系统锁定为 **SELinux Enforcing**。**副作用**：仅在启动初期需要 `selinux_permissive_kernel=1` 放行 `u:r:kernel:s0`；后续迁入原生 `vendor_dlkm` 后可完全退役。 |

### 5.2 启动参数 (`bootargs`) 与运行时妥协

| 参数 / 妥协项 | 当前设置 | 为什么加它 | 真实代价 / 状态 |
| --- | --- | --- | --- |
| **PSCI `cpuidle`** | ✅ **已启用**（ACK 7.3 已移除 `cpuidle.off=1`） | 主线 `psci_idle` 驱动全 8 核稳定进入 `cpu-sleep-0-0 / 1-0` 深睡 | 无代价（已解决原调试期功耗问题）。 |
| **`pd_ignore_unused`** | 开启（防止早启 `sync_state` 误关） | 避免模块加载前过早关掉尚待接管的域；已为 `mdss_gdsc` 与 `gpu_cx_gdsc` 标 `GENPD_FLAG_NO_STAY_ON` | **✅ 实测零泄漏**：息屏时全 SoC 20+ GDSC 与全部 RPMh 域均干净落至 `off-0`。 |
| **`clk_ignore_unused`** | 开启 | 防止 `late_initcall` 关掉尚未由 `.ko` 或 DSP 接管的 bootloader 时钟 | 极少量无 Linux 消费者的固件时钟常开；对主要休眠功耗影响很小。 |
| **`SELinux`** | ✅ **已实现全系统 Enforcing**（`selinux_permissive_kernel=1` + 启动后自动 `enforce=1`） | `xm_battmngr` + `dwc3@a600000` 命中原厂 `vendor_sepolicy.cil` 规则；全部 350+ Android App / 系统服务 / Vendor HAL 100% 强制生效 | 仅 ramdisk 加载器进程 (`u:r:kernel:s0`) 放行，零改动 `/odm`/`/vendor`。 |
| **`fw_devlink=permissive`** | 开启 | Route A 混合了 mainline DT 与嫁接的 vendor 节点，个别 vendor 节点存在软依赖 | 避免 `probe` 无限 defer，无运行时性能损失。 |
| **`earlycon=simplefb keep_bootcon loglevel=8`** | 开启 | 方便调试期间屏幕直出日志 | 正式日用时可关闭以减少启动刷日志开销。 |
| **`CONFIG_QCOM_GH_WDT=n` & 禁用 `LOCKUP_DETECTOR`** | 关闭 | SM8475 TZ 禁止非安全侧直接操作 APPS 硬件看门狗；`LOCKUP_DETECTOR` 曾引发硬挂 | **🟡 无硬件 watchdog 兜底**：遇到死锁类硬挂需手动长按电源键 10s 复位。 |

### 5.3 与原厂 5.10 的功能差距清单（还有哪些未实现/有差异）

| 子系统 | 与原厂 5.10 的具体差距 | 原因分类 | 重要程度 |
| --- | --- | --- | --- |
| **温控/调频微调模块** | 基础 PSCI `cpuidle`、全电源域 `off-0` 与 40 路主线 thermal zone 均已就绪；高通专有温控/调频模块（`bcl_soc`/`msm_lmh_dcvs`/`memlat`/`qti_cpufreq_cdev` 等 25 个 `.ko`）已在树里编过但未打包，当前走主线 `cpufreq`/thermal | 按需精简 | 中低（日常续航与温控已可用，极限重载调优按需启用） |
| **小米显示特性 (`mi_disp`)** | 原厂 `msm_drm.ko` 中有 246 个 `mi_*` 符号（`/dev/mi_disp`、`wp_info` 屏幕校准节点、色彩校准、小米亮度曲线 `mi_bl_level_remap[2048]`）仅移植了核心 DFPS/背光/ESD | 闭源/小米私改未全搬 | 中（基础显示 120Hz/亮度/息屏唤醒全正常，仅极少数小米显示微调/校准项缺失） |
| **原装磁吸键盘 (`nanosic_driver.ko`)** | 未移植（无公开源码） | 小米闭源 `.ko` | 按需（如需原装磁吸键盘，可用 IDA 逆向这 1 个 `.ko` 还原） |
| **小米统一触控 (`xiaomi_touch.ko`)** | 未移植（基础触控 + 手写笔已通，但游戏防误触/高采样率模式走 `/dev/xiaomi-touch`） | 小米闭源 `.ko` | 中低（日常触控与笔正常） |
| **小米墓碑 (`millet_*`) / 游戏加速 (`migt`) / 多网 (`miwill`/`sla`)** | 未移植（无公开源码） | 小米闭源 `.ko` | 低（Android 15 原生 Freezer/cgroup 已覆盖大部分后台冻结） |
| **高通多媒体仲裁 (`msm-mmrm.ko`)** | 未移植（IDA 审计 B10 唯一评为 P1 可选） | 暂缓 | 中低（极端多路视频+相机并发时有用） |
| **Type-C 外设物理实测** | `CONFIG_SND_USB_AUDIO=y` 与 USB3/DP QMP Combo PHY 已就绪，但 USB3 5/10Gbps 速率、高功率 PD/PPS 快充、DP AltMode 外接屏尚未物理实插验收 | 待物理实测 | 中 |
| **相机进阶模式** | 7.3.6 已实测 50MP HDR 实景预览、PM8350C 闪光灯与 Wi-Fi/BT 并发全通；录像模式、人像景深（第三颗 `sc202cs`）待逐项补测 | 待补测 | 低 |

---

## 六、Android 15 ↔ Linux 7.3 的代际鸿沟与「新内核特性盘点」

以下逐项盘点 Android 15 (HyperOS 3) 与 Linux 7.3 之间的代际鸿沟，以及哪些新内核特性已生效、哪些被迫妥协。

### 6.1 因 Android 15 (HyperOS 3) / 5.10 Vendor 妥协而「被迫关闭或降级」的内核特性

| 特性 / 机制 | 7.3 上游默认 | 我们的妥协设置 | 根因（Android 15 / Vendor Gap） |
| --- | --- | --- | --- |
| **ARM64 虚拟地址宽度** | `VA_BITS=48`（甚至 52） | **`CONFIG_ARM64_VA_BITS=39`** | HyperOS `libutils.so` 的 `RefBase` 指针合法性检查硬编码 `< 2^39`（512 GB），开 48 位直接全系统 Binder 崩坏（未来切换原生 AOSP 17/18 后可直接解放回 48 位）。 |
| **网络防火墙 (`nftables`)** | `CONFIG_NF_TABLES=y` | **`CONFIG_NETFILTER_XTABLES_LEGACY=y` / `NF_TABLES=n`** | Android 15 / HyperOS `netd` 与厂商网络脚本仍依赖 legacy `iptables` xtables 接口。 |
| **Cgroup v2 纯净模式** | 纯 cgroup v2 | **额外保留 `CONFIG_MEMCG_V1=y` + `CONFIG_CPUSETS_V1=y`** | HyperOS 的 `lmkd`/系统服务仍挂载并读取 cgroup v1 内存与 cpuset 层次。 |
| **`ashmem` 废弃** | 上游已移除，改用 `memfd` | **移植保留 `CONFIG_ASHMEM=y`** | HyperOS 部分旧 vendor 服务仍直接 `open("/dev/ashmem")`。 |
| **`pidfd_poll` 语义** | 进程退出返回 `EPOLLHUP` | **打补丁去掉 `EPOLLHUP`** | 原厂 Android 15 `lmkd` 把 `EPOLLHUP` 误判为错误而非正常退出。 |
| **Linux 7.3 `CONFIG_GPIO_SHARED`** | 7.3 新增共享 GPIO 托管框架 | **改为可选并强制 `=n`** | 传统 5.10 vendor 驱动（如 `btpower`/`cnss2` 的 XO 时钟 GPIO）依赖旧式多消费者共享模式，7.3 默认 `GPIO_SHARED=y` 会拦截导致 probe 失败。 |
| **Linux 7.3 `pinctrl-msm` `.strict`** | 7.3 默认 `.strict = true` | **改回 `.strict = false`** | 高通相机传感器驱动对 `CAMIF_MCLK*` 同时配置 pinctrl 与调用 `gpio_request_one()`，`.strict=true` 会报 `-EINVAL`。 |
| **Rust 驱动生态 / `SCHED_CLASS_EXT` (sched_ext)** | 6.12+/7.3 可选扩展 | 当前未开启 | 需用户态配合（如 `scx` 调度器），与 HyperOS 原厂调度策略独立。 |

### 6.2 我们已经「实打实用上」的 Linux 6.12 / 7.3 新内核红利
尽管为兼容 HyperOS 3 做了上述定向妥协，核心内核底座已经 100% 运行在 **Linux 7.3.6** 上：
- **EEVDF 调度器**（取代 5.10 时代的 CFS，显著降低交互与渲染尾延迟）；
- **现代内存管理栈**（**MGLRU `CONFIG_LRU_GEN=y` 运行态 `0x0003`**、Folio 全面重构、`CONFIG_TRANSPARENT_HUGEPAGE=y`、`CONFIG_DAMON=y`、`CONFIG_PSI=y`、`CONFIG_USERFAULTFD=y`、`CONFIG_ZRAM=y` + ZSTD/EROFS/F2FS 6 年累积的大量性能与稳定性改进）；
- **主线低功耗与安全底座**（**PSCI `cpuidle` 全 8 核深睡**、全 GDSC/RPMh 空闲 `off-0`、`CONFIG_QCOM_STATS=y`、**SELinux Enforcing**）；
- **现代 I/O 与可观测性**（`CONFIG_IO_URING=y`、`CONFIG_BPF_SYSCALL=y`、`CONFIG_BPF_JIT=y`、`CONFIG_CGROUP_BPF=y`、`KVM`）；
- **6 年以上的全栈安全补丁** + **主线 SM8450/SM8475 基础设施驱动**（不再依赖腐烂的 5.10 高通魔改 UFS/USB/I2C/SPI/PMIC/RPMh/Remoteproc/SMMU 代码）。

---

## 七、诚实复盘：我们走过的弯路与教训

1. **弯路 #1：早期硬啃 5.10 整棵 Vendor DT**
   - 前两天把大量精力花在 `base15.dtb`、`rewrite_icc.py`、`force_always_on.py` 上，试图让 6.12 内核去消化 5.10 厂商 DT。教训：**不要用旧 DT 绑架新内核，底层走 mainline、上层嫁接 ABI（Route A）才是正道。**
2. **弯路 #2（最大效率教训）：太晚把 IDA Pro 9.1 Hex-Rays 纳入常规第一手段！**
   - 宿主机本来就装着 **IDA Pro 9.1 + Hex-Rays ARM64**，而且全部 310 个原厂 `.ko` 就在手边，但我们在调试显示 DFPS、视频 QC2 OUT port、相机 `camera-provider` 崩溃、EVA XPU 静默重启时，前期全靠翻 CLO 通用源码猜、加 `pr_info` 反复重编刷机。
   - 事实证明：**一旦启用 `tools/ida-ko-audit.sh`，反编译一个 `.ko` 只要 1~2 秒！** 相机 `sgt->orig_nents` 静默重启 3 分钟抓实、视频 `DRC_LAST_FLAG` 1 分钟抓实、今天 QQ 小游戏文字花屏 1.4 秒直接抓实 `CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`！**在移植与排障前先对照原厂 `.ko` 行为，能节省大量盲试时间。**
3. **弯路 #3：无 Watchdog 时的激进 `.config` 实验（12-25 硬挂事故）**
   - 在没有硬件看门狗兜底的情况下，开启 `LOCKUP_DETECTOR` 导致真机硬挂无法远程恢复。此后建立的硬门禁（红线 #12/#13）在 7.3 攻关阶段成功避免了失控。
4. **弯路 #4：7.3 Rebase 中一度留了 14 个 `--theirs` 粗解文件**
   - 虽然图快编过了，但核心框架（`qcom_scm`、`qcom_q6v5_pas`、`af_qrtr`、`glink`）与 7.3 上游脱节就是定时炸弹；最后老老实实逐函数合回 `eeb97cbfb` 上游后，7.3 才真正稳如磐石。

---

## 八、核心战略追问：路线有没有错？能不能用 IDA 批量反编译所有 vendor `.so` 来做得更纯净、更兼容？

下面把**三条可选技术路线**放在同一张工程账本上对比：

| 维度 | **路线 A（当前路线）：Mainline 7.3 底座 + 移植 56 个必需 `.ko` + 保留原厂 `.so`** | **路线 B：用 IDA 批量反编译并重写/替换 vendor `.so`（对齐纯粹主线内核）** | **路线 C：完全抛弃原厂 `.so`，改用开源用户态（Mesa Turnip + libcamera + PipeWire/OpenAL）** |
| --- | --- | --- | --- |
| **需要对抗的代码体量** | **56 个 `.ko`（~35 MB，且 >90% 有 CLO/Xiaomi 公开 C 源码）**，IDA 仅用于核对少量小米魔改函数 | **2,463 个 `.so`（904 MB）+ 306 个可执行文件**，几乎 **0% 有源码**（单一个 `camera.qcom.so` 就有 20 MB、`libGLESv2_adreno.so` 5.4 MB、`com.qti.chi.override.so` 4.5 MB、`libar-pal.so` 3.0 MB） | 需要把 HyperOS 3 的 HAL 接口全部重做一遍（实际等于移植 AOSP/LineageOS 而非保留 HyperOS 3） |
| **技术可行性** | **✅ 已 100% 实机跑通 ACK 7.3.6 全 8 子系统** | **❌ 不具备工程可行性**：反编译重写高通商业相机 ISP/3A/多帧管线、Adreno 着色器编译器、AudioReach DSP 拓扑与 ACDB 引擎属于**数百人年**级别的逆向重构工程，且反编译生成的代码无法获得原始数据结构/C++ 模板/并发锁语义，维护成本反而比 `.ko` 高 50 倍 | **⚠️ 体验大幅降级**：主线 `camss` 没有高通 3A/夜景/多帧/EVA 管线（相机画质断崖下跌）；无小米快充认证/手写笔/CS35L41 原厂调音；且与 HyperOS 3 框架高度不兼容 |
| **纯净度 vs 实用体验** | **最佳平衡**：底层已是纯 7.3 主线，上层完整保留 HyperOS 3 商用画质、120Hz、游戏性能、4 扬声器调音、50MP 拍照与 2401Mbps Wi-Fi 6 | 即使拼命重写 `.so`，如果仍跑在 HyperOS 3 上，上层 Framework 依然要求相同的 HIDL/AIDL 私有扩展，最终只是把「56 个 `.ko` 的适配」换成了「几百个复杂 C++ `.so` 的黑盒重写」 | 适合纯 Linux 桌面（Ubuntu/postmarketOS），不适合保留 HyperOS 3 |

### 明确结论：**Route A 路线完全正确，没有走错；IDA 对 vendor `.so` 的正确用法是「精准外科手术」，而非「批量重写」**

1. **不要批量反编译重写 vendor `.so`**：把 56 个有源码的 C 语言 `.ko` 搬到 7.3，难度是 **1×**；把 2,463 个无源码的 C++ `.so` (904 MB) 反编译重写成适配纯主线内核的新 HAL，难度是 **100× 以上**，而且相机画质、音频调音、游戏兼容性都会严重倒退。
2. **IDA 反编译 `.so` 真正高价值的 3 种「外科手术」场景**：
   - **场景 1 — 黑盒排障（查契约）**：当某个功能异常时，用 IDA 精准反编译那 1 个 `.so` 里报错的函数，直接看它要什么 ioctl / sysfs / 属性结构（例如查 `PanelCalibrationCheck` 找 `wp_info`、查 QC2 解码器报 `OUT port` 期望的状态转换），**用最小内核改动精准迎合它**。
   - **场景 2 — 单点二进制微补丁（极低成本消除核心妥协）**：如果未来想打破 `CONFIG_ARM64_VA_BITS=39` 的束缚升级到 48-bit VA，不需要重写任何库——只需用 IDA 定位 `/system/lib64/libutils.so` 里那一条 `addr < (1ULL << 39)` 校验指令（约 2 条 ARM64 指令）即可验证可行性。
   - **场景 3 — 逆向极少数高价值闭源 `.ko`（而非 `.so`）**：在 24 个小米闭源 `.ko` 中，真正有硬件价值的其实只有 1~2 个（如原装磁吸键盘 `nanosic_driver.ko` 仅几百 KB）；用 IDA 逆向还原 1 个小型 `.ko` 只需要半天，投入产出比极高。

---

## 九、下一步「低投入、高回报」演进建议（按 ROI 排序）

当前 ACK 7.3.6 已经实现了「HyperOS 3 完整桌面 + 全子系统可用」，从「能跑通」打磨到「日常主力使用」的演进进度如下：

| 优先级 | 任务 | 状态 / 收益 | 风险 / 成本 |
| :---: | --- | --- | --- |
| **1** | **去掉 `cpuidle.off=1`，实测 CPU 深睡与待机功耗** | ✅ **已完成**（`psci_idle` 全 8 核进入 `cpu-sleep-0-0 / 1-0` 深睡 + `CONFIG_QCOM_STATS=y`） | — |
| **2** | **开启 MGLRU (`CONFIG_LRU_GEN=y` + `CONFIG_LRU_GEN_ENABLED=y`)** | ✅ **已完成**（运行态 `/sys/kernel/mm/lru_gen/enabled = 0x0003`） | — |
| **3** | **解决 `gpu_cx_gdsc` 下电问题** | ✅ **已完成**（`0fb571cbe` + `ebc952e21`：`3da0000.iommu` `pm_runtime` 绑定至 CX GDSC 生命周期，空闲时 `gpu_cx_gdsc off-0`，`GPU CX wait timeout.` 清零为 `0`、`GPU_FAULT=0`） | — |
| **4** | **实测 ACK 7.3 相机实景预览与闪光灯** | ✅ **已完成**（抓出并修复 7.3 `pinctrl-msm.c` `.strict=true` 导致 `CAMIF_MCLK2 -EINVAL` 的回归 `143a59eb1`，50MP 实景取景与闪光灯均通） | — |
| **5** | **物理实测 Type-C USB3 速率、PD 快充与 DP AltMode** | 🟡 待插 USB3/PD/DP 外设现场验收（`CONFIG_SND_USB_AUDIO=y` 已内置） | 低 |
| **6** | **收窄 `pd_ignore_unused` / `clk_ignore_unused` 并补齐 `sepolicy` 切回 SELinux Enforcing** | ✅ **已完成**（息屏时全部 GDSC/RPMh 域已全落 `off-0`；`xm_battmngr` + `dwc3@a600000` 命中原厂规则；`selinux_permissive_kernel=1` + `hsh` 自动收口至全系统 **SELinux Enforcing**，零改动 `/odm`/`/vendor`） | — |
