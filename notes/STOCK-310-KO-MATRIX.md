# Xiaomi Pad 6 Pro (`liuqin` / SM8475) 原厂 310 个 `.ko` 全景对照矩阵

> 更新日期：2026-12-27 ｜ 对比基线：原厂 HyperOS 3 / Android 15 (`5.10.x` `/vendor_dlkm/lib/modules/*.ko`, 310 个) vs 当前已验证 **ACK 7.3.6 (`7.3.6-g0065ac91a791`)**（310 模块 IDA 审计 20/20 P1 全部清零）。

## 1. 分类统计汇总（310 / 310 全覆盖）

| 类别 | 数量 | 说明 |
| --- | ---: | --- |
| ⏭️ 未移植 (无该硬件/异平台/旧架构) | **63** | 其他 SoC（diwali/parrot）、无指纹/无震动马达/无基带/AMOLED 等 |
| ⏭️ 未移植 (高通调试/统计/诊断) | **52** | CoreSight/STM/QDSS/DCC/LLCC PMU/休眠统计等（仅调试用） |
| ✅ 已移植并打包加载 (.ko) | **51** | 直接同名移植并打入 `boot-desktop-ack73.img` 运行（+5 个主线同名替代/配套模块 = 共 56 个已加载 `.ko`） |
| 🔄 内置替代 (=y) | **41** | 由 ACK 7.3 mainline 驱动直接内置替代（时钟/UFS/USB/I2C/GPI/PMIC/GLINK/Remoteproc/QRTR/zram 等） |
| 🟡 已编未打包 (高通温控/调频/低功耗) | **25** | 源码已在 `src/ack-7.3` 编通（含 `qti-adc-tm`/`bcl_soc`/`msm_lmh_dcvs` 等），当前走主线温控/调频，中后期可按需加载 |
| ⛔ 未移植 (小米私有/无公开源码) | **22** | 小米墓碑 (`millet_*`)、游戏加速 (`migt`)、磁吸键盘 (`nanosic_driver`) 等（注：`xiaomi_touch` 与 `mi_thermal_interface` 已按 IDA 规格自研内置 `=y`） |
| 🟡 已编未打包 (辅助外设/服务) | **17** | 如 `snd-usb-audio-qmi.ko`（Type-C USB 数字耳机卸载）、`qcom-i2c-pmic.ko` 等，按需打包 |
| ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | **15** | 蜂窝基带数据加速通道（Wi-Fi 版平板无基带） |
| ⏭️ 未移植 (已编过，Gunyah 虚拟化) | **7** | Gunyah Hypervisor / TrustVM（普通桌面无需） |
| ⏭️ 未移植 (已编过，MHI 设备侧) | **6** | MHI Endpoint/Modem 控制（本机 WLAN 用主机侧 `mhi.ko`） |
| ✅ 内置 (=y) | **7** | `msm_kgsl` (GPU)、`btpower` (BT)、`nt36532_touch` (触控/手写笔)、`qseecom-mod` (TEE)、`smcinvoke_mod` (`/dev/smcinvoke`)、`mi_thermal_interface` (`thermal_message`/`power_save`)、`xiaomi_touch` (`/dev/xiaomi-touch`) 已移植并编入内核 |
| 🔄 同名替代 (.ko) | **2** | `spi-msm-geni.ko` → `spi-geni-qcom.ko`、`fsa4480-i2c.ko` → `fsa4480.ko` |
| ✅ 内置替代 (=y) | **1** | `panel_event_notifier.ko` → 原厂 `panel_event_notifier.c` 内置 `=y`（`CONFIG_QCOM_PANEL_EVENT_NOTIFIER=y`） |
| 🔄 未启用 | **1** | `qcom_soc_wdt.ko`（SM8475 TZ 禁非安全 APPS WDT） |
| **合计（原厂 `/vendor_dlkm` 模块）** | **310** | **310 / 310 完整覆盖，0 遗漏** |

### 补充：当前 ACK 7.3.6 镜像额外打包的 5 个主线配套 `.ko`（与上述 51 个同名模块共同构成 56 个已加载 `.ko`）

| 模块 | 来源 | 作用 |
| --- | --- | --- |
| `fsa4480.ko` | mainline 7.3 + vendor 音频路由补丁 | 替代原厂 `fsa4480-i2c.ko`，Type-C USB/模拟音频开关 |
| `spi-geni-qcom.ko` | mainline 7.3 | 替代原厂 `spi-msm-geni.ko`，QUPv3 GENI SPI（供 NT36532 触控） |
| `qcom_dma_heaps.ko` | qcom-msm-5.10 移植 + 6.12/7.3 `hyp_assign` 适配 | 提供 `/dev/dma_heap/qcom,system` 等高通安全/非安全 DMA-Heap（原厂为内置 `=y`） |
| `cfg80211.ko` | ACK 7.3 主线 | Wi-Fi 802.11 配置层（编成模块供 `qca_cld3_qca6490.ko` 使用） |
| `crc8.ko` | ACK 7.3 主线 | CRC8 校验库（`qca_cld3_qca6490.ko` 依赖） |

---

## 2. 全部 310 个原厂 `.ko` 逐项清单

| # | 原厂模块名 | 大小 | License | 当前状态 | 源码来源 | 具体作用 | 后续是否仍需移植 |
| ---: | --- | ---: | --- | --- | --- | --- | --- |
| 1 | `adsp_loader_dlkm.ko` | 22K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 旧式音频 ADSP 加载器（主线由 remoteproc 统一拉起） | 无需（无此硬件/非本平台） |
| 2 | `adsp_sleepmon.ko` | 51K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | ADSP 睡眠监控 | 暂无需 |
| 3 | `altmode-glink.ko` | 33K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 pmic_glink_altmode | USB Type-C DP AltMode GLINK 桥接 | 由主线接管 |
| 4 | `atmel_mxt_ts.ko` | 74K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | Atmel 触控芯片，Pad 6 Pro 为 NT36532 | 无需（无此硬件/非本平台） |
| 5 | `audio_pkt_dlkm.ko` | 38K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | 音频 GLINK 数据包驱动 | 运行中 |
| 6 | `audio_prm_dlkm.ko` | 23K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | 音频时钟/电源资源代理 (PRM) | 运行中 |
| 7 | `audpkt_ion_dlkm.ko` | 33K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | 音频 DMA-Buf 共享内存映射 | 运行中 |
| 8 | `aw882xx_dlkm.ko` | 354K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 艾为功放，Pad 6 Pro 为 4×CS35L41 | 无需（无此硬件/非本平台） |
| 9 | `bam_dma.ko` | 57K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 旧式 BAM DMA（非 QUPv3 主通路） | 无需（无此硬件/非本平台） |
| 10 | `bcl_soc.ko` | 18K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 11 | `binder_gki.ko` | 27K | GPL | 🔄 内置替代 (=y) | mainline 7.3 android binder | Android Binder IPC（主线内置） | 由主线接管 |
| 12 | `binder_prio.ko` | 14K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米/高通 Binder 线程优先级继承优化 | 按需逆向或永久跳过 |
| 13 | `binderinfo.ko` | 12K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米 Binder 事务统计信息导出 | 按需逆向或永久跳过 |
| 14 | `block2mtd.ko` | 27K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 块设备模拟 MTD（测试/日志用） | 无需（无此硬件/非本平台） |
| 15 | `boot_stats.ko` | 15K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 16 | `bt_fm_slim.ko` | 46K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SLIMbus BT/FM，本机走 UART ttyHS0 | 无需（无此硬件/非本平台） |
| 17 | `btpower.ko` | 55K | GPL v2 | ✅ 内置 (=y) | qcom-msm-5.10 + IDA 核对 | QCA6490 蓝牙电源/GPIO/XO 时钟控制 (/dev/btpower) | 运行中 |
| 18 | `camcc-diwali.ko` | 137K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SM7450 (Diwali) 相机时钟，非本机 SM8475 | 无需（无此硬件/非本平台） |
| 19 | `camcc-waipio.ko` | 179K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 + SM8475 适配 | SM8475 相机时钟与 GDSC 控制器 (camcc-sm8450) | 由主线接管 |
| 20 | `camera.ko` | 6409K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO camera-kernel + IDA parklens/ISP/KMD 修复 | Spectra Titan 680 相机全栈 (前后摄 50MP/20MP + 景深) | 运行中 |
| 21 | `cameralog.ko` | 25K | GPL v2 | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米相机内核调试日志通道 | 按需逆向或永久跳过 |
| 22 | `cdsp-loader.ko` | 17K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 旧式 CDSP 加载器（主线由 remoteproc 统一拉起） | 无需（无此硬件/非本平台） |
| 23 | `cdsprm.ko` | 61K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | CDSP 资源管理器（可选优化） | 无需（无此硬件/非本平台） |
| 24 | `charger-ulog-glink.ko` | 27K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 25 | `chipreg.ko` | 14K | GPL | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | 通用芯片寄存器读写 | 暂无需 |
| 26 | `cnss2.ko` | 975K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 + IPCR/PCIe 适配 | QCA6490 (WCN6855) PCIe Wi-Fi 平台管理驱动 | 运行中 |
| 27 | `cnss_nl.ko` | 15K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | CNSS Generic Netlink 通知 | 运行中 |
| 28 | `cnss_plat_ipc_qmi_svc.ko` | 56K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | CNSS 平台 QMI IPC 服务 | 运行中 |
| 29 | `cnss_prealloc.ko` | 18K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 + slab 归属修复 | WLAN 大块内存预分配池 | 运行中 |
| 30 | `cnss_utils.ko` | 32K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | WLAN MAC 地址/配置工具库 | 运行中 |
| 31 | `core_hang_detect.ko` | 24K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 32 | `coresight-csr.ko` | 45K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 33 | `coresight-cti.ko` | 119K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 34 | `coresight-dummy.ko` | 15K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 35 | `coresight-funnel.ko` | 31K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 36 | `coresight-hwevent.ko` | 19K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 37 | `coresight-remote-etm.ko` | 20K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 38 | `coresight-replicator.ko` | 32K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 39 | `coresight-stm.ko` | 48K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 40 | `coresight-tgu.ko` | 23K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 41 | `coresight-tmc.ko` | 169K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 42 | `coresight-tpda.ko` | 40K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 43 | `coresight-tpdm.ko` | 184K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 44 | `coresight.ko` | 102K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 45 | `cpq.ko` | 45K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米/高通定制命令队列或网络加速闭源模块 | 按需逆向或永久跳过 |
| 46 | `cpu_voltage_cooling.ko` | 21K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 47 | `cs35l41_dlkm.ko` | 989K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar + 小米 4×CS35L41 补丁 | 4 颗 Cirrus Logic CS35L41 外放智能功放 + Halo DSP | 运行中 |
| 48 | `dcc_v2.ko` | 77K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 49 | `ddr_cdev.ko` | 15K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 50 | `debugcc-diwali.ko` | 96K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SM7450 调试时钟，非本机 | 无需（无此硬件/非本平台） |
| 51 | `debugcc-waipio.ko` | 44K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 调试时钟测量工具，生产无需 | 无需（无此硬件/非本平台） |
| 52 | `dwc3-msm.ko` | 274K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 dwc3-qcom | USB3 DWC3 控制器（7.3 扁平化为 a600000.usb） | 由主线接管 |
| 53 | `ehset.ko` | 13K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | USB-IF 电气合规测试驱动 | 无需（无此硬件/非本平台） |
| 54 | `ep_pcie_drv.ko` | 373K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | PCIe Endpoint 模式（本机为 RC 主机） | 无需（无此硬件/非本平台） |
| 55 | `eud.ko` | 43K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 56 | `extend_reclaim.ko` | 16K | GPL | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 57 | `f_fs_ipc_log.ko` | 61K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 58 | `focaltech_fts.ko` | 204K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 汇顶/敦泰触控，非本机 | 无需（无此硬件/非本平台） |
| 59 | `fpc1552.ko` | 51K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | FPC 指纹传感器，Pad 6 Pro 无指纹 | 无需（无此硬件/非本平台） |
| 60 | `frpc-adsprpc.ko` | 805K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 + IDA SSR 修复 | FastRPC (/dev/adsprpc-smd) 与 ADSP/CDSP/SLPI 通信 | 运行中 |
| 61 | `fsa4480-i2c.ko` | 23K | GPL v2 | 🔄 同名替代 (.ko) | mainline 7.3 fsa4480.ko + vendor 补丁 | Type-C 音频/USB 模拟开关（打包为 fsa4480.ko；模拟耳机路由已补） | 由主线接管 |
| 62 | `gh_irq_lend.ko` | 25K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 63 | `gh_mem_notifier.ko` | 14K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 64 | `gh_virtio_backend.ko` | 96K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 65 | `glink_pkt.ko` | 63K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | 用户态 /dev/glinkpkt 字符设备 | 暂无需 |
| 66 | `glink_probe.ko` | 22K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | GLINK 探测辅助 | 暂无需 |
| 67 | `goodix_health.ko` | 59K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 汇顶健康/指纹传感器，非本机 | 无需（无此硬件/非本平台） |
| 68 | `gpi.ko` | 116K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_gpi_dma | QUPv3 GPI DMA 引擎 | 由主线接管 |
| 69 | `gplaf_scmi.ko` | 10K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 70 | `gplaf_vendor.ko` | 14K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 71 | `gpr_dlkm.ko` | 36K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | AudioReach GPR (Generic Packet Router) 协议层 | 运行中 |
| 72 | `gpucc-diwali.ko` | 40K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SM7450 GPU 时钟，非本机 | 无需（无此硬件/非本平台） |
| 73 | `gpucc-waipio.ko` | 53K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 + yzddmr6 SM8475 | SM8475 GPU 时钟与 GDSC 控制器 (gpucc-sm8450) | 由主线接管 |
| 74 | `gsim.ko` | 528K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 75 | `guestvm_loader.ko` | 28K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 76 | `hardwareinfo.ko` | 21K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米硬件型号信息节点（/proc/hardwareinfo） | 按需逆向或永久跳过 |
| 77 | `hdcp_qseecom.ko` | 50K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | DP/HDMI HDCP 版权保护加密通道（未做 DP 输出） | 无需（无此硬件/非本平台） |
| 78 | `hdmi_dlkm.ko` | 36K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 外接 HDMI 音频，非本机主通路 | 无需（无此硬件/非本平台） |
| 79 | `heap_mem_ext_v01.ko` | 12K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | Modem QMI 扩展内存请求，无 Modem | 无需（无此硬件/非本平台） |
| 80 | `hung_task_enh.ko` | 17K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 81 | `hvc_gunyah.ko` | 20K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 82 | `hwmon.ko` | 59K | GPL | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | Linux hwmon 框架（主线内置 =y） | 暂无需 |
| 83 | `hyp_core_ctl.ko` | 85K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 84 | `i2c-msm-geni.ko` | 109K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 i2c-qcom-geni | QUPv3 GENI I2C 总线控制器 | 由主线接管 |
| 85 | `i3c-master-msm-geni.ko` | 81K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | QUPv3 I3C 控制器（本机主要用 I2C/SPI） | 暂无需 |
| 86 | `icc-test.ko` | 15K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 87 | `icnss2.ko` | 415K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 集成 Wi-Fi (SNOC)，本机为 PCIe 外挂 cnss2 | 无需（无此硬件/非本平台） |
| 88 | `ipa_clientsm.ko` | 721K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 89 | `ipa_fmwk.ko` | 215K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 90 | `ipam.ko` | 5276K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 91 | `ipanetm.ko` | 11K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 92 | `ir-spi.ko` | 24K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SPI 红外发射器，Pad 6 Pro 无红外 | 无需（无此硬件/非本平台） |
| 93 | `leds-qpnp-vibrator-ldo.ko` | 24K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | LDO 震动马达，Pad 6 Pro 无震动马达 | 无需（无此硬件/非本平台） |
| 94 | `leds-qti-flash.ko` | 55K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 + PM8350C DT 补全 | PM8350C 相机闪光灯/手电筒驱动 | 运行中 |
| 95 | `leds-qti-tri-led.ko` | 24K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 三色呼吸灯，Pad 6 Pro 无 | 无需（无此硬件/非本平台） |
| 96 | `llcc_perfmon.ko` | 62K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (已编未打) | LLCC 系统缓存性能计数器 (PMU) | 无需（仅性能调试用） |
| 97 | `lpass_cdc_dlkm.ko` | 126K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS 内部数字音频核心 | 运行中 |
| 98 | `lpass_cdc_rx_macro_dlkm.ko` | 239K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS RX 下行音频宏单元 | 运行中 |
| 99 | `lpass_cdc_tx_macro_dlkm.ko` | 152K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS TX 麦克风上行宏单元 | 运行中 |
| 100 | `lpass_cdc_va_macro_dlkm.ko` | 127K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS VA 语音唤醒/数字麦宏单元 | 运行中 |
| 101 | `lpass_cdc_wsa2_macro_dlkm.ko` | 147K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS WSA2 功放宏单元 | 运行中 |
| 102 | `lpass_cdc_wsa_macro_dlkm.ko` | 147K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS WSA1 功放宏单元 | 运行中 |
| 103 | `lt9611uxc.ko` | 80K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 龙迅 DSI→HDMI 桥片，非本机 | 无需（无此硬件/非本平台） |
| 104 | `lvstest.ko` | 25K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | USB Link Layer 测试驱动 | 无需（无此硬件/非本平台） |
| 105 | `lzo-rle.ko` | 15K | GPL | 🔄 内置替代 (=y) | mainline 7.3 lzo-rle | LZO-RLE 压缩算法（zram 使用） | 由主线接管 |
| 106 | `lzo.ko` | 15K | GPL | 🔄 内置替代 (=y) | mainline 7.3 lzo | LZO 压缩算法 | 由主线接管 |
| 107 | `machine_dlkm.ko` | 152K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar + TERTIARY TDM/Type-C 补丁 | waipio-mtp-snd-card 声卡板级驱动 | 运行中 |
| 108 | `mbhc_dlkm.ko` | 132K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar + IDA 补丁 | 耳机插拔/按键检测 (MBHC) | 运行中 |
| 109 | `mdt_loader.ko` | 19K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_mdt_loader | ELF/MDT 固件段加载器 | 由主线接管 |
| 110 | `memlat.ko` | 82K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 111 | `mhi.ko` | 236K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 (vendor MHI) | Modem Host Interface over PCIe（供 QCA6490） | 运行中 |
| 112 | `mhi_cntrl_qcom.ko` | 80K | GPL v2 | ⏭️ 未移植 (已编过，MHI 设备侧) | qcom-msm-5.10 (已编未打) | MHI Endpoint/多路 Modem 控制驱动（本机用 mhi.ko 主机侧） | 无需 |
| 113 | `mhi_dev_drv.ko` | 533K | GPL v2 | ⏭️ 未移植 (已编过，MHI 设备侧) | qcom-msm-5.10 (已编未打) | MHI Endpoint/多路 Modem 控制驱动（本机用 mhi.ko 主机侧） | 无需 |
| 114 | `mhi_dev_dtr.ko` | 22K | GPL v2 | ⏭️ 未移植 (已编过，MHI 设备侧) | qcom-msm-5.10 (已编未打) | MHI Endpoint/多路 Modem 控制驱动（本机用 mhi.ko 主机侧） | 无需 |
| 115 | `mhi_dev_net.ko` | 38K | GPL v2 | ⏭️ 未移植 (已编过，MHI 设备侧) | qcom-msm-5.10 (已编未打) | MHI Endpoint/多路 Modem 控制驱动（本机用 mhi.ko 主机侧） | 无需 |
| 116 | `mhi_dev_netdev.ko` | 53K | GPL v2 | ⏭️ 未移植 (已编过，MHI 设备侧) | qcom-msm-5.10 (已编未打) | MHI Endpoint/多路 Modem 控制驱动（本机用 mhi.ko 主机侧） | 无需 |
| 117 | `mhi_dev_uci.ko` | 46K | GPL v2 | ⏭️ 未移植 (已编过，MHI 设备侧) | qcom-msm-5.10 (已编未打) | MHI Endpoint/多路 Modem 控制驱动（本机用 mhi.ko 主机侧） | 无需 |
| 118 | `mi_cnss_statistic.ko` | 15K | GPL v2 | ✅ 已移植并打包加载 (.ko) | xiaomi-liuqin-t-oss | 小米 Wi-Fi 统计 Netlink 模块 | 运行中 |
| 119 | `mi_freqwdg.ko` | 36K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米 CPU 频率看门狗/调度监控 | 按需逆向或永久跳过 |
| 120 | `mi_mempool.ko` | 52K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米自定义内存池加速 | 按需逆向或永久跳过 |
| 121 | `mi_thermal_interface.ko` | 57K | GPL v2 | ✅ 已移植并内置 (=y) | 按 IDA 规格重写 (`drivers/thermal/mi_thermal_interface.c`) | 小米温控 sysfs 接口 (`/sys/class/thermal/thermal_message` 24 属性 + `power_save` 2 属性) | 已验证运行中 (`0065ac91a`) |
| 122 | `microdump_collector.ko` | 20K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 123 | `migt.ko` | 114K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米游戏加速 (MI Game Turbo) 调度器钩子 | 按需逆向或永久跳过 |
| 124 | `miicmpfilter.ko` | 17K | GPL v2 | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米 ICMP 网络包过滤 | 按需逆向或永久跳过 |
| 125 | `millet_binder.ko` | 26K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米墓碑冻结机制 — Binder 拦截唤醒通知 | 按需逆向或永久跳过 |
| 126 | `millet_core.ko` | 37K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米墓碑冻结机制 — 核心 Netlink 框架 | 按需逆向或永久跳过 |
| 127 | `millet_hs.ko` | 12K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米墓碑冻结机制 — 握手/心跳检测 | 按需逆向或永久跳过 |
| 128 | `millet_oem_cgroup.ko` | 12K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米墓碑冻结机制 — OEM cgroup 挂钩 | 按需逆向或永久跳过 |
| 129 | `millet_pkg.ko` | 18K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米墓碑冻结机制 — 网络包唤醒拦截 | 按需逆向或永久跳过 |
| 130 | `millet_sig.ko` | 14K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米墓碑冻结机制 — 信号拦截唤醒通知 | 按需逆向或永久跳过 |
| 131 | `minet.ko` | 31K | GPL v2 | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米网络加速/流控统计模块（hsh 已停 minetd 防噪音） | 按需逆向或永久跳过 |
| 132 | `miwill.ko` | 102K | GPL v2 | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米多网融合/双 Wi-Fi 加速框架 | 按需逆向或永久跳过 |
| 133 | `miwill_mode_redudancy.ko` | 19K | GPL v2 | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米多网冗余发包模式 | 按需逆向或永久跳过 |
| 134 | `mmhardware_sysfs.ko` | 17K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米多媒体硬件信息 sysfs 节点（已在树里编过） | 按需逆向或永久跳过 |
| 135 | `mmrm_test_module.ko` | 128K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | MMRM 单元测试模块 | 无需（无此硬件/非本平台） |
| 136 | `msm-cvp.ko` | 797K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 旧代 CVP 视觉加速器，SM8475 用 msm-eva | 无需（无此硬件/非本平台） |
| 137 | `msm-eva.ko` | 867K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO eva-kernel + IDA orig_nents/hyp_assign 修复 | EVA 计算机视觉加速器 (/dev/cvp, 相机降噪/防抖) | 运行中 |
| 138 | `msm-mmrm.ko` | 93K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 多媒体时钟频率仲裁器（多路视频/相机并发高负载仲裁，IDA 审计评估为唯一 P1 可选） | P1 可选（多路并发优化） |
| 139 | `msm_drm.ko` | 5323K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO display-drivers + 小米 DFPS/ESD/背光补丁 | 显示核心 (SDE + 双 DSI 1800×2880@120Hz DSC + DP) | 运行中 |
| 140 | `msm_ext_display.ko` | 25K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 外接 DP 音频协同（DP AltMode 音频未测） | 无需（无此硬件/非本平台） |
| 141 | `msm_kgsl.ko` | 2749K | GPL v2 | ✅ 内置 (=y) | xiaomi-liuqin-t-oss + IDA 对齐 | Adreno 730v3 GPU 驱动 (/dev/kgsl-3d0) + GMU + I/O 一致性 | 运行中 |
| 142 | `msm_lmh_dcvs.ko` | 25K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 143 | `msm_memshare.ko` | 33K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | Modem 共享内存分配，Wi-Fi 平板无 Modem | 无需（无此硬件/非本平台） |
| 144 | `msm_performance.ko` | 88K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 145 | `msm_rng.ko` | 27K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom-rng | 硬件随机数发生器 | 由主线接管 |
| 146 | `msm_sharedmem.ko` | 15K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | UIO 共享内存映射 | 暂无需 |
| 147 | `msm_show_epoch.ko` | 10K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 148 | `msm_show_resume_irq.ko` | 17K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 149 | `msm_sysstats.ko` | 39K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 150 | `msm_video.ko` | 1306K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO video-driver + IDA DRC/7.3 vb2 修复 | IRIS2 硬件视频编解码 (/dev/video32,33, C2 AVC/HEVC) | 运行中 |
| 151 | `mtd.ko` | 163K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | MTD 子系统（UFS 设备无需） | 无需（无此硬件/非本平台） |
| 152 | `mtd_blkdevs.ko` | 36K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | MTD 块设备层 | 无需（无此硬件/非本平台） |
| 153 | `mtdblock.ko` | 17K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | MTD 块映射 | 无需（无此硬件/非本平台） |
| 154 | `mtdoops.ko` | 34K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | MTD 崩溃记录（本机用 pstore/ramoops） | 无需（无此硬件/非本平台） |
| 155 | `nanosic_driver.ko` | 318K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米磁吸键盘/触控板 MCU 驱动（Nanosic 8030 I2C） | 按需逆向或永久跳过 |
| 156 | `nb7vpq904m.ko` | 50K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | ON Semi USB3 Redriver，非本机 | 无需（无此硬件/非本平台） |
| 157 | `nt36532_touch.ko` | 580K | GPL | ✅ 内置 (=y) | xiaomi-liuqin-t-oss (nt36523) + IDA 补全 | CSOT 屏 Novatek NT36532 SPI 触控与小米手写笔驱动 | 运行中 |
| 158 | `nt36xxx-i2c.ko` | 259K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | I2C 版 Novatek 触控，本机为 SPI 版 nt36532 | 无需（无此硬件/非本平台） |
| 159 | `nvmem_qfprom.ko` | 26K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 nvmem_qfprom | SoC QFPROM 熔丝读取 | 由主线接管 |
| 160 | `ofpart.ko` | 15K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | MTD 分区解析 | 无需（无此硬件/非本平台） |
| 161 | `panel_event_notifier.ko` | 14K | GPL v2 | ✅ 内置替代 (=y) | qcom-msm-5.10 / mainline drm_panel_follower 替代 | 原厂面板开关事件通知；已桥接到 mainline drm_panel_follower | 运行中 |
| 162 | `pci-edma.ko` | 50K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | PCIe eDMA（主要用于外挂 Modem） | 无需（无此硬件/非本平台） |
| 163 | `pci-msm-drv.ko` | 504K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 + 7.3 2-cell iommu-map 修复 | 高通 vendor PCIe RC0 控制器（供 QCA6490） | 运行中 |
| 164 | `pdr_interface.ko` | 29K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 pdr_interface | DSP 保护域重启通知 (PDR) | 由主线接管 |
| 165 | `perf_helper.ko` | 31K | GPL | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 166 | `phy-msm-snps-eusb2.ko` | 43K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 phy-snps-eusb2 | Synopsys eUSB2 PHY（7.3 改名 CONFIG_PHY_SNPS_EUSB2） | 由主线接管 |
| 167 | `phy-msm-snps-hs.ko` | 52K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 phy-qcom-snps-femto-v2 | USB2 HS PHY（本机用 eUSB2） | 由主线接管 |
| 168 | `phy-msm-ssusb-qmp-m81.ko` | 53K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 phy-qcom-qmp-combo + SM8475 表 | USB3 + DP Combo QMP PHY | 由主线接管 |
| 169 | `phy-qcom-emu.ko` | 15K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 高通仿真平台 PHY，非真机 | 无需（无此硬件/非本平台） |
| 170 | `phy-qcom-ufs-qmp-14nm.ko` | 19K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 旧代 14nm UFS PHY，非本机 | 无需（无此硬件/非本平台） |
| 171 | `phy-qcom-ufs-qmp-v3.ko` | 23K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 旧代 v3 UFS PHY，非本机 | 无需（无此硬件/非本平台） |
| 172 | `phy-qcom-ufs-qmp-v4-anarok.ko` | 26K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 其他平台 UFS PHY，非本机 | 无需（无此硬件/非本平台） |
| 173 | `phy-qcom-ufs-qmp-v4-lahaina.ko` | 26K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 phy-qcom-qmp-ufs | UFS QMP PHY | 由主线接管 |
| 174 | `phy-qcom-ufs-qmp-v4-parrot.ko` | 26K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | Parrot 平台 UFS PHY，非本机 | 无需（无此硬件/非本平台） |
| 175 | `pinctrl-spmi-gpio.ko` | 52K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 pinctrl-spmi-gpio | PMIC SPMI GPIO 控制器 | 由主线接管 |
| 176 | `pinctrl-spmi-mpp.ko` | 33K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 pinctrl-spmi-mpp | PMIC SPMI MPP 引脚控制器 | 由主线接管 |
| 177 | `pinctrl_lpi_dlkm.ko` | 43K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | LPASS 低功耗 LPI GPIO pinctrl | 运行中 |
| 178 | `plh_scmi.ko` | 10K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 179 | `plh_vendor.ko` | 15K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 180 | `pm8941-pwrkey.ko` | 28K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 pm8941-pwrkey | PMIC 电源键 / 音量下键输入驱动 | 由主线接管 |
| 181 | `pmic-pon-log.ko` | 25K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 182 | `pmic_glink.ko` | 39K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 pmic_glink | PMIC GLINK 通道（支撑电池/Type-C/UCSI） | 由主线接管 |
| 183 | `policy_engine.ko` | 18K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 184 | `pwm-qti-lpg.ko` | 53K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | PMIC LPG PWM 控制器 | 暂无需 |
| 185 | `q6_dlkm.ko` | 15K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | ADSP 音频状态机公共库 | 运行中 |
| 186 | `q6_notifier_dlkm.ko` | 32K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | 音频子系统 SSR 通知 | 运行中 |
| 187 | `q6_pdr_dlkm.ko` | 12K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | 音频 ADSP PDR 重启监听 | 运行中 |
| 188 | `qbt_handler.ko` | 61K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 高通超声波指纹，Pad 6 Pro 无指纹 | 无需（无此硬件/非本平台） |
| 189 | `qca_cld3_qca6490.ko` | 15543K | Dual BSD/GPL | ✅ 已移植并打包加载 (.ko) | CLO qcacld-3.0 + 7.3 init_dummy_netdev 修复 | QCA6490 Wi-Fi 6 (160MHz 2401Mbps) 全功能驱动 | 运行中 |
| 190 | `qca_cld3_qca6750.ko` | 15421K | Dual BSD/GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | QCA6750 Wi-Fi 驱动，本机为 QCA6490 (WCN6855) | 无需（无此硬件/非本平台） |
| 191 | `qce50.ko` | 171K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | 高通硬件加解密引擎（主线/ARMv8 CE 已覆盖大部分，按需） | 暂无需 |
| 192 | `qcedev-mod.ko` | 510K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | /dev/qce 用户态加密设备（HyperOS 关键走 UFS ICE + QSEECOM） | 暂无需 |
| 193 | `qcom-cpufreq-hw-debug.ko` | 19K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 194 | `qcom-hv-haptics.ko` | 165K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 高压线性马达，Pad 6 Pro 无震动马达 | 无需（无此硬件/非本平台） |
| 195 | `qcom-i2c-pmic.ko` | 35K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | I2C PMIC 封装（如 SMB139x 电荷泵，高功率快充可能相关） | 按需（Type-C USB 音频 / 快充） |
| 196 | `qcom-pon.ko` | 13K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom-pon | PMIC 上电/复位管理 | 由主线接管 |
| 197 | `qcom-spmi-adc5.ko` | 50K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom-spmi-adc5 | PMIC ADC5 温度/电压采样 | 由主线接管 |
| 198 | `qcom-spmi-temp-alarm.ko` | 23K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom-spmi-temp-alarm | PMIC 过温告警 | 由主线接管 |
| 199 | `qcom-vadc-common.ko` | 29K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom-vadc-common | PMIC ADC 换算公共库 | 由主线接管 |
| 200 | `qcom_cpuss_sleep_stats.ko` | 25K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 201 | `qcom_edac.ko` | 18K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 202 | `qcom_esoc.ko` | 175K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 外挂独立 Modem 管理，Wi-Fi 版平板无 Modem | 无需（无此硬件/非本平台） |
| 203 | `qcom_glink.ko` | 86K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_glink | 高通核间通信 GLINK 核心 | 由主线接管 |
| 204 | `qcom_glink_smem.ko` | 19K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_glink_smem | 基于 SMEM 的 GLINK 传输层 | 由主线接管 |
| 205 | `qcom_iommu_debug.ko` | 100K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 206 | `qcom_ipc_lite.ko` | 15K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | 跨子系统轻量级 IPC（Synx 依赖） | 运行中 |
| 207 | `qcom_logbuf_vendor_hooks.ko` | 20K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 208 | `qcom_lpm.ko` | 100K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 209 | `qcom_pil_info.ko` | 17K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_pil_info | IMEM PIL 固件区域信息登记 | 由主线接管 |
| 210 | `qcom_q6v5.ko` | 98K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_q6v5 | Hexagon DSP 公共启动框架 | 由主线接管 |
| 211 | `qcom_q6v5_pas.ko` | 77K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_q6v5_pas | PAS 签名认证启动 ADSP/CDSP/SLPI | 由主线接管 |
| 212 | `qcom_ramdump.ko` | 24K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | 子系统崩溃内存转储框架 | 运行中 |
| 213 | `qcom_smd.ko` | 43K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_smd | 高通 SMD RPM 通信 | 由主线接管 |
| 214 | `qcom_soc_wdt.ko` | 18K | GPL v2 | 🔄 未启用 | mainline 7.3 qcom-wdt (禁 QCOM_GH_WDT) | 硬件看门狗（SM8475 TZ 禁非安全 APPS WDT，见 WATCHDOG 文档） | 可按需评估 |
| 215 | `qcom_sync_file.ko` | 34K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | 高通 dma-fence 扩展 | 暂无需 |
| 216 | `qcom_sysmon.ko` | 42K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_sysmon | 子系统间上下线同步通知 | 由主线接管 |
| 217 | `qdss_bridge.ko` | 42K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 218 | `qfprom-sys.ko` | 14K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | QFPROM sysfs 导出 | 暂无需 |
| 219 | `qmi_helpers.ko` | 38K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qmi_helpers | 高通 QMI 协议编解码库 | 由主线接管 |
| 220 | `qnoc-parrot.ko` | 194K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SM6450 (Parrot) 互联总线，非本机 | 无需（无此硬件/非本平台） |
| 221 | `qpnp-amoled-regulator.ko` | 25K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | AMOLED 屏电源，Pad 6 Pro 为 LCD 屏 | 无需（无此硬件/非本平台） |
| 222 | `qpnp-pbs.ko` | 21K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | PMIC 可编程启动序列触发器 | 暂无需 |
| 223 | `qrtr-gunyah.ko` | 26K | GPL v2 | ⏭️ 未移植 (已编过，Gunyah 虚拟化) | qcom-msm-5.10 (已编未打) | 高通 Gunyah Type-1 Hypervisor 虚拟化/TrustVM 驱动 | 无需（非安全 VM 场景） |
| 224 | `qrtr-mhi.ko` | 18K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | QRTR over MHI 通道（供 cnss2/QMI） | 运行中 |
| 225 | `qrtr-smd.ko` | 16K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qrtr-smd | QRTR 路由 over RPMSG/GLINK | 由主线接管 |
| 226 | `qsee_ipc_irq_bridge.ko` | 35K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | QSEE IPC 中断桥接 | 暂无需 |
| 227 | `qseecom-mod.ko` | 717K | GPL v2 | ✅ 内置 (=y) | qcom-msm-5.10 + SHMBRIDGE 适配 | 高通 TEE/TrustZone 通信接口 (/dev/qseecom) | 运行中 |
| 228 | `qti-adc-tm.ko` | 66K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (已编未打) | PMIC ADC_TM7 硬件温度阈值监控（主线已用 `qcom-spmi-adc5`+`temp-alarm`） | 中后期温控优化可选 |
| 229 | `qti_amoled_ecm.ko` | 37K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | AMOLED 电流检测，Pad 6 Pro 为 LCD 屏 | 无需（无此硬件/非本平台） |
| 230 | `qti_battery_charger_main_m81.ko` | 299K | GPL v2 | ✅ 已移植并打包加载 (.ko) | xiaomi-liuqin-t-oss + IDA batt_sn 修复 | 小米 M81 电池/快充/认证驱动 (/sys/class/qcom-battery) | 运行中 |
| 231 | `qti_battery_debug.ko` | 36K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 232 | `qti_cpufreq_cdev.ko` | 19K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 233 | `qti_devfreq_cdev.ko` | 17K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 234 | `qti_qmi_cdev.ko` | 30K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 235 | `qti_qmi_sensor_v2.ko` | 34K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 236 | `qti_userspace_cdev.ko` | 14K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 237 | `rdbg.ko` | 33K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 238 | `redriver.ko` | 19K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 通用 USB Redriver 框架，非本机 | 无需（无此硬件/非本平台） |
| 239 | `repeater-i2c-eusb2.ko` | 20K | GPL v2 | 🔄 内置替代 (=y) | mainline/yzddmr6 phy-qcom-i2c-eusb2-repeater | NXP PTN3222 eUSB2 I2C 中继器 | 由主线接管 |
| 240 | `repeater.ko` | 16K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | eUSB2 中继器抽象层（本机用 mainline phy-qcom-i2c-eusb2-repeater） | 暂无需 |
| 241 | `rimps_log.ko` | 18K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 242 | `rmnet_aps.ko` | 27K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 243 | `rmnet_core.ko` | 518K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 244 | `rmnet_ctl.ko` | 26K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 245 | `rmnet_offload.ko` | 39K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 246 | `rmnet_perf.ko` | 15K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 247 | `rmnet_perf_tether.ko` | 25K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 248 | `rmnet_sch.ko` | 18K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 249 | `rmnet_shs.ko` | 318K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 250 | `rmnet_wlan.ko` | 82K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 251 | `rndisipam.ko` | 127K | GPL v2 | ⏭️ 未移植 (已编过，蜂窝/IPA/RMNET) | qcom-msm-5.10 (已编未打) | 蜂窝基带 IPA 硬件加速与 RMNET 网卡（Wi-Fi 版平板无基带） | 无需 |
| 252 | `rproc_qcom_common.ko` | 66K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_common | 高通 remoteproc 公共 SSR/Glink 子设备 | 由主线接管 |
| 253 | `rq_stats.ko` | 14K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 254 | `sdhci-msm.ko` | 196K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 sdhci-msm | SDHCI 控制器（Pad 6 Pro 无 TF 卡槽） | 由主线接管 |
| 255 | `sdpm_clk.ko` | 21K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 256 | `sensors_ssc.ko` | 27K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | SLPI 传感器中枢驱动 (/dev/sensors, 70 个传感器) | 运行中 |
| 257 | `sg.ko` | 151K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SCSI 通用透传（非必需） | 无需（无此硬件/非本平台） |
| 258 | `sla.ko` | 46K | GPL v2 | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米 Smart Link Aggregation (SLA) Wi-Fi/蜂窝智能切换 | 按需逆向或永久跳过 |
| 259 | `slim-qcom-ngd-ctrl.ko` | 119K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SLIMbus 控制器，本机走 SoundWire/TDM | 无需（无此硬件/非本平台） |
| 260 | `slimbus.ko` | 55K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SLIMbus 总线，本机不用 | 无需（无此硬件/非本平台） |
| 261 | `smcinvoke_mod.ko` | 286K | GPL v2 | ✅ 已移植并内置 (=y) | `drivers/soc/qcom/smcinvoke*.c` (`CONFIG_QCOM_SMCINVOKE=y`) | QTEE SMCInvoke 通道 (`/dev/smcinvoke`，Widevine L1 / `ssgtzd` / `qteeconnector`) | 已验证运行中 (`e74ba0531`) |
| 262 | `smp2p.ko` | 32K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 qcom_smp2p | 点对点共享内存中断 (SMP2P) | 由主线接管 |
| 263 | `smp2p_sleepstate.ko` | 14K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 264 | `snd-usb-audio-qmi.ko` | 76K | GPL v2 | 🟡 已编未打包 (辅助外设/服务) | qcom-msm-5.10 (已编未打) | USB Type-C 数字耳机 ADSP 卸载音频（插 Type-C DAC 耳机时有用） | 按需（Type-C USB 音频 / 快充） |
| 265 | `snd_event_dlkm.ko` | 21K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | AudioReach 音频事件通知总线 | 运行中 |
| 266 | `soc_sleep_stats.ko` | 41K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 267 | `spf_core_dlkm.ko` | 33K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | ADSP SPF (Signal Processing Framework) 核心 | 运行中 |
| 268 | `spi-msm-geni.ko` | 95K | GPL v2 | 🔄 同名替代 (.ko) | mainline 7.3 spi-geni-qcom.ko | QUPv3 GENI SPI 驱动（打包为 spi-geni-qcom.ko，供触控使用） | 由主线接管 |
| 269 | `spmi-glink-debug.ko` | 18K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 270 | `spmi-pmic-arb-debug.ko` | 22K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 271 | `sps_drv.ko` | 481K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 高通 BAM/SPS 传输（主要供 USB BAM / IPA） | 无需（无此硬件/非本平台） |
| 272 | `stm_console.ko` | 11K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 273 | `stm_core.ko` | 66K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 274 | `stm_ftrace.ko` | 12K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 275 | `stm_p_basic.ko` | 11K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 276 | `stm_p_ost.ko` | 11K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 277 | `stub_dlkm.ko` | 11K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | ALSA 虚拟 Codec 占位 (TDM/BT/USB DAI) | 运行中 |
| 278 | `subsystem_sleep_stats.ko` | 32K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 279 | `swr_ctrl_dlkm.ko` | 129K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | 高通 LPASS SoundWire 主控制器 | 运行中 |
| 280 | `swr_dlkm.ko` | 54K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | SoundWire 总线框架 | 运行中 |
| 281 | `swr_dmic_dlkm.ko` | 36K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SoundWire 数字麦，本机走 LPASS VA macro | 无需（无此硬件/非本平台） |
| 282 | `swr_haptics_dlkm.ko` | 34K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SoundWire 马达，Pad 6 Pro 无震动马达 | 无需（无此硬件/非本平台） |
| 283 | `synaptics_dsx.ko` | 119K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | Synaptics 触控，非本机 | 无需（无此硬件/非本平台） |
| 284 | `synx-driver.ko` | 135K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 + IDA kref 修复 | 高通跨硬件同步围栏 (/dev/synx, 相机/EVA/视频) | 运行中 |
| 285 | `sys_pm_vx.ko` | 36K | GPL v2 | 🟡 已编未打包 (高通温控/调频/低功耗) | qcom-msm-5.10 (多数已编未打) | 高通温控散热/BCL/LMh/SCM/Memlat/LPM 调优模块（当前走主线 cpufreq/thermal） | 中后期省电/温控优化可选 |
| 286 | `sysmon_subsystem_stats.ko` | 37K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 287 | `tz_log.ko` | 48K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 288 | `ucsi_glink.ko` | 33K | GPL v2 | ✅ 已移植并打包加载 (.ko) | mainline 7.3 | USB Type-C UCSI 协议 over PMIC GLINK | 运行中 |
| 289 | `usb_bam.ko` | 83K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | USB↔IPA 硬件直通（蜂窝热点 Tethering 用） | 无需（无此硬件/非本平台） |
| 290 | `usb_f_ccid.ko` | 52K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 291 | `usb_f_cdev.ko` | 75K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 292 | `usb_f_diag.ko` | 46K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 293 | `usb_f_gsi.ko` | 161K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 294 | `usb_f_qdss.ko` | 54K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 295 | `videocc-diwali.ko` | 36K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | SM7450 视频时钟，非本机 | 无需（无此硬件/非本平台） |
| 296 | `videocc-waipio.ko` | 38K | GPL v2 | 🔄 内置替代 (=y) | mainline 7.3 + SM8475 适配 | SM8475 视频编解码时钟与 GDSC 控制器 (videocc-sm8450) | 由主线接管 |
| 297 | `wcd937x_dlkm.ko` | 264K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | WCD937x 编解码器（machine_dlkm 符号依赖） | 运行中 |
| 298 | `wcd937x_slave_dlkm.ko` | 14K | GPL v2 | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | WCD937x 从机，本机用 WCD938x | 无需（无此硬件/非本平台） |
| 299 | `wcd938x_dlkm.ko` | 339K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | WCD938x 主编解码器 | 运行中 |
| 300 | `wcd938x_slave_dlkm.ko` | 26K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | WCD938x SoundWire 从设备 | 运行中 |
| 301 | `wcd9xxx_dlkm.ko` | 60K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | WCD9xxx 公共寄存器/IRQ 封装 | 运行中 |
| 302 | `wcd_core_dlkm.ko` | 62K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | WCD 音频编解码器核心库 | 运行中 |
| 303 | `wlan_firmware_service.ko` | 81K | GPL v2 | ✅ 已移植并打包加载 (.ko) | qcom-msm-5.10 | QCA6490 QMI 固件协议定义 | 运行中 |
| 304 | `wsa883x_dlkm.ko` | 100K | GPL v2 | ✅ 已移植并打包加载 (.ko) | CLO audio-kernel-ar | WSA883x 功放驱动（machine_dlkm 依赖） | 运行中 |
| 305 | `xiaomi_touch.ko` | 62K | GPL | ✅ 已移植并内置 (=y) | 按 IDA 规格重写 (`drivers/input/touchscreen/xiaomi_touch.c`) | 小米统一触控抽象层 (`/dev/xiaomi-touch`、`/sys/class/touch/touch_dev`、`/proc/last_touch_events`) | 已验证运行中 (`0065ac91a`) |
| 306 | `xiaomifp.ko` | 15K | GPL | ⏭️ 未移植 (无该硬件/异平台/旧架构) | qcom-msm-5.10 / CLO | 小米指纹扩展，Pad 6 Pro 无指纹 | 无需（无此硬件/非本平台） |
| 307 | `xlogchar.ko` | 28K | GPL v2 | ⏭️ 未移植 (高通调试/统计/诊断) | qcom-msm-5.10 (多数已编未打) | CoreSight/STM/QDSS/DCC/休眠统计/诊断日志模块 | 无需（调试按需） |
| 308 | `xm_power.ko` | 12K | GPL | ⛔ 未移植 (小米私有/无公开源码) | 无公开源码 (仅原厂 .ko) | 小米功耗统计/充电策略辅助模块（已在树里编过但未打包） | 按需逆向或永久跳过 |
| 309 | `zram.ko` | 138K | Dual BSD/GPL | 🔄 内置替代 (=y) | mainline 7.3 zram | 压缩内存交换块设备 | 由主线接管 |
| 310 | `zsmalloc.ko` | 76K | Dual BSD/GPL | 🔄 内置替代 (=y) | mainline 7.3 zsmalloc | zram 压缩页分配器 | 由主线接管 |
