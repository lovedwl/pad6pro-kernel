# liuqin（小米平板 6 Pro / SM8475）内核 ACK 7.3 vs 原厂 5.10 `.ko` 全子系统 IDA 深度审计报告（第二轮汇总版）

> **✅ 2026-12-27 闭环更新：本报告全部 20 / 20 条 P1（及 P2-04）已分 7 批全部落地 `src/ack-7.3`（`liuqin-7.3-rebase` @ `0065ac91a`）并逐批真机实测全绿（`SELinux Enforcing`，`SPI_TO=0 / GPI_ERR=0 / BATTMGR_SPAM=0 / SMMU_FAULT=0 / WARN_CUT=0 / UBSAN=0 / BUG_OOPS=0`）！**
>
> | 批次 | 修复条目 | `ack-7.3` 提交 | 真机实测验证 |
> | --- | --- | --- | --- |
> | Batch 1 | `P1-02`, `P1-03`, `P1-04`, `P2-04` + GPI ARM64 DMA 屏障 | `92c16b047`, `d7c5fdb0c` | 2,117 次触摸 `SPI_TO=0` / `GPI_ERR=0`，`irq/NVT-ts` `SCHED_FIFO(99)`，109B 帧逐指压感 + WDT 恢复 |
> | Batch 2 | `P1-06`, `P1-07`, `P1-08` | `c7edc1bf9` | `/dev/dma_heap/qcom,display` 就绪（164 MiB CMA）、`smmu_sde_sec`/`compute_cb9` 安全页表、`SMMU_FAULT=0` |
> | Batch 3 | `P1-09`, `P1-10`, `P1-11`, `P1-12` | `a349c7250` | 6 路相机正常，`synx` 注册 `cam_sync` type 0，CRM/IFE/CSIDv2 超时恢复 5000/600/600ms |
> | Batch 4 | `P1-16`, `P1-19`, `P1-20` | `97e27a77e` + `.config` | `BATTMGR_SPAM=0`、`USB powered: true` 恢复、`qrtr-mhi` `.pm=NULL`、`pci-msm` DRV 竞态修复 |
> | Batch 5 | `P1-05`, `P1-13`, `P1-14`, `P1-18` | `afc8ffc8f` | `dsi_panel` LP1/LP2 背光门控、`mbhc` GPIO12 物理开关、`adsprpc` SSR 队列、`mdss_dp0` 清理 |
> | Batch 6 | `P1-15` | `7d71d075d`, `e74ba0531` | `/dev/smcinvoke` (`0660 system drmrpc`)、`ssgtzd: served new env`、CB_RSP 2-arg 修复、`UBSAN=0` |
> | Batch 7 | `P1-17`, `P1-01` | `0065ac91a` | `thermal_message` (24 属性) + `power_save` (2 属性)、`/dev/xiaomi-touch` + `touch_dev` + `/proc/last_touch_events` (`NonUiNotifier` 0 错) |
> | P2-A | `P2-21`, `P2-23`, `P2-27`, `P2-28` | `9f8e6eb48` | `ktz8866` `sysfs_notify`、`sde_kms` `old_crtc_state`、`secure_system_heap` 栈/回滚安全、`qcom,cp_{pixel,non_pixel}` 别名（全量 0 警告编通） |
> | P2-B | `P2-31`, `P2-32` | `901d6e60c` | `cam_icp` `buf_data={0}` 清零、`msm-eva` 删两处多余 `cvp_hyp_assign_from_dsp()`（全量 0 警告编通） |
> | P2-C | `P2-33`, `P2-36`, `P2-38`, `P2-42`, `P2-43`, `P2-44` | `59114128b` | MBHC 原厂键码、`cs35l41` `ramp_wq` 泄漏、TX/VA DMIC sample-rate 回退、充电 XM 通知/防烫归零/`request_vdm_cmd_store` 栈安全（全量 0 警告编通） |

> - **审计日期**：2026-12-27（第一阶段触控/总线/背光 + 第二阶段 12 路并行全子系统审计合并，全部 P1 与重点 P2 由主控亲自复核）
> - **对比基线**：我方 `src/ack-7.3`（分支 `liuqin-7.3-rebase`，审计时 HEAD `19a6975c3` 系工作区，当前已验证主线 `26b7833de` 同架构代码）vs 原厂 HyperOS 3 / Android 15 5.10 **全部 310 个出厂 `.ko`**（缓存于 `tmpdev/stock-ko/*.ko`）
> - **证据手段**：IDA Pro 9.1 + Hex-Rays ARM64 反编译（`tools/ida-ko-audit.sh`）、`objdump` 立即数/ELF 重定位/CFI hash 核对、`stock-runtime.dts` 与 7.3 DTB（`dtc` 反编译）逐项对照、`.config` 与 `nm` 未定义符号解析、原厂专有用户态二进制（`camera.qcom.so`、`liboemcrypto.so`、`libminkdescriptor.so`、`libqti-perfd.so`、`mi_thermald`、`micharge` 等 1000+ `.so`/bin）`strings`/`objdump` 交叉引用、真机多份 dmesg/logcat 实证。
> - **架构前提（Route A）**：底层基础设施（时钟/RPMh/PMIC/SPMI/GENI/SMMU/UFS/USB/GLINK/Remoteproc）走 mainline `sm8475-xiaomi-liuqin.dts` + 主线驱动；上层私有 ABI 由移植 vendor `.ko` 提供。`hsh` 在 init 早期主动 `ctl.stop minetd` 与 `ctl.stop vendor.cnd`，相关加速控制面缺失不按故障上报。`thermal-engine`（`-v2`）原厂 rc 已整体注释禁用，实际运行温控守护为 `mi_thermald`。
> - **只读声明**：本轮审计**全程只读**——未修改 `src/` 下任何源码、未执行 `make` 构建、未执行 `adb`/`fastboot`、未刷写任何分区。所有后续修复均需用户单独批准，并遵守“一次只动 1 个子系统 / 1 个变量”铁律。
> - **310 模块基线矩阵**：[`notes/STOCK-310-KO-MATRIX.md`](STOCK-310-KO-MATRIX.md)。本报告纠正矩阵两处旧假设：① `smcinvoke_mod.ko` 并非“HyperOS 当前走 qseecom 用不到”——Widevine `liboemcrypto.so` 默认开启 SMCInvoke（见 P1-15）；② `altmode-glink.ko` 在矩阵中标记为主线 `pmic_glink_altmode` 替代，但 vendor DP 所需的 `altmode_register_notifier` API 未启用（见 P1-18）。

### 严重级别定义与噪音过滤说明

### 严重级别定义

| 级别 | 判定标准 |
| --- | --- |
| **P0** | 必现内核崩溃/死锁、数据损坏、核心链路完全不可用或确定的严重安全/越界漏洞 |
| **P1** | 明确缺失用户态/HAL 依赖的功能接口、固件自恢复或异常保护链路断裂、与原厂明显不一致且会造成可见异常（含 AOD/DC 边界）或核心输入参数丢失 |
| **P2** | 语义不完全对齐但不阻断主链路、非关键 sysfs/字符设备节点缺失、低功耗/调度延迟/静态功耗差距或冗余代码 |

### 噪音过滤说明

已跳过 Linux 5.10 → 7.3 上游 API 正常演进、纯 debugfs/printk 差异、CFI/LTO 符号哈希后缀差异。**不重复上报此前已核实修复的旧账**（详见第三部分“已验证一致项”）：`sixzone` 结构体 3104B 已修复、ESD `irq_check`/`ESD_MODE_IRQ`/`mi,esd-err-irq-gpio` 已修复、`mi_fod_sync_info` DRM 属性已安装、手写笔充电 notifier 已接入、DFPS 手写笔帧率命令（含 `50Hz -> 48Hz` 映射）已移植。

---

---

## 一、全模块覆盖总览

### 1.1 原厂 310 个 `.ko` 分类覆盖总表（310 / 310 全覆盖）

| 矩阵分类（与 `STOCK-310-KO-MATRIX.md` 一致） | 原厂模块数 | 本轮审计方式与结论 | 对应差异条目 |
| --- | ---: | --- | --- |
| ✅ 已移植并打包加载 (`.ko`) | 51 | 51 个同名移植 `.ko` 全部由第一/第二阶段覆盖（触控、SPI/显示/背光/触摸笔、Camera/Flash/Synx、Video/EVA、Audio 全套、WLAN/BT/Type-C/Battery/UCSI/FastRPC/IPC 等）；另覆盖 5 个额外打包配套模块（`fsa4480`、`spi-geni-qcom`、`qcom_dma_heaps`、`cfg80211`、`crc8`，其中 `cfg80211`/`crc8` 为纯主线库无硬件差异） | 见 1.2 分布表 |
| ✅ 内置 (`=y`，已移植 vendor) | 4 | `msm_kgsl`（F01）、`btpower`（F01）、`nt36532_touch`（第一阶段）、`qseecom-mod`（F07）全部核对 | P1×3（均来自内置 `nt36532_touch`，见 1.2 触控行）；另 KGSL 1 条 P2 |
| 🔄 内置替代 (`=y`，主线/内置替代) | 41 | 硬件控制器（GCC/gpucc/dispcc/videocc/camcc 时钟、UFS PHY/控制器、USB QMP/dwc3/eUSB2、GPI/SPI/I2C、PMIC/SPMI、SMMU、GLINK/RPMSG/QRTR、Remoteproc 等）已逐项核对寄存器表/DT/回调；纯软件库/框架（zram/lzo 等）无需做寄存器 IDA 对比 | P2×5（F10 时钟/PHY/dwc3 表项，见 1.2） |
| ✅ 内置替代 (`=y`)（`panel_event_notifier.ko`） | 1 | F12 核实为原厂 vendor `panel_event_notifier.c` 原样内置 `=y`（非纯 follower 替代），字段/槽位/tag/回调与 stock 完全一致 | 无（一致项见五） |
| 🔄 同名替代 (`.ko`) | 2 | `spi-msm-geni`→`spi-geni-qcom`（第一阶段 08/09）、`fsa4480-i2c`→`fsa4480`（F04 消费链与双路径核对） | P2×3（第一阶段 08/09 + P2 音频 fsa4480 双路径，见 1.2） |
| 🟡 已编未打包（温控/调频 25 + 辅助 17 = 42） | 42 | F11 详审 38 个（25 温控 + 13 辅助，含 1 条 P2 `msm_sharedmem`）；其余 4 个：`hwmon`/`repeater` 由主线框架替代（F11 边界表）、`qcom-i2c-pmic`（F08 §5.1 确认无需打包）、`snd-usb-audio-qmi`（F05 #4 列 P2） | P2×2（`snd-usb-audio-qmi`、`msm_sharedmem`），见第三章全表 |
| ⛔ 未移植（小米私有/无公开源码） | 24 | 全部 24 个逐一给出定性结论（第三章 3.1 完整 24 行表）：2 个建议移植（`mi_thermal_interface`、`xiaomi_touch` 均 P1），1 个配件按需（`nanosic_driver`），21 个可安全跳过/无需打包（含 `xm_power`、`millet_*` 6 个等） | P1×2（P1-01 `xiaomi_touch`、P1-17 `mi_thermal_interface`） |
| 🔄 暂未启用 / 🔄 未启用 | 2 | `smcinvoke_mod.ko`（矩阵原标“暂未启用”，本轮核实 Widevine 默认需要 → 升为 P1）；`qcom_soc_wdt.ko`（SM8475 TZ 禁非安全 APPS WDT，维持禁用，无用户态 ABI 消费者） | P1×1（P1-15 `smcinvoke`） |
| ⏭️ 未移植（无该硬件/异平台/旧架构） | 63 | 核对矩阵排除理由（其他 SoC diwali/parrot、AMOLED 触控/显示、指纹、振动马达、基带相关外设等在本机不存在；部分旧架构加载器已被主线 remoteproc 取代） | 不适用（0 差异） |
| ⏭️ 未移植（高通调试/统计/诊断） | 52 | CoreSight/STM/QDSS/DCC/LLCC PMU/休眠统计等纯调试观测模块，无生产 ABI 依赖 | 不适用（0 差异） |
| ⏭️ 未移植（蜂窝/IPA/RMNET） | 15 | Wi-Fi 版平板无蜂窝基带，数据面为 Wi-Fi 6（`qca_cld3_qca6490`） | 不适用（0 差异） |
| ⏭️ 未移植（Gunyah 虚拟化） | 7 | 非虚拟化启动（Gunyah 未启用），TPM/TrustVM 链路不走此路径 | 不适用（0 差异） |
| ⏭️ 未移植（MHI 设备侧） | 6 | 本机 WLAN 使用主机侧 `mhi.ko`（`cnss2` 主机驱动），不用 MHI Endpoint/设备侧栈 | 不适用（0 差异） |
| **合计** | **310** | **310 / 310 完整覆盖，0 遗漏**（注：另有 5 个额外打包配套模块在首行内说明，不占 310 计数） | **差异总计：P0 = 0，P1 = 20，P2 = 30** |

> 说明：上表按“模块归属类别”分类，跨类别关联的问题（如 `mi_thermal_interface` 属私有未移植、`msm_drm` 内 DP 与 SMMU 问题、音频跨 `fsa4480`/`mbhc` 模块）在 **1.2 差异唯一归属表** 中只计一次。

### 1.2 差异明细按子系统唯一归属汇总表（加总严格等于明细条数）

| 子系统 / 归属行 | 重点覆盖模块 | P0 | P1 | P2 | 一句话结论 |
| --- | --- | ---: | ---: | ---: | --- |
| 触控 `nt36532_touch`（内置，nt36523 驱动） | `nt36532_touch.ko`、nt36xxx 输入/固件恢复/SPI 报文/IRQ 线程 | 0 | 3 | 0 | 基础 120Hz 触控与手写笔可用，但 WDT 自恢复死代码、109B 帧尾压力丢失、IRQ 实时调度/LPM 未对齐 |
| 小米私有未移植模块（24 个） | `xiaomi_touch`、`mi_thermal_interface` 及其余 22 个（含 `xm_power`） | 0 | 2 | 0 | `xiaomi_touch` 与 `mi_thermal_interface` 均有运行中用户态硬编码依赖，建议移植；其余 22 个见第三章 24 行表 |
| 显示 / 背光 / USB-C DP / `msm_drm` | `msm_drm.ko`（DSI/backlight/mi_display/DP/SMMU/VBIF/QoS/DRM 属性/bridge/panel_event_notifier）、`ktz8866` | 0 | 2 | 3 | 内屏 DSI 与亮度主链路正常；背光亮度 0 门控插黑缺失、USB-C DP 节点误开且栈不全；HWC 148 属性/VBIF 寄存器最终值已对齐 |
| SPI / I2C / GPI 总线 | `spi-geni-qcom.ko`、`i2c-qcom-geni`、GPI DMA、`spi4` pinctrl | 0 | 0 | 2 | 基础传输稳定，SPI autosuspend 1000ms 与 `spi4` sleep 态/CS 下拉有小幅电源时序差异 |
| GPU KGSL 与 BT 电源（内置 `=y`） | `msm_kgsl`、`btpower`（F01） | 0 | 0 | 1 | GPU 游戏/I/O 一致性正常，secure GPU buffer 因宏漏改+主线桩双重关闭（干净 `-ENODEV`，降 P2）；BT 电源正常 |
| DMA-Heap / SMMU / `mem_buf` / `msm_smmu` | `qcom_dma_heaps.ko`、secure-system heap、`mem_buf_stub.c`、`arm-smmu-qcom.c`、`msm_smmu` | 0 | 3 | 3 | 普通 `qcom,system` 与非安全显示正常；`qcom,display` heap 未生成且 164MiB CMA 搁浅、安全 VMID 白名单漏项、stub RWX 权限偏宽 |
| Camera / Flash / Synx | `camera.ko`、`leds-qti-flash`、`synx`/`synx.ko`、actuator/parklens | 0 | 4 | 2 | 50MP 预览/拍照可用，但 CRM/IFE/CSIDv2 三处超时余量缩得过短（长曝光/恢复风险），Synx `CAMERA_ID_TBL` 引用计数回归 UAF 窗口 |
| Video IRIS2 / EVA-CVP / MMRM | `msm_video.ko`、`msm-eva.ko`、MMRM 接口 | 0 | 0 | 1 | C2 编解码与 EVA 已出帧；QC2 OUT port 报错与 SMMU fault storm 均证实非移植 bug（见第四章）；EVA 仅 1 处异常路径多余 hyp_assign（P2） |
| Audio（MBHC/WCD/FSA4480/CS35L41/USB-Audio） | `machine_dlkm`、`mbhc_dlkm`、`wcd938x_dlkm`、`cs35l41_dlkm`、`lpass_cdc_*`、`q6_notifier_dlkm`、`fsa4480.ko`、`snd-usb-audio-qmi` | 0 | 1 | 7 | 4×CS35L41 外放与蓝牙/数字 USB 音频正常；Type-C 模拟耳机 GPIO12 开关缺失（P1）；7 条 P2 涉及按键 keycode、防爆音、DMIC 分频、PDR 补注册等 |
| Wi-Fi / PCIe / CNSS / MHI / QRTR-MHI | `cnss2.ko`、`pci-msm-drv.ko`、`mhi.ko`、`qrtr-mhi.ko`、`qca_cld3_qca6490.ko`、`wlan_firmware_service.ko` | 0 | 2 | 1 | Wi-Fi 2401Mbps 稳定；但系统 suspend-to-RAM 因 DRV/glink 竞态返 `-EAGAIN`（P1），`qrtr-mhi` 多出 `.pm` 回调（P1，修好 cnss2 后会爆雷） |
| FastRPC / QSEECOM / smcinvoke / IPC-Lite | `frpc-adsprpc.ko`、`qseecom`（内置）、`smcinvoke_mod.ko`、`sensors_ssc.ko`、`qcom_ipc_lite.ko` | 0 | 2 | 1 | ADSP 普通 RPC/70 传感器可用；SSR BEFORE_POWERUP 通知缺失（P1），Widevine 缺 `/dev/smcinvoke` 保 L1（P1） |
| Battery / Charger / UCSI / pmic_glink | `qti_battery_charger_main_m81.ko`、`ucsi_glink.ko`、内置 `qcom_battmgr` | 0 | 1 | 3 | 充电/PD 认证/手写笔充电/micharge 195 属性对齐；但内置 `qcom_battmgr` 与 vendor 充电抢 owner 32778 导致响应交叉污染（P1） |
| 内置 (`=y`) 底层控制器（时钟 / UFS / USB PHY / dwc3） | `gpucc-sm8450.c`、`phy-qcom-qmp-ufs.c`、`phy-qcom-qmp-combo.c`、`phy-snps-eusb2.c`、`dwc3-core.c` 及 DT | 0 | 0 | 5 | UFS/USB 功能稳定；5 处 P2 为寄存器表参数细节（gpucc cape PLL、UFS COM_BG_TIMER、USB3 COM、Gen1/FIFO、eUSB2 CPBIAS） |
| 已编未打包辅助模块（`msm_sharedmem` 等） | F11 38 个详审 + `hwmon`/`repeater`/`qcom-i2c-pmic` 交叉 | 0 | 0 | 1 | 除 `perf_helper` 可选打包外绝大多数无需打包；`msm_sharedmem` 致 `vendor.rmt_storage` 每次 mmap 失败暂停（P2，Wi-Fi 版建议停该守护） |
| **合计** | — | **0** | **20** | **30** | 明细共 50 条，编号 01–20 为 P1、21–50 为 P2 |

---

## 二、差异明细（按 P1 → P2 排序；P0 = 0）

### P0 级差异（0 条）

本轮在全部 310 个原厂模块覆盖范围内**未发现 P0 级差异**（无开机必崩、内核硬锁死、数据面全面不可用或必然 XPU 重启的原生阻断项；F01 #5 安全堆失败回滚与 `mem_buf_stub` 权限问题均限定在特定安全缓冲异常/客户端触发路径，分别定 P2 与 P1，不在常规启动路径必然引爆）。

### P1 级差异（20 条，均已由主控逐条核实源码行号 / 反汇编 / 真机证据）

### 01. [P1] xiaomi_touch: 小米触控统一抽象层（xiaomi_touch.ko）整体缺失，/dev/xiaomi-touch、/sys/class/touch/touch_dev 均不存在

- **编号 & 标题**：`P1-01` — [P1] xiaomi_touch: 小米触控统一抽象层（xiaomi_touch.ko）整体缺失，/dev/xiaomi-touch、/sys/class/touch/touch_dev 均不存在

- **原厂行为（IDA 证据）**：
  原厂 `xiaomi_touch.ko` 是一个 **`platform_driver`**（不是纯 `module_init`），probe 强依赖 DT 节点：
  - `xiaomi_touch.ko :: xiaomi_touch_probe@0x33a4`（1068B）：
    - 读取 `pdev->dev.of_node`（`*(a1+752)`），为 NULL 直接返回 `-ENODEV`；`of_property_read_string(np, "touch,name", &pdata->name)`，读不到 `"touch,name"` 同样失败返回；
    - `misc_register(&xiaomi_touch_dev)` 注册 misc 设备 `"xiaomi-touch"` → **`/dev/xiaomi-touch`**；
    - 额外 `input_allocate_device()` + `input_register_device()` 注册一个名为 **`"xiaomi-touch"`**（phys `"xiaomi-touch/input0"`）的 input 设备；
    - `class_create(THIS_MODULE, "touch")` + `device_create(cls, NULL, dev, NULL, "touch_dev")` → **`/sys/class/touch/touch_dev/`**，随后 `sysfs_create_group` 挂载 `touch_attr_group`（属性含 `palm_sensor`、`p_sensor`、`touch_dfs_test`、`panel_vendor`、`panel_color`、`touch_vendor`、`pen_connect_strategy`、`resolution_factor` 等）；
    - `proc_create_seq_private("last_touch_events", 420 /* 0644 */, NULL, &last_touch_events_seq_ops, 0)` → **`/proc/last_touch_events`**。
  - `xiaomi_touch.ko :: xiaomi_touch_dev_ioctl@0x2cac`（760B）：在 `v8[1]`（`touch_pdata->modedata`）非空且持有互斥锁时 `copy_from_user` 1024B 栈缓冲 `s`，按 ioctl 号分派 **`case 0`–`case 7` 共 8 个分支**（完成后 `copy_to_user` 回传，未知分支返回 `-22`）：
    - `case 0`：调用回调 `v9[75]`（`modedata` 回调表偏移 600）；当 `s[0]==18` 且条件满足时不走回调而是直接改全局 `mi_log_level`（`s[1]==1 ? 2 : 1`）；
    - `case 1`–`case 4`：统一调用 `v9[77]`（`s[1], cmd`）；
    - `case 5`：调用 `v9[78]`（`s[1], s`）并把结果放入回传缓冲；
    - `case 6`：调用 `v9[79]`（`s[1]`）；
    - `case 7`：当 `s[2] <= 256` 时调用 `v9[76]`（`s[1], s[2], &s[3]`）。
    - 其它导出接口包括 `xiaomi_touch_mievent_report_int@0x26f0`、`xiaomi_touch_mievent_report_str@0x27d4` 等。`nt36532_touch.ko` 的 `nm -u` 证实它依赖 `xiaomi_touch` 导出的 `last_touch_events_collect`、`xiaomi_touch_mievent_report_int`、`xiaomitouch_register_modedata`（注意 `nvt_ts_work_func@0x476b0` 的抬笔/按下循环里就逐点调用了 `last_touch_events_collect`）。
  - 原厂 DT（`tmpdev/stock/stock-runtime.dts:32544-32549`）根节点下有现成节点：
    ```dts
    xiaomi_touch {
        compatible = "xiaomi-touch";
        status = "ok";
        touch,name = "xiaomi-touch";
    };
    ```
    且 `spi4` 下还有 `xiaomi_touch@0 { panel = <0x6d0 0x6d1 0x6c1>; };`（`stock-runtime.dts:12919`）。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/input/touchscreen/Makefile:72` 仅有 `obj-$(CONFIG_TOUCHSCREEN_NT36523_SPI) += nt36523/`，全 `src/ack-7.3` 搜索不到 `xiaomi_touch` 驱动源文件或 `obj-` 规则（grep 0 命中）。
  - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts` 没有 `compatible = "xiaomi-touch"` 的 platform 节点。
  - `src/ack-7.3/drivers/input/touchscreen/nt36523/nt36xxx.c` 没有实现或调用 `xiaomitouch_register_modedata` / `last_touch_events_collect` / `xiaomi_touch_mievent_report_int`（因此原厂 `nt36532_touch.ko` 直接二进制复用也会因未定义符号加载失败，必须随驱动源码一起适配）。
  - 对照 LineageOS 设备树配置（证明用户态确实在用）：
    - `<lineage24-tree>/device/xiaomi/sm8450-common/rootdir/etc/init.xiaomi_sm8450.rc:48-49` 对 `/dev/xiaomi-touch` 做 `chown`/`chmod`；
    - `.../sm8450-common/sepolicy/vendor/file_contexts:74` 给 `/dev/xiaomi-touch` 打 `touchfeature_device` 标签；
    - `.../sm8450-common/sensors/sensor-notifier/notifiers/NonUiNotifier.cpp:19,32-35` 直接 `open("/dev/xiaomi-touch", O_RDWR)` 并发送 `TOUCH_IOC_SET_CUR_VALUE`（`TOUCH_MODE_NONUI_MODE`）；
    - `.../sm8450-common/sensors/sensor-notifier/.../udfps/UdfpsHandler.cpp:38`（在 `UdfpsHandler.cpp` 中）打开 `/dev/xiaomi-touch`；
    - `device/xiaomi/sm8450-common/common.mk:444` 定义 `HIGH_TOUCH_POLLING_PATH = /sys/devices/virtual/touch/touch_dev/bump_sample_rate`；
    - `.../modules.list.second_stage:130` 列出 `xiaomi_touch.ko`（stock 二阶段 ramdisk 加载它，我们的 `modules.load` 没有它）。

- **影响评估**：
  - HyperOS 3 原厂特征服务 / LineageOS 24 移植的 `NonUiNotifier` 每次触发都会因 `open("/dev/xiaomi-touch")` ENOENT 失败并在 logcat/logwrapper 打印 `failed to open /dev/xiaomi-touch`；即便节点存在，若内核缺 `modedata` 回调注册，`ioctl` 也会失败。非 UI 模式（息屏非触控态下的握持/防误触等）触控模式切换完全失效。
  - UDFPS（屏下指纹）相关触控交互、掌触/防误触（`palm_sensor`/`p_sensor`）、`bump_sample_rate` 高触控采样率 sysfs 路径全部失效。
  - 开机 `init` 对 `/dev/xiaomi-touch` 的 `chown`/`chmod` 持续报 `ENOENT`；如果未来直接搬用 `nt36532_touch.ko` 的二进制符号表而不补导出符号，触控 `.ko` 本身都无法 insmod。

- **建议修法**（最小安全方案）：
  1. **不要直接照搬 Lineage vendor 树里那份 `xiaomi_touch.c`**：`<lineage24-tree>/kernel/xiaomi/sm8450/drivers/input/touchscreen/xiaomi/xiaomi_touch.c` 是 `module_init(xiaomi_touch_init)`（第 601–676 行）+ delayed work 注册 panel notifier 的版本，没有 stock 的 `platform_driver` DT `"touch,name"` 匹配逻辑，ioctl 分支也比原厂 `.ko` 少。应以 **IDA `0x33a4` / `0x2cac` 反编译逻辑为准**重建精简 `platform_driver`（或在该文件基础上补齐 `of_match_table = { .compatible = "xiaomi-touch" }`、probe 读 `"touch,name"`、8 个 ioctl case、`modedata` 回调表偏移 `v9[75..79]`）。
  2. 在 `sm8475-xiaomi-liuqin.dts` 根节点补上原厂节点 `xiaomi_touch { compatible = "xiaomi-touch"; status = "ok"; touch,name = "xiaomi-touch"; };`。
  3. 将 `xiaomi_touch.ko` 作为 vendor 模块打包进 ramdisk `modules.load`（放在 `nt36532_touch` / 触控加载之前）；在 `nt36523` 源码中实现并导出（或内部注册）`xiaomitouch_register_modedata` 回调表（覆盖 `v9[75]`–`v9[79]` 对应模式设置/读取/上报函数）、在 `input_mt_report_slot_state` 按下/抬起处补 `last_touch_events_collect(id, down)` 调用（顺带实现 `/proc/last_touch_events` seq 接口，成本极低）。
  4. 若短期决定不移植该模块，至少要在 Lineage 设备树中清理 `init.xiaomi_sm8450.rc` 与 `NonUiNotifier` 对该节点的硬依赖，避免每次回调刷错误日志。

---

### 02. [P1] nt36523: WDT 0xFD/0xFE 固件自恢复函数 nvt_wdt_fw_recovery 已定义但从未被调用（死代码）

- **编号 & 标题**：`P1-02` — [P1] nt36523: WDT 0xFD/0xFE 固件自恢复函数 nvt_wdt_fw_recovery 已定义但从未被调用（死代码）

- **原厂行为（IDA 证据）**：
  `nt36532_touch.ko :: nvt_ts_work_func@0x476b0` 在 SPI 读回数据后、checksum 校验之前执行看门狗/握手异常帧恢复流程：
  - 读取 `point_data[1]`（栈缓冲 `v51` 首字节偏移 +1）：若 `(point_data[1] + 3) & 0xFF <= 1`（即 `0xFD` 或 `0xFE`），进一步检查 `point_data[1..6]` **连续 6 字节是否全部为 `0xFD` 或 `0xFE`**；
  - 全为 `0xFD/0xFE` 时恢复计数器累加；只要任一帧不满足全 `0xFD/0xFE`，计数器立即清零；
  - 当恢复计数达到 **11 帧**（原厂比较阈值为 `0xB`，即 11）时执行固件自恢复块（反编译中对应原厂 `nvt_fw_fd_workaround`）：
    1. 若 `point_data[1] == 254 (0xFE)`，先执行 `nvt_write_addr(*(ts + 1116), 170)` 并 `msleep(15)`（向指定事件寄存器写握手命令并等待 15ms）；
    2. 两次调用 `nvt_read_fw_history`（记录固件历史缓冲）后，调用 `nvt_update_firmware("novatek_ts_fw.bin")` 重新烧录固件；
    3. 遍历所有触控 slot，发送 `input_event(dev, 3, 47 /* ABS_MT_SLOT */, slot)`、`(48, 0)`、`(58, 0)`、`input_mt_report_slot_state(..., 0)` 抬起全部手指并调用 `last_touch_events_collect`，随后 `release_pen_event()` 与 `update_pen_status(1)`；
    4. 恢复触控参数并重新 `queue_work` 本帧工作项，`goto LABEL_75` 跳过当前帧后续处理。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/input/touchscreen/nt36523/nt36xxx.h:118` 定义了 `#define NVT_TOUCH_WDT_RECOVERY 1`。
  - `src/ack-7.3/drivers/input/touchscreen/nt36523/nt36xxx.c:982-1007` 完整定义了 `static uint8_t nvt_wdt_fw_recovery(uint8_t *point_data)`：检查 `point_data[1..6]` 是否全是 `0xFD` 或 `0xFE`，累计超过 `recovery_cnt_max = 10`（即第 11 帧，`nt36xxx.c:1000` `if (recovery_cnt > recovery_cnt_max)`）时返回 `true` 并清零计数器。**阈值与原厂完全一致**。
  - 但是全文件 grep `nvt_wdt_fw_recovery` **只有第 984 行的定义，没有任何调用点**！
  - `nt36xxx.c:1067-1094` 在读完数据后只调用了 `nvt_fw_recovery`（`:910-924`，只识别 6 字节 `0x77`）并设置 ESD 标志，随后直接做 `point_data[1..64]` + `point_data[65]` checksum 校验，失败 `goto XFER_ERROR`（`:1255-1258` 解锁并 `return IRQ_HANDLED`）。

- **影响评估**：
  - NT36532 固件进入 WDT/握手异常态并连续吐出 `0xFD`/`0xFE` 帧时，原厂触控在 11 帧（几毫秒到十几毫秒）内自动重新烧录固件并恢复全部触点，用户几乎无感。
  - 我们的驱动虽然编译了 `nvt_wdt_fw_recovery` 却从不调用，这类帧因 checksum 对不上或数据异常被直接 `goto XFER_ERROR` 丢弃，触控不会自动恢复，只能被动等待 1500ms 周期的 `NVT_TOUCH_ESD_PROTECT`（且它主要识别 `0x77` 忙状态）或用户手动熄屏/亮屏触发 reset/resume。表现为**偶发触控完全卡死、必须息屏再亮屏才恢复**。

- **建议修法**：
  在 `nvt_ts_work_func` 的 `nt36xxx.c:1072`（`nvt_fw_recovery` 检查之后）与 `:1082` checksum 之前插入死代码的调用。注意原厂会调用 `nvt_update_firmware` 执行耗时烧录，必须评估当前上下文（`nvt_ts_work_func` 持 `ts->lock` 的 IRQ 线程上下文可以做 `msleep`，但原厂是 `queue_work` 另起工作队列做恢复以避免阻塞中断线程，建议对齐）：
  ```c
  #if NVT_TOUCH_WDT_RECOVERY
  	if (nvt_wdt_fw_recovery(point_data)) {
  		/* 1. 释放全部手指与手写笔 input 状态，避免卡键 */
  		for (i = 0; i < TOUCH_MAX_FINGER_NUM; i++) {
  			input_mt_slot(ts->input_dev, i);
  			input_mt_report_slot_state(ts->input_dev, MT_TOOL_FINGER, false);
  		}
  		input_report_key(ts->input_dev, BTN_TOUCH, 0);
  		release_pen_event();
  		input_sync(ts->input_dev);
  		/* 2. 异步调度固件恢复 work：queue_work(nvt_fw_recovery_wq, &ts->fwu_work)
  		 *    在 work 内执行 0xFE 时的握手写 + msleep(15) + nvt_update_firmware(ts->fw_name)
  		 *    + nvt_ts_get_touch_fw_info / 参数恢复，避免在 ts->lock 内做长时间烧录 */
  		goto XFER_ERROR;
  	}
  #endif
  ```
  同时顺手删除 `nt36xxx.c:1082-1085` 那段永远不可达的 `point_data[1..6] == 0x77` 重复判断（前面 `:1067` `nvt_fw_recovery` 已在 `0x77` 时 `goto XFER_ERROR` 返回）。恢复工作项中烧录完成后记得清除 `recovery_cnt` 并确认 checksum 失败帧不会把残留 slot 状态卡在按下态。

---

### 03. [P1] nt36523: SPI 只读 80/66 字节且 ABS_MT_PRESSURE 恒写为 1，丢失原厂 109 字节帧尾压力数据与 255→256 面积特判

- **编号 & 标题**：`P1-03` — [P1] nt36523: SPI 只读 80/66 字节且 ABS_MT_PRESSURE 恒写为 1，丢失原厂 109 字节帧尾压力数据与 255→256 面积特判

- **原厂行为（IDA 证据）**：
  `nt36532_touch.ko :: nvt_ts_work_func@0x476b0`：
  - 栈帧缓冲区从 `[xsp+0x90]` 起连续分布：`v51[8]`（64B，`0x90..0xCF`）+ `n25`（16B，`0xD0..0xDF`）+ `v53`（8B）+ `v54`（8B）+ `v55[3]`（24B，`0xF0..0x107`），构成一个连续 120 字节的缓冲窗口。
  - 调用 `CTP_SPI_READ(*ts, v51, 109)`（反编译 `nt36532-core.c:125` 原样常量 `109`），固定读 **109 字节**，不做 `pen_support` 分支裁剪。
  - 手指循环（`n21` 为手指标识索引，最多 10 指，`n9` 为 slot ID，`v20` 步长 6）：
    - 触摸状态字节 `v51[v20 + 1]`，X/Y 坐标 `v51[v20+2..3]`、`v51[v20+4..5]`（10 倍原始坐标，与 `10*abs_max - 1` 量程比较）；
    - `n256 = *(v51 + v20 + 6) ? *(v51 + v20 + 6) : 1`（即面积/宽度 `point_data[6+6*i]`，为 0 补 1）；`if (n256 == 255) n256 = 256;`（日志打印后特判为 256），然后 `input_event(dev, 3, 48 /* ABS_MT_TOUCH_MAJOR */, n256)`（`nt36532-core.c:421,431,451,453`）；
    - **压力值 `v28 = *((_BYTE *)v55 + n21 + 3) ? *((_BYTE *)v55 + n21 + 3) : 1;`**（`nt36532-core.c:422`）。由栈偏移计算：`v55` 在 `xsp+0xF0`，缓冲基址 `v51` 在 `xsp+0x90`，差值 `0xF0 - 0x90 = 0x60 = 96`，再加 `+3` 得偏移 **`96 + 3 + n21 = 99 + n21`**，即 **`point_data[99 + n21]`**（10 指对应 `point_data[99..108]`，恰好落在 109 字节帧内）。随后 `input_event(dev, 3, 58 /* ABS_MT_PRESSURE */, v28)`（`nt36532-core.c:454`）。
  - `nt36532_touch.ko :: nvt_ts_probe@0x443dc` 设置 `input_set_abs_params(input_dev, 58, 0, 1000, 0, 0)`（`ABS_MT_PRESSURE` 量程 0..1000）、`input_set_abs_params(input_dev, 48, 0, 255, ...)`。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/input/touchscreen/nt36523/nt36xxx.c:1013` `#define POINT_DATA_LEN 65`，`PEN_DATA_LEN` 为 14（`:1009`），`DUMMY_BYTES` 为 1（`nt36xxx.h:244`）。
  - `nt36xxx.c:1024` 栈数组：`uint8_t point_data[POINT_DATA_LEN + PEN_DATA_LEN + 1 + DUMMY_BYTES] = {0};` —— **总大小仅 `65+14+1+1 = 81` 字节**！
  - `nt36xxx.c:1057-1060` 读长：`pen_support` 时 `CTP_SPI_READ(..., POINT_DATA_LEN + PEN_DATA_LEN + 1)`（**80**），否则 `POINT_DATA_LEN + 1`（**66**）。
    - 注意我们的 `CTP_SPI_READ`（`nt36xxx.c:160-186`，拷贝在 `:179`）内部执行 `memcpy((buf+1), (ts->rbuf+2), (len-1))`，SPI 实际传输 `len + DUMMY_BYTES = len + 1` 字节，向 `buf` 有效写入的是 `buf[1 .. len-1]`：传 80 时只填到 `point_data[79]`，传 66 时只填到 `point_data[65]`，根本读不到 `point_data[99..108]`。
    - （`ts->xbuf` 分配了 `NVT_TRANSFER_LEN + 2` = `63*1024 + 2` 字节，`ts->rbuf` 分配了 `NVT_READ_LEN` = `2048` 字节，见 `nt36xxx.c:1698,1705` 与 `nt36xxx.h:245-246`，这两个堆缓冲足够大，**唯一会栈溢出的是 81 字节的 `point_data`**。）
  - `nt36xxx.c:1126-1128` 计算 `input_w`（`point_data[position+5]`，0 补 1），无 `255 -> 256` 特判；`nt36xxx.c:1130-1137` 注释声称“短报文不带 per-contact pressure”，直接写死 **`input_p = 1;`**，并在 `nt36xxx.c:1150-1151` 上报 `ABS_MT_TOUCH_MAJOR = input_w`、`ABS_MT_PRESSURE = input_p`。
  - `nt36xxx.h:79` `#define TOUCH_FORCE_NUM 1000`，`nt36xxx.c:1826` 设置 `ABS_MT_PRESSURE` max 为 1000，`:1829` 设置 `ABS_MT_TOUCH_MAJOR` max 为 255。

- **影响评估**：
  - 驱动向 Android input 子系统宣告压力量程为 `0..1000`，但实际每一根手指的 `ABS_MT_PRESSURE` 永远恒为 `1`（归一化后 ≈ `0.001`）。
  - 依赖压力值做轻触过滤、掌压防误触、压感交互、手写/笔记类应用力度反馈的逻辑全部失效；防误触算法拿不到真实按压面积变化之外的力度信息。原厂固件在 109B 帧的 `99..108` 偏移提供了 10 个手指各自独立的压力字节。
  - `ABS_MT_TOUCH_MAJOR` 在原厂触摸到 255（饱和）时会特判为 256，我们保持 255 并限制 max=255，属极轻微差异，顺手对齐即可。
  - （坐标用 `NVT_COORD_SCALE` 除 10 映射到像素量程 vs 原厂 10 倍坐标映射到 `10*max-1` 量程，两种做法各自内部自洽，Android 归一化坐标一致，不单独列为问题。）

- **建议修法**（**必须先扩栈数组再改读长，否则栈溢出！**）：
  1. 将 `nt36xxx.c:1024` 的栈数组改为能容纳 109B 的显式长度，例如：
     `#define EXT_POINT_DATA_LEN 109` 并声明 `uint8_t point_data[EXT_POINT_DATA_LEN + 1] = {0};`（110 字节，预留 `point_data[0]` 命令字节空间；现有 `point_data` 最高用到索引 `108`，110B 完全够）。
  2. 把 `nt36xxx.c:1058` 的读取长度统一改为 `109`（与 `nt36532_touch.ko` 完全一致，不再因 `pen_support` 缩短；手写笔数据位于 `66..` 偏移内不受影响，若个别固件帧有效长度短于 109，多余字节因未写入保持 0，`point_data[99+i]` 会自动回退为 1，安全）。
     - 修改前确认一下当前 `point_data` 解析手写笔时使用的最高下标是否超过 108（我们的笔数据在 `66..80` 区间，远小于 108，安全）。
  3. 在手指循环内把 `nt36xxx.c:1137` 改为：
     ```c
     input_p = point_data[99 + (input_id - 1)] ? point_data[99 + (input_id - 1)] : 1;
     ```
     （或按原厂以槽位遍历索引 `n21` 取值，保证与 `n21` 一致——原厂的 `n21` 是遍历报文中的触点序号 `0..9`，对应 `input_id` 匹配前的循环下标；若按 slot 读取请确认映射与报文中压力字节顺序一致，最贴近原厂的做法是在遍历触点的循环下标处直接读 `point_data[99 + loop_idx]`。）
  4. `input_w` 补上 `if (input_w == 255) input_w = 256;`，并可把 `ABS_MT_TOUCH_MAJOR` max 设为 256（原厂 max 是 255 但发 256 的事件值也能正常被 Android 处理，保守起见可保留 max 255）。

---

### 04. [P1] nt36523: 触控 IRQ 线程缺少原厂 SCHED_FIFO(99) 实时调度、touch_irq_boost 与输入 LPM/wakeup 保持

- **编号 & 标题**：`P1-04` — [P1] nt36523: 触控 IRQ 线程缺少原厂 SCHED_FIFO(99) 实时调度、touch_irq_boost 与输入 LPM/wakeup 保持

- **原厂行为（IDA 证据）**：
  `nt36532_touch.ko :: nvt_ts_work_func@0x476b0`（`nt36532-core.c:68-99` 附近）：
  - 首次进入时用 `_ReadStatusReg(SP_EL0)` 保存当前线程指针 `nvt_ts_work_func_touch_task`，初始化 `n99 = 99`（`[xsp+0x40]`），随后调用：
    `sched_setscheduler_nocheck(nvt_ts_work_func_touch_task, 1 /* SCHED_FIFO */, &n99)`（把优先级设为 99）；
  - 若 `bTouchIsAwake` 未置位（休眠/低功耗态收到触摸唤醒中断）：调用 `pm_wakeup_dev_event(*(ts + 8) + 576, 5000, 0)`（持有最长 5000ms 的唤醒锁，保证唤醒事件上报期间系统不再睡回去）；
  - 每次帧处理开头调用外部符号 `touch_irq_boost(a1)` 和 `lpm_disable_for_input(1)`，函数出口调用 `lpm_disable_for_input(0)`（`touch_irq_boost` 由外部性能调度模块提供，`nt36532_touch.ko` 的 `nm -u` 可证实其为未定义导入符号）。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/input/touchscreen/nt36523/nt36xxx.c:1907-1910` 直接 `request_threaded_irq(client->irq, NULL, nvt_ts_work_func, ts->int_trigger_type | IRQF_ONESHOT | ..., NVT_SPI_NAME, ts)`，把 `nvt_ts_work_func` 作为普通 CFS 线程化中断处理函数运行。
  - `nvt_ts_work_func`（`nt36xxx.c:1021` 起）入口只有常规的锁与 suspend 检查（如 `mutex_lock(&ts->lock)`），全函数无 `sched_setscheduler`、无 `touch_irq_boost`、无 `lpm_disable_for_input`。
  - 源码树中虽然存在 `drivers/cpuidle/governors/qcom-lpm.c:60` 导出 `lpm_disable_for_input`，但内核配置 `.config:654` 是 `CONFIG_CPU_IDLE_GOV_QCOM_LPM=m`（编译为模块），默认 CPU idle governor 是 `menu`（`.config:652`）。内置（built-in）的 `nt36523` 驱动**不能直接引用 `=m` 模块的导出符号**，否则编译链接报错。全树 `touch_irq_boost` 也为 0 实现。

- **影响评估**：
  - 在游戏高负载或 CPU 多核繁忙时，普通 CFS 优先级的触控上报线程调度延迟容易落后于一帧渲染 deadline，引起触控采样间隔抖动、断触感或跟手性变差。原厂通过 SCHED_FIFO 优先级 99 保证触控线程能抢占绝大多数普通任务优先完成坐标上报。
  - 休眠/唤醒边界（如双击唤醒或唤醒手势刚触发时）缺少 5s 的 wakeup event 保持，极端时序下用户态 input 事件尚未完全消费系统又进入休眠的可能性增加（属于辅助增强项，非必现）。

- **建议修法**：
  - 最小、零外部依赖改动（优先做这一条）：在 `nvt_ts_work_func` 入口加一次性静态标志（或用 `ts` 内字段保护）：
    ```c
    static bool sched_set;
    if (!sched_set) {
        struct sched_param sp = { .sched_priority = 99 };
        if (sched_setscheduler_nocheck(current, SCHED_FIFO, &sp) == 0)
            sched_set = true;
    }
    ```
    这样直接复用 `request_threaded_irq` 的线程上下文，不需要改回硬中断+workqueue（也不用像原厂那样额外维护 task 指针）。可将优先级实测为 `99`（完全对齐原厂）或保守取 `50`（若担心独占 CPU 过久，本驱动单次帧处理仅几毫秒，原厂 99 已验证无卡死问题）。
  - 在唤醒/休眠状态分支补 `pm_wakeup_event(&client->dev, 5000)`（或沿用现有 `ts->touch_awake` 唤醒逻辑处调用 `pm_wakeup_event`），保证唤醒上报期间 PM 不会立刻回睡。
  - `lpm_disable_for_input` / `touch_irq_boost` 属于系统级模块联动，**不要**为了让内置触控引用 `=m` 的 `lpm_disable_for_input` 而破坏模块化编译；若确认要做，可将该 LPM 投票接口封装到 built-in 的 PM/qcom-cpuidle 公共代码中或改用 weak symbol（非必须，排在前两项之后）。

---

### 05. [P1] dsi_panel / mi_display: dsi_panel_set_backlight 未接入原厂 is_backlight_set_skip 状态门控及亮度 0 插黑序列

- **编号 & 标题**：`P1-05` — [P1] dsi_panel / mi_display: dsi_panel_set_backlight 未接入原厂 is_backlight_set_skip 状态门控及亮度 0 插黑序列

- **原厂行为（IDA 证据）**：
  `msm_drm.ko :: dsi_panel_set_backlight@0x1444b4`（1468B）：
  - 非 external bridge 分支在根据背光类型下发前，先调用 **`is_backlight_set_skip(a1, n4095)`**（`msm_drm.ko :: is_backlight_set_skip@0x16f1f8`，636B），命中条件时直接跳过本次物理背光写入：
    - **FOD HBM / FOD calibration**（`a1+2328` 状态为 1..6 时）：非零亮度可能改发特殊亮度命令 `cmd 47` 或 `cmd 53`（内部调用 `mi_dsi_update_lhbm_cmd_87reg`）并 skip 常规背光下发；
    - **DC dimming 开启且亮度低于特定阈值**时跳过（日志字符串 `"skip set backlight %d due to DC on"`）；
    - **LP1 开启（`*(a1 + 2180) == 1`）且目标亮度 `n4095 == 0`** 时跳过（日志 `"skip set backlight 0 due to LP1 on"`）；
    - **AOD 开启（`*(a1 + 2609)` 为真）且 `!aod` 条件满足**时跳过（日志 `"due to aod on"`）。
  - 跳过检查通过后，若 `n4095 == 0` 且面板型号匹配 `M80B` / `M81PB` / `M81P6`（IDA 中面板 magic 常量分别为 `0x4D383000420200`、`0x4D383150420200`、`0x4D383150360200` 等），先发送插黑命令序列 **`dsi_panel_tx_cmd_set(a1, 91)`** 并 **`usleep_range(6000, 6010)`**（日志 `"set insert black"`），然后再按 `backlight_type` 分发：case 0 PWM、case 1 WLED（`backlight_device_set_brightness(a1+1448, n4095)`）、case 2 DCS（`dsi_panel_update_backlight`）、case 3 EXTERNAL（白名单面板型号直接调 `ktz8866_backlight_update_status(a1, n4095)`）。

- **我们 7.3 现状**：
  - `src/ack-7.3/techpack/display/msm/dsi/dsi_panel.c:705-746` 的 `dsi_panel_set_backlight(struct dsi_panel *panel, u32 bl_lvl)` 只做 `ext_bridge_mode` 判断后直接 `switch (bl->type)`：
    - `DSI_BACKLIGHT_EXTERNAL`（`:721-736`）：通过 `backlight_device_get_by_name("ktz8866-backlight")` 拿背光设备，按 `bl->bl_max_level`（默认 4095）和 `ext_bd->props.max_brightness`（默认 2047）线性缩放后调 `backlight_device_set_brightness(ext_bd, scaled)`。
  - 整个 `dsi_panel.c` 中 **`is_backlight_set_skip` 0 处引用**（未实现该门控函数）；没有 AOD / LP1 / DC 状态下的 skip 逻辑；也没有 `bl_lvl == 0` 时的 `cmd set` 插黑 + `usleep_range(6000, 6010)`。

- **影响评估**（属特定 AOD/DC/LP1 边界场景触发）：
  - 进入 AOD/LP1 或熄屏 DC dimming 边界时，若框架、HWC 或 `brightness_clone` 路径发来背光更新，原厂会因 AOD/LP1 状态门控丢弃写入，而我们直接穿透写到 KTZ8866，可能导致 **AOD 期间背光被意外拉亮、闪烁** 或在低亮度 DC 切换时产生异常亮度跳变。
  - 熄屏亮度归零瞬间缺少原厂针对该面板型号的插黑帧命令序列，可能在极端亮度骤降/熄屏瞬间看到残影或闪一下的观感差异。

- **建议修法**（最小安全对齐，避免盲目照抄结构体偏移或硬编码命令索引）：
  1. 在 `dsi_panel_set_backlight`（`dsi_panel.c:705`）非 `ext_bridge` 且非 `bl_lvl == 0` 的常规入口加状态门控：优先使用 `dsi_panel` 已有的公开状态字段（例如 `panel->power_mode` / `SDE_MODE_DPMS_LP1` 或驱动内现有的 LP1/AOD 标志位，先在 `dsi_panel.h` 中核对现有字段名，不要硬编码 5.10 的字节偏移）判断当前是否处于 LP1/AOD；处于 LP1 且收到 `bl_lvl == 0`、或处于非允许 AOD 写背光状态时直接 `return 0`。
  2. 在 `dsi_panel.c` 实现一个简化的 `is_backlight_set_skip`（只先移植 **LP1 on + bl==0 skip** 和 **AOD on skip** 两条最确定的规则；DC 阈值 skip 与 FOD HBM cmd 47/53 分支需要确认我们树中对应字段后再加，避免误伤正常亮度）。
  3. 对亮度 0 插黑序列：**不要直接写死 `cmd_sets` 下标 91**（我们 7.3 的 `enum dsi_cmd_set_type` 枚举顺序与原厂 5.10 不一定相同）。先用 `grep -n 'insert\|black\|dsi_cmd_set_type' src/ack-7.3/techpack/display/msm/dsi/dsi_panel.h src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-liuqin-sde-display.dtsi` 查找我们面板 `cmd_sets` 中是否已有对应插黑命令组；若没有对应类型，可跳过此步（只做状态 skip 风险最低、收益最大），不要为了插黑误发其它命令。

---

### 06. [P1] qcom_dma_heaps: `qcom,display` DT 节点挂在 `&soc` 而非 `qcom,dma-heaps` 下，`/dev/dma_heap/qcom,display` 不生成且 164MiB CMA 被无属主搁浅（另缺 `qcom,demura`）

- **编号 & 标题**：`P1-06` — [P1] qcom_dma_heaps: `qcom,display` DT 节点挂在 `&soc` 而非 `qcom,dma-heaps` 下，`/dev/dma_heap/qcom,display` 不生成且 164MiB CMA 被无属主搁浅（另缺 `qcom,demura`）

- **原厂行为（IDA 证据）**：原厂 `dma-heaps` 为内核内置，无独立 `.ko`。原厂 DT 证据：`tmpdev/stock/stock-runtime.dts:18847-18907` 中 `qcom,display`（`qcom,dma-heap-name = "qcom,display"`、`qcom,dma-heap-type = <0x02>`、`qcom,max-align = <0x09>`、`memory-region = <0x227>`）与 `qcom,qseecom`、`qcom,qseecom-ta`、`qcom,user_contig`、`qcom,demura`（`0x228`）等同属 **`qcom,dma-heaps` 节点的子节点**；`phandle 0x227` 对应 `stock-runtime.dts:315` 的 `non_secure_display_region`（`shared-dma-pool`, `reusable`, `size = 0xa400000` = 164MiB）。原厂 HAL 库证据：`libmemutils.so`、`libcpion.so`、`libcvp2_1.so`、`libeva.so`、`libqcodec2_core.so` 均包含字符串 `"qcom,display"`。
- **我们 7.3 现状**：`src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-liuqin-camera-vendor.dtsi:196-201` 把 `qcom_display_heap: qcom,display` 放在 `&soc` 下，与 `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:584` 的 `qcom_dma_heaps: qcom,dma-heaps` 平级。而 `src/ack-7.3/drivers/dma-buf/heaps/qcom_dt_parser.c:131,136,158` 的 `parse_heap_dt` 只遍历 `pdev->dev.of_node`（即 `qcom,dma-heaps`）的直接子节点。因此 `qcom,display` 从未被创建；`non_secure_display_region`（camera-vendor.dtsi:186-192 声明）也未被任何 `heap_dt_init`（qcom_dt_parser.c:89-90）调用 `of_reserved_mem_device_init_by_idx` 绑定设备，成为无属主的私有 CMA 池。实测日志 `tmpdev/after-ida-all-dmesg.txt` 有 `CAM_ERR: CAM-MEM: cam_mem_mgr_get_dma_heaps: 533 qcom,display heap not found`（随后 `rc=0` 走 fallback）。此外 stock 同级的 `qcom,demura`（heap region 40MiB）也未在我们的 DT 中声明。
- **影响评估**：`/dev/dma_heap/qcom,display` 不存在。HyperOS 3 相机/C2/显示链通过 `BufferAllocator` 按名请求 `qcom,display` 时会失败并回退到 `qcom,system`（当前 50MP 预览/JPEG 与 C2 已验证出帧即建立在 fallback 之上），但在需要物理连续显示 CMA 大块的场景下分配成功率与内存连续性不如原厂；同时 164MiB `non_secure_display_region` 被预留却不能通过 heap 分配（若 `reusable` CMA 池仅本设备可用则长期闲置浪费约 164MiB RAM）。另 `qcom_bitstream_contig_heap.c:69` 在开启模块参数 `enable_bitstream_contig_heap` 时也依赖 `dma_heap_find("qcom,display")`（当前默认参数为 0，未触发）。
- **建议修法**：把 `qcom_display_heap: qcom,display` 节点从 `&soc` 移入 `sm8475-xiaomi-liuqin.dts` 的 `qcom,dma-heaps` 节点内部（保留 `qcom,dma-heap-name/type/max-align/memory-region` 原值不变，确保 `memory-region` 在顶层 `reserved-memory` 内指向 `non_secure_display_region`），让 `parse_heap_dt` 自动完成 CMA init 与 `dma_heap_add("qcom,display")`。若需要 `qcom,demura` 可按 stock `0x228` 同步补充（非必需，需确认内存预算）。

---

### 07. [P1] SMMU：`qcom,iommu-vmid` 页表安全共享只应用于 vidc/cvp，遗漏 `smmu_sde_sec_cb`（vmid 10）与 `fastrpc_compute_cb9`（vmid 10）

- **编号 & 标题**：`P1-07` — [P1] SMMU：`qcom,iommu-vmid` 页表安全共享只应用于 vidc/cvp，遗漏 `smmu_sde_sec_cb`（vmid 10）与 `fastrpc_compute_cb9`（vmid 10）

- **原厂行为（IDA 证据）**：原厂 SMMU 框架为内核内置，无独立 `.ko`；原厂 DT 中带 `qcom,iommu-vmid` 的 context-bank 节点（`tmpdev/stock/stock-runtime.dts`）包括：
  - `qcom,smmu_sde_sec_cb`（:32386）：`compatible = "qcom,smmu_sde_sec"`、`qcom,iommu-vmid = <0x0a>`（10 = `VMID_CP_PIXEL`）、`iommus = <... 0x2801 0x0>, <... 0x2c01 0x0>`、`qcom,iommu-dma-addr-pool = <0x20000 0xfffe0000>`；
  - `qcom,msm_fastrpc_compute_cb9`（:12421）：`compatible = "qcom,msm-fastrpc-compute-cb"`、`qcom,iommu-vmid = <0x0a>`、`qcom,iommu-dma-addr-pool = <0x60000000 0x78000000>`；
  - `qcom_cedev_s_cb`（:7295）：`compatible = "qcom,qcedev,context-bank"`、`qcom,iommu-vmid = <0x09>`（我们 DT 未启用该节点）；
  - 以及 3 个 vidc secure cb（vmid 0xb/0x9/0xa）与 2 个 cvp secure cb（vmid 0xb/0xa）。
  我们 `arm-smmu-qcom.c:539-541` 自己引用的原厂共享契约注释也写明：带 `qcom,iommu-vmid` 的 CB 页表必须对该安全 VMID 可读，否则安全侧 SMMU walker 无法访问页表。
- **我们 7.3 现状**：`src/ack-7.3/drivers/iommu/arm/arm-smmu/arm-smmu-qcom.c:546-553` 的 `qcom_smmu_init_context` 只有在 compatible 为 `"qcom,msm-vidc,context-bank"` 或 `"qcom,msm-cvp,context-bank"` 时才设置 `smmu_domain->secure_vmid = val` 并替换 `pgtbl_cfg->alloc/free = qcom_secure_alloc_pages/qcom_secure_free_pages`。我们的 DT 中 `sde_smmu_sec_cb`（`sm8475-liuqin-sde-display.dtsi:736-743`，compatible `"qcom,smmu_sde_sec"`，vmid `<10>`）和 `qcom,msm_fastrpc_compute_cb9`（`sm8475-xiaomi-liuqin.dts:3474` 起，compatible `"qcom,msm-fastrpc-compute-cb"`，`qcom,iommu-vmid = <0x0a>`）均满足不了这个 compatible 白名单，因此它们的 S1 页表仍用默认 `alloc_pages`（HLOS 独占，`src/ack-7.3/drivers/iommu/arm/arm-smmu/arm-smmu-qcom.c:453-493` 的 `qcom_scm_assign_mem` 共享流程不会被调用）。dmesg 证实 `soc:qcom,smmu_sde_sec_cb` 已被配置 IOMMU group 15 和 DMA IOVA 窗口（`after-ida-all-dmesg`/`last-dmesg` 有 `Adding to iommu group 15` 与 `iommu-dma: IOVA window` 日志），即 attach 路径会走到上述 `init_context`。
  - 补充核对（正面项）：`qcom,iommu-dma-addr-pool` 已由 `src/ack-7.3/drivers/iommu/dma-iommu.c:706-727` 实现（支持 `qcom,iommu-group` phandle 和直接 `dev->of_node` 两种来源，设置 `geometry.force_aperture`），所有 stock `addr-pool` 窗口均有覆盖，此处无差异。
- **影响评估**：普通非安全显示（`smmu_sde_unsec_cb`）与普通 fastrpc 计算不受影响（新内核日志 `after-ida-all-dmesg.txt` 中 context fault 为 0）。但在特定场景——安全显示通路使用 `smmu_sde_sec`（SID `0x2801`/`0x2c01`，例如 TUI/安全视频层走该 secure context bank）或在 `compute_cb9` 上进行安全 VMID 10 的 fastrpc 安全会话时——安全侧 SMMU 页表遍历读取 HLOS 独占的页表页，会导致 SMMU table-walk 权限错误/安全侧 fault。`smmu_sde_unsec` 当前正常显示不等于 `smmu_sde_sec` 的 secure walker 权限就绪。
- **建议修法**：最小改法是在 `arm-smmu-qcom.c:546` 去掉 compatible 限制，直接对所有 `dev->of_node` 存在且 `!of_property_read_u32(dev->of_node, "qcom,iommu-vmid", &val)` 且 `val != VMID_HLOS` 的 context domain 启用 `secure_vmid` + `qcom_secure_alloc_pages/qcom_secure_free_pages`（与原 RFC 通用语义一致；`qcom_cedev_s_cb` 未在 DT 中启用不会受影响）。保守改法是把 `"qcom,smmu_sde_sec"` 与 `"qcom,msm-fastrpc-compute-cb"` 加入 `of_device_is_compatible` 白名单。注意 `qcom_secure_free_pages` 的 `PERM_EXEC` 回填对非可执行页表页无不良影响（SMMU 页表本就不需要 PXN 执行权限）。
  - **主控复核补充（F01.md）**：主控核实 `arm-smmu-qcom.c:540-553` 白名单确实只有 `msm-vidc`/`msm-cvp`。普通非安全显示不受影响；影响安全显示层（`smmu_sde_sec_cb` SID `0x2801`/`0x2c01`）及 secure fastrpc cb9 的安全 walker 读页表权限。修法采用保守白名单加入 `"qcom,smmu_sde_sec"`（并视 secure fastrpc 实际启用情况决定 cb9），避免对所有非安全 `compute` cb 强制开 secure 分配。

---

### 08. [P1] secure system heap：`mem_buf` stub 给 `STATIC_VM` vmperm 硬编码 HLOS RWX 权限，导致 `qcom,secure-pixel/non-pixel` 可被 mmap/vmap/CMO 进而触发 XPU

- **编号 & 标题**：`P1-08` — [P1] secure system heap：`mem_buf` stub 给 `STATIC_VM` vmperm 硬编码 HLOS RWX 权限，导致 `qcom,secure-pixel/non-pixel` 可被 mmap/vmap/CMO 进而触发 XPU

- **原厂行为（IDA 证据）**：原厂 secure system heap 与真实 Gunyah `mem_buf` 为内置/techpack 代码；真实 `mem_buf_vmperm_alloc_staticvm` 实现在树内源码 `src/ack-7.3/drivers/soc/qcom/mem_buf/mem_buf_dma_buf.c:161-168`（内部调用 `mem_buf_vmperm_update_state`，该函数 `mem_buf_dma_buf.c:86-90` 将 `vmperm->current_vm_perms` 初始化为 0，只有当 ACL `vmids[i] == current_vmid`（HLOS = 3，`secure_buffer.h:19`）时才设为 `perms[i]`）。对于安全像素堆，`vmids[0]` 是 `VMID_CP_PIXEL`(10) 或 `VMID_CP_NON_PIXEL`(11)，不是 HLOS(3)，因此原厂真实实现里 `current_vm_perms = 0`，`mem_buf_vmperm_can_mmap`（`mem_buf_dma_buf.c:369` 检查 `PERM_READ`）/`can_vmap`/`can_cmo` 全部返回 `false`。也就是说原厂 secure-pixel/non-pixel 堆导出的 dmabuf **禁止 HLOS mmap/vmap/CMO**。原厂用户态 `libcvp2_1.so`/`libeva.so`/`libadsprpc.so` 等通过 `BufferAllocator` 分配这些安全堆，正是依赖导出侧这一权限约束。
- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/dma-buf/heaps/qcom_secure_system_heap.c:566-569` 用 `vmid = get_secure_vmid(sys_heap->vmid)`（10 或 11）调用 `mem_buf_vmperm_alloc_staticvm(table, &vmid, &perms, 1)`。
  - 但当前 `.config` 为 `CONFIG_QCOM_MEM_BUF_STUB=y`、未开 `CONFIG_QCOM_MEM_BUF`，链接的是 `src/ack-7.3/drivers/soc/qcom/mem_buf_stub.c`：`mem_buf_vmperm_alloc_staticvm`（:62-68）直接走 `mem_buf_vmperm_stub_alloc`，后者在 :52 **无视传入的 `vmids/perms`**，硬编码 `vmperm->current_vm_perms = PERM_READ | PERM_WRITE | PERM_EXEC`。
  - 于是 `mem_buf_stub.c:147-167`（`can_mmap`）、:170-182（`can_vmap`）、:133-145（`can_cmo`）在 `mapcount > 0` 时全部返回 true。而 `src/ack-7.3/drivers/dma-buf/heaps/qcom_sg_ops.c:397-422`（`qcom_sg_mmap`）先调 `mem_buf_vmperm_pin` 使 `mapcount` 从 0 变 1，再调 `can_mmap`——检查必过，随后 `remap_pfn_range` 把安全页直接映射给用户态。`can_cmo` 在 `mapcount > 0` 后也为 true，`begin_cpu_access` 会对非 HLOS 拥有的物理页做缓存维护。
- **影响评估**：任何用户态客户端（如 codec/secure display 协商或测试程序）对 `qcom,secure-pixel` / `qcom,secure-non-pixel` 分配出的 dmabuf 执行 `mmap`（或 `dma_buf_vmap` 内核映射）并读写时，CPU 访问已不再属于 HLOS 物理页，会直接触发 hypervisor XPU 访问权限违规 / 硬复位（这正是 P0/P1 级“确定性权限错误”路径；之所以未在常规测试爆发，是因为常规非安全 C2 用的是 `qcom,system`，尚未走到 `mmap` secure-pixel dmabuf 的场景）。按简报分级定义，属“特定场景下触发的权限/安全硬件保护错误”，定 P1。
- **建议修法**：在 `mem_buf_stub.c` 中给 `struct mem_buf_vmperm` 保存传入的 `vmids/perms`（至少按 `mem_buf_dma_buf.c:74-91` 的语义计算 `current_vm_perms`：`mem_buf_vmperm_alloc` 传 `vmid=VMID_HLOS, perms=RWX` 时结果为 `RWX`；`alloc_staticvm` 传 `vmids/perms` 时仅在 ACL 含 `VMID_HLOS` 时给 HLOS 对应权限，否则为 0），使 `alloc_staticvm` 的安全堆 `current_vm_perms = 0`，`can_mmap/can_vmap/can_cmo` 自然全部返回 false。另外注意 `mem_buf_stub.c:90` 对 `STATIC_VM` 释放时**不要**做 reclaim/unassign（当前实现只对 `LENDSHARE` reclaim 是正确的，保持安全页留在安全池的设计不变）。
  - **主控复核补充（F01.md）**：主控核实 `mem_buf_stub.c:52` 硬编码 RWX、`:62-68` `alloc_staticvm` 忽略传入 `vmids/perms`；触发需客户端对安全堆 dmabuf 做 mmap/vmap/CMO（常规非安全 C2 用 `qcom,system` 不触发），故定 P1 而非 P0。

---

### 09. [P1] camera/cam_req_mgr: 长曝光 SOF watchdog 超时余量与复位基准由原厂 5000 ms 误用为 1000 ms

- **编号 & 标题**：`P1-09` — [P1] camera/cam_req_mgr: 长曝光 SOF watchdog 超时余量与复位基准由原厂 5000 ms 误用为 1000 ms

- **原厂行为（IDA 证据）**：`camera.ko :: cam_req_mgr_link_control@0x9180` 在 `CAM_REQ_MGR_LINK_ACTIVATE` 分支调用 `crm_timer_init(&link->watchdog, 2 * init_timeout + 5000, ...)`；`camera.ko :: __cam_req_mgr_validate_crm_wd_timer@0xa2a4` 中所有余量/默认值均为常量 `5000`（`n5000_1 = v10 + 5000`、`n5000_1 = v14 + 5000`、`if (v10 || *v16 < 5001)`、`crm_timer_modify(timer, 5000)`）。该函数在 `__cam_req_mgr_process_req` 内作为长曝光看门狗修正逻辑调用。
- **我们 7.3 现状**：`src/ack-7.3/techpack/camera/drivers/cam_req_mgr/cam_req_mgr_core.h:18` 定义 `#define CAM_REQ_MGR_WATCHDOG_TIMEOUT 1000`，而 `#define CAM_REQ_MGR_WATCHDOG_TIMEOUT_DEFAULT 5000`（第 19 行）在全代码库无任何调用点。`cam_req_mgr_core.c:735-761`（`__cam_req_mgr_validate_crm_wd_timer`，第 1993 行注释即为 `Check for any long exposure settings`，另在第 1946 行帧跳过时调用）和 `cam_req_mgr_core.c:4630`（link activate `crm_timer_init` 初值 `init_timeout + CAM_REQ_MGR_WATCHDOG_TIMEOUT`）全部用了 1000 宏：导致 link 激活初值为 `2*init_timeout + 1000`（原厂 `+5000`），长曝光修正为 `timeout + 1000`（原厂 `+5000`），且 `!next_frame_timeout && expires > 1000` 时把看门狗**主动缩短**到 `1000 ms`（原厂只在 `expires > 5000` 时缩短到 `5000 ms`）。
- **影响评估**：正常 30 fps 预览（帧周期 33 ms）不触发；但在长曝光/夜景多帧/Pro 手动快门（1–4 s 级）或首帧出帧较慢（>2*init_timeout+1s）场景下，原厂 5 s 保护窗口被我们缩成 1 s，看门狗 `__cam_req_mgr_sof_freeze` 会提前触发，向 HAL 上报 SOF freeze/链路错误并触发错误恢复、掉帧甚至相机会话异常。属于原厂明确的时序参数回归。
- **建议修法**：将 `cam_req_mgr_core.c:735,741,744,750,753,755,759,761` 及 `:4630` 处的 `CAM_REQ_MGR_WATCHDOG_TIMEOUT` 全部替换为 `CAM_REQ_MGR_WATCHDOG_TIMEOUT_DEFAULT`（5000），与原厂 `cam_req_mgr_link_control` 和 `__cam_req_mgr_validate_crm_wd_timer` 完全一致。
  - **主控复核补充（F02.md）**：主控核实 `cam_req_mgr_core.c:4624` 已有 `init_timeout = (2 * control->init_timeout[i])`，故 `:4630` 初值确为 `2*init_timeout + 1000`（原厂 `2*init_timeout + 5000`），改宏即可精确恢复原厂时序。

---

### 10. [P1] synx: CSL/CAMERA_ID_TBL 哈希项不再持有 `synx_coredata` 引用，`synx_bind` 中 `update_handle` 存在并发 UAF 窗口

- **编号 & 标题**：`P1-10` — [P1] synx: CSL/CAMERA_ID_TBL 哈希项不再持有 `synx_coredata` 引用，`synx_bind` 中 `update_handle` 存在并发 UAF 窗口

- **原厂行为（IDA 证据）**：`synx-driver.ko :: synx_util_save_data@0xa7e0` 对 `n0xFF == 0`（`SYNX_CAMERA_ID_TBL`/`SYNX_TYPE_CSL`）和 `n0xFF == 1`（`SYNX_GLOBAL_KEY_TBL`）两个分支**都执行** `_X0 = a3 + 144` 的 `kref_get`（`a3` 为 `synx_coredata *`，+144 即 `synx_coredata.refcount`，由 `synx_util_init_coredata@0x7b4c` 初始化 `*(a1+144)=1` 证实）；`synx_util_destroy_data@0x8504` **无条件**对 `entry->data + 144` 执行 `kref_put`（减到 1 调 `synx_util_destroy_coredata`），保证哈希项在哈希表中或仍被 `retrieve_data` 引用期间，`entry->data` 指向的 `synx_obj` 不会被释放。
- **我们 7.3 现状**：12-25 提交 `135a98f11` 原本在 `save_data` 为 `CAMERA_ID_TBL` 加了 `synx_util_get_object(data)` 并在 `destroy_data` 无条件 `put_object`；但随后的 `92015eb1b`（“sync ACK 6.12 ... fixes”）在 `src/ack-7.3/drivers/media/platform/msm/synx/synx_util.c:1284-1289` 删掉了 `SYNX_CAMERA_ID_TBL` 分支的 `synx_util_get_object`，并在 `synx_util.c:1388-1389` 改成仅 `if (entry->tbl == SYNX_GLOBAL_KEY_TBL) synx_util_put_object(...)`。虽然当前 `get/put` 自身对称（不泄漏），但哈希项/entry 引用不再钉住 `entry->data` 的 `synx_coredata` 生命周期。`synx_util_update_handle`（`synx_util.c:624-636`，由 `synx_bind` 在 `synx.c:878` 调用）通过 `synx_util_retrieve_data` 拿到 entry（只 `kref_get(&entry->refcount)`）后，读取 `entry->data` 并执行 `synx_data->synx_obj = entry->data; synx_util_get_object(synx_data->synx_obj)`。
- **影响评估**：CSL 类型（type 0）是相机 CSL 同步对象真实使用的绑定类型——dmesg（`after-ida-all-dmesg.txt` 6.004s）明确有 `synx: registered bind ops type 0 for cam_sync`。当用户态/内核线程在 `synx_bind` 调用 `update_handle`（已从哈希取到 entry、持有 entry kref）的同时，另一线程释放原 `synx_obj` 最后一个 handle 引用，`synx_util_object_destroy`（`synx_util.c:162-167`）会把 entry `hash_del` 并 `kref_put`，entry 本身因新读者持有 kref 而未释放，但 `entry->data` 指向的 `synx_obj` 可被释放并 `vfree`；随后 `update_handle` 对悬空的 `entry->data` 调 `synx_util_get_object`（kref_get）造成 UAF。属非必现并发竞态，但破坏原厂生命周期保护。
- **建议修法**：恢复原厂对称生命周期语义：`synx_util_save_data` 的 `SYNX_CAMERA_ID_TBL` 分支也调用 `synx_util_get_object(data)`，`synx_util_destroy_data` 去掉 `entry->tbl` 判断、对所有表统一 `synx_util_put_object(entry->data)`（`entry->data` 两种调用来源均为 `synx_coredata *`，`synx.c:950` 与 `synx_util.c:1037` 已核实）。这样无需改 `hash_key_data` 结构体也可删除 `tbl` 字段（非必须）。
  - **主控复核补充（F02.md）**：主控对照 stock IDA `synx_util_save_data@0xa7e0`（`n0xFF==0` 与 `n0xFF==1` 两分支均对 `a3+144` 原子引用 +1）与 `synx_util_destroy_data@0x8504`（无条件对 `+144` `kref_put`），确认我们 `synx_util.c:1284-1289` 漏 `get_object`、`:1388-1389` 仅 `GLOBAL_KEY_TBL` `put_object` 的回归属实。

---

### 11. [P1] camera/IFE: `cam_ife_mgr_config_hw` 的 config_done 完成等待超时由原厂 600 ms（150 jiffies）缩短为 60 ms

- **编号 & 标题**：`P1-11` — [P1] camera/IFE: `cam_ife_mgr_config_hw` 的 config_done 完成等待超时由原厂 600 ms（150 jiffies）缩短为 60 ms

- **原厂行为（IDA 证据）**：`camera.ko :: cam_ife_mgr_config_hw@0xc0f84`（内联 config-done 等待块 `0xc29c8`–`0xc2ac4`）在满足条件（`cfg->init_packet` 或 MUP 标志 `[x22+2856]` 或 `ctx->ctx_config & CAM_IFE_CTX_CFG_SW_SYNC_ON`（`[x20+6036]` bit1）时，对 `ctx+0x1670`（`config_done_complete`）调用 `cam_common_wait_for_completion_timeout`，反汇编 `0xc29d0: mov w1, #0x96`（150）、`0xc29d4: bl cam_common_wait_for_completion_timeout`。`cam_common_wait_for_completion_timeout@0x297a4` 已反编译确认第二参数为 jiffies（乘默认 1 的 `timeout_multiplier` 后直接传 `wait_for_completion_timeout`）；原厂 HZ=250（由 CCI `375` jiffies=`msecs_to_jiffies(1500)`、CDM `75` jiffies=300 ms 多重佐证），故 150 jiffies = **600 ms**。超时分支（`0xc2a50` 起）打印 `"config done completion timeout for req_id=%llu ctx_index %d"`（格式串经 `.rela.text` `R_AARCH64_ADD_ABS_LO12_NC` 重定位解析核实），调用 `cam_cdm_detect_hang_error(ctx->cdm_handle)`（`0xc2a8c`），若返回负值则调 `cam_cdm_dump_debug_registers`（`0xc2abc`）并返回 `-110 (-ETIMEDOUT)`（`0xc2ac0`）；成功分支用 `jiffies_to_msecs` 打印 `rem_msecs:%lu`。
- **我们 7.3 现状**：`src/ack-7.3/techpack/camera/drivers/cam_isp/isp_hw_mgr/cam_ife_hw_mgr.c:6079-6107`：条件、日志格式、`cam_cdm_detect_hang_error` → `cam_cdm_dump_debug_registers` / `-ETIMEDOUT` 分支以及成功时更新 `current_mup`/`curr_num_exp` 的代码均与原厂一致，但第 6083 行超时写为 `msecs_to_jiffies(60)`。已核对编译配置 `out/ack-7.3/include/generated/autoconf.h` 中 `#define CONFIG_HZ 250`，故实际超时为 **15 jiffies = 60 ms**，只有原厂的 1/10。
- **影响评估**：该等待位于 `cam_cdm_submit_bls` 之后，覆盖 init packet、MUP（`mup_en`，多曝光/多帧曝光比更新常见）及 SW_SYNC_ON 配置。60 ms 窗口过短：一旦 CDM work 已从队列取出（`work_record` 递减）但 CDM/总线/MIPI 耗时超过 60 ms，`cam_cdm_detect_hang_error` 返回 -1（`cam_cdm_hw_core.c:1889-1900` 仅检查 `work_record`），随即转储寄存器并返回 `-ETIMEDOUT` 导致本次配置失败；即便 `work_record` 非 0 被识别为工作队列延迟，也会比原厂早 10 倍打印错误日志并进入异常检查分支。属于明确的硬件时序参数错误。
- **建议修法**：将 `cam_ife_hw_mgr.c:6083` 的 `msecs_to_jiffies(60)` 改为 `msecs_to_jiffies(600)`（或直接写 `150` 与原厂立即数一致），其余分支代码无需改动。
  - **主控复核补充（F02.md）**：主控用 `objdump` 直接核实原厂 `camera.ko` `0xc29d0: mov w1, #0x96`（150 jiffies，`CONFIG_HZ=250` → 600ms）vs 我们 `cam_ife_hw_mgr.c:6083` `msecs_to_jiffies(60)`。

---

### 12. [P1] camera/CSIDv2: CSID v2 内部复位完成等待超时由原厂 600 ms（150 jiffies）缩短为 100 ms，降低 MIPI/CSID 自恢复成功率

- **编号 & 标题**：`P1-12` — [P1] camera/CSIDv2: CSID v2 内部复位完成等待超时由原厂 600 ms（150 jiffies）缩短为 100 ms，降低 MIPI/CSID 自恢复成功率

- **原厂行为（IDA 证据）**：`camera.ko :: cam_ife_csid_ver2_internal_reset@0x704ac` 内联 `cam_ife_csid_ver2_wait_for_reset`（反汇编 `0x705d0`–`0x705d8`）：`x0 = hw_info + 0x38`（`hw_complete`），`mov w1, #0x96 (150)`，`bl cam_common_wait_for_completion_timeout`，即等待 **150 jiffies = 600 ms**（HZ=250）。超时日志格式串经重定位核实为 `"CSID[%d], sync-mode[%d] reset time out"`（`0x70678` 处 `cam_print_log`），成功时亦打印 `rem_msecs:%lu`（`0x70630`），超时返回 `-110 (-ETIMEDOUT)`，末尾 `reinit_completion`。复位寄存器值本身：对 `n2 != HW_RST || sync_mode != SLAVE(2)` 写 `reset_cfg`（`rst_mode_immediate_val` 固定 + 按 `rst_location` 选 `rst_loc_path_only_val`/`rst_loc_complete_csid_val`，字段索引 80/81/83 已用头文件结构体成员表核对）和 `reset_cmd`（SW_RST(1)→`rst_cmd_sw_reset_complete_val`，HW_RST(2)→`rst_cmd_hw_reset_complete_val`），与 4 参数版本在本机两个调用点（`cam_ife_csid_ver2_reset@0x70334` 的 GLOBAL→(SW_RST, COMPLETE) 和 PATH→(HW_RST, PATH_ONLY)）完全等价。
- **我们 7.3 现状**：`src/ack-7.3/techpack/camera/drivers/cam_isp/isp_hw_mgr/isp_hw/ife_csid_hw/cam_ife_csid_hw_ver2.c:38` 定义 `#define CAM_IFE_CSID_RESET_TIMEOUT_MS 100`，`cam_ife_csid_ver2_wait_for_reset`（`:1870-1872`）使用 `msecs_to_jiffies(CAM_IFE_CSID_RESET_TIMEOUT_MS)` = 25 jiffies = **100 ms**（HZ=250）。本机 SM8475 使用 IFE CSID v2 驱动（`cam_ife_csid680.h`/`780.h`），GLOBAL（`:1991` SW_RST）和 PATH（`:1998` HW_RST）复位均走此函数（`:1964` 调 `cam_ife_csid_ver2_wait_for_reset`）。
- **影响评估**：CSID 复位/错误恢复时，若传感器 MIPI 停流或 CSID 状态机清理耗时在 100–600 ms 之间（原厂允许范围内），我们会提前返回 `-ETIMEDOUT` 并判定复位失败。而在恢复路径 `cam_ife_mgr_recover_hw`（我们 `cam_ife_hw_mgr.c:12234-12240` 与原厂 `@0xc470c` 逻辑一致）中，`cam_ife_hw_mgr_reset_csid` 一旦返回非 0 就直接 `return rc` 中止恢复，不会执行后续 VFE reset 和 `cam_ife_mgr_restart_hw` 重启流程，从而把可恢复的 CSID 异常放大成相机会话恢复失败。
- **建议修法**：将 `cam_ife_csid_hw_ver2.c:38` 的 `CAM_IFE_CSID_RESET_TIMEOUT_MS` 改为 `600`（`msecs_to_jiffies(600)` 在 HZ=250 下正好等于原厂 150 jiffies）。**不要改动 `cam_ife_csid_hw_ver1.c` 的同名宏**：已核对原厂 ver1 `global_reset`/`hw_reset` 为 25 jiffies（100 ms）、path reset 为 250 jiffies（1000 ms），与我们 ver1 现有 100/1000 ms 完全一致。
  - **主控复核补充（F02.md）**：主控用 `objdump` 核实原厂 `0x705d4: mov w1, #0x96`（150 jiffies = 600ms）vs 我们 `cam_ife_csid_hw_ver2.c:38` `CAM_IFE_CSID_RESET_TIMEOUT_MS 100`。只改 ver2，切勿改 ver1（stock ver1 已一致）。

---

### 13. [P1] fsa4480→mbhc 消费链（`mbhc_dlkm`/`wcd-mbhc-v2.c`）: USB-C 模拟耳机插入不切 UART/音频物理开关（GPIO12 `aud_active`），拔出分支被未定义宏整体编译为空

- **编号 & 标题**：`P1-13` — [P1] fsa4480→mbhc 消费链（`mbhc_dlkm`/`wcd-mbhc-v2.c`）: USB-C 模拟耳机插入不切 UART/音频物理开关（GPIO12 `aud_active`），拔出分支被未定义宏整体编译为空

> 跨模块消费者说明：`wcd-mbhc-v2.c` 编进 `mbhc_dlkm.ko`（不在本批 11 个 ko 名称清单内），但它是 `fsa4480` blocking notifier 的注册消费者（`wcd_mbhc_start` 调 `fsa4480_reg_notifier`，任务 3 显式要求审此消费链），单独列出供主控与 mbhc 审计合并去重。

- **原厂行为（IDA 证据）**：
  - `mbhc_dlkm.ko :: wcd_mbhc_start@0x4f18`（`decomp/F04-mbhc-consumer-init-start.c:511-518`）：检查 `qcom,uart-audio-sw-gpio` 属性并 `of_parse_phandle(..., "qcom,uart-audio-sw-gpio", 0)`，把得到的 device_node 存入 `mbhc_cfg` 结构偏移 `+104` 处。
  - `mbhc_dlkm.ko :: wcd_mbhc_usbc_ana_event_handler@0x58a8`（size=352，`decomp/F04-mbhc-consumer-usbc-handler.c` 全文已核对；`x0` 为 `nb`，`container_of` 偏移 -1024 还原 `mbhc`）：
    - `mode == 1`（`TYPEC_ACCESSORY_AUDIO`）：取 `*( *(mbhc+144) + 104 )`（即保存的 phandle）调用 `msm_cdc_pinctrl_select_active_state(np)`，打印 `"disable uart"`；随后通过 `mbhc_cb+128`（按 `struct wcd_mbhc_cb` 逐成员数偏移，128 正好对应 `clk_setup`）连续调用 `clk_setup(component, 0)` 和 `clk_setup(component, 1)`；再对检测寄存器描述符连续两次 `snd_soc_component_update_bits`（先写 0 清 mask，再写 `1 << shift` 置位，用于重新触发线路检测使能）。
    - `mode != 1`（含拔出 `mode = TYPEC_ACCESSORY_NONE = 0`，无宏裁剪）：调用 `msm_cdc_pinctrl_select_sleep_state(np)`，打印 `"enable uart"` 后返回 0。
  - DT 证据（`tmpdev/stock/stock-runtime.dts`）：
    - `:32700` `msm_cdc_pinctrl@12`（`compatible = "qcom,msm-cdc-pinctrl"`，`phandle = <0x5ef>`，`pinctrl-names = "aud_active", "aud_sleep"`）。
    - `:4602-4635` `uart_audio_en_idle`（`pins = "gpio12"`，`output-low; bias-pull-down`）与 `uart_audio_en_active`（`pins = "gpio12"`，`output-high; bias-disable`）。即 **GPIO12 是模拟音频/UART 物理切换 GPIO，高电平切到模拟音频（关闭 UART 功能），低电平还给 UART**。
    - `:23709` 声卡节点带 `qcom,uart-audio-sw-gpio = <0x5ef>`，`qcom,msm-mbhc-usbc-audio-supported = <1>`；声卡 `qcom,model = "waipio-mtp-snd-card"`（`:23731`）。

- **我们 7.3 现状**：
  - `src/ack-7.3/techpack/audio/asoc/codecs/wcd-mbhc-v2.c:1717-1775`：
    - 整个文件（全 techpack）均无 `uart-audio-sw-gpio`、`msm_cdc_pinctrl_select_active_state`、`msm_cdc_pinctrl_select_sleep_state` 调用。
    - `mode == TYPEC_ACCESSORY_AUDIO` 分支（`:1730-1746`）只执行 `clk_setup(component, true)`（无先 `false` 再 `true`）和 `WCD_MBHC_REG_UPDATE_BITS(WCD_MBHC_L_DET_EN, 1)`，不切 pinctrl；原本插入后触发一次插拔检测的 `wcd_mbhc_swch_irq_handler` 被包在 `#if IS_ENABLED(CONFIG_QCOM_WCD_USBSS_I2C)`（`:1747-1755`）内。
    - `mode < TYPEC_MAX_ACCESSORY` 分支（`:1756-1770`）内部**全部代码**被 `#if IS_ENABLED(CONFIG_QCOM_WCD_USBSS_I2C)` 包住。本机配置只定义了 `CONFIG_QCOM_FSA4480_I2C`（`asoc/codecs/waipioautoconf.h:44`），未定义 `CONFIG_QCOM_WCD_USBSS_I2C`。已用 `aarch64-linux-gnu-objdump` 反汇编我们的 `tmpdev/ack7.3/desktop-ramdisk/mbhc_dlkm.ko` 中 `wcd_mbhc_usbc_ana_event_handler` 核实：`mode != 1` 且 `!= TYPEC_MAX_ACCESSORY` 直接返回 0，无任何寄存器/pinctrl/插拔状态处理。
  - `src/ack-7.3/techpack/audio/include/asoc/wcd-mbhc-v2.h:427-444`：`struct wcd_mbhc_config` 末尾无 `uart_audio_sw_np` 成员，`sizeof` = 96（我方 `waipio.o` `.data` 实测符号大小 96），原厂为 112（stock `machine_dlkm.ko` 符号 0x508 size 112），偏移 0..95 之前的布局完全一致。`wcd_mbhc-v2.c:1786-1835` `wcd_mbhc_start` 只解析 `fsa4480-i2c-handle` 到 `mbhc->aatc_dev_np`（`:1826-1828`），不解析 `qcom,uart-audio-sw-gpio`。
  - DT 与依赖函数均已就绪、只差软件消费：
    - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-liuqin-audio-vendor.dtsi:276-282` 已定义 `msm_cdc_pinctrl_12: msm_cdc_pinctrl@12`（`pinctrl-names = "aud_active", "aud_sleep"`，指向 `uart_audio_en_active`/`uart_audio_en_idle`）；`:777` 已定义 `qcom,uart-audio-sw-gpio = <&msm_cdc_pinctrl_12>`，`:797` 已有 `qcom,msm-mbhc-usbc-audio-supported = <1>`。该 dtsi 经 `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:3318` `#include` 生效。
    - `src/ack-7.3/techpack/audio/asoc/codecs/msm-cdc-pinctrl.c:99` 和 `:149` 已实现并导出 `msm_cdc_pinctrl_select_sleep_state` / `msm_cdc_pinctrl_select_active_state`（原型在 `include/asoc/msm-cdc-pinctrl.h`）。

- **影响评估**：
  - 属于特定外设功能失效（`P1` 定义中的“硬件参数/引脚复用配置缺失导致特定功能失效”），非全机必现问题。Type-C 模拟耳机插入时，`fsa4480` 已经把模拟开关切到 `0x00/0x9F` 并发出 `mode=1` 通知，但：
    1. 物理切换开关 GPIO12 从不切到 `aud_active`（`output-high`），SBU/UART 复用线路仍停留在 UART/空闲侧，模拟 L/R/MIC 信号无法正确到达 WCD938x 模拟输入；
    2. 没有 stock 的 `clk_setup(0)→clk_setup(1)` 时钟/检测时序重启，也没有插入后的 `wcd_mbhc_swch_irq_handler` 主动扫描，阻抗/线控类型识别可能不触发或误判；
    3. 拔出（`mode=0`）完全不切回 `aud_sleep`（GPIO12 拉低恢复 UART），也不触发插拔状态清理，拔出后插孔状态可能残留。
  - 未在真机验证耳机（`notes/STATUS.md:69` 明确“耳机未测”），3.5mm 直连与模拟 Type-C 转接头路径不同；受影响的是经 `fsa4480` 的 USB-C 模拟音频（AATC）场景。HyperOS 3、LineageOS 及 GSI 均走同一内核通知链，都会受影响。

- **建议修法**：
  - 在 `include/asoc/wcd-mbhc-v2.h` 的 `struct wcd_mbhc_config` 末尾增加 `struct device_node *uart_audio_sw_np;`（本树内 `machine_dlkm` 与 `mbhc_dlkm` 同头文件编译，自动同步）。
  - 在 `wcd-mbhc-v2.c` `wcd_mbhc_start` 的 `enable_usbc_analog` 分支解析 `mbhc_cfg->uart_audio_sw_np = of_parse_phandle(card->dev->of_node, "qcom,uart-audio-sw-gpio", 0);`（失败可仅打印告警不致命，handler 内判空）。
  - 重写 `wcd_mbhc_usbc_ana_event_handler`（`:1717-1775`），使其对 `CONFIG_QCOM_FSA4480_I2C` 生效、不依赖 `CONFIG_QCOM_WCD_USBSS_I2C`：
    - `mode == TYPEC_ACCESSORY_AUDIO`：`msm_cdc_pinctrl_select_active_state(mbhc_cfg->uart_audio_sw_np)` → `clk_setup(comp, false); clk_setup(comp, true);` → `WCD_MBHC_REG_UPDATE_BITS(WCD_MBHC_L_DET_EN, 1)`；并在 `mbhc->current_plug == MBHC_PLUG_TYPE_NONE` 时按现有 `lock_sleep` 配对执行一次 `wcd_mbhc_swch_irq_handler(mbhc)`（可参考原 `:1748-1754` 逻辑去掉 WCD_USBSS 宏限制）。
    - `else if (mode < TYPEC_MAX_ACCESSORY)`：先 `msm_cdc_pinctrl_select_sleep_state(mbhc_cfg->uart_audio_sw_np)`；保留我方原有的 `L_DET_EN` 读取及 `detection_type == 0` 时的 `wcd_mbhc_swch_irq_handler` + `lock_sleep` 配对清理逻辑（脱离 `WCD_USBSS` 宏和 `wcd_usbss_switch_update` 调用）。
    - `#include <asoc/msm-cdc-pinctrl.h>` 并使用现成的 `msm_cdc_pinctrl_select_active_state/sleep_state`。
  - **主控复核补充（F04.md）**：本条已合并 F05 #1（同一根因，只计 1 条）。F05 #1 独立核实 `wcd_mbhc-v2.c:1716-1775` 同样缺失 `uart-audio-sw-gpio`/`msm_cdc_pinctrl_select_*` 且拔出分支被未启用的 `CONFIG_QCOM_WCD_USBSS_I2C` 包住；DT `msm_cdc_pinctrl@12` 与导出函数已就绪。只影响 USB-C 模拟耳机（AATC），不影响数字 USB 耳机。

---

### 14. [P1] FastRPC: SSR BEFORE_POWERUP 只唤醒 pending invoke，未给普通同 cid 客户端入队 `FASTRPC_DSP_SSR` 状态通知

- **编号 & 标题**：`P1-14` — [P1] FastRPC: SSR BEFORE_POWERUP 只唤醒 pending invoke，未给普通同 cid 客户端入队 `FASTRPC_DSP_SSR` 状态通知

- **原厂行为（IDA 证据）**：`frpc-adsprpc.ko :: fastrpc_restart_notifier_cb@0x320c0`（`F07-fastrpc-core.c:5037-5045`，switch `case 0` 即 `QCOM_SSR_BEFORE_POWERUP` 尾部 LABEL_114）：
  遍历驱动链表（节点偏移 `+180` 为 `fl->cid`），对每个 `fl->cid == cid` 的普通客户端**同时执行两个动作**：
  ```c
  if (*(_DWORD *)(fl + 180) == cid) {
      fastrpc_queue_pd_status(fl, cid, 4 /*FASTRPC_DSP_SSR*/, 0);  // a3=domain, a4=0(session)
      fastrpc_notify_users(fl);
  }
  ```
  其中 `fastrpc_queue_pd_status@0x39924`（`F07-fastrpc-notif.c:58-97`）`kmem_cache_alloc_trace(..., 32)` 分配 `smq_notif_rsp`，写入 `+16 domain`、`+20 session`、`+24 status`（本例 status=4 即 `FASTRPC_DSP_SSR`），挂入 `fl` 的通知链表并增加计数、`_wake_up(fl+432)` 唤醒等待者。
  用户态通过 `FASTRPC_IOCTL_NOTIF_RSP`（`_IOWR('R', 22, ...)` = `0xc00c5216`）在 `fastrpc_device_ioctl@0x352e8`（`F07-fastrpc-core.c:1008-1022`）内调用 `fastrpc_wait_on_notif_queue(&n25, v9)` 并 `copy_to_user(..., 12)` 取走这条 12 字节 `{domain, session, status}` 通知。
- **我们 7.3 现状**：`src/ack-7.3/drivers/char/adsprpc.c:2525-2539` `fastrpc_notify_drivers()`（在 `:7138-7155` `QCOM_SSR_BEFORE_POWERUP` 分支 `:7154` 被调用）：
  ```c
  hlist_for_each_entry_safe(fl, n, &me->drivers, hn) {
      if (fl->cid == cid)
          fastrpc_notify_users(fl);
      else if (fl->cid == NOTIF_DEV_CID)
          fastrpc_queue_pd_status(fl, cid, FASTRPC_DSP_SSR, 0);
  }
  ```
  这里的 `NOTIF_DEV_CID = 0x10000`（`adsprpc.c:156`），只有通过 `FASTRPC_IOCTL_GETINFO` 传入 `info=0x10000` 才会在 `fastrpc_get_info`（`adsprpc.c:6273-6275`）里把 `fl->cid` 改成 `0x10000`。普通打开 ADSP/CDSP domain 的客户端 `fl->cid` 为 `0..3`，命中 `if` 后**只调用 `fastrpc_notify_users`（唤醒 pending invoke 上下文，见 `adsprpc.c:2409`），不会调用 `fastrpc_queue_pd_status`**，而 `else if` 又排除了同 cid 普通 fd 进入 `NOTIF_DEV_CID` 分支。
  接收端 `fastrpc_wait_on_notif_queue`（`adsprpc.c:3660-3698`，由 `fastrpc_get_notif_response` `:3716-3728` 调用）在 `:3669-3670` 使用**无超时的 `wait_event_interruptible(fl->proc_state_notif.notif_wait_queue, atomic_read(&...notif_queue_count))`** 等待队列非空。
- **影响评估**：使用 `FASTRPC_IOCTL_NOTIF_RSP` 监听远端子系统状态来感知 DSP SSR 的 FastRPC 客户端（普通 domain fd，`fl->cid` 为实际 domain），在 ADSP/CDSP/SLPI 发生 SSR 时收不到 `FASTRPC_DSP_SSR(4)` 事件，通知线程会无限期阻塞在 `wait_event_interruptible`，无法及时走用户态 PD/会话重建清理流程；只能被动依赖 pending invoke 超时报错。这是 12-25 旧审计（`notes/KO-IDA-AUDIT-REPORT-20261225.md:1067-1093`）指出问题的残留：当前代码把 `queue_pd_status` 加了回来，但放进了 `NOTIF_DEV_CID` 的 `else if` 分支，原厂要求的“同 cid 两个都调”仍未实现。非每次必现（依赖客户端使用 `NOTIF_RSP` 且发生 SSR），故定 P1 而非 P0。属旧问题未修完整，非 7.3 后 27 个提交新引入。
- **建议修法**：将 `adsprpc.c:2531-2537` 的循环改为与原厂一致的同 cid 双调用（去掉 `else if` 排他关系）：
  ```c
  hlist_for_each_entry_safe(fl, n, &me->drivers, hn) {
      if (fl->cid == cid) {
          fastrpc_queue_pd_status(fl, cid, FASTRPC_DSP_SSR, 0);
          fastrpc_notify_users(fl);
      } else if (fl->cid == NOTIF_DEV_CID) {
          /* 若需保留现有 0x10000 专用监听 fd 行为可保留此 else if；
             纯对齐原厂可直接删除该 else 分支 */
          fastrpc_queue_pd_status(fl, cid, FASTRPC_DSP_SSR, 0);
      }
  }
  ```
  最小安全方案：保留 `NOTIF_DEV_CID` 分支以免破坏现有专用监听者，只把第一个分支改成先 `fastrpc_queue_pd_status(fl, cid, FASTRPC_DSP_SSR, 0)` 再 `fastrpc_notify_users(fl)`。
  - **主控复核补充（F07.md）**：主控核实 `adsprpc.c:2531-2537` `if/else if` 排他分支与 stock `fastrpc_restart_notifier_cb@0x320c0` `LABEL_114` 的 `if (fl->cid==cid) { queue_pd_status(...,4,0); notify_users(fl); }` 差异属实；`queue_pd_status` 内部用 `GFP_ATOMIC`（`adsprpc.c:2326`），在自旋锁内调用安全。

---

### 15. [P1] smcinvoke: 未启用 smcinvoke 驱动，但 HyperOS Widevine `liboemcrypto.so` 默认走 SMCInvoke，缺 `/dev/smcinvoke` 将导致 L1 初始化失败（保持不启用不安全）

- **编号 & 标题**：`P1-15` — [P1] smcinvoke: 未启用 smcinvoke 驱动，但 HyperOS Widevine `liboemcrypto.so` 默认走 SMCInvoke，缺 `/dev/smcinvoke` 将导致 L1 初始化失败（保持不启用不安全）

- **原厂行为（IDA 证据）**：`smcinvoke_mod.ko`（原厂 `vendor_dlkm` / `modules.list.second_stage:48` 包含）：
  - `smcinvoke_mod.ko :: smcinvoke_probe@0x141c8`（`F07-smcinvoke-ioctl.c`）：注册字符设备 `class="smcinvoke"`、设备名 `"smcinvoke"`（生成 `/dev/smcinvoke`），读取 DT 属性 `qcom,support-legacy_smc` 选择 invoke 命令码（无属性时 `0x32000602`），并启动 `smcinvoke_shmbridge_postprocess` 与 `smcinvoke_object_postprocess` 两个内核线程。
  - `smcinvoke_mod.ko :: smcinvoke_ioctl@0xe980`：处理 magic `0x98` 的 ioctl：`0xC0049801`（`SMCINVOKE_IOCTL_INVOKE_REQ`）、`0xC02C9802`（`ACCEPT_REQ`，size 44）、`0xC0049803`（`SERVER_REQ`）、`0xC0049804`（`ACK_LOCAL_OBJ`）、`0xC06498FF`（`LOG`，size 100）；`smcinvoke_open@0xebc8` / `smcinvoke_release@0xec28` 维护 per-file 对象引用计数并调 `smcinvoke_release_filp`。
  - 原厂 `vendor/ueventd.qcom.rc:152` 配置 `/dev/smcinvoke 0660 system drmrpc`。
- **我们 7.3 现状**：
  - `out/ack-7.3/.config:6903` `# CONFIG_QCOM_SMCINVOKE is not set`；`src/ack-7.3/drivers/soc/qcom/Makefile:45-46` 的 `smcinvoke_mod.o` 未构建；`tmpdev/ack7.3/desktop-ramdisk/` 无 `smcinvoke_mod.ko`；`tmpdev/desktop-ramdisk/host/hsh.c` 加载列表也无 smcinvoke。DT `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:618-621` 保留了 `qcom_smcinvoke` 节点但无驱动匹配，设备上不存在 `/dev/smcinvoke`。
  - 好在我们内置 QSEECOM 已导出 `qseecom_process_listener_from_smcinvoke`（`src/ack-7.3/drivers/misc/qseecom.c:5408`，`EXPORT_SYMBOL` 在 `:5453`），`include/misc/qseecom_kernel.h:36-38` 声明完整，源码级具备启用条件。
  - **用户态二进制证据链（Route A 不动 vendor，故必须按原厂行为分析）**：
    1. `<lineage24-tree>/vendor/xiaomi/sm8450-common/proprietary/vendor/lib64/liboemcrypto.so`（被 `libwvdrmengine.so` dlopen，后者字符串含 `liboemcrypto.so`、`_oecc01`、`OEMCrypto_Initialize failed: status = %d` 及 `Falling back to L3`）：IDA 反编译混淆入口 `_oecc01`（VA `0x1ab50`）确认其执行 `property_get_bool("vendor.wv.oemcrypto.debug.enable_smcinvoke", 1)` —— **默认值 1（开启）**。为真时全局 TA 接口 vtable 指向 `_ZTV9SMCInvoke`（`off_2FD48 = 0x2e390`），随后调用 vtable 的 `SMCInvoke::trusted_app_load`（`0x285e8`）；失败分支只做错误码映射与清理返回，**不回退到 `Qseecom` 接口**。
    2. `SMCInvoke::trusted_app_load` 调用 `libtrustedapploader.so` 的 `TrustedAppLoader::LoadApp` → `TALImpl::LoadApp`（`0x74fc`）：先调 `TALImpl::SMCInvokeInit`（`0x77a0`），失败（非 0）立即返回错误码 3，无回退。`SMCInvokeInit` 调用 `libminkdescriptor.so` 的 `TZCom_getClientEnvObject`（`0x406c`）。
    3. `libminkdescriptor.so` 的 `TZCom_getClientEnvObject` / `TZCom_getRootEnvObject`（`0x4050`）均汇到 `MinkDescriptor_getRootEnv`（`0x8058`），在 `0x8098-0x80a4` 直接 **`open("/dev/smcinvoke", O_RDWR)`** 并发 ioctl `0xc0049803`；`open` 失败路径（`0x8110`）打日志并返回错误码 1。全 vendor ELF 中精确含 `/dev/smcinvoke` 字符串的正是 `libminkdescriptor.so`。
    4. 其它直接调用 `TZCom_getClientEnvObject`/`TZCom_getRootEnvObject` 的 vendor ELF（均链接 `libminkdescriptor.so`）：`libTrustedUIVM.so`（TrustedUI VM HAL，`0x21d7c`）、`vendor/bin/ssgtzd`（`0x125b0`、`0x1434c`、`0x14650`）、`vendor.qti.hardware.qteeconnector@1.0-impl.so`（`SMCInvokeInit` 内 `0x17a08` 调 `TZCom_getClientEnvObject`，`GetAppController` 调 `TZCom_getFdObject`）、`libqesdk_manager.so`（`0x19ab4`）。这些库对 TZCom 的调用没有 `enable_smcinvoke` 开关保护。
    5. 在 `vendor/xiaomi` 与 `device/xiaomi` 全部文本 rc/prop/mk 中检索 `enable_smcinvoke` 均为 **0 命中**（即没有默认把该属性置 0 的配置）。注意：本地无设备 `/vendor/build.prop` 镜像可读，若真机 vendor 分区 `build.prop` 内手动写了 `vendor.wv.oemcrypto.debug.enable_smcinvoke=0` 则可改变 `liboemcrypto` 的默认值——需主控在真机上 `getprop vendor.wv.oemcrypto.debug.enable_smcinvoke` 最终确认一次。
  - sepolicy 注意：`device/xiaomi` sepolicy 源码文本中无专门 `smcinvoke` 规则（label 依赖 vendor precompiled sepolicy），启用后需在 SELinux Enforcing 下验证 `drmrpc`/`system`/`soter` 等域对 `/dev/smcinvoke` 的 `open/ioctl` 权限。
- **影响评估**：在当前默认属性（未显式设 0）下，Widevine `OEMCrypto_Initialize` 走 SMCInvoke 路径会因 `/dev/smcinvoke` 不存在而返回错误；`libwvdrmengine.so` 含 `Falling back to L3` 字符串，典型后果是 **Widevine L1 丢失降级为 L3**（影响 Netflix/Disney+ 等高清 DRM 播放），并可能影响 `libTrustedUIVM` / `ssgtzd` / `qteeconnector` 的 SMCInvoke 模式功能。因此回答“smcinvoke 保持不启用是否安全”：**不安全（对 Widevine L1 等专有特性不安全）**；对非 DRM 的核心桌面/相机/基带显示无崩溃级影响，所以定 P1。
- **建议修法**：优先方案 A（完整兼容）——开启 `CONFIG_QCOM_SMCINVOKE=m` 编出 `smcinvoke_mod.ko` 加入 `tmpdev/ack7.3/desktop-ramdisk/`，在 `hsh.c` 中紧跟 `qcom_ramdump.ko` / qseecom 就绪之后、`ssgtzd`/vendor HAL 启动之前加载（例如加在 `frpc-adsprpc.ko` 附近 `:393` 前后），确认 `smcinvoke_shmbridge` 初始化成功、`/dev/smcinvoke` 按 `0660 system drmrpc` 创建，并真机检查 SELinux Enforcing avc denied 补齐规则。
  备选方案 B（仅 Widevine 缓解，非完整替代）——若暂不启用内核驱动，必须在 vendor 属性中显式配置 `vendor.wv.oemcrypto.debug.enable_smcinvoke=0`（如 `device/xiaomi` 的 vendor prop 或 ramdisk 默认 prop 持久写入路径，需保证在 `mediadrm`/`init` 启动前生效），使 `liboemcrypto` 回退 `Qseecom` vtable；但 B **覆盖不了** `libTrustedUIVM`/`ssgtzd`/`qteeconnector` 对 `/dev/smcinvoke` 的直接 `TZCom_*` 调用，推荐优先 A。
  - **主控复核补充（F07.md）**：主控用 `objdump` 核实 `liboemcrypto.so` 两处（`0x1ac7c`、`0x27d40`）均为 `mov w1, #1`（默认 true）调 `property_get_bool("vendor.wv.oemcrypto.debug.enable_smcinvoke", 1)`；`libminkdescriptor.so` 直接 `open("/dev/smcinvoke")`，`libwvdrmengine.so` 含 `"Falling back to L3"`。注意 `STOCK-310-KO-MATRIX.md` 旧注释“当前 HyperOS 走 qseecom”不准确，本报告予以纠正。启用后改 `.config` 必须按红线 13 全量非 SKIP 重编。

---

### 16. [P1] `qcom_battmgr`（built-in `=y`）与 `qti_battery_charger_main_m81.ko` 共用 `pmic_glink` owner ID 32778，mainline GLINK 广播分发导致 0x30–0x35/0x04 响应交叉污染缓存并提前完成 `bcdev->ack`

- **编号 & 标题**：`P1-16` — [P1] `qcom_battmgr`（built-in `=y`）与 `qti_battery_charger_main_m81.ko` 共用 `pmic_glink` owner ID 32778，mainline GLINK 广播分发导致 0x30–0x35/0x04 响应交叉污染缓存并提前完成 `bcdev->ack`

- **原厂行为（IDA 证据）**：`qti_battery_charger_main_m81.ko` :: `battery_chg_probe@0x69d4` 中只注册一个 owner/client ID 为 `32778`（`0x800A`）的 `pmic_glink` client（`LODWORD(v34) = 32778; battery_charger = "battery_charger"; pmic_glink_register_client(...)`），并使用私有 `BC_*` opcode（GET/SET：`0x30/0x31` battery、`0x32/0x33` usb、`0x34/0x35` wls、`0x50/0x51` XM、`0x04` set-notify）。stock `qti_battery_charger_main_m81.ko` :: `battery_chg_callback@0x839c` 对 `0x30/0x32/0x34/0x50` 响应按 `len == 24/32/52` 校验后写入自己的 `prop[prop_id]` 并 `complete` ack。stock 原厂内核并不加载 mainline `qcom_battmgr`（310 个 `.ko` 中无 `qcom_battmgr.ko`，原厂 DT 中电池充电节点 `compatible = "qcom,battery-charger"` 绑定的是小米驱动），因此原厂运行时 owner 32778 上只有这一个客户端。
- **我们 7.3 现状**：
  - `out/ack-7.3/.config:3563` 与 `notes/routeA-ack7.3.config` 均为 `CONFIG_BATTERY_QCOM_BATTMGR=y`（编进内核、自动 probe）。
  - `src/ack-7.3/include/linux/soc/qcom/pmic_glink.h:11`：`#define PMIC_GLINK_OWNER_BATTMGR 32778`；`src/ack-7.3/drivers/power/supply/qcom_battmgr.c:1749` 用该 ID 分配 `pmic_glink` client。于是系统里同时存在 **两个 `id == 32778` 的 client**：built-in `qcom_battmgr`（aux device `pmic_glink.power-supply.0`）和 `hsh` 后加载的 `qti_battery_charger_main_m81.ko`（`src/ack-7.3/drivers/power/supply/qti_battery_charger.c:39,7145-7160` 同样 `MSG_OWNER_BC = 32778`）。
  - `src/ack-7.3/drivers/soc/qcom/pmic_glink.c:184-189`（`pmic_glink_rpmsg_callback`）：`list_for_each_entry(client, &pg->clients, node) { if (client->id == le32_to_cpu(hdr->owner)) client->cb(data, len, client->priv); }` —— 对匹配 ID 的客户端**全部投递、不 break**，也不按请求方区分响应。
  - `qcom_battmgr` 使用的 opcode 与我们完全重叠：`src/ack-7.3/drivers/power/supply/qcom_battmgr.c:48-49,81-95` 定义 `BATTMGR_BAT_PROPERTY_GET/SET = 0x30/0x31`、`USB = 0x32/0x33`、`WLS = 0x34/0x35`、`BATTMGR_REQUEST_NOTIFICATION = 0x4`（`:32`）。
  - 交叉消费后果（代码实证）：
    1. `qcom_battmgr` 的 `0x30/0x32/0x34` 响应到达我们 `qti_battery_charger.c:1042-1075` 的 `handle_message()`，只要 `len == 24`、`ret_code(+20) == 0` 且 `property_id < prop_count` 就会**写入我们的 `pst->prop[property_id]` 缓存并 `complete(&bcdev->ack)`**；即使 `qcom_battmgr` 自己不认识某些 property 也会走到 `out_complete`（`qcom_battmgr.c:1549-1553,1584-1588,1598-1599`）。
    2. `qcom_battmgr` 的 `0x04`（`BATTMGR_REQUEST_NOTIFICATION`）应答在我们 `qti_battery_charger.c:1129-1133` 落入 `case BC_SET_NOTIFY_REQ:`，**不检查 `len`、不检查 `ret_code` 直接 `ack_set = true` → `complete(&bcdev->ack)`**。同样 `BC_SHUTDOWN_NOTIFY (0x47)`、`BC_SHIP_MODE_REQ_SET (0x36)`、`BC_SHUTDOWN_REQ_SET (0x37)` 也是无条件 complete。
    3. `qcom_battmgr` 还额外注册了一套同名类型但不同名的 power_supply 节点（`qcom-battmgr-bat`/`qcom-battmgr-usb`/`qcom-battmgr-wls`，`qcom_battmgr.c:825,1055,1172`），其中电池节点 `type = POWER_SUPPLY_TYPE_BATTERY`，与我们的 `battery` 并存。
  - **真机 dmesg 实证（交叉投递正在发生）**：`tmpdev/after-ida-all-dmesg.txt` 中每约 2.5 秒成簇出现：
    `qcom_battmgr.pmic_glink_power_supply pmic_glink.power-supply.0: unknown property 0xa` / `0xb` / `0xc` / `0x18` 以及 `unknown message 0x50`（0xa/0xb/0xc/0x18 正是我们 `read_property_id` 发出的小米本地枚举索引，0x50 是我们的 `BC_XM_STATUS_GET`；这些响应同时被投递给了 `qcom_battmgr`）。`dev_warn` 之后 `qcom_battmgr` 同样走到 `out_complete`。
- **影响评估**：
  - 已观察现象：`qcom_battmgr` 持续打印 `unknown property`/`unknown message` 日志刷屏，并多注册了一套 `qcom-battmgr-*` power_supply 节点。
  - 特定场景下可能触发的功能异常：只要有用户态/守护进程读取 `qcom-battmgr-bat`/`usb`/`wls` 属性（例如枚举所有 `type=battery` 的 health 服务、GSI/lineage 电源组件或手动读取），`qcom_battmgr` 就会并发发出 `0x30/0x32/0x34` 请求；其响应会被我们的 `handle_message` 当成自己的应答：① 提前唤醒我们阻塞在 `wait_for_completion_timeout` 的 `battery_chg_write`，使 `read_property_id` 返回旧缓存值（或另一个属性写进当前 `prop` 槽位造成瞬时不一致）；② 反方向上我们的响应也会 `complete(&battmgr->ack)` 干扰 `qcom_battmgr`。ADSP SSR / 上下电重启重发 `0x04` notification enable 时也会无条件提前完成我们正在等待的其它事务 ack。
- **建议修法**：最小且符合原厂架构的方案是把 liuqin 桌面/主用配置中的 `CONFIG_BATTERY_QCOM_BATTMGR=y` 改为 `# CONFIG_BATTERY_QCOM_BATTMGR is not set`（或改 `=m` 并**不打包/不加载**该模块），让 owner `32778` 上只保留 `qti_battery_charger_main_m81.ko`（与 stock 一致）。若因其它用途必须保留 `qcom_battmgr`，则需在 `pmic_glink.c` 将分发改为单 client 投递/按 client 私有 `of_node` 路由，或在双方回调里严格按当前待处理请求的 `battery_id/property_id` 与 opcode 白名单过滤并去掉 `0x04` 无条件 `complete`（改动更大，不推荐）。
  - **主控复核补充（F08.md）**：主控核实 `out/ack-7.3/.config:3563` `CONFIG_BATTERY_QCOM_BATTMGR=y`、`pmic_glink.c:184-189` 遍历匹配 client 全部回调不 break、`qcom_battmgr.c:1749` 注册 32778 与 vendor 充电相同、`qti_battery_charger.c:1129-1133` `0x04` 无条件下 `complete`，且 `after-ida-all-dmesg.txt:1928` 大量 `unknown message 0x50` 实证交叉投递正在发生。

---

### 17. [P1] mi_thermal_interface: `/sys/class/thermal/thermal_message`（24 属性）与 `/sys/class/thermal/power_save`（2 属性）整体缺失，`mi_thermald`、相机/性能 HAL 及原厂 init/sepolicy 均硬编码依赖

- **编号 & 标题**：`P1-17` — [P1] mi_thermal_interface: `/sys/class/thermal/thermal_message`（24 属性）与 `/sys/class/thermal/power_save`（2 属性）整体缺失，`mi_thermald`、相机/性能 HAL 及原厂 init/sepolicy 均硬编码依赖

- **原厂行为（IDA 证据）**：
  - `mi_thermal_interface.ko :: init_module@0x3674`（伪代码见 `decomp/F09-mi_thermal_interface.c`，配合 `objdump -dr` 核实调用参数）：
    1. 先创建 workqueue 并 `queue_delayed_work_on(..., &screen_state_dw, 1250)` 调度 `screen_state_check@0x2270`：该函数 `of_find_node_by_name(0, "thermal-screen")`，遍历其 `"panel"` phandle 调 `of_drm_find_panel`（未就绪则最多按 `screen_state_check_retry_count` 每 1250ms 重试），找到后调 `panel_event_notifier_register`（实参 tag/client_handle 对应 PRIMARY / `PANEL_EVENT_NOTIFIER_CLIENT_THERMAL`=3）并通过回调 `screen_state_for_thermal_callback@0x257c` 更新 `screen_state`（Doze/亮屏状态）。
    2. 遍历 CPU possible mask，`cpufreq_cpu_get()` 后收集各 policy 有效频率表并调用 `freq_qos_add_request(policy_qos, req, type=2, min_of_table)` 建立初始最高频 QoS 约束链表（供 `cpu_limits` 使用）。
    3. `node_by_name = of_find_node_by_name(0, "thermal-message")`：若节点存在则 `of_property_read_string(node_by_name, "board-sensor", &board_sensor)`；**若节点缺失或属性缺失仅 `printk` 不返回失败，继续建节点**。对 `board_sensor` 字符串的读取做了 NULL 保护（`thermal_board_sensor_show@0x2a18` 在 `board_sensor==NULL` 时返回 `"invalid"`）。
    4. 通过 kernfs 路径从 `kernel_kobj` 逐级找到 `"class"` -> `"thermal"` 目录的 `class` 对象（即 thermal 子系统 `struct class`），随后两次调用 `device_create(cls, NULL /*parent*/, devt=0x48 /*即 dev_t 0*/, NULL /*drvdata*/, fmt)`（反汇编确认 `x1=xzr`、`x3=xzr`、`w2=#0x48`，`x4` 分别指向 `.rodata+0x5bd` 的字符串 **`"thermal_message"`** 和 `.rodata+0x1e4` 的字符串 **`"power_save"`**），再分别 `sysfs_create_group` 挂属性组。因为 `parent=NULL` 且 class 为 thermal class，内核自动生成真实目录 `/sys/devices/virtual/thermal/thermal_message` 和符号链接 `/sys/class/thermal/thermal_message`（同理 `power_save`）——这正好解释了原厂 rc 与 sepolicy 同时使用两种路径的现象。
    5. 注册 `power_supply_reg_notifier` 维护 `usb_online`。
  - 精确属性表（由 ELF `.rela.data.cpufreq_dev_list` 中 `0x58..0x110` 24 个 `kobj_attribute` 指针及 `0x428..0x430` 2 个指针解析 `.rodata` 名称得到）：
    - `thermal_message`（24 个）：`temp_state`、`cpu_limits`、`sconfig`、`screen_state`、`boost`、`board_sensor`、`board_sensor_temp`、`board_sensor_second_temp`、`board_sensor_other_temp`、`balance_mode`、`modem_limit`、`wifi_limit`、`flash_state`、`thermal_max_brightness`、`market_download_limit`、`board_sensor_temp_comp`、`poor_modem_limit`、`cpu_nolimit_temp`、`modem_rate`、`modem_level`、`ambient_sensor`、`ambient_sensor_temp`、`charger_temp`、`usb_online`。
    - `power_save`（2 个）：`powersave_mode`、`power_level`（`thermal_power_level_show@0x3404`）。
  - 代表性 store/show 语义：
    - `thermal_sconfig_show@0x28d0` 输出 `"%d\n"`（`switch_mode`），`thermal_sconfig_store@0x2918` 执行 `switch_mode = simple_strtol(a3, 0, 10)`。
    - 字符串型缓冲（`board_sensor_temp`、`boost` 等，`.data` 中各为 128 字节初值空串）：`thermal_board_sensor_temp_show@0x2a68` / `thermal_boost_show@0x29a0` 将缓冲原样输出；对应 store（如 `thermal_board_sensor_temp_store@0x2aa0`、`thermal_boost_store@0x29d8`）把用户写入字符串拷入这 128 字节缓冲（原厂用 `snprintf(dst, 0x80, user_buf)` 写法，属不严谨的格式串传参，重写时应改为安全的带长度 `"%.*s"` 拷贝）。
    - `cpu_limits_store@0x27ac` / `cpu_limits_set_level@0x21c4`：`sscanf(s, "cpu%u %u", &cpu, &freq)`，在对应 CPU 已缓存的频率表中从高到低找到首个 `<= freq` 的档位索引，若与上次档位不同则 `freq_qos_update_request(req, table_freq_khz)` 限制该 policy 的最高频（`freq` 单位为 kHz）。
  - 原厂 DT 证据：`tmpdev/stock/stock-runtime.dts:32550-32553` `/soc/thermal-message { board-sensor = "VIRTUAL-SENSOR"; phandle = <0x5cc>; }`（`0x5cc` 只是本节点自身 phandle，无其它节点引用）；`:33379-33382` `/soc/thermal-screen { panel = <0x6d0 0x6d1 0x6c1>; }`，其中 phandle `0x6d0`/`0x6d1`/`0x6c1` 分别是三个 DSI 面板节点 `qcom,mdss_dsi_m81_36_02_0a_dualdsi_dsc_lcd_video`（:31848）、`qcom,mdss_dsi_m81_42_02_0b_dualdsi_dsc_lcd_video`（:31984）、`qcom,mdss_dsi_visionox_r66451_fhd_plus_video`（:26518）。

- **我们 7.3 现状**：
  - 驱动源码完全缺失：`src/ack-7.3/drivers/thermal/` 下检索 `mi_thermal_interface`、`thermal_message` 均为 0 命中，打包目录 `tmpdev/ack7.3/desktop-ramdisk/` 与 `hsh.c` `MODS[]` 均无此模块。
  - DT 缺对应节点：`src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts`（`&soc` 起始示例见 `nl -ba` 实测 `:457`、`:556`、`:583`）中无 `thermal-message` 也无 `thermal-screen` 节点（全 DTS 目录 `rg` 0 命中）。
  - 但 7.3 所需的底层支撑接口全部就绪：
    - `src/ack-7.3/include/linux/cpufreq.h:81`：`struct cpufreq_policy` 内嵌 `struct freq_constraints constraints;`（替代原厂硬编码 `policy+160`）。
    - `src/ack-7.3/include/linux/pm_qos.h:80-83` 定义 `FREQ_QOS_MIN = 1, FREQ_QOS_MAX`（故原厂 type=2 即 `FREQ_QOS_MAX`）；`:313-317` 声明 `freq_qos_add_request(struct freq_constraints *qos, struct freq_qos_request *req, enum freq_qos_req_type type, s32 value)` 与 update/remove。
    - thermal class 指针注意：7.3 `src/ack-7.3/drivers/thermal/thermal_core.c:892-894` 将 `thermal_class` 声明为 **`static const struct class thermal_class`**（模块不可直接 extern 引用）；但同文件 `:1598-1601` 导出 `struct device *thermal_zone_device(struct thermal_zone_device *tzd)`（返回 `&tzd->device`）与 `:1692` 导出 `thermal_zone_get_zone_by_name(const char *name)`，其 `thermal_zone_device(tz)->class` 即为 `&thermal_class`（也可在 `thermal_core.c` 加一个 3 行 helper 导出 `&thermal_class`）。
    - panel 通知支持已内置：`src/ack-7.3/include/linux/soc/qcom/panel_event_notifier.h:61-65` 提供 5 参数原型 `panel_event_notifier_register(tag, client_handle, panel, notif_handler, pvt_data)`，同文件 `PANEL_EVENT_NOTIFIER_CLIENT_THERMAL` 枚举值为 3；`out/ack-7.3/.config:6928` 实测 `CONFIG_QCOM_PANEL_EVENT_NOTIFIER=y`，`panel_event_notifier.c` 源码在树并导出符号。`of_drm_find_panel` 由 DRM 核心提供。
  - 当前真机运行证据：`tmpdev/ack612-first-adb-logcat.txt` 中 `[init.svc.mi_thermald]: [running]`——`mi_thermald` 正在无节点状态下空转降级运行。

- **影响评估**：
  - **用户态 ABI 硬缺失（P1 定义直接命中）**：原厂温控守护 `mi_thermald` 在我们的系统里**确定会开机自启且当前正在运行**（`vendor/etc/init/hw/init.mi_thermald.rc:4-12` `on boot`/`on charger` `start mi_thermald`，被 `device/xiaomi/liuqin/init/init.target.rc:67` 显式 `import`；二进制 `user root`）。其 `strings` 硬编码读取/写入 `/sys/class/thermal/thermal_message/` 下的 `sconfig`、`board_sensor_temp`、`ambient_sensor_temp`、`screen_state`、`cpu_limits`、`boost`、`usb_online`、`cpu_nolimit_temp` 等约 30 个路径，以及 `/sys/class/thermal/power_save/powersave_mode`。
  - **多点交叉硬依赖**：
    - 相机侧 `camera.qcom.so` 读 `thermal_message/board_sensor_temp` 和 `flash_state`；`com.qti.chi.override.so` 读 `board_sensor_temp`（`hal-sys-dev-proc-paths.txt`）。其中 `flash_state` 在 `init.xiaomi_sm8450.rc:26` 专门 chown 给 `cameraserver` 且在 sepolicy `file_contexts:68` 拥有专属类型 `sys_thermal_flash_state`。
    - 性能 HAL 侧 `libqti-perfd.so` 读写 `balance_mode`、`board_sensor_temp`、`boost`。
    - 相机日志库 `libcamlog.so` 也含 `/sys/class/thermal/thermal_message/board_sensor_temp`（用于在 `[HighTemp]` 日志中标注板温）。
  - **init/权限/启动时序链断裂**：`init.mi_perf.rc` 在 `vendor.post_boot.parsed=1` 写 `sconfig 0`；`init.xiaomi_sm8450.rc:118-120` 在 `sys.boot_completed=1` 写 `/sys/devices/virtual/thermal/thermal_message/sconfig 20`（注释 `# Set thermal mode to mgame`）；`init.xiaomi_sm8450.rc:21-25` 在 `on boot` 将 `sconfig`/`charger_temp`/`board_sensor_temp_comp`/`cpu_nolimit_temp`/`balance_mode` chown 给 `system`（供非 root 的 `system_server`/`libqti-perfd` 访问）；`init.target.rc:612` chmod `boost` 0666。模块缺失导致这些写操作全部报 ENOENT、chown 静默失败。
  - **区分“已观察现象”与“潜在影响”**（不夸大）：
    - *已观察到/确定发生*：`mi_thermald` 以 running 状态降级运行（无法从内核拿到 panel/PMIC 温度消息节点而只能靠自身直接读 thermal_zone）；`thermal_message` 消息总线不存在，所有指向该目录的 init 写入与跨进程（cameraserver、system、perfd）共享读写全部落空；`power_save/powersave_mode` 也不存在。
    - *特定场景可能触发/目前未恶化成 crash*：因为 `mi_thermald` 仍能直接读 `/sys/class/thermal/thermal_zone%d/temp` 且以 root 运行，加上当前缺节点它已走了 fallback 分支，所以**没有导致系统崩溃或相机拍照失败**（相机 30fps/JPEG 已验收正常）；但小米板温/环境温度的跨进程传递、游戏模式 `sconfig`（0/20）联动、充电温度补偿、`cpu_limits` 温控限频约束、`usb_online` 热状态广播等闭环全部失效。移植后这些硬编码路径立即可用。
  - **备注**：`mi_thermald` 字符串里另有 `atc_enable`、`display_therm_temp`、`charger_only_index`、`board_sensor_charge_temp` 等少量路径，经全 310 个 stock `.ko` 和未压缩原厂 `Image` `strings` 检查均不来自 `mi_thermal_interface.ko`（属其它可选温控组件或 `mi_thermald` 多机型通用配置中的可选文件），不在本模块规格内，不应混为一谈。

- **建议修法**（最小安全移植方案）：
  1. **新增内核模块源码** `src/ack-7.3/drivers/thermal/mi_thermal_interface.c`，Kconfig 新增 `config MI_THERMAL_INTERFACE`（`tristate`，`default m`，依赖 `THERMAL` 与 `QCOM_PANEL_EVENT_NOTIFIER`，`depends on CPU_FREQ`），编译产物打包进 `tmpdev/ack7.3/desktop-ramdisk/mi_thermal_interface.ko`，并在 `tmpdev/desktop-ramdisk/host/hsh.c` `MODS[]` 列表靠前位置（CPU cpufreq 就绪后、Android `on boot`/`mi_thermald` 大量访问前）加入 `mi_thermal_interface.ko`。
  2. **创建与原厂字节级一致的路径**（关键：不要建成 `/sys/kernel/...`）：
     - 获取 `struct class *tclass`：简单可靠做法是用 `tz = thermal_zone_get_zone_by_name(<本机已注册zone名>)` + `thermal_zone_device(tz)` 后取 `thermal_zone_device(tz)->class`（注意释放引用；或更干净地给 `thermal_core.c` 加一个 `struct class *thermal_get_class(void) { return (struct class *)&thermal_class; } EXPORT_SYMBOL_GPL(thermal_get_class);` helper，不依赖具体 zone 名）。
     - `dev1 = device_create(tclass, NULL, 0, NULL, "thermal_message");` → 同时得到 `/sys/class/thermal/thermal_message` 软链与 `/sys/devices/virtual/thermal/thermal_message` 真实目录，兼容所有 rc 路径和 sepolicy。
     - `dev2 = device_create(tclass, NULL, 0, NULL, "power_save");` 并挂含 `powersave_mode`、`power_level` 的属性组。
     - 将上述 24 + 2 个属性用 `__ATTR(..., 0644, ...)` 或按原厂读写性设置（`sconfig`/`boost`/`*_temp`/`board_sensor_temp_comp`/`balance_mode` 等需 `0644` RW，`screen_state` 等只读用 `0444`），字符串缓冲统一 `static char buf[128];`，show 用 `sysfs_emit(s, "%s", buf)`，store 用 `snprintf(buf, sizeof(buf), "%.*s", (int)min_t(size_t, count, sizeof(buf)-1), ubuf)`（**不要**复制原厂把 user buffer 当 `snprintf` 格式串的写法）。
  3. **`cpu_limits` 频率约束按 7.3 结构体重写**（禁抄 `policy+160` 裸偏移）：
     ```c
     struct cpu_qos_entry {
         struct list_head node;
         struct cpufreq_policy *policy;      /* cpufreq_cpu_get 持有引用 */
         struct freq_qos_request req;        /* 内嵌 req，生命周期自管 */
         unsigned int *freqs; unsigned int nr_freqs, cur_idx;
         unsigned int cpu;
     };
     /* init 每个 policy: */
     freq_qos_add_request(&entry->policy->constraints, &entry->req,
                          FREQ_QOS_MAX, FREQ_QOS_MAX_DEFAULT_VALUE);
     /* cpu_limits_store 解析 "cpu%u %u"(cpu, freq_khz)，按 policy->freq_table
      * (或预缓存有效频率数组) 找首个 <= freq_khz 的档位 f，然后: */
     freq_qos_update_request(&entry->req, f);
     ```
  4. **补齐 DTS 两个节点（可选但强烈建议，避免重试空转与 `invalid` 板温名）**：在 `sm8475-xiaomi-liuqin.dts` 的 `&soc { ... }` 中增加：
     ```dts
     thermal-message {
         board-sensor = "VIRTUAL-SENSOR";
     };
     thermal-screen {
         /* 7.3 实机 hsh 给 msm_drm 指定的主面板型号即 m81_42_02_0b，
          * label 见 sm8475-liuqin-sde-display.dtsi:417 */
         panel = <&dsi_m81_42_02_0b_panel>;
     };
     ```
     （若源码对找不到 `thermal-screen` 也做了容错，不加该节点也能建全部 sysfs 节点；但加上后 `panel_event_notifier` 才能正常接管亮灭屏/Doze 状态。驱动侧用 `of_find_node_by_name` 或 `of_find_compatible_node` 拿到 `panel` phandle 后调 `of_drm_find_panel`，再按 7.3 五参签名调 `panel_event_notifier_register(PANEL_EVENT_NOTIFICATION_PRIMARY, PANEL_EVENT_NOTIFIER_CLIENT_THERMAL, panel, cb, NULL)`。）
  5. **加载后补齐权限（防止错过 init `on boot` 的 chown 时序）**：在 `hsh.c` `finit_module` 成功加载 `mi_thermal_interface.ko` 之后，立即补执行一次与 `init.xiaomi_sm8450.rc:21-26`、`init.target.rc:612` 等价的 chmod/chown（`sconfig`/`charger_temp`/`board_sensor_temp_comp`/`cpu_nolimit_temp`/`balance_mode` → `system:system`；`flash_state` → `cameraserver:cameraserver`；`boost` → `0666`），确保非 root 的 `system`/`cameraserver` 消费者马上可写。
  6. **验证标准**：`ls /sys/class/thermal/thermal_message/` 有 24 个属性、`ls /sys/devices/virtual/thermal/thermal_message` 同样存在、`cat .../sconfig` 可读、写 `sconfig` 后 `cat` 回读一致、`/sys/class/thermal/power_save/powersave_mode` 存在；`logcat` 中 `mi_thermald` 不再报打开这些路径失败，且 4×CS35L41/相机/充电无回归。

---

### 18. [P1] DisplayPort（USB-C DP 输出）: `mdss_dp0` 采用 mainline DT compatible/资源命名却被 `.dts` 置为 `"okay"`，vendor `dp_display` 与 mainline `msm_dp` 均不会接管；且 vendor HPD 依赖的 `altmode-glink` 提供方缺失，外接 DP 显示器必然不亮

- **编号 & 标题**：`P1-18` — [P1] DisplayPort（USB-C DP 输出）: `mdss_dp0` 采用 mainline DT compatible/资源命名却被 `.dts` 置为 `"okay"`，vendor `dp_display` 与 mainline `msm_dp` 均不会接管；且 vendor HPD 依赖的 `altmode-glink` 提供方缺失，外接 DP 显示器必然不亮

- **原厂行为（IDA 证据）**：
  - 原厂 DT `tmpdev/stock/stock-runtime.dts` 中 `/soc/qcom,dp_display@ae90000` 为独立 SoC 子节点，`compatible = "qcom,dp-display"`、`status = "ok"`（非 `mdss` 下的 mainline `displayport-controller` 节点）。其资源与属性为：
    - 13 组 `reg`/`reg-names`：`"dp_ahb", "dp_aux", "dp_link", "dp_p0", "dp_phy"(0x88eaa00), "dp_ln_tx0"(0x88ea200), "dp_ln_tx1"(0x88ea600), "dp_mmss_cc", "dp_pll", "usb3_dp_com"(0x88e8000), "hdcp_physical"(0xaee1000), "dp_p1", "gdsc"(0xaf09000)`；
    - `clock-names` 以 vendor 前缀命名：`"core_aux_clk", "rpmh_cxo_clk", ..., "link_clk", "link_clk_src", "link_iface_clk", ...`，另有 `"strm0_pixel_clk", "strm1_pixel_clk"`；`qcom,aux-cfg0..9-settings`、`qcom,fec-feature-enable`、`qcom,dsc-feature-enable`、`qcom,mst-enable`、`qcom,widebus-enable`、`qcom,phy-version = <0x420>`、`qcom,pll-revision = "4nm-v1"`；
    - 外部连接 phandle：`qcom,dp-aux-switch` → `fsa4480@42`（`compatible = "qcom,fsa4480-i2c"`，位于 `i2c@994000`）、`qcom,altmode-dev` → `qcom,altmode`（`compatible = "qcom,altmode-glink"`）、`usb-phy` → `ssphy@88e8000`（`compatible = "qcom,usb-ssphy-qmp-dp-combo"`）、`usb-controller` → `ssusb@a600000`、`qcom,ext-disp` → `qcom,msm-ext-disp`（原厂 DT `status = "ok"`）。
  - `msm_drm.ko :: dp_display_probe@0x3f450`：驱动仅按 vendor DT 架构初始化（`dp_display_init_aux_bridge` 检查 `qcom,dp-aux-bridge` phandle，不存在则直接通过、不返回错误），随后 `component_add(..., dp_display_comp_ops)`。stock `msm_drm.ko` 字符串表确认其 `dp_dt_match` compatible 为 `"qcom,dp-display"`（不是 `"qcom,sm8450-dp"`/`"qcom,sm8350-dp"`）。
  - `msm_drm.ko :: dp_parser_parse@0xbc58`：解析 `reg-names`（内部 `dp_parser_reg` 对 `reg-names` 计数并逐项 `msm_dss_ioremap_byname`）、`clock-names`（按 `"core"`/`"link"` 前缀计数，字符串证据 `"no reg defined\n"`、`"no core clocks are defined\n"`、`"no link clocks are defined\n"`），以及 `qcom,core-supply-entries` 等 supply 子节点。
  - 原厂 HPD 走 `qcom,altmode-dev` + `altmode-glink`（vendor `altmode-glink` 提供 `altmode_register_notifier`/`altmode_register_client`/`altmode_send_data` 回调链给 DP 控制器）。

- **我们 7.3 现状**（多重断链，当前 DT 下 DP 100% 不会初始化）：
  1. **compatible 不匹配导致 vendor 驱动不 probe**：`src/ack-7.3/techpack/display/msm/dp/dp_display.c:220-223` `dp_dt_match` 只有 `{.compatible = "qcom,dp-display"}`。`msm_drm.ko` 里确实编译了 vendor DP（`nm` 有 `dp_display_probe`、`dp_parser_parse`、`dp_drm_bridge_init`），但 `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8450.dtsi:3501-3503` 的 `mdss_dp0: displayport-controller@ae90000` 写的是 mainline `compatible = "qcom,sm8450-dp", "qcom,sm8350-dp"`。
  2. **`.dts` 把 mainline 节点强行打开，而 mainline DP 驱动又不在 ramdisk**：
     - `sm8475-liuqin-sde-display.dtsi:33-35` 原本将 `&mdss_dp0` 设为 `status = "disabled"`（正确避开 vendor 栈冲突），但 `sm8475-xiaomi-liuqin.dts:1476-1478` 又重新覆盖为 `&mdss_dp0 { status = "okay"; }`（`:1480-1482` 还设了 `data-lanes = <0 1>`，注释声称可点亮 HDMI/DP dock）。
     - mainline 匹配 `"qcom,sm8350-dp"` 的是 `drivers/gpu/drm/msm/dp/dp_display.c:173` 的 `msm_dp` 驱动，属于 `msm.ko`（`out/ack-7.3/.config:4788` `CONFIG_DRM_MSM=m`）。**`tmpdev/ack7.3/desktop-ramdisk/` 中没有 `msm.ko`**（只有 `msm_drm.ko`、`drm_display_helper` 等），`tmpdev/desktop-ramdisk/host/hsh.c` 也不加载 `msm.ko`；且 `.config:4794` `# CONFIG_DRM_MSM_DPU is not set`（即使加载 `msm.ko` 也没有 mainline DPU 组件）。
     - 结果：`mdss_dp0` 被置为 `"okay"`，但**没有任何驱动 probe 它**；vendor `dp_display_probe` 从不运行，`component_add` 不发生，`sde_kms` 的 DP `post_init`（`dp_display.c:3617` 注册）与 `dp_drm_bridge_init` 永不触发，`drm_connector`/`drm_bridge` 均不会为 DP 创建。
  3. **即使只把 compatible 改成 `"qcom,dp-display"`，资源 schema 也过不了 vendor parser**：
     - `mdss_dp0`（`sm8450.dtsi:3503-3507`）只有 5 个 `reg` 且**完全没有 `reg-names` 属性**，vendor `dp_parser.c:31-35` 在 `of_property_count_strings(..., "reg-names") <= 0` 时直接 `DP_ERR("no reg defined"); return -EINVAL;`。
     - `mdss_dp0` `clock-names`（`sm8450.dtsi:3516-3521`）为 `"core_iface", "core_aux", "ctrl_link", "ctrl_link_iface", "stream_pixel", "stream_1_pixel"`；vendor `dp_parser.c:472-475` 要求前缀 `"core"`、`"strm0"`、`"strm1"`、`"link"`，`:553-558` 在 `link_clk_count <= 0` 时返回 `-EINVAL`（`"ctrl_link"` 不以 `"link"` 开头，`link_clk_count == 0`）。也缺少 vendor PHY/AltMode/ExtDisp 所需的 `usb-phy`、`usb-controller`、`qcom,altmode-dev`、`qcom,ext-disp` 和 supply 子节点。
     - PHY 路线冲突：vendor `dp_ctrl` 直接通过 `dp_phy`/`dp_ln_tx*`/`usb3_dp_com` 寄存器块控制 QMP combo PHY 的 DP 部分；`mdss_dp0` 却挂接 mainline `usb_1_qmpphy`（`phy-qcom-qmp-combo.c`，`CONFIG_PHY_QCOM_QMP_COMBO=y`）及 `&usb_1_qmpphy_dp_in` 端点。
  4. **vendor HPD 的 `altmode-glink` 提供方缺失（修好 DT 后下一道坎）**：
     - `dp_altmode.c:296` 调用 `altmode_register_notifier`，`dp_altmode.c:223` 调用 `altmode_register_client`；但 `src/ack-7.3/include/linux/soc/qcom/altmode-glink.h:39` 用 `#if IS_ENABLED(CONFIG_QTI_ALTMODE_GLINK)` 包裹真声明，未开启时走 `:53-69` 的 `static inline` 桩，直接返回 **`-ENODEV`**。`out/ack-7.3/.config` 中**没有 `CONFIG_QTI_ALTMODE_GLINK`**（grep 0 命中），且全树 `rg altmode_register_notifier` 只有头文件与 `dp_altmode.c` 调用点——没有该 API 的实现源码。`nm` 我们的 `msm_drm.ko` 也证实 `dp_altmode_get` 在模块内（`T` 符号）但无外部 `U altmode_*` 引用（已内联成 `-ENODEV` 桩）。
     - `dp_hpd.c:44-84` `dp_hpd_get` 依次尝试 aux_bridge → `dp_lphw_hpd_get` → `dp_gpio_hpd_get` → `dp_altmode_get` → `dp_usbpd_get`：liuqin 面板/DP 无 LPHW/GPIO HPD，原厂走 `altmode`（`dp_altmode_get` 现返回 `ERR_PTR(-ENODEV)`）；兜底 `dp_usbpd.c:522,540` 要求 DT `qcom,dp-usbpd-detection` phandle，而原厂/我们 DT 均无此属性（`devm_usbpd_get_by_phandle` 失败返回 `-EINVAL`）。最终 `dp_hpd.c:83` `"Failed to detect HPD type"` 返回错误，`dp_display.c:2143-2150` 跳 `error_hpd` 导致 `dp_display_post_init`（`dp_display.c:2248-2268` 调 `dp_init_sub_modules`）失败。
  5. **其它外围差异**：
     - 我们 `sm8475-xiaomi-liuqin.dts:942-954` 的 `typec-mux@42` 用 mainline `compatible = "fcs,fsa4480"`（`ramdisk/fsa4480.ko` 字符串确认是 mainline `"fcs,fsa4480"` 驱动，加载成功并解决了 `msm_drm` 的 `fsa4480_switch_event` 符号引用），而非 vendor `"qcom,fsa4480-i2c"`；vendor `dp_display` 的 `qcom,dp-aux-switch` 路径（`dp_display.c:1988,2033-2035` 解析该 phandle）面向 vendor fsa4480 驱动接口。
     - `.config:6000` `# CONFIG_TYPEC_DP_ALTMODE is not set`、`.config:5974` `# CONFIG_UCSI_PMIC_GLINK is not set`、`.config:2163` `# CONFIG_MSM_EXT_DISPLAY is not set`（主线 typec DP altmode / UCSI PMIC-GLINK / vendor ext-disp 均未启用）。

- **影响评估**：
  - **已确定的功能缺失（未在真机验收项内，但 DT 当前配置必然不工作）**：插 USB-C DP/HDMI 转接坞或线材时，liuqin 外接 DP 显示器完全不会点亮——既不会注册 vendor `dp_display`，也不会注册 mainline DP bridge，`sde_kms` 中不存在 DP display/connector。内屏 DSI（桌面已验收点亮）不受影响，因为 `sde_kms` 忽略这个非 vendor compatible 的 `mdss_dp0` 子节点。
  - 直接改 compatible 为 `"qcom,dp-display"` 而不转录完整 vendor DT 资源会立即在 `dp_parser` 失败（`reg-names`/`link*` clock）；补齐 vendor DT 后若不处理 `altmode-glink` HPD 提供方，仍会在 `dp_hpd_get` 失败，且需解决与 mainline `usb_1_qmpphy` 共用 `0x88e8000` QMP PHY 的归属冲突。属于需要专门立项处理的子系统适配，非一行属性可修好。

- **建议修法**：
  - **短期保守止血（若本轮暂不立项支持 USB-C DP 输出）**：删除 `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:1476-1478` 的 `&mdss_dp0 { status = "okay"; };`（恢复 `sm8475-liuqin-sde-display.dtsi:34` 的 `"disabled"`），或删掉 `mdss_dp0` 启用覆盖并在注释中说明“vendor DP 栈与 mainline DP DT schema 不兼容，暂不启用 DP 输出”，避免 DTS 注释误导后续测试认为 dock 应能点亮。同时保持 `dp_display` 在 `msm_drm.ko` 中不 probe，对桌面零风险。
  - **若要正式支持 USB-C DP（Route A vendor DP 栈）**，建议按以下步骤一次性做对，不要混搭 mainline `msm_dp` 节点：
    1. 按 `stock-runtime.dts` `/soc/qcom,dp_display@ae90000` 转录 vendor 节点到 `sm8475-liuqin-sde-display.dtsi`（放在 `/soc` 下，`compatible = "qcom,dp-display"`，完整 13 组 `reg`+`reg-names`、vendor `clock-names`/`clocks`（参照 `dispcc`/`gcc` 现有 clock index 映射核对，勿直接照抄 stock phandle 数值）、`qcom,aux-cfg*`、`fec/dsc/mst/widebus` 开关、`supply` 子节点），并明确处理 `mdss_dp0`（保持 disabled，移除 `sm8450.dtsi` `ports` 与 vendor DP 的端点冲突或让两者互斥）。
    2. PHY 归属二选一：要么确认 vendor DP 驱动使用 `0x88e8000`/`0x88eaa00` 寄存器时不与 mainline `usb_1_qmpphy`（USB3 模式）重复 ioremap/冲突配置（vendor DP 的 `usb-controller` 指向 dwc3 `ssusb@a600000`，需确认我们 7.3 `dwc3-msm` 是否支持 `dwc3_msm_set_dp_mode`——`dp_altmode.c:74` 调用了它）；不要同时让 mainline `phy-qcom-qmp-combo` 和 vendor `dp_ctrl` 无锁并发写同一 PHY 寄存器。
    3. HPD/AltMode：最小工作量方案是在树中补回 vendor `altmode-glink` 客户端驱动（提供 `altmode-glink.h` 的 `altmode_register_notifier`/`client`/`send_data` 四个 API，Kconfig 设 `QTI_ALTMODE_GLINK` 并置 `=y`），或将 `dp_altmode.c` 适配到现有 `drivers/soc/qcom/pmic_glink_altmode.c` / Type-C connector 框架（注意 `dp-aux-switch` 还需对接 mainline `fcs,fsa4480` mux 的 SBU/AUX 路由，可通过 `typec-mux` 框架或 `of_dp_aux_find_bridge` 桥接）。

---

### 19. [P1] `qrtr-mhi.ko` 多出 stock 没有的 `.pm` 系统休眠回调，且挂在错误的休眠阶段、漏判 `M3_FAST`

- **编号 & 标题**：`P1-19` — [P1] `qrtr-mhi.ko` 多出 stock 没有的 `.pm` 系统休眠回调，且挂在错误的休眠阶段、漏判 `M3_FAST`

- **原厂行为（IDA 证据）**：stock `qrtr-mhi.ko` 的 `qcom_mhi_qrtr_driver`（`.data` 段 `off=0x10`、size 224，内嵌 `device_driver` 从结构体偏移 `+48` 开始）经 ELF 重定位与原始字节 dump 核实：仅 `+0` 指向 `id_table`（`"IPCR"`）、`+8` probe、`+16` remove、`+24` ul_xfer_cb、`+32` dl_xfer_cb 和 `+48` `driver.name`（`"qcom_mhi_qrtr"`）非空，`+40` `status_cb` 为 0，内嵌 `device_driver.pm` 也为 **NULL**（无任何 `suspend`/`resume`/`suspend_late`/`resume_early` 符号，见 `init_module@0x1664` 仅 `_mhi_driver_register(&qcom_mhi_qrtr_driver)`）。stock `qcom_mhi_qrtr_probe@0x112c`（size=432）先执行 `qrtr_endpoint_register(ep, net_id, low_latency, 0)`（`net_id` 读 DT `qcom,net-id`，`low_latency` 读 DT `qcom,low-latency`），成功后再 `mhi_prepare_for_transfer(mhi_dev)`，失败则 unregister endpoint。
- **我们 7.3 现状**：`src/ack-7.3/net/qrtr/mhi.c:165-217, 227` 新增了 `qcom_mhi_qrtr_pm_suspend_late` / `qcom_mhi_qrtr_pm_resume_early` 和 `qcom_mhi_qrtr_pm_ops`，并在 `qcom_mhi_qrtr_driver.driver` 中设置 `.pm = &qcom_mhi_qrtr_pm_ops`（使用 `SET_LATE_SYSTEM_SLEEP_PM_OPS`，展开为 `.suspend_late` 和 `.resume_early`，见 `include/linux/pm.h:322-328, 351-355`）。回调内用 `mhi_get_mhi_state()` 判断 `state == MHI_STATE_M3`，否则调用 `mhi_unprepare_from_transfer()`；resume 时若 `state != MHI_STATE_M3` 则调 `mhi_prepare_for_transfer()`、重新 `qcom_mhi_qrtr_queue_dl_buffers()` 并 `qrtr_endpoint_hello()`，任一失败会把错误码直接返回给 PM 框架（`net/qrtr/mhi.c:199-207`）。此外 `net/qrtr/mhi.c:126-136` 的 probe 顺序被改成先 `mhi_prepare_for_transfer` 再 `qrtr_endpoint_register`。第 3 参 `rt` 在 `net/qrtr/af_qrtr.c:687-729` 完全未使用；`QRTR_EP_NID_AUTO` 与本地 `af_qrtr.c:699-718` 的 node 分配语义匹配，这两项不应照抄 stock 改动。
- **影响评估**：休眠阶段顺序与 `cnss2` 冲突。`cnss2` 用普通 `.suspend`/`.resume`（`SET_SYSTEM_SLEEP_PM_OPS(cnss_pci_suspend, cnss_pci_resume)`，`drivers/net/wireless/cnss2/pci.c:5509-5513, 5687-5693`）。内核顺序为 `.suspend` → `.suspend_late` → `.suspend_noirq`，恢复为 `.resume_noirq` → `.resume_early` → `.resume`：
  1. 执行 `suspend_late` 时，`cnss_pci_suspend` 已经把链路做挂起/DRV 移交（DRV 移交关闭 suppressible clocks 和 GDSC，`pci-msm.c:7760-7785`）。此时 `mhi_get_mhi_state()` 通过 `mhi_read_reg_field` 读 BAR 寄存器 `MHISTATUS`（`drivers/bus/mhi/core/main.c:151-158`），在链路已进 L2 / GDSC 关闭后访问 MMIO，可能读到全 1 / 错误或触发总线异常。
  2. 执行 `resume_early` 时，`cnss2` 普通 `.resume`（`cnss_pci_resume_bus` 恢复 PCIe 链路并调 `CNSS_MHI_RESUME`，`pci.c:3047-3080`）**尚未运行**，链路仍在挂起态就 `mhi_prepare_for_transfer` 和投递 DMA buffer。
  3. DRV 挂起对应 `MHI_STATE_M3_FAST = 0x6`，而代码只认 `MHI_STATE_M3 = 0x5`（`include/linux/mhi.h:181-182`；`drivers/bus/mhi/core/misc.c:740` 进入 `M3_FAST`）。因此会误判并拆毁 `cnss2`/MHI core 即将恢复或已经恢复的通道上下文、重复入队 DMA 描述符；若 prepare/queue 返回错误还会直接造成 `resume_early` 失败、系统恢复中断。当前 `cnss2` 在 `.suspend` 就返回 `-EAGAIN` 走不到这里，**一旦修好 `cnss2` 的 `-EAGAIN`，该 `qrtr-mhi` 回调就是下一个 resume 失败点**。旁证（非直接因果定因）：`tmpdev/t6_live_dmesg.txt` 在 28.345–28.387s 连续出现 `vendor.qrtr-ns` 启动后 `exited with status 1` 并 `exited 4 times before boot completed`（`t6_live_dmesg.txt` 28.345–28.387s 段），修完 QRTR-MHI 后宜复查 `qrtr-ns` 退出原因。
- **建议修法**：最小且完全对齐 stock 的修法是删除 `src/ack-7.3/net/qrtr/mhi.c:214-217` 的 `qcom_mhi_qrtr_pm_ops` 定义和 `:227` 的 `.pm = &qcom_mhi_qrtr_pm_ops`（同时删除不再被引用的两个 `__maybe_unused` PM 函数或保留但不挂接，建议直接删除函数以免遗留死代码），让通道 LPM 恢复由 `mhi.ko` / `cnss2` 的 MHI resume 路径统一管理。保留 `.pm = NULL` 下现有的 `QRTR_EP_NID_AUTO` 和 `rt=false` 传参（适配本树 `af_qrtr.c`）。可选对齐 stock probe 顺序：把 `mhi.c:126` 的 `mhi_prepare_for_transfer(mhi_dev)` 移到 `qrtr_endpoint_register()` 成功之后，失败回退分支相应改为先 unregister endpoint 再 `mhi_unprepare_from_transfer()`。
  - **主控复核补充（F06.md）**：主控用 `nl` 核对 `src/ack-7.3/net/qrtr/mhi.c:165-217,227` 行号与代码完全一致（`SET_LATE_SYSTEM_SLEEP_PM_OPS`）。保留现有 `af_qrtr.c` 兼容参数（`QRTR_EP_NID_AUTO`/`rt=false`）不要盲抄 stock。

---

### 20. [P1] 系统休眠 `-EAGAIN`：`cnss2`/`pci-msm` 二进制与 stock 一致，但 mainline glink/ADSP PC 生命周期下 `drv_connected` 状态存在断连与更新顺序竞态

- **编号 & 标题**：`P1-20` — [P1] 系统休眠 `-EAGAIN`：`cnss2`/`pci-msm` 二进制与 stock 一致，但 mainline glink/ADSP PC 生命周期下 `drv_connected` 状态存在断连与更新顺序竞态

- **原厂行为（IDA 证据）**：stock `cnss_pci_suspend`（`@0x309dc`，size=764，CFI hash `$ba4c9ee07e8dfadee4140d395f51dd4a`）IDA 反编译确认：`drv_supported && !DISABLE_DRV` 时把 `atomic drv_connected` 快照到 `drv_connected_last`，若为 0 则打印 `"Firmware does not support non-DRV suspend, reject"` 并 `return (unsigned int)-11`（-EAGAIN）；随后调用 `driver_ops->suspend`（`cnss_wlan_driver` 偏移 `+64`），失败同样返回 `-11`；否则调 `cnss_pci_suspend_bus`（stock `@0x28584`，size=524），其中 MHI suspend 失败和 `cnss_set_pci_link` 失败均返回 `4294967285LL`（即 `-11`）。stock `cnss_pci_event_cb@0x4311c`（size=876）case `0x10`（`DRV_CONNECT`）置 `drv_connected=1`，case `0x20`（`DRV_DISCONNECT`）在 auto-suspended 时请求 resume 并置 `drv_connected=0`。stock `msm_pcie_pm_suspend_noirq@0x2b230`（size=900，CFI hash `$2d5aa1def34b1c23d77c6da30d327c4a`）、`msm_pcie_drv_connect_worker@0x22d50`、`msm_pcie_ssr_notifier@0x22d0c` 亦均已反编译核对。在 HyperOS stock 固件/厂商 glink 环境下，ADSP 进入休眠/PC 时 `pcie_drv` rpmsg 通道保持稳定在线，因此上述 `-EAGAIN` 分支在实际休眠中不会被触发。
- **我们 7.3 现状**：当前 ramdisk 的 `cnss2.ko` 中 `cnss_pci_suspend` 同样在 `0x309dc`、size=764、同一 CFI hash，反编译与 stock 逐行相同；`msm_pcie_pm_suspend_noirq` 同样在 `0x2b230`、size=900。差异在外部环境与并发窗口：
  1. **触发链路与主因**：`drv_connected` 只由 `MSM_PCIE_EVENT_DRV_CONNECT(16)` / `MSM_PCIE_EVENT_DRV_DISCONNECT(32)` 改变（`drivers/net/wireless/cnss2/pci_qcom.c:224-233`），事件源是 `pcie_drv` rpmsg 通道 remove/probe（`drivers/pci/controller/pci-msm.c:6675-6688` 的 `msm_pcie_drv_rpmsg_remove` 清 `rpdev=NULL`、`ep_connected=false` 并通知客户端；`:6633-6643` 的 `msm_pcie_drv_rpmsg_probe` 仅 `schedule_work(&pcie_drv.drv_connect)` 异步重连）。ours 使用 mainline `qcom_glink_native`，ADSP PC 与 Wi-Fi MHI 电源联动：默认 `adsp_pc_enabled = true`（`cnss2/main.c:3552`），`cnss_pci_power_off_mhi` 调 `cnss_wlan_adsp_pc_enable(true)`（`pci.c:1780`）允许 ADSP PC，MHI power-on 后才调 `cnss_wlan_adsp_pc_enable(false)` 禁止 ADSP PC（`pci.c:1751`；经 `MSM_PCIE_DRV_PC_CTRL` 发 DRV rpmsg，`pci_qcom.c:272-298`）。若 ADSP PC 或链路状态切换导致 `"pcie_drv"` rpmsg 通道 remove 后异步重连尚未完成（或系统休眠中发生断连），`cnss_pci_suspend` 在 `pci.c:3103-3108` 读到 `drv_connected==0` 立即返回 `-EAGAIN`，且消息级别只是 `cnss_pr_dbg`（`KERN_DEBUG`）。即使快照时 `drv_connected=1`，后续 `msm_pcie_drv_suspend` 还可能因 `!ep_connected` 返回 `-EINVAL`（`pci-msm.c:7732-7736`）或 `msm_pcie_drv_send_rpmsg` 失败（`rpdev=NULL` `-EIO`，`pci-msm.c:7503-7507`；completion 超时 `-ETIMEDOUT`，`:7536-7543`；被 `msm_pcie_drv_suspend` 统一改为 `-EBUSY`，`:7744-7747`），最后又在 `cnss_pci_suspend_bus` 被映射为 `-EAGAIN`（`pci.c:3027-3029`）。
  2. **三处可坐实的状态更新/锁竞态（stock 同源码也有，被 ADSP PC/glink 重连频率放大）**：
     - `msm_pcie_drv_connect_worker`（`pci-msm.c:6854-6858`）**先** `msm_pcie_notify_client(..., MSM_PCIE_EVENT_DRV_CONNECT)`（客户端回调立刻把 `drv_connected` 设为 1），**后**在 `drv_pc_lock` 里设 `drv_info->ep_connected = true`。
     - `msm_pcie_drv_notify_client` 的 disconnect 分支（`pci-msm.c:6662-6669`）**先**同步通知客户端（清客户端 `drv_connected=0`），**后**拿 `drv_pc_lock` 清 `ep_connected=false`。
     - `msm_pcie_ssr_notifier` 在 `QCOM_SSR_BEFORE_SHUTDOWN`（action 2）时（`pci-msm.c:6811-6814`）**不加 `rpmsg_lock`** 直接写 `pcie_drv->rpdev = NULL`，也不清 `ep_connected`、不发 `MSM_PCIE_EVENT_DRV_DISCONNECT`（只发 `MSM_PCIE_EVENT_WAKEUP`），导致 `drv_connected`/`ep_connected` 残留为 1 而 `send_rpmsg` 在 `:7505` 读到 NULL `rpdev` 失败。
  3. **运行时日志证据**（`tmpdev/t6_live_dmesg.txt`）：ADSP `remoteproc1` 到 `18.669s` 才 `Booting fw image adsp.mdt`，`18.876s` 才 `DRV subsystem is connected`（远晚于 5.2s 的 PCIe/MHI 首次枚举）；`27.042s` 完成 `IDLE_SHUTDOWN(14)` 并 `QMI WLFW service disconnected`，直到 `46.445s` 才重新 `QMI WLFW service connected`（中间 19.4s 断连窗口），证明本机 ADSP/WLFW 在 PC/idle 路径上有明显的服务断连-重连周期。
- **影响评估**：`cnss_pci_suspend` 返回 `-EAGAIN`（errno -11）会被 PM core 视为可重试的临时失败，但在系统休眠流程中直接中止本次 `dpm_suspend`，设备被依次 resume 回退，表现为 `echo mem > /sys/power/state` 立即失败退出、无法进入深睡，带来续航和待机功能失效。`-EAGAIN` 在 `cnss_pci_suspend` 里共有 4 个来源：A）`pci.c:3107`（`drv_connected==0` 早退，只打 `KERN_DEBUG`）；B）`pci.c:2975-2979`（`driver_ops->suspend` 即 `qca_cld3` PLD suspend 返回错，转成 `-EAGAIN` 并打 `KERN_ERR`）；C）`pci.c:3010-3012`（`CNSS_MHI_SUSPEND` 失败）；D）`pci.c:3027-3029`（链路/DRV 移交失败，含 `msm_pcie_drv_suspend` 的 `-EINVAL`/`-EBUSY`）。日志难定位的原因：`cnss_debug_ipc_log_print`（`cnss2/debug.c:931-945`）把 `KERN_DEBUG` 也写入 ring buffer，同时写独立 `ipc_log` `"cnss"` 缓冲区；实测 dmesg ring buffer 约 368KB，且被海量 `sde_plane/sde_crtc` DRM 打印刷屏覆盖，早期 CNSS 行容易丢失。当前 `.suspend` 失败发生在进入 `noirq` 之前，尚未破坏固件 WOW 配置，属于“进不去休眠”而非“睡死/唤不醒”，但每次尝试都会带来显示/Wi-Fi 状态回退抖动。
- **建议修法**：按“先确认分支、再落最小补丁、保留 DT 非 DRV 退路”三步进行，不改动 stock 同构的 `cnss2` 拒绝框架本身：
  1. **一次测试确认出口（不改逻辑）**：在 suspend 失败后读取 debugfs 下独立的 IPC log `"cnss"` 缓冲区（不受 dmesg 环形覆盖影响），或在测试前用 `dmesg -w` 持续流式输出日志到外部/大文件。判据：有 `DRV: client requests to DRV suspend while not connected` / `DRV: failed to send rpmsg` / `DRV: completion timeout` → 出口 D；有 `Failed to suspend host driver` → 出口 B（另查 `qca_cld3` PLD suspend）；两者都无 → 出口 A。也可临时把 `pci.c:3106` 的 `cnss_pr_dbg` 改成 `cnss_pr_err` 一锤定音。
  2. **最小竞态补丁（改 `src/ack-7.3/drivers/pci/controller/pci-msm.c`）**：
     - `msm_pcie_drv_connect_worker`（`:6854-6862`）：先持 `drv_pc_lock` 把 `drv_info->ep_connected = true`（并保持锁内 PC work 队列逻辑），**释放锁后**再 `msm_pcie_notify_client(..., MSM_PCIE_EVENT_DRV_CONNECT)`。
     - `msm_pcie_drv_notify_client` disconnect 分支（`:6662-6669`）：先持 `drv_pc_lock` 清 `ep_connected=false` 并取消 PC work、释放锁，**之后**再 `msm_pcie_notify_client(pcie_dev, event)` 通知客户端。
     - `msm_pcie_ssr_notifier`（`:6811-6814`）：持 `pcie_drv.rpmsg_lock` 清 `pcie_drv.rpdev = NULL`，同时在 `drv_pc_lock` 下清 `ep_connected=false` 并向客户端发送 `MSM_PCIE_EVENT_DRV_DISCONNECT`（替代只发 `EVENT_WAKEUP` 导致状态残留）。
     - 若确认是休眠前 ADSP PC 切换引起 `pcie_drv` 断连：在 `cnss2` 已有的 `PM_SUSPEND_PREPARE` 阶段（`cnss_pm_notify` 钩子中、链路仍在线且 DRV rpmsg 可用时）对 `adsp_pc_enabled == true` 的设备调 `cnss_wlan_adsp_pc_enable(pci_priv, false)` 临时禁止 ADSP PC，并在 `PM_POST_SUSPEND` 或 suspend 失败回退时恢复 `true`（切勿放到 `.suspend` 链路断开之后再调用）。
  3. **非 DRV A/B 对照 / 退路（仅改 DT）**：删除 `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:1524` 的 `qcom,drv-supported;`。必须删 DT 属性而不能在运行时改 debugfs `DISABLE_DRV` quirk：因为 `cnss_pci_is_drv_supported`（`drivers/net/wireless/cnss2/pci.c` / `pci_qcom.c:159-169`）在 probe 时根据 DT 属性设置 `CNSS_HAS_DRV_SUPPORT` 并向固件 `cnss_set_feature_list(plat_priv, CNSS_DRV_SUPPORT_V01)`，运行时开 quirk 会让固件已协商 DRV 而 host 拒绝 DRV。删 DT 属性会同时关闭 `pci-msm`（`pci-msm.c:6078`）和 `cnss2`（`pci_qcom.c:160`）两侧的 DRV，跳过 `pci.c:3101-3110` 拒绝门，走 `pci.c:3018-3031` 普通 D3hot + 链路 L2 挂起，并让 PMO 走 non-DRV WOW（`techpack/wlan/qcacld-3.0/components/pmo/core/src/wlan_pmo_suspend_resume.c:806-812` 不置 `WMI_WOW_FLAG_ENABLE_DRV_PCIE_L1SS_SLEEP`）。代价是失去 ADSP DRV L1ss sleep 交接、待机功耗升高；当前固件字符串为 `WLAN.HSP.2.0...`（`t6_live_dmesg.txt` 46.486s），non-DRV WOW 代码路径完整，可直接实测验证。
  - **主控复核补充（F06.md）**：主控用 `nl` 核对 `pci-msm.c` 三处行号准确：`:6854-6858` 先通知 CONNECT 后置 `ep_connected=true`、`:6662-6669` 先通知 DISCONNECT 后清 `ep_connected=false`、`:6811-6814` SSR 不加锁清 `rpdev=NULL` 且不发 DISCONNECT。这是当前 `echo mem > /sys/power/state` 返回 `-EAGAIN` 的直接根因链。

---


### P2 级差异（30 条）

### 21. [P2] ktz8866 / mi_display: brightness_clone 直接改物理背光且不保存独立 clone 值、不发 sysfs_notify 或 disp_feature 事件

- **编号 & 标题**：`P2-01（总序号 21）` — [P2] ktz8866 / mi_display: brightness_clone 直接改物理背光且不保存独立 clone 值、不发 sysfs_notify 或 disp_feature 事件

- **原厂行为（IDA 证据）**：
  - `msm_drm.ko :: brightness_clone_store@0x162cc4` → `mi_dsi_display_set_brightness_clone@0x16c61c` → `mi_dsi_panel_set_brightness_clone@0x1713e4`：
    - 加 mutex 后把用户写入值存入面板结构体 `*(panel + 2476)`，按 `*(panel + 2484)`（`max_brightness_clone`）做上限 clamp，再把 clamp 后的值写入 `*(panel + 2480)`（clone 亮度变量）；
    - 调用 `mi_disp_feature_event_notify_by_type(disp_id, 5, 4, *(panel + 2480))`，进入 `mi_disp_feature_event_notify@0x161efc` 给 `/dev/mi_display/disp_feature` 的客户端事件队列投递一个 `type = 5`、负载 4 字节（亮度值）的事件（队列事件头为 `{disp_id, type, len+12}`）。
    - **全程不调用 `backlight_device_set_brightness` 或 `ktz8866_backlight_update_status`**。
  - 返回 `brightness_clone_store` 后还调用 **`sysfs_notify(a1, NULL, "brightness_clone")`**。
  - `msm_drm.ko :: brightness_clone_show@0x162bd0` 经 `mi_dsi_display_get_brightness_clone@0x16c664` → `mi_dsi_panel_get_brightness_clone@0x1714d4` 读取 clone 亮度变量（`*(panel+2480)`），`snprintf("%d\n", ...)` 返回（读写值对称，与物理 `props.brightness` 解耦）。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/video/backlight/ktz8866.c:141-166`（`brightness_clone_store`）：mutex 保护下在 `:157-158` 执行 `val = clamp(val, 0, (int)mi_display_bl->props.max_brightness); ret = backlight_device_set_brightness(mi_display_bl, val);`，直接修改物理 KTZ8866 背光并覆盖 `props.brightness`；没有单独保存 clone 变量，没有 `sysfs_notify`，也没有向 `/dev/mi_display/disp_feature` 投递 type=5 事件。
  - `src/ack-7.3/drivers/video/backlight/ktz8866.c:126-139`（`brightness_clone_show`）：`sysfs_emit(buf, "%d\n", mi_display_bl->props.brightness)`，读的是物理背光的 `props.brightness`。
  - **历史背景（必须尊重）**：`notes/archive/STATUS-archive-20261224.md:323-324` 已记录——厂商 HWC `libsdmcore` 在 Doze 唤醒后只写 `brightness_clone` 节点而不写标准 `brightness` 节点，缺这个转发会导致熄屏再亮屏黑屏；因此**这里的“写物理背光”桥接是刻意且已被真机验证必要的工程决策，绝不能删**。

- **影响评估**：
  - 主链路（防 Doze 唤醒黑屏）已经工作，问题只在边缘语义：
    1. `brightness_clone` 读写值跟随 `props.brightness`（若面板最大亮度 `bl_max_level` 缩放后写进 `ktz8866` 的 `max_brightness` 不同，或被别的路径改了 `props.brightness`，`brightness_clone_show` 读回值会与用户写入值不同）。
    2. 任何 `poll`/`inotify` 监听 `/sys/class/mi_display/disp-DSI-0/brightness_clone` 变化的用户态守护进程收不到 `sysfs_notify`；读 `/dev/mi_display/disp_feature` 等 type=5 事件的监听者（若存在）收不到亮度变化事件。
    3. 该 store 路径绕过 `dsi_panel_set_backlight` 直接打背光芯片，若在第 05 条所述的 AOD/LP1 期间被写入，可能直接拉亮物理背光（这也是第 05 条潜在触发来源之一）。

- **建议修法**：
  - 保留 `:158` `backlight_device_set_brightness` 转发以防黑屏，同时最小补齐原厂对称语义：
    1. 在 `ktz8866.c` 增加 `static int clone_brightness;` 与 `static int max_clone_brightness = ...;`，`store` 时 clamp 后同时保存到 `clone_brightness` 并调用 `sysfs_notify(&dev->kobj, NULL, "brightness_clone")`；`show` 改为返回 `clone_brightness`（首次未写时可默认返回当前 `props.brightness`）。
    2. 转发到物理背光前判断当前面板是否处于 AOD/LP1 状态（可通过导出查询接口或 sysfs/DRM 状态判断），非亮屏态只存 `clone_brightness` 值而不立即点亮物理背光，与第 05 条的门控形成一致保护。

---

### 22. [P2] mi_display: /sys/class/mi_display/disp-DSI-0 仅导出 3 个属性，缺 doze_brightness 等节点且未创建 /dev/mi_display/disp_feature

- **编号 & 标题**：`P2-02（总序号 22）` — [P2] mi_display: /sys/class/mi_display/disp-DSI-0 仅导出 3 个属性，缺 doze_brightness 等节点且未创建 /dev/mi_display/disp_feature

- **原厂行为（IDA 证据）**：
  - 类与 devnode：`msm_drm.ko :: mi_disp_core_init@0x161520` `class_create("mi_display")`；`mi_disp_devnode@0x1616ac` 返回 `kasprintf("%s/%s", "mi_display", name)`，即 sysfs 路径挂在 `/sys/class/mi_display/` 下。
  - 字符设备：`mi_disp_feature_init@0x161798`（`drm-midisp.c` 与本次补充反编译 `/tmp/mi_disp_init_check.c:37`）调用 `mi_disp_cdev_register("disp_feature", &disp_feature_fops, ...)`（`mi_disp_cdev_register@0x1612c8`）并用 `device_create(..., "disp_feature")` 创建设备节点，经 `mi_disp_devnode` 生成 **`/dev/mi_display/disp_feature`**（vendor `file_contexts` 中标签为 `vendor_displayfeature_device`）。
  - ioctl 表：`mi_disp_ioctl@0x163874` 使用 `disp_ioctls` 表按 `_IOC_NR` `0..0xF`（0–15）分发（12 号保留返回 `-EINVAL`，支持变长参数协商 `copy_from_user`/`copy_to_user`）。
  - 每个面板的 sysfs 目录：`mi_disp_feature_attach_display@0x1619a8` 在 `mi_display` class 下 `device_create(..., "disp-%s-%d", "DSI", disp_id)` 生成 **`disp-DSI-0`**，然后 `sysfs_create_groups` 使用 `disp_feature_attrs`（共 14 个属性）：
    `disp_param(0644)`、`mipi_rw(0644)`、`panel_info(0444)`、`wp_info(0444)`、`gray_scale_info(0444)`、`dynamic_fps(0444)`、`doze_brightness(0644)`、`brightness_clone(0644)`、`max_brightness_clone(0444)`、`hw_vsync_info(0444)`、`cell_id(0444)`、`disp_count(0644)`、`panel_manufacturer_info(0444)`、`flatmode_check(0444)`。
  - 重点属性 `doze_brightness` 的真实语义（**注意它不是亮度等级，而是 0/1/2 模式**）：
    - `doze_brightness_store@0x162ae8` → `mi_dsi_panel_set_doze_brightness@0x170acc`：参数模式为 `0`（`doze_to_normal`，退出 LBM/AOD 状态）、`1`（`DOZE_HBM`，发 `dsi_panel_tx_cmd_set(panel, 0x21 /* 33 */)`）、`2`（`DOZE_LBM`，部分面板先发 cmd 37 更新参数再发 `dsi_panel_tx_cmd_set(panel, 0x22 /* 34 */)`）；若 AOD 已处于目标模式重复写入会 skip。
    - `doze_brightness_show@0x1629f4` → `mi_dsi_panel_get_doze_brightness@0x1710c4` 返回当前 doze 模式状态值。
  - `wp_info_show` 对应 `mi_dsi_display_read_wp_info@0x16bdf8`：从面板读白点信息到字符串缓冲（未读/空时为零初始化字符串加换行）。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/video/backlight/ktz8866.c:206-211` 的 `mi_display_attrs[]` 只包含 `brightness_clone`、`max_brightness_clone`、`wp_info` 三项；且 `wp_info_show`（`:199-203`）固定返回 `"\n"`。
  - `src/ack-7.3/techpack/display/` 全目录 grep `mi_disp` 为 **0 命中** —— 没有 `/dev/mi_display/disp_feature` 字符设备，没有 `disp_ioctls`，也没有 `doze_brightness`、`disp_param`、`panel_info`、`dynamic_fps` 等节点。
  - 设备端 init 脚本确实会触碰其中多个节点：`<lineage24-tree>/device/xiaomi/liuqin/init/init.target.rc:179-200` 开机对 `disp-DSI-0`（以及部分 `disp-DSI-1`）下的 `disp_param`、`mipi_rw`、`panel_info`、`wp_info`、`dynamic_fps`、`doze_brightness` 做 `chown system system` / `chmod`。

- **影响评估**：
  - 开机 `init` 执行 `init.target.rc:179-200` 时，对不存在的 `doze_brightness`、`disp_param`、`mipi_rw`、`panel_info`、`dynamic_fps` 节点做 `chown`/`chmod` 会产生一批 `No such file or directory` 错误日志（SELinux/init 日志污染）。
  - 更实质的影响：因为 `init.target.rc` 专门给这些节点配置了属主 `system` 和权限，说明厂商的 AOD/显示特性服务（或系统侧控制脚本/DisplayFeature HAL）在 AOD 模式切换时会写 `doze_brightness`（0/1/2）或读写 `disp_param`。缺 `doze_brightness` 时，依赖它的 AOD HBM/LBM 模式切换接口会以 ENOENT 失败（需结合 Lineage 移植后的 AOD 实现确认其是否已改用标准 DRM AOD 属性）。
  - `/dev/mi_display/disp_feature` 缺失在此前的真机验证中已知对桌面显示/DFPS 非致命（`displayfeature` 基础类部分走 stub），因此整体定级 P2 而非 P1。

- **建议修法**（按性价比从低到高风险分两步）：
  1. **优先补齐低成本 sysfs 节点，消除 init 报错与基础读取失败**：在现有 `ktz8866.c`（或移到更合适的 dsi display 模块并复用同一 `mi_display` class）的 `mi_display_attrs` 中补齐：
     - `panel_info`（0444）：返回面板型号字符串（如 liuqin 的 `M81PB`/`M81P6` 标识，可加换行）；
     - `disp_param`（0644）：至少支持 `kstrtoint` 存值与 `show` 读回（原厂也支持面板参数读写，初期可只存值并在日志记录，避免随意下发未知 DSI 命令）；
     - `doze_brightness`（0644）：`show` 返回内部保存的 `doze_mode`（`0/1/2`），`store` 严格校验输入只能是 `0`、`1`、`2`（其它值返回 `-EINVAL`），存值；**若要真正下发面板 AOD 命令**，需先核对 `sm8475-liuqin-sde-display.dtsi` 中 `0x21`/`0x22` 对应命令组在我们 `enum dsi_cmd_set_type` 中的枚举名（参考第 05 条，原厂索引 0x21/0x22/37 不可直接当我们的枚举下标使用），确认后再调 `dsi_panel_tx_cmd_set`；不确定映射时先只维护状态变量也比节点 ENOENT 报错强，且绝不能把 `0/1/2` 当成 `0..4095` 的背光亮度写进背光驱动。
     - `panel_manufacturer_info`、`disp_count` 等只读静态信息节点可按需顺手补。
  2. `/dev/mi_display/disp_feature` 字符设备：先检查用户态是否有进程持续打开它（例如 `AodNotifier.cpp` / `LightNotifier.cpp` 等传感器/AOD notifier；`mi_disp_open@0x16325c`、`mi_disp_read@0x163508` 表明它是阻塞读事件队列接口）。若确认有常驻进程反复 open 报错，再补一个最小 cdev（支持 `open`/`poll`/`read` 返回 `{disp_id, type, len}` 队列事件，实现 `mi_disp_ioctl` 基础子集）并在 `ueventd`/`file_contexts` 对齐权限；若用户态无强依赖，维持现状并在 `init.target.rc` 忽略 ENOENT 即可。

---

### 23. [P2] `sde_kms`: `_sde_kms_drm_check_dpms` 的 `old_crtc_state == NULL` 回退硬编码 `old_fps=0`/`old_mode=BLANK`，在 connector-only 原子提交上伪造 `UNBLANK`/`FPS_CHANGE` 面板事件

- **编号 & 标题**：`P2-03（总序号 23）` — [P2] `sde_kms`: `_sde_kms_drm_check_dpms` 的 `old_crtc_state == NULL` 回退硬编码 `old_fps=0`/`old_mode=BLANK`，在 connector-only 原子提交上伪造 `UNBLANK`/`FPS_CHANGE` 面板事件

- **原厂行为（IDA 证据）**：
  - `msm_drm.ko :: _sde_kms_drm_check_dpms@0xa15a4`（大小 1224B）：遍历旧 connector 状态数组，从 `old_state` 的 CRTC 数组项取旧 CRTC state（伪代码 `v16 = *(*(_QWORD *)(v4 + 32) + 56 * *(unsigned int *)(v15 + 160) + 8)`），直接从 `*(v16 + 156)` 读取旧 mode/vrefresh 并用 `drm_mode_vrefresh(v16 + 144)` 计算 `old_fps`，根据 `dpms` 枚举（`dword_229CE8` 映射）计算旧 power mode（`n3`）；仅当 `(old_mode != new_mode) || (old_fps != new_fps)` 且非 `v17 == v12` 无变化情况时调用 `panel_event_notification_trigger`。原厂没有 `old_fps = 0` / `old_mode = BLANK` 的回退分支。

- **我们 7.3 现状**：
  - `src/ack-7.3/techpack/display/msm/sde/sde_kms.c:1033-1047`（commit `01ea73e60` 修改）：
    ```c
    if (old_conn_state->crtc) {
        old_crtc_state = drm_atomic_get_old_crtc_state(old_state, old_conn_state->crtc);
        if (old_crtc_state) { ... }
        else {
            old_fps = 0;
            old_mode = DRM_PANEL_EVENT_BLANK;
        }
    } else { old_fps = 0; old_mode = DRM_PANEL_EVENT_BLANK; }
    ```
  - `drm_atomic_get_old_crtc_state`（`src/ack-7.3/include/drm/drm_atomic.h:783-787`）直接返回 `state->crtcs[drm_crtc_index(crtc)].old_state`。
  - **NULL 分支确实可达**：`drm_atomic_get_connector_state`（`src/ack-7.3/drivers/gpu/drm/drm_atomic.c:1360-1405`）只把 connector 放进 `state->connectors`，**不会自动调用 `drm_atomic_get_crtc_state`**（对比 `drm_atomic_get_plane_state` 在 `drm_atomic.c:662-669` 会主动拉入 plane 所在 CRTC）。因此一次只改 connector 属性（例如 `hdr_metadata`、`LP`、`dimming_min_bl`、`dimming_dyn_ctrl`、`dsc_mode`、`frame_trigger_mode`）而 CRTC 状态未变更的 atomic commit，会有 `old_conn_state->crtc != NULL` 但 `old_state->crtcs[idx].old_state == NULL`。
  - 触发后续逻辑：`:1049` 判断 `old_mode != new_mode || old_fps != new_fps`，`:1062-1063` 当 `old_mode == new_mode && old_fps != new_fps` 时改写为 `DRM_PANEL_EVENT_FPS_CHANGE`。在 post-commit 路径（`sde_kms.c:1610` 以 `is_pre_commit=false` 调用；调用点在 `msm_atomic.c:590` `complete_commit` 中，位于 `:592` `drm_atomic_commit_put` 之前，**旧状态指针本身尚未释放，无 UAF**）会发出 `early_trigger=false` 的假事件：
    - 正常亮屏（`new_mode = UNBLANK, new_fps = 120`）做 connector 属性更新 → `old_mode` 被当成 `BLANK`，发出假 `DRM_PANEL_EVENT_UNBLANK`（`old_fps=0`）。
    - 熄屏进 `BLANK`（`new_mode = DRM_PANEL_EVENT_BLANK`）做 connector 更新且 `old_crtc_state == NULL` → `old_mode == new_mode` 但 `0 != 120`，被转成假 `DRM_PANEL_EVENT_FPS_CHANGE`（`old_fps=0 -> new_fps=120`）。
  - 当前 ramdisk 中实际导入 `panel_event_notifier_register` 的只有 `qti_battery_charger_main_m81.ko`（`nm` 验证；`msm_drm.ko` 自身通过 vmlinux 内置符号 `panel_event_notification_trigger` 发送事件，`out/ack-7.3/System.map` 中 `panel_event_notifier_register` 在 `ffffffc0809dea40`、`panel_event_notification_trigger` 在 `ffffffc0809deb4c`）：`qti_battery_charger.c:6914-6916` 为 primary 面板注册 `PANEL_EVENT_NOTIFICATION_PRIMARY` 回调 `screen_state_for_charge_callback`（`:6841-6868`）：忽略 `early_trigger=true` 与 `FPS_CHANGE`，但收到假 `DRM_PANEL_EVENT_UNBLANK` 会执行 `blank_state = 0` 并 `schedule_work(&bcdev->notify_blankstate_work)`（若在 AOD `BLANK_LP` 与 `UNBLANK` 边界状态被误覆盖，`blank_state` 用于充电 SOC 更新策略）。

- **影响评估**：
  - 当前桌面不会黑屏或崩溃，指针生命周期安全；但在亮屏下每次仅改 connector 属性都会多投递一次假 `UNBLANK` 事件给充电模块（触发一次多余的 `notify_blankstate_work` 调度与 `blank_state` 写入），属于提交 `01ea73e60` 引入的逻辑偏差，定级 **P2**。
  - `old_crtc_state == NULL` 在 DRM 语义里代表“该 CRTC 未被纳入本次原子状态、状态未发生 swap”，其旧状态就是**当前 `crtc->state`**（`swap_state` 只把 `state->crtcs[i].new_state` 换到 `crtc->state` 并把旧状态存进 `state_to_destroy`，见 `drivers/gpu/drm/drm_atomic_helper.c:3329-3337`；CRTC 不在 state 中时 `crtc->state` 从未改变）。

- **建议修法**：
  - 将 `sde_kms.c:1040-1043` 的 fallback 改为复用当前未变化的 `crtc->state`（前提 `old_conn_state->crtc` 非 NULL）：
    ```c
    old_crtc_state = drm_atomic_get_old_crtc_state(old_state, old_conn_state->crtc);
    if (!old_crtc_state)
        old_crtc_state = crtc->state; /* CRTC not in state -> unchanged current state */
    if (old_crtc_state) {
        old_fps = drm_mode_vrefresh(&old_crtc_state->mode);
        old_mode = _sde_kms_get_blank(old_crtc_state, old_conn_state);
    } else {
        old_fps = 0;
        old_mode = DRM_PANEL_EVENT_BLANK;
    }
    ```
    这样只对真正发生 CRTC 变化的提交比较 `old_mode/new_mode` 与 `old_fps/new_fps`，connector-only 提交不会再误报 `UNBLANK`/`FPS_CHANGE`（LP 属性变化导致的 `BLANK_LP` 切换也能被正确比较出来，因为 `_sde_kms_get_blank` 读的是 `conn_state` 的 `LP` 属性——`sde_kms.c:988-990`）。

---

### 24. [P2] spi-geni-qcom: 全局 runtime autosuspend_delay 从原厂 250ms 改为 1000ms，SPI 总线空闲电源投票多驻留 750ms

- **编号 & 标题**：`P2-04（总序号 24）` — [P2] spi-geni-qcom: 全局 runtime autosuspend_delay 从原厂 250ms 改为 1000ms，SPI 总线空闲电源投票多驻留 750ms

- **原厂行为（IDA 证据）**：
  `spi-msm-geni.ko :: spi_geni_probe@0x28c0`（`spi_geni_probe$4d7197e886fe809375b508a18518b99f`，1944B）在 `devm_pm_runtime_enable` 前配置 autosuspend：
  ```c
  if (!*(v9 + 509)) { // DT "qcom,disable-autosuspend" 属性不存在时
      pm_runtime_set_autosuspend_delay(v4, 250);
      pm_runtime_use_autosuspend(v4, 1);
  }
  ```
  即原厂所有 `spi-msm-geni` 控制器的默认 autosuspend 延迟统一为 **250ms**（与触摸 `spi4` 高频率/RT 配置同时启用）。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/spi/spi-geni-qcom.c:1150-1152`：
    ```c
    pm_runtime_use_autosuspend(&pdev->dev);
    pm_runtime_set_autosuspend_delay(&pdev->dev, 1000);
    ret = devm_pm_runtime_enable(dev);
    ```
    所有 `spi-geni-qcom` 实例的 autosuspend 延迟都是 **1000ms**（上游 mainline 从 250ms 提到 1000ms 的改动，或提交历史中调整），且不支持原厂 DT `qcom,disable-autosuspend` 属性判断。
  - `qcom,rt` 属性读取已对齐：`:1137-1138` `if (device_property_read_bool(dev, "qcom,rt")) spi->rt = true;`，与原厂 `stock-runtime.dts` `spi4` 的 `qcom,rt;` 一致。

- **影响评估**：
  - 所有挂在 `spi-geni-qcom` 上的外设总线（例如 `spi4` 触控，以及同驱动管理的其它 SE 总线上的外设如 `spi10` 指纹 FPC1264 等），每次 SPI 传输完成后 QUPv3 SE 时钟、寄存器电源域及 interconnect/RPMh 投票会继续驻留 **1000ms 而不是 250ms**，空闲关断时间推迟了 4 倍（多 750ms）。
  - 对日常滑屏间歇触摸（触摸抬起后总线空闲 1s 内若再次触摸或相邻设备活动，时钟一直不关）及指纹模块间歇探测场景，会造成不必要的待机/日常静态功耗浪费。属于纯功耗回归，不影响功能。

- **建议修法**：
  - 最小对齐：把 `src/ack-7.3/drivers/spi/spi-geni-qcom.c:1151` 的 `1000` 改回 `250`（与原厂 `spi_geni_probe@0x28c0` 一致）。
  - 为兼顾特殊外设兼容性，可选地支持 DT 属性覆盖：
    ```c
    u32 delay_ms = 250;
    device_property_read_u32(&pdev->dev, "qcom,autosuspend-delay-ms", &delay_ms);
    if (!device_property_read_bool(&pdev->dev, "qcom,disable-autosuspend"))
        pm_runtime_set_autosuspend_delay(&pdev->dev, delay_ms);
    pm_runtime_use_autosuspend(&pdev->dev);
    ```
  - 触控跟手性无需担心：已经配置了 `spi->rt = true`（`spi-geni-qcom.c:1137-1138`）保证 runtime PM 线程调度延迟低，且 250ms 本身已覆盖绝大多数连续触控报文间隔。

---

### 25. [P2] spi-geni / pinctrl (spi4): &spi4 缺 "sleep" pinctrl 态、驱动无 pinctrl_select_state 切换，且触控休眠未切 CS(gpio19) 下拉低

- **编号 & 标题**：`P2-05（总序号 25）` — [P2] spi-geni / pinctrl (spi4): &spi4 缺 "sleep" pinctrl 态、驱动无 pinctrl_select_state 切换，且触控休眠未切 CS(gpio19) 下拉低

- **原厂行为（IDA 证据）**：
  原厂在 **总线控制器** 和 **触控驱动** 两层都做 pinctrl 切换（双层覆盖 SCK/MOSI 和 CS）：
  1. **控制器层 `spi-msm-geni.ko`**：
     - `spi_geni_probe@0x28c0`（`spi-all.c:398-422`）：`devm_pinctrl_get` 后通过 `pinctrl_lookup_state(pinctrl, "active")`（`default` 别名）与 `pinctrl_lookup_state(pinctrl, "sleep")` 查找两组状态保存到控制器结构体；
     - `spi_geni_prepare_transfer_hardware`（`spi-all.c:1069`）：每次准备传输时 `pinctrl_select_state(pinctrl, active_state)`；
     - `spi_geni_unprepare_transfer_hardware`（`spi-all.c:2612`）：每次结束使用传输硬件（含 runtime idle 路径）时执行 **`pinctrl_select_state(pinctrl, sleep_state)`**，即每次传输空闲后都会把引脚切到 `sleep` 状态，而不只是系统 suspend 时！
  2. **触控驱动 `nt36532_touch.ko`**：
     - `nvt_ts_probe@0x443dc`：`devm_pinctrl_get` 后 `pinctrl_lookup_state(p, "pmx_ts_active")`（存 `ts[110]`）、`pinctrl_lookup_state(p, "pmx_ts_suspend")`（存 `ts[111]`），probe 里 `pinctrl_select_state` 选中 active；
     - `nvt_ts_suspend@0x4b960`：非手势唤醒分支（`db_wakeup == 0`）写完深睡命令后执行 `pinctrl_select_state(ts[109], ts[111])`（`pmx_ts_suspend`）；
     - `nvt_ts_resume@0x4c34c`：非手势唤醒分支恢复 `pinctrl_select_state(pinctrl, ts[110])`（`pmx_ts_active`）。
  3. **原厂 DT（`tmpdev/stock/stock-runtime.dts`）**：
     - `spi4`（`spi@990000`）自身带两组 pinctrl：`pinctrl-names = "default", "sleep"; pinctrl-0 = <0xd8 0x581>; pinctrl-1 = <0xd9 0x582>;`，其中 `0xd8`（`qupv3_se4_spi_active`）把 gpio17/gpio18 配为 `function = "qup4"`、`bias-disable`，而 `0xd9`（`qupv3_se4_spi_sleep`）把 **gpio17/gpio18（SCK/MOSI）** 配为 `function = "gpio"`、`drive-strength = <6>`、`bias-pull-down`、`output-low`；
     - `novatek@0` 带 `pinctrl-names = "pmx_ts_active", "pmx_ts_suspend"`（`stock-runtime.dts:12826-12827`），`pinctrl-0 = <0x583>`（`ts_cs_active`：gpio19 `function = "qup4"`）、`pinctrl-1 = <0x584>`（`ts_cs_suspend`：`mux { pins = "gpio19"; function = "gpio"; }`，`config { pins = "gpio19"; drive-strength = <0x06>; bias-pull-down; output-low; }`）。

- **我们 7.3 现状**：
  - `src/ack-7.3/drivers/spi/spi-geni-qcom.c` **全文件没有任何 `pinctrl` 相关代码**（grep `pinctrl` 0 命中）—— 既不 lookup `"sleep"`，也不在 prepare/unprepare 或 runtime suspend（`:1173` `spi_geni_runtime_suspend`）里切引脚状态，SPI 引脚 24 小时常驻 `qup4` 复用态。
  - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8450.dtsi:1497-1498` `&spi4` 只有：
    `pinctrl-names = "default"; pinctrl-0 = <&qup_spi4_data_clk>, <&qup_spi4_cs>;`（缺 `"sleep"` 状态）。`qup_spi4_cs`（`sm8450.dtsi:4170-4175`）为 `pins = "gpio19"; function = "qup4"; drive-strength = <6>; bias-disable;`。
  - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:2045-2056` `touchscreen@0` 节点没有任何 `pinctrl-0`/`pinctrl-1`/`pinctrl-names` 属性。
  - `src/ack-7.3/drivers/input/touchscreen/nt36523/` 里 `nt36xxx.h:39-40` 虽然定义了 `PINCTRL_STATE_ACTIVE`/`PINCTRL_STATE_SUSPEND` 字符串，但 `nt36xxx.c` 中 **没有调用 `pinctrl_select_state`**（`nvt_ts_suspend` 位于 `nt36xxx.c:2152`，`:2212-2218` 发完 `0x11` 深睡命令就置 `touch_awake = false` 结束，不切 CS 下拉态）。

- **影响评估**：
  - 触控发 `0x11` 进入 deep sleep 后，CS（GPIO19）保持 `qup4` 复用且 `bias-disable`，SCK/MOSI（GPIO17/18）也保持 `qup4` 复用而不下拉低。原厂休眠时 CS 被切为普通 GPIO 并下拉低、SCK/MOSI 也切为 GPIO 下拉低。
  - 保持 SPI 复用与浮空/主机保持电平在休眠期间会增加 TDDI 接口静态漏电及外部毛刺误触发风险（例如外部干扰或电平漂移被误识别为 CS 有效沿）。当前主链路休眠唤醒已验证正常，故定级 P2（低功耗/稳健性优化），不是致命故障。

- **建议修法**（优先纯 DTS + 最小驱动补充，避免 GPIO19 状态争抢导致引脚被锁）：
  - **方案 A（最贴近原厂，推荐）**：
    1. 在 `sm8450.dtsi`（或 `sm8475-xiaomi-liuqin.dtsi` 对应 pinctrl 节点内，避免改通用文件影响其它板）为 `&spi4` 添加 `"sleep"` 状态：`pinctrl-names = "default", "sleep";`，`pinctrl-1 = <&qup_spi4_data_clk_sleep>, <&qup_spi4_cs_sleep>;`——不过更精确对齐原厂的做法是 `pinctrl-0 = <&qup_spi4_data_clk>, <&qup_spi4_cs>`、`pinctrl-1 = <&qup_spi4_data_clk_sleep>, <&qup_spi4_cs>`（CS 仍由触控层管），其中 `qup_spi4_data_clk_sleep` 把原厂 `qupv3_se4_spi_sleep` 对应的 SCK/MOSI 引脚（核对我们 `qup_spi4_data_clk` 具体包含的 GPIO 号，不要默认就是 17/18，先 `sed -n '4177,4190p' sm8450.dtsi` 确认）设为 `function = "gpio"; bias-pull-down; output-low;`。
    2. 给 `spi-geni-qcom.c` 补上极简 pinctrl 切换（参考 5.10 vendor 源码 `<lineage24-tree>/kernel/xiaomi/sm8450/drivers/spi/spi-msm-geni.c` 的 `prepare_transfer_hardware`/`unprepare_transfer_hardware` 中 `pinctrl_lookup_state` + `pinctrl_select_state` 逻辑，probe 中 `devm_pinctrl_get` + `pinctrl_lookup_state("default"/"sleep")` 可选存在时才启用，找不到 `"sleep"` 状态时静默跳过以兼容其它没有 sleep 态的板子）。
    3. 触控 CS 休眠：在 `touchscreen@0` 补 `pinctrl-names = "pmx_ts_active", "pmx_ts_suspend"`、`pinctrl-0`（gpio19 `qup4`）、`pinctrl-1`（gpio19 `gpio` + `bias-pull-down` + `output-low`），并在 `nt36xxx.c` 的 `nvt_ts_probe` 里 `devm_pinctrl_get` + `pinctrl_lookup_state` 获取两状态（找不到则保持 NULL 跳过），在 `nvt_ts_suspend`（`:2212-2218` 深睡分支）里 `pinctrl_select_state(pinctrl, ts_suspend)`，`nvt_ts_resume` 非手势分支恢复 `pinctrl_select_state(pinctrl, ts_active)`。注意确认内核未开启严格引脚独占（`CONFIG_PINCTRL_STRICT` 在 QCOM pinctrl 默认关闭，因此原厂也是这种 `spi4` 管数据脚、`novatek@0` 管 CS 的重叠分组写法）。
  - **验证要求**：此改动需要真机烧录后实测一次熄屏深睡再唤醒（确认触控能恢复且 CS 被 `pinctrl_select_state` 切回 `qup4` 后无报文错位）。若不想改驱动 C 代码，至少把 `&spi4` 的 `"sleep"` 加上并让 pinctrl 核心在系统 PM suspend 切换也能减少深睡期漏电，但日常 runtime idle 切换必须靠控制器驱动的 `pinctrl_select_state`。

---

### 26. [P2] KGSL：GPU secure 页表与 `gfx3d_secure` 上下文被 `CONFIG_QCOM_SECURE_BUFFER`（恒 0）和 `DOMAIN_ATTR_SECURE_VMID` 桩双重关死，安全 GPU 分配恒返回 `-ENODEV`

- **编号 & 标题**：`P2-06（总序号 26）` — [P2] KGSL：GPU secure 页表与 `gfx3d_secure` 上下文被 `CONFIG_QCOM_SECURE_BUFFER`（恒 0）和 `DOMAIN_ATTR_SECURE_VMID` 桩双重关死，安全 GPU 分配恒返回 `-ENODEV`

- **原厂行为（IDA 证据）**：
  - `msm_kgsl.ko :: kgsl_iommu_secure_map@0xa9ab4`（size=44）：直接取 `secure_context` 的 `domain`（`*(a1+128)` 处上下文 +352）尾调用 `kgsl_iommu_map` 做安全映射，说明原厂 secure 上下文是常态启用的。
  - `msm_kgsl.ko :: kgsl_iommu_start@0xa9e50`：在 :`if (*(QWORD *)(a1+560))` 分支调用 `iommu_context_set_prr(a1, a1+480)`（`a1+480` 为 secure context 区域），即对 `secure_context` 配置 PRR。
  - `msm_kgsl.ko :: kgsl_allocate_secure_global@0x23eb0`：直接调用 `kgsl_alloc_secure_pages(..., priv|0x202)` 分配安全全局内存并 `kgsl_mmu_map_global`，原厂 secure 分配并未因某个不存在的 config 宏整体失效。
  - 原厂 DT `stock-runtime.dts:19165` 存在 `gfx3d_secure { compatible = "qcom,smmu-kgsl-cb"; ... }` 且被原厂 `msm_kgsl` 解析。
- **我们 7.3 现状**：
  - 提交 `4ebee4679` 把 `kgsl_sharedmem.c` 与 `kgsl_iommu.c:1449`（`kgsl_iommu_secure_pagetable`）的编译宏从 `CONFIG_QCOM_SECURE_BUFFER` 改成了 `IS_ENABLED(CONFIG_QCOM_KGSL)`，但漏改了 `src/ack-7.3/drivers/gpu/msm/adreno.c:1253-1254`：`device->mmu.secured = (IS_ENABLED(CONFIG_QCOM_SECURE_BUFFER) && ADRENO_FEATURE(...))`。`out/ack-7.3/.config` 中 `CONFIG_QCOM_SECURE_BUFFER` 根本不存在（0），故运行时 `mmu->secured` 恒为 false。
  - 于是 `kgsl_iommu.c:2418` 的 `iommu_probe_secure_context` 第一关就返回 `-EPERM`（`secure_context.domain` 不 attach、`mmu->securepagetable` 不创建），`kgsl_allocate_secure`（`kgsl_sharedmem.c:1749-1755`）因 `!kgsl_mmu_is_secured` 恒返回 `-ENODEV`。
  - 即使把 `adreno.c:1253` 宏改为开，第二关仍会失败：`kgsl_iommu.c:2446` 调用 `iommu_domain_set_attr(domain, DOMAIN_ATTR_SECURE_VMID, &secure_vmid)`，而 `src/ack-7.3/include/linux/qcom-iommu-util.h:18-23` 的桩函数对 `DOMAIN_ATTR_MAX+16+4`（正是 `DOMAIN_ATTR_SECURE_VMID`，见 :40）**明确 `return -EOPNOTSUPP`**。`kgsl_iommu.c:2448-2454` 遇错直接 `iommu_domain_free` 并返回，根本走不到 :2459 `iommu_attach_device`（且这条提前返回路径没像 :2482 那样清 `mmu->secured`）。同时 `arm-smmu-qcom.c` 的 `qcom_adreno_smmu_init_context`/`qcom_smmu_init_context` 也没有对 `gfx3d_secure` 按 `secure_vmid` 分配/共享页表的钩子。
- **影响评估**：普通非安全 3D 渲染、游戏与 EGL 正常工作（`mmu->securepagetable` 为空时调用方走普通 pagetable，`kgsl_iommu_map_secure_global` 也有 `IS_ERR_OR_NULL` 保护）。但任何请求 GPU content-protection / secure memory（`kgsl_allocate_secure` 路径，如需要 GPU 安全上下文参与的受保护视频合成、安全渲染场景）都会拿到 `-ENODEV` 失败。与 12-25 旧轮“把 secure sharedmem 代码打开”的意图相比只修了一半。
- **建议修法**：最小完整修法需同时做三件事（缺一个都会在半路失败）：
  1. `adreno.c:1253` 去掉不存在的 `IS_ENABLED(CONFIG_QCOM_SECURE_BUFFER)` 门控（保留 `ADRENO_FEATURE(adreno_dev, ADRENO_CONTENT_PROTECTION)`，与 4ebee4679 在 sharedmem/iommu 侧的改法对齐）。
  2. 扩展 `qcom-iommu-util.h` 的 `iommu_domain_set_attr`（或改走 `arm_smmu` 真实接口）对 `DOMAIN_ATTR_SECURE_VMID` 返回 0 并把 `*(int*)data` 存到 `arm_smmu_domain` 新增的字段（或标记 domain secure）。
  3. 在 `arm-smmu-qcom.c` 的 adreno/context `init_context` 中，对 `gfx3d_secure`（或带该标记的 domain）设置 `pgtbl_cfg->alloc/free` 为按该 `secure_vmid`（`VMID_CP_PIXEL`=10）通过 `qcom_scm_assign_mem` 做 HLOS RWX + 安全 VMID 权限共享的分配器（可复用 `qcom_secure_alloc_pages` 模式，注意 `gfx3d_secure` 是 SMMU stage-1 页表，其 walker 由 TZ/GPU secure VMID 访问）。若短期不打算支持 GPU secure pagetable，至少应保持现状干净报错，切勿只改第 1 步（只改第 1 步会因第 2 步 `set_attr` 失败让 secure context 依然建不起来）。
  - **主控复核补充（F01.md）**：**定级调整说明**：本条在 F01 初报为 P1，主控复核后降为 P2——secure GPU buffer 分配失败走的是干净的 `-ENODEV`，普通 3D 游戏/渲染完全正常；mainline SMMU 不支持 TZ `DOMAIN_ATTR_SECURE_VMID` 属 Route A 已知刻意边界，问题是 `4ebee4679` 宏替换漏了 `adreno.c:1253` 一处导致内部逻辑自相矛盾。

---

### 27. [P2] secure system heap 分配失败回滚：对未初始化栈变量 `non_secure_table` 调 `hyp_unassign`；`hyp_assign` 失败分支漏释放新页；prefetch 失败直接 `__free_pages`

- **编号 & 标题**：`P2-07（总序号 27）` — [P2] secure system heap 分配失败回滚：对未初始化栈变量 `non_secure_table` 调 `hyp_unassign`；`hyp_assign` 失败分支漏释放新页；prefetch 失败直接 `__free_pages`

- **原厂行为（IDA 证据）**：原厂 secure system heap 为内置代码，其语义契约是：只把“本次新从 HLOS 分配并已 `hyp_assign` 给安全 VMID 的非安全页”在失败时 unassign 回 HLOS 并释放；已经在安全池中的页（由安全 VMID 拥有、`PagePrivate` 标记）保持安全归属并退回安全池。我方 `src/ack-7.3/drivers/dma-buf/heaps/qcom_secure_system_heap.c:597` 的注释 “We check PagePrivate() below to see if we've reclaimed a particular page” 也表明该函数本意是按页归属处理，而非盲目遍历未初始化 sg 表。
- **我们 7.3 现状**（`src/ack-7.3/drivers/dma-buf/heaps/qcom_secure_system_heap.c`）：
  1. :494 声明 `struct sg_table *table, non_secure_table;`（**未初始化栈变量**）。`non_secure_table` 只在 :549-552 `if (num_non_secure_pages)` 内通过 `sg_alloc_table` 初始化。但当 `num_non_secure_pages == 0`（全部页命中已有安全池 `secure_pages`——池子预热后的小块分配极常见）且随后 `mem_buf_vmperm_alloc_staticvm`（:568-573，内存压力下 `kzalloc` 可失败返回 `-ENOMEM`）或 `mem_buf_dma_buf_export`（:582-585）失败跳到 `hyp_unassign:` 时，:598 无条件执行 `hyp_unassign_sg_from_flags(&non_secure_table, ...)`。该调用进入 `qcom_dma_heap_secure_utils.c:39` 只检查 `sgt->sgl` 非空与 `orig_nents` 非 0，栈上垃圾值很容易通过检查，进而在 `qcom_dma_heap_secure_utils.c:65` `for_each_sg` 解引用垃圾指针，并对随机物理地址发起 `qcom_scm_assign_mem`——崩溃或破坏物理页归属。另外即便 `num_non_secure_pages > 0`，若 :561 `hyp_assign_sg_from_flags` 本身失败走的是 `goto free_non_secure_sg`（:563），该标签在 `hyp_unassign` 之前，安全（已靠 `hyp_assign` 内部回滚），但也连带走到 :608 `if (!hyp_ret)`（此时 `hyp_ret != 0`）而**不释放 `non_secure_pages`**——即便 `qcom_dma_heap_secure_utils.c:81-115` 已经把部分成功段回滚回 HLOS，这些非安全页也被永久泄漏（既没有回系统池也没有 `__free_pages`）。且注释说的 `PagePrivate` 检查在代码里根本没出现。
  2. `process_one_prefetch`（:210-215）：`hyp_assign_sg_from_flags` 失败（`err:` 分支）直接对 `sgt` 全部页 `__free_pages`。若 `hyp_assign` 部分回滚也失败（`qcom_dma_heap_secure_utils.c:104-109` 仅打印错误）或回滚 `kcalloc` OOM（:82-83、111-113），部分页仍归安全 VMID 所有，此时 `__free_pages` 把它们还给 buddy 供 HLOS 复用，会埋下后续 XPU 异常（同理 `system_heap_free` 用 `table->nents` 在 :426 遍历而非 `orig_nents`——虽然该表从未长期 dma map 保持原 `nents`，统一用 `orig_nents` 更稳妥）。
- **影响评估**：触发需要“安全池分配全部命中 + vmperm/export 内存分配失败”或“`hyp_assign` SCM 失败”等异常路径，非常规必现，故定 P2；但一旦在内存压力/fd 压力测试下触发第 1 点，就是栈垃圾指针解引用的内核崩溃或误 assign 物理页。第 2 点属异常路径内存泄漏或极端回滚失败后的页归属风险。
- **建议修法**：
  - 将 `non_secure_table` 初始化为 `{ 0 }`（`struct sg_table non_secure_table = { 0 };`），并把 :598 的 `hyp_unassign_sg_from_flags` 放进 `if (num_non_secure_pages)` 内；最好用 `PagePrivate(sg_page(sg))` 逐页判断哪些页刚被本次 `hyp_assign` 置位、只对这批页 unassign（与函数注释一致）。
  - 区分 `hyp_ret` 与页是否已归 HLOS：仅对仍处于非安全/HLOS 归属的 `non_secure_pages` 做 `__free_pages`（或还给 `qcom_sys_heap` 池），不要因回滚前 `hyp_ret` 残留非 0 而整体漏掉释放。
  - `process_one_prefetch` 失败时，若 `PagePrivate` 已置位说明页已是安全归属，应退回 `secure_heap->pool_list`（或继续 unassign 成功后才释放），而不是无条件 `__free_pages`。

---

### 28. [P2] qcom_dma_heaps：未创建 `"qcom,cp_pixel"` / `"qcom,cp_non_pixel"` 别名 heap，8 个原厂专有库通过 `BufferAllocator` 引用这些名称

- **编号 & 标题**：`P2-08（总序号 28）` — [P2] qcom_dma_heaps：未创建 `"qcom,cp_pixel"` / `"qcom,cp_non_pixel"` 别名 heap，8 个原厂专有库通过 `BufferAllocator` 引用这些名称

- **原厂行为（IDA 证据）**：原厂 `qcom_secure_system_heap_create` 内置实现带有 `secure_system_alias` 参数（该签名被完整移植到 `src/ack-7.3/drivers/dma-buf/heaps/qcom_secure_system_heap.c:643` 并在 :693-706 实现二次 `dma_heap_add` 别名注册），其用途正是为 `"qcom,secure-pixel"` 注册旧名 `"qcom,cp_pixel"` 别名（`"qcom,secure-non-pixel"` 对应 `"qcom,cp_non_pixel"`）。原厂专有用户态二进制字符串证据（在 `<lineage24-tree>/vendor/xiaomi/` 下逐一提取核实）：
  - `"qcom,cp_pixel"`（8 个库含此精确 NUL 结尾字符串）：`libadsprpc.so`（紧邻 `rpcmem_dma_alloc` 与 `RPCMEM_HEAP_ID_CONTIG` 日志串）、`libcdsprpc.so`、`libmdsprpc.so`、`libsdsprpc.so`、`libeva.so`、`libcvp2_1.so`、`libvppcommon.so`、`libcvpcpuRev_skel.so`；
  - `"qcom,cp_non_pixel"`（3 个库）：`libeva.so`、`libcvp2_1.so`、`libcvpcpuRev_skel.so`；
  - 这些 `.so` 均含 `BufferAllocator`/`dmabufheap` 引用（Android `libdmabufheap` 的 `BufferAllocator` 按 heap 名打开 `/dev/dma_heap/<name>`），而非直接用 ION heap mask。
- **我们 7.3 现状**：`src/ack-7.3/drivers/dma-buf/heaps/qcom_dma_heap.c:31-34`：
  ```c
  qcom_secure_system_heap_create("qcom,secure-pixel", NULL, QCOM_DMA_HEAP_FLAG_CP_PIXEL);
  qcom_secure_system_heap_create("qcom,secure-non-pixel", NULL, QCOM_DMA_HEAP_FLAG_CP_NON_PIXEL);
  ```
  第二个参数 `secure_system_alias` 全部传了 `NULL`，因此只注册了 `qcom,secure-pixel` 和 `qcom,secure-non-pixel` 两个名字，`/dev/dma_heap/` 下没有 `qcom,cp_pixel` 与 `qcom,cp_non_pixel`。而 `/dev/dma_heap/qcom,secure-pixel` 与 `/dev/dma_heap/qcom,secure-non-pixel` 确实存在（`qcom_secure_system_heap_create` 首个 `dma_heap_add` 会执行）。
- **影响评估**：请求 `qcom,cp_pixel` / `qcom,cp_non_pixel` 的库首次 `open` 对应节点会 ENOENT，由调用方 fallback（例如 `libadsprpc.so` 的 `rpcmem` 回退普通堆、`libeva` 回退非安全路径——与当前 ADSP/fastrpc 和 EVA 基本用例已验证可用一致）。但在真正需要 `CP_PIXEL` 权限归属的安全缓冲分配场景（如 EVA 安全人脸帧缓冲走 `qcom,cp_pixel`），回退到普通系统堆会破坏原有安全属性或导致后续安全硬件访问失败。定 P2（有别名机制在手、补两行即可恢复原厂 ABI）。
- **建议修法**：把 `qcom_dma_heap.c:31-34` 的两个 `NULL` 分别改为 `"qcom,cp_pixel"` 和 `"qcom,cp_non_pixel"`。现有 `qcom_secure_system_heap_create`（`qcom_secure_system_heap.c:693-706`）已原生支持为同一 `sys_heap`/`pool_list` 注册第二个 heap 名（共享同一个 `system_heap_ops` 与 page pool），无需其他改动。

---

### 29. [P2] `msm_drm` SMMU（`msm_smmu`）: `qcom_iommu_sid_switch` 绑定本地 weak 桩静默返回 0，secure CB SID 切换为 no-op，但 detach 仍清除 `dma_ops` 并标 `domain_attached=false`

- **编号 & 标题**：`P2-09（总序号 29）` — [P2] `msm_drm` SMMU（`msm_smmu`）: `qcom_iommu_sid_switch` 绑定本地 weak 桩静默返回 0，secure CB SID 切换为 no-op，但 detach 仍清除 `dma_ops` 并标 `domain_attached=false`

- **原厂行为（IDA 证据）**：
  - `msm_drm.ko :: msm_smmu_attach@0x15f864`（大小 160B）：若 `client->domain_attached`（偏移 +32）已为真直接返回 0；否则恢复 `client->dma_ops`（若有），然后调用 `qcom_iommu_sid_switch(client->dev, 0 /* SID_ACQUIRE */)`——**仅当返回 0 时才置 `domain_attached = true` 并返回成功**，非零则 `dev_err` 打印 `"iommu sid switch failed (%d)"` 并向上返回错误码。
  - `msm_smmu_detach`（`msm_drm.ko :: msm_smmu_detach@0x15f904`）：调用 `qcom_iommu_sid_switch(dev, SID_RELEASE)`，由原厂 `qcom-iommu-util` / vendor SMMU 驱动实际完成 SID/context-bank 归属切换（安全显示切换 `VMID_CP_PIXEL` ↔ `VMID_CP_SEC_DISPLAY`）。

- **我们 7.3 现状**：
  1. **weak 桩短路真实切换**：
     - `src/ack-7.3/techpack/display/msm/msm_vendor_stubs.c:32-36` 定义：
       ```c
       int __weak qcom_iommu_sid_switch(struct device *dev, enum sid_switch_direction dir)
       { return 0; }
       ```
     - `nm tmpdev/ack7.3/desktop-ramdisk/msm_drm.ko` 确认模块符号表中是 **`W qcom_iommu_sid_switch`（`0x148080`）而非 `U`**——模块内部永远绑定自己的 weak 桩返回 0，即使加载了 `qcom_iommu_util.ko` 也不会重定向。
     - 即便链接到 `drivers/iommu/qcom-iommu-util.c:311-326` 的真实实现，它也要求 `domain->ops`（`qcom_iommu_ops`）实现 `.sid_switch`；全树 `rg sid_switch src/ack-7.3/drivers/iommu/` 只有 `qcom-iommu-util.c` 本身，mainline `arm-smmu`/`arm-smmu-qcom` 均未实现 `.sid_switch`（若走真实现会返回 `-EINVAL`）。此外 `CONFIG_QCOM_IOMMU_UTIL=m`（`.config:6788`），对应 `qcom_iommu_util.ko` 不在 `desktop-ramdisk`。
     - 因此 `msm_smmu.c:95`（attach）和 `msm_smmu.c:125`（detach）的 `qcom_iommu_sid_switch` **恒为返回 0 的空操作**：secure context bank 的 SID 从不发生切换，SMMU 硬件页表仍挂在内核 `iommu-dma` 默认 DMA domain（`msm_smmu_probe` `msm_smmu.c:546` `client->domain = iommu_get_domain_for_dev(client->dev)`）。
  2. **detach 的无条件副作用与上层忽略错误码**：
     - `msm_smmu_detach`（`msm_smmu.c:108-138`）在 SID 切换实际上未发生的情况下，仍在 `:129-133` 执行 `client->dma_ops = get_dma_ops(client->dev); set_dma_ops(client->dev, NULL);` 并在 `:137` 置 `domain_attached = false`。
     - `sde_kms_mmu_detach`（`sde/sde_kms.c:2467-2470`）和 `sde_kms_mmu_attach`（`:2497-2500`）均**忽略 `mmu->funcs->detach/attach` 返回值**，直接置 `aspace->domain_attached = false/true`（`sde_kms.c` `msm_smmu_attach` 在 `qcom_iommu_sid_switch` 非 0 时不恢复 `domain_attached` 的情况因此也被上层掩盖）。
     - 若安全显示过渡（`_sde_kms_secure_ctrl` → `_sde_kms_detach_sec_cb`/`_sde_kms_detach_all_cb` → `_sde_kms_scm_call`，`sde_kms.c:432`、`:468`）期间有非 `MSM_BO_EXTBUF` 的 buffer 调用 `msm_smmu_map_dma_buf`（`msm_smmu.c:276-278` `dma_map_sg_attrs(client->dev, ...)`），此时 `client->dev->dma_ops` 已被设为 `NULL`（DMA API 在 NULL dma_ops 下退回 direct DMA 物理地址映射），而硬件 SID 仍在翻译态 context bank 上 → 硬件会拿 PA 当 IOVA 访问，触发 SMMU translation fault 或取到错误显存。
  3. **非安全桌面路径不受影响（已核实）**：
     - 正常桌面非安全 buffer 映射走 `smmu_aspace_map_vma`（`msm_gem_vma.c:40-57`）→ `aspace->mmu->funcs->map_dma_buf`（`dma_map_sg_attrs(client->dev, ...)`，IOVA 由 `client->dev` 的 `iommu-dma` domain 分配），`vma->iova = sg_dma_address(sgt->sgl)`（`msm_gem_vma.c:52`），不会走 `msm_smmu_map` 里手动 `iommu_map_sg`（`msm_smmu.c:219`，仅供未使用的 `iommu_aspace_ops` 路径调用）。`sde_kms` 启动时 `domain_attached` 初值为 true（`msm_smmu_probe` `msm_smmu.c:553` 与 `sde_kms.c:4368`），不进入 secure detach 时 `dma_ops` 不会被清掉。

- **影响评估**：
  - **非安全桌面合成/普通 UI 完全正常**（与真机桌面已点亮一致），不会日常触发上述 `set_dma_ops(NULL)`。
  - **安全显示内容保护路径（Widevine L1 安全视频平面 / `SDE_DRM_SEC_*` / secure VMID 切换）失效且存在异常窗口**：由于 SID 切换是空操作但 `dma_ops` 被摘除、`domain_attached` 被置 false，一旦 HWC 尝试进入 secure 显示过渡，SCM/上下文切换与 SMMU 实际状态不一致，可能导致安全图层 SMMU fault 或黑屏。考虑到本机刷机场景 Bootloader 已解锁（Widevine 通常降级 L3，SDM/HWC 不会常态下发 secure video composition），实际触发面窄，定级 **P2**（若未来验证 Widevine L1 secure path 则需升为 P1）。

- **建议修法**：
  - 最小止血（不改变现有可用桌面行为）：
    1. 在 `msm_smmu_detach`（`msm_smmu.c:108-138`）中，若 `qcom_iommu_sid_switch` 未实际执行（例如返回 `-EOPNOTSUPP`/`-ENODEV` 或显式检测 weak 桩未提供），**不要清空 `client->dma_ops`、不要置 `domain_attached = false`**，保持 DMA 映射仍走原 `iommu-dma` domain，直接返回错误码让上层 `sde_kms_mmu_detach` 中止本次 secure 过渡并回滚（同时给 `sde_kms_mmu_detach`/`attach` 的 `attach`/`detach` 返回值加检查，失败时不要覆写 `aspace->domain_attached`）。`_sde_kms_detach_sec_cb`/`_sde_kms_detach_all_cb` 已有失败回滚逻辑（`sde_kms.c:418,476-477`），让它真正收到错误即可安全回退。
    2. 或在 `sde_kms.c` 安全过渡入口在确认 SMMU 不支持 `sid_switch` 时直接拒绝 secure SMMU 切换请求（令 HWC 退回非安全 SDE/GPU 合成），避免“假切换成功”。
  - 完整方案（仅当确实要恢复 L1 secure display）：为 7.3 `arm-smmu` 实现 `sid_switch`（通过上下文 bank 重新分配/attach 到安全 `iommu_domain` 而非直接裸改硬件流控）并去掉 `msm_vendor_stubs.c` 中对应的 weak 桩，改动面较大，需配合 TZ/QTEE SCM 实测。

---

### 30. [P2] camera/actuator: MI-CAM-PARKLENS 为简化实现，电源状态判定语义与原厂相反且 PWR_UP 中止路径缺 `is_parklens_power_down` 判断

- **编号 & 标题**：`P2-10（总序号 30）` — [P2] camera/actuator: MI-CAM-PARKLENS 为简化实现，电源状态判定语义与原厂相反且 PWR_UP 中止路径缺 `is_parklens_power_down` 判断

- **原厂行为（IDA 证据）**：
  - `camera.ko :: is_parklens_power_down@0x112b20`：`state==0` 返回 0；`state==2`（线程在跑）返回 1；`state==1` 返回 `step_result > 2`（`step_result==2` 代表“停止但不下电”，`>2` 才代表已下电）。
  - `parklens_thread_func@0x11427c`：持有 wakelock（`pm_stay_awake`），按 `i2c_settings_list` 链表逐节点调 `cam_actuator_i2c_modes_util`（带寄存器级 delay 的多步驻停）；正常完成时 `step_result=3` 并调 `cam_actuator_power_down`；收到 stop opcode 3 时 `step_result=2` 且**直接跳到收尾、不调 power_down**；释放 wakelock 并自退出。
  - `parklens_thread_stop@0x11286c`：`state==2 && step_result==0` 时仅写 `stop_opcode`（非 2/3 归一为 2）、`wake_up` 并 `wait_single_event(stop_event)`，不调用 `kthread_stop`；`step_result!=0`（线程已跑完但 state 仍为 2）直接等待已完成事件并置 `state=1, thread=NULL`。
  - `parklens_thread_trigger@0x112fbc`：启动线程后先等 `start_event`，若 `step_result<1` 则保持 `state=2` 后台运行，否则等 `stop_event` 并复位 `state=1`。
  - `cam_actuator_i2c_pkt_parse@0x111788`（PWR_UP/PWR_DOWN 分支，伪代码 210–255 行）：只要 `parklens_state != 0` 就调 `parklens_thread_stop(dev, 3)`，保存 `v23 = is_parklens_power_down(dev)`，然后 `deinit_parklens_info`；后续在 `cam_act_state == ACQUIRE(1)` 时**仅当 `v23 != 0`（parklens 确实已把 VAF 下电）才执行内联的 `cam_actuator_power_up`**，`v23 == 0`（线程被 opcode 3 中止、VAF 仍上电）直接设 `cam_act_state = CONFIG(2)` 跳过重复上电。
  - HAL 确实包含此路径：`camera.qcom.so` 有 `XiaoMiParkLens`、`xiaomiActuatorParklens`、`Actuator[%d] use qcom parklens` 字符串；`com.qti.actuator.liuqin_qtech_s5kjn1_gt9764_wide_i_actuator.so` 有 `GetParkLens` / `S5KJN1 Step:...`。opcode 枚举值两边均为 4（`cam_actuator_packet_opcodes` 第 5 项）。
- **我们 7.3 现状**：`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_actuator/cam_actuator_core.c:286` 注释自承 “minimal compile-able core”：
  - `is_parklens_power_down`（`:324-335`）在 `state==1` 时返回 `step_result == 2`（与原厂 `step_result > 2` 相反），配套 `parklens_thread_func`（`:364`）成功下电后写 `step_result=2`（原厂写 3）；
  - `parklens_thread_func`（`:337-380`）无 wakelock，不逐步遍历 settings list，收到 `stop_opcode` 立即 break，若 `kthread_stop` 中断时 `step_result` 仍为 0；
  - `parklens_thread_stop`（`:411-440`）调用 `kthread_stop` 强停内核线程；`parklens_thread_trigger`（`:382-409`）不等 `start_event` 直接置 `state=2` 返回；
  - `cam_actuator_i2c_pkt_parse` PWR_UP/DOWN（`:733-736`）丢弃了 `is_parklens_power_down` 返回值，且仅在 `state==2` 停线程、`state==1` deinit；随后 INIT 末尾（`:774-782`）只要 `cam_act_state == ACQUIRE` 就**无条件** `cam_actuator_power_up`（含 `cam_sensor_core_power_up` + `camera_io_init`），未区分 VAF 是否已被 parklens 下电/是否处于被中止但仍上电状态。
- **影响评估**：当前 50MP/20MP 预览与拍照已验证正常；差异主要在特定“使用 qcom 内核 parklens（非 Xiaomi 用户态 `GetParkLens`）”模式的镜头驻停/下次开镜 VAF 电源时序：可能出现 VAF 已上电情况下重复 `power_up`/`camera_io_init`，或驻停中途被 `kthread_stop` 强停且无唤醒锁导致系统休眠打断镜头归位。属特定场景硬件电源时序风险，未见 dmesg 实际 parklens 报错。
- **建议修法**：按原厂语义对齐（最小改动）：① 统一 `step_result` 编码为原厂值（正常下电完成=3，opcode 3 中止不下电=2，I2C 失败=5/6 等），`is_parklens_power_down` 改回 `state==2 || (state==1 && step_result > 2)`；② `parklens_thread_func` 加 wakelock 并在收到 opcode 2 或正常跑完 settings 时才调 `cam_actuator_power_down`，opcode 3 直接收尾不调 `power_down`；③ PWR_UP/DOWN 分支改用 `parklens_thread_stop(a_ctrl, 3)` + 保存 `is_parklens_power_down` 返回值，在 INIT 末尾 `cam_act_state == ACQUIRE` 时按该返回值决定是否 `cam_actuator_power_up`；④ 用事件等待替代 `kthread_stop`（线程自行退出）。

---

### 31. [P2] camera/ICP: `cam_icp_mgr_handle_frame_process` 成功路径把未初始化的栈上 `buf_data.evt_param` 传给 fence 回调（原厂清零为 0），非中止失败路径额外执行时钟 dump

- **编号 & 标题**：`P2-11（总序号 31）` — [P2] camera/ICP: `cam_icp_mgr_handle_frame_process` 成功路径把未初始化的栈上 `buf_data.evt_param` 传给 fence 回调（原厂清零为 0），非中止失败路径额外执行时钟 dump

- **原厂行为（IDA 证据）**：`camera.ko :: cam_icp_mgr_handle_frame_process@0xf58d0` 入口反汇编 `0xf5904`–`0xf5918` 通过 `stp xzr, xzr, [sp,#40/56/72/88/104]` 和 `str xzr, [sp,#32]` 将 88 字节回调数据结构体全部清零（`request_id` 位于 `sp+104`、偏移 72，`evt_param` 位于 `sp+112`、偏移 80）。当 `flag == ICP_FRAME_PROCESS_FAILURE(1)` 时执行 `mov w8, #0x67; str w8, [sp, #112]`（`0xf5ae8`–`0xf5aec`），即 `evt_param = 103`（已核算等于 `CAM_SYNC_ICP_EVENT_FRAME_PROCESS_FAILURE`：`COMMON_END=50`→`ISP_START=51`→`ISP_END=101`→`ICP_START=102`→`+1=103`）；`err_type == CAMERAICP_EABORTED(10)`（case 10）打印 `CAM_WARN` 并传 `n2 = 2`（`CAM_CTX_EVT_ID_CANCEL`），其余所有 `err_type` 打印 `CAM_ERR` 并传 `n2 = 1`（`CAM_CTX_EVT_ID_ERROR`），均不调用 `dump_clk`；`flag != 1`（成功）时 `0xf5b2c: mov w20, wzr`（`event_id=0` = `CAM_CTX_EVT_ID_SUCCESS`），`evt_param` 保持 0。回调 `ctx->cb(ctx_priv, event_id, &data)` 后清 `request_id[idx]=0`、`in_resource[idx]>0` 时 `cam_sync_destroy` 并清 0、清 bitmap 与 `fw_process_flag[idx]`。
- **我们 7.3 现状**：`src/ack-7.3/techpack/camera/drivers/cam_icp/icp_hw/icp_hw_mgr/cam_icp_hw_mgr.c:2146` 声明 `struct cam_hw_done_event_data buf_data;`（未初始化、未 memset）；`:2191` 仅在失败分支赋值 `buf_data.evt_param = CAM_SYNC_ICP_EVENT_FRAME_PROCESS_FAILURE`，成功分支（`:2210-2212` `event_id = CAM_CTX_EVT_ID_SUCCESS`）不赋值 `evt_param` 便在 `:2215` 调用 `ctx_data->ctxt_event_cb(..., event_id, &buf_data)`。此外非 `CAMERAICP_EABORTED` 失败分支在 `:2208` 多调了 `cam_icp_mgr_dump_clk(ctx_data)`（内部仅调用 `cam_soc_util_dump_clk` 打印时钟，无硬件状态副作用）。
- **影响评估**：已完整追踪消费链：ICP `ctxt_event_cb` → `cam_icp_context.c:244` `cam_context_buf_done_from_hw` → `cam_context_utils.c:243` `cam_sync_signal(sync_id, result, done->evt_param)` → `cam_sync.c:253` `cam_sync_util_dispatch_signaled_cb` → `cam_sync_util.c:425` 在 `sync_dev->version == CAM_SYNC_V4L_EVENT_V2` 时把该值写入 V4L2 事件头 `ev_header->evt_param[CAM_SYNC_EVENT_REASON_CODE_INDEX]`（索引 0）。当前 HyperOS 相机 HAL（`camera.qcom.so` strings 确认链接 `libsynx.so` 并使用 `synx_create/bind/signal` 接口）走的是 synx 路径（synx 回调注册在 `register_callback`，`dispatch_signaled_cb` 内核回调只带 `status` 不带 `event_cause`），主链路不读该字段；但任何订阅 `cam_sync` V4L2 V2 事件/用户 payload 的消费者（或 GSI/其他用户态）会在每次 IPE/BPS 成功出帧时收到非 0 的随机原因码，同时造成内核栈内容泄露到 V4L2 event。属真实代码缺陷但主用 synx 路径下影响有限，定级 P2。
- **建议修法**：`cam_icp_hw_mgr.c:2146` 改为 `struct cam_hw_done_event_data buf_data = {0};`，确保成功分支 `evt_param=0`；并删除 `:2208` 的 `rc = cam_icp_mgr_dump_clk(ctx_data);`（或移到纯 debug 条件内），与原厂一致。

---

### 32. [P2] EVA/CVP: `cvp_dsp_send_hfi_queue` 在 `EUNSUPPORTED` 与发送返回非零时多余调用 `cvp_hyp_assign_from_dsp()`

- **编号 & 标题**：`P2-12（总序号 32）` — [P2] EVA/CVP: `cvp_dsp_send_hfi_queue` 在 `EUNSUPPORTED` 与发送返回非零时多余调用 `cvp_hyp_assign_from_dsp()`

- **原厂行为（IDA 证据）**：`msm-eva.ko :: cvp_dsp_send_hfi_queue@0x3b4b0`（`decomp/F03-eva-helpers.c:1588` 起）在 `me->state` 为 `DSP_PROBED(2)` 或 `DSP_INACTIVE(5)` 时调用 `hyp_assign_phys(v12, v13, &hlosVM, 1, &dspVM, &dspVMperm, 2)` 并记录缓存 `qword_4280/dword_4288/byte_4278`（即内联的 `cvp_hyp_assign_to_dsp`），随后调用 `cvp_dsp_send_cmd_hfi_queue`：
  - `rc != 0`（伪代码 `v31 = cvp_dsp_send_cmd_hfi_queue(v12, v13, &v45); if (v31) { ... goto LABEL_66; }`）：仅打印 `"warn"` 日志后跳到 `LABEL_66`（`mutex_unlock(&gfa_cv)`、`mutex_unlock(v9 + 80)` 返回），**不调用 `hyp_assign_phys` 收回，也不修改 `me->state`**。
  - `rsp.ret == 5`（`HIDWORD(v45) == 5`，即 `CPU2DSP_EUNSUPPORTED`）：`else if (HIDWORD(v45) == 5) { ... goto LABEL_66; }`，同样仅打警告日志后解锁返回，**不收回授权、不改 `me->state`**。
  - 仅当 `rsp.ret` 为 `2` 或 `3`（`(unsigned int)(HIDWORD(v45) - 2) < 2`，即 `CPU2DSP_EFATAL=2` / `CPU2DSP_EUNAVAILABLE=3`）时才将 `me->state = 0`（`DSP_INVALID`）并执行内联 `hyp_assign_phys(qword_4280, dword_4288, &dspVM, 2, &hlosVM, &hlosVMperm, 1)`（`cvp_hyp_assign_from_dsp`），成功后将 `byte_4278` 清零。`rsp.ret == 4`（`CPU2DSP_EINVALSTATE`）走 `cvp_reinit_dsp`。
- **我们 7.3 现状**：`src/ack-7.3/techpack/eva/msm/eva/msm_cvp_dsp.c:1258-1271`
  - `:1259-1263`：`cvp_dsp_send_cmd_hfi_queue` 返回 `rc != 0` 时，在 `goto exit` 前多调了 `cvp_hyp_assign_from_dsp();`（`:1262`）。
  - `:1266-1270`：`rsp.ret == CPU2DSP_EUNSUPPORTED`（`=5`，定义见 `msm_cvp_dsp.h:51`）时，在 `goto exit` 前多调了 `cvp_hyp_assign_from_dsp();`（`:1269`）。
  - 这两处退出时 `me->state` 均未改（仍为入口的 `DSP_PROBED` 或 `DSP_INACTIVE`）。而 `:1273-1278` 对 `CPU2DSP_EFATAL/EUNAVAILABLE` 的处理（置 `DSP_INVALID` 再 `cvp_hyp_assign_from_dsp`）与原厂一致；`cvp_hyp_assign_to_dsp/from_dsp` 本身（`msm_cvp_dsp.c:174-212`，内部走 `cvp_hyp_assign_phys` → `qcom_scm_assign_mem` + `me->hyp_assigned` 缓存）也与原厂内联逻辑等价。
- **影响评估**：这两条路径属于异常/边角路径。当前真机日志 `tmpdev/after-ida-all-dmesg.txt:2014-2015` 显示 `cvp_dsp_send_hfi_queue` 已实际执行 `Done init of HFI queue headers` 并进入 `cvp_dsp_send_cmd_hfi_queue`（仅有非致命的 `Incorrect DDR type value -2, use default 9` 警告，随后成功进入 `DSP_READY(3)`，后续调用在 `:1242` 被状态检查提前拦下），因此**当前已验证的 EVA 主路径未触发该差异**。特定场景（CDSP 返回 `EUNSUPPORTED`，或 rpmsg/HFI 发送出现临时失败 `rc != 0`）下，我们的驱动会在 `me->state` 仍为 `DSP_PROBED/DSP_INACTIVE` 时把 HFI queue 物理页从 `{HLOS, CDSP_Q6}` 收回到仅 `{HLOS}`；若 CDSP 侧已部分持有该队列配置，继续访问这些页会触发 CDSP SMMU/XPU fault，下次重入再 `cvp_hyp_assign_to_dsp` 重授权也会造成与固件状态不一致的抖动。定级 P2（非主路径故障，但属于明确偏离原厂回滚对称性的多余操作）。
- **建议修法**：删除 `src/ack-7.3/techpack/eva/msm/eva/msm_cvp_dsp.c` 中第 `:1262` 行和第 `:1269` 行的两处 `cvp_hyp_assign_from_dsp();`，保留对应 `dprintk(CVP_WARN, ...)` 与 `goto exit;`，使这两条非致命路径与 `msm-eva.ko :: cvp_dsp_send_hfi_queue@0x3b4b0` 完全一致（仅在 `EFATAL/EUNAVAILABLE` 时置 `DSP_INVALID` 并 `from_dsp`，在 `EINVALSTATE` 时走 `cvp_reinit_dsp`）。

---

### 33. [P2] `machine_dlkm` / `mbhc_dlkm`（跨模块参数表）: `wcd_mbhc_cfg.key_code` 耳机按键 keycode 与原厂不一致，Route A 下会命中同一套原厂 keylayout

- **编号 & 标题**：`P2-13（总序号 33）` — [P2] `machine_dlkm` / `mbhc_dlkm`（跨模块参数表）: `wcd_mbhc_cfg.key_code` 耳机按键 keycode 与原厂不一致，Route A 下会命中同一套原厂 keylayout

- **原厂行为（IDA 证据）**：
  - `machine_dlkm.ko` `.data` 中局部符号 `wcd_mbhc_cfg`（`readelf -sW`：`Ndx=4 (.data), Value=0x508, Size=112`）实测字节（`objdump -s -j .data --start-address=0x508 --stop-address=0x578`）：
    - 偏移 32 `hs_ext_micbias` = 1，偏移 36 起 `key_code[0..7]` = `{0xe2 (226, KEY_MEDIA), 0x101 (257, BTN_1), 0x102 (258, BTN_2), 0, 0, 0, 0, 0}`；偏移 68 `linein_th` = `0x1388` (5000)，偏移 76 `mbhc_micbias` = 2。
  - `mbhc_dlkm.ko :: wcd_mbhc_start@0x4f18` 内联的 `wcd_mbhc_set_keycode`（`decomp/F04-mbhc-consumer-init-start.c:555-585`）遍历 8 项，非零项调用 `snd_jack_set_key(jack, dword_248C[i], key_code[i])` 并 `input_set_capability(input, EV_KEY, key_code[i])`。掩码表 6 个值为 `{0x4000, 0x2000, 0x1000, 0x800, 0x400, 0x200}`（`SND_JACK_BTN_0..5`）。即原厂向输入子系统与 ALSA jack 注册的 evdev 键码为 **226、257、258 共 3 个键**。
  - 原厂声卡 `model` / `qcom,model` 均为 `"waipio-mtp-snd-card"`（`stock-runtime.dts:23731`）。AOSP `Generic.kl`（`<lineage24-tree>/frameworks/base/data/keyboards/Generic.kl`）实测映射为：`key 226 HEADSETHOOK`、`key 257 BUTTON_2`、`key 258 BUTTON_3`、`key 582 VOICE_ASSIST`、`key 115 VOLUME_UP`、`key 114 VOLUME_DOWN`（HyperOS `/vendor/usr/keylayout/` 若有针对 `waipio-mtp-snd-card Button Jack` 的专用 `.kl`，也是按原厂 226/257/258 编写的）。

- **我们 7.3 现状**：
  - `src/ack-7.3/techpack/audio/asoc/waipio.c:121-128`：`key_code[0..3]` 设为 `{KEY_MEDIA(226), KEY_VOICECOMMAND(582/0x246), KEY_VOLUMEUP(115), KEY_VOLUMEDOWN(114)}`，其余为 0。即注册了 **4 个不同的 evdev 键码**（`582, 115, 114` 替代了原厂的 `257, 258`）。
  - 我方 `wcd-mbhc-v2.c:1845-1847` `wcd_mbhc_start` 同样调用 `wcd_mbhc_set_keycode(mbhc)` 把上述 keycode 注册到 `Button Jack` 输入设备；`sm8475-liuqin-audio-vendor.dtsi:768-769` 声卡 `model` 也是 `"waipio-mtp-snd-card"`，我方真机 `Button Jack` 输入设备已生成（`after-p1-01-dmesg.txt:1928`）。

- **影响评估**：
  - 影响 Type-C / 模拟耳机线控按键的用户态动作映射（播放/暂停、切歌、语音助手或音量键对应关系）。由于 Route A 保留 HyperOS `/vendor`/`/odm` 原样不动，keylayout 文件是按原厂 `{226, 257, 258}` 配套的；我方发出的 `257/258` 变成 `582/115/114`，在未命中专用 `.kl` 时走 `Generic.kl` 会分别变成 `VOICE_ASSIST`/`VOLUME_UP`/`VOLUME_DOWN` 而非原厂的 `BUTTON_2`/`BUTTON_3`（或 HyperOS 自定义映射）。
  - 不导致崩溃或编译/ABI 崩溃（两边模块同源编译，结构大小一致），属外设行为参数偏差，定 P2。尚未实机按耳机线控键验证，属“代码与二进制表确认的差异 + 特定按键动作可能不符”。

- **建议修法**：
  - 将 `src/ack-7.3/techpack/audio/asoc/waipio.c:121-124` 改为与原厂完全一致的 3 个键：`KEY_MEDIA`、`BTN_1`、`BTN_2`（即 `226, 257, 258`），`key_code[3..7] = 0`。
  - 若后续实测某键行为与 HyperOS 原厂不同，再在 vendor keylayout（只读查看，不改 vendor 分区）里核对 `waipio-mtp-snd-card` 的 `.kl` 映射，但默认应先与原厂表严格对齐。

---

### 34. [P2] `fsa4480-i2c`（对标我方 `fsa4480.ko` 与调用方 `dp_aux.c`/`pmic_glink_altmode`）: mainline typec_switch/mux 与 vendor 切换接口双路径并存，切换时序、音频寄存器值和拔出通知顺序与原厂冲突

- **编号 & 标题**：`P2-14（总序号 34）` — [P2] `fsa4480-i2c`（对标我方 `fsa4480.ko` 与调用方 `dp_aux.c`/`pmic_glink_altmode`）: mainline typec_switch/mux 与 vendor 切换接口双路径并存，切换时序、音频寄存器值和拔出通知顺序与原厂冲突

- **原厂行为（IDA 证据）**：
  - `fsa4480-i2c.ko :: fsa4480_probe@0x1638`（`decomp/F04-fsa4480-i2c-all.c`）：只写 safe 模式、注册 `fsa->notifier`（偏移 96）、UCSI glink notifier 和 `register_kobj_under_mmsysfs(2048, ...)`；**不注册 `typec_switch`/`typec_mux`**。stock DT `fsa4480@42`（`stock-runtime.dts:12942-12945`）`compatible = "qcom,fsa4480-i2c"`，**无 `mode-switch` / `orientation-switch`**。原厂所有 SBU/AUX/模拟音频切换都通过 3 个 vendor 导出接口：
    - `fsa4480_usbc_update_settings@0x13c4`：写 `SWITCH_ENABLE(0x04) = 0x80` → 写 `SWITCH_SELECT(0x05)` → `usleep_range(50, 55)` → 写 `SWITCH_ENABLE = 目标值`（50us 安全切换间隔）。
    - `fsa4480_switch_event@0x14e8`：`MIC_GND_SWAP` 翻转 `0x0`/`0x7`（mask `0x9F`）；CC1 写 `0x18/0xF8`、CC2 写 `0x78/0xF8`；DP 断开写 `0x18/0x98`。
    - `fsa4480_usbc_analog_setup_switches@0x127c`（`decomp/F04-fsa4480-i2c-all.c:59-90`）：**全程持锁 `mutex_lock(a1 + 168)` 到 `mutex_unlock` 包住寄存器写入与 notifier 广播**：
      - `mode == 1`（音频插入）：先 `fsa4480_usbc_update_settings(0, 159 /*0x9F*/)`，再 `blocking_notifier_call_chain(notifier, 1, NULL)`；
      - `mode == 0`（拔出/非音频）：**先 `blocking_notifier_call_chain(notifier, 0, NULL)` 通知消费者做插拔清理，然后才 `fsa4480_usbc_update_settings(24 /*0x18*/, 152 /*0x98*/)` 断开模拟开关**。
    - `fsa4480_usbc_event_changed@0x18b4`：UCSI 状态回调里 acc 类型与上次 `atomic` 值不同才 `queue_work` 触发上述 work。
  - `machine_dlkm.ko :: msm_usbc_swap_gnd_mic@0xe344` 调 `fsa4480_switch_event`；`dp_aux` 侧在 stock 中通过 `fsa4480_switch_event` 切 DP SBU（不走 mainline mux 框架）。

- **我们 7.3 现状**：
  - 我方 `src/ack-7.3/drivers/usb/typec/mux/fsa4480.c` 同时提供 vendor API 和 mainline typec_switch/mux，DTS `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:942-954` 带 `mode-switch; orientation-switch` 且 `:291-293` `pmic_glink_sbu` 端点 `remote-endpoint` 指向 `<&fsa4480_sbu_mux>`。因此 `pmic_glink_altmode.c:196,355` 会在 altmode/orientation 事件中调用 `typec_mux_set`/`typec_switch_set` 进入 `fsa4480_mux_set`/`fsa4480_switch_set`（`:364-404`）→ `fsa4480_set`（`:93-161`）；与此同时 vendor 路径 `fsa4480_switch_event`（`:201-250`，被 `dp_aux.c` 和 `waipio.c` 调用）与 UCSI analog work（`:252-299`）也在写同一批寄存器。具体偏差：
    1. **mainline `fsa4480_set` 缺少 `0x80` 安全断切序列**：`fsa4480.c:145-146` 直接连续 `regmap_write(SWITCH_SELECT)`、`regmap_write(SWITCH_ENABLE)`，只有 `:136-143` 在 `cur_enable & FSA4480_ENABLE_SBU (0x60)` 非零时才先关 SBU 并 `usleep_range(35,1000)`。在普通 USB 或音频模式（`cur_enable` 为 `0x98`/`0x9F`，`0x98 & 0x60 == 0`）切往其它模式时不经过 `0x80` 高阻态和 50us 延时，违反芯片硬件要求（`fsa4480_usbc_update_settings` 的注释 `:183` 自己也写明 `/* FSA4480 chip hardware requirement */`）。
    2. **mainline `TYPEC_MODE_AUDIO` 分支寄存器值与原厂不一致且退出不清自动检测**：`fsa4480.c:130-132` 写 `enable = 0x80 | 0x18 | 0x01 = 0x99`（缺 MIC `0x02`、SENSE `0x04` 位）、`sel = 0`，并在 `:149-151` 额外写 `FUNCTION_ENABLE(0x12) = BIT(0)`（`AUTO_JACK_DETECT`）。原厂模拟音频模式写的是 `SWITCH_SELECT=0x00, SWITCH_ENABLE=0x9F`（`0x9F = 0x80|0x18|0x04|0x02|0x01`）且不触发 mainline 这段 `AUTO_JACK_DETECT` 配置；退出音频时 `fsa4480_set` 其它分支也不会清除 `FUNCTION_ENABLE` 的 `AUTO_JACK_DETECT` 位。
    3. **analog 通知顺序与锁边界不符 + 改写共享 `fsa->mode` 干扰去重判断**：`fsa4480.c:252-270` `fsa4480_usbc_analog_setup_switches` 在 `mutex_unlock(&fsa->lock)` **之后**才 `blocking_notifier_call_chain`（`:267-268`），拔出（`mode=0`）时变成“先写 `0x18/0x98` 断开模拟开关，再通知 mbhc 清理插拔状态”（与原厂 `:84-86` 顺序相反）；同时该函数直接改写 `fsa->mode = TYPEC_MODE_AUDIO / TYPEC_STATE_SAFE` 并把 `fsa->svid = 0`（`:260-265`），而 `fsa4480_mux_set`（`:390-398`）用 `if (fsa->mode != state->mode)` 做幂等去重——analog 流程把 `fsa->mode` 改掉后，若 altmode 框架下发的 `state->mode` 恰好等于当前值（或 orientation 改变而 mode 未变时 `fsa4480_switch_set` 里 `:372` 已更新 `orientation` 但 `fsa4480_set` 用的是刚被 analog 改过的 `fsa->mode`），会导致跳过重配或返回 `-EOPNOTSUPP`（`:128,134`）。
  - 做得好的部分（不误报）：vendor 侧 `fsa4480_usbc_update_settings`（`:171-187`）本身完整保留了 `0x80 → sel → 50us → enable` 时序并同步更新 `fsa->cur_enable`（`:186`）；`fsa4480_switch_event` 的事件值/掩码（`:219-241`）和 `fsa4480_usbc_event_changed` 的 acc 过滤/去重/投递（`:289-298`）与原厂 `0x14e8`/`0x18b4` 一致；`fsa4480_reg_notifier` 首次注册即同步当前 AUDIO 状态（`:321-322`）也有实现；`t6_live_dmesg.txt:1086` 实测 `fsa4480.ko` 加载 OK。

- **影响评估**：
  - 特定并发/交叉场景触发：① USB-C 模拟耳机插入或拔出期间发生 SBU 方向翻转或 DP Alt Mode 进入/退出（例如插着模拟转接头/扩展坞交替插拔）；② `dp_aux.c` 的 vendor `fsa4480_switch_event` 与 `pmic_glink_altmode` 的 mainline `typec_mux_set`/`typec_switch_set` 对同一 DP 插拔事件先后下发配置，后者的 `fsa4480_set` 用不带 50us 高阻保护的方式覆盖前者的寄存器结果。
  - 可能表现为模拟耳机无声/串音/爆音、DP AUX 偶发握手失败或拔出模拟耳机后插孔状态残留。不影响正常单次 USB-C 音频插入的寄存器写入本身（analog 路径用的是正确的 `0x00/0x9F`），故定 P2。

- **建议修法**：
  - 统一底层写序列：让 `fsa4480_set` 在写 `SWITCH_SELECT`/`SWITCH_ENABLE` 时改走 `fsa4480_usbc_update_settings(fsa, sel, enable)`（复用 `0x80 → sel → 50us → enable` 时序），不要直接裸写 `:145-146`；或在改道前先无条件写 `0x80` 并延时 50us。
  - 对齐 mainline `TYPEC_MODE_AUDIO` 分支（或禁止 mainline mux 接管模拟音频模式）：模拟音频态必须写 `sel=0x00, enable=0x9F`；在离开模拟音频态进入 USB/DP/SAFE 时把 `FUNCTION_ENABLE` 的 `AUTO_JACK_DETECT` 清 0（恢复音频前按需再置位），防止自动检测状态机与手工切换互踩。
  - 对齐 analog 通知顺序：`fsa4480_usbc_analog_setup_switches` 在持锁/统一状态更新函数内执行——`mode==1` 先写 `0x00/0x9F` 再广播 `mode=1`；`mode==0` 先广播 `mode=0` 再写 `0x18/0x98`（为防 notifier 回调重入 `fsa->lock`，可先写完成/或记录 pending 顺序后用单 work 串行化，避免在持 `fsa->lock` 时回调里又调 `fsa4480_switch_event` 造成自死锁——推荐在 work 内用显式阶段顺序串行执行而不长时间持锁跨回调，同时确保 mode=0 的消费者回调先于硬件断开完成）。
  - 隔离状态字段：analog 流程只更新独立的 `fsa->usbc_mode` 与模拟硬件状态，不要改写 mainline 使用的 `fsa->mode`/`fsa->svid`（改用独立标志位如 `audio_mode_active`）；在 `fsa4480_set` 遇到 `audio_mode_active` 或当前硬件已是模拟音频态时拒绝/延后非音频 mux 覆盖。保留现有 `typec_mux`/`typec_switch` 注册以维持 `pmic_glink_altmode` 的 DP Alt Mode 能力。

---

### 35. [P2] `q6_notifier_dlkm`（`audio_notifier.c`）: PDR 未初始化（`UNINIT_SERVICE`）时客户端注册返回 `-EINVAL` 被永久丢弃，与原厂“留表待 PDR 就绪补注册”机制冲突；`rproc` 句柄延迟重试也有覆盖盲区

- **编号 & 标题**：`P2-15（总序号 35）` — [P2] `q6_notifier_dlkm`（`audio_notifier.c`）: PDR 未初始化（`UNINIT_SERVICE`）时客户端注册返回 `-EINVAL` 被永久丢弃，与原厂“留表待 PDR 就绪补注册”机制冲突；`rproc` 句柄延迟重试也有覆盖盲区

- **原厂行为（IDA 证据）**：
  - `q6_notifier_dlkm.ko :: audio_notifier_reg_client@0x25b0`（`decomp/F04-q6_notifier_dlkm-all.c:186-303`）：
    - `result = 0` 初始化后遍历服务（domain 0 从 `service=1` PDR 降到 `service=0` SSR，domain 1 为 0）：`v9 = service_data[...].state`，`if (v9 == -1) return result;`（`UNINIT_SERVICE = -1`）。即当目标服务 PDR 尚未初始化时**直接返回 0（成功）**，`client->service` 保持 `NO_SERVICE (-2)`，客户端 `client_data` 留在全局 `client_list` 上，等待后续 `audio_notifier_reg_all_clients()` 补注册（伪代码 :188 之后的 `client_list` 循环调用 `audio_notifier_reg_client`，见 `:158`、`:474`）。
    - 已初始化且 `state >= 0` 且 `client->service == -2` 时才进入 `LABEL_20` 注册到 `srcu_notifier_chain_register`、设 `client->service = v5` 并立即回调一次客户端 `nb->notifier_call`（PDR 分支）。若注册服务失败返回 `4294967274`（`-22 = -EINVAL`）。
  - `q6_notifier_dlkm.ko :: audio_notify_probe@0x2ba0`（`:419-500`）：
    - 读 `qcom,rproc-handle` 并 `rproc_get_by_phandle`，**在 `mutex_init(&notifier_mutex)` 和 `srcu_init_notifier_head` 之前先确保 `rproc` 句柄非空**；若 `rproc_get_by_phandle` 返回 NULL，打印 `"remotproc handle NULL"` 后直接 `return 4294966779`（即 `-517 = -EPROBE_DEFER`，由内核驱动核心稍后重试整个 probe）。成功路径里完成 mutex/srcu 初始化、PDR 状态设置并调用 `audio_notifier_reg_all_clients()` 补注册所有暂存客户端后返回 0。

- **我们 7.3 现状**：
  - `src/ack-7.3/techpack/audio/dsp/audio_notifier.c:339-344`：遇到 `service_data[service][domain].state == UNINIT_SERVICE` 时打印 `"failed in client registration to PDR"`，`ret = -EINVAL; goto done;`。
  - 连锁后果在 `audio_notifier_register`（`:578-616`）：
    - `:603-611` 收到 `-EINVAL`（非 `-EPROBE_DEFER`）走失败分支 `kfree(client_data)` 并返回 `-EINVAL`——**该客户端被永久丢弃，不在 `client_list` 中**，后续 `audio_notifier_reg_all_clients()`（`:422-437`）即使被调用也找不到它。
    - `:580-588` 去重分支：若同名同 domain 客户端已在列表但 `service == NO_SERVICE`，返回 `-EPROBE_DEFER` 且**不再触发任何重试**（只 `mutex_unlock` 后返回）。而 `rproc_retry_work`（`:679-705`）只在拿到 `rproc` 句柄那一刻调一次 `audio_notifier_reg_all_clients()`；若此时 PDR 仍是 `UNINIT_SERVICE`（上述 `:342` 返回 `-EINVAL`）或注册后仍为 `NO_SERVICE`，之后没有任何周期重试或 PDR 就绪后补调 `reg_all_clients` 的路径（`audio_notifier_pdr_adsp_cb` `:505-508` 只调 `audio_notifier_service_cb` 做 `srcu_notifier_call_chain`，不补注册 `NO_SERVICE` 客户端；`audio_notifier_late_init` `:648-650` 也只在 `!is_service_enabled(PDR)` 时调一次）。
    - `audio_notify_probe`（`:707-750`）在 `rproc_get_by_phandle` 为 NULL 时（`:735-740`）只 `schedule_delayed_work(..., 200ms)` 并**继续返回 0**，随后 `:743` 才 `audio_notifier_subsys_init()`（其内部 `:627` 才 `mutex_init(&notifier_mutex)`）。在 `:731` `adsp_private = pdev` 赋值之后到 `:743` `mutex_init` 之前，外部模块若调 `audio_notifier_register`（`:578` `mutex_lock(&notifier_mutex)`）会锁到尚未显式初始化的静态 mutex（开启 `CONFIG_DEBUG_MUTEXES` 时可能触发调试告警；200ms 后 `rproc_retry_work` 也依赖该 mutex）。
  - 真机证据（真实发生过的现象）：
    - `tmpdev/t6_live_dmesg.txt:2437-2439`：启动时 `gpr_probe: audio_notifier not present...`、`audio_notifier_reg_client: failed in client registration to PDR`、`audio_notifier_register: ... client gpr_adsp failed ret = -22`——正是本路径 `-EINVAL` 返回给 `gpr_adsp` 的实证（GPR 随后退回 subsys_notif/SSR fallback）。
    - 正常桌面启动若 PDR 先就绪则不复现：`tmpdev/after-p1-01-dmesg.txt` 中 `PDR_ADSP` service UP / opcode `0x1` 正常出现，客户端在 PDR `state` 有效后注册成功。

- **影响评估**：
  - 属于启动顺序/PDR 服务发现时序竞争导致的容错差异，不是正常桌面启动必现。当 `q6_notifier` 在 PDR 驱动初始化前 ready、而 GPR/SPF/音频 DSP 客户端较早 probe 时，原厂会把这些客户端暂存在 `client_list` 里并在 PDR 初始化/重 probe 完成后自动补注册；我方会把它们直接以 `-EINVAL` 拒绝并释放（如 `gpr_adsp`），使其永久退化为只收 SSR 通知、收不到 PDR `SERVICE_UP/DOWN` 通知。
  - 对 HyperOS 3：ADSP PDR 状态与 SSR 状态在异常恢复时可能不同步，GPR 域的 `audio_prm` / ADSP 路由恢复在 PDR-only 场景下可靠性下降；`gpr_adsp` 客户端名字也可能在后续 `audio_notifier_deregister("gpr_adsp")` 时找不到（`deregister` 对未找到项返回 0，见 `:539-554`，不崩溃但漏注销其它同名项语义不变）。因此定 P2（正常桌面启动不受影响，异常启动顺序下音频子系统服务状态通知能力降级）。

- **建议修法**：
  - `audio_notifier.c:339-344` 对齐原厂：遇到 `UNINIT_SERVICE` 时不 `kfree` 丢弃，而是把 `ret` 设为 `-EPROBE_DEFER`（或返回 `0` 并保留 `client->service = NO_SERVICE` 在 `client_list` 上，推荐返回 `-EPROBE_DEFER` 或 `0` 均可利用现有 `:604` 逻辑保留在列表里——注意返回 `0` 最贴近原厂 ABI，返回 `-EPROBE_DEFER` 则调用方如 gpr 可能自行 defer，需统一选择：为与原厂完全一致，建议此处 `ret = 0; goto done;`，客户端保持 `NO_SERVICE` 留在 `client_list`）。
  - 补齐 PDR 就绪后的补注册触发点：
    - 在 `audio_notifier_init_service(AUDIO_NOTIFIER_PDR_SERVICE)` 成功（PDR 服务句柄注册成功、`state` 不再是 `UNINIT_SERVICE`）的位置，以及 `audio_notifier_pdr_adsp_cb` 收到 `SERVICE_UP`（在 `audio_notifier_service_cb` 更新 `state` 并释放锁之后，避免重入 `notifier_mutex`）时，加锁调用 `audio_notifier_reg_all_clients()` 把 `service == NO_SERVICE` 的暂存客户端补上；
    - `audio_notify_rproc_retry_work`（`:698-705`）在 `audio_notifier_reg_all_clients()` 之后检查是否仍有 `NO_SERVICE` 客户端，若有则继续调度下一次 delayed_work 直到全部注册完成（限制最大重试次数或持续低速重试均可）。
  - 把 `mutex_init(&notifier_mutex)` 移到模块 `init_module`（或用 `static DEFINE_MUTEX(notifier_mutex)` 静态初始化）放在 `probe` 最前面，`srcu_init_notifier_head` 在 `adsp_private` 对外可见之前完成；避免 probe 未初始化锁先暴露的问题。

---

### 36. [P2] `cs35l41_dlkm`（`cs35l41.c`）: 缺少原厂 OTP/errata 失败 5 次 I2C 重试与“第 3 次失败注册 dummy codec 保底声卡”容错，且 `-EPROBE_DEFER` 失败路径泄漏 `ramp_wq`

- **编号 & 标题**：`P2-16（总序号 36）` — [P2] `cs35l41_dlkm`（`cs35l41.c`）: 缺少原厂 OTP/errata 失败 5 次 I2C 重试与“第 3 次失败注册 dummy codec 保底声卡”容错，且 `-EPROBE_DEFER` 失败路径泄漏 `ramp_wq`

- **原厂行为（IDA 证据）**：
  - `cs35l41_dlkm.ko :: cs35l41_probe@0x12bc0`（`decomp/F04-cs35-probe-pdata-pm.c`）：
    - 关键 `regmap_read`/`regmap_write`（如 OTP 启动状态寄存器 `0x1001C` 读取 `:439-505`、中断屏蔽寄存器 `65808`=`0x10110` 写 `0x7FFCFE3F` `:624-656`、后续多处寄存器写 `:3245+`）均内联了**最多 5 次的失败重试循环**，每次失败间隔 `usleep_range(1000, 2000)`（1–2ms），5 次都失败才走错误分支。
    - OTP 超时（约 100 次循环后超时，`"Timeout waiting for OTP_BOOT_DONE"`）、reset GPIO 错误、A0/B0/B2 `regmap_multi_reg_write` errata patch 失败均跳到 `LABEL_5`（`:684-722`）：
      - `++cs35l41_probe_probe_err_count`（全局累计计数器）若 `< 3`：调用 `regulator_bulk_disable` 并返回原始错误码（随后被 `cs35l41_i2c_probe` 转成 `-EPROBE_DEFER`）。
      - 若 `>= 3`：打印 `"Register dummy codec"`，上报 mievent `"PA internal exception"`，`memset(&dummy_codec, 0, 0x160)` 后 `snd_soc_register_component(dev, &dummy_codec, &dummy_dai, 1)`（codec 名 `"cs35l41-pcm"`），**把返回值设为 `0` 返回（并清零计数器）**。
  - `cs35l41_i2c_probe@0x4f700`（`decomp/F04-cs35-i2c-dai.c:1-45`）：`cs35l41_probe` 返回非 0 且不属于放行的 errno（位掩码 `0x80081` 对应 `-ENODEV`(-19)、`-ENOMEM`(-12) 及 0 附近）时转为 `-517 (-EPROBE_DEFER)`。即原厂前两次失败通过 `-EPROBE_DEFER` 重试，第 3 次仍失败就对该 I2C 地址注册 dummy component 并返回 0，让 machine 驱动收齐全部 codec component、声卡照常注册（牺牲坏的那一颗 PA，保住其余 PA 和整机声卡）。

- **我们 7.3 现状**：
  - 无 dummy codec 保底与全局失败计数：OTP 等待超时（`cs35l41.c:3953-3959`）、OTP boot error（`:3965-3970`）、A0/B0/B2 errata patch 写失败（`:4042-4049`、`:4055-4062`、`:4067-4074`）全部 `goto err`（`:4175` `regulator_bulk_disable` 后返回错误），随后 `src/ack-7.3/techpack/audio/asoc/codecs/cs35l41/cs35l41-i2c.c:89-93` 把非 `-ENODEV`/`-ENOMEM` 的错误统一转成 `-EPROBE_DEFER` **无限重试**。
  - 无 5 次单寄存器 I2C 重试：上述 `regmap_read`/`regmap_write`/`regmap_multi_reg_write` 全部裸调 1 次，偶发一次 NACK 就进入失败/`goto err` 流程。
  - 确定的 `ramp_wq` 泄漏（源码标签不对称）：
    - `cs35l41.c:4013-4015` 在 errata patch 之前就执行了 `cs35l41->vol_ctl.ramp_wq = create_singlethread_workqueue("cs35l41_ramp"); INIT_WORK(...)`，`:4032` 执行 `mutex_init(&cs35l41->force_int_lock)`（`vol_mutex` 在 `:3999` 初始化）。
    - `:4048`、`:4061`、`:4073`（errata patch 失败）跳的是 `goto err`（`:4175`），直接 `regulator_bulk_disable` 返回，**绕过了 `:4170-4174` `err_otp:` 标签里的 `destroy_workqueue(cs35l41->vol_ctl.ramp_wq)` 和 `mutex_destroy`**！而内核 I2C 驱动 `probe` 失败时**不会调用 `.remove`**（`cs35l41_i2c_remove` 只在成功 probe 后移除时调用），`devm_` 资源会由内核释放，但 `create_singlethread_workqueue` 创建的 `workqueue_struct` 不是 devm 资源。
    - 因此每次因 errata patch 失败而 `-EPROBE_DEFER` 重试，都会新创建一个名为 `"cs35l41_ramp"` 的 workqueue 并覆盖 `cs35l41->vol_ctl.ramp_wq` 指针，旧 workqueue 永久泄漏（内核 `workqueue` 目录下出现大量同名残留 `cs35l41_ramp`）。
  - 已排除的误报：`cs35l41-i2c.c:90` 的错误码过滤条件与原厂 `cs35l41_i2c_probe` 位掩码放行集合一致（`-ENODEV`/`-ENOMEM` 原样返回，其余转 `-EPROBE_DEFER`）；`:4022-4026` `request_threaded_irq` 失败只打印不退出也与原厂 `cs35l41_probe`（`F04-cs35-probe-pdata-pm.c:615-620`）一致。

- **影响评估**：
  - 正常 4 颗硬件健康时不触发（实测 4 颗全部 probe 成功且固件/校准完成）。在以下特定场景有影响：
    1. 某颗 PA 在开机上电时序下 I2C 偶发 NACK 或 OTP 启动慢：原厂靠 5 次寄存器重试和最多 2 次 probe defer 就恢复，且即使坏 1 颗也会用 dummy codec 保住声卡；我方无单寄存器重试，errata 失败每次重试还泄漏一个 `workqueue`（内存/调度对象泄漏，重试多次后在 `/sys/kernel/debug/workqueue` 或 `/proc` 可见堆积），若某颗持续失败则 **machine 声卡因缺该 codec component 永远 `-EPROBE_DEFER`，导致 4 颗好外放和耳机全部无声**。
    2. `cs35l41.c:4156` 还有一处非阻断性小差异：probe 末尾多调了 `cs35l41_preset_sample_rate(cs35l41, 96000)`（`:3782-3800` 写 `CS35L41_GLOBAL_CLK_CTRL` `0x2C0C` 低 5 位 fs_cfg），原厂 probe 反编译中未见对 `0x2C0C` 的写入（播放 `hw_params` 时会重设采样率，且外放已验证正常），仅作附注，不要求回退。

- **建议修法**：
  - 先修确定的资源泄漏（最小且安全）：将 `cs35l41.c:4048`、`:4061`、`:4073` 三处 `goto err` 改为 `goto err_otp`（该标签 `:4170` 会销毁 `ramp_wq` 和两个 mutex 后落入 `err` 做 `regulator_bulk_disable`）。同时检查 `:3934`、`:3958`、`:3969`、`:3981`、`:3994` 等早于 `ramp_wq` 创建前的 `goto err` 保持走 `err`（不触碰未创建的 `ramp_wq`，而 `ramp_wq` 在创建时可用 `if (cs35l41->vol_ctl.ramp_wq)` 保护——注意 devm_kzalloc 保证未赋值为 NULL，因此统一在 `err` 里加 `if (cs35l41->vol_ctl.ramp_wq) { destroy_workqueue(...); cs35l41->vol_ctl.ramp_wq = NULL; }` 并把 `err_otp` fall through 到 `err` 也是干净做法，二选一确保只销毁一次）。
  - 给 OTP 轮询读取、`IRQ1_MASK1` 写入、errata `regmap_multi_reg_write` 加与原厂一致的 5 次重试（失败后 `usleep_range(1000, 2000)` 再重试）。
  - 对齐原厂坏颗降级容错：在 `cs35l41.c` 加静态 `cs35l41_probe_err_count`（加锁或原子计数）和静态 `dummy_dai`（`playback`+`capture` 占位 dai driver，名字匹配机器表或独立命名——注意 `dummy_codec` 每次注册需确保 `snd_soc_register_component` 的 `dev` 不同所以 component 可多次注册，`memset` 清零全局 struct 在并发重 probe 下需加 mutex 保护），在 `LABEL` 对应的公共 probe 失败点累计 `>= 3` 次时注册 dummy component 并返回 `0`；若不想引入 dummy codec，至少把 OTP/errata 失败的 `-EPROBE_DEFER` 限制为有限次数后返回 `-ENODEV`（`-ENODEV` 不会被 `cs35l41-i2c.c:90` 转成 defer，可中止无限重试，但注意 `-ENODEV` 也会让该 codec 缺失——故优先推荐对齐原厂的 dummy component 方案或重试上限 + dummy）。

---

### 37. [P2] mbhc_dlkm + lpass_cdc_tx_macro_dlkm: 缺失小米拔出带麦耳机时的 TX0 防爆音音量瞬降保护（`lpass_cdc_tx_macro_mute_hs` 导出符号与延迟恢复 work）

- **编号 & 标题**：`P2-17（总序号 37）` — [P2] mbhc_dlkm + lpass_cdc_tx_macro_dlkm: 缺失小米拔出带麦耳机时的 TX0 防爆音音量瞬降保护（`lpass_cdc_tx_macro_mute_hs` 导出符号与延迟恢复 work）

- **原厂行为（IDA 证据）**：
  - `lpass_cdc_tx_macro_dlkm.ko :: lpass_cdc_tx_macro_mute_hs@0xd2dc`（size 212）：若 `g_lpass_cdc_tx_priv` 非空：
    ```c
    v2 = *(tx_priv + 120);                       // tx_priv->component
    v3 = snd_soc_component_read(comp, 1036);     // 1036 = 0x40C = TX0_TX_VOL_CTL
    *(u16 *)(tx_priv + 2698) = v3;               // 保存原音量寄存器值
    snd_soc_component_update_bits(comp, 0x40C, 0xFF, 172); // 0xAC = -84 (S8 最小音量)
    queue_delayed_work_on(32, system_wq, tx_priv + 2560, 300); // 300 jiffies 后恢复
    ```
    且该符号带 `__kstrtab_lpass_cdc_tx_macro_mute_hs`（`EXPORT_SYMBOL` 导出，全 310 模块扫描仅 `mbhc_dlkm.ko` 导入它）。
  - 恢复回调 `lpass_cdc_tx_macro_dlkm.ko :: tx_macro_hs_unmute_dwork@0xe134`（size 116）：`snd_soc_component_update_bits(comp, 0x40C, 0xFF, saved_val)` 恢复原寄存器值。
  - 调用点 `mbhc_dlkm.ko :: wcd_mbhc_report_plug@0x3c08`：在 `insertion == 0`（拔出）分支开头，当旧 `mbhc->hph_status`（偏移 160）`== 3`（即 `SND_JACK_HEADPHONE|SND_JACK_MICROPHONE` = `SND_JACK_HEADSET`）时调用 `lpass_cdc_tx_macro_mute_hs()`，然后再执行 `hph_status &= ~jack_type`。
- **我们 7.3 现状**：
  - 跨模块导出核对：全部 15 个负责模块的 `__kstrtab_*` 导出集合逐一比对，**唯一缺失的导出符号就是 `lpass_cdc_tx_macro_mute_hs`**（我们 `lpass_cdc_tx_macro_dlkm.ko` 无此 `__kstrtab`，`nm -u mbhc_dlkm.ko` 也不导入它）。
  - `src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-tx-macro.c`：无 `lpass_cdc_tx_macro_mute_hs` 与 `tx_macro_hs_unmute_dwork` 实现，无全局 `g_lpass_cdc_tx_priv`（grep 计数 0）。寄存器常量确实存在：`lpass-cdc-registers.h:71` `#define LPASS_CDC_TX0_TX_VOL_CTL (TX_START_OFFSET + 0x040C)`（`TX_START_OFFSET` 为 0），音量 kcontrol `lpass-cdc-tx-macro.c:2620-2622` 为 `SOC_SINGLE_S8_TLV("TX_DEC0 Volume", ..., -84, 40, digital_gain)`（最小值 `-84` 的 S8 补码正是 `0xAC` = 172）。
  - `src/ack-7.3/techpack/audio/asoc/codecs/wcd-mbhc-v2.c:586-632`：`if (!insertion)` 拔出分支在 `:588` 直接 `mbhc->hph_status &= ~jack_type;`，随后关 micbias、上报 `wcd_mbhc_jack_report`、关 `padac`（`:624-626`），无 TX 音量瞬降/延迟恢复。
  - 溯源：12-25 旧报告 `notes/KO-IDA-AUDIT-REPORT-20261225.md:858-862` 在列出 `rx_macro .mute_stream` 时一并提到 `lpass_cdc_tx_macro_mute_hs`；本轮确认 7.3 中 `.mute_stream` 已补齐（见“已验证一致项”），但这一项当时未补，7.3 依然缺失。
- **影响评估**：带麦有线/Type-C 模拟耳机（`hph_status == SND_JACK_HEADSET`）拔出瞬间，TX0 ADC/Decimator 数字音量未做短暂拉低缓冲，插拔机械瞬态（pop/click）会直接进入 TX 上行链路，可能引起上行爆音、录音电平突跳或在通路切换时诱发误判。属于声学保护/杂音抑制偏差，不会导致崩溃或模块加载失败（本机当前 `mbhc` 加载正常），耳机未实测，定为 P2。
- **建议修法**：
  1. 在 `lpass-cdc-tx-macro.c` 增加文件级 `static struct lpass_cdc_tx_macro_priv *g_tx_priv;` 与 `static DEFINE_MUTEX` 或独立 `struct delayed_work hs_unmute_dwork`（建议挂在 `tx_priv` 内避免全局 work 与实例解绑风险），在 `lpass_cdc_tx_macro_init` 初始化 `tx_priv->component` 后赋值并 `INIT_DELAYED_WORK`（`exit`/`remove` 时 `cancel_delayed_work_sync` 并清空指针）。
  2. 实现并 `EXPORT_SYMBOL_GPL`（stock 为 `EXPORT_SYMBOL`，用 `EXPORT_SYMBOL` 保持一致）`lpass_cdc_tx_macro_mute_hs(void)`：`mutex` 保护下读取并保存 `LPASS_CDC_TX0_TX_VOL_CTL` 原值，`update_bits(..., 0xFF, 0xAC)`，`queue_delayed_work(system_wq, &hs_unmute_dwork, 300)`（重复调用前 `cancel_delayed_work` 或 `mod_delayed_work` 防覆盖已保存的原值——注意 stock 每次都覆盖保存值，更稳妥做法是 `!delayed_work_pending()` 时才更新保存值）。
  3. 在 mbhc 可见的头文件（`include/asoc/wcd-mbhc-v2.h` 或 `lpass-cdc.h` 公共头）声明 `extern void lpass_cdc_tx_macro_mute_hs(void);`，在 `wcd-mbhc-v2.c:586` `if (!insertion) {` 的第一行（`:588` 清 `hph_status` 之前）加入：
     `if (mbhc->hph_status == SND_JACK_HEADSET) lpass_cdc_tx_macro_mute_hs();`。
     `hsh` 已保证 `mbhc_dlkm` 之前加载 `wcd_core` 等依赖，但 `mbhc_dlkm` 直接引用该符号后需保证 `lpass_cdc_tx_macro_dlkm.ko` 先于 `mbhc_dlkm` 加载或加入 `mbhc` 的 `depends`（当前 `hsh.c` 顺序为 `mbhc` 在 `:363`，`lpass_cdc_tx_macro` 在 `:373` —— **若 `mbhc` 改为静态导入该符号，必须同步把 `hsh.c` 中 `lpass_cdc_tx_macro_dlkm.ko` 提到 `mbhc_dlkm.ko` 之前**，否则会再次触发 Unknown symbol 导致 `mbhc` 加载失败；这一点修改时必须一并处理！）。

---

### 38. [P2] lpass_cdc_tx_macro_dlkm / lpass_cdc_va_macro_dlkm: DMIC 时钟分频只认新版 `*-dmic-clk-div-factor` 属性而忽略 stock `*-dmic-sample-rate`，导致回退默认 DIV_2（stock 为 TX DIV_4 / VA DIV_16）

- **编号 & 标题**：`P2-18（总序号 38）` — [P2] lpass_cdc_tx_macro_dlkm / lpass_cdc_va_macro_dlkm: DMIC 时钟分频只认新版 `*-dmic-clk-div-factor` 属性而忽略 stock `*-dmic-sample-rate`，导致回退默认 DIV_2（stock 为 TX DIV_4 / VA DIV_16）

- **原厂行为（IDA 证据）**：
  - `lpass_cdc_tx_macro_dlkm.ko :: lpass_cdc_tx_macro_probe@0xd3b0`：
    ```c
    // of_property_read_u32("qcom,tx-dmic-sample-rate", &rate)
    // mclk = 0x927C00 = 9,600,000 Hz；ratio = 9600000 / rate（要求整除且 ratio ∈ {2,3,4,6,8,16}）
    // 映射 ratio->枚举值：2->0, 3->1, 4->2, 6->3, 8->4, 16->5
    // 存入 *(u16 *)(tx_priv + 2696)（dmic_clk_div），打印 "DMIC_DIV = %u, mclk_rate = %u"；非法 rate 直接返回 -EINVAL(-22)
    ```
    本机 `tx-dmic-sample-rate = 0x249f00 = 2,400,000` → `ratio = 4` → 存枚举值 **`2`（`CLK_DIV_4`）**。
  - `lpass_cdc_tx_macro_dlkm.ko :: lpass_cdc_tx_macro_clk_div_get@0xdca4`：正常返回 `*(u16 *)(tx_priv + 2696)`（即 `2`）。
  - `lpass_cdc_va_macro_dlkm.ko :: lpass_cdc_va_macro_probe@0x8364`：读 `qcom,va-dmic-sample-rate`（本机 `0x927c0 = 600,000` Hz）→ `9600000/600000 = 16` → 存枚举值 **`5`（`CLK_DIV_16`）** 到 `va_priv + 1456`。
  - `lpass_cdc_va_macro_dlkm.ko :: lpass_cdc_va_macro_clk_div_get@0x9eb8`：
    `n5 = *(u16 *)(va_priv + 1456); v7 = *(u8 *)(va_priv + 1689); if (n5 != 5 || v7 == 0) return n5; else return 2;`（即默认返回 `5` = DIV_16，`clk_div_switch` 置位时返回 `2` = DIV_4 覆盖值）。
- **我们 7.3 现状**：
  - 我们 `lpass-cdc-tx-macro.c` 与 `lpass-cdc-va-macro.c` 来自更新的 CLO 分支，probe 改为只解析每 mic-pair 数组属性 `qcom,tx-dmic-clk-div-factor` / `qcom,va-dmic-clk-div-factor`（及 `va-dmic-override-clk-div-factor`）：
    - `lpass-cdc-tx-macro.c:2974-2992`：先把所有 `dmic_clk_div[i]` 设为 `LPASS_CDC_TX_MACRO_CLK_DIV_2`（枚举值 `0`，定义于 `:96-103`），随后 `of_find_property("qcom,tx-dmic-clk-div-factor")` 找不到只打印错误不更新。代码完全未读取 `qcom,tx-dmic-sample-rate`。
    - `lpass-cdc-va-macro.c:2578-2581`：默认 `dmic_clk_div[i] = CLK_DIV_2`（`0`）、`dmic_override_clk_div[i] = CLK_DIV_4`（`2`），`:2583-2613` 只读 `*-dmic-clk-div-factor` 两个新属性，不读 `qcom,va-dmic-sample-rate`；`:235-251` `clk_div_get` 返回上述默认值。
  - 本机 DT 只有 stock 属性而没有新属性：
    - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-liuqin-audio-vendor.dtsi:598` `qcom,tx-dmic-sample-rate = <0x249f00>;`（2.4MHz）
    - 同文件 `:532` `qcom,va-dmic-sample-rate = <0x927c0>;`（600kHz）
    - 与 stock DT（`stock-runtime.dts:23509`、`:23416`）一致。
  - **ACK 7.3 真机日志已证实默认值回退发生**：`/tmp/ack73-wifi-dmesg.txt:3277` `lpass_cdc_va_macro_probe: could not find clk_div_factor entry in dt`、`:3280` `could not find override_clk_div_factor entry in dt`、`:3289` `lpass_cdc_tx_macro_probe: could not find div_clk_factor entry in dt`（6.12 日志同样如此）。
  - 该 `dmic_clk_div` 的下游使用有两处：
    1. `lpass-cdc.c:505-519, 590-597` `lpass_cdc_dmic_clk_enable()`（被宏 DAI 路径调用）：通过 `clk_div_get` 拿到 `clk_div`，执行 `snd_soc_component_update_bits(component, LPASS_CDC_VA_TOP_CSR_DMICx_CTL, 0x0E, clk_div << 1)` 写 **DMIC0..3 接口时钟分频寄存器**。此处我们 TX 会写入 `0`（DIV_2 = 4.8MHz）而非 stock 的 `2`（DIV_4 = 2.4MHz）；VA 默认写 `0`（DIV_2 = 4.8MHz）而非 stock 的 `5`（DIV_16 = 600kHz），**VA DMIC 时钟偏差高达 8 倍**。
    2. `lpass-cdc-tx-macro.c:1118-1134` `SWR_MICn` 路径（仅当 `tx_priv->swr_dmic_enable == true` 时写 `LPASS_CDC_TX_TOP_CSR_SWR_MIC0_CTL`）。由于 liuqin DT 中 4 个 `swr-dmic` 子节点均 `status="disabled"` 且默认 `swr_dmic_enable = false`（`:2970`），第 2 处在本机默认配置下不触发（这也是本项不报 P1 的原因之一）。
- **影响评估**：本机当前已验证可用的板载麦克风走的是 WCD938x **模拟麦 AMIC1/3/4/5**（`dtsi:156-162` 注释及 `STATUS.md:69`“麦克风录音 12-24 已用户确认”），不经过 DMIC 分频器，所以现有录音功能不受影响。但 DT `sound` 的 `qcom,audio-routing`（`dtsi:803`）包含完整的 `"TX DMIC0".."TX DMIC3"`、`"VA DMIC0".."VA DMIC3"` 到 `"Digital Mic0..3"` 的路由，且 PAL mixer 配置（`mixer_paths_waipio_qrd.xml`）含 `TX DMIC MUX*` / `VA DMIC MUX*` 路径。一旦 PAL / Lineage 音频策略或特定语音用例使能这些 DMIC 接口（如外接数字麦、特定降噪/声纹后端），DMIC 位时钟将以错误的 4.8MHz（或 2.4MHz 覆盖值）输出（stock 期望 TX 2.4MHz / VA 600kHz），造成 DMIC 采样率错误、数据乱码或无声。属明确硬件时钟参数配置错误，但不在当前主用麦克风流路径上，定 P2。
- **建议修法**：最小兼容改法（不改 DT、保留对新分支属性的优先支持）：在 `lpass-cdc-tx-macro.c:2977` 与 `lpass-cdc-va-macro.c:2583` 的 `!of_find_property(... dmic_clk_div_factor ...)` 回退分支中，读取 stock 的 `qcom,tx-dmic-sample-rate` / `qcom,va-dmic-sample-rate`；若读到合法 `rate`（非 0 且 `9600000 % rate == 0`，商 ∈ `{2,3,4,6,8,16}`），对所有 `i = 0..MIC_PAIR_MAX-1` 调用已有的 `lpass_cdc_*_update_clk_div_factor(div_factor, priv, i)`（TX 或 VA 的 non-override 版本）填入对应枚举值。本机结果即分别为 `CLK_DIV_4`(2) 与 `CLK_DIV_16`(5)，与 stock 完全一致；VA 的 `dmic_override_clk_div` 默认已是 `CLK_DIV_4`(2)，也与 stock `clk_div_get` 的 override 返回值 `2` 一致。

---

### 39. [P2] USB 音频 `snd-usb-audio-qmi.ko` 评估：ADSP USB Audio Offload 链当前确定缺失；但当前 `CONFIG_SND_USB_AUDIO_QMI=m` 编出的模块即使补打包也无效，不能盲补

> **结论速览**：- **普通 Type-C USB 数字耳机（非 ADSP offload，标准 UAC 播放/录音）：不需要补打包该模块**。内核已内置 `CONFIG_SND_USB_AUDIO=y`（`notes/routeA-ack7.3.config:5127`），7.3 日志 `/tmp/ack73-wifi-dmesg.txt:522` 有 `usbcore: registered new interface driver snd-usb-audio`；`audio_policy_configuration.xml` 对 `USB Headset Out/In` 配置了非 offload PCM 路由。
  - **不要补打包当前编译产物 `out/ack-7.3/sound/usb/qcom/snd-usb-audio-qmi.ko`**：它与原厂同名不同构，是 auxiliary 总线驱动，本机缺少其父设备创建者，即使放进 ramdisk 并 `finit_module` 也不会 probe（原因见下）。
  - **HyperOS PAL 的 ADSP USB 音频 offload（QMI service `0x41D`/`uaudio_svc`）：当前 7.3 镜像确实缺失**。若要恢复与 stock 对齐的 USB offload，**需要补打包的是树内 `src/ack-7.3/sound/usb/usb_audio_qmi_svc.c`（platform 驱动版本），且必须同时补 DT 节点并加入 ramdisk 加载列表**，而不是现有 `sound/usb/qcom/` 版本。由于本机未提取到 HyperOS `libar-pal.so`/`audio.primary.*.so` 二进制，PAL 在 QMI offload server 缺席时是否自动、无感回退到非 offload `snd-usb-audio` 未能用 HAL 字符串直接证实，故定 P2（特定 USB offload 功能缺失，非已证实的全 USB 耳机失效）。

- **编号 & 标题**：`P2-19（总序号 39）` — [P2] USB 音频 `snd-usb-audio-qmi.ko` 评估：ADSP USB Audio Offload 链当前确定缺失；但当前 `CONFIG_SND_USB_AUDIO_QMI=m` 编出的模块即使补打包也无效，不能盲补

- **原厂行为（IDA 证据）**：
  - `snd-usb-audio-qmi.ko :: init_module@0x73e4`：`_platform_driver_register(uaudio_qmi_driver, ...)` —— **platform 驱动**，模块别名 `of:N*T*Cqcom,usb-audio-qmi-dev`。
  - `snd-usb-audio-qmi.ko :: uaudio_qmi_plat_probe@0x31ec`（size 696）：
    - 首次 probe 时 `kmem_cache_alloc_trace` 分配 `uaudio_svc` 与 qmi handle，`alloc_workqueue`，`qmi_handle_init(hdl, 46, &uaudio_svc_ops_options, &uaudio_stream_req_handlers)`，随后 **`qmi_add_server(hdl, 1053, 1, 0)`**（1053 = `0x41D`，QMI USB Audio 服务）并 `ipc_log_context_create(10, "usb_audio", 0)`。
    - 读取 DT `qcom,usb-audio-stream-id` 与 `qcom,usb-audio-intr-num`，分配并 `iommu_attach_device` 独立 IOMMU domain（`iommu_domain_alloc`/`iommu_attach_device`），用于 ADSP 直接访问 USB 传输环。
  - 其它 IDA 函数：`handle_uaudio_stream_req@0x391c`（size 2592）、`prepare_qmi_response@0x47b4`、`uaudio_iommu_map@0x5d30`、`xhci_sec_event_ring_setup@0x6570` —— 导入并调用 `snd_usb_enable_audio_stream` 与 `find_snd_usb_substream`，为 ADSP 配置 secondary xHCI event ring / 端点上下文并把物理地址映射成 IOVA 交给 DSP。`strings` 含 `qcom,usb-audio-qmi-dev`、`qcom,usb-audio-stream-id`、`qcom,usb-audio-intr-num`、`uaudio_svc`。
  - stock DT 证据（`tmpdev/stock/stock-runtime.dts:19686-19692`）：节点路径 `/soc/ssusb@a600000/usb_audio_qmi_dev`（无 `status` 属性，默认 `"okay"`）：
    ```dts
    usb_audio_qmi_dev {
        compatible = "qcom,usb-audio-qmi-dev";
        iommus = <0x5b 0x180f 0x00>;        // 0x5b = apps-smmu@15000000
        qcom,iommu-dma = "disabled";
        qcom,usb-audio-stream-id = <0x0f>;
        qcom,usb-audio-intr-num = <0x02>;
    };
    ```
- **我们 7.3 现状**：
  - 配置 `notes/routeA-ack7.3.config:5135` 与 `out/ack-7.3/.config:5135` 均为 `CONFIG_SND_USB_AUDIO_QMI=m`；`CONFIG_SND_USB_AUDIO=y`（`routeA-ack7.3.config:5127`）。
  - 但 `src/ack-7.3/sound/usb/Makefile:38` 没有编译顶层 `usb_audio_qmi_svc.c`，而是 `obj-$(CONFIG_SND_USB_AUDIO) ...` 之外把 `qcom/` 子目录编入（`obj-$(CONFIG_SND) += ... qcom/`），`sound/usb/qcom/Makefile:2-4` 用 `usb_audio_qmi_v01.c` + `qc_audio_offload.c` + `mixer_usb_offload.c` 生成同名 `snd-usb-audio-qmi.ko`。
  - 产物 `out/ack-7.3/sound/usb/qcom/snd-usb-audio-qmi.ko`（存在，977KB 含调试信息）是 **auxiliary driver**：`src/ack-7.3/sound/usb/qcom/qc_audio_offload.c:2028-2035` 注册 `.name = "qc-usb-audio-offload"`，id 匹配表为 `{ .name = "q6usb.qc-usb-audio-offload" }`，通过 `module_auxiliary_driver` 挂载；全树唯一创建该 auxiliary 设备的代码是 `src/ack-7.3/sound/soc/qcom/qdsp6/q6usb.c:306`（mainline ASoC `q6usb` USB DAI 驱动）。
  - 本机 audio 架构是 vendor `machine_dlkm` + AudioReach PAL/AGM，不走 mainline `q6usb`；`tmpdev/ack7.3/desktop-ramdisk/` 内**没有任何** `q6usb` / `snd-soc-usb` `.ko`，也没有打包 `snd-usb-audio-qmi.ko`，`tmpdev/ack7.3/desktop-ramdisk/host/hsh.c` 的 `MODS[]` 同样未包含它。
  - DTB 核对：用 `out/ack-7.3/scripts/dtc/dtc -I dtb -O dts tmpdev/ack7.3/boot-ack73-routeA.dtb` 反编译最新 DTB，`usb-audio-qmi` / `usb_audio_qmi` **零匹配**（即缺 `/soc/ssusb@a600000/usb_audio_qmi_dev` 节点）。
  - 树内其实已有与原厂一致的 platform 版驱动源码：`src/ack-7.3/sound/usb/usb_audio_qmi_svc.c`：
    - `:1410` `.compatible = "qcom,usb-audio-qmi-dev"`；
    - `:1457` `qmi_add_server(svc->uaudio_svc_hdl, UAUDIO_STREAM_SERVICE_ID_V01, ...)`，而 `src/ack-7.3/sound/usb/usb_audio_qmi_v01.h:9` `#define UAUDIO_STREAM_SERVICE_ID_V01 0x41D`（与 stock `1053` 相同）；
    - 所需内核侧导出已在我们内置 `snd-usb-audio` 中就绪：`src/ack-7.3/sound/usb/card.c:267` `EXPORT_SYMBOL_GPL(find_snd_usb_substream)`、`src/ack-7.3/sound/usb/pcm.c:821` `EXPORT_SYMBOL_GPL(snd_usb_enable_audio_stream)`（`pcm.c:629` 还有专门注释 `QTI vendor: USB audio offload (snd-usb-audio-qmi) helpers`）。说明前人移植了一半源码与导出符号，但未接 Makefile、未加 DT、未打包。
  - 用户态 `.so` / 策略核查：
    - `<lineage24-tree>/vendor/xiaomi/{liuqin,sm8450-common}/proprietary/` 下不存在 `libar-pal.so` 或 `audio.primary*.so`（全盘 `find $HOME -name libar-pal.so` 无结果）；存在的音频相关库（`libaudioroute_ext.so`、`libaudio_log_utils.so`、`audio.bluetooth_qti.default.so`、`libbluetooth_audio_session*`、`libqc2audio_*`）的 `strings` 均无 `uaudio` / `usb-audio-qmi` / `snd-usb-audio-qmi` 引用。`selected-hal-strings.txt` / `vendor-rc-entries.txt` / `hal-sys-dev-proc-paths.txt` 中也无 `usb-audio-qmi` 或 `uaudio` 条目（即没有专有 init `.rc` 用 `insmod` 加载它，原厂也是靠 DT 匹配或 vendor modprobe 机制）。
    - `<lineage24-tree>/device/xiaomi/sm8450-common/audio/audio_policy_configuration.xml:383-386`：`USB Device Out`、`USB Headset Out` 的 mix 路由 `sources="primary output,deep_buffer,direct_pcm,compressed_offload,voip_rx,mmap_no_irq_out,hifi_playback"`（非 USB-offload 专用路由）；`<module name="usb" halVersion="2.0">` 另管 USB accessory。
    - PAL 资源管理配置 `<lineage24-tree>/device/xiaomi/liuqin/audio/resourcemanager_waipio_mtp.xml:766-784`：`PAL_DEVICE_OUT_USB_DEVICE` / `PAL_DEVICE_OUT_USB_HEADSET` 的 `back_end_name` 为 `USB_AUDIO-RX`、`snd_device_name` 为 `usb-headphones`（输入侧 `USB_AUDIO-TX` / `usb-headset-mic`），对应 Qualcomm USB 音频后端；`mixer_paths_waipio_mtp.xml` 中 `usb-headphones` 的 deep-buffer 等普通路径无特殊 mixer ctl（空 path 占位），支持非 offload PCM 通路。
- **影响评估**：普通 USB 数字耳机插入后由内置 `snd-usb-audio` 枚举成 USB 声卡并走标准 ALSA PCM 即可工作（物理实测在 `RETROSPECTIVE-ACK73-FULL-REPORT.md` 中标注为“待物理实插验收”）。缺失的是 stock 具备的 ADSP 低功耗 USB offload 能力（ADSP 通过 QMI `0x41D` 请求 APPS 配置 secondary xHCI ring 与 IOVA，实现 DSP 直接 DMA 收发 USB 音频）。若 HyperOS PAL 优先为 USB 耳机选择 offload 会话，会因 QMI server 不存在导致会话建立失败或超时（是否回退非 offload 取决于未提取到的 `libar-pal.so` 逻辑）。
- **建议修法**：
  - 若目标仅是“普通 Type-C USB 数字耳机能出声”：保持现状（内置 `snd-usb-audio`）即可，**不要把当前 `out/.../qcom/snd-usb-audio-qmi.ko` 塞进 ramdisk**（无效冗余），随后安排一次 USB 数字耳机实插验证非 offload 路径。
  - 若要对齐 stock USB ADSP offload：按最小改动补齐三处（不要动现有 `sound/usb/qcom/`）：
    1. 在 `src/ack-7.3/sound/usb/Makefile` 增加独立模块目标（如 `obj-$(CONFIG_SND_USB_AUDIO_QMI_SVC) += snd-usb-audio-qmi-svc.o` 或直接复用模块名 `obj-$(CONFIG_...) += snd-usb-audio-qmi.o` 并确保不与 `sound/usb/qcom/snd-usb-audio-qmi.ko` 重名冲突；`snd-usb-audio-qmi-svc-y := usb_audio_qmi_svc.o usb_audio_qmi_v01.o`，实际 obj 列表按 `usb_audio_qmi_svc.c` 引用的 `usb_audio_qmi_v01.h` 结构体定义所在 `.c` 配齐），对应 Kconfig 新项或直接编为 `=m`。
    2. 在 `sm8475-liuqin-audio-vendor.dtsi` 的 USB `ssusb` 节点下补 `usb_audio_qmi_dev`（compatible `qcom,usb-audio-qmi-dev`，`iommus = <&apps_smmu 0x180f 0>` 并用 `#if` 核对 7.3 mainline SMMU 对该 SID 的接受范围、`qcom,iommu-dma = "disabled"`、`qcom,usb-audio-stream-id = <15>`、`qcom,usb-audio-intr-num = <2>`），同时检查该 platform 设备在 7.3 下的 DMA/IOMMU probe 不破坏 `dwc3` 正常主机模式。
    3. 打包脚本与 `hsh.c` 中加入该 `.ko`（放在 `snd-usb-audio` 内置就绪之后加载即可，符号 `find_snd_usb_substream` / `snd_usb_enable_audio_stream` 已导出），再实插 USB 耳机抓 dmesg（看 `uaudio_qmi_svc_init` / `qmi_add_server` 与 PAL 是否发起 offload 会话）验证。

---

### 40. [P2] `&pcie0` 缺 `max-clock-frequency-hz` 且 pipe 时钟频率字段为 0，链路只训练到 Gen2 x1；附根口 `17cb:0110` 不匹配 `msm_pci_device_id` 的小差异

- **编号 & 标题**：`P2-20（总序号 40）` — [P2] `&pcie0` 缺 `max-clock-frequency-hz` 且 pipe 时钟频率字段为 0，链路只训练到 Gen2 x1；附根口 `17cb:0110` 不匹配 `msm_pci_device_id` 的小差异

- **原厂行为（IDA 证据）**：stock `stock-runtime.dts` 中 `pcie0`（`stock-runtime.dts:19695-19753`）带 `max-clock-frequency-hz = <0x3b9aca00>`（1000000000 Hz，即 1GHz）及对应 pipe/rate 配置；stock `pci-msm-drv.ko` 的 `msm_pcie_pipe_clk_init` / `msm_pcie_scale_link_bandwidth` 与 ours 同套源码逻辑（ours 当前 `pci-msm-drv.ko` 在 `msm_pcie_pm_suspend_noirq` 上与 stock 同为 `0x2b230`、900B）。stock 枚举根口与端口的链路配置允许更高链路速率档位参与 rate change / bandwidth scaling。
- **我们 7.3 现状**：`src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:1510-1621` 未设置 `max-clock-frequency-hz`。pipe 时钟索引 `"pcie_pipe_clk"` 在 `msm_pcie_clk_info_t` 表中的 `freq` 为 0，`msm_pcie_pipe_clk_init` 只在 `if (info->freq)` 时调用 `clk_set_rate`（`src/ack-7.3/drivers/pci/controller/pci-msm.c:3258-3270`）。ours 将 `pcie_0_pipe_clk` 和 `pcie_pipe_clk_ext_src` 都指向 `<&pcie0_phy>` 固定 125MHz `fixed-clock`，而 `pcie_pipe_clk_mux` 指向 `<&gcc GCC_PCIE_0_PIPE_CLK_SRC>`（`drivers/clk/qcom/gcc-sm8450.c:310-322` 的 `gcc_pcie_0_pipe_clk_src` 的 `fw_name = "pcie_0_pipe_clk"`，`num_parents=1`）。由于 DT 父时钟句柄与该 `fw_name` 解析出的父时钟是同一个 `<&pcie0_phy>`，`clk_set_parent(dev->pipe_clk_mux, dev->pipe_clk_ext_src)`（`pci-msm.c:3106-3107`）可正常匹配父时钟。另有一项小差异：本机根口硬件 ID 实测为 `[17cb:0110]`（`t6_live_dmesg.txt` 5.227s `pci 0000:00:00.0: [17cb:0110]`），而 `pci-msm-drv` 的 `msm_pci_device_id` 只列了 `0x0108 / 0x010b / 0x010c`（`pci-msm.c:6600-6604`），导致辅助 `pci-msm-rc` 驱动（`pci-msm.c:6607`）不匹配根口；该驱动 `msm_pci_probe`（`pci-msm.c:6578-6597`）只做 `dev_set_drvdata` 和 `dma_set_mask_and_coherent(64bit)`。
- **影响评估**：功能层面链路能正常训练、MSI 和 Wi-Fi 固件加载均成功（`t6_live_dmesg.txt`：`PCIe RC0 link initialized`，`01:00.0 [17cb:1103]`），但实测链路速度为 `5.0 GT/s PCIe x1`（Gen2 x1，`t6_live_dmesg.txt` 5.228s `limited by 5.0 GT/s PCIe x1 ... capable of 8.0 GT/s`），且 `qca_cld3` 报 `PCIE Gen speed not setup`（`:1496`、`:1779`）。`max-clock-frequency-hz` 缺失叠加 pipe freq=0 限制了链路速率重训练/带宽动态缩放上限，属于 Wi-Fi 峰值吞吐和链路功耗档位问题，不直接导致当前 `-EAGAIN` 挂起失败。`pci-msm-rc` 未绑定根口无实质影响，因为 `cnss2` 通过 `PCIE_BUS_PRIV_DATA(root->bus)` 获取 `msm_pcie_dev_t`，并在 `drivers/net/wireless/cnss2/pci.c:4379-4385` 自行设置了正确的 36 位 DMA mask。
- **建议修法**：本项优先级 P2，建议在 D01/D02 修稳休眠后再处理。先核对 `sm8475-xiaomi-liuqin.dts` 中 `pcie_pipe_clk` 的目标频率配置（对照板级 QMP PHY 的 pipe clock 能力和 `pci-msm.c` `clk_info` 表项名称 `"pcie_0_pipe_clk"` / `"pcie_pipe_clk"` 是否命中——`pci-msm.c` 按 clock-names 字符串匹配），确认 stock `max-clock-frequency-hz = <0x3b9aca00>` 对应的 rate-change 时钟源在 mainline `gcc-sm8450.c` / QMP PHY 驱动里已正确注册且父时钟名匹配，再决定是否补 `max-clock-frequency-hz` 或非零 pipe freq。不要为了提速去动已验证可用的 `pcie_pipe_clk_mux` 父时钟绑定。`msm_pci_device_id` 的 `0x0110` 可不补（`cnss2` 不依赖该辅助驱动），若补仅为一致性。
  - **主控复核补充（F06.md）**：本条为主控补充收录（F06 D03，原简报候选清单外补充）：有真机 `t6_live_dmesg.txt` `5.0 GT/s PCIe x1` 实测证据，不影响当前 Wi-Fi 6 2401Mbps 连接，但影响 PCIe 峰值余量与带宽缩放。

---

### 41. [P2] QSEECOM: `compat_ioctl` 为恒返回 `-ENOTTY` 的空桩，缺失 32 位 QSEECom ABI 转换

- **编号 & 标题**：`P2-21（总序号 41）` — [P2] QSEECOM: `compat_ioctl` 为恒返回 `-ENOTTY` 的空桩，缺失 32 位 QSEECom ABI 转换

- **原厂行为（IDA 证据）**：`qseecom-mod.ko :: compat_qseecom_ioctl@0x102bc` 与 `convert_cmd@0x108f8`（`F07-qseecom-ioctl.c`、`F07-qseecom-convert.c`）：
  完整处理 32 位 compat 指针结构转换（`compat_qseecom_ioctl` 先 `convert_cmd` 把 32 位 cmd 映射成 64 位 cmd，如 32 位 `0xc0109701` → 64 位 `0xc0189701` 等），支持 register_listener / unregister_listener / send_listener_event_resp / load_img / send_cmd / send_modfd_cmd / set_mem_param / get_version / set_bus_scaling / query_avail_tbl / send_scm_cmd / qteec_open / qteec_invoke / qteec_cancel / send_modfd_cmd64 / mdtp（另有独立函数 `compat_get_qseecom_mdtp_cipher_dip_req@0x1a9f0`）等；未识别命令返回 `-ENOIOCTLCMD(-515)`（经 VFS 转成 `-ENOTTY`）。
- **我们 7.3 现状**：`src/ack-7.3/drivers/misc/compat_qseecom.c:1-16` 只有 16 行桩函数，`compat_qseecom_ioctl` 无条件 `return -ENOTTY;`。而 `qseecom.c:8473`（`qseecom_fops` 中 `.compat_ioctl = compat_qseecom_ioctl`）已把它挂到 `/dev/qseecom` 上，所有 32 位 compat ioctl 都会直接失败。
  同目录保留了原始 5.10 实现 `src/ack-7.3/drivers/misc/compat_qseecom.c.orig`（约 545–920 行的转换逻辑与原厂 `convert_cmd`/`compat_qseecom_ioctl` 对应，只是用了 7.3 已移除的 `compat_alloc_user_space`/`copy_in_user`）。
- **影响评估**：对当前真机影响低（所以定 P2）：我们全量扫描了 `vendor/xiaomi` 下所有 ELF32（`Class == 1`）二进制，同时包含 `/dev/qseecom` 或 `QSEECom_send_cmd` / `libQSEEComAPI.so` 的文件数为 **0**（32 位 `vendor/lib` 中不存在 QSEE/KeyMint/Widevine/Soter 客户端库）；现有 HyperOS 与 GSI 专有 TEE 客户端均为 64 位。风险在于未来若用户态 GSI 或第三方测试程序出现 32 位 QSEECom 客户端，所有 ioctl 会无差别返回 `ENOTTY`（而 64 位正常）。这属于明确的 ABI 覆盖缺口。
- **建议修法**：参照同目录 `compat_qseecom.c.orig` 的命令映射与结构体定义重写为 7.3 兼容实现：用 `kzalloc` + `copy_from_user`/`copy_to_user` 替代 `compat_alloc_user_space`/`copy_in_user`（或仅对纯指针宽度转换的命令做 32 位结构体暂存后调 `qseecom_ioctl` 的公共内部函数），并在 `convert_cmd` default 分支返回 `-ENOIOCTLCMD` 保持与原厂一致。恢复后跑一遍 32 位结构体 `size` 与 ioctl cmd 常量静态断言核对。

---

### 42. [P2] `qti_battery_charger`: XM 状态通知（`0x50`）未触发标准 `power_supply_changed(battery)` 与 wake event

- **编号 & 标题**：`P2-22（总序号 42）` — [P2] `qti_battery_charger`: XM 状态通知（`0x50`）未触发标准 `power_supply_changed(battery)` 与 wake event

- **原厂行为（IDA 证据）**：`qti_battery_charger_main_m81.ko` :: `battery_chg_callback@0x839c`（内联 `handle_notification`），外层消息 opcode `case 7`（`BC_NOTIFY_IND`，校验 `n16 == 16`）后按 `notification`（`a2+12`）跳转：
  - `case 'P'`（80 = `0x50` = `BC_XM_STATUS_GET`）：`queue_delayed_work_on(32, system_wq, a1 + 880, 0)`（`xm_prop_change_work`），随后令 `v62 = (_QWORD *)(a1 + 312)`（`battery.psy` 槽位，probe 中 `v6[39]` = 偏移 312 存入 battery psy），`v63 = a1 + 2000`（`pen_notifier_work`）并 `goto LABEL_91`；
  - `LABEL_91` 先 `queue_work_on(32, system_wq, v63)`（pen_notifier_work），随后落入 `LABEL_92`：若 `*v62` 非空则 `power_supply_changed(battery_psy)`，且若 `!*(_DWORD *)(a1 + 864)`（`reverse_chg_flag == 0`）再 `pm_wakeup_dev_event(dev, 50, 1)`。
- **我们 7.3 现状**：`src/ack-7.3/drivers/power/supply/qti_battery_charger.c:1337-1349`：
  ```c
  case BC_XM_STATUS_GET:
      schedule_delayed_work(&bcdev->xm_prop_change_work, 0);
      schedule_work(&bcdev->pen_notifier_work);
      break;                       // pst 保持 NULL（1330 行 switch 前 pst = NULL）
  ...
  if (pst && pst->psy) {
      power_supply_changed(pst->psy);
      if (!bcdev->reverse_chg_flag)
          pm_wakeup_dev_event(bcdev->dev, 50, true);
  }
  ```
  `BC_XM_STATUS_GET` 分支没有设置 `pst`，因此不会执行 `power_supply_changed(battery)` 和 `pm_wakeup_dev_event`。
- **影响评估**：自定义小米 uevent（`generate_xm_charge_uvent` 产生的 `POWER_SUPPLY_QUICK_CHARGE_TYPE`/`SOC_DECIMAL` 等）仍照常发出，因此主动轮询的 micharge HAL 不受影响；但依赖标准 `power_supply_changed` → battery `uevent`/`CHANGE` 唤醒的上层（Android `BatteryService`/healthd 的通用 battery 监听、线刷/GSI 电源管理对 XM 通道状态变化的及时响应与唤醒）比 stock 少一路标准通知和唤醒锁（stock 每次 XM notify 还 `pm_wakeup_dev_event` 50ms）。非必现崩溃，属事件语义边角差异（P2）。
- **建议修法**：在 `handle_notification` 的 `case BC_XM_STATUS_GET:` 中追加 `pst = &bcdev->psy_list[PSY_TYPE_BATTERY];`（保留已有的两个 work 调度不变），即可与 stock 一样复用底部 `power_supply_changed(pst->psy)` 和 `if (!bcdev->reverse_chg_flag) pm_wakeup_dev_event(...)` 逻辑。

---

### 43. [P2] `quick_charge_type_show`: 缺少 stock 的放电状态 + 连接器温度 `>= 601` 防烫归零分支

- **编号 & 标题**：`P2-23（总序号 43）` — [P2] `quick_charge_type_show`: 缺少 stock 的放电状态 + 连接器温度 `>= 601` 防烫归零分支

- **原厂行为（IDA 证据）**：`qti_battery_charger_main_m81.ko` :: `quick_charge_type_show@0xe3c4`：
  - 先读 `BATT_HEALTH` 并对位掩码 `0x854`（4 个健康异常位）提前返回 `"%u", 0`；
  - 随后**再发两次 `battery_chg_write`**：一次 battery GET（opcode `0x30`，随后 `n2 = **(_DWORD **)(v5 + 344)` 取 `battery.prop[0]` 即 `BATT_STATUS`），一次 XM GET（opcode `*(v5 + 524)` 即 `0x50`，`v16 = 0x200000000` 即 `property_id = 2 = XM_PROP_CONNECTOR_TEMP`）；
  - 关键判断：`if (n2 == 2 && *(int *)(*(_QWORD *)(v5 + 512) + 8LL) >= 601) goto LABEL_4;`（`prop_xm[2]` 即 `connector_temp`，`LABEL_4` 输出 `"%u", 0`），也就是 **当 `BATT_STATUS == 2`（DISCHARGING）且 `connector_temp >= 601`（60.1°C，注意该属性单位是 0.1°C）时强制 `quick_charge_type = 0`**。之后才进入 USB online / `USB_REAL_TYPE` / `PD_VERIFED` / `POWER_MAX` / PD_PPS 分支与无线充电分支。
- **我们 7.3 现状**：`src/ack-7.3/drivers/power/supply/qti_battery_charger.c:1546-1591` 只做了 `BATT_HEALTH` 四项检查（`:1550-1552`）、`USB_ONLINE`（`:1555-1558`）及 `#if defined(CONFIG_ANTI_BURN_DETECT) if (bcdev->report_connector_temp) usb_present = 0;`（`:1559-1562`），**没有读取并判断 `BATT_STATUS == 2 && connector_temp >= 601` 的分支**。其余 PD_PPS（`adapter_cap == 8` 即 `POWER_SUPPLY_USB_TYPE_PD_PPS`，`verify_digiest == 1` 且 `power_max >= 50` → SUPER(4)，否则 TURBE(3)；未认证 PPS → FAST(1)）和 `adapter_cap[]` 映射与 stock 一致（stock 直接判断 `adapter_cap == 8`、`prop_xm[19]`=PD_VERIFED、`prop_xm[46]`=POWER_MAX 与我们的 index 19/46 完全一致）。
- **影响评估**：在 `BATT_STATUS` 报告为 2 且连接器温度上报达到 60.1°C 的场景下，我们 `/sys/class/qcom-battery/quick_charge_type` 和 `add_xiaomi_uevent` 中据此拼出的 `POWER_SUPPLY_QUICK_CHARGE_TYPE` 仍可能显示非 0 快充档位，而 stock 会报 0。真实充电限流由 ADSP 固件控制，因此不影响硬件防烧保护本身，只影响上报给 MIUI/框架的快充类型指示与策略联动（P2）。
- **建议修法**：在 `quick_charge_type_show()` 的健康检查之后，按 stock 顺序补读 `BATT_STATUS`（battery pst 的 `BATT_STATUS` 本地索引 0）与 `XM_PROP_CONNECTOR_TEMP`（XM pst 本地索引 2），当读取成功且 `status == 2`（`POWER_SUPPLY_STATUS_DISCHARGING`）且 `conn_temp >= 601` 时 `return scnprintf(buf, PAGE_SIZE, "%u", 0);`。

---

### 44. [P2] `request_vdm_cmd_store`: `cmd`/`buffer`/`data` 未初始化且不校验 `sscanf` 返回值（stock 全零初始化）

- **编号 & 标题**：`P2-24（总序号 44）` — [P2] `request_vdm_cmd_store`: `cmd`/`buffer`/`data` 未初始化且不校验 `sscanf` 返回值（stock 全零初始化）

- **原厂行为（IDA 证据）**：`qti_battery_charger_main_m81.ko` :: `request_vdm_cmd_store@0xc818`：进入函数后先把 `v35 = 0`（`cmd`）、`sa`（64B 输入缓冲）以及 `v36..v39`（32B hex 转换目标）全部清零，再调用 `sscanf(s, "%d,%s\n", &v35, sa)`。后续 `usbpd_request_vdm_cmd` 逻辑被内联在该函数 switch 中，逐分支（cmd 1/2/3 → 24B 写 prop_id 8/9/10、cmd 4/5/8 → bswap32 四后 32B ss_auth 写 prop_id 11/12/15、cmd 6/7 → 写 prop_id 13/14 且 `val = *data`、default → prop_id 8 `val = 0`）与我们 `usbpd_request_vdm_cmd` 完全一致。
- **我们 7.3 现状**：`src/ack-7.3/drivers/power/supply/qti_battery_charger.c:3628-3643`：
  ```c
  int cmd, ret;
  unsigned char buffer[64];
  unsigned char data[32];
  int ccount;

  ret = sscanf(buf, "%d,%s\n", &cmd, buffer);
  StringToHex(buffer, data, &ccount);
  usbpd_request_vdm_cmd(bcdev, cmd, (unsigned int *)data);
  return count;
  ```
  `cmd`、`buffer`、`data` 均未初始化，`ret` 赋值后未使用。
- **影响评估**：正常的 `batterysecret` / 框架写入格式为 `"<数字>,<hex>\n"`（`sscanf` 返回 2），此时路径与 stock 完全一致（因此真机普通认证正常）。仅当高权限写入者写入不含逗号的畸形串或空串时，未初始化栈数据会被 `StringToHex` 并作为 UVDM 数据发给 ADSP，或将随机 `cmd` 传给 `usbpd_request_vdm_cmd`（默认分支兜底为 prop_id 8）。属低概率、需 root/特定权限触发的健壮性差异（P2，低优先级）。
- **建议修法**：把声明改为 `int cmd = 0, ret; unsigned char buffer[64] = {0}; unsigned char data[32] = {0};`，并在 `sscanf(buf, "%d,%63s", &cmd, buffer) != 2` 时返回 `-EINVAL`（注意加 `%63s` 宽度上限同时消除 stock 就存在的 `%s` 超长栈溢出隐患，这是纯增益加固，不破坏正常 ABI）。

---

### 45. [P2] gpucc-sm8450: SM8475 未命中 `sm8475-gpucc` 分支，GPUCC PLL 模拟参数沿用 SM8450 waipio 而非原厂 cape 值

- **编号 & 标题**：`P2-25（总序号 45）` — [P2] gpucc-sm8450: SM8475 未命中 `sm8475-gpucc` 分支，GPUCC PLL 模拟参数沿用 SM8450 waipio 而非原厂 cape 值

- **原厂行为（IDA 证据）**：`gpucc-waipio.ko` :: `gpu_cc_waipio_probe@0x30d8`（伪代码与 `aarch64-linux-gnu-objdump -dr` 核对）：当 `compatible == "qcom,cape-gpucc"` 时覆盖 `gpu_cc_pll0_config` / `gpu_cc_pll1_config`：
  - `l`/`alpha` 分别为 `0x1d/0xb000`（PLL0）与 `0x34/0x1555`（PLL1）；
  - `config_ctl_hi1_val = 0x82aa299c`（默认 waipio 为 `0x32aa299c`）；
  - `user_ctl_hi_val = 0x00000005`（默认 waipio 为 `0x00000805`，差 `BIT(11)`）；
  - `test_ctl_hi_val = 0x3`、`test_ctl_hi1_val = 0x9000`、`test_ctl_hi2_val = 0x34`；
  - 配置函数调用的是 `clk_lucid_evo_pll_configure(&gpu_cc_pll0, v4, &gpu_cc_pll0_config)`（LUCID_EVO 布局/流程，非 LUCID_OLE），并 `regmap_write(regmap, 0x9534, 0)`。
- **我们 7.3 现状**：
  - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8450.dtsi:2569-2570` 节点 `gpucc` `compatible = "qcom,sm8450-gpucc"`；`src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts` 中**没有** `&gpucc` compatible 覆盖（仅 camcc/videocc 在 2575、2817 行改为 `sm8475`）。
  - `src/ack-7.3/drivers/clk/qcom/gpucc-sm8450.c:785-797` `if (of_device_is_compatible(..., "qcom,sm8475-gpucc"))` 因此为假，走 `else` 分支，使用 `gpu_cc_pll0_config`（`gpucc-sm8450.c:42-50`，`config_ctl_hi1_val=0x32aa299c`、`user_ctl_hi_val=0x805`、无 `test_ctl_*`）和 `gpu_cc_pll1_config`（`83-91`）。
  - 若简单把 DTS compatible 改成 `"qcom,sm8475-gpucc"`，`gpucc-sm8450.c:787-793` 会把 `gpu_cc_pll*.regs` 改为 `CLK_ALPHA_PLL_TYPE_LUCID_OLE` 并走 `clk_lucid_ole_pll_configure`（`clk-alpha-pll.c:2385-2386` 额外向 `L_VAL` 写入 `0x44 << 24` ringosc cal 位，并在 2397 行写 `TEST_CTL_U2`），与原厂 `clk_lucid_evo_pll_configure` 路径不一致（虽然 `L_VAL..TEST_CTL_U1` 寄存器偏移在 EVO/OLE 表中相同）。
  - 注：`l`/`alpha` 两者一致，按 16-bit alpha 计算 PLL0 = (29+0.6875)×19.2MHz = 570MHz、PLL1 = (52+0x1555/65536)×19.2MHz = 1000MHz，且我们 `lucid_evo_vco` 下限 249.6MHz 比原厂 615MHz 更宽，频率本身可达。
- **影响评估**：桌面 GPU 已正常，故非必现故障；但 GPUCC PLL 的模拟锁定/校准配置（`config_ctl_hi1` bit31、`user_ctl_hi` bit11、`test_ctl` 序列）未按 SM8475 cape 原厂设定下发，在游戏高负载/GPU DCVS 频繁拉频场景属于潜在锁相裕量差异。`0x9534` 写 0 原厂与 mainline 均未作为 CBCR 使能处理（`0x9534` 非 CBCR）。
- **建议修法**：不要直接把 `&gpucc` compatible 改成会触发 LUCID_OLE 分支的值；最小安全做法是在 `gpu_cc_sm8450_probe` 中新增 `of_device_is_compatible(..., "qcom,cape-gpucc")` 或在 `else` 分支保持 `LUCID_EVO` regs + `clk_lucid_evo_pll_configure`，但对 SM8475 使用 `sm8475_gpu_cc_pll0_config`/`sm8475_gpu_cc_pll1_config`（其中字段值已与原厂 cape 逐项核对一致），并在 DTS `&gpucc` 加 `compatible = "qcom,cape-gpucc"` 或单独 `sm8475-cape` 判定，避免引入 LUCID_OLE `ringosc_cal` 改动。同时核对是否需要向 `0x9534` 写 0（`0x9534` 在 mainline `gpucc-sm8450.c` 无对应时钟，可不加）。

---

### 46. [P2] UFS PHY: `sm8475_ufsphy_serdes` 漏写原厂 `COM_BG_TIMER`（0xbc = 0x0e）

- **编号 & 标题**：`P2-26（总序号 46）` — [P2] UFS PHY: `sm8475_ufsphy_serdes` 漏写原厂 `COM_BG_TIMER`（0xbc = 0x0e）

- **原厂行为（IDA 证据）**：原厂实际匹配 DT `compatible = "qcom,ufs-phy-qmp-v4-cape"` 的模块不是 `tmpdev/stock-ko/phy-qcom-ufs-qmp-v4-lahaina.ko`（后者只含 `qcom,ufs-phy-qmp-v4-lahaina`），而是 **`tmpdev/vendor_boot_a.img` 一阶段 vendor ramdisk 中的 `lib/modules/phy-qcom-ufs-qmp-v4-cape.ko`**（大小 27144B，与 lahaina.ko 同大小但 `.data` 校准表和 immediate 偏移不同）。
  - 其 `ufs_qcom_phy_qmp_v4_phy_calibrate@0x364`（cape `.text` 内偏移，`objdump` 核对）在 HS-G4（`[x19,#332] != 0`）时以 `count=0x2b (43)` 调用 `ufs_qcom_phy_write_tbl` 写 `phy_cal_table_rate_A`（`.data+0x138`，43 个 `{u32 off, u32 val}`，写入基址为 PHY mmio base）；随后 lanes==2 时以 `count=16` 写 `phy_cal_table_2nd_lane`（`.data+0x290`）；Rate B（`rate==13`）时另写 `phy_cal_table_rate_B`（`.data+0x4e8`）`{0x140, 0x44}`。
  - `rate_A` 第 9 项为 `(0xbc, 0x0e)`，即 `QSERDES_V6_COM_BG_TIMER`（`0xbc`）写 `0x0e`。其余 `rate_A`/`2nd_lane`/`rate_B` 的非 PCS reset 项经 Python 宏展开逐项对比，与我们 `sm8475_ufsphy_*`（含 G4 overlay）全部一致（`0x404=1` 为 `POWER_DOWN_CONTROL`，由 `ufsphy_v6_regs_layout` 路径控制；`0x5fc=2` 两侧均写）。
- **我们 7.3 现状**：`src/ack-7.3/drivers/phy/qualcomm/phy-qcom-qmp-ufs.c:933-945` `sm8475_ufsphy_serdes`（11 项）**没有** `QSERDES_V6_COM_BG_TIMER` 项（对比同文件 `milos_ufsphy_serdes` 第 106 行即有 `QMP_PHY_INIT_CFG(QSERDES_V6_COM_BG_TIMER, 0x0e)`）。`sm8475_ufsphy_cfg`（`1889-1923`）被 `compatible = "qcom,sm8475-qmp-ufs-phy"`（`2628-2629`）选用，DTS 经 `sm8475.dtsi:9` `/delete-node/` 后定义 `phy@1d80000`（`109-111`），liuqin DTS `2514-2519` 使能，故实际使用的就是 `sm8475_ufsphy_cfg`（不是 `sm8450_ufsphy_cfg`）。
- **影响评估**：Bandgap timer 决定 COM PLL bandgap 稳定等待时间；不写入时保持复位默认值，与原厂 `0x0e` 不同。真机 UFS 已正常挂载并跑 2-lane HS-G4（`last-dmesg.txt` sda 253GB 正常分区/挂载），因此非功能缺失，属模拟参数偏差（温漂/极端电压下链路裕量）。
- **建议修法**：在 `sm8475_ufsphy_serdes` 的 `QSERDES_V6_COM_VCO_TUNE_INITVAL2` 附近补一项 `QMP_PHY_INIT_CFG(QSERDES_V6_COM_BG_TIMER, 0x0e)`（位置只需在 PLL 使能前即可，原厂顺序在 `SYSCLK_EN_SEL` 之后）。

---

### 47. [P2] USB3 QMP PHY: `sm8475_usb3_serdes_tbl` 漏写原厂 init-seq 的 3 个 COM 寄存器（SYS_CLK_CTRL / SW_RESET / CORE_CLK_EN）

- **编号 & 标题**：`P2-27（总序号 47）` — [P2] USB3 QMP PHY: `sm8475_usb3_serdes_tbl` 漏写原厂 init-seq 的 3 个 COM 寄存器（SYS_CLK_CTRL / SW_RESET / CORE_CLK_EN）

- **原厂行为（IDA 证据）**：`phy-msm-ssusb-qmp-m81.ko` :: `msm_ssphy_qmp_init@0x2a34`：先 `msm_ssusb_qmp_ldo_enable(a1, 1)`、开时钟与 reset（`global_phy_reset` + `phy_reset`），调 `usb_qmp_update_portselect_phymode@0x3ecc` 与 `usb_qmp_powerup_phy@0x41a0` 后，遍历 DT `qcom,qmp-phy-init-seq`（三元组 `<off val delay_us>`，直到 `off == 0xffffffff`，非零 delay 调 `usleep_range(d, d+10)`），随后写 `*(base + reg_offset[4]) = 0`（`0x1c00` SW_RESET）与 `*(base + reg_offset[5]) = 3`（`0x1c44` START_CONTROL），`__dsb` 后轮询 `*(base + 0x1c14) & 0x40` 清零（最多 1000 次 `usleep_range(1,2)`）。`usb3,eyegram-tuning`（DT `stock-runtime.dts:19683`）仅使能 `txa_drv_lvl` 等 8 个 debugfs x8 旋钮（`msm_ssphy_qmp_probe@0x212c` 中初值全为 0，非 0 才写寄存器），因此运行时无额外覆盖写。
  - 用 Python 解析 `stock-runtime.dts:19681` 的 173 个有效三元组（delay 全为 0），与 mainline `sm8475_usb3dpphy_cfg` 展开后的地址/值全量比对：共有 170 个地址值全部一致（含 lane0/lane1 不同的 `0x12e4=0x21` vs `0x16e4=0x05`、`0x12e8=0x2e` vs `0x16e8=0x2d` 以及 PCS_USB 的 `0x1f18/0x1f3c/0x1f40/0x1f44`）；仅以下 3 个原厂写入地址在我们表中缺失：
    - `0x104c = 0x02`：`usb3_serdes`(0x1000) + `0x4c` = `QSERDES_V5_COM_SYS_CLK_CTRL`（`phy-qcom-qmp-qserdes-com-v5.h:29`）
    - `0x1170 = 0x20`：`usb3_serdes` + `0x170` = `QSERDES_V5_COM_SW_RESET`（`phy-qcom-qmp-qserdes-com-v5.h:102`）
    - `0x1174 = 0x04`：`usb3_serdes` + `0x174` = `QSERDES_V5_COM_CORE_CLK_EN`（`phy-qcom-qmp-qserdes-com-v5.h:103`）
  - 电源与端口选择核对：stock `vdd-supply` = pm8350_l1（`0x234`，init 0xdea80=912000uV，`stock-runtime.dts:5877-5884,19670-19671`）与 `core-supply` = pm8350c_l10（`0x233`，1.2V）分别对应我们 `vdda-pll-supply = <&pm8350_l1>`（liuqin dts `680-681` 固定 912000uV）与 `vdda-phy-supply = <&pm8350c_l10>`（`759-763` 1.2V 起）；portselect `gpio91` `function="usb_phy"`、`bias-pull-down`、`drive-strength=<2>` 与我们 `usb3_phy_portselect_default`（liuqin dts `2166-2171`）一致。
- **我们 7.3 现状**：`src/ack-7.3/drivers/phy/qualcomm/phy-qcom-qmp-combo.c:1106-1152` `sm8475_usb3_serdes_tbl`（46 项）没有 `QSERDES_V5_COM_SYS_CLK_CTRL`、`QSERDES_V5_COM_SW_RESET`、`QSERDES_V5_COM_CORE_CLK_EN` 三项；`sm8475_usb3dpphy_cfg`（`3317-3382`）经 `serdes` 基址 `usb3_serdes`（`qmp_combo_offsets_v3` `2808-2817` 中 `0x1000`）在 `qmp_combo_usb_power_on`（`4399`）写入。启动控制（SW_RESET 清零、START_CONTROL 写 3、PCS_STATUS1 `0x14` bit6 `PHYSTATUS` 轮询，超时 `PHY_INIT_COMPLETE_TIMEOUT=10000`us）与 typec `TYPEC_CTRL` 软件 portselect（`4231-4239`，由 `typec_switch` 按 CC 方向更新 `4239`）均与原厂一致。DTS `usb_1_qmpphy`（`sm8475-xiaomi-liuqin.dts:2559-2567`）compatible 命中该 cfg。
- **影响评估**：真机 USB3 PHY 初始化轮询正常通过，170/173 项模拟/SSC/TX/RX/PCS 参数一致；缺失的 `SYS_CLK_CTRL=0x02`、`SW_RESET=0x20`、`CORE_CLK_EN=0x04` 影响 COM 系统时钟分频/门控与核心时钟使能，属特定信号完整性/速率切换场景下的时钟配置偏差，非当前断链原因（用户 USB 枚举为 high-speed 更可能与 Hub/force-gen1/dwc3 配置有关，见后续 dwc3 条目）。
- **建议修法**：在 `sm8475_usb3_serdes_tbl` 中（原厂顺序在 `COM_CLK_EP_DIV_MODE1`(0x70) 之前的 `SYS_CLK_CTRL` 位于 `CML_SYSCLK_SEL` 后，以及 `CMN_STATUS`(0x140) 之后写 `SW_RESET`/`CORE_CLK_EN`；写入顺序只需保证在 PHY START 前）补三项：
  `QMP_PHY_INIT_CFG(QSERDES_V5_COM_SYS_CLK_CTRL, 0x02)`、
  `QMP_PHY_INIT_CFG(QSERDES_V5_COM_SW_RESET, 0x20)`、
  `QMP_PHY_INIT_CFG(QSERDES_V5_COM_CORE_CLK_EN, 0x04)`。

---

### 48. [P2] dwc3 / DT: 缺 `maximum-speed = "super-speed"` 与 `tx-fifo-resize`（原厂强制 Gen1 且开 FIFO 动态调整）

- **编号 & 标题**：`P2-28（总序号 48）` — [P2] dwc3 / DT: 缺 `maximum-speed = "super-speed"` 与 `tx-fifo-resize`（原厂强制 Gen1 且开 FIFO 动态调整）

- **原厂行为（IDA 证据）**：`dwc3-msm.ko` :: `dwc3_msm_probe@0xb56c` 中通过 `of_find_property(..., "qcom,force-gen1", 0)`（反编译第 593 行写入 `v7+2170`）与 `qcom,core-clk-rate`（`clk_set_rate` 写 `v7[40]`，DT 值为 `0xbebc200`=200MHz；suspend/disconnect 时降至 19.2MHz / `0x7f28155`=133.33MHz 等，见 `dwc3_msm_suspend@0x13290` / `dwc3_msm_resume@0xd9e8` 中 `clk_set_rate(a1[40], ...)`）。`dwc3_msm_set_role@0x121bc` 按角色切换 `refcnt_dp_usb`/`refcnt` 后调 `dwc3_ext_event_notify(a1)` 通知 core。
  - 原厂运行时 DT `ssusb@a600000`（`stock-runtime.dts:19609,19611-19632`）：父属性 `qcom,force-gen1`、`qcom,core-clk-rate = <0xbebc200>`、`-disconnected = <0x7f28155>`、`-hs = <0x3f940ab>`、`qcom,dis-sending-cm-l1-quirk`；子 `dwc3@a600000`（`snps,dwc3`）有 **`maximum-speed = "super-speed"`**、`dr_mode = "otg"`、`usb-role-switch`、**`tx-fifo-resize`**、`snps,dis_u2_susphy_quirk`、`snps,dis_u3_susphy_quirk` 及 LPM 属性（`has-lpm-erratum`、`is-utmi-l1-suspend`、`usb2-gadget-lpm-disable` 等）。
- **我们 7.3 现状**：
  - 实际驱动为内置 `dwc3-qcom.c`（`out/ack-7.3/.config:5784,5794-5795` `CONFIG_USB_DWC3=y`、`CONFIG_USB_DWC3_QCOM=y`、`# CONFIG_USB_DWC3_MSM is not set`，故树内 `dwc3-msm-core.c` 未编译）。`dwc3-qcom.c:842` 匹配 `qcom,snps-dwc3`，扁平 `dwc3_qcom_probe`（`610-708`）同一 pdev 调 `dwc3_core_probe`。
  - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8450.dtsi:5535-5586` 节点 `dwc3@a600000` 及 `sm8475-xiaomi-liuqin.dts:2521-2545` 覆盖块**均未写 `maximum-speed`**，也未写 `tx-fifo-resize`。`core.c:1773,1964-1979` 在 `maximum_speed == USB_SPEED_UNKNOWN` 时按硬件 `GHWPARAMS3_SSPHY_IFC` 取值，GEN2 硬件会得到 `USB_SPEED_SUPER_PLUS`（与 `notes/STATUS.md:62` 实测 `maximum=super-speed-plus` 一致）。`core.c:1521-1531` 只有在 `maximum_speed == USB_SPEED_SUPER`（且 `DWC31`）时才写 `DWC3_LLUCTL_FORCE_GEN1`，mainline 不读 `qcom,force-gen1`。
  - `tx-fifo-resize` 是 mainline `core.c:1825-1829` 原生支持的布尔属性（控制 `do_fifo_resize`），我们的 DTS 未开启，故关闭 TX FIFO 动态调整。`assigned-clock-rates`（`sm8450.dtsi:5553-5555`）将 `GCC_USB30_PRIM_MASTER_CLK` 固定 200MHz，高于原厂断连/HS 下的降频策略（仅功耗差异）。
  - LPM 策略差异说明：我们设了 `snps,dis_enblslpm_quirk` + `snps,dis-u1-entry-quirk` + `snps,dis-u2-entry-quirk`（`sm8450.dtsi:5581-5583`），主动关闭 USB2 LPM/U1/U2（`core.c:774-777,1851-1856`），比原厂的 `has-lpm-erratum` 方案更保守，属可保留的稳定性取向，不建议为对齐而盲改。
- **影响评估**：`notes/STATUS.md:62` 实测 `current_speed=high-speed` 已注明是“当前接 480M Hub”下的正常结果（480Mbps Hub 本身只跑 USB2 high-speed），不能作为 SS 断链证据。真实差异在于链路最高能力声明与 TX FIFO 策略：我们向对端宣称支持 SSP Gen2（10Gbps）且未强制 `LLUCTL_FORCE_GEN1`，而原厂 `qcom,force-gen1` + `maximum-speed="super-speed"` 锁死在 5Gbps Gen1；在 DP/USB3 并发 altmode（占 2 lane）或 Gen1 线缆/延长线场景下可能增加 SS 链路训练重试。未开 `tx-fifo-resize` 对 gadget/DP 并发大吞吐略不利。非必现故障。
- **建议修法**：仅在 `sm8475-xiaomi-liuqin.dts` 的 `&usb_1_dwc3` 中补两行，无需改 C 驱动：
  `maximum-speed = "super-speed";` 与 `tx-fifo-resize;`（若硬件为 DWC31，`maximum-speed="super-speed"` 会自动触发 `core.c:1521-1531` 的 `LLUCTL_FORCE_GEN1`，覆盖原厂 `qcom,force-gen1` 效果）。

---

### 49. [P2] eUSB2 PHY: `qcom_snps_eusb2_hsphy_init` 的 PLL CPBIAS（0x58）写 0 而原厂写 0x02，且结尾多清 `CMN_CTRL_OVERRIDE_EN`（0x94 bit1）

- **编号 & 标题**：`P2-29（总序号 49）` — [P2] eUSB2 PHY: `qcom_snps_eusb2_hsphy_init` 的 PLL CPBIAS（0x58）写 0 而原厂写 0x02，且结尾多清 `CMN_CTRL_OVERRIDE_EN`（0x94 bit1）

- **原厂行为（IDA 证据）**：`phy-msm-snps-eusb2.ko` :: `msm_eusb2_phy_init@0x1750`（正常分支，非 EUD 保持分支）：`msm_eusb2_phy_power(a1, 1)`（`msm_eusb2_phy_power@0x2018` 对 `vdd` `regulator_set_load(7757)` + `set_voltage(0xd6d80=880000uV)`、`vdda12` `set_load(5905)` + `set_voltage(1200000)`）→ `msm_eusb2_repeater_reset_and_init@0x2310`（依次调 repeater `powerup`/`reset`/`init`）→ 开时钟 → `reset_control_assert` + `usleep_range(100,150)` + `deassert` → 顺序写寄存器（`msm_eusb2_write_readback@0x2444`）。其中关键 PLL 与收尾项：
  - `msm_eusb2_write_readback(a1[45], 88, 254, 2)`：即 `0x58` mask `0xfe`（`GENMASK(7,1)` `PHY_CFG_PLL_CPBIAS_CNTRL`）写 **`0x02`**（字段值 `1`）；
  - 随后 `0x60` mask `0xf0` 写 0、`0x68` 写 `0x20`/`0x01`、`0x6c` 写 `0x10`/`0x40`、`0x70` 写 0、`0x64` 写 `0x10`；
  - `msm_eusb2_parameter_override@0x25c4`：`0x7c` mask 7 写 0、mask 0x60 写 0x40、mask 0x18 写 8，`0x78` mask 0x38 写 0x18、mask 0xc0 写 0（DT 无额外调参属性时偏移 552–556 全为 0，无额外覆盖；DT `stock-runtime.dts:19643-19657` 确实只有 `qcom,vdd-voltage-level`，无参数覆盖属性）；
  - 收尾：`0x64` mask 0xc 写 0xc → `0x3c` mask 1 写 1 → `0x54` mask 2 写 2 → `0x54` mask 4 写 0 → `0x50` mask 2 写 0 → `0x64` mask 8 写 0，**不**回清 `0x94` 的 bit1（`CMN_CTRL_OVERRIDE_EN` 保持为 1）。
- **我们 7.3 现状**：
  - 实际绑定正确：mainline 驱动在 `src/ack-7.3/drivers/phy/phy-snps-eusb2.c`（不是 `phy/qualcomm/` 下的 femto-v2；`out/ack-7.3/.config:7727` `CONFIG_PHY_SNPS_EUSB2=y`）。`sm8475.dtsi:8` delete 后在 `95-107` 重定义 `usb_1_hsphy`，compatible 为 `"qcom,sm8475-snps-eusb2-phy", "qcom,sm8550-snps-eusb2-phy"`，第二项命中 `phy-snps-eusb2.c:611-612`（`.data = &sm8550_snps_eusb2_phy`，`449-453` 指定 `qcom_snps_eusb2_hsphy_init`）。`liuqin.dts:2551-2557` 提供 `vdd`/`vdda12`（与 `phy-snps-eusb2.c:150-152` 的 supply 名一致）和 `phys = <&nxp_eusb2_repeater>`（驱动 `588` 行 `devm_of_phy_optional_get` 获取 repeater，并在 `init` `464` / `set_mode` `185` 转发给它——真机 `after-ida-all-dmesg.txt` 中 `Set phy mode to usb host/device` 正来自此链路）。
  - `qcom_snps_eusb2_hsphy_init`（`phy-snps-eusb2.c:366-443`）与原厂 `msm_eusb2_phy_init` 逐条核对：其余所有写寄存器地址/mask/值（含 19.2MHz `qcom_eusb2_ref_clk_init` 的 `0x54/0x5c/0x60`、`0x68/0x6c/0x70`、5 项默认参数、`SLEEPM`/`SIDDQ`/`POR`/`SUSPEND_N` 序列）全部一致；**仅两处不同**：
    1. `phy-snps-eusb2.c:392-394` 写 `QCOM_USB_PHY_CFG_CTRL_1`（`0x58`）`PHY_CFG_PLL_CPBIAS_CNTRL_MASK`（0xfe）值为 `FIELD_PREP(..., 0x0)` = **0x00**，原厂为 **0x02**（字段值 1）；
    2. `phy-snps-eusb2.c:439-440` 在末尾清掉 `QCOM_USB_PHY_CFG0`（`0x94`）的 `CMN_CTRL_OVERRIDE_EN`（mask 2 写 0），原厂保持该位为 1（后续 UTMI 公共控制信号由软件 override 路径驱动）。
  - 电源电压/load 未在驱动内显式 `set_voltage`/`set_load`（`phy-snps-eusb2.c:460,512` 仅 `regulator_bulk_enable/disable`），但 liuqin DTS `pm8350_l5`/`pm8350c_l10` 均设了 `regulator-initial-mode = <RPMH_REGULATOR_MODE_HPM>`（`liuqin.dts:657,763`），且 stock DT `pm8350_l5` `qcom,init-voltage = <0xd6d80>`（880mV，stock `5936`），故上电默认电压与 HPM 模式实际与原厂一致。无 `.power_off` / PM runtime 空闲断电回调，USB2 L2 空闲期间 PHY 保持上电（功耗差异）。
  - EUD 调试寄存器差异（仅影响工厂 EUD 调试夹具）：`msm_eusb2_phy_probe@0x11ec` 额外映射 `eud_enable_reg`（`0x88e2000`）和 `eud_detect_reg`（`0xc276000`）（`stock-runtime.dts:19645-19646`），并在 `msm_eusb2_phy_power@0x2018` 上电时向 `eud_detect_reg` 写 `1`、下电清 `~1`（`__dsb`）；我们的 `sm8475.dtsi:98` 只映射 `reg` 大小 `0x154`，`phy-snps-eusb2.c` 不访问 EUD 区域（正常 USB 路径无需此写，仅 EUD 插拔调试检测链路未模拟）。
- **影响评估**：真机 USB2 host/device 切换及 adbd gadget 均已实测工作，非功能失效；`CPBIAS_CNTRL` 差 1 档（PLL 电荷泵偏置）与 `CMN_CTRL_OVERRIDE_EN` 是否保持 override 属模拟链路裕量差异，长时间高负载/低温/充电热插拔下可能影响 USB2 信号眼图裕量。`phy->repeater` 在本机非空（若被删掉 `phys` 属性，mainline `phy_init`/`phy_exit`/`phy_set_mode_ext` 内核对 NULL PHY 有保护，不崩）。
- **建议修法**：最小修改 `src/ack-7.3/drivers/phy/phy-snps-eusb2.c`：
  1. 将 `392-394` 行 `FIELD_PREP(PHY_CFG_PLL_CPBIAS_CNTRL_MASK, 0x0)` 改为 `FIELD_PREP(PHY_CFG_PLL_CPBIAS_CNTRL_MASK, 0x1)`（写入值即 0x02）；
  2. 删除或按 SoC 数据开关关闭 `439-440` 行的 `CMN_CTRL_OVERRIDE_EN` 清零（对齐原厂保持 `CMN_CTRL_OVERRIDE_EN=1`）；如需精确控制功耗可另加 `power_off`/`power_on` 回调，非必要不改动。

---

### 50. [P2] `msm_sharedmem`: 未打包且 DT 无 `qcom,sharedmem-uio` 节点，`/dev/uioX(rmtfs)` 缺失导致运行中的 `vendor.rmt_storage` 每次启动 mmap 失败并暂停执行

- **编号 & 标题**：`P2-30（总序号 50）` — [P2] `msm_sharedmem`: 未打包且 DT 无 `qcom,sharedmem-uio` 节点，`/dev/uioX(rmtfs)` 缺失导致运行中的 `vendor.rmt_storage` 每次启动 mmap 失败并暂停执行

- **原厂行为（IDA 证据）**：`<msm_sharedmem.ko> :: msm_sharedmem_probe@0x10e4`、`init_module@0x1574`（及同批次反编译中的 `_uio_register_device` 调用点、`setup_shared_ram_perms` 逻辑）。`init_module` 注册平台驱动；probe 读取 `IORESOURCE_MEM` 第 0 项资源、`of_property_read_variable_u32_array(..., "qcom,client-id", ...)`，并将 `uio_info->name` 直接赋值为 `resource->name`（伪代码 `*(_QWORD *)(v10 + 16) = resource_1[2]`，对应 `reg-names` 字符串），设置 `.mmap` 回调（`sharedmem_mmap`）后调用 `_uio_register_device`；当 `client_id == 1`（MPSS_RMTS）时按是否含 `qcom,vm-nav-path` 调用 `hyp_assign_phys` 把物理内存共享给 VMID `3`（MPSS/MSA）或附加 VMID `6`/`43`（NAV）并赋读写权限。原厂运行时 DT 实测节点：
  ```dts
  /soc/qcom,rmtfs_sharedmem@0 {
      compatible = "qcom,sharedmem-uio";
      reg = <0x00 0x280000>;
      reg-names = "rmtfs";
      qcom,client-id = <0x01>;   /* status 默认 okay */
  };
  ```
  原厂 `vendor.rmt_storage` 二进制（`strings` 实测）依次遍历 `/sys/class/uio`、读取 `/sys/class/uio/uio%u/name` 寻找字符串 `"rmtfs"`，随后打开 `/dev/uio%u` 并 `mmap`，mmap 失败打印 `"rmt_storage:ERR:%s: Mmap Failed for rmts (%d)...pausing execution!"`。
- **我们 7.3 现状**：`src/ack-7.3/drivers/uio/msm_sharedmem/msm_sharedmem.c:174`（`uio_register_device`）、`:168`（`info->name = clnt_res->name`）、`:194`（of_match `compatible = "qcom,sharedmem-uio"`）、`:51-83`（`hyp_assign_phys` 共享给 `VMID_MSS_MSA` 等）。`out/ack-7.3/.config:6370` 为 `CONFIG_UIO_MSM_SHAREDMEM=m` 且 `out/ack-7.3/drivers/uio/msm_sharedmem/msm_sharedmem.ko` 已编出、加载符号零缺失；但：
  - `tmpdev/desktop-ramdisk/host/hsh.c:339-417` 的 `MODS` 列表不含它，`tmpdev/ack7.3/desktop-ramdisk/` 中也没有 `msm_sharedmem.ko`；
  - 本机 DTB（由 `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:12-17` 包含的主线 dtsi 生成）经 `dtc -I dtb -O dts` 验证**没有任何 `qcom,sharedmem-uio` 节点**，因此即便把 `.ko` 单独 insmod 也只是注册一个永远匹配不到 platform device 的驱动，不会生成 `rmtfs` UIO 设备；
  - 结果在**三份独立真机 dmesg**中复现：`tmpdev/after-ida-all-dmesg.txt:1652`、`tmpdev/after-p1-01-dmesg.txt:1642`、`tmpdev/desktop-T1-dmesg.txt:1380` 均出现 `rmt_storage:ERR:main: Mmap Failed for rmts (-1)...pausing execution!`。`vendor.rmt_storage` 服务定义于 `vendor.qti.rmt_storage.rc:7-11`（`class core`、`shutdown critical`），日志 `tmpdev/ack612-first-adb-logcat.txt:198` 显示 init 仍将其记为 `[running]`（实际已 pause）。
- **影响评估**：
  - **已观察到**：每次开机启动早期 `vendor.rmt_storage` 固定报一次 `Mmap Failed for rmts` 错误并暂停执行（进程驻留但不做业务）。它不会导致桌面、相机、音频、Wi-Fi、充电或 keymaster 崩溃/重启。
  - **特定场景下才会触发的实质影响**：该接口用于基带/远程处理器（MPSS）通过共享内存通道访问 AP 侧 eMMC/UFS 存储分区（rmtfs）。liuqin（Pad 6 Pro）为 **Wi-Fi 版、无基带 Modem**，`rmt_storage` 后续依赖的远端 QMI 请求方不存在；即使修复了 UIO mmap，后续仍要面对无 MPSS 对端的 QMI/服务注册与 `hyp_assign_phys` XPU 归属问题（源码 `:76-82` 已对 `hyp_assign_phys` 失败做告警容错）。因此对当前 Wi-Fi 真机属于**可观察但无核心用户业务损失的日志/守护进程状态异常（P2）**；若未来在带基带硬件上启用 modem rmtfs，则升为 P1。
- **建议修法**（按当前 Wi-Fi 版收益/风险排序）：
  1. **首选（保持不加载模块 + 停止无效守护进程）**：继续不打包 `msm_sharedmem.ko`，在 `tmpdev/desktop-ramdisk/host/hsh.c` 处理 `minetd`/`vendor.cnd` 的同一位置（`hsh.c:759-760` 附近）增加 `run_setprop("ctl.stop", "vendor.rmt_storage")`（或相应 disable），使无 Modem 平台上每次开机必失败并暂停的守护进程不再空转，消除该 dmesg 噪音。此改动最符合当前 Route A 状态，不触碰物理内存映射与 XPU 权限。
  2. **可选替代（仅当实测需要恢复 rmtfs UIO 通道时）**：先核对 `0x280000` 这块保留内存区间在当前固件内存布局（reserved-memory / XPU）中确实空闲且归属 HLOS，再在 `&soc` 下完整嫁接上述原厂 `qcom,rmtfs_sharedmem@0` 节点（含 `reg`、`reg-names="rmtfs"`、`qcom,client-id=<1>`）；将 `out/ack-7.3/drivers/uio/msm_sharedmem/msm_sharedmem.ko` 打包并在 `hsh.c` MODS 中于 init 启动 `vendor.rmt_storage` 前加载。验收标准：`cat /sys/class/uio/uio*/name` 出现 `rmtfs`、内核日志无 `hyp_assign_phys failed`（`hyp_assign_phys is not supported!` 仅代表非虚拟化退回本地映射，可结合后续 mmap 验证），`rmt_storage` 不再打印 `Mmap Failed`。不要在未核对 `reg` 物理地址归属的情况下直接照抄 `0x280000` 上线。

---


## 三、未移植与已编未打包模块价值评估

### 3.1 24 个“未移植（小米私有/无公开源码）”模块完整定性表

下表合并 F09 的 22 个模块审计结果与剩余 2 个（`xiaomi_touch` 见 P1-01、`xm_power` 见 F08 §5.2），**24 / 24 全覆盖**：

## 一、22 模块总表
| 模块 | 暴露节点/接口（IDA 证据） | 用户态消费者证据 | 建议定性 |
| `xiaomi_touch.ko` | 统一触控抽象层：字符设备 `/dev/xiaomi-touch`（ioctl 含 LT/降噪/防抖/笔/手套/游戏模式等）+ `/sys/class/touch/touch_dev`；IDA 详见差异条目 P1-01 | 原厂专有 `vendor.xiaomi.hw.touchfeature@1.0-impl.so` 与 Lineage `NonUiNotifier` 均硬编码访问 `/dev/xiaomi-touch` | **已列 P1（P1-01）**，需按 IDA 移植适配 7.3 input/drm 框架 |
| `xm_power.ko` | `power_info_dump_func@0x10d8` / `init_module@0x12a4`：仅一个 10s 周期 `delayed_work` 遍历 `wakeup_sources` 打印日志；**不创建任何 `/dev`、`/sys`、`/proc` 节点，无导出符号被外部依赖** | 无任何用户态引用；vendor `modules.load*` 也不加载；已在 7.3 编成 `=m` | **无需打包**（纯调试打印器，不打包反而省周期日志开销；F08 §5.2 已核实源码语义一致） |
|---|---|---|---|
| `mi_thermal_interface.ko` | `init_module@0x3674` 在 thermal class 下用 `device_create(cls, NULL, 0, NULL, "thermal_message")` 和 `"power_save"` 创建两个虚拟设备，分别 `/sys/class/thermal/thermal_message/`（**24 个属性**，由 `.data+0x58` 属性表精确解出：`sconfig`、`temp_state`、`cpu_limits`、`screen_state`、`boost`、`board_sensor`、`board_sensor_temp`、`board_sensor_second_temp`、`board_sensor_other_temp`、`balance_mode`、`modem_limit`、`wifi_limit`、`flash_state`、`thermal_max_brightness`、`market_download_limit`、`board_sensor_temp_comp`、`poor_modem_limit`、`cpu_nolimit_temp`、`modem_rate`、`modem_level`、`ambient_sensor`、`ambient_sensor_temp`、`charger_temp`、`usb_online`）和 `/sys/class/thermal/power_save/`（**2 个属性**：`powersave_mode`、`power_level`）。`cpu_limits_store@0x27ac` 解析 `"cpu%u %u"` 通过 `freq_qos_update_request`（type=2=`FREQ_QOS_MAX`）限最高频；`thermal_sconfig_store@0x2918` 写 `switch_mode`。`screen_state_check@0x2270` 查 DT `thermal-screen` 节点 `panel` phandle 并调 `panel_event_notifier_register`；还注册 power_supply notifier（`usb_online`）。依赖 `panel_event_notifier.ko`（`modinfo depends`）。 | **强证据（P1）**：① `mi_thermald` 二进制含 30+ 个 `/sys/class/thermal/thermal_message/...` 及 `/sys/class/thermal/power_save/powersave_mode` 硬编码字符串；`init.mi_thermald.rc:4-12` 在 `on boot`/`on charger` 自启（被 `device/xiaomi/liuqin/init/init.target.rc:67` import），`tmpdev/ack612-first-adb-logcat.txt` 实测 `[init.svc.mi_thermald]: [running]`。② `camera.qcom.so` 访问 `board_sensor_temp`、`flash_state`；`com.qti.chi.override.so` 访问 `board_sensor_temp`（`hal-sys-dev-proc-paths.txt`）；`libqti-perfd.so` 访问 `balance_mode`、`board_sensor_temp`、`boost`；`libcamlog.so` 也读 `board_sensor_temp`。③ `init.xiaomi_sm8450.rc:21-26`（`on boot` chown 6 个属性）与 `:118-120`（`sys.boot_completed=1` 写 `/sys/devices/virtual/thermal/thermal_message/sconfig 20`）、`init.mi_perf.rc`（写 `sconfig 0`）、`init.target.rc:612`（chmod `boost` 0666）均指向该目录；sepolicy `file_contexts:68-71` 专门给 `flash_state`/`wifi_limit` 打 `sys_thermal_*` 标签（含 `/sys/devices/virtual/thermal/thermal_message/` 双路径）。 | **建议移植（P1）**，详见五段式 §二。 |
| `nanosic_driver.ko` | I2C 驱动 `compatible="nanosic,803"`（`init_module@0x25710`、`nanosic_803_probe@0x61a0`）：字符设备 **`/dev/nanodev`**（`Nanosic_chardev_register@0xd94`，`devnode` 回调 `Nanosic_chardev_devnode@0x1460` 强制设权限 0666=十进制 438）；`Nanosic_input_register@0xdd58` 注册 **4 个输入设备**：`"Xiaomi Keyboard"`、`"Xiaomi Mouse"`、`"Xiaomi Touch"`、`"Xiaomi Consumer"`（含 HID report descriptor / `Nanosic_input_hid_*`）；读 `irq_pin`、`reset_pin`、`status_pin`、`vdd_pin`、`sleep_pin`、`hall_n_pin`、`hall_s_pin` 及 `panel` phandle 并注册 `panel_event_notifier`；导出 `Nanosic_workQueue_schedule`（310 个 stock `.ko` 中 **0 个导入**）。 | 服务对象是**外接磁吸键盘保护套**（桥接芯片 Nanosic WN8030，提供键盘+触控板+鼠标），不是平板内置键盘/触控板。stock DT `stock-runtime.dts:13279` `/soc/i2c@a94000/nanosic@4c`：`reg=<0x4c>`（I2C 7 位地址 0x4c，挂在 i2c13 = QUPv3 wrapper1 SE5，无 `clock-frequency` 故默认 100kHz），`irq_pin`=gpio50(flags 0x6001)、`reset_pin`=gpio83、`status_pin`=gpio46、`vdd_pin`=gpio62、`sleep_pin`=gpio42、`hall_n_pin`=gpio10、`hall_s_pin`=gpio23、`panel=<0x6d0 0x6d1>`。**我们 7.3 DTS 已有节点**：`sm8475-xiaomi-liuqin.dts:983-1034` `keyboard@4c`（compatible `"xiaomi,liuqin-keyboard", "nanosic,wn8030"`，标准 `interrupts-extended`/`reset-gpios`/`wake-gpios`/`vdd-supply`），但**全树没有任何驱动匹配这三个 compatible**（`rg` 仅命中 DTS 自身；DTS 注释提到的 `hid-nanosic` 源文件在 `src/ack-7.3` 中并不存在），当前配件处于“有 DT 无驱动”状态。Hall gpio10/23 已由 `gpio-keys`（`SW_LID`/`SW_TABLET_MODE`，DTS:195-213）接管，与原厂功能不冲突。 | **视特定配件按需移植**（仅外接磁吸键盘保护套需要；建议按现有 DT 属性重写精简输入驱动，详见 §三-A，不要直接加载 stock 二进制或照搬其 `hall_*_pin` 逻辑）。 |
| `hardwareinfo.ko` | `compatible="xiaomi,hardware-info"` 平台驱动（`xiaomi_hardwareinfo_probe@0x14bc`）：**不是 `/proc/hardwareinfo`**！probe 分配 32KB `hardwareinfo_buff` 注册进 `msm_minidump_add_region("HARDW_INFO", ...)`，并在平台设备 `/sys/bus/platform/devices/.../` 下 `sysfs_create_group` 创建 **`hardw_info`** 属性（读：`show_xiaomi_hardw_info@0x16b4` 输出整段 `[key]: val\n` 文本；写：`set_xiaomi_hardw_info@0x16f4` 解析 `"key data"` 调 `xiaomi_hardwareinfo_register@0x112c` 去重追加）。导出 `xiaomi_hardwareinfo_register`。`modinfo depends=minidump`。 | **无任何用户态 ABI 消费者**：对 `vendor/xiaomi` 与 `device/xiaomi` 全量大小写不敏感搜索，`hardw_info`/`hardwareinfo` 无真实命中（6 个 `.so` 命中经 `strings` 核实全是 C++ 符号假阳性：`getHardwareInfo`、`AbaHardwareInfoType`、`pHardwareInfo`）；`citsensorservice` 二进制也无 `hardw_info`/`hardwareinfo` 字符串。原厂 rc 中 **0** 条 `hardwareinfo`/`hardw_info` 的 chmod/chown/write。导出符号 `xiaomi_hardwareinfo_register` 在全部 310 个 stock `.ko` 的 `nm -u` 中 **0 个导入**（stock 侧仅可能由内置驱动调用，我们 7.3 无此调用方）。DT `/soc/hardwareinfo`（`stock-runtime.dts:32539`）存在但无消费者。 | **可安全跳过**（仅 Minidump 调试记录缓冲；且依赖未加载的 `minidump` 模块，移植纯增负担）。 |
| `mmhardware_sysfs.ko` | `mmhardware_initialize_sysfs@0x1390` 执行 `kobject_create_and_add("mm_hardware", kernel_kobj->parent)`（`kernel_kobj` 的 parent 为 NULL，即创建在 **`/sys/mm_hardware`**，不是 `/sys/kernel/mm_hardware`），含 14 个属性：`adsp`、`codec`、`pa1`–`pa8`、`haptic1`、`haptic2`、`audioswitch`（读 `mm_register_show@0x10fc` 返回 `on_register` 0/1；写为空操作）。导出 `register_kobj_under_mmsysfs@0x1444`（匹配 `enum hardware_id` 置 `on_register=1`）。 | 源码**已在我们 7.3 树里且已编出 `.ko`**：`src/ack-7.3/drivers/misc/mmhardware_sysfs.c`（Kconfig `MMHARDWARE_DETECTION`，`Kconfig:648-650`），`out/ack-7.3/.config:2164` 为 `=m`，产物 `out/ack-7.3/drivers/misc/mmhardware_sysfs.ko` 存在。未加载仅因未打进 `tmpdev/ack7.3/desktop-ramdisk/` 且 `hsh.c` `MODS[]` 未列出。原厂导入 `register_kobj_under_mmsysfs` 的是 `cs35l41_dlkm`、`wcd938x_dlkm`、`spf_core_dlkm`、`fsa4480-i2c`、`qcom-hv-haptics` 等音频 `.ko`，**我们 7.3 编译出的这些音频 `.ko` 均未导入该符号**（源码中无任何调用点）。用户态 `libmmhardware.so` 含 `/sys/mm_hardware/pa6`、`pa7`、`codec`、`adsp` 字符串，但全 vendor 无任何 `.so` `DT_NEEDED` 链接它，也无 `mmsysfs_get_val`/`mmhardware_detection_val` 未定义符号导入者。当前 4×CS35L41 外放已验收正常。 | **可安全跳过**（但若想让 `/sys/mm_hardware` 目录与原厂一致，属于**零代码改动顺手打包**项：把已编出的 `mmhardware_sysfs.ko` 拷入 ramdisk 并在 `hsh.c` `MODS[]` 加一行即可；详见 §三-B）。 |
| `migt.ko` | misc 设备 **`/dev/migt`**（`migt_misc` 重定位解析 name=`"migt"`，`migt_open@0x8138` 恒返回 0）；`migt_ioctl@0x7b8c` 反汇编确认判断 `cmd & 0xff`：命令 **1**（帧渲染上报/触发 boost、更新 foreground uid 与 render pid）、**3**（`update_render_info`）、**4**（维护最多 10 个 uid 的 ceiling_users 列表），其余命令直接返回 0。proc：`/proc/migt/show_exec_buckets`（0664）及 `/proc/migt/glk/game_history_load`、`/proc/migt/glk/game_cpu_load`（`create_game_load_proc@0x9e64` 子目录字符串 `.rodata+0x3df` = `"glk"`，十进制 436=0664）。`game_load_init@0xa0e0` 注册 sysctl 表（`game_maxfreq_limit` 等）与 tracepoint `android_vh_map_util_freq`。导出 `game_load_init`、`get_gt_task`、`migt_sched_init`、`migt_sched_exit`。 | **无硬编码消费者 + 内核依赖缺失**：全 `vendor/xiaomi` 二进制/库及 `libqti-perfd.so`、`vendor.qti.hardware.perf-hal-service` 中 **0** 处引用 `/dev/migt`、`game_cpu_load`、`migt_freq`、`show_exec_buckets`、`boost_policy`。唯一引用是 Lineage `init.target.rc:536-573` 在 `post-fs-data` chmod `/dev/migt` 与 `/sys/module/migt/parameters/*`（通用 sm8450 模板语句，同文件 608-610 行还 chmod 同样不存在的 `/sys/module/metis/parameters/*`，init 失败静默忽略）。**7.3 内核符号硬缺口**：`nm -u` 显示它导入 `get_mi_task_struct`、`get_mi_user_struct`、`get_foreground_uid`、`set_foreground_app`、`mi_set_fas_req`、`in_perf_mod`、`mi_vip_task`、`register_sched_load_update_hook`、`register_mi_find_energy_efficient_cpu`、`register_mi_walt_get_indicies`、`register_oem_freq_hook`、`cluster_head` 等约 20 个符号，在 `src/ack-7.3`、310 个 stock `.ko` 及 `vendor_dlkm` 中均**无定义**（`modinfo depends=metis,sched-walt,mi_schedule`，这几个 `.ko` 不在原厂 vendor_dlkm 310 模块内）。伪代码还直接读写 `get_mi_task_struct(task)+352` 私有 task 扩展字段与 `task_struct+1480` 偏移。 | **可安全跳过**（依赖整套未移植且已随 5.10 淘汰的 MI-sched/metis/WALT 内核态子系统；我们 7.3 走主线 EAS/uclamp + `libqti-perfd.so`，普通游戏与桌面调度不依赖它）。 |
| `binder_prio.ko` | 纯 tracepoint 钩子模块，**无任何设备/proc/sysfs/netlink 节点、无导出符号**。`init_module@0x1414` 注册 3 个 tracepoint：`android_vh_binder_set_priority`（`extend_surfacefinger_binder_set_priority_handler@0x10fc`：对 `com.miui.home`、`ndroid.systemui`、`com.tencent.mm` 主线程以及 systemui 下 `wmshell.main`/`ll.splashscreen` 或 surfaceflinger 下 `passBlur` 调用 `sched_setscheduler_nocheck` 提为 RT 策略优先级 98）；`android_vh_binder_trans`（`extend_surfacefinger_binder_trans_handler@0x1304`：surfaceflinger 发起事务时写 binder 内部偏移 `a2+400 = 0x6200000001`）；`android_vh_binder_priority_skip`（`extend_skip_binder_thread_priority_from_rt_to_normal_handler@0x1394`：RT 线程跳过降优先级）。 | 无用户态消费者。且它钩的 3 个 `android_vh_binder_*` tracepoint 在 `src/ack-7.3` 中 **0 处定义**（我们 binder 是主线驱动，`binder_gki` 已由主线内置替代）。伪代码硬编码 5.10 `task_struct`（如 `comm` 在 `+1936`、`policy` 在 `+1072`）和 binder 内部结构偏移，stock 二进制在 7.3 上直接运行必然越界读写。 | **可安全跳过**（MIUI/微信 binder RT 优先级微优化；无 ABI 依赖，且所依赖的私有 tracepoint 在 7.3 不存在）。 |
| `binderinfo.ko` | `init_module@0x12a4` 调 `kobject_create_and_add("binderinfo", NULL)` 创建 **`/sys/binderinfo`** 空 kobject（无 sysfs 属性文件），注册 `android_vh_binder_transaction_init`（`binder_transaction_init_handler@0x10d8`：往私有结构 `a2[19..21]` 记录 `trace_clock_local` 起止与 pid/tid）和 `android_vh_binder_print_transaction_info`（`binder_print_transaction_info_handler@0x1120`：通过 `seq_printf` 往调用方 seq_file 追加 `"MIUI%s: from %5d:%5d to %5d:%5d context:%s code:%3d duration:... s\n"`）。无导出符号。 | 纯 binder 事务耗时 debug 打印增强，供调试时 dump binder 事务使用。7.3 `src/ack-7.3` 中 **0** 处存在 `android_vh_binder_transaction_init` / `android_vh_binder_print_transaction_info` tracepoint（主线 binder 无此小米定制钩子）。无任何用户态守护或 HAL 依赖其格式串。 | **可安全跳过**（纯调试日志增强，且私有 tracepoint 不存在）。 |
| `cameralog.ko` | 字符设备 **`/dev/camlog`**（`init_module@0x1868`：`__register_chrdev(0,0,256,"camlog",...)` + `class_create("camlog")` + `device_create(..., "camlog")`，`.rodata+0x8b` 已核实为 `"camlog"`）。fops：`cameralog_read@0x1194`（读单一全局字符串缓冲并清零）、`cameralog_write@0x129c`（`copy_from_user` 写入该缓冲并 wakeup）、`cameralog_poll`、`cameralog_open@0x140c`；`cameralog_ioctl@0x13dc` 仅 `printk` 后恒返回 0（空桩）。导出 `camlog_send_message`（310 个 stock `.ko` 中 **0 个导入**，含 `camera.ko` 也不导入）。 | 原厂 `init.xiaomi_sm8450.rc:76` 有 `chmod 0666 /dev/camlog`。用户态 `libcamlog.so`（含 `camlogOpenLib`、`send_message_to_mqs`、`/dev/camlog` 字符串）被 `camera.qcom.so`、`com.qti.chi.override.so`、`libmialgoengine.so` 等链接，用于向 MQS 发送相机 `[Performance]`/`[HighTemp]` 诊断日志。**但真机已验收在我们未加载 `cameralog.ko` 的情况下相机 50MP/20MP 30fps 预览与 JPEG 拍照正常**，dmesg/logcat 无 camlog 相关崩溃/异常，说明 `libcamlog` 对 open 失败做了优雅降级。缺失仅损失可选 MQS 诊断日志通道。 | **可安全跳过**（非必需相机 ABI，仅小米 MQS 诊断日志收集旁路；若未来只为消除 `/dev/camlog` open 失败，可用 ~80 行 misc/char 桩满足 open/write 丢弃即可，但无必要）。 |
| `cpq.ko` | **块层 I/O 调度器（不是网络 `cnd` 模块！纠正矩阵/简报的猜测）**：`init_module@0x36c4` 仅 `elv_register(&iosched_cpq_mq)`。ELF 重定位确认 `iosched_cpq_mq` 的 `elevator_name` 与 `elevator_alias` 均指向 `.rodata+0x96 = "cpq"`（`modinfo alias=cpq-iosched`、`description=COQ IO scheduler`）。基于 blk-mq 的 3 优先级组（fore/back/background）+ slice hrtimer + aging 调度器（`cpq_init_sched@0x13a0` 默认值、`cpq_dispatch_request@0x20b8`）。sysfs 接口为标准的 `/sys/block/<dev>/queue/iosched/` 下 `cpq_async_depth` 等 13 组 show/store（`read_expire`、`write_expire`、`back_timeout`、`fore_timeout`、`fifo_batch`、`prio_aging_expire`、`io_threshold`、`slice_idle`、`front_merges`、`writes_starved`、`cpq_log` 等）。 | `init.qti.kernel.rc:91-101` 明确给所有 `/sys/block/sd[a-h]/queue/scheduler` 写入 **`bfq`**（以及 mmcblk 写 `bfq`），没有任何 rc/prop/cmdline 把调度器设为 `cpq`。全 `vendor/xiaomi` 和 `device/xiaomi` 无 `cpq` 用户态配置。7.3 blk-mq elevator 内部 API 相对 5.10 已演进，移植需重写适配。 | **可安全跳过**（非默认块 I/O 调度器，init 脚本主动选择 `bfq`/默认调度器，UFS 工作正常）。 |
| `mi_freqwdg.ko` | 频率 QoS 看门狗/调试模块：`init_module@0x87b4` 注册 3 个 GKI tracepoint `android_vh_freq_qos_add_request` / `update_request` / `remove_request`（这 3 个在 7.3 `kernel/power/qos.c` 存在），创建两个 `/proc` 根目录文件：`/proc/show_mi_freq_qos`（`freq_qos_debug_show@0x7f5c`）和 `/proc/show_bfreq_stat`（`bfreq_stat_show@0x856c`），权限均为十进制 436（0664）。模块参数 `fqos_enable`（位于 `.bss+0`，**默认 0 关闭**）、`fqos_wdg_timeout`（`.bss+4`，默认 0）、`fqos_debug`。导出 `fqos_wdg_update_bite_timeout`（310 个 stock `.ko` **0 导入**，`migt` 也不导入）。 | 全 `vendor/xiaomi` 与 `device/xiaomi` 二进制/rc 中 **0** 处引用 `show_mi_freq_qos`、`show_bfreq_stat`、`fqos_wdg`。且 `freq_qos_debug_show` 直接按 5.10 `cpufreq_policy`/`freq_qos_request` 硬编码偏移（`+272`、`+300`）遍历链表并匹配自定义魔数 `2882395322`（`0xABCDABBA`）字段，主线 7.3 的 `struct freq_qos_request` 并无该自定义 tag，直接移植展示逻辑会读到错误字段。默认未启用、纯调试观测用途。 | **可安全跳过**（默认关闭的调试看门狗，无消费者，且解析 5.10 私有 `freq_qos` 内部布局）。 |
| `mi_mempool.ko` | `mi_mempool_init@0x3164` 创建 `/sys/kernel/mi_mempool/`（`kobject_create_and_add("mi_mempool", kernel_kobj)`），属性含 `config`（`config_store@0x2210`）、`general_stat_info`（`general_stat_info_show@0x229c`）、`process_use_count`、`direct_relcaim_threshold_mb`；为 `com.miui.home`、`com.android.systemui`、`system_server`、`surfaceflinger`、`composer` 等白名单进程预留 4 组 order 页池（后台 kthread `mi_mempool` 补充水位）。**关键**：`init` 依次注册 `android_vh_alloc_pages_reclaim_bypass`、`android_vh_alloc_pages_failure_bypass`、`android_vh_mmput` 三个 tracepoint，**任何一个注册失败即回滚释放全部资源并返回 -1 导致 insmod 失败**（伪代码显式分支）。 | 这 3 个 `android_vh_alloc_pages_*` / `android_vh_mmput` tracepoint 在 `src/ack-7.3` 中 **0 处存在**（小米 5.10 私有内存管理 vendor hook，非 GKI 标准钩子）。全 `vendor/xiaomi` 与 `device/xiaomi` 中 **0** 处引用 `/sys/kernel/mi_mempool` 或 `mi_mempool`。属于内核内存预留调优，无用户态 ABI 消费；强行移植反而可能锁死大量页内存。 | **可安全跳过**（依赖 7.3 不存在的私有 mm tracepoint 导致模块自废 init，且无用户态配置者）。 |
| `millet_core.ko` | Netlink 内核套接字协议号 **30**（自定义 `NETLINK_MILLET=30`，`init_module@0x3384` 调 `_netlink_kernel_create(&init_net, 30, ...)`）；proc 目录 `/proc/millet/` 下 `millet_stat`（0644，`millet_stat_show`/`write`）与 `version`（0644，`millet_version_show`）。私有消息协议：头内 magic 常量 `2882395322`（`0xABCDABBA`）与 `305402420`（`0x12345674`）（`recv_handler@0x28e4` 强校验，不符则丢弃打印）；子模块槽位 1–6（1=sig、2=binder、3=binder_st、5=pkg、6=hs），支持 handshake（type 1）与回调派发（type 3），`millet_sendto_user@0x223c` 用 `netlink_unicast` 发给用户态 pid。导出 `millet_sendmsg`、`millet_sendto_user`、`register_millet_hook` 等 9 个符号。 | HyperOS `system_ext` 分区确实存在 `/system_ext/etc/init/init.milletmonitor.rc`（`tmpdev/stage2-pid1-kstream.log` 记录 init 解析该文件；`after-p1-01-dmesg.txt:25.24` 记录 `sys.millet.monitor=1` 触发启动 `millet_binder` 服务）。但：① `millet_core` 本身不依赖 `binder_gki`，可纯软件移植，但**单独移植它没有任何内部模块挂接就只是一个空 Netlink 回声通道**；② 实测 `sensors1-dmesg.txt` / `desktop-T1-dmesg.txt` / `after-p1-01-dmesg.txt` 中 `millet_monitor` 打印 `millet start!` 后**无 crash、无退出重启、无 tombstone**（全日志检索 `Service.*millet.*exited` 为 0），HyperOS 桌面已验收正常运行；最新 `tmpdev/last-dmesg.txt` 0 条 millet 记录。App 冻结由 Android/7.3 主线 cgroup v2 freezer 承担。 | **可安全跳过**（详见下方 millet 套件统一说明；不建议仅为陪跑空壳而去开 Netlink 30 口，除非后续专门做 MIUI 墓碑对齐）。 |
| `millet_binder.ko` | `init_module@0x2034` 调 **`oem_register_binder_hook(v3)`**（注册 `mi_binder_trans_hook@0x1650`、`mi_binder_wait4_hook`、`mi_binder_overflow_hook`、`mi_binder_reply_hook` 4 个 binder 事务钩子），并向 `millet_core` 注册槽位 2 和 3（`binder_sendmsg@0x113c` 在进程冻结或 binder flag `0x10000`/`0x200000` 等条件下把 binder 事务参数经 `millet_sendto_user` 上报用户态）。`modinfo depends=millet_core,binder_gki`；`binder_gki.ko` 反向导入 `millet_binder_switch`、`millet_debug`。无自建 `/dev` 节点，完全靠 binder 内部钩子 + Netlink 30。 | 7.3 中 `oem_register_binder_hook` **0 处定义**；`binder_gki.ko` 在 `STOCK-310-KO-MATRIX.md:52` 已被定性为 **“🔄 内置替代 (=y) mainline 7.3 android binder，由主线接管”**。`binder_sendmsg` 与 `mi_binder_trans_hook` 大量直接读写 `task_struct+1416`、`task+2400`、`task+1912` 以及 5.10 binder 私有结构字段，在 7.3 上强行运行会破坏内存。用户态对应 `init.milletmonitor.rc` 的 `millet_binder`（`millet_monitor` 进程），实测无内核端时静默空转不崩溃。 | **可安全跳过**（与 `binder_gki` 强绑定，已被主线 binder 替代；冻结 App 由主线 freezer 负责）。 |
| `millet_pkg.ko` | `init_module@0x1784` 注册 4 个 IPv4/IPv6 netfilter hook（`nf_register_net_hooks(&init_net, &pkg_nf_ops, 4)`），并向 `millet_core` 注册槽位 5。`pkg_ip4_in@0x1360` 检查 TCP(proto 6) 包，读取 `sk` 内部偏移（`v4+648`、`+132` 等 5.10 `sock`/`inet` 偏移）取 UID，匹配用户态通过 `pkg_recv_hook@0x11c0` 下发的 64 槽位 `uid_rec[]` 列表后清位并上报 millet Netlink；`pkg_stat_show` 输出统计。无独立 `/dev` 节点，配置来自 Netlink 30 用户态守护。 | 仅 `millet_core` 用户态 `millet_pkg`（`init.milletmonitor.rc` 拉起的 `millet_monitor` 实例）通过 Netlink 30 配置它；无独立字符/proc 配置入口（`millet_pkg` 的 proc 统计由核心 proc 或内部表管理），且 `sk` 结构偏移硬编码自 5.10。无内核模块时该守护实测静默空转，不影响正常 Wi-Fi 网络与应用通信（Android 原生网络策略/UID 路由正常）。 | **可安全跳过**（依附 `millet_core` + Netlink 30 专用守护的空转子模块，5.10 sock 偏移硬编码）。 |
| `millet_sig.ko` | 向 `millet_core` 注册槽位 1（`init_module@0x1320`），并注册 GKI tracepoint `android_vh_do_send_sig_info`（`millet_sig@0x10d8`：匹配信号掩码 `0x8248` 即信号 {3, 6, 9, 15} = SIGQUIT/SIGABRT/SIGKILL/SIGTERM；该 tracepoint 在 7.3 `src/ack-7.3/kernel/signal.c:1305` 存在）。`signals_sendmsg@0x1180` 通过读取 `task_struct` 硬编码偏移（`+1484`、`+68` flags、`+2400`、`+1416` 等）判断目标进程冻结状态并经 Netlink 上报。导出 `millet_sig`（0 外部 stock `.ko` 导入）。 | 无自建用户节点；完全受 Netlink 30 上用户态 millet 控制端驱动。虽然信号 tracepoint 在 7.3 存在，但其判断逻辑重度依赖 5.10 `task_struct` 布局偏移（`+1416`/`+2400` 在 7.3 已不是原字段），且用户态控制端在无核心时本就空转。 | **可安全跳过**（依附 Netlink 30 守护且硬编码 5.10 `task_struct` 偏移）。 |
| `millet_hs.ko` | `init_module@0x1244` 仅向 `millet_core` 注册槽位 6（`hs_recv_hook@0x10fc` 调 `millet_sendmsg(6, current, ...)`，`hs_sendmsg` 回发 Netlink 消息），`modinfo depends=millet_core`。无独立节点、无导出符号（仅 `init_module`/`cleanup_module` 可见）。 | 纯依附 `millet_core` Netlink 30 通道的内部子模块（hs = handshake/keepalive 状态上报），没有任何独立用户态入口，脱离 `millet_core` 和 MIUI 专用守护毫无意义。 | **可安全跳过**。 |
| `millet_oem_cgroup.ko` | 不通过 `millet_core` Netlink 通信，也不建节点。`init_module@0x12a4` 直接向**内核全局固定地址/全局函数指针槽位**（Hex-Rays 显示为 `MEMORY[0x1A68]`、`MEMORY[0x1A70]` 等）写入 `millet_can_attach`、`freezer_can_attach`（`@0x1170` 保存并链式调用原 `off_50` 指针）、`freezer_cancel_attach` 回调——即运行时打补丁替换 5.10 cgroup freezer 子系统的 `can_attach`/`cancel_attach` 函数指针。`millet_can_attach@0x10a8` 逻辑：若非当前线程、uid != 1000、且无 `CAP_SYS_NICE`(21) 权限则打印 Permission 并返回非 0 拒绝 attach。 | 无用户态节点，靠直接篡改内核 `cgroup`/`freezer` 全局 ops 指针生效。在 7.3 中 cgroup freezer 已演进为 v2 `cgroup.freeze` 为主，5.10 全局符号地址在 7.3 完全不同——**stock 二进制在 7.3 加载即往错误地址写函数指针，属于确定性内存破坏**；源码级修改 7.3 cgroup 核心去拦截 freezer attach 既无必要也不安全。实测未加载它系统正常运行。 | **可安全跳过**（硬编码改写 5.10 内核全局 ops 指针，二进制加载高危，主线 freezer 已覆盖需求）。 |
| `minet.ko` | Generic Netlink family 名 **`minet_genl`**（结构内联 name 字节解出），多播组名 **`minet_event`**（`minet_nl_init@0x2b28` 注册）。`init_module@0x29d4` 注册 4 个 IPv4/IPv6 netfilter hook（`hook4@0x1f84`/`hook6`）按 socket UID 统计指定 App 的 TCP/UDP 流，起 kthread `minet_thread` 通过 `netlink_unicast`/`netlink_broadcast` 周期上报；genl 命令 `minet_nl_cmd_set` 接收用户态下发的监控 UID/规则；模块参数 `minet_uid`（默认监控 app uid）。`modinfo alias=rtnl-link-minet`（仅模块别名，未注册 `rtnl_link` ops）。无字符设备。 | 控制器是 MIUI 的 `minetd` / `minet` HAL。证据：① `hsh.c:759` **主动执行 `ctl.stop minetd`**，SHARED-BRIEF §1 明确指示“被我们主动停掉的服务（如……`minet`）不要报成‘原厂模块缺失导致故障’”。② Lineage `device/xiaomi/liuqin/configs/vintf/framework_matrix_xiaomi.xml:1749-1753` 与 `:2276-2280` 声明的 `vendor.xiaomi.aidl.minet` / `hidl.minet` 均为 **`optional="true"`**；原厂 `vendor/xiaomi` 下不存在 `minet` HAL service 二进制或 `minetd` 的 rc 服务（`find` 与 rc 全文检索均无），`cnd` 二进制 strings 也无 `minet`/`minet_genl` 引用。Wi-Fi 数据面实测 2401.9 Mbps 完全正常。 | **可安全跳过**（控制器 `minetd` 被我们主动停掉，且 minet HAL 为 VINTF optional、在 vendor 中无实现，主数据通路不依赖它）。 |
| `miwill.ko` | 小米多链路聚合虚拟网卡/双通道模块（Dual-band 2.4G+5G / Wi-Fi 链路加速）：`init_module@0x7f70` 注册 netdevice notifier 和 `rtnl_link_register(&miwill_link_ops)`（kind = `"miwill"`，`miwill_dev_init@0x3b54` 等），虚拟接口命名格式 `"miw_oem%d"`（`alloc_netdev_mqs`）。Generic Netlink family 名 **`miwill_genl`**，多播组 **`miwill_event`**（`miwill_nl_init@0x80cc`），支持 `options_set`/`options_get` 设置 `port_24g`、`port_5g`、`enable`、`mode`、`gw_addr` 等；内嵌一份 `minet` 流统计副本（`hook4@0x7430`）和自定义 L2 帧聚合/复制收发逻辑（`miwill_handle_frame`、`miwill_pass_transmit`）。导出 `miwill_mode_register`/`unregister`、`miwill_change_mode` 等 7 个符号（供 `miwill_mode_redudancy` 调用）。 | VINTF `framework_matrix_xiaomi.xml:1757` 与 `:2284` 的 `vendor.xiaomi.aidl.miwill`/`hidl.miwill` 均为 **`optional="true"`**；全 `vendor/xiaomi`（排除 `.ko`/`modules.*`）对 `miwill` 字符串 **0 文件命中**（无 HAL service、无库引用）；原厂 `vendor` rc 中无 miwill 服务；`hsh` 停掉了 `minetd` 和 `vendor.cnd`。平板为 Wi-Fi 版，无双链路聚合控制端，普通 Wi-Fi STA 不依赖 `miwill` 虚拟接口。 | **可安全跳过**（双链路加速/聚合可选特性，VINTF optional 且 vendor 无消费者实现）。 |
| `miwill_mode_redudancy.ko` | `miwill` 的一个模式插件：`init_module@0x9914` 只调 `miwill_mode_register(&red_mode)`，模式名为 `"redudancy"`（原厂拼写如此）。`red_init@0x9460` 清零 4 块各 8KB 的去重 bitmap（`dupi_bitmap1..4`）并启动周期 timer（`timer_callback@0x9340`，+62 jiffies 重排）清理过期位图，供冗余双发模式做重复包去重。`depends=miwill`，导入 `miwill_mode_register`/`unregister`、`miwill_modeop_port_enter`。无独立用户态节点。 | 100% 依附 `miwill.ko` 的模式子模块；`miwill` 已因无用户态消费者判定跳过，此模块单独加载毫无意义（也无法脱离 `miwill` 符号独立加载）。 | **可安全跳过**（`miwill` 附属插件，随 `miwill` 一并跳过）。 |
| `miicmpfilter.ko` | Generic Netlink family 名 **`icmp_unreach`**（`imcp_unreach_genl_family` 内联 name 解出，注意源码变量名拼写为 `imcp_`），多播组名 **`events`**。`init_module@0x12dc` 只注册 genl family；netfilter IPv4 hook 由 genl open/close（`icmp_unreach_genl_open@0x15bc`/`close`，经 `register_net_hook`/`unregister_net_hook`）按需注册。`hook_func@0x10e8` 检查入包接口名 `wlan0`/`wlan1` 且 IP proto==1、ICMP type==3（Destination Unreachable）时，`send_nl_msg@0x13ac` 组播发送属性 `nla type=1(u16 code)`、`type=2(不可达 IPv4 字符串 %pI4)`、`type=3(接口名)` 到组 `events`。无字符/proc 节点。 | 全 `vendor/xiaomi`、Lineage `device/xiaomi`、`frameworks`、`packages`、`system`（Java/C++/rc/sepolicy）中检索 `icmp_unreach`、`imcp_unreach`、`miicmpfilter` 均 **0 命中**（消费者属于 MIUI system 侧框架私有代码，AOSP/Lineage 标准 ConnectivityService 不监听该 genl family）。当前 Wi-Fi 连接与网络验证均正常，缺失仅少一个可选 ICMP Unreach 事件通知旁路。 | **可安全跳过**（仅 `wlan0`/`wlan1` ICMP type 3 事件的 genl 组播旁路，AOSP/Lineage 框架无消费者）。 |
| `sla.ko` | 链路/VoIP 流量统计采集器（`#### %s in version V 3.0` `sla_static_collector_init`）：注册 2 个 IPv4 netfilter hook（`init_module@0x3f34`）。proc 目录 **`/proc/sla/`**：`config`（0644，`config_file_write@0x2a10` 解析 ASCII 命令：`iface=<网卡>`、`enable=0/1`、`rate_on=0/1`、`ports=<逗号分隔端口列表>`、`reset_traffic=1`、`hash_print`、`hash_clear`、`max_size=<n>`、`limit_time=<n>`、`voip_enable=0/1`、`voip_uid=<uid>`）、`sla_voip_state`（0644，`sla_voip_file_read@0x3d20` 读出 `"<state>,<flags>"` 后清零状态）；启用接口后动态挂接带 `mmap`(`remap_pfn_range`)/`stats_read` 的统计节点。无导出符号、无字符设备。 | 由双通道/网络加速的用户态采集端（MIUI 链路加速框架/`minetd` 体系）写 `/proc/sla/config` 并轮询/mmap 统计。全 `vendor/xiaomi` 二进制与 rc 中 **0** 处出现 `/proc/sla`、`sla_voip_state`；`minetd` 已被 `hsh` 主动停掉，`cnd` 亦已停掉。缺失只影响可选 VoIP/链路统计加速特性，不影响普通 VoIP 或 Wi-Fi 上网。 | **可安全跳过**（依附已停掉的加速/监控守护链路的可选统计采集器，无现存用户态消费者）。 |

### 关于 6 个 `millet_*` 模块的统一补充说明（避免误读“millet 服务在运行”）

- 用户态守护**确实存在**：它们不在 `vendor/xiaomi`，而是在 HyperOS `system_ext` 的 `/system_ext/etc/init/init.milletmonitor.rc`，由属性 `sys.millet.monitor=1` 触发启动 `millet_binder`、`millet_pkg`、`millet_sig` 三个 service（二进制均为 `millet_monitor`，SELinux domain `u:r:millet:s0`，尝试设置 `ro.millet.netlink` 属性）。`hsh` 确实没有停它们（只停了 `minetd` 和 `vendor.cnd`）。
- 但没有内核 `.ko` 时它们**不构成故障**：多份实测 dmesg（`sensors1-dmesg.txt`、`after-p1-01-dmesg.txt`、`desktop-T1-dmesg.txt`）显示它们打印 `millet_monitor: millet start!` 后即驻留/空转，**没有退出重启循环、没有 SIGABRT/崩溃 tombstone、没有阻塞 Android boot**；我们验收的 HyperOS 3 完整桌面正是在缺失全部 6 个模块的状态下稳定运行的。
- **严禁直接拿 stock `.ko` 到 7.3 上试加载**：`millet_binder` 依赖已被主线替代的 `binder_gki`/`oem_register_binder_hook`；`millet_sig`、`millet_pkg` 使用 5.10 `task_struct`/`sock` 裸偏移；`millet_oem_cgroup` 直接往 5.10 内核全局指针槽位写地址。若在 7.3 强行 insmod 这些二进制，会立即发生越界写/内核数据损坏（P0 级人为风险）。
- 若未来某天确实要消除 `millet_monitor` 空转并支持 MIUI 原生墓碑策略，**唯一合理的技术路线**是仅按源码重写 `millet_core`（纯 Netlink 30 + `/proc/millet/{millet_stat,version}` + magic `0xABCDABBA`/`0x12345674` 帧协议，约 300 行）以及可选的 `millet_pkg`/`millet_sig`（全部改用 `task_pid_nr`、`from_kuid(current_user_ns(), ...)`、`sk->sk_daddr`/`sk_fullsock` 等 7.3 标准 API 而非裸偏移），而**永远不要**移植 `millet_binder`（需整套 `binder_gki`）和 `millet_oem_cgroup`（需改 cgroup 核心）。当前无此必要性，全部归入“可安全跳过”。

---

#### 按需/零成本候选的实现要点（F09 规格摘要）

## 三、按需/零成本移植候选的关键实现规格摘要

### A. `nanosic_driver.ko` —— 外接磁吸键盘保护套（Nanosic WN8030 桥）按需移植规格

1. **配件属性定性**：它是外接磁吸键盘保护套的 **MCU/桥接芯片**（提供键盘按键 + 触控板 + 鼠标 + Consumer 媒体键四路 HID 输入），**不是平板内置触控板**（平板本体无内置键盘触控板）。不装键盘配件时整机所有核心功能均不受影响；且即使装了保护套，盖板霍尔开关 `SW_LID` 和合盖平板模式 `SW_TABLET_MODE` 也已由 `gpio-keys` 独立工作。
2. **当前 7.3 DT 与驱动缺口（移植时的关键陷阱）**：
   - 我们 `sm8475-xiaomi-liuqin.dts:983-1034` 已经有 `&i2c13` 下的 `keyboard@4c` 节点，`compatible = "xiaomi,liuqin-keyboard", "nanosic,wn8030"`，使用的是**标准 DT 属性**（`interrupts-extended` gpio50 data 上升沿 + gpio46 wakeup、`interrupt-names = "data", "wakeup"`、`vdd-supply = <&keyboard_vdd_regulator>`、`reset-gpios = <&tlmm 83 GPIO_ACTIVE_LOW>`、`wake-gpios = <&tlmm 42 GPIO_ACTIVE_HIGH>`）。
   - **但全树没有驱动匹配该 compatible**（`rg` 仅命中 DTS 自身；DTS 注释提到的 `hid-nanosic` 源码并不在 `src/ack-7.3` 内，说明此前只写了 DT 和规划、驱动尚未落地）。
   - **不要直接拿 stock `nanosic_driver.ko` 二进制来用**：① 二进制匹配 `"nanosic,803"`，不匹配我们节点的 `compatible`（`nanosic,803` vs `nanosic,wn8030` 字符串不同）；② 它用 `of_get_named_gpio_flags` 读 `irq_pin`/`reset_pin`/`status_pin`/`vdd_pin`/`sleep_pin`/`hall_n_pin`/`hall_s_pin` 自定义属性，我们的 DT 根本没这些属性名，probe 会失败；③ 它还会 `of_parse_phandle("panel")` 强制检查面板并监听 DRM notifier；④ 它的 `hall_n_pin`(gpio10)/`hall_s_pin`(gpio23) 会与我们已经占用这两个脚的 `gpio-keys` **冲突返回 `-EBUSY`**（我们 DTS 注释 1024-1030 行已明确指出这一点）。此外它用 5.10 I2C/HID API（`of_get_named_gpio_flags` 等在 7.3 已移除/废弃）。
3. **若用户需要磁吸键盘配件，推荐最小安全实现路线**：
   - **路线 1（推荐，干净且适配现有 DT）**：在 `drivers/input/`（或 `drivers/i2c/` + HID）新写一个 ~500 行的 7.3 驱动，`of_match_table` 匹配 `"xiaomi,liuqin-keyboard"`（和 `"nanosic,wn8030"`、`"nanosic,803"`）。直接复用现有 DT 属性：`gpiod_get_optional("reset")`、`gpiod_get_optional("wake")`、`devm_regulator_get("vdd")`、用 DT 已有的 `"data"` 中断（`platform_get_irq_byname` / I2C client irq）与 `"wakeup"` 中断（`dev_pm_set_wake_irq`）。按原厂协议（见下）做 I2C 读写并注册 **4 个 input device**（`"Xiaomi Keyboard"`、`"Xiaomi Mouse"`、`"Xiaomi Touch"`、`"Xiaomi Consumer"`），通过标准 input subsystem 上报按键/触控/鼠标事件（这样 **Android/Lineage 与 HyperOS 都能直接识别为标准键盘触控板，不需要 `/dev/nanodev` 用户态守护**）。**不要**在驱动里再申请 gpio10/gpio23（留给 `gpio-keys`）。`compatible` 匹配后 `hsh` 只需 insmod 该模块即可自动 probe（建议加入 `hsh` `MODS[]`）。
   - **路线 2（次选，折中省事）**：若走 HID-over-I2C 路线，可将桥片上电/复位时序（vdd gpio62 -> reset gpio83 拉低延时释放 -> sleep/wake gpio42 拉高 -> 读版本 `Nanosic_i2c_read_version`）封装好，复用 7.3 已有 `i2c-hid` 框架（需在 DT 补 `hid-desc-reg` 等寄存器描述，须先从原厂 `Nanosic_input_hid_parse` / `HID_KeyboardReportDescriptor` 常量确认 HID 描述符寄存器偏移，故工作量未必小于路线 1）。
4. **已从 IDA/DT 核实的硬件参数与协议线索**（供需要实现路线 1 时直接使用）：
   - 总线：I2C 地址 **0x4c**（7 位），总线 `i2c@a94000`（`i2c13`，QUPv3 wrapper1 SE5），速率 **100 kHz**（vendor 无 `clock-frequency`，geni 默认 100k）。核心读写函数：`Nanosic_i2c_read`(`@0xab40`)、`Nanosic_i2c_write`(`@0xaefc`)、`Nanosic_i2c_read_version`(`@0xbd5c`)；支持 workqueue 延迟读取（`Nanosic_workQueue_schedule`）与 cache 队列（`Nanosic_cache_insert`/`Nanosic_cache_expire`）。
   - GPIO 电平语义（与原厂 DT 一一对应，已在我们 DTS 注释中交叉验证）：`irq_pin`=gpio50（数据就绪中断，上升沿有效；原厂 `irq_flags` 传 `0x6001`）；`status_pin`=gpio46（唤醒/状态线，上升沿唤醒）；`reset_pin`=gpio83（低有效复位）；`vdd_pin`=gpio62（供电使能，我们已建 `keyboard_vdd_regulator`）；`sleep_pin`=gpio42（**高电平 = 唤醒/保持运行**，低电平允许休眠——原厂函数名 `Nanosic_GPIO_sleep(true)` 实际语义是唤醒，反逻辑极易写反）。
   - 字符设备 `/dev/nanodev`：仅用于 Xiaomi 专有键盘配置/升级守护（`Nanosic_chardev_client_write`/`read` 大缓冲交互），**纯键盘/触控输入功能不依赖它**；普通输入只需注册上述 4 个 input device（`Nanosic_input_register@0xdd58` 中的 `gKeyboardDevice`/`gMouseDevice`/`gTouchDevice`/`gConsumerDevice` 名称与 `HID_KeyboardReportDescriptor` 常量已在 `.rodata` 中，可继续用 IDA `decompile Nanosic_input_create` 和 dump `.rodata` 提取完整 4 套 HID report descriptor 后直接喂给 7.3 `hid_input_report` 或自建 input 映射）。7.3 已有 `panel_event_notifier`（`PANEL_EVENT_NOTIFIER_CLIENT_KEYBOARD` 枚举值 7）可用于灭屏挂起 MCU。

### B. `mmhardware_sysfs.ko` —— 已在树编过，仅需打包加载的零成本项（可选）

- 矩阵写“已在树里编过”是准确的：`src/ack-7.3/drivers/misc/mmhardware_sysfs.c` 与 `include/linux/mmhardware_sysfs.h` 都在，`Kconfig:648` `config MMHARDWARE_DETECTION` 在 `out/ack-7.3/.config:2164` 为 `=m`，`out/ack-7.3/drivers/misc/mmhardware_sysfs.ko` 已生成，只是没拷进 ramdisk 也没进 `hsh.c` 列表。
- **源码与原厂一致性核对结果**：路径与属性名完全一致——我们源码 `mmhardware_sysfs.c:140` 用 `kobject_create_and_add(MM_HARDWARE_SYSFS_ROOT_FOLDER, kernel_kobj->parent)`，`MM_HARDWARE_SYSFS_ROOT_FOLDER` = `"mm_hardware"`，`kernel_kobj->parent` 为 NULL，与原厂 `mmhardware_initialize_sysfs@0x1390` 伪代码（`kobject_create_and_add("mm_hardware", kernel_kobj+24 即 parent)`）相同，落在 **`/sys/mm_hardware`**（与 `libmmhardware.so` 的 `/sys/mm_hardware/pa6` 等路径吻合，不是 `/sys/kernel/mm_hardware`）；14 个属性名 `adsp`/`codec`/`pa1..pa8`/`haptic1`/`haptic2`/`audioswitch`（`mmhardware_sysfs.c:103-115`）和返回 0/1 的 show 逻辑（`:13-95`）均与原厂一致。导出 `register_kobj_under_mmsysfs`（`mmhardware_sysfs.c:157-193`）与原厂 `register_kobj_under_mmsysfs@0x1444` 逻辑（查表、未知名返回 -3、已注册返回 -4、成功置 `on_register=1` 返回 0）一致。
- **为什么不是必须加载**：我们 7.3 的音频驱动源码中没有任何地方调用 `register_kobj_under_mmsysfs`（所以 7.3 的 `cs35l41_dlkm.ko` 等 `.ko` 都不导入该符号），即使加载了模块，这 14 个文件也只是静态地显示 `0`。同时全 vendor 没有任何 `.so` 链接 `libmmhardware.so`。加载它没有坏处（模块仅 ~18KB 小模块、无后台线程），若追求目录外观对齐原厂可以顺手打包加载，不加载也完全安全。

---

### 3.2 42 个“已编未打包”模块供给侧与用户态需求核对

#### 用户态真实需求侧关键结论（纠正直觉误区）

1. **温控守护跑的是 `mi_thermald`，不是 `thermal-engine`**：原厂 `init_thermal-engine-v2.rc` 已整体 `#` 注释禁用，`vendor/xiaomi` 下无 `thermal-engine` 二进制；`init.mi_thermald.rc` 在 `on boot`/`on charger` 拉起 `mi_thermald`（logcat 实测 `[init.svc.mi_thermald]: [running]`）。`mi_thermald` 主要读写主线 thermal_zone/cpufreq/kgl 节点与 `thermal_message/*`（后者缺失已列 P1-17），不依赖下表绝大多数温控 `.ko`。
2. **性能 HAL `perf-hal-2-3` 运行中，但原厂根本没有 `/dev/msm_performance` 节点**：`msm_performance.ko` 只建 `/sys/kernel/msm_performance/...`（IDA `init_module@0x99a4`），而运行中的 `libqti-perfd.so` 与 1025 个专有 `.so`/bin 中 0 个引用该 sysfs 路径；内置 `msm_kgsl` 在 `CONFIG_MSM_PERFORMANCE` 未开时走头文件空桩不引用其符号。
3. **`perf_helper.ko` 是唯一“零 DT/零依赖、有运行中 HAL 软引用”的可选打包项**：`libqti-perfd.so` 会打开 `/proc/perflock_records` 与 `/proc/kswapd_pid`，但 fd < 1 / open 失败时**静默跳过、不报错不影响 perflock**；且原厂 `modules.list.second_stage` 和两个 `modules.load` 也都不自动加载它。可打包补齐，不算缺陷。
4. **多条模块单独 `insmod` 必失败（符号未解析）或无 DT 匹配（probe 不执行）**：F11 已用 `nm -u` 对照 `vmlinux` + 56 个 ramdisk `.ko` 全量符号表核实（如 `gplaf_*`/`plh_*` 缺 `scmi_driver_*`/`cpucp_*_init`，`qce50`/`qcedev-mod` 缺 `sps_*`/`qce_*` 且本机 DTB 无 `qcom,qcedev`/`qcom,msm-sps-4k` 节点，`pwm-qti-lpg` 缺 `qpnp_pbs_trigger_event`）。平台驱动无 DT 节点时 `insmod` 返回 0 但 probe 根本不跑。
5. **`/dev/qce` 与 Widevine**：`liboemcrypto.so` 的 `DataBufferManager::alloc_scratch_buffers` 在特性开关开启时才 `cp_qce_open("/dev/qce")`，失败仅打印 `"Scratch buffer allocations failed, performance will be impacted"` 并释放回退（非解密失败）；真正决定 Widevine L1 能否初始化的是 **P1-15 的 `/dev/smcinvoke`**。
6. **42 个模块完整构成**：下表为 F11 详审的 38 个（25 温控/调频/低功耗 + 13 辅助外设/服务）；另外 4 个未打包模块为：
   - `hwmon.ko`：已由主线 hwmon 框架替代，无需打包；
   - `repeater.ko`：已由主线/内置 `phy-qcom-i2c-eusb2-repeater` 替代，无需打包；
   - `qcom-i2c-pmic.ko`（F08 §5.1）：匹配 `"qcom,i2c-pmic"` 需 `qcom,periph-map` 的 I2C PMIC 中断/寄存器桥，**原厂 stock DT 与本机 DT 均无此节点**；liuqin 的 bq2597x/SMB1396 电荷泵全部由 **ADSP charger PD 经 `pmic-glink` 驱动**，内核 `qti_battery_charger` 只发 GLINK XM property 读写，不走本地 I2C → **确认无需移植也无需打包**；
   - `snd-usb-audio-qmi.ko`：ADSP USB Audio Offload 链当前缺失，但当前 7.3 源码编出的 `CONFIG_SND_USB_AUDIO_QMI=m` 即使补打包也无效（详见差异 P2 #39）。

#### F11 38 个模块详审总表

| 模块 | 创建的用户态接口或纯内部符号（IDA init/probe 地址证据） | DT / 加载前置条件（原厂 DT vs 本机 DTB） | 是否有运行中 HAL 引用 | 结论 |
| --- | --- | --- | --- | --- |
| `bcl_soc` | 无自有 `/dev`；注册 power_supply notifier 与 thermal_zone sensor（电池电流限制 SOC 温度采样）：`bcl_soc_probe@0x116c`、`init_module@0x16f4`（`_platform_driver_register`）；源码 `bcl_soc.c:141,171,185` | 原厂 `qcom,msm-bcl-soc`（`bcl-soc` 节点）**`disabled`**；本机 DTB **缺**。7.3 `=m` 已编，单独 insmod 可成功但无 probe | 无直接引用（`mi_thermald` 只走通用 thermal zone） | `无需打包`（原厂 DT 自身就禁用） |
| `core_hang_detect` | `/sys/devices/system/cpu/hang_detect_<name>/*` PMU 阈值配置 sysfs：`msm_hang_detect_probe@0x16c8`（`sysfs_create_group`）、`init_module@0x1c74`；`core_hang_detect.c:348-357`（`enable` 参数源码 `:63` 默认 1） | 原厂 `qcom,core-hang-detect` ok；本机 DTB **缺**（probe 不跑）。7.3 `=m` 已编，符号无缺失 | 无（专有 bin/lib 无 `hang_detect` 引用，纯诊断 PMU 工具） | `无需打包`（需配 DT 才有 sysfs） |
| `cpu_voltage_cooling` | 注册 `CPU-voltage-cdev` 热冷却设备（标准 `/sys/class/thermal/cooling_deviceX`）：`cc_cooling_probe@0x1108`；源码 `cpu_voltage_cooling.c:18,285,350` | 原厂 `qcom,cc-cooling-devices` ok；本机 DTB **缺**。7.3 `=m` 已编 | 无（无任何 bin/lib 含 `CPU-voltage-cdev`，`thermal-engine` 已禁用） | `无需打包` |
| `ddr_cdev` | 注册 `ddr-cdev` cooling device（`thermal_of_cooling_device_register`）：`ddr_cdev_probe@0x1108`；`ddr_cdev.c:13,185,223` | 原厂 `qcom,ddr-cooling-device` ok；本机 DTB **缺**。7.3 `=m` 已编 | 无（`thermald-devices.conf` 与 bin/lib 均无 `ddr-cdev`） | `无需打包`（主线互联/热区已工作） |
| `extend_reclaim` | `module_init` 直接建 `/sys/kernel/extend_reclaim/{reclaim,debug}`（子属性含 `file`/`anon` 等）+ 注册 tracepoint：`init_module@0x13e4`；`extend_reclaim.c:124,130,156` | **不依赖 DT**，7.3 `=m` 已编、符号无缺失，insmod 即出节点；但**原厂也未在 `modules.list.second_stage` 自动加载它** | 无（bin/lib 无 `extend_reclaim` 字符串） | `无需打包`（仅内存回收调试时 `可选按需`） |
| `gplaf_scmi` | SCMI client 驱动注册（`scmi_driver_register`），绑定 `cpucp_gplaf_init` 供 `msm_performance` 的 `gplaf_*` 使用；本身不直接建 `/dev`：`scmi_gplaf_probe@0x109c`、`init_module@0x1114` | 无自有 DT 节点，但依赖 SCMI 核心模块与 `msm_performance`。**7.3 已编但单独 insmod 必失败**：缺 `cpucp_gplaf_init`（未编）+ `scmi_driver_*`（`scmi-core.ko` 未打包） | 无直接引用（`msm_performance` 未被 HAL 引用） | `无需打包`（当前内核无法独立加载） |
| `gplaf_vendor` | `scmi_protocol_register(&scmi_gplaf_vendor)` 注册 SCMI vendor 协议回调（`scmi_gplaf_game_start_cmd@0x1170` 等纯内核命令接口），无直接用户节点：`scmi_gplaf_vendor_protocol_init@0x10e4`、`init_module@0x1454` | **单独 insmod 必失败**：缺 `scmi_protocol_register/unregister`（`scmi-module.ko` 未打包，`CONFIG_ARM_SCMI_PROTOCOL=m`），还需 SCMI SMC transport | 无直接引用 | `无需打包` |
| `hung_task_enh` | `/proc/sys/hung_task_enh/*` sysctl（`read_pid` 等）+ hung-task vendor hook tracepoint：`init_module@0x1514`；`hung_task_enh.c:216,233-248`（7.3 改用 `register_sysctl`） | **不依赖 DT**，7.3 `=m` 已编、符号齐全；原厂在 `modules.list.second_stage` 加载 | 无（bin/lib 与 rc 均无 `hung_task_enh` 读写） | `无需打包`（排查卡死时可临时 `可选按需`） |
| `memlat` | `qcom_memlat_probe` 注册 `qcom_dcvs` voter 并创建 DCVS kobject 下的 memlat 统计/参数属性；`cpucp_memlat_init@0x2224`、`qcom_memlat_probe@0x294c`、`init_module@0x6ea8` | 原厂 `qcom,memlat` 及多级 `memlat-grp`/`memlat-mon` ok；本机 DTB **全缺**。且 **7.3 未编出 `.ko`**（`CONFIG_QCOM_MEMLAT` unset）；ACK 7.3 的 `memlat.c` 还是 SCMI 重写版，非原厂 DCVS voter 机制；原厂 `.ko` 依赖未移植 `qcom-dcvs`/`qcom-pmu-lib` | 无直接 `/dev` 引用 | `无需打包`（当前配置与依赖均不具备） |
| `msm_lmh_dcvs` | 平台设备下只读 sysfs `lmh_freq_limit`（0444）及 LMH/DCVS 中断与限频逻辑：`limits_dcvs_probe@0x1120`（`device_create_file`）、`init_module@0x1d74`；`msm_lmh_dcvs.c:404-407,419` | 原厂 `qcom,msm-hw-limits`（`/soc/qcom,limits-dcvs`）ok；本机 DTB **缺**。7.3 `=m` 已编，但内核已有内置 `CONFIG_QCOM_LMH=y`（`lmh.o`） | 弱间接：只有已禁用的 `thermal-engine` 引用 `lmh-cpu-vdd0`/`lmh_cdsp`；`mi_thermald` 不引用 | `无需打包`（DT 缺，避免与内置 LMH 重叠） |
| `msm_performance` | `/sys/kernel/msm_performance/{parameters,events,notify}/*`（`cpu_min_freq`、`cpu_max_freq`、`core_ctl_register`、`gfx_evt`、`gplaf_*`、`plh_*` 等）+ `events_notify` 内核线程 + `ioremap(0x17D09A00)`；**无 `/dev/msm_performance`**：`init_module@0x99a4`；`msm_performance.c:160-193,227,1980,1993` | 非 DT 驱动（`kset_create_and_add` 于 `kernel_kobj`），但 **7.3 未编出 `.ko`**（`.config:6946` `CONFIG_MSM_PERFORMANCE` 未开）；源码 `late_initcall`。内置 `msm_kgsl` 已通过头文件空桩解耦 | **无运行中引用**（`libqti-perfd.so` 与全部专有 bin/lib 均无其 sysfs 路径或 `cpu_min_freq` 字符串） | `无需打包`（启用配置改内核风险/收益不成比例） |
| `perf_helper` | `module_init` 直接建 `/proc/{perflock_records,mimdlog,global_reclaim,kswapd_pid}`（0664）和 `/sys/module/perf_helper/mimd/mimdtrigger`：`init_module@0x91f94`；`perf_helper.c:370-388,407` | **不依赖 DT**，7.3 `=m` 已编（`out/ack-7.3/drivers/misc/perf_helper.ko`），符号零缺失；原厂 `second_stage` 列表未自动加载但 `modules.dep` 预留 | **有运行中引用**：`libqti-perfd.so` 打开 `/proc/perflock_records`（`0x1e504`）和 `/proc/kswapd_pid`（`0x25e40`）；init.rc chown `mimdtrigger`（`init.target.rc:219`）。缺失均被优雅容错 | **`建议打包`（无需 DT）**：打包并在 hsh 加载即可补齐 ABI；非 P1 必需，见下方注意事项 |
| `plh_scmi` | SCMI PLH client 注册并调用 `cpucp_plh_init`（供 `msm_performance` 的 `splh/lplh/dplh_*` 使用），无直接用户节点：`scmi_plh_probe@0x109c`、`init_module@0x1114` | 7.3 已编但**单独 insmod 必失败**：缺 `cpucp_plh_init`（`msm_performance` 未编）和 `scmi_driver_*`（未打包 `scmi-core.ko`） | 无直接引用 | `无需打包` |
| `plh_vendor` | `scmi_protocol_register` 注册 SCMI PLH vendor 协议回调（`scmi_plh_start_cmd@0x138c` 等），无直接用户节点：`scmi_plh_vendor_protocol_init@0x1130`、`init_module@0x1a04` | **单独 insmod 必失败**：缺 `scmi_protocol_*`（未打包 `scmi-module.ko`）及 SCMI SMC transport | 无直接引用 | `无需打包` |
| `policy_engine` | RDPM policy engine 传感器驱动，`devm_thermal_of_zone_register` 注册 thermal zone（标准 thermal zone sysfs）：`pe_sens_device_probe@0x116c`、`init_module@0x16e4`；`policy_engine.c:109,145,181` | 原厂 `qcom,policy-engine`（`mx_rdpm_pe@637000`）**`disabled`**；本机 DTB **缺**。7.3 `=m` 已编但无 probe | 无 | `无需打包`（原厂 DT 禁用） |
| `qcom_lpm` | `/sys/devices/system/cpu/qcom_lpm/parameters/{sleep_disabled,prediction_disabled}` + 各 cluster 状态 `disable` 节点 + 注册 `qcom_lpm` cpuidle governor：`init_module@0x6c78`、`create_global_sysfs_nodes@0x6730`、`lpm_cluster_gov_probe@0x5828`；`qcom-lpm-sysfs.c:60,69,195-218`、`qcom-lpm.c:808-844` | 7.3 `=m` 已编，insmod 即建全局参数目录并注册 governor；但 `qcom,lpm-cluster-dev`（原厂 `/cluster-device` ok）在本机 DTB **缺**，cluster probe 不跑 | 仅 charger 模式：`init.target.rc:303`（`on charger` 块 `:308`）写 `sleep_disabled 0`，普通开机不执行 | `无需打包`（保持当前已验收 PSCI cpuidle，避免换 governor 引入休眠风险） |
| `qti-adc-tm` | PMIC ADC_TM7 硬件阈值监控注册为 thermal zone（`thermal_zone_device` 回调 `adc_tm_ops`），输出标准 `/sys/class/thermal/thermal_zoneX`（`adc-tm.c:86-99`）；`adc_tm_probe@0x251c`、`adc_tm7_init@0x5ee0`、`init_module@0x6b70` | 原厂 `qcom,adc-tm7`（`pmk8350 adc_tm@3400`）ok；本机 `pmk8350.dtsi:61-68` 节点 compatible 为 `qcom,spmi-adc-tm5-gen2` 且 `status="disabled"`，无 `qcom,adc-tm7` 节点 -> probe 不跑。7.3 `=m` 已编、符号齐 | 无直接节点名引用（PMIC 温度经主线 ADC 已进 thermal zone） | `无需打包`（当前主线热区已工作，需配专用 DT 才有接口） |
| `qti_cpufreq_cdev` | 按 `"cpu%d"` 类型注册 cpufreq cooling device（`thermal_cooling_device_register`）：`cpufreq_cdev_probe@0x1168`、`cpufreq_cdev_register@0x142c`、`init_module@0x1814`；`qti_cpufreq_cdev.c:18,139` | 原厂 `qcom,cpufreq-cdev` ok（3 个 cluster phandle）；本机 DTB **缺** -> 一个 cooling device 都不建。7.3 `=m` 已编 | 间接配置引用：`mi_thermald` 的 `thermald-devices.conf` 有 `cooling_name:cpu4/cpu7`；但主线 cpufreq thermal cooling 已工作且 `mi_thermald` 运行正常 | `无需打包`（避免与主线 cpufreq cooling 重复控频） |
| `qti_devfreq_cdev` | 注册固定类型 `"gpu"` 的 devfreq cooling device：`devfreq_cdev_probe@0x1168`、`devfreq_cdev_work@0x1294`、`init_module@0x15e4`；`qti_devfreq_cdev.c:137,182` | 原厂 `qcom,devfreq-cdev` ok；本机 DTB **缺** -> 无 probe。7.3 `=m` 已编 | `mi_thermald` 配置含 `cooling_name:gpu`，但我们 DTB 主线 `cooling-maps` 已给 GPU 热区绑定 cooling device | `无需打包`（避免重复/未绑定 GPU cdev） |
| `qti_qmi_cdev` | 按 **DT 子节点名** `cdev_np->name` 注册 cooling device 并建 QMI handle：`qmi_device_probe@0x21ec`、`init_module@0x2e64`；`qmi_cooling.c:222,448,516` | 原厂 `qcom,qmi-cooling-devices` ok；本机 DTB **缺** -> 无 probe。7.3 `=m` 已编（`qmi_*` 由主线内置满足） | `mi_thermald` 配置有 `pa_lte_sdr1_dsc`/`pa_nr_sdr1_scg_dsc`，但它们对应原厂 DT 的 `qcom,qmi-dev-name`，驱动注册的 `type` 却是带 `_kr` 后缀的子节点名（如 `pa_lte_sdr1_dsc_kr`）；且 Wi-Fi 版无基带 QMI 对端 | `无需打包`（Wi-Fi 无 modem QMI cdev 服务端） |
| `qti_qmi_sensor_v2` | 为 `qcom,qmi-sensors` 子节点建立 QMI handle（`qmi_sensors_v2.c:602`）并注册 QMI 温度 thermal zone：`qmi_sens_device_probe@0x2340`、`init_module@0x3404` | 原厂 `qcom,qmi-sensors`（`/soc/qmi-ts-sensors`）ok；本机 DTB **缺** -> 无 probe。7.3 `=m` 已编 | 无强制引用（通用 thermal zone 枚举，已有主线温度传感器） | `无需打包` |
| `qti_userspace_cdev` | 按子节点名（如 `display-fps`）注册 userspace cooling device；`set_cur_state` **只写内部 `cur_level` 变量，不调用显示驱动**：`userspace_device_probe@0x1108`、`init_module@0x14f4`；`qti_userspace_cdev.c:52-65,122-125` | 原厂 `qcom,userspace-cooling-devices`（子节点 `display-fps`，`qcom,max-level=<4>`）ok；本机 DTB **缺** -> 无 cdev。7.3 `=m` 已编 | 有软引用：运行中 `vendor.limits-hal` 预填 `"display-fps"` 监控键；但缺它不报 `Cdev init failed`，HAL 仍 running | `无需打包`（驱动无实际动作，补齐对帧率控制无效） |
| `sdpm_clk` | **纯内核内部接口（无任何 `/dev`、proc、sysfs，也无 EXPORT_SYMBOL）**：对时钟/regulator 注册 notifier 并向 MX SDPM CSR MMIO 写频率/电压：`sdpm_clk_device_probe@0x10f4`、`init_module@0x1d04`；`sdpm_clk.c:225-300` | 原厂 `qcom,sdpm`（`mx_sdpm@636000`）**`disabled`**；本机 DTB **缺**。7.3 `=m` 已编但无 probe | 无 | `无需打包`（原厂禁用、无用户接口） |
| `smp2p_sleepstate` | 无 `/dev`/sysfs；probe 操作 SMP2P smem `AWAKE_BIT`、注册 PM notifier、wakeup_source 与 `smp2p-sleepstate-in` IRQ：`smp2p_sleepstate_probe@0x10d8`、`init_module@0x1334`；`smp2p_sleepstate.c:56-95` | 原厂 `qcom,smp2p-sleepstate` ok（依赖 `dsps` smem state 子节点）；本机 DTB **缺**（主线 DT 无该 vendor 子树）-> 无 probe | 无 | `无需打包`（主线 SMP2P/PSCI 已接管休眠唤醒） |
| `sys_pm_vx` | 设备 sysfs `debug_time_ms`、`debug_enable` + debugfs `/sys/kernel/debug/sys_pm_violators`：`vx_probe@0x21ec`、`init_module@0x3194`；`sys_pm_vx.c:158,190,392,452-458` | 原厂 `qcom,sys-pm-cape`/`qcom,sys-pm-violators` ok；本机 DTB **缺** -> 无 probe。且 **7.3 单独 insmod 缺 3 个 `subsystem_sleep_*`/`has_*_slept` 符号**（需未打包的 `subsystem_sleep_stats.ko`） | 无 | `无需打包`（调试用，缺依赖缺 DT） |
| `adsp_sleepmon` | **`module_init` 直接创建 `/dev/msm_adsp_sleepmon`**（字符设备+类+`device_create`）并启动 `adspsleepmon-worker` 线程、debugfs `/sys/kernel/debug/adspsleepmon/master_stats`；DT probe 另建 `panic-state`/`read_panic_state` debugfs：`init_module@0x3e14`、`adspsleepmon_driver_probe@0x361c`；`adsp_sleepmon.c:1148-1205` | 原厂 DT 中 **也没有** `qcom,adsp-sleepmon` 节点（`insmod` 只靠 init 建全局 `/dev`）；本机 DTB 同样缺。7.3 `=m` 已编、符号零缺失，加载即出 `/dev` 和线程 | **无消费者**：全 1025 个专有 bin/lib 中没有任何字符串引用 `msm_adsp_sleepmon`/`adspsleepmon`（`rmt_storage` 等也不含） | `无需打包`（虽能免 DT 出 `/dev`，但无人打开，避免多余内核线程与 ADSP 电源监控干扰） |
| `chipreg` | **纯 MTD 芯片驱动注册导出库**（`register_mtd_chip_driver@0x10a8`、`unregister_mtd_chip_driver@0x1128`、`do_map_probe@0x1198`），**无 `init_module`、不创建任何用户节点**。修正矩阵旧描述：它不是“通用芯片寄存器读写”工具 | 非 DT 驱动，但 7.3 **未编出 `.ko`**：`.config:2049` `# CONFIG_MTD is not set` | 无 | `无需打包`（MTD 框架未启用，也无 NAND/NOR 需求） |
| `glink_pkt` | probe 时按 DT `qcom,glinkpkt-dev-name` 建 `/dev/<dev-name>` 字符设备（如原厂 `at_mdm0`、`apr_apps2`、`smdcntl8` 等）和 `open_timeout` sysfs：`glink_pkt_probe@0x22e8`、`init_module@0x4364`；`glink_pkt.c:605,714,776-782` | 原厂 `qcom,glinkpkt` ok；本机 DTB **缺** -> probe 不跑、无 `/dev`。7.3 `=m` 已编 | 无（专有 bin/lib 无 `glinkpkt`/`at_mdm0` 打开者，日志/诊断走其他通路） | `无需打包` |
| `glink_probe` | 纯内核 GLINK 桥接辅助（`glink_probe_smem_reg@0x13e4`、`glink_probe_spss_reg@0x14ec` 等），**不创建任何 `/dev`/sysfs/proc**：`glink_probe@0x113c`、`init_module@0x1924` | 原厂 `qcom,glink`（`/soc/qcom,glink`）ok；本机 DTB **缺**。我们内核使用主线 GLINK/RPMSG（`pdr`/`qrtr`/`rpmsg` 内置） | 无（纯内核符号/通道层） | `无需打包`（避免与主线 GLINK 传输栈冲突） |
| `i3c-master-msm-geni` | I3C 控制器 `i3c_master_register`（标准 `/sys/bus/i3c/...`），无自定义 `/dev`：`geni_i3c_probe@0x23b0`、`init_module@0x6264`；`i3c-master-msm-geni-core.c:2133,2273` | 原厂两处 `qcom,geni-i3c`（`i3c-master@880000`、`@a84000`）**均 `disabled`**；本机 DTB **缺**。7.3 `=m` 已编 | 无 | `无需打包`（原厂节点禁用，无 I3C 外设需求） |
| `msm_sharedmem` | probe 时按 `IORESOURCE_MEM` 和 `reg-names`（原厂为 `rmtfs`）注册 UIO 设备 `/dev/uioX` 与 `/sys/class/uio/uioX/name=rmtfs`（`info->name = resource->name`）；`client-id==1` 时调 `hyp_assign_phys` 把内存共享给 MPSS/MSA VMID：`msm_sharedmem_probe@0x10e4`、`init_module@0x1574`；`msm_sharedmem.c:105,163-174,51-83` | 原厂 `qcom,sharedmem-uio`（`qcom,rmtfs_sharedmem@0`，`reg=<0 0x280000>`，`reg-names="rmtfs"`，`qcom,client-id=<1>`）ok；本机 DTB **缺**。7.3 `=m` 已编、符号齐 | **有运行中守护进程引用且有实测报错**：`vendor.rmt_storage`（running）找 `rmtfs` UIO 并 mmap `/dev/uioX`，当前真机 dmesg 必现 `Mmap Failed for rmts (-1)` | `可选按需`（Wi-Fi 无基带更推荐不加载并停 `vendor.rmt_storage`；详见唯一 P2 详条） |
| `pwm-qti-lpg` | `pwmchip_add`/`devm_pwmchip_add` 注册 `/sys/class/pwm/pwmchipX` PWM 通道（无自定义 `/dev`），内部调 `qpnp_pbs_trigger_event` 和 SDAM nvmem：`qpnp_lpg_probe@0x3b48`、`init_module@0x60ac`；`pwm-qti-lpg.c:2001,2023` | 原厂 `qcom,pwm-lpg`（`pwms@e800`/`@eb00`）ok，但本机 DTB **缺** `qcom,pwm-lpg` 与 `qcom,qpnp-pbs` 节点（本机 PMIC PWM 为 `qcom,pm8350c-pwm` 且 disabled）；且单独 insmod **缺 `qpnp_pbs_trigger_event` 符号** | 无用户态直接打开者（内核 PWM 消费者如 `qcom,tri-led`/`leds-qti-tri-led` 亦未在本镜像使用） | `无需打包` |
| `qce50` | **纯内核后端导出库**：无 `init_module`（`nm` 无 `init_module` 符号），导出 `qce_open@0xca1c`、`qce_close`、`qce_ablk_cipher_req`、`qce_process_sha_req` 等，内部 `_probe_ce_engine@0xdf08`；**自身不创建任何设备节点** | 依赖 `sps_drv`（10 个 `sps_*` 符号）；7.3 虽已编 `qce50.ko` 但单独 insmod **必缺这 10 个符号**（`sps_drv.ko` 未打包且其 `qcom,msm-sps-4k` DT 节点在本机 DTB 也缺失） | 间接（由 `qcedev` probe 调 `qce_open`），HAL 不直接加载它 | `无需打包`（QCE/SPS 整套栈当前未移植启用） |
| `qcedev-mod` | probe 建 `/dev/qce` 字符设备（`QCEDEV_DEV` = `"qce"`，`qcedevi.h:74`）并调 `qce_open`；`init_module` 建 debugfs `qcedev/stats-1` 并注册平台驱动；ioctl 处理在 `qcedev_ioctl@0xb3ec`：`qcedev_probe@0xec0c`、`init_module@0xd0f8`；`qcedev.c:2026,2032-2040,2081` | 原厂 `qcom,qcedev`（`qcedev@1de0000`）及 context-bank 子节点 ok；本机 DTB **全缺** -> 即使补符号也不会 probe 出 `/dev/qce`。单独 insmod 还缺 7 个 `qce_*` 符号。板级 dts `:2965-2968` 禁用了 `&crypto`（ALWAYS DDR vote 风险） | 有软引用：`libcpion.so` 的 `cp_qce_open` 打开 `/dev/qce` 供 Widevine scratch buffer 用；缺失仅触发 `"Scratch buffer allocations failed, performance will be impacted"` 非致命回退 | `无需打包`（需整套 DT/BAM/SPS 工程才出节点，非必需功能） |
| `qcom_sync_file` | `module_init` 直接建字符设备 **`/dev/spec_sync`**（类 `sync`）并提供 dma-fence 数组创建/绑定 ioctl：`init_module@0x2054`（`spec_sync_init`）；`qcom_sync_file.c:26,441-449` | **不依赖 DT**，7.3 `=m` 已编、符号零缺失，insmod 即出 `/dev/spec_sync`；原厂在 `modules.list.second_stage` 自动加载 | **无当前打开者**：扫描全部专有 bin/lib，无 `/dev/spec_sync` 或 `spec_sync` 字符串（Android/相机/图形走 `libsync`、dma-buf fence 与已加载的 `/dev/synx`） | `无需打包`（若后续发现专有测试工具打开它，可免 DT 直接补为 `可选按需`） |
| `qfprom-sys` | probe 读取 DT `nvmem-cell-names`，对每个 nvmem cell 在设备节点目录下创建一个同名 **4 字节二进制 sysfs 属性**（`sysfs_create_bin_file`，0444）：`qfprom_sys_probe@0x10e4`、`init_module@0x14d4` | 原厂 `compatible="qcom,qfprom-sys"` 在 `stock-runtime.dts` **也不存在**（原厂加载列表虽有它，但 probe 同样零匹配）；本机 DTB 也缺；且 **ACK 7.3 源码树没有该驱动源文件、未编出 `.ko`**。主线 `nvmem_qfprom` 已内置 | 无任何专有 bin/lib 引用 | `无需打包`（无源码/无匹配 DT/无消费者） |
| `qpnp-pbs` | 纯内核导出模块：probe 把 PBS 控制器登记入 `pbs_dev_list`，导出 `qpnp_pbs_trigger_event`/`qpnp_pbs_trigger_single_event` 供 LPG 等驱动调用；**不创建任何 `/dev` 或 sysfs**：`qpnp_pbs_probe@0x1870`、`init_module@0x1a7c`；`qpnp-pbs.c:185,327,369` | 原厂 `qcom,qpnp-pbs`（`pm8350b qcom,pbs@1900`）ok；本机 DTB **缺** -> probe 不跑、无法服务 PBS 客户端。7.3 `=m` 已编 | 无直接用户态引用（仅内核消费者 `pwm-qti-lpg` 用） | `无需打包`（无 PBS/LPG 使用链） |
| `qsee_ipc_irq_bridge` | probe 按 DT 子节点 `qcom,dev-name` 创建字符设备 **`/dev/qsee_ipc_irq_spss`**（类名 `qsee_ipc_irq_bridge`）并注册 SSR notifier：`qsee_ipc_irq_bridge_probe@0x1168`、`init_module@0x2154`；`qsee_ipc_irq_bridge.c:290,341,451,538` | 原厂 `qcom,qsee-ipc-irq-bridge` 与子节点 `qcom,qsee-ipc-irq-spss` ok；本机 DTB **缺** -> 无 `/dev` 节点。7.3 `=m` 已编、符号齐 | 仅非活跃引用：`libspl.so` 含该路径字符串但无任何运行中 ELF 链接/加载它（见 §1.4） | `无需打包`（若特定 SPSS DRM/SPL 场景确认有客户端再用，需同时配 DT 子节点） |

---

## 四、重点已知问题根因与专项结论（回答此前悬而未决的疑点）

### 4.1 QC2 `Failed to set resolution and buffer size for OUT port` / `handleQueue: Codec failed to configure`

- **结论：不是 7.3 Video 驱动移植缺陷，禁止放宽 `msm_vidc_allow_s_fmt` 状态机。** F03 通过 `objdump` 反汇编用户态 `libqcodec2_v4l2codec.so`（`QC2V4l2Driver::setResolution@0x134858`）与 stock `msm_video.ko` 函数逐一比对确认：
  - 用户态报错字符串偏移 `0x25175` 把 V4L2 type `9`（`V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE`，QCom 解码器命名为 `OUTPUT_MPLANE`）打印为 `"OUT"`；`setResolution` 内依次调 `VIDIOC_S_FMT` 与 `VIDIOC_G_FMT`。
  - 注意 QTI 库自身把两个日志字符串写反：`S_FMT` 失败打 `"failed to get format"`（`0x28e87`），`G_FMT` 失败打 `"failed to set format"`（`0x1f290`）——查 logcat 不要被字面误导。
  - 内核 `msm_v4l2_s_fmt@0x7d04`（我们 `msm_vidc_v4l2.c:142-169`）、`msm_vidc_s_fmt@0xa518`（`msm_vidc.c:245-267`）、`msm_vidc_allow_s_fmt@0x18240`（`msm_vidc_driver.c:1406-1437`）与原厂完全一致：`inst->state == MSM_VIDC_OPEN(1)` 允许所有端口；`OUTPUT_MPLANE(9)`/`OUTPUT_META_PLANE(13)` 仅允许 `START_INPUT(2)` 或 `DRAIN_START_INPUT(11)`；其余状态（含 `START_OUTPUT(3)`、`START(4)`、`DRC(5)`、`ERROR(12)`）返回 `-EBUSY` 并打印 `"type %d not allowed in state %s"`。
  - `msm_vdec_s_fmt@0xf418`/`try_fmt@0xf22c` 与原厂逐行一致；`VIDIOC_S_SELECTION` 对 IN 口返回 `-EINVAL` 也与 stock 一致。`msm_vidc_query_ctrl` 报 `get_ctrl failed` 是编码 HAL 正常能力探测私有 CID，stock 同样返回 `-EINVAL`。
  - **触发机理与处置**：QC2 异步重配置/事件线程在实例尚未退回 `START_INPUT` 或已进入 `ERROR` 态时下发 OUT 口 `S_FMT` → 收到 `-EBUSY` → QC2 自身重试/重配置恢复（实测 C2 AVC 编码 `Qin101/Render95` 正常出帧）。若需坐实，在复现时同步 `dmesg -w` 抓 `not allowed in state` 的具体状态名；若要消音应在 QC2 侧重试前检查状态或过滤良性重试日志，不改内核状态表。

### 4.2 MMRM（`msm-mmrm.ko`）非必需，维持不移植

- MMRM 本质是多媒体共享 MM 时钟/电压资源池的配额/优先级节流仲裁器，不决定基础时钟能否开关与设频。我们 `CONFIG_MSM_MMRM` 未开，头文件 `msm_mmrm.h:173` 落入 `static inline` 桩，实测 `msm_video.ko` 与 `msm-eva.ko` 均无 `mmrm_*` 未定义符号；`msm_cvp_set_clocks_impl` 在 `mmrm_cvp == NULL` 时正常走 `clk_set_rate` 回退（与原厂非 MMRM 分支一致）。
- 本机 liuqin DT 无 `qcom,mmrm` 节点，即使单独加载 `msm-mmrm.ko` 也不会 probe。真机 IRIS2 编解码、EVA、相机 30fps、全 GDSC `off-0` 均已验证正常；与 QC2 `OUT port` 报错无因果关系。保持 `notes/routeA-ack7.3.config:4986` 关闭状态。

### 4.3 `last-dmesg.txt` 中 SMMU SID `0x2800`/`0x2c00` 62 万次 context fault（suppressed）根因

- **结论：是抓取时 `msm_drm.ko` 尚未加载的 initramfs 早期环境下，XBL splash 遗留 MDP DMA 仍在按旧 IOVA 刷屏所致，不是 Android 桌面运行时的显示 SMMU 映射错误。**
- `0x2800` 是 MDP 非安全 SID（`sde_smmu_unsec_cb`），`last-dmesg.txt` 末尾停在 `[16.46]` initramfs shell，全程无 `[drm]`/`sde_kms` probe，`[13.55]` 仍报 `ae00000.qcom,mdss_mdp: sync_state() pending`。IOVA `0xb80xxxxx~0xb93xxxxx` 循环 fault（`fsr=0x402`）始于 `0.272s` 默认 DMA domain 覆盖 XBL splash 页表之后。F12 对照正常加载 `msm_drm` 前的其他日志亦无桌面期 fault 证据。不列为显示 bug。

### 4.4 整机 `suspend-to-RAM`（`echo mem > /sys/power/state`）失败 `-EAGAIN` 根因链

- 直接根因链已闭环到 **P1-20**：`cnss2` 的 `cnss_pci_suspend` 与 stock 二进制 CFI hash 完全相同（非移植改坏），其拒绝非 DRV 休眠的 `-EAGAIN` 由 mainline glink + ADSP PC/idle 生命周期下 `drv_connected` 与 `ep_connected` 更新顺序竞态触发（ADSP 启动晚于 PCIe 枚举、WLFW QMI 存在约 19.4s 断连-重连窗口）。
- 修好 P1-20 **之前必须先处理或同步处理 P1-19（删除 `qrtr-mhi` 多余的 `suspend_late`/`resume_early` `.pm`）**，否则一旦 `cnss2` 不再拦截休眠，挂在 `suspend_late` 的 `qrtr-mhi` 回调会在 PCIe 链路已进 L2/GDSC 关闭后读 BAR `MHISTATUS` 并在 `resume_early`（`cnss2` 恢复链路之前）重新 `mhi_prepare_for_transfer`，直接造成恢复失败/异常。
- 当前主线基线依靠息屏 PSCI `cpuidle` 深睡（全 8 核 `cpu-sleep-0-0/1-0`）+ 全 GDSC `off-0` 实现省电，并未依赖 `suspend-to-RAM`。

### 4.5 `micharge` / `batterysecret` / PD-PPS 快充 ABI 核对结论（F08 专项）

- `battery_class_attrs` 我们与 stock **195 / 195 完全相同**。`micharge` 在 liuqin（taro）分支实际访问的 `/sys/class/qcom-battery/{soh,real_type,tx_adapter,pd_verifed,apdo_max,resistance,reverse_chg_mode,input_suspend,bt_state,rx_cr,fastchg_mode,soc_decimal,authentic,night_charging,power_max,wls_car_adapter,smart_batt,shipmode_count_reset,quick_charge_type,charge_control_limit}` 等全部存在且语义一致。
- 字符串里的 `/bms/...`、`main/cool_mode`、`pd_authentication`、`bt_transfer_start` 等在 stock 310 个 `.ko` 中也都不存在（非 taro A 分支路径或 stock 本就无此节点），不要按字符串盲补节点。HAL 部分字符串缺开头 `/` 属原厂二进制自身瑕疵（service cwd 为 `/` 时恰好等价），内核无需也无法修。
- `batterysecret` 12 个引用路径中除 stock 同样没有的 `is_old_hw` 外全部存在，核心 `verify_digest`/`verify_process`/`request_vdm_cmd` 已在本机算出 fg digest。PD/PPS 电压电流协商在 ADSP charger PD 固件内完成，内核 `apdo_max`/`pdo2`/`real_type` 均只透传 GLINK XM 属性，与原厂一致。
- 充电子系统真正的 P1 是 **P1-16（内置 `qcom_battmgr` 抢 `pmic_glink` owner 32778）**，以及 3 条 P2 通知/sysfs 小差异。

### 4.6 USB3 实测 `high-speed` 与强制 Gen1 说明

`notes/STATUS.md` 实测 `current_speed=high-speed` 已核实是当时接了 **480Mbps USB2 Hub** 的正常结果（Hub 本身只跑 USB2 high-speed），不是 SS 断链 bug。但与原厂的实质差异是我们未写 `maximum-speed = "super-speed"` 和 `tx-fifo-resize`，导致向对端宣称 SSP Gen2 且未强制 `LLUCTL_FORCE_GEN1`（原厂 `qcom,force-gen1` 锁 5Gbps Gen1），已列为 P2 #48，修法仅 DT 两行。

### 4.7 已核查并排除的其它候选差异（防后续重复上报）

- **F02 #4（`leds-qti-flash` `external-led` 寄存器分支不全）**：liuqin 原厂 DT 与我们 DT 均无 `qcom,external-led` 属性，分支永不执行，不列差异。
- **F07 #4（`qcom_ramdump` 少 2 个导出符号 `qcom_create/destroy_ramdump_device`）**：我们走主线 rproc `devcoredump`，不引用它们，所有已加载 `.ko` 也无 import，无功能损坏，不列差异。
- **F06 D04（`&pcie0` 省略 `vreg-cx-supply`/`vreg-mx-supply`）**：F06 评估保持现状更安全（盲补 `0x1e` level 会被主线 regulator 误当 30µV），不列差异。
- **`altmode-glink` 在矩阵中标为已内置替代**：只有 DP HPD 场景受影响（已列 P1-18），USB 充电 UCSI/PD 走 `pmic_glink` 正常。

---

## 五、已验证一致项清单（避免后续重复审计）

以下各项均已对照 IDA 反编译伪代码与 `src/ack-7.3` 实际代码逐行确认一致（或属良性、自洽的实现差异），后续审计**无需重复检查**。第一阶段的 18 项（A–C）完整保留，D–O 汇总第二阶段 12 个批次的核心一致项；各批次更完整的“已验证一致项”与反编译原文保存在 `tmpdev/audit-full-20261227/F01..F12.md` 与 `tmpdev/audit-full-20261227/decomp/`。

以下各项均已对照 IDA 反编译伪代码与 `src/ack-7.3` 实际代码逐行确认一致（或属良性、自洽的实现差异），后续审计**无需重复检查**：

### A. 触控（`nt36523` vs `nt36532_touch.ko`）

1. **TDDI `0x77×6` 忙帧丢弃 + `0xFD/0xFE` 除外的帧头处理与 `point_data[65]` 二补数 checksum**
   - 原厂 `nvt_ts_work_func@0x476b0`：连续 `0x77` 帧直接跳过且不抬起当前按下的手指 slot（避免拖动中断触）；checksum 为对 `point_data[1..64]` 求 8 位和，与 `-sum` 比较的校验字节位于栈 `xsp+0xD1`（`BYTE1(n25)`，`n25` 在 `xsp+0xD0`，相对缓冲基址 `xsp+0x90` 偏移 `0x41 = 65`），即 `point_data[65]`，关系式 `(sum + point_data[65]) & 0xFF == 0`（`nt36532-core.c:324-331`）。校验失败 `goto LABEL_75` 无副作用返回。
   - 我们 `nt36xxx.c:1087-1094` 对 `i = 1..64` 求 `uint8_t csum` 并判断 `(uint8_t)(csum + point_data[65]) != 0` 后 `goto XFER_ERROR`，而 `XFER_ERROR`（`nt36xxx.c:1255-1258`）只做 `mutex_unlock(&ts->lock); return IRQ_HANDLED;`，不会误抬手指。完全一致。
   - 注：`nt36xxx.c:1082-1085` 额外的 `0x77` 判断因 `:1067` `nvt_fw_recovery`（`:910-924`）已先行拦截 `0x77` 而冗余不可达，属无害冗余（已在 P1 #02 建议中顺带提及清理）。
2. **触控深睡与手势唤醒 SPI 命令字节序列**
   - 原厂 `nvt_ts_suspend@0x4b960`：非手势深睡分支写入 `0x1150`（小端两字节 `[0x50, 0x11]`，EVENT_BUF 切页后写 HOST_CMD `0x11`）；手势唤醒分支写 `0x50,0x13`（`0x13`）和 `msleep(250)` 后写 `0x50,0x7B` 系列参数。
   - 我们 `nt36xxx.c:2196-2218`：`db_wakeup & 3` 时写 `0x50, 0x13` → `msleep(250)` → `0x50, 0x7B`；`!db_wakeup` 深睡分支写 `0x50, 0x11`（均先 `nvt_set_page(EVENT_MAP_HOST_CMD)`）。逐字节一致。
3. **唤醒手势键值映射（`KEY_POWER=116` / `KEY_WAKEUP=143`）**
   - 原厂 `nvt_ts_wakeup_gesture_report@0x42ebc`：`gesture_id`（含 30/扩展 ID 处理）中 `0x0C..0x17` 映射键值 `116`（`KEY_POWER`），`0x18` 映射 `143`（`KEY_WAKEUP`）。
   - 我们 `nt36xxx.c:1441-1468`：`0x0C`–`0x17` 映射 `KEY_POWER`，`0x18` 映射 `KEY_WAKEUP`，按下/抬起配对 `input_sync` 完整。一致。
4. **IRQ 触发边沿、`IRQF_ONESHOT` 与 `spi-max-frequency`**
   - 原厂 `stock-runtime.dts:12823` `novatek,irq-gpio = <0x3c 0x15 0x2001>`（GPIO 21、`0x2001` = rising edge + oneshot 属性编码），驱动 `nvt_ts_probe@0x443dc` 请求中断带 oneshot；`novatek@0` 的 `spi-max-frequency = <0x927c00>`（= 9,600,000 Hz）。
   - 我们 `nt36xxx.h:45` `INT_TRIGGER_TYPE = IRQ_TYPE_EDGE_RISING`，`nt36xxx.c:1907-1910` `ts->int_trigger_type | IRQF_ONESHOT`；`sm8475-xiaomi-liuqin.dts:2049` `spi-max-frequency = <9600000>`。一致。
5. **手写笔充电通知回调与 pen charge notifier 已接入**（此前旧账已修复，复查通过）
   - 我们 `nt36xxx.c:1373-1391,1424,2015-2017` 已实现并注册 pen charge notifier，`drivers/power/supply/qti_battery_charger.c:1294` 充电状态变化时会回调通知触控笔充电状态。与原厂设计目的吻合，无遗漏。
6. **触摸坐标缩放与 input 量程各自自洽**
   - 原厂 `nvt_ts_work_func` 用 10 倍原始坐标比对 `10*abs_max - 1` 后直接上报 10 倍坐标值（其 `input` abs max 也是 `10*max - 1`）；我们用 `NVT_COORD_SCALE` 除 10 后比对并上报像素值（abs max 为 `abs_max`）。Android `inputReader` 按 `getAbsInfo` 归一化，最终得到的屏幕像素坐标一致，不属于差异。

### B. SPI / I2C / GPI（`spi-geni-qcom`、`i2c-qcom-geni`、`gpi`）

7. **SPI GSI DMA TRE 链布局与 IEOT/IEOB/CHAIN/LINK 位完全一致**
   - 原厂 `spi-msm-geni.ko :: spi_geni_transfer_one@0x4494`（5264B）手写 TRE 值：GO TRE 全双工带 `CHAIN|LINK`，纯 RX 带 `IEOB|LINK`；DMA TRE 类型 `TRE_TYPE_DMA`（`0x100000`），TX DMA TRE 置 IEOT（`1049088 = 0x100200`），RX DMA TRE IEOT=0。
   - 我们 `gpi.c:1744-1792`（`gpi_create_spi_tre`）：duplex `CHAIN|LINK`（`0x200801`），rx-only `IEOB|LINK`（`0x200900`），DMA TRE `TRE_TYPE_DMA`（`:1788`），TX `direction == DMA_MEM_TO_DEV` 时置 `TRE_FLAGS_IEOT`（`:1791-1792`）。逐位对应。
8. **SPI 双完成（TX+RX）等待机制在 7.3 下实现正确且等价**
   - 原厂 `spi-msm-geni.ko :: spi_gsi_tx_callback@0x6654`（complete `tx_comp` `v5+408`）、`spi_gsi_rx_callback@0x6d94`（complete `rx_comp` `v5+440`），`spi_geni_transfer_one@0x4494` 分别循环等待 TX 与 RX 两个完成量。
   - 我们 `spi-geni-qcom.c:402-423` `spi_gsi_callback_result` 统一作为 TX 和 RX 的 dmaengine 回调，检查 `result->result != DMA_TRANS_NOERROR` 和 `result->residue`（短包报错 `-EIO`）后 `atomic_dec_and_test(&mas->gsi_pending)`（初始为 2，两个回调都回来才归零），再调 `spi_finalize_current_transfer(spi)`；在 7.3 `drivers/spi/spi.c:1923-1926` 中该函数仅执行 `complete()`，在中断/硬中断上下文调用安全。
9. **`qcom,rt` 与 SE 时钟缓存已对齐**
   - `stock-runtime.dts` `spi4` 有 `qcom,rt;`，我们 `spi-geni-qcom.c:1137-1138` 解析该属性置 `spi->rt = true`；`sm8450.dtsi:1505-1506` `spi4` `dmas` 的 SE ID 为 4（`<&gpi_dma0 0 4 QCOM_GPI_SPI>`），与原厂 `spi@990000` `dmas` 中 seid `0x04` 一致。
   - 时钟分频缓存：我们 `spi-geni-qcom.c:440-448` 在 `cur_bits_per_word`/`cur_speed_hz` 变化时才重新 `get_spi_clk_cfg` 更新 `cur_clk_src/cur_clk_div`，避免每次传输重复计算分频，行为正确。
10. **GPI 硬中断直接排空 IEOB 与原厂 `ev_priority=0` 路径等价**
    - 原厂 `gpi.ko :: gpi_process_ieob@0x99cc`（204B）：先写 `ieob_clr_reg` 清 IEOB，然后检查 `*(u32 *)(gpii + 32)`（`ev_priority`）——为 0 时直接在硬中断上下文 `gpi_process_events(gpii)`，不额外屏蔽 IEOB 也不走 tasklet 延迟。（结合本地 5.10 vendor 源码 `drivers/dma/qcom/gpi.c` 确认 `gpii+32` 即 `ev_priority`，来自 DT `dmas` 第 5 cell `args[4] & GPI_EV_PRIORITY_BMSK`。）原厂 `spi4` `dmas` 中对应 cell 为 `0x02`，`0x02 & 1 = 0` → `ev_priority = 0`。
    - 我们 `gpi.c:738-749` `gpi_process_ieob` 写 `ieob_clr_reg` 后直接 `gpi_process_events(gpii)`（`:742-746` 注释明确对齐 `0x99cc`）；外层 `gpi_handle_irq`（`gpi.c:830` 起，`0x90a4` 对照）全程持 `read_lock_irqsave(&gpii->pm_lock)` 并检查 `REG_ACCESS_VALID(gpii->pm_state)`；`gpi_process_events`（`gpi.c:1080-1137`）循环内回写 `ieob_clr_reg`（`:1130`）与 doorbell。逻辑等价且消除了 IEOB 丢失竞态。
11. **GPI probe DT 参数、ring 内存分配与普通 SPI 完成事件处理一致**
    - 原厂 `gpi.ko :: gpi_probe@0x526c`（3120B）读取 `qcom,max-num-gpii = 12`、`qcom,gpii-mask = 0x7e`、`qcom,gpi-ee-offset = 0x10000`、`qcom,ev-factor = 2`；ring 内存用一致性 DMA 分配（`dma_alloc_attrs` / GFP_KERNEL）。
    - 我们 `gpi.c:2183-2200` 读取 `dma-channels`（`sm8450.dtsi` 中为 12）、`dma-channel-mask`（`0x7e`）、match data `ee_offset`（对应 SM8475 的 `0x10000`）、`EV_FACTOR`（`gpi.c` 定义 2）；`gpi.c:1412-1414` 用 `dma_alloc_coherent(..., GFP_KERNEL)` 分配一致性内存。
    - 完成事件：原厂 `gpi_process_events@0x8078` 对 `0x22`（`XFER_COMPLETE_EV_TYPE`）在非 unlock TRE 模式下处理回调并释放描述符；我们 `gpi.c:1816` 令 `gpii->ieob_set = false`（故恒走统一回调填 `result.residue`），普通 SPI 传输结果等价，短包也会在上层 `spi_gsi_callback_result` 被 `residue` 检查拦住。
    - `dma-coherent` 位置正确：`stock-runtime.dts` 中 `dma-coherent` 位于 wrapper（`qupv3_*_geni_se`/`geniqup`）与 `gpi-dma` 节点；我们提交 `19a6975c3` 加在 `gpi_dma0/1/2` 和 `qupv3_id_0/1/2` 对应 wrapper 上，位置与原厂一致。
12. **I2C GENI（`i2c1@984000`）与 KTZ8866 背光硬件参数及协议一致**
    - KTZ8866 挂在 `i2c1` 地址 `0x11`：原厂 `i2c@984000` `interrupts` 为 SPI `0x25a`（GIC_SPI 级数一致）且触发类型 `0x04`（`IRQ_TYPE_LEVEL_HIGH`），我们 `sm8450.dtsi` i2c1 同为 `LEVEL_HIGH`；两边节点均未设 `clock-frequency`（默认 100kHz，KTZ8866 寄存器写为短 FIFO 传输，不走 DMA 分歧路径）。
    - 供电/使能 GPIO：原厂 `ktz8866@11` 的 `enp-gpio` = GPIO 66（`0x42`）、`enn-gpio` = GPIO 53（`0x35`）、`hwen-gpio` = GPIO 6（`0x06`）；我们 `sm8475-xiaomi-liuqin.dts:897-929` 中 `backlight_gpio_regulator_vsp`（ENP，GPIO66，见 `:121-131`）、`vsn`（ENN，GPIO53，见 `:109-119`）及 `backlight@11` 的 `enable-gpios = <&tlmm 6 GPIO_ACTIVE_HIGH>`（`:923`）完全对应。
    - 背光芯片寄存器协议：`msm_drm.ko :: ktz8866_backlight_update_status@0x17d438` 写 reg 8 `0x7f`（开灯）/`0x1f`（关灯）+ `usleep_range(10000, 10010)`，reg 4 = `level & 7`（LSB 3bit）、reg 5 = `level >> 3`；亮度曲线低段 `level = 1700 * bri / 2047`、高段 `(1700 ^ 0x7FF)`（`1700 ^ 0x7FF` 按位异或/算术值等价于 `2047 - 1700 = 347`，**不是笔误**），再查 `mi_bl_level_remap[]`。
    - 我们 `ktz8866.c:83-102` 的曲线公式、`BL_EN` 写 `0x7f`/`0x1f` 与 10ms `usleep_range`、`BL_BRT_LSB`/`BL_BRT_MSB` 写寄存器逻辑与原厂逐项一致。`ktz8866_probe@0x17d894` 原厂也只读 reg 1 设备 ID，无额外强制初始化寄存器序列。
    - 单芯片 compatible 选择正确：我们 `sm8475-xiaomi-liuqin.dts:917` 使用 `compatible = "kinetic,ktz8866"`（`reg = <0x11>`）而非 `ktz8866a`，避开了为 14 寸双芯片（`yudi`）设计的等待 `ktz8866b` `-EPROBE_DEFER` 死锁逻辑，与 liuqin 实机只有一颗芯片一致。

### C. 显示 / 背光控制 / `mi_display`（`msm_drm.ko`）

13. **`dsi_panel_reset` 硬件复位与 GPIO 上电序列已逐行对齐**
    - 原厂 `msm_drm.ko :: dsi_panel_reset@0x14cec4` 与 `drm-pwr.c` 中 `dsi_panel_enable@0x14e148`、`dsi_panel_post_enable@0x14e304`、`dsi_panel_disable@0x14e570` 对应流程：disp_en（LCD 供电使能）置 1 → reset sequence `usleep_range` → backlight enable GPIO 置 1 → lcd_mode_sel（若配置）→ test gpio 配为 input。
    - 我们 `dsi_panel.c:257-324` 的实现与上述顺序、延时参数一致。
14. **`sixzone` blob 大小 3104B 与版本校验（旧账已修复，复核确认）**
    - 原厂 `msm_drm.ko :: _dspp_sixzone_install_property@0xb5c00`：只接受 `version == 1`，调用 `sde_cp_crtc_install_blob_property(..., 3104)`。
    - 我们 `sde_color_processing.c:2966-2968` 传入 `sizeof(struct drm_msm_sixzone)`；`msm_drm_pp.h` 中 `SIXZONE_LUT_SIZE = 384`，结构体为 `u64 flags`（8）+ `5 * u32`（20）+ `curve[384]`（每项 `{__u32 p1; __u32 p0;}` 共 8B，`384*8 = 3072`），合计 `8+20+3072 = 3100`，按 8 字节对齐后 **`sizeof` 恰为 3104**；多余的 `curve_p2` 等旧字段已删净（grep 0 命中）。完全一致。
15. **`mi_fod_sync_info` DRM CRTC 属性已安装**
    - 原厂 `mi_sde_crtc_install_properties@0x178540` 安装 `mi_fod_sync_info` 属性；我们 `sde_crtc.c:6607-6610` 已通过 `msm_property_install_range` 安装 `mi_fod_sync_info`（范围 `0..0xFFFFFFFF`）。已对齐。
16. **ESD GPIO 解析、IRQ 注册与 `irq_check` 路径已对齐**（旧账已修复）
    - 原厂 `mi_dsi_panel_parse_esd_gpio_config@0x169174`、`mi_sde_connector_register_esd_irq@0x1789c8`、`mi_esd_err_irq_handle@0x178b94`（见 `drm-bl-esd.c`）：解析 `mi,esd-err-irq-gpio` 等属性并注册 ESD 错误中断。
    - 我们 `dsi_panel.c:3593-3710` 已解析 `mi,esd-err-irq-gpio`（及 `second`）实现 `irq_check` / `ESD_MODE_IRQ`，且提交 `dfa4a4586` 已在 handler 中处理 IRQ mask。已对齐。
17. **`sde_encoder_phys_vid_wait_for_active` 轮询次数、延时与日志级别和原厂一致**
    - 原厂 `sde_encoder_phys_vid_wait_for_active@0x856e4`（`drm-panel-misc.c`）：循环计数器从 -9 递增到 0 共 **10 次**，每次 `_const_udelay(2147500)`（换算即 **`udelay(500)`**，0.5ms）后检查 line count 是否落在窗口内；循环内的报错打印字符串首字节为 `"\x013"`（即内核 `KERN_ERR` 前缀，原厂本来就会在轮询失败时打 `KERN_ERR` 级日志）。
    - 我们 `sde_encoder_phys_vid.c:1355-1385`：`MAX_POLL_CNT` 为 10、每次 `udelay(POLL_TIME_USEC_FOR_LN_CNT)`（500us）、同样用 `SDE_ERROR_VIDENC`（对应 `KERN_ERR`）。参数与日志级别均与原厂一致，偶发刷屏不是移植偏差。
18. **DFPS 手写笔/帧率命令映射已移植且包含 `50Hz -> 48Hz` 特判**
    - 原厂 `mi_dsi_panel_match_fps_pen_setting@0x1764e0`：按 `144/120/90/60/50(映射到 48 组)/48/30` 映射到面板对应命令组下发（原厂 DT 中没有单独的 `pen-50hz` 命令组，故 50 复用 48）。
    - 我们 `dsi_panel.c:497-547` `dsi_panel_send_mi_dfps_fps_cmd` 已实现 `144/120/90/60` 各自独立枚举，`case 50: case 48:` 共用 `DSI_CMD_SET_MI_DISP_PEN_48HZ`（`:518-520`），`30` 对应 30Hz，且在 `sde_encoder.c:4692` kickoff 流程中经 `c_conn->ops.mi_dfps_kickoff` 调用。
    - （备注：我们 DTS `sm8475-liuqin-sde-display.dtsi:527-532` 的 pen 命令里比原厂 `stock-runtime.dts:31946-31951` 多含了 `fb 01` 字节序列，未观察到不良现象，且无证据有害，按噪音过滤原则不列为差异。）

---

### D. F01：GPU KGSL / SMMU / DMA-Heap / BT 电源

> 以下摘自 `F01.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F01-*.c`）：

以下各点均已核对源码（行号实测）与原厂 IDA 反编译 / ELF 表 / DT / 专有库证据，确认一致或差异无实际影响，后续审计不必重复：

1. **KGSL 原生 ioctl 命令码与结构体大小完全一致（64 位 + compat 双表）**
   - 从 `tmpdev/stock-ko/msm_kgsl.ko` ELF `.rodata` + 重定位表直接提取 `kgsl_ioctl_funcs`（`0x9890`，96×16B，50 个非空槽位）、`kgsl_compat_ioctl_funcs`（`0xa910`，96×16B）与 `adreno_ioctl_funcs`（80B，5 项；另 `adreno_compat_ioctl_funcs` 4 项），并用宿主 gcc 编译 `src/ack-7.3/include/uapi/linux/msm_kgsl.h` 精确计算每个 `IOCTL_KGSL_*` 的 `_IOWR` 值与 struct size。
   - 结果：stock 所有非空 generic ioctl 槽位的 `cmd` 值（含 `dir` 与 `_IOC_SIZE`，如 `0x02=0xc0180902`、`0x10=0xc0200910`、`0x34=0xc0300934`、`0x36=0xc0480936`、`0x3d=0xc038093d`、`0x45=0xc0300945`、`0x48=0xc0200948`、`0x4a=0xc040094a`、`0x56=0xc0200956`、`0x57=0xc0300957`、`0x58..0x5f` 全部一致）与我们的 `msm_kgsl.h` **零差异**。stock 为 0 的 `0x06/0x11/0x12/0x22/0x23/0x25/0x2e/0x30/0x31/0x38-0x3b/0x44/0x4b` 旧命令在我们的 `kgsl_ioctl_funcs`（`src/ack-7.3/drivers/gpu/msm/kgsl_ioctl.c:10-108`，`KGSL_IOCTL_FUNC` 在 `kgsl_device.h:18` 展开为按 `[_IOC_NR]` 指定初始化）中也均未绑定 handler（sparse `0x50-0x55` 在两边均 NULL -> `-ENOIOCTLCMD`）。adreno 专属 5 项 `0x38/0x39/0x3a/0x3b/0x4b` 与 `adreno_ioctl.c:221-227` 一致。
   - helper 逻辑一致：stock `kgsl_ioctl_helper@0x18804`（128B 栈缓冲 `_QWORD v22[16]`，上限 `>= 0x81` 拒绝，`min(ksize, usize)` 拷入/拷出，`-ENOIOCTLCMD = -515`）与我们 `kgsl_ioctl.c:110-170` 一致；stock `kgsl_ioctl@0x18a0c` 与 `kgsl_compat_ioctl@0x38bbc`、`adreno_ioctl@0x973e0`、`adreno_compat_ioctl@0xa3bbc` 的分派逻辑与我们的 `kgsl_ioctl.c:172-193`、`kgsl_compat.c:280-397`（`.compat_ioctl = kgsl_compat_ioctl` 在 `kgsl.c:4944`，`adreno.c:3390`）一致。
   - 抽查反编译验证字段偏移（`kgsl_ioctl_gpumem_alloc@0xa7c0`、`kgsl_ioctl_gpumem_alloc_id@0xa8a0`、`kgsl_ioctl_map_user_mem@0x8490` 等）：字段访问偏移与 `msm_kgsl.h` 64 位结构体布局相符；`kgsl_sync_fence_create@0x3a790` 与 `kgsl_ioctl_syncsource_signal_fence@0x3bf84` 的 timeline 引用计数、`dma_fence_init`/`sync_file_create` 流程与 `kgsl_sync.c` 一致。
   - 小瑕疵但不影响正确性：`adreno_ioctl.c:197` 括号误写成 `_IOC_SIZE(cmds[i].cmd > sizeof(data))`（恒为 0），实际 size 检查由 `kgsl_ioctl_copy_in/out` 的 `min(ksize, usize)` 保证且 adreno 5 项结构体均 ≤32B，无溢出风险（stock 同为小结构体），不报差异。

2. **12-25 KGSL 修复项在 7.3 仍然正确落实**
   - `KGSL_MMU_IOPGTABLE`：stock `kgsl_iommu_check_config@0xa6fc8` 检查 `of_device_is_compatible(phandle, "qcom,adreno-smmu")` 后 `features |= 0x40`（bit 6），`kgsl_iommu_getpagetable@0xaa734` 检查 `(a1[6] & 0x40)` 选择 `iopgtbl_pt_ops` 并设 VA 区间 `0x4000000000..0x8000000000`。我们 `kgsl_iommu.h`/`kgsl_mmu.h:149-174` 枚举顺序 `KGSL_MMU_64BIT=0, PAGED=1, ..., SMMU_APERTURE=5, IOPGTABLE=6`（`1<<6 = 0x40`），`src/ack-7.3/drivers/gpu/msm/kgsl_iommu.c:2513-2528` 同样对 `qcom,adreno-smmu` 执行 `set_bit(KGSL_MMU_IOPGTABLE)`；`arm-smmu-qcom.c:383-396` 的 `qcom_adreno_smmu_init_context` 对 GPU SID 0 与 `gfx3d_lpac` 设置 `IO_PGTABLE_QUIRK_ARM_TTBR1`，且 `kgsl_iommu.c:1241-1256` 通过 `adreno_smmu_priv->set_ttbr0_cfg` 切 TTBR0（与 `arm-smmu-qcom.c:271-319` `qcom_adreno_smmu_set_ttbr0_cfg` 对接正常）。
   - GMU AOP mailbox：stock `gen7_gmu_aop_send_acd_state@0x7e3f4` 发送 `"{class: gpu, res: acd, val: %d}"`（36B 缓冲、`ALIGN(size+1, 4)`、`mbox_send_message`），与我们 `adreno_gen7_gmu.c:1730-1752` 完全一致。DT `sm8475-xiaomi-liuqin.dts:3304-3305` 的 `mboxes = <&qmp_aop 0>`、`mbox-names = "aop"` 与 stock DT `stock-runtime.dts:19186-19187`（phandle `0x90` 即 `qcom,qmp-aop`）一致；GMU `reg`/`reg-names`/`interrupts`/`regulator-names`/`clocks`（ID `4,7,25,45,0,22` 及 `<&aoss_qmp>` 第 7 个 apb_pclk 时钟，`qcom,sm8450-gpucc.h` 与 stock 索引逐一核对）与 `clock-names` 均与 stock `stock-runtime.dts:19173-19188` 相同。
   - GPU DT 表参数：`qcom,gpu-pwrlevels`（13 档全部频率、`qcom,level`、bus-freq/min/max、`acd-level`、`cx-level`）与 `qcom,gpu-mempools`（6 项 page-size/reserved）经脚本逐项比较 **0 数值差异**；`reg`、`reg-names`、`chipid=0x7030002`、`initial-pwrlevel=11`、`ubwc-mode=4`、`bus-table-cnoc/ddr` 与 stock 一致。`qcom,tzone-names` 我们写 `"gpu-top-thermal", "gpu-bottom-thermal"` 对应 mainline DT 中实际存在的 thermal zone 名（stock `"gpuss-0/1"` 对应 vendor 命名），`kgsl_pwrctrl.c:1036-1041` 按名查 `thermal_zone_get_zone_by_name` 可命中，属合理适配。

3. **`ebc952e21`（adreno_smmu pm_runtime ref 绑定 CX GDSC 生命周期）与 `0fb571cbe`（`gpu_cx_gdsc` 加 `GENPD_FLAG_NO_STAY_ON`）专项审查：配对平衡、锁/顺序无明显问题，且真机已验证**
   - `src/ack-7.3/drivers/gpu/msm/kgsl_pwrctrl.c:1322-1379`：`enable_cx_gdsc` 在 `regulator_enable` 成功且 `!smmu_active` 时 `pm_runtime_resume_and_get(smmu_dev)` 并置 `smmu_active=true`；`disable_cx_gdsc` 先 `pm_runtime_put_sync_suspend`（清 `smmu_active=false`）再 `regulator_disable`。`smmu_dev` 在 `kgsl_iommu_bind`（`kgsl_iommu.c:2615-2622`）只记录指针不拿永久 ref，`kgsl_iommu_close`（:1575-1581）若仍 active 会释放。
   - 锁与调用序核对：`enable/disable_cx_gdsc` 的 GMU 路径（`adreno_gen7_gmu.c:1798/1865/1880/1937/2548` 与 `adreno_gen7_hwsched.c` 同族函数）均在 GMU boot/suspend 的 KGSL 电源状态机串行上下文中执行；`kgsl_pwrctrl_pwrrail`（`kgsl_pwrctrl.c:1422`）在 GMU 使能时提前 `return 0`，不会与 `enable_regulators` 叠加出第二路 `pwr->cx_gdsc` 嵌套 enable，故 `smmu_active` 布尔（而非计数）在实际路径上不会出现嵌套 get 后第一次 put 就释放的不匹配。
   - `arm-smmu.c:2287-2308` `arm_smmu_runtime_resume` 只做 `clk_bulk_enable` + `arm_smmu_device_reset`，而 `disable_cx_gdsc` 调用点都在 GPU/GMU halt、HFI stop 之后，`put_sync_suspend` 关 SMMU 时钟与 resume 时从软件 shadow 重写 CB 寄存器均发生在 GPU CX 已关/重开窗口内（CB0 TTBR 每次 `kgsl_mmu_start` 会重建），不会覆盖运行中的 CP_SMMU_TABLE_UPDATE。`sm8450.dtsi:2622` `adreno_smmu` 带 `power-domains = <&gpucc GPU_CX_GDSC>`，`dev->pm_domain` 非空，`arm-smmu.c:2248-2251` 正常使能 `pm_runtime` 和 20ms autosuspend。`notes/STATUS.md` 与 `notes/RETROSPECTIVE-ACK73-FULL-REPORT.md` 记录真机验证：`gpu_cx_gdsc off-0`、`GPU_CX_TO=0`、`GPU_FAULT=0` 全绿。

4. **KGSL secure sharedmem `hyp_assign` 与 `orig_nents` 使用正确**
   - `src/ack-7.3/drivers/gpu/msm/kgsl_sharedmem.c` 的 `kgsl_hyp_assign_table`（由 `lock_sgt`/`unlock_sgt` 调用）遍历 `sgt->orig_nents`（:618 起），失败时仅对已 assign 的前 `assigned` 个段做 HLOS RWX 回滚；`kgsl_free_secure_page`（:943-946）手工填 `sgt.nents = 1; sgt.orig_nents = 1` 并 `sg_init_table`；分配失败路径在 `kgsl_sharedmem.c:1646-1653` 对非 `-EADDRNOTAVAIL` 情况调 `kgsl_free_pages_from_sgt`（未回滚成功的安全页通过 `memdesc->sgt` 归属保护），无 `nents` 误用。
   - `kgsl_iommu.c:569` `_iommu_map_sg` 传 `sgt->orig_nents` 给 `iommu_map_sg`；`_iopgtbl_map_sg`（:335）用 `sgt->nents` 但该自建表仅本地未经 DMA 映射（`nents == orig_nents`），映射失败也有 `_iopgtbl_unmap` 回滚。

5. **qcom_dma_heap_secure_utils / mem_buf_stub 的 `hyp_assign`/`orig_nents` 与部分失败回滚本身正确**
   - `src/ack-7.3/drivers/dma-buf/heaps/qcom_dma_heap_secure_utils.c:65,94,262,301` 全部使用 `sgt->orig_nents` 遍历及回滚前 `assigned` 段，回滚源掩码为 `dst_bits`（当前拥有方）并恢复正确权限；`vmid` 范围校验 `<64`（:49,56）。
   - `mem_buf_stub.c` 的 `mem_buf_lend_hyp_assign`（:290-377）、`mem_buf_reclaim_hyp_assign`（:379-408）均用 `orig_nents`，lend 前做 cache clean+invalidate（:323-330），部分回滚失败时返回 `-EADDRNOTAVAIL` 并通过 `get_dma_buf` 额外钉住 dmabuf 引用（:458）防止 `release` 把非 HLOS 页释放回 HLOS（安全方向正确）。`mem_buf_vmperm_release`（:91-104）reclaim 失败时同样保留引用不释放底层 buffer。安全 carveout 释放 `sc_heap_free`（`qcom_carveout_heap.c:531-537`）只在 `qcom_is_buffer_hlos_accessible(token)` 为真时清零页面，避免对 HLOS 无权限的安全页写零触发 XPU。

6. **`qcom_sg_ops.c` 与 mainline 7.3 `dma_map_sgtable` 交互（commit `36ac21f5b`）及 `mmap` 引用配对**
   - `.config` 中 `CONFIG_QCOM_LAZY_MAPPING` 未设置，`qcom_sg_map_dma_buf`（`qcom_sg_ops.c:128-139`）与 `qcom_sg_unmap_dma_buf`（:170-176）两侧走完全一致的 `else` 分支 `dma_map_sgtable`/`dma_unmap_sgtable`（`attrs & ~DMA_ATTR_DELAYED_UNMAP`），map/unmap 对称，`vmperm` pin/unpin 与 `a->mapped` 配对正确（`begin/end_cpu_access` :201-205/:232-236 只对 `a->mapped` 的 attachment 做 sync）。
   - `qcom_sg_mmap`（`qcom_sg_ops.c:387-433`）正常 `mmap`/`munmap` 的 `vmperm` pin/unpin 平衡：:397 的 pin 即该初始 VMA 的持有引用，初次 `mmap` 不调用 `vm_ops->open`，`munmap` 时 `.close` unpin 一次恰好释放；`.open`（:368-373）只在 fork/mremap 复制 VMA 时调用并对应增加一次 pin。极小理论边角仅在 `remap_pfn_range` 中途失败返回且内核随后调用 `.close` 时多 unpin 一次，正常路径无泄漏、不报差异。

7. **`btpower.ko` vs `drivers/bluetooth/btpower.c`：核心逻辑、ioctl、GPIO/时序、regulator 全部一致，0 条差异**
   - 节点与 DT：stock `bt_qca6490`（`stock-runtime.dts:1309-1334`）`compatible="qcom,qca6490"`，GPIO `wl-reset=80`、`bt-reset=81`、`bt-sw-ctrl=82`、`xo-clk=204`；我们 `sm8475-xiaomi-liuqin.dts:482-512` 完全一致。vreg config（io/aon/dig/rfacmn/rfa-0p8/rfa1/rfa2/asd 的 min/max/load/retention 数值）逐项比对与 stock `-config` 单元一致。struct 布局核对：stock probe 中 `bt_power_pdata` 大小 0xb8=184B，各字段偏移（`bt_gpio_sys_rst`@8、`wl_gpio_sys_rst`@12、`bt_sw_ctrl`@16、`bt_debug`@20、`xo_clk`@24、`slim_dev`@32、`vreg_info`@40、`clk`@48、`setup`@56、`compatible[32]`@64、`num_vregs`@96、`mbox_client`@104、`mbox_chan`@160、`vreg_ipa`@168）与我们的 `include/linux/btpower.h` 在未定义 `CONFIG_MSM_BT_OOBS` 时的布局逐一吻合（`.config` 未开 `MSM_BT_OOBS`）。
   - ioctl：stock `bt_ioctl@0x36f8` 命令码 `0xbfac`(SLIM_TEST 直接返回 0)、`0xbfad`(PWR_CTRL，pwr_state 缓存去重)、`0xbfae`(CHIPSET_VERS)、`0xbfaf`(GET_CHIPSET_ID，copy_to_user `compatible` 32B)、`0xbfb0`(CHECK_SW_CTRL)、`0xbfb1`(GETVAL_POWER_SRCS，`bt_power_src_status` 32 个 int=128B，索引越界检查 `<0x20`) 和 `0xbfc0`(SET_IPA_TCS_INFO)；与我们 `btpower.c:1186-1325` 和 `btpower.h` 宏完全一致，无 OOBS `0xbfd0/0xbfd1`（两边均未开）。`init_module@0x3e8c` 注册 `"bt"` 字符设备与 `/dev/btpower` 节点（`btpower.c:1343-1375`）一致；rfkill `"bt_power"` + `rfkill_init_sw_state(rfkill, 1)`、`extldo` 属性 `"false\n"`（`btpower_rfkill_probe` vs `bt_power_probe@0x22d4` 尾部、`extldo_show@0x36c0`）一致。
   - 电源/GPIO 时序：`bluetooth_power@0x29b4`、`bt_configure_gpios@0x2fd4`、`bt_power_vreg_set@0x2c20`、`btpower_set_xo_clk_gpio_state@0x3510` 与我们的 `btpower.c:270-957` 在 vreg 开关顺序、电压/load 设置、BT_EN 先低 50ms、WLAN reset（gpio80）高低分支、XO CLK 拉高后 100-200us 再抬 BT_EN、随后 4-6ms 拉低 XO CLK、BT_OFF 拉低 100ms、掉电 set_voltage(0)+set_load(0) 均一致。
   - 两个看似差异、实为一致噪声的排除：
     - stock `bt_configure_gpios@0x2fd4` 比我们的源码多出 `tsens` thermal zone 低温 500ms 放电分支，但 stock DT `bt_qca6490` 里**没有 `tsens` 属性**（实测 `grep` 为空），stock `bt_power_probe@0x22d4` 的 `of_property_read_string(np, "tsens", ...)` 在真机必然失败且 pdata 以 `__GFP_ZERO` 分配为 NULL，因此 stock 运行时同样走 `n100 = 100`（`msleep(100)`）分支，与我们的硬编码 `msleep(100)`（`btpower.c:576`）运行时行为完全相同。
     - `btpower_aop_mbox_init@0x2210` 的 `mbox_request_channel` 因 stock DT `bt_qca6490` 同样没有 `mboxes` 属性而失败（`bt_power_probe` 忽略其返回值），我们的 dmesg `mbox_request_channel: can't parse "mboxes" property` 与 stock 完全一致；后续 `BT_CMD_SET_IPA_TCS_INFO` 有 `!mbox_chan` 空值保护。
   - BT 扫描/配对补充建议（非代码差异）：BT ON 已验证，`btpower` 侧无异常。扫描/配对未测建议优先查 UART 链路状态与固件 patch 下载（`uart20` 4 线 gpio76/77/78/79、QTI BT HAL 打开 `/dev/ttyHS0` 做 `SetBaudRateReq`）。`RETROSPECTIVE-ACK73-FULL-REPORT.md` 已记录 7.3 `qcom_geni_serial_set_mctrl` `TIOCM_RTS` 门控问题修复，本次可在真机开 BT 扫描时用 HCI snoop/`dmesg` 确认 `SetBaudRateReq` 与唤醒交互（属集成验证项，非 `btpower.c` 缺陷）。

---
### E. F02：Camera / Flash / Synx

> 以下摘自 `F02.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F02-*.c`）：

1. **`cam_packet_util_validate_packet` / `validate_cmd_desc`**：原厂 `camera.ko :: cam_packet_util_validate_packet@0x225c4`、`cam_packet_util_validate_cmd_desc@0x22540` vs 我们 `src/ack-7.3/techpack/camera/drivers/cam_utils/cam_packet_util.c:46-107`。逐项核对：`packet->header.size <= remain_len` 且非 0；`offsetof(cam_packet,payload)=56`；`sizeof(cam_cmd_buf_desc)=24`、`sizeof(cam_buf_io_cfg)=256`（`CAM_PACKET_MAX_PLANES=3` 实算 256）、`sizeof(cam_patch_desc)=16` 与原厂乘法/移位（`24*n`、`n<<8`、`16*n`）一致；`length <= size && mem_handle > 0` 一致。12-25 `5b31f4d0f` 边界修复真实生效。
2. **`cam_packet_util_get_kmd_buffer`**：原厂 `@0x22734` vs 我们 `cam_packet_util.c:109-194`。原厂同样**不做** `size - length >= remain_len` 拒绝（只做 `offset < len`、`size <= len-offset`、`kmd_cmd_buf_offset < remain_len` 检查），我们的 `min_t(size_t, size - length, remain_len)` 钳制比原厂更安全且与 `5b31f4d0f` 修复目标一致；`cam_mem_put_cpu_buf` 释放配对无误（`get_cmd_mem_addr` 内错误路径先 put，外层直接返回不重复 put）。
3. **`cam_isp` 帧率/batchsize/HFR 补丁**：
   - `cam_isp_blob_hfr_update`：原厂 `camera.ko :: cam_isp_blob_hfr_update@0xd508c`（已用 `objdump` 核对 `0xd51ac bl cam_isp_add_cmd_buf_update` 处全部寄存器参数：`x0=hw_mgr_res, w1=blob_type, w2=4=CAM_ISP_HW_CMD_GET_HFR_UPDATE, w3=base_info->idx, x4=cmd_buf_addr, x5=kmd_buf_remain_size, x6=port_hfr_config, x7=&bytes_used`）vs 我们 `techpack/camera/drivers/cam_isp/isp_hw_mgr/cam_ife_hw_mgr.c:7852-7937`，参数与 `res_list_sfe_out`（`hw_type==CAM_ISP_HW_TYPE_SFE`）/`res_list_ife_out` 选择完全一致。
   - `cam_isp_GetFrameBatchsize`：原厂 `@0xd8274` 存在，但对原厂整个 `.text` 执行 `objdump -d | grep 'bl\s*d8274'` 无任何直接调用点（死代码/调试残留），我们未移植无影响。
   - `cam_isp_detect_framerate`：原厂 `camera.ko :: cam_isp_detect_framerate@0xd812c` 仅在 `debug_mdl` bit31 打开时打 `CAM_DBG`（`MI-CAM-PERF`），不写硬件、不发事件；我们 `cam_isp_context.c:1425-1462` 同样只打 `CAM_DBG`（`__cam_isp_ctx_send_sof_timestamp` 中 `frame_interval>=2` 调用也与原厂 `0xdd638 cmp w1,#2` 一致），仅日志格式略有差异，无 ABI/硬件影响。
4. **`cam_sync_*` 生命周期/引用/合并/ioctl**：原厂 `cam_sync_get_obj_ref@0x3e424`、`cam_sync_put_obj_ref@0x3e59c`、`cam_sync_merge@0x3df54`、`cam_sync_signal@0x3daac`、`cam_sync_wait@0x3e864`、`cam_sync_dev_ioctl@0x3f8a4` vs 我们 `drivers/cam_sync/cam_sync.c:50-85,300-480,505-847`。`get_obj_ref` 在 `spin_lock` 下检查 `state == CAM_SYNC_STATE_ACTIVE(1)` 再 `atomic_inc`，`merge` 用 `cam_common_util_remove_duplicate_arr` 拒绝重复项、`num_objs` 上限 2048，ioctl id 0–6 与 payload size（68/68/8/16/24/24/16）、`copy_from_user`/`copy_to_user` 行为一致（包括原厂 `SYNC_SIGNAL` handler 中 `get_obj_ref` 不配对 put 的原样行为，两边一致，非我们引入）。`cam_sync` 使用 `SYNX` 内核绑定而非自行造 fence，未发现 dmesg `cam_sync_get_obj_ref` 报错。
5. **synx UAPI ioctl 与 session 管理**：原厂 `synx-driver.ko :: synx_ioctl@0x6e64` 要求 `cmd == 0xC0187382`（与我们 `_IOWR('s', 130, 24字节struct)` 一致），id 0–11（`SYNX_CREATE=0`…`SYNX_EXPORT=11`）及对应 payload size（68, 68, 8, 16, 40, 40, 16, 24, 8, 8, 16, 16）与 `include/uapi/media/synx.h` 及 `synx.c:1169-1549` 完全一致（含 `SYNX_WAIT` 把 24 字节 `k_ioctl` 拷回 `arg`、`IMPORT/EXPORT` 失败返回 `-EINVAL` 等细节）。`synx_initialize@0x644c` / `synx_uninitialize@0x66dc` / `synx_get_client@0xa278` vs 我们 `synx.c:1642-1717` 与 `synx_util.c:1102-1132` 一致（`unique_id` 非零随机字节 + 低 8 位槽号、双 `put_client` 释放）。`after-ida-all-dmesg.txt` 中 `session 0 not available` / `synx_uninitialize: invalid session id 0` 源于调用方对 session_id=0（未初始化或用户态传 0）调 `uninitialize`，原厂对 session 0 同样打印 `unk_2A92` 并返回 `-EINVAL`（`synx_get_client` 会因 `client->id != 0` 拒绝），非 synx 驱动回归。
6. **`hash_key_data` 容器 kref 保护本身已生效**：`synx_util.c:1275-1282`（`kref_init`）、`:1305-1342`（`retrieve_data` 在 spinlock_bh 内 `kref_get`）、`:1344-1381`（`release_data` 原子摘除并返回 entry）、所有 `release_data` 调用点（`synx.c:235-238,269-272,957-963,1839-1847`、`synx_util.c:163-166,639-643`）均已改为 `kref_put(&entry->refcount, synx_util_destroy_data)` 而非直接 `kfree`——旧轮次的哈希 entry UAF 已修复（但伴随产生第 2 条所述 `synx_coredata` 引用问题）。
7. **flash（`leds-qti-flash` 主体 + `camera` flash PMIC 联动）**：
   - `leds-qti-flash` 中 `qcom,secure-vm` 跳过电池计算返回 2000 mA、热降额（`leds-qti-flash.c:1010-1051` 写 `0x7A` OTST1 阈值 `0x13/0x10`、`0x78` OTST2 阈值 `0x30`、读 `STATUS2(0x07)` 的 OTST1 bit5 `0x20` / OTST2 bit4 `0x10` 再 min 钳制）与原厂 `qti_flash_led_get_max_avail_current@0x2558` 一致；diff 中 `qti_flash_switch_enable` 等 8 个 stock-only 符号在我们源码中均存在，属 static inline 编译差异。
   - `techpack/camera` 中 `cam_flash_pmic_apply_setting`（我们 `cam_flash_core.c:891-1082`）与原厂 `camera.ko :: cam_flash_pmic_apply_setting@0x14bf04` 的 `req_id==0`（`INIT_FIRE`=16、`WIDGET`=14、`RER`=12）及 RT 分支 opcode 1/2/3/4/127 状态与参数处理逻辑一致；`cam_flash_low@0x14c91c`/`cam_flash_high@0x14c818`/`cam_flash_off@0x14b4ac` 一致（我们 `cam_flash_off` 多返回 i2c streamoff 的 `rc`，PMIC flash 下 `is_settings_valid` 为 0 故恒返回 0）。
   - dmesg（`after-ida-all-dmesg.txt`）中 `cam_get_source_node_info: flash-type read failed rc=-22` 与 `op-current prop unavailable: -22` 属**原厂固有行为**：`stock-runtime.dts` 的 `camera-flash@0` 无 `flash-type`、`qcom,torch_0` 无 `qcom,current-ma`；原厂 `cam_flash_get_dt_data@0x14f304`（内联 `cam_get_source_node_info`）同样读这两个属性并在失败时打 `CAM_ERR`（行号 87）和 `CAM_WARN`（行号 259），函数继续返回 0 正常 bind。DT 中 `switch-source/torch-source/flash-source` phandle 指向与原厂一致。本机无 OIS DT 节点（`stock-runtime.dts` 只有 `qcom,actuator0`，无 OIS 设备），故 `cam_bu24618_eis_fw_download` 等 4 个 OIS 厂商固件函数虽在我们 `cam_ois_core.c:490-521` 只是转调通用 `cam_ois_fw_download`（原厂 `cam_ois_pkt_parse@0x13172c` 内有 RUMBAS4H/SEM1217S 专用校验/重试序列），**在 liuqin 硬件上不触发**（未作为 P1 上报；若未来换带 OIS 模组需补全）。
8. **dmesg 其他 camera 信息核查（均非本批次模块回归）**：
   - `cam_vfe_hw_init: 265 inval param` ×3：原厂 `cam_vfe_hw_init@0x8c334` 对 `cam_vfe_hw_list[i].hw_intf == NULL` 同样打 `CAM_ERR` 并返回 `-ENODEV`；`cam_ife_hw_mgr_init`（我们 `cam_ife_hw_mgr.c:13800` 循环 `i < CAM_IFE_HW_NUM_MAX`）对未填充槽位忽略 `rc` 继续，属原厂预期日志。
   - `hfi_send_freq_info: 544 HFI interface not setup`：原厂 `hfi_send_freq_info@0x1039d4` 在 `!g_hfi` 时同样打 `CAM_ERR` 并返回 `-ENODEV`（-19），`dbg_lvl & 0x20` 检查与我们 `cam_icp/hfi.c:536-550` 一致；调用方 `lx7_soc.c:149` 忽略返回值，随后 `cam_icp_mgr_hw_open` FW download 成功。
   - `after-ida-all-dmesg.txt` 中 `cameraserver` 多次重启发生在 6.12 旧内核（12-26 00:40）环境，主简报已确认后续 50MP/20MP 预览与 JPEG 拍照通过验收；`tmpdev/last-dmesg.txt`（12-26 13:15）中未加载 `camera.ko` 日志（只有 DT camcc `sync_state() pending` 常规提示），其中大量 `arm-smmu 15000000.iommu` fault 的 SID `0x2800/0x2c00`、IOVA `0xb8xxxxxx` 不属于已分配的相机 SMMU 流（相机 SMMU CB 在 group 16–19/32–35），非本模块证据（建议主控交给 SMMU/显示或外设对应负责人看 SID 归属）。
9. **CSIPHY Xiaomi 分支核实（过滤假差异）**：原厂 `cam_csiphy_parse_dt_info@0x122df8` 通过 `.rela.text` 重定位核实仅在 `of_device_is_compatible(node, "qcom,csiphy-v2.1.3-xiaomi-l2s"/"l3s"/"l1"/"l18"/"m11a")` 匹配时才选用 `data_rate_delta_table_2_1_3_xiaomi_*` 和 `csiphy_2ph_v2_1_3_reg_m11a`。liuqin `stock-runtime.dts` 六个 csiphy 节点 compatible 均为 `"qcom,csiphy-v2.1.3"`（选择普通 `csiphy_2ph_v2_1_3_reg` + `data_rate_delta_table_2_1_3`），与我们 `cam_csiphy_soc.c:511-528` 完全一致。`cam_csiphy_cphy_data_rate_config`（`cam_csiphy_core.c:957`）、`cam_csiphy_prgm_cmn_data`（`:384`）在我们源码中存在，diff 中的 stock-only 是 static 内联差异。DT 的 clock-rates、rgltr 电压、reg-cam-base 等与原厂一致。
10. **CRM / IFE / CCI / SMMU / 恢复路径已核对一致的部分**：
    - `cam_ife_hw_mgr_do_error_recovery`：原厂 `camera.ko :: cam_ife_hw_mgr_do_error_recovery@0xcb1f0` vs 我们 `cam_ife_hw_mgr.c:12283-12316`（`kmemdup`、`cam_req_mgr_workq_get_task`、`process_cb=cam_context_handle_hw_recovery`、逐 context `atomic_inc_return(&ctx->recovery_id)` 写入 `id[i]`、`enqueue_task` 到 `affected_ctx[0]->common.cb_priv` 优先级 0）一致。
    - `cfe4254c2`（`cam_ife_hw_mgr.c:5518-5638` `axi_path` UBSAN 指针替换）：仅将 `&bw_config->axi_path[0]` 赋给 `cfg_path` 后以 `cfg_path[i]` 访问，循环条件、`num_paths` 遍历、`usage_data`/`path_data_type` 过滤条件与 `memcpy` 字节数均未变，与原厂 `cam_isp_classify_vote_info@0xd5f40`（`56*i` 字节步长、`usage_data` 比较、16 项上限检查）逻辑等价，无 UBSAN 行为改变。
    - `cam_cci_read`/`cam_cci_wait`/`cam_cci_flush_queue`：原厂 `cam_cci_read@0x118718`、`cam_cci_wait@0x11b3c0`、`cam_cci_flush_queue@0x11994c`、`cam_cci_init_master@0x11bce4` 超时参数 `375` jiffies 为 5.10 HZ=250 下 `msecs_to_jiffies(1500)` 常量折叠，我们 `CCI_TIMEOUT = msecs_to_jiffies(1500)`（`cam_cci_dev.h:45`）墙钟时间一致；reset mask `0x3F1`/`0x3F001`（`0x3f1`/`0x3f001`）、重试上限 4、FIFO 首字节（SID 字节）跳过逻辑均一致（`cam_cci_core.c:40-160,276-305,1300-1507`）。
    - `cam_smmu_map_buffer_validate`：原厂 `camera.ko :: cam_smmu_map_buffer_validate@0x3a538` 对 `CAM_SMMU_REGION_SHARED` 同样 `dma_buf_map_attachment` -> `iommu_map_sg(domain, iova, sgl, orig_nents, prot)` -> 末尾立即 `dma_buf_unmap_attachment` 并在 release 时只做 `iommu_unmap` + `iommu_free_iova` + `dma_buf_detach`；我们 `cam_smmu_api.c:2150-2278,2398-2436` 完全一致（`sg_table` 偏移 +12 即 `orig_nents`，两边都用 `orig_nents`）。`cam_compat.c:417-435` 使用 `dma_buf_map_attachment_unlocked`/`unmap_..._unlocked` 在 7.3 内部自行 `dma_resv_lock`（已核对 `src/ack-7.3/drivers/dma-buf/dma-buf.c:1276-1295`），无锁缺失。
    - ICP `HFI_ERR_SYS_FATAL` 触发 `BUG()`：原厂 `cam_icp_mgr_process_msg@0xf4338`（`case 131080` = `HFI_MSG_TYPE_SYS_EVENT_NOTIFY`，伪代码末段）在 `event_id==1` 且 `event_data1==1`（`HFI_ERR_SYS_FATAL`）时打 `received HFI_ERR_SYS_FATAL` 并执行 `__break(0x800u)`（`BUG()`）；与我们 `cam_icp_hw_mgr.c:2561-2566` 完全一致（属原厂策略，非我们新增 panic）。`cam_icp_mgr_trigger_recovery@0xf54ac` 与我们 `cam_icp_hw_mgr.c:2519-2541`（检查 `hw_mgr->recovery` 原子位、打 SFR、调 GDSC 控制与 `cam_icp_ipebps_reset`、置 `recovery=1`）结构一致。
    - `msm_camera_fill_vreg_params`：原厂 `camera.ko :: msm_camera_fill_vreg_params@0x1424e4` vs 我们 `cam_sensor_utils/cam_sensor_util.c:971+`（`VALIDATE_VOLTAGE` 检查 `config_val` 非零且在 min/max 内后同时覆盖 `rgltr_min_volt` 与 `rgltr_max_volt`，找不到 regulator 时 `seq_val = INVALID_VREG = 100`，`num_vreg` 1..10）一致；`9a158284e` 把 `cam_vana1` DT 电压上下限对齐 8mV 步进可避免后续 `regulator_set_voltage` 步进失败。
    - `__cam_req_mgr_validate_crm_wd_timer` 除第 1 条的 5000/1000 常量外，其槽位索引、`(req_id_a & req_id_b) != -1` 判断（等价于两者不都为 -1）、`spin_lock_bh` 与 `watchdog != NULL` 分支条件均与原厂一致；link deactivate 也会清 `skip_init_frame`（`cam_req_mgr_core.c:4651`）。
    - 用户态 `/proc`、`/sys` 相机节点核查：`camera.qcom.so`（`liuqin/.../lib64/hw/`）、`camera.xiaomi.so`、`vendor.xiaomi.hardware.quickcamera@1.0-impl.so`、`libcom.xiaomi.debug.so` 的 strings 与 `userspace-abi/hal-sys-dev-proc-paths.txt` 中，无 `/proc/cameralog` 或我们内核缺失的相机专有 `/proc`、`/sys` 节点（仅 `/dev/media%d`、`/dev/cpuctl/camera-daemon`、`/sys/class/thermal/thermal_message/{board_sensor_temp,flash_state}` 等通用节点）。原厂 `camera.ko` strings 亦无 `cameralog` 或自建 procfs 节点。`hal-sys-dev-proc-paths.txt` 中 `flash_state`/`board_sensor_temp` 属热管理框架节点（非本组模块，主控可交 thermal 组确认存在）。

11. **`axi_path` UBSAN 与 `cfe4254c2` 完整性核查（无残留越界）**：`struct cam_isp_bw_config_v2` 的 `axi_path[1]` 位于带 `__DECLARE_FLEX_ARRAY` 的 union 中（`cam_isp.h:640-645`）。直接对只读产物 `src/ack-7.3/techpack/camera/camera.ko` 运行 `objdump -dr` 扫描 `__ubsan_handle_out_of_bounds` 调用点，确认 `cam_isp_classify_vote_info` 已**零调用**（`cfe4254c2` 彻底清除了该函数 UBSAN 告警）。其它 `axi_path[i]` 索引（`cam_sfe_top.c:345-369`、`cam_vfe_top_common.c:307` 等）在反汇编中的边界比较常数为 `#0xf`（16 路径上限，非 1），且有 `num_paths + req > CAM_CPAS_MAX_PATHS_PER_CLIENT` 前置拒绝；内核 UBSAN 非 panic 模式（dmesg 中其它 techpack UBSAN 仅 WARN+taint）。无遗留问题。
12. **全部 `cam_common_wait_for_completion_timeout` 超时参数地毯式核对（除第 5、6 条外全部一致）**：stock `camera.ko` 中该函数（`@0x297a4`）共 43 处直接 `bl` 调用点，提取每处 `w1` jiffies 立即数与我们源码逐一核对（两边 `CONFIG_HZ` 均为 250，`cam_common_wait_for_completion_timeout` 均只乘 `timeout_multiplier`（默认 1）后传 `wait_for_completion_timeout`）：CDM BL FIFO 等待 2000 ms→500 jiffies、CDM reset/handle_error/deinit 300 ms→75 jiffies（`CAM_CDM_HW_RESET_TIMEOUT=300`）、`cam_vfe_reset` 裸写 500 jiffies、CSIDv1 `global_reset`/`hw_reset` 100 ms→25 jiffies、`cam_ife_csid_path_reset` 1000 ms→250 jiffies、CCI 全部 1500 ms→375 jiffies、JPEG reset/stop `msecs_to_jiffies(500)`→125 jiffies、ICP `acquire_hw`/`process_stream_settings`/`__power_collapse`/`hw_open`/`send_fw_init`/`config_io`/`create_handle`/`ping` 5000 ms→1250 jiffies、ICP `abort_handle`/`enqueue_abort`/`destroy_handle` 1000 ms→250 jiffies、CRM `flush_requests` `CAM_REQ_MGR_SCHED_REQ_TIMEOUT=1000`→250 jiffies、`cam_ife_mgr_stop_hw` `msecs_to_jiffies(10)`→3 jiffies、`cam_ife_mgr_cmd` `msecs_to_jiffies(30)`→8 jiffies，全部一致。
13. **CDM 核心提交/复位/错误恢复一致**：stock `cam_cdm_process_cmd@0x556b0`、`cam_cdm_submit_bls@0x53140`、`cam_hw_cdm_reset_hw@0x5aad4`、`cam_hw_cdm_reset_cleanup@0x5aed8`、`cam_hw_cdm_handle_error_info@0x5b09c`、`cam_hw_cdm_submit_bl@0x590a4`、`cam_hw_cdm_handle_error@0x5b758` vs 我们 `cam_cdm_core_common.c:458-833`、`cam_cdm_intf.c:273-480`、`cam_cdm_hw_core.c:938-1208,1643-1901`。逐项核对：BL 长度上限 `0x100000`（`CAM_CDM_MAX_BL_LENGTH`）、`bl_tag` 按 `%(bl_depth - 1)` 回绕、提交前检查 `ERROR_HW_STATUS(5)/RESET_HW_STATUS(4)` 返回 `-EAGAIN(-11)`、锁顺序 `fifo_lock` → `client->lock`、复位 mask 值 `0x70003`（458755）与 `reset_val |= 1 << (i + 3)`（`CAM_CDM_BL_FIFO_FLUSH_SHIFT=3`）、复位完成后先 `set_cdm_core_cfg`/`set_cdm_blfifo_cfg` 再 `reset_cleanup`、`handle_error_info` 中 `RESET_ERR_STATUS(7)` 位决定其余节点通知 `HW_ERROR(7)` 或 `HW_RESUBMIT(6)`、命中句柄节点通知 `HW_FLUSH(5)`、非 flush 通知 `HW_RESET_DONE(4)`、出错 fifo 首节点 `request_type==1(CLIENT)` 通知 `HW_ERROR(7)`、当前 fifo 提取 `(reg >> 22) & 3` 与 `CAM_CDM_CURRENT_BL_FIFO(0xC00000)>>22` 一致。`cam_hw_cdm_handle_error` 转调 `handle_error_info`（我们 `cam_cdm_hw_core.c:1865-1877`）与原厂 36 字节跳板一致。`cam_cdm_intf` 各导出接口 `hw_index < CAM_CDM_INTF_MGR_MAX_SUPPORTED_CDM`（`CAM_CDM_GET_HW_IDX` 已带 `0xF` 掩码，宏展开等价 stock `HIWORD&0xF`）无越界。`cam_cdm_process_cmd` case 6 检查 `arg_size==4` 只把 `handle` 传给 `cam_hw_cdm_hang_detect`（原厂读 `src[1]` 但 `hang_detect` 实际不消费第二参数），一致。
14. **`cam_smmu` 页故障回调与 coherency/force_cache 校验一致**：stock `cam_smmu_iommu_fault_handler@0x3cbac`、`cam_smmu_page_fault_work@0x3b24c`、`cam_smmu_need_force_alloc_cached@0x33314`、`cam_smmu_set_client_page_fault_handler@0x3359c` vs 我们 `cam_smmu_api.c:434-537,539-582,683-803,846-900`。fault handler 在 `pf_count > g_num_pf_handled` 时限流并返回 0；分配 payload（GFP_ATOMIC）挂入 `payload_list` 后**同步直接调用** `cam_smmu_page_fault_work`（不 queue work），最后返回 `-ENOSYS(-38)` 交 iommu 核心处理；`page_fault_work` 每次处理链表头 1 项、`cam_check_iommu_faults`、查找最近 mapping 后按槽 0..5 依次调已注册回调、`cam_smmu_dump_cb_info` 并 `kfree`（6 个 handler 上限、注销清槽减 `cb_count` 一致）；`need_force_alloc_cached` 的 NO_COHERENCY/DMA_COHERENT 与 `force_cache_allocs` 匹配规则及跨非 secure CB 模式一致性校验均相同。未发现 fault 路径主动 panic/BUG。
15. **CRM SOF freeze 看门狗回调一致**：stock `__cam_req_mgr_sof_freeze@0x9500`、`__cam_req_mgr_process_sof_freeze@0xd574` vs 我们 `cam_req_mgr_core.c:2222-2321`。timer 回调获取 `crm_workq_task`、写 `type=CRM_WORKQ_TASK_NOTIFY_FREEZE(7)`、`process_cb=__cam_req_mgr_process_sof_freeze`、优先级 0 入队一致；process 中 `session` 检查、`in_q->last_applied_idx`（stock 因打印参数被优化只残留 `slot[48]` UBSAN 检查）、`watchdog->pause_timer` 为真时直接返回 0、`__cam_req_mgr_send_evt(0, CAM_REQ_MGR_LINK_EVT_SOF_FREEZE(3), CRM_KMD_ERR_FATAL(2), link)` 以及 `msg` 字段（`session_hdl` 偏移 0、`error_type=CAM_REQ_MGR_ERROR_TYPE_SOF_FREEZE(4)` 偏移 8、`link_hdl` 偏移 36）和 `cam_req_mgr_notify_message(&msg, V4L_EVENT_CAM_REQ_MGR_ERROR(1), V4L_EVENT_CAM_REQ_MGR_EVENT)` 全部一致。
16. **传感器电源序列主体一致（附 2 个不影响本机的边角说明）**：stock `cam_sensor_core_power_up@0x144a00`、`cam_sensor_util_power_down@0x145824`、`cam_sensor_power_up@0x139ebc`、`cam_sensor_power_down@0x137f78` vs 我们 `cam_sensor_util.c:2001-2492`、`cam_sensor_core.c:1452-1580`。核对一致：regulator enable/disable 均传 `(rgltr, name, min_volt, max_volt, op_mode, delay)`、`INVALID_VREG=100` 跳过、GPIO 类 `seq_type` 传 `config_val` 而 regulator 类末尾 `handle_reg_gpio` 传 1、MCLK 查找 `"cam_clk"` regulator 并使能所有 `num_clk` 时钟、失败回滚逆序遍历（MCLK 逆序 `clk_disable` + `cam_config_mclk_reg`，regulator disable 失败置 `soc_info->rgltr[i]=NULL` 并拉低 GPIO），回滚末尾 suspend pinctrl、`devm_pinctrl_put`、`cam_sensor_util_request_gpio_table(soc_info, 0)` 并返回 `-EINVAL`；delay `>20` 用 `msleep` 否则 `usleep_range(ms*1000, ms*1000+1000)`；BoB PWM 开关与 AON 失败返回逻辑一致。边角说明（**均不作为差异上报**）：① 原厂 `cam_sensor_power_up` 在 `is_aon_user` 时于 `cam_sensor_core_power_up` 前后各调 1 次 `aon_ops(1)`（`power_down` 连续调 2 次 `aon_ops(0)`），我们只各调 1 次；但 `is_aon_user` 由 DT `aon-user` 属性决定（`cam_sensor_soc.c:246`），已 grep 核实 `stock-runtime.dts` 与我们 `*liuqin*.dts*` 均无 `aon-user` 属性，本机恒 false 不触发。② `cam_sensor_util_power_down` 的 regulator `disable` 失败分支我们 `continue` 会跳过该步 `pd->delay`（原厂失败后仍执行 delay 再处理下一项），仅在 regulator 已关闭失败时存在毫秒级差异。
17. **ICP 异步消息分发与 IFE 恢复流程一致**：`cam_icp_mgr_process_msg_frame_process`（`cam_icp_hw_mgr.c:2230-2261`）对 `err_type != 0` 或 `frame_done->result != 0` 均调 `handle_frame_process(..., FAILURE)`，与原厂 `cam_icp_mgr_process_msg@0xf4338` 内联分发块（`F02-cam-icp-msg.c` cases 2,6：检查 `err_type` 非 0 或偏移 32 的 `result` 非 0 则传 flag=1 否则 flag=0）等价；我们返回 `-EIO` 不影响后续同批消息，因为 `cam_icp_mgr_process_msg`（`:2701-2703`）按 `msg_processed_len` 推进指针且**忽略**单包处理函数返回值。stock `cam_ife_mgr_recover_hw@0xc470c` 与 `cam_ife_mgr_restart_hw`（我们 `cam_ife_hw_mgr.c:12179-12281,6510-6577`）在 recovery_id 取消判断、`enable_recovery` 开关、stop_in_overflow → CSID PATH reset → 按 `affected_core` VFE reset → 清 `overflow_pending` → restart（IFE OUT→BUS RD→IFE SRC→CSID）流程一致。stock `cam_ife_csid_ver2_handle_event_err@0x76ad4` / `top_err_irq_bottom_half@0x767b8` 的错误事件回调（`cb(ctx_priv, 0, &evt_data)`，按 `sync_mode` 值 2/3/其它填 0/1/0xFFFF）结构已核对。
18. **`cam_ife_hw_mgr_handle_hw_buf_done` 内部结构体版本自洽（非 ABI bug）**：stock `cam_ife_hw_mgr_handle_hw_buf_done@0xcb56c` 使用批量数组布局（首 u32 为数量、`resource_handle[12]` 在偏移 4、`last_consumed_addr[12]` 在偏移 52，单次回调 `cb(cb_priv, CAM_ISP_HW_EVENT_DONE(5), buf)`，下游 `__cam_isp_ctx_handle_buf_done_in_activated_state@0xdda98` 按 `*a2` 循环读取数组）；而我们使用标量结构体 `cam_isp_hw_done_event_data`（`cam_isp_hw_mgr_intf.h:339-345`：`hw_type, resource_handle, comp_group_id, last_consumed_addr, timestamp`）配 `cam_isp_hw_bufdone_event_info`（`cam_isp_hw.h:302-306`）。已核查本仓库所有生产者（`cam_vfe_bus_ver2.c:2665`、`cam_vfe_bus_ver3.c:2304`、`cam_sfe_bus_wr.c:1750`）、分发者（`cam_ife_hw_mgr.c:13231-13283`）与消费者（`cam_isp_context.c:1700,1719-1728` 等全部使用 `done->resource_handle`/`comp_group_id`）统一使用标量版本，内部完全自洽；该头文件为内核内部头（非 uapi），无跨用户态 ABI 影响。`cam_ife_csid_ver2_internal_reset` 的寄存器写入语义（固定 immediate mode、`rst_location` 二选一）与 `cam_cpas_util_apply_client_axi_vote@0x4e480`（`tree_node_valid` 分支 `additional_bw` 增减 `1024 = CAM_CPAS_DEFAULT_AXI_BW`、smart QoS 三函数在 `cam_cpas_hw.c:579,614,711` 齐全）亦已核对一致。
### F. F03：Video IRIS2 / EVA-CVP / MMRM

> 以下摘自 `F03.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F03-*.c`）：

以下条目均已核对原厂 stock `.ko` IDA 伪代码/符号表与现行 `src/ack-7.3` 源码，确认一致或在 7.3 API 下适配安全，后续审计请勿重复报错：

1. **Video V4L2 `S_FMT/G_FMT/TRY_FMT` 框架与端口状态门控**：`msm_video.ko :: msm_v4l2_try_fmt@0x7be8` / `msm_v4l2_s_fmt@0x7d04` / `msm_v4l2_g_fmt@0x7e20` vs `src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_v4l2.c:114-193`；`msm_vidc_try_fmt@0xa3f8` / `msm_vidc_s_fmt@0xa518` / `msm_vidc_g_fmt@0xa638` vs `msm_vidc.c:220-299`；`msm_vidc_allow_s_fmt@0x18240` vs `msm_vidc_driver.c:1406-1437`（`OPEN=1` 全允许、`OUTPUT_MPLANE=9` 允许 `START_INPUT=2`/`DRAIN_START_INPUT=11`、`INPUT_MPLANE=10` 允许 `START_OUTPUT=3`，不允许返回 `-EBUSY`）。全部逻辑一致。
2. **解码器 `s_fmt`/`g_fmt`/`try_fmt` 内部细节**：`msm_vdec_try_fmt@0xf22c` / `msm_vdec_s_fmt@0xf418` / `msm_vdec_g_fmt@0xffbc` vs `src/ack-7.3/techpack/video/driver/vidc/src/msm_vdec.c:2419-2484,2486-2665,2667-2684`（`!vb2q[INPUT_PORT].streaming` 门控、`min_count/buffer_size/extra_count` 回调顺序、`sizeimage`/`crop` 高低 16 位字段一致）。
3. **解码器 `S_SELECTION` 返回 `-EINVAL` 属原厂原样行为**：`msm_vdec_s_selection@0x1006c` / `msm_vdec_g_selection@0x100f8` vs `msm_vdec.c:2686-2729`。`s_selection` 在 stock 同样返回 `-EINVAL`，QC2 若打印 `Failed to set Crop` 为非致命日志。
4. **输入/输出端口设置变更订阅与 DRC/分辨率变更事件顺序**：`msm_vdec_subscribe_input_port_settings_change@0xd4c4` / `msm_vdec_subscribe_output_port_settings_change@0xd7ec` vs `msm_vdec.c:979-1058,1740-1865`（`HFI_CMD_SUBSCRIBE_MODE=16777227` 与 10 个 `HFI_PROP` 订阅集合一致）；`msm_vdec_input_port_settings_change@0xc27c` vs `msm_vdec.c:1514-1568` 及 `read_input_subcr_params`（`msm_vdec.c:1393-1512`，`V4L2_EVENT_SOURCE_CHANGE`/`V4L2_EVENT_SRC_CH_RESOLUTION` 在 `read_subcr` 后、重建内部 buffer 前入队给 `fh`，thumbnail `min_count != 1` 检查一致）。
5. **STREAMON/STREAMOFF/QBUF/REQBUFS 及实例状态机**：`msm_vidc_reqbufs@0xac30` / `msm_vidc_qbuf@0xad3c` / `msm_vidc_streamon@0xafdc` / `msm_vidc_streamoff@0xb110` vs `msm_vidc.c:429-615`；`msm_vidc_state_change_streamon@0x192d8` / `msm_vidc_state_change_start@0x199c4` / `msm_vidc_change_inst_state@0x17e64` / `msm_vidc_process_pending_ipsc@0x194ec` vs `msm_vidc_driver.c:1369,1929-2014,2099-2135`（`state_change` 在 `vb2_streamon` 前、失败置 `MSM_VIDC_ERROR` 一致）；`msm_vdec_streamon_output@0xde08` vs `msm_vdec.c:1910-1998`（含 `set_output_properties`）、`msm_vdec_streamon_input@0xcb48` vs `msm_vdec.c:1586-1694`（stage `0x67`/pipe `0x68`、output_order/thumbnail/rap/conceal、host_max_buf_count、订阅与 resume 顺序一致）；`msm_vdec_process_cmd@0xee98` vs `msm_vdec.c:2337-2405`；`msm_vidc_allow_reqbufs@0x18840`（`msm_vidc_driver.c:1615-1646`）/`msm_vidc_allow_qbuf@0x18e70`（`msm_vidc_driver.c:1744-1783`）一致。
6. **解码输入/输出 buffer size 计算（含 UBWC/interlace）**：`msm_vidc_decoder_output_size@0x2e58c` / `VIDEO_RAW_BUFFER_SIZE@0x2e5c0` vs `src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_buffer.c:267-277` 及 `msm_media_info.h:476` 起（UBWC、interlace 分支一致，interlace 参数在 stock 同样传入）；`msm_vidc_decoder_input_size@0x2e3fc` vs `msm_vidc_buffer.c:203-243`（`bitstream_size_overwrite` 优先、mbs>4k 时 MBPF cap 除 4 等一致）。
7. **7.3 `v4l2_ioctl_ops` 只保留 ext_ctrls 接口的适配正确**：原厂 `msm_video.ko` 的 `v4l2_ioctl_ops`（`.data.instance_data_waipio`）中 `.vidioc_s_ctrl=msm_v4l2_s_ctrl@0x82c8`、`.vidioc_g_ctrl=msm_v4l2_g_ctrl@0x83e4`、`.vidioc_queryctrl` 非空，而 `s_ext_ctrls/g_ext_ctrls/try_ext_ctrls/query_ext_ctrl` 全为 NULL。7.3 `struct v4l2_ioctl_ops` 删除旧 `s_ctrl/g_ctrl/queryctrl` 回调，因此我们在 `src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_v4l2.c:354-446,764-780` 实现 `msm_v4l2_g_ext_ctrls/s_ext_ctrls/try_ext_ctrls/query_ext_ctrl` 是必要且正确的 7.3 适配。`s_ext_ctrls` 预检 `msm_vidc_allow_s_ctrl`（对应 stock `msm_vidc_s_ctrl@0xaa7c` 的 allow 检查）后走 `v4l2_s_ext_ctrls` → `msm_v4l2_op_s_ctrl`（`src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_control.c:775-922` vs stock `msm_v4l2_op_s_ctrl@0x25f9c`：CAP_FLAG_CLIENT_SET `0x20`、OUTPUT_PORT.streaming 静态/动态分支、ROTATE 90/270、MIN_BITSTREAM_SIZE_OVERWRITE、PRIORITY/decode_batch/dcvs、meta ctrl/update_buffer_count 全一致）；`g_ext_ctrls` 先 `msm_vidc_get_control` 再 `v4l2_g_ext_ctrls` 与 stock `msm_vidc_g_ctrl@0xaae0` 一致。`msm_vidc_query_ctrl@0xa12c` vs `msm_vidc.c:151` 起：找不到私有 CID 返回 `-EINVAL` 一致（`msm_v4l2_op_s_ctrl` 之外 `query_ext_ctrl` 走标准 helper 返回 `ctrl->flags` 属主线演进差异，不报）。
8. **`msm_v4l2_open` 与 `V4L2_FL_USES_V4L2_FH` 7.3 适配正确（提交 `4d7888fa7`）**：7.3 `src/ack-7.3/drivers/media/v4l2-core/v4l2-dev.c:433-441` 在 `vdev->fops->open` 返回 0 后强制检查 `V4L2_FL_USES_V4L2_FH`，未置位则调 `release` 并返回 `-ENODEV`；7.3 `v4l2_open` 本身不分配 `v4l2_fh`。我们的 `msm_v4l2_open`（`src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_v4l2.c:32-50`，已删除旧的 `clear_bit`，与 stock `msm_v4l2_open@0x7594` 一样返回 0）→ `msm_vidc_open` → `msm_vidc_event_queue_init`（`msm_vidc_driver.c:3979-3980`）调用 `v4l2_fh_init`（7.3 `v4l2-fh.c:27` 设置 `V4L2_FL_USES_V4L2_FH`）和 `v4l2_fh_add`（7.3 `v4l2-fh.c:48` 设 `filp->private_data = fh`），与 `get_vidc_inst` 的 `container_of(filp->private_data, msm_vidc_inst, event_handler)` 匹配（与 stock `msm_v4l2_open` 手动设 `private_data = inst + offset` 等效）。真机编解码会话正常 open/close 也印证。
9. **close 路径 `v4l2_fh_del`/`v4l2_fh_exit` 顺序安全、无 UAF/double-free**：`msm_vidc_close`（`src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc.c:983-989`）先 `if (inst->event_handler.vdev) v4l2_fh_del(&inst->event_handler, filp)`，再 `put_inst(inst)` → `msm_vidc_close_helper`（`msm_vidc_driver.c:5440-5461`，`:5447` 调 `msm_vidc_event_queue_deinit`）→ `v4l2_fh_exit`（`msm_vidc_driver.c:4000`，与 stock `msm_vidc_event_queue_deinit@0x1ed70` 一致）。`v4l2_fh_del` 先摘链表并清 `filp->private_data`，随后 `v4l2_fh_exit` 释放资源，顺序安全（stock `msm_vidc_close@0xbff8`/`msm_v4l2_close@0x7884` 在 deinit 内先 del 再 exit，两者等效）。
10. **per-queue `vb2_lock`（提交 `ce0faa2bc`）无死锁、无空指针风险**：原厂 `msm_video.ko :: vb2q_init@0x1ef5c` 不设 `q->lock`（5.10 允许 NULL）。我们 `src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_driver.c:4025-4032` 为每个 `vb2q` 初始化独立 `inst->vb2_lock[port]` 并赋给 `q->lock`。7.3 `videobuf2-core.c`（`drivers/media/common/videobuf2/`）只在 `vb2_core_dqbuf` 阻塞等待时（`:2034/2044` 解锁/重拿 `q->lock`）和 fileio 内核线程使用 `q->lock`。msm_video `q->io_modes = VB2_DMABUF`（`msm_vidc_driver.c:4018`，无 read/write fileio），`msm_vidc_dqbuf` 调 `vb2_dqbuf(q, b, true)`（`msm_vidc.c:505-533` `nonblocking=true` 永不睡眠释放锁），`qbuf/reqbufs/streamon/streamoff` 均不释放 `q->lock` 去取 `inst->lock`，故无 AB-BA 死锁。
11. **`dqevent`/`subscribe_event` 一致**：`msm_vidc_dqevent@0xb81c` vs `src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc.c:789-803`；`msm_v4l2_subscribe_event@0x8974`/`msm_v4l2_unsubscribe_event@0x8a80`/`msm_vidc_subscribe_event@0xb634`/`msm_vidc_unsubscribe_event@0xb72c` 走标准 v4l2 事件订阅接口，与源码路径一致。
12. **EVA `cvp_ioctl` 与 `convert_from_user`/`convert_to_user` 用户态 ABI 完全一致**：
    - `msm-eva.ko :: cvp_ioctl@0x16db4` vs `src/ack-7.3/techpack/eva/msm/eva/msm_cvp_ioctl.c:590-629`（`kzalloc(sizeof(eva_kmd_arg))`、`convert_from_user` 失败 `-EFAULT`、`msm_cvp_private` 返回 `rc`、`convert_to_user` 失败 `-EFAULT`）；`cvp_unblocked_ioctl`/`cvp_compat_ioctl`（`:631-657`）compat 转换正常。
    - `convert_from_user@0x16fd4` vs `src/ack-7.3/techpack/eva/msm/eva/msm_cvp_ioctl.c:282-437`：switch case 值逐一对上（基址 `0x10001000`：`0x10001001` GET_SESSION_INFO、`0x10001003/4` REGISTER/UNREGISTER_BUFFER、`0x10001011` UPDATE_POWER、`0x10001040/41` SEND/RECEIVE_MSG、`0x10001042/43` SET/GET_SYS_PROPERTY、`0x10001044` SESSION_CONTROL、`0x10001045` SEND_FENCE_CMD、`0x10001046` FLUSH_ALL、`0x10001047` FLUSH_FRAME），default `-EINVAL`，`kp->type` 偏移 0、`buf_offset` 偏移 4、`buf_num` 偏移 8 一致；`0x10001042/43` 两者在 stock 均调 `copy_sysprop_from_user`（我们 `:412-419` 一致）。
    - 10 个用户拷贝子函数逐一核对通过：`msm-eva.ko` `_get_pkt_hdr_from_user@0x1b608`、`_get_fence_pkt_hdr_from_user@0x1bb90`（均从 `+16/+20` 读 `pkt_data[0..1]`，上限 `MAX_HFI_PKT_SIZE*4`）、`_copy_pkt_from_user@0x1b9c0`（`size>>2` 个 u32）、`_copy_fence_data_from_user_deprecate@0x1ca94`（256 B = 64 u32 `MAX_HFI_FENCE_SIZE` + `+2216` 处 `frame_id`）、`_copy_fence_pkt_from_user@0x1bea0`（`fence_data[0]` 在 `+1976`，`0xFEEDFACE` 魔数分流一致）、`_copy_synx_data_from_user@0x1c8d8`（`n280` 步长 4 至 280 B = 70 u32 = `MAX_FENCE_DATA_SIZE(64+6)`）、`_get_session_info_from_user@0x1b2f0`（11 u32 = `session_id` + 10 `reserved`）、`_get_session_ctrl_from_user@0x1c1f4`（`ctrl_type` + 8 `ctrl_data`）、`_copy_sysprop_from_user@0x1c518`（`prop_num` 范围 `1..32` `(u32)(prop_num-1) < 0x20`）、`_copy_frameid_from_user@0x1c704`，分别对应我们 `msm_cvp_ioctl.c:10-168,252-280`（常量定义见 `src/ack-7.3/techpack/eva/include/uapi/eva/media/msm_eva_private.h:124,182,204`）。
    - `convert_to_user@0x18eac`（`decomp/F03-eva-convert-to.c`）与 5 个 to_user 辅助函数（`_put_user_session_info@0x1cdf4` 11 u32、`_copy_pkt_to_user@0x1d0f4` 拷贝 `4*a3` 字节含 1960 上限保护、`_copy_sysprop_to_user@0x1d764` 8 项 `prop_data[i].data` 步长 8 共 64 字节跨度、`_copy_session_ctrl_to_user@0x1d45c` `ctrl_type`+8 `ctrl_data`、`_copy_fence_pkt_to_user@0x1d2b8` 偏移 16..1976 共 490 u32）vs `msm_cvp_ioctl.c:170-250,439-588`：switch case 分支、no-op case（UPDATE_POWER/SET_SYS_PROPERTY/FLUSH_ALL/FLUSH_FRAME）、`RECEIVE_MSG_PKT` 用 `get_msg_size(hdr)>>2` 循环 `put_user`、`SEND_CMD_PKT` 用 `pkt_hdr.size>>2`、default `-EINVAL` 全部一致。
13. **EVA DSP hyp_assign 参数与回滚对称（除差异 1 外）**：`msm-eva.ko :: cvp_reinit_dsp@0x3a334` 内联 `hyp_assign_phys` 与 `cvp_dsp_send_hfi_queue@0x3b4b0` 中：HLOS→DSP 为 `hyp_assign_phys(addr, size, &hlosVM, 1, &dspVM, &dspVMperm, 2)`，DSP→HLOS 为 `hyp_assign_phys(addr, size, &dspVM, 2, &hlosVM, &hlosVMperm, 1)`；`hlosVM={VMID_HLOS}`、`dspVM={VMID_HLOS, VMID_CDSP_Q6}`（`src/ack-7.3/techpack/eva/msm/eva/msm_cvp_dsp.c:19-23`，`msm_cvp_dsp.h:21-22`），与 `cvp_hyp_assign_to_dsp/from_dsp`（`msm_cvp_dsp.c:174-212`）完全对称。`cvp_hyp_assign_phys`（`msm_cvp_dsp.c:149-172`）用 `qcom_scm_assign_mem` + `kcalloc/kfree` 替代 5.10 `hyp_assign_phys` 导出符号（两者底层同走 SCM assign_mem 调用，stock `msm-eva.ko` 也同时导入 `hyp_assign_phys` 和 `qcom_scm_assign_mem` 两个符号）。`cvp_reinit_dsp`（`msm_cvp_dsp.c:849-862`）失败回滚 `state=DSP_INVALID` + `from_dsp` 与 stock `cvp_reinit_dsp@0x3a334` 一致。
14. **EVA 内存 SG `cvp_scm_assign_sgt` 使用 `orig_nents` 正确**：`src/ack-7.3/techpack/eva/msm/eva/msm_smem.c:285-334` 使用 `sgt->orig_nents`（避免 IOMMU 合并后 `nents=1` 漏页导致 Stage-2 XPU 重启），`for_each_sg` 逐 sg 分配，回滚循环使用同一 `nents` 和前 `assigned` 个元素计数，`rb_src=BIT_ULL(dst_vmid)` 回滚对称，调用 `qcom_scm_assign_mem` 与 stock `msm-eva.ko` 一致。
15. **EVA 时钟缩放路径一致（含无 MMRM 回退）**：`msm-eva.ko :: iris_hfi_scale_clocks@0x356dc` vs `src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:1121-1144`（锁 `device->lock` → `__resume(device)` 失败返回 `-ENODEV(-19)` → `msm_cvp_set_clocks_impl` → 解锁）；`msm_cvp_scale_clocks@0x3980c` / `msm_cvp_set_clocks@0x38f9c` vs `msm_cvp_clocks.c:81-95,289-303`；`msm_cvp_set_clocks_impl@0x395e8` vs `msm_cvp_clocks.c:236-287`（`fsrc2clk=3`、`freq_min=allowed_clks_tbl[0].clock_rate*3`、遍历 `has_scaling` 时钟、`device->clk_freq=freq`、全局 `msm_cvp_clock_voting` 覆盖、`freq*=3`、`mmrm_cvp` 非空走 in_range 否则 `clk_set_rate`）一致。
16. **EVA 系统/会话错误处理与功耗更新一致**：`msm-eva.ko :: handle_sys_error@0x1f210` vs `src/ack-7.3/techpack/eva/msm/eva/msm_cvp_common.c:580-666`（`CVP_CORE_UNINIT` 幂等检查并保存 `cur_state`、`NOC_ERROR` 处理置 `0xdead`、`flush_debug_queue`、非 `MSM_CVP_CORE_INVALID(9)` 实例 `change_cvp_inst_state` + `cvp_clean_session_queues` + `complete` 全部 19 个 completion + 置 `CVP_SSR_EVENT=1` 唤醒 `wq` + `trigger_ssr==0` 时 `msm_cvp_print_inst_bufs`、内联 `msm_cvp_handle_hw_error`（`msm_cvp_debug.h:162-180` 的 `trigger_ssr` 清除逻辑与 stock 伪代码 `v25=...1216` 块一致）、`core_release` 失败恢复 `core->state = cur_state`）；`handle_session_error@0x1f78c` vs `msm_cvp_common.c:531-556`（stock 中 `__ldxr/__stlxr` 减 kref、`v18==1` 调 `msm_cvp_destroy` 即内联的 `kref_put` → `cvp_put_inst`，日志后 `cvp_put_inst(inst)` 完全等价，**不是漏了 destroy 调用**）；`msm_cvp_update_power@0x232c4` vs `src/ack-7.3/techpack/eva/msm/eva/msm_cvp.c:986-1009`（`cvp_get_inst_validate` 失败 `-ECONNRESET`、`core->clk_lock` 内联 `adjust_bw_freqs`/`aggregate_power_update`、`cvp_put_inst`）一致。

---
### G. F04：音频 WCD / MBHC / FSA4480 / CS35L41 / AudioNotifier

> 以下摘自 `F04.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F04-*.c`）：

以下条目均已逐行核对 IDA 伪代码/反汇编与我方 7.3 源码，确认一致或属合理演进/有意修复，**不要重复上报**：

1. **`cs35l41` 中断保护与 IRQ 处理逻辑一致（除 mievent 上报，mievent 属 12-25 已知 P2 不重复报）**
   - 原厂：`cs35l41_irq@0x168d4`（`decomp/F04-cs35-irq-dsp-hw.c`）检查 `AMP_SHORT`(`0x80000000`)、`TEMP_WARN`(`0x8000`)、`TEMP_ERR`(`0x20000`)、`BST_OVP`(`0x40`)、`BST_DCM_UVP`(`0x80`)、`BST_SHORT`(`0x100`) 等故障位，写 `CS35L41_PROTECT_REL_ERR_IGN`（`0x2054` = 8244）执行保护释放序列；`cs35l41_set_csplmboxcmd@0x4ce08` 用 5 次、间隔 1ms 的 ACK 轮询。
   - 我方：`src/ack-7.3/techpack/audio/asoc/codecs/cs35l41/cs35l41.c:1873-1997` 中断位集合、保护释放写寄存器序列完全一致，差异仅为未调 `mievent_report`（已知项）。`cs35l41_probe` 中 `devm_request_threaded_irq` 失败仅打印不退出（我方 `:4017-4026` vs 原厂 `F04-cs35-probe-pdata-pm.c:615-620`）也一致。

2. **`cs35l41` DT 解析、供电、boost/棕断保护参数与 `hw_params`/`set_dai_fmt`/`sysclk` 一致**
   - DT 属性集合 `cirrus,*` 与 stock strings 一致；VA/VP `regulator_bulk_get`/`regulator_bulk_enable` 一致；`dig_vol` 默认 700（我方 `:4001`）是安全默认增益补充；`CS35L41_PWR_CTRL3` bit `0x1000` 与 `CS35L41_VPBR_CFG` 默认值 `0x02005306` 与原厂 `cs35l41_probe@0x12bc0`（写寄存器 25604=`0x6404` 值 `0x2005306`）一致（我方 `:4142-4152` 默认分支）。
   - `cs35l41_pcm_hw_params@0x4e78c`、`cs35l41_set_dai_fmt@0x4ddf8`、`cs35l41_component_set_sysclk@0x1afc8`、`cs35l41_dai_set_sysclk@0x4dc10`、`cs35l41_main_amp_event@0x4c40c`、`cs35l41_dsp_load_ev@0x4c030`/`cs35l41_dsp_power_ev@0x4bf30` 核心流程与寄存器序列一致。`cs35l41_do_fast_switch` 等我方也有（在 `cs35l41.c:615` 附近为 `static` 函数，nm 中因编译器内联/局部符号表现不同）。旧版残留的 `send_data_to_xlog.c` 语法垃圾已清理。

3. **`machine_dlkm`（`waipio.c` + `msm_common.c`）核心拓扑、TDM 参数与 USB 方向控制已与原厂对齐**
   - TDM `hw_params`：`msm_common_snd_hw_params@0xb660` TDM 分支 `slots=4`、`slot_width=32`（cs35l41/wsa）、`clk_attri = CLOCK_ATTRIBUTE_INVERT_COUPLE_NO (4)`；我方 `src/ack-7.3/techpack/audio/asoc/msm_common.c:547-567` 完全一致（`:566` 已修为 `CLOCK_ATTRIBUTE_INVERT_COUPLE_NO`，注释记录这就是修 ADSP `gsl_graph_start` `-131` 的点）。`:618` 的 `pdata->tdm_clk_attribute[index]` 只在非 cs35l41 的另一接口分支使用，且原厂 `msm_common_snd_init@0xc268` 也打印同样的 `"No DT match for tdm/mi2s clk attribute"` 日志（真机 `after-p1-01-dmesg.txt:1931-1932` 出现属正常），不是 bug。
   - TERTIARY TDM DAI link 名称 `TDM-LPAIF-RX-TERTIARY-VIRT-2` 与 stock strings 一致；`msm_dailink.h:430-436` `tert_tdm_rx_0` 绑定 4 个 `cs35l41.<bus>-<addr>`（`legacy_dai_naming` 下命名匹配），真机 `num_links 29`、声卡注册成功（`after-p1-01-dmesg.txt:1928-1933`）。
   - `msm_usbc_swap_gnd_mic@0xe344` vs `waipio.c:138-149`：已含 `byte_2F35 = 1` 与 `fsa4480_switch_event(..., FSA_MIC_GND_SWAP)`；`usbhs_direction_get@0xe9b4`（`waipio.c:157-166`）和 `"USB Headset Direction"` kcontrol 挂载（`waipio.c:1595-1602`）已实现并编进 `machine_dlkm.ko`（`nm` 可见 `U fsa4480_switch_event`），`qcom,msm-mbhc-usbc-audio-supported = <1>` 与 `swap_gnd_mic` 绑定（`waipio.c:1923-1926`）就绪。
   - `waipio_ssr_enable@0xeed4` / `waipio_ssr_disable@0xf348`（`waipio.c:1703-1791` 及邻近）通知 `SND_CARD_STATUS_ONLINE` 与 `rtd` 遍历/PM 处理逻辑基本一致。`micbias` 3296000 引发 `-22` 的旧问题已由 `af2ec0aa0` 修回。

4. **`audpkt_ion_dlkm`（`msm_audio_ion.c`）ioctl 号、字符设备节点与映射/解映射资源生命周期正确（排除早期疑似 UAF 误报）**
   - 原厂：`msm_audio_ion_ioctl@0x1d5c`（1600B）、`msm_audio_dma_buf_map@0x23fc`、`msm_audio_dma_buf_unmap@0x1838`、`msm_audio_ion_crash_handler@0x1414`、`msm_audio_ion_free@0x1664`；设备节点 `msm_audio_ion`，ioctl 命令号 97/98/109/110（`0x61/0x62/0x6d/0x6e`）。
   - 我方：`src/ack-7.3/techpack/audio/dsp/msm_audio_ion.c:732` `msm_audio_ion_ioctl` 的 4 个 ioctl 号与原厂完全一致；hyp 内存授权用 `qcom_scm_assign_mem`（`:655`、`:805`、`:821`、`:863`，`VMID_LPASS`/`VMID_ADSP_HEAP` 权限 `RW`，unmap 归还 HLOS `RW|EXEC`）替代 5.10 `hyp_assign_phys`，是 7.3 正确 API 演进。
   - 生命周期核查：早期疑似 `iosys_vmap` double-free 是误读——`msm_audio_dma_buf_map`（`msm_audio_ion.c:166` 附近）内部局部 `iosys_vmap` 与调用者 `:738` 的变量同名遮蔽，局部指针在 `is_iova=true` 时由本函数自 `kfree`，调用者的 `iosys_vmap`（`:761` 分配，大小 `sizeof(struct msm_audio_fd_data)` ≥ `struct iosys_map`，属超配不溢出）传给 `msm_audio_ion_map_kernel` 存入 `alloc_data->vmap`，解映射时经 `msm_audio_dma_buf_unmap` 释放，正常 map/unmap 无泄漏无 double-free；`msm_audio_ion_unmap_kernel` 在 `msm_audio_ion_free` 持有 `ion_data->list_mutex` 下调用，锁配对正确。`msm_audio_ion_crash_handler` 持有的 `msm_audio_ion_fd_list.list_mutex` 与 `ion_data->list_mutex` 是不同 mutex，无自死锁。

5. **`audio_pkt_dlkm`（`ipc/audio-pkt.c`）节点名、release 清理和读写/poll 流程一致**
   - 原厂：`audio_pkt_platform_driver_probe@0x1af4` 注册节点 `"aud_pasthru_adsp"`，`audio_pkt_open@0x11c8`、`audio_pkt_read@0x1364`、`audio_pkt_write@0x170c`、`audio_pkt_poll@0x205c`、`audio_pkt_release@0x1238`（release 调 `spf_core_apm_close_all` 和 `msm_audio_ion_crash_handler`）。
   - 我方：`src/ack-7.3/techpack/audio/ipc/audio-pkt.c:77` `#define AUDPKT_DRIVER_NAME "aud_pasthru_adsp"`，`:247-248` release 同样调用 `spf_core_apm_close_all()` 和 `msm_audio_ion_crash_handler()`；`read`/`write`/`poll` 与 `GPR_PKT_GET_PACKET_BYTE_SIZE` 在 7.3 gpr-lite 头下自洽，无 ABI 越界。

6. **`audio_prm_dlkm`（`dsp/audio_prm.c`）PRM 时钟/核心资源请求报文、超时与 ADSP 状态回调一致（且有合理的 probe 防护）**
   - 原厂：`audio_prm_set_lpass_clk_cfg@0x15dc`、`prm_gpr_send_pkt@0x1264`（超时等待与 `status > 0` 错误转换）、`audio_prm_service_cb@0x19ac`（更新 `is_adsp_up` / APM ready）、`audio_prm_probe@0x171c`（注册 `audio_notifier`）。
   - 我方：`src/ack-7.3/techpack/audio/dsp/audio_prm.c:286-505`（`:319`/`:383` 用 `PARAM_ID_RSC_AUDIO_HW_CLK`、`:200` `PARAM_ID_RSC_CPU_LPR`、`:252` `PARAM_ID_RSC_HW_CORE`）构造的 7.3 gpr-lite payload 与 PRM 协议自洽；`prm_gpr_send_pkt` 超时（200ms）与 `status>0→-EINVAL`、`service_cb` UP/DOWN 更新状态标志与原厂等价；probe 里额外检查 `audio_notifier_probe_status()` 不满足时返回 `-EPROBE_DEFER` 属于防止 notifier 未就绪时注册的合理改进。

7. **`q6_dlkm`、`q6_pdr_dlkm`、`snd_event_dlkm`、`stub_dlkm` 导出接口与核心状态机一致**
   - `q6_dlkm`（`dsp/msm-audio-event-notify.c`）：原厂 `msm_aud_evt_register_client@0x10f4`、`msm_aud_evt_unregister_client@0x1124`、`msm_aud_evt_notifier_call_chain@0x1154` 及 blocking 版本 6 个导出函数；我方 `msm-audio-event-notify.c:15-...` 6 个导出函数签名/atomic 与 blocking notifier chain 语义一致，符号 diff 仅因 static/优化产生。
   - `q6_pdr_dlkm`（`dsp/audio_pdr.c`）：原厂 `audio_pdr_service_register@0x10d8`、`audio_pdr_service_deregister@0x1140`；我方 `audio_pdr.c:29-56` 一致（额外支持 domain 边界检查无风险）。7.3 `pdr_interface.c` 回调传入 `SERVREG_SERVICE_STATE_UP = 0x1FFFFFFF` / `DOWN = 0x0FFFFFFF` / `EARLY_DOWN = 0x2FFFFFFF`，我方 `convert_opcode` 均正确处理；并用 `objdump` 核实了原厂 `audio_notifier_pdr_adsp_cb@0x28b0` 汇编在 `0x0FFFFFFF` 分支同样令状态变量为 0（DOWN），Hex-Rays 伪代码标签跳转具有误导性，双方一致。
   - `snd_event_dlkm`（`soc/snd_event.c`）：原厂 `snd_event_client_register@0x1108`、`snd_event_client_deregister@0x1328`、`snd_event_find_clients@0x1200`、`check_and_update_fwk_state@0x14a0`、`snd_event_master_register@0x18d0`/`deregister@0x1a18` 与我方 `snd_event.c`（`check_and_update_fwk_state` `:62`、`snd_event_client_register` `:178` 等）逐行等价。
   - `stub_dlkm`（`asoc/codecs/msm_stub.c`）：原厂 `msm_stub_dev_probe@0x10a8` 注册 `"msm-stub-rx"`/`"msm-stub-tx"` 两个 DAI 的 component；我方 `msm_stub.c:51-56` 一致。

---
### H. F05：Audio Codec / SoundWire / LPI pinctrl / SPF-GPR / USB-QMI

> 以下摘自 `F05.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F05-*.c`）：

- `wcd937x_dlkm.ko`（及未打包 `wcd937x_slave_dlkm.ko`）、`wsa883x_dlkm.ko`、`lpass_cdc_wsa_macro_dlkm.ko`、`lpass_cdc_wsa2_macro_dlkm.ko`：liuqin 原厂 DT 与当前 7.3 DT 中均无 wcd937x 硬件节点、wsa/wsa2 macro 及其下属 wsa883x 节点全部 `status="disabled"`，7.3 真机日志确认只有 `wcd938x`（及两 slave）和 va/tx/rx 三个 macro probe 成功；这些 `.ko` 仅因 `machine_dlkm` 符号依赖而加载，其内部耳机功放、`hw_params`、micbias 差异**已按要求跳过，不报 P1**。
- 未打包的 `wcd937x_slave_dlkm.ko`、`swr_dmic_dlkm.ko`、`swr_haptics_dlkm.ko`：对应 DT 硬件均不存在或 `status="disabled"`，与 `STOCK-310-KO-MATRIX.md:281-282, 298` 结论一致，无需打包。
- 旧 P2-17（`wcd938x_codec_debug_get/set`、`wcd938x` variant/version `mmhardware` sysfs entry）：在 7.3 `wcd938x.c` 中确认仍未移植（grep `wcd938x_codec_debug_get` 计数 0），但用户态 ABI 预提取库中无任何 HAL 引用 `debug_codec` 或 `mmhardware` 相关 codec 版本节点，属工厂/音频诊断 debug 接口，按噪音过滤原则不重复升级为差异条目（12-25 已记录在 P2-17）。
- `mbhc_dlkm` 的 `headset_status_read/write`（stock `0x85f0` / `0x86e0`）：经 `objdump` 核实只在 `wcd_mbhc_initialise` 中通过 `debugfs_create_dir` + `debugfs_create_file`（mode `0666`）挂在 debugfs 下，非 `/proc`/`/sys` 正式 ABI，跳过。

---

## 4. 已验证一致项（含 12-25 已修项复核）

1. **12-25 P2-16 修复 — `wcd938x` micbias 电压范围在 7.3 保持有效**：
   - stock：`wcd_core_dlkm.ko :: msm_cdc_init_supplies_v2@0x393c` 解析 `qcom,cdc-vdd-mic-bias-voltage` min/max 电压表并设 regulator，上层 `wcd938x_dlkm.ko :: wcd938x_micbias_control@0x17b7c` 负责动态 micbias 调压；7.3 DT `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-liuqin-audio-vendor.dtsi:660` 为 `qcom,cdc-vdd-mic-bias-voltage = <3320000 3960000>`（即 `149657ce0` 的本板可用区间，非 stock 固定 `3296000`），我方 `src/ack-7.3/techpack/audio/asoc/codecs/msm-cdc-supply.c:664` `msm_cdc_init_supplies_v2` 正常执行。
   - 7.3 真机运行证据：`/tmp/ack73-wifi-dmesg.txt:3310` `msm_cdc_dt_parse_vreg_info: cdc-vdd-mic-bias: vol=[3320000 3960000]uV, curr=[30000]uA`，随后 `:3356` `wcd938x_soc_codec_probe()` 成功、声卡注册成功，无 `set regulator voltage failed ... err:-22`。确认无回归。
2. **12-25 P2-18 修复 — `lpass_cdc_rx_macro` `.mute_stream` 回调存在且逻辑与 stock 一致**：
   - stock：`lpass_cdc_rx_macro_dlkm.ko :: lpass_cdc_rx_macro_mute_stream@0x19570`（size 572）：`mute != 0` 返回 0；仅处理 DAI id `1..4`（`RX_MACRO_AIF1..4_PB`）；对每个 `INTERP` 读 `DSM_CTL`（AUX 路径用 `RX2_DSM`）、`RX_INTn_CFG0/CFG1`，若 `dsm&1` 且 mux 配置非零则 `update_bits(reg, 0x20, 0x20)` 及 mix_reg。
   - 我们：`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:750`（`.mute_stream = lpass_cdc_rx_macro_mute_stream`）及 `:1182-1234` 实现，逐项与 stock 伪代码一致（AIF1..4_PB、`j == INTERP_AUX` 切 `RX2_DSM`、`0x20` mask/val、`cfg0 || cfg1&0xF0` 与 `cfg1&0xF` 两组判断均一致）。同时 `tx_macro`/`va_macro` 在 7.3 也补有 `lpass_cdc_tx_mute_stream`（`lpass-cdc-tx-macro.c:1475,1520`）与 `lpass_cdc_va_mute_stream`（`lpass-cdc-va-macro.c:1518,1563`）。
3. **`wcd938x_dlkm` probe 与 component probe 流程一致**：
   - stock：`wcd938x_dlkm.ko :: wcd938x_probe@0x18c94`（size 1244）、`wcd938x_soc_codec_probe@0x19af0`（size 1084）。
   - 我们：`src/ack-7.3/techpack/audio/asoc/codecs/wcd938x/wcd938x.c:4543-4648` 与 `:3993-4116`。`populate_dt_data`、`msm_cdc_init_supplies`、`parent platform_data` 三指针校验（handle/update_wcd_event/register_notifier）、`msm_cdc_enable_static_supplies`、`rx_swr_ch_map`/`tx_swr_ch_map` 解析、`swr-tx-port-params`（32 u32、4 组指针偏移布局）、两个 mutex、`rx/tx-slave` phandle `component_match`、reset 及 `component_master_add_with_match` 均一致；`soc_codec_probe` 中 regmap 初始化、`wcd_cal_create_hwdep`（`WCD9XXX_MBHC_CAL` bit 2）、`wcd938x_mbhc_init`、DAPM ignore_suspend 列表、`wcd_cls_h_init`、变体 controls、notifier 注册亦一致。
4. **`wcd9xxx` `audio_ref_clk_probe` 与 LPASS 硬件 vote 时钟注册一致**：
   - stock：`wcd9xxx_dlkm.ko :: audio_ref_clk_probe@0x3978`（size 1364）：解析 `qcom,codec-ext-clk-src`（上限 `0x12`）、复制 `audio_clk_array`、默认 `clk_freq=9600000`、可选读 `qcom,codec-lpass-ext-clk-freq` 与 `qcom,codec-lpass-clk-id`、可选 `pmic-clock-names`/`qcom,use-pinctrl`（sleep/active pinctrl 及 `mclk-clk-reg` ioremap）、最后 `devm_clk_register` + `of_clk_add_provider`。
   - 我们：`src/ack-7.3/techpack/audio/asoc/codecs/audio-ext-clk-up.c:685-773`（`audio_ref_clk_platform_init` 由 `wcd9xxx_dlkm` 注册 `qcom,audio-ref-clk` 驱动，见 `wcd9xxx_dlkm.mod.c` alias）。流程一致，解释了 `vote_lpass_core_hw`/`vote_lpass_audio_hw`（src=`0x09`/`0x0b`）能为 SWR 与 lpi_pinctrl 提供时钟（fw_devlink `0x180` 警告不影响功能）。
5. **`swr_ctrl` 中断处理（含日志中的 `0x100000` 重复打印）与 FIFO 传输错误恢复一致**：
   - stock：`swr_ctrl_dlkm.ko :: swr_mstr_interrupt@0x80b0`（size 3124）在 `case 0x100000` 直接 `complete(a2 + 7360)`（`broadcast` completion），其它 FIFO overflow/underflow/cmd error/clash 分支与末尾 `SWRM_INTERRUPT_CLEAR` 写 `intr_sts` 再写 `0`、二次循环读 `SWRM_INTERRUPT_STATUS` 检查新中断等逻辑均与 CLO 主线实现一致。
   - 我们：`src/ack-7.3/techpack/audio/soc/swr-mstr-ctrl.c:2738-3010`。bit 20 `0x100000` 对应 `SWRM_INTERRUPT_STATUS_SPECIAL_CMD_ID_FINISHED_VER_1P7`（`swr-mstr-registers.h:32`），`SWRM_INTERRUPT_MAX` 表项 `:210` 为 `0x20`（32），循环覆盖全部 32 位；`swrm->version` 在 `:3992` 被赋为 `swrm_hw_ver`（`0x1070000` = `SWRM_VERSION_1_7`，`swr-mstr-ctrl.h:45`），因此 `:2933-2938` 的版本判断恒真并正常 `complete(&swrm->broadcast)`。与 stock 唯一差别是我们在 `0x100000` 分支多打了一条 `dev_err_ratelimited("%s: interrupt status: 0x%x")`（`:2930-2932`），属于日志级别噪音而非功能 bug（仅解释了 dmesg 中的 `interrupt status: 0x100000` 重复出现）。广播写 `cmd_id == 0xF` 的超时/等待处理（`:1254-1264`）亦正常。
   - `swr_mstr_interrupt` 内的 `SWRM_SLAVE_PEND_IRQ` 路径含 `ignore_nested_irq` 直接 `swr_device_handle_interrupt`（`:2801-2805`）与 nested IRQ 循环（`:2826-2831`），正常处理 wcd938x 中断。
6. **`swr_ctrl` 读写入口、FIFO 可用性轮询与 `swr_dlkm` SWR regmap 一致**：
   - stock：`swr_ctrl_dlkm.ko :: swrm_read@0x668c`、`swrm_write@0x67d8`、`swrm_wait_for_fifo_avail@0x53cc`：`dev_up` 检查、pm_runtime 唤醒/挂起、`dev_num==0` 拒绝、读写 FIFO 状态轮询（`0x1F0000` 读空、FIFO count 写满判断与 500us 间隔重试）一致。
   - 我们：`src/ack-7.3/techpack/audio/soc/swr-mstr-ctrl.c:1269-1300`（`swrm_read` 对 `swrm`/`dev_num`/`dev_up` 的检查、pm_runtime 调用一致；写路径 `swrm_cmd_fifo_wr_cmd` `:1225-1267` 含 `swrm_wait_for_fifo_avail` 与 150us 延时）、`:1115`（`swrm_wait_for_fifo_avail`）。`swr` 模块 `reg_size` 检查我们 `src/ack-7.3/techpack/audio/soc/regmap-swr.c:97,230` 允许 2 或 4 字节（`ADDR_BYTES=2`、`ADDR_BYTES_4=4`，`:15-16`），stock `regmap_swr_read` 反汇编（`.text` `0x97c`）校验 `map->reg_bytes`（wcd938x 配置为 2），实际读写均走 `swr_read`/`swr_write` 2 字节地址，行为兼容（仅错误日志措辞 `"reg size"` vs `"register size"` 不同）。所有对外导出符号（`__kstrtab_*`）与 stock 集合完全一致（0 缺失）。
7. **`mbhc_dlkm` USBC FSA4480 注册/注销、插拔核心状态机与按键映射无其它硬缺失**：
   - stock：`wcd_mbhc_start@0x4f18`、`wcd_mbhc_report_plug@0x3c08`、`wcd_mbhc_initialise@0x5330`（含 `debugfs` 调试文件与 BTN 阈值表初始化）、`wcd_mbhc_init@0x5b54`。
   - 我们：`wcd-mbhc-v2.c:1786-1883` 正确读取 `fsa4480-i2c-handle`（`dtsi:772` 提供）、`of_parse_phandle` 非空校验并在 `:1874` 调 `fsa4480_reg_notifier`、`:1874` 与 `:1917` 对称 `fsa4480_unreg_notifier`；`enable_usbc_analog=1` 时关闭 moisture detect/duty cycle（`:1838-1843`）、设 `GND_MIC_USBC_SWAP_THRESHOLD`（`:1822`）；`wcd_mbhc_report_plug` 中阻抗检测 Z-det 流程（`MUX_CTL_AUTO`、PA on 时不重复测 Z、`linein_th` 判线出 LINEOUT）、插拔 jack report、`extcon_set_state_sync`、micro USB `usleep_range(200,210)` 电检 IR Q 参数均与 stock 对应段落一致。除上述发现 1、2 外无新增 P1。
8. **`pinctrl_lpi_dlkm` 配置/寄存器操作与加载依赖正常**：
   - stock `pinctrl-lpi.c` 同名源结构（`lpi_gpio_groups` 32 组、`lpi_offset`/`lpi_slew_offset` 表解析）。我们 `src/ack-7.3/techpack/audio/soc/pinctrl-lpi.c:366-432` `lpi_config_set` 对 `BIAS_*`/`DRIVE_STRENGTH`/`SLEW_RATE`（含 `slew_base` 空/`slew_offset` invalid 回退与 `LPI_SLEW_RATE_MAX` 上限检查）处理与 stock 一致；stock-only 字符串 `"%s: invalid slew rate %u for pin: %d"` 的差异仅因 `:419` 源码反斜杠续行把空白留在字符串里，逻辑相同。
   - `pinctrl_lpi_dlkm` 额外依赖 `machine_dlkm` 的 `msm_common_vote_against_sleep` 与 `q6_notifier` SSR（`modinfo depends` 含 `spf_core_dlkm,snd_event_dlkm,q6_notifier_dlkm,machine_dlkm`），hsh 已把 `machine_dlkm` 排在它之前（`hsh.c:376-377`），7.3 日志 `modprobe: pinctrl_lpi_dlkm.ko OK`。
9. **`spf_core_dlkm` 与 `gpr_dlkm` probe、命令收发无阻塞超时/内存池破坏问题**：
   - 两者均无用户态 `/dev` misc、`unlocked_ioctl` 或 `mmap` 暴露（源码 grep 核实），仅走 rpmsg/GPR。
   - stock：`gpr_dlkm.ko :: gpr_send_pkt@0x1484`（size 312）、`gpr_callback@0x1cb8`（size 496）：`q6`/modem 状态检查失败返回 `-ENETRESET`（`4294967194`），`spin_lock_irqsave` 内非阻塞 `rpmsg_trysend`，返回包长或负 errno；回调校验包长/头长/opcode 后 `idr_find` 分发，`APM_MODULE_EVENT` 时 `pm_wakeup_ws_event(..., 500)`。
   - 我们：`src/ack-7.3/techpack/audio/ipc/gpr-lite.c:91-148`（`gpr_send_pkt` 同样检查 q6/modem 状态、`:135-144` `spin_lock_irqsave` + `rpmsg_trysend` 并 `return ret ? ret : pkt_size`）与 `:275-335`（`gpr_callback` `len < GPR_HDR_SIZE(24)`、`hdr_size >= 24`、`pkt_size < 24 || pkt_size != len` 三重校验后按 `svc_id`/`GPR_SVC_MAX` `idr_find` 分发，`hdr->opcode == APM_EVENT_MODULE_TO_CLIENT(0x03001000)` 触发 `pm_wakeup_ws_event` 并正确处理回调后 `_pm_relax`）。stock `a2[5] == 50335744` 经换算即 `0x03001000`，与 `:30` 宏定义一致；wakelock 常量 `WAKELOCK_TIMEOUT` 亦为 500ms 级。差异仅在 stock 拒绝 `len == 24` 而 ours 允许 24 字节纯头部包（对合法 0 负载 GPR 响应更宽容，非缺陷）。
   - `spf_core`：`src/ack-7.3/techpack/audio/dsp/spf-core.c:433` 调用 `digital_cdc_rsc_mgr_init()`、`:447` exit 对称 `digital_cdc_rsc_mgr_exit()`，导出符号 `digital_cdc_rsc_mgr_*` / `spf_core_*` 的 `__kstrtab` 集合与 stock 完全一致（`spf_core` 7.3 probe 日志正常、`spf_core_add_child_devices` 成功枚举声卡 machine 驱动）。
10. **跨模块导出符号 ABI 完整性（`__kstrtab` 全量比对）**：除发现 2 的 `lpass_cdc_tx_macro_mute_hs` 外，`wcd938x_dlkm`、`wcd938x_slave_dlkm`、`wcd937x_dlkm`、`wcd9xxx_dlkm`、`wcd_core_dlkm`、`mbhc_dlkm`、`lpass_cdc_dlkm`、`lpass_cdc_rx_macro_dlkm`、`lpass_cdc_va_macro_dlkm`、`pinctrl_lpi_dlkm`、`swr_ctrl_dlkm`、`swr_dlkm`、`spf_core_dlkm`、`gpr_dlkm` 相对 stock **无任何缺失的 `EXPORT_SYMBOL*` 导出符号**。符号 diff 中出现的其它 `stock-only` 函数均为 GCC vs Clang 静态函数 inline/改名差异（如 `wcd938x_reset`、`wcd938x_tx_connect_port`、各 `*_clk_div_get`、`mux_clk_*` 等）或 7.3 `__ksymtab` 不生成独立符号名造成的 `nm` 假阳性，已用 `__kstrtab` 和源码核实排除。

---
### I. F06：cnss2 / pci-msm / MHI / qca_cld3

> 以下摘自 `F06.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F06-*.c`）：

以下项目已用 ELF 符号/重定位/数据段解析、IDA 反编译或运行时日志核对，确认与 stock 行为一致，**不要为“对齐”而改动**。

#### 1. `cnss2.ko` 与 `pci-msm-drv.ko` 的挂起/noirq 框架与 `&pcie0` 其余 DT 属性
- `cnss_pci_suspend`：ours 当前 `.ko` 与 stock 均为 `0x309dc`、size 764、CFI hash `ba4c9ee...`，反编译逐行相同（含出口 A/B 的 `-11` 返回值和 `KERN_DEBUG`/`KERN_ERR` 日志字符串）。
- `cnss_pci_suspend_bus`：stock `0x28584`（size 524）与 ours 逻辑一致；`cnss_pci_event_cb` 两边均 `@0x4311c`（size 876）。
- `msm_pcie_pm_ops` 两边都只挂 `.suspend_noirq = msm_pcie_pm_suspend_noirq` 和 `.resume_noirq = msm_pcie_pm_resume_noirq`（`src/ack-7.3/drivers/pci/controller/pci-msm.c:6618-6621`）。`msm_pcie_pm_suspend_noirq` 两边均为 `@0x2b230`、size=900、同一 CFI hash `$2d5aa1def34b1c23d77c6da30d327c4a`；逻辑仅检查三个布尔/枚举字节（`+1893` enumerated、`+2244` power_on、`+1577` 链路状态/使能条件），在链路已挂起（非 ENABLED）时不执行 L1ss 时钟/GDSC 拆解，和 `cnss2` 普通挂起不冲突。源码里显式写的 `pcie_dev->link_status != MSM_PCIE_LINK_ENABLED` 条件编译后与 stock 字节判断完全等价（同地址同机器码体）。
- `msm_pcie_pm_ops` 之外的平台 suspend 不会被重复执行：`msm_pcie_pm_ops` 非 NULL 时平台总线 PM 直接接管，`platform_pm_suspend` 对 NULL 的 `.suspend` 返回 0。
- `&pcie0` 已一致属性：
  - `linux,pci-domain`：ours 继承 `sm8475.dtsi:263` 的 `<0>`，stock 也是 `<0>`，实测域名为 `0000`（`t6_live_dmesg.txt` 5.224s `0000:00:00.0`）。
  - `msi-map`：ours 继承 `sm8475.dtsi:322-323` `<0x0 &gic_its 0x5980 0x1>, <0x100 &gic_its 0x5981 0x1>`，对应 stock 的 `0x5980/0x5981` 起始 MSI index；`gic_its` 为 `#msi-cells = <1>`（`sm8450.dtsi:5188`），cell 格式正确。两边均无 `msi-parent`，均走 LPI/ITS 路径，实测 MSI 中断分配成功。
  - `dma-coherent`：继承自 `sm8475.dtsi:261`，与 stock 一致。
  - `resets`：`GCC_PCIE_0_BCR=4`、`GCC_PCIE_0_PHY_BCR=7`（`include/dt-bindings/clock/qcom,gcc-sm8450.h:206,209`）对应 stock `<0x24 0x04>` 和 `<0x24 0x07>`；`27a3ddc0b` 将 `&pcie0_phy` 改成 `fixed-clock`（125MHz，`#clock-cells=<0>`）并去掉其上的 `resets`，彻底消除了与 `pci-msm` 对 `pcie_0_phy_reset` 双重 `devm_reset_control_get` 独占冲突的问题（提交已生效）。
  - `remoteproc_adsp_glink` 的 `label = "adsp"`（`sm8475-xiaomi-liuqin.dts:3340-3351`）与 stock 一致；rproc `ssr_name` 为 `"lpass"`（`drivers/remoteproc/qcom_q6v5_pas.c` `sm8350_adsp_resource.ssr_name = "lpass"`），与 `msm_pcie` 注册的 `qcom_register_early_ssr_notifier("lpass", ...)`（`pci-msm.c:6868`）和 fastrpc 的 `lpass` SSR notifier 日志一致，不是 SSR 名不匹配。mainline `glink_native_pm_ops` 只挂在 `compatible = "qcom,glink"` 的 `msm_glink` 平台驱动上（`drivers/soc/qcom/glink_probe.c:195-206`），仅设置 `should_wake`（`qcom_glink_native.c:2280-2297`），不会主动断开 `pcie_drv` 通道。

#### 2. `mhi.ko` 本体
- `ida-ko-audit.sh diff`：stock-only 日志/关键字符串 **0 条**；ours-only 函数 **0 个**；stock-only 的 9 个符号（`kzalloc`、`mhi_get_capability_offset`、`mhi_in_rddm`、`mhi_reg_write_enqueue`、`mhi_reset_data_chan`、`mhi_unprepare_channel`、`mhi_update_channel_state`、`mhi_update_transfer_state`、`parse_xfer_event`）全部为内联辅助函数，在 ours 中被内联，无独立语义差异。
- 编译的是 `drivers/bus/mhi/core/`（`drivers/bus/mhi/core/Makefile` 为 `init.o main.o pm.o boot.o misc.o debugfs.o`），`mhi_pm_suspend` 设 `MHI_STATE_M3`（`core/pm.c:888`）、`mhi_pm_fast_suspend` 设 `MHI_STATE_M3_FAST`（`core/misc.c:740`），与 stock `mhi.ko` 一致。`mhi.ko` 本体不需要改，MHI 侧唯一的休眠问题在客户端 `qrtr-mhi`（D01）。

#### 3. `qca_cld3_qca6490.ko`（参数、MSI、DMA mask、NAPI 收尾、RX ring 相关默认）
- **日志/ABI 字符串**：`diff` 的 stock-only 日志/关键字符串 **0 条**。函数名差主要是 LTO 内联（`lim_*`、`hif_pm_*`、`dp_*` 等被内联到调用方）；ours 额外函数集中在调试/测试支持（`__dsc_*`、`dsc_unit_test`、`hdd_crash_inject`、`hdd_sysfs_suspend/resume_*`、`alloc_mem_ce_debug_hist_data` 等调试历史与故障注入接口），不在正常休眠主路径，且 `hdd_crash_inject` 默认初值为 0（BSS）。
- **模块参数默认值全等**：直接解析 stock ELF `__param` 段（section 15，大小 `0x230` = 560B，步长 40B 共 **14 项**）及 `.rela__param` 重定位，按 NOBITS（`.bss` 初值 0）与 PROGBITS 精确读取，与源码逐项比对全部一致（无参数表异常）：
  - `con_mode` = 0（perm 0644，`wlan_hdd_main.c:1149`）；
  - `con_mode_ftm` = 0（perm 0644，`:1154`）；
  - `pcie_gen_speed` = 0（perm 0644，`:1160`）；
  - `con_mode_epping` = 0（perm 0644，`:1158`）；
  - `fwpath`：`.data` 首 u32 = 20（`kparam_string.maxlen`，`BUF_LEN=20`，`wlan_hdd_main.c:296-301`，perm 0644）；
  - `enable_dfs_chan_scan` = -1（`0xffffffff`，perm 0444，`:308`）；
  - `enable_11d` = -1（perm 0444，`:307`）；
  - `country_code` = NULL（perm 0444，`:303`）；
  - `timer_multiplier` arg = NULL（perm 0644，`:20794`）；
  - `dynamic_nss_mode` = 0（perm 0644）；
  - `dnss_debug_mode` = 0（perm 0644）；
  - `prealloc_disabled` = 1（`bool` true，`qdf_mem.c:507`，perm 0600）；
  - `qdf_log_dump_at_kernel_enable` = 1（true，`qdf_trace.c:40`，perm 0600）；
  - `qdf_log_flush_timer_period` = 0（`qdf_trace.c:44` 初值 0，perm 0600）。
- **PCIe 中断向量（注意是 MSI 而非 MSI-X）**：`src/ack-7.3/drivers/net/wireless/cnss2/pci_qcom.c:7-16` 静态配置 `total_vectors=32, total_users=4`：MHI 3 个（base 0）、CE 10 个（base 3）、WAKE 1 个（base 13）、DP 18 个（base 14），通过 `pci_alloc_irq_vectors(..., PCI_IRQ_MSI)` 分配（`cnss2/pci.c:4194-4197`）。从 stock `cnss2.ko` 数据段符号 `msi_config`（`.data` 偏移 `0x27d0` 附近）读取，首两个 u32 同样为 `(32, 4)`，用户数与布局一致。运行时日志实测 MHI 3 向量、WAKE vector index 13、CE index 3 起、DP index 14 起，与表完全吻合。
- **DMA mask**：`cnss2/pci.c:4363-4374` 对 `QCA6490_DEVICE_ID` 选 `PCI_DMA_MASK_36_BIT`（`0xfffffffff`）并调 `dma_set_mask` + `dma_set_coherent_mask`（`:4379-4385`）。stock `hif_init_dma_mask@0x40b4a0` 只在参数 `bus_type == 6`（`QDF_BUS_TYPE_IPCI`，枚举值见 `techpack/wlan/qca-wifi-host-cmn/qdf/linux/src/i_qdf_types.h:230-238`：`PCI=0, AHB=1, SNOC=2, SIM=3, SDIO=4, USB=5, IPCI=6`）时设 37 位 `0x1FFFFFFFFF`；ours `hif_main.c:1284-1303` 同样在 `QDF_BUS_TYPE_IPCI` 分支处理（调用 `qdf_set_dma_coherent_mask` 走 `dma_set_mask_and_coherent`），PCIe 总线（`bus_type=0`）不走该分支。`if_pci.c:1734` 的 `#ifdef CONFIG_ARM_LPAE` 在 arm64 上不定义，且不属于 cnss PLD 路径。运行时日志 `Set PCI DMA MASK (0xfffffffff)` 与预期一致。
- **NAPI 收尾（全树 `netif_napi_del` 共 4 处，逐处核对无遗漏）**：
  1. `techpack/wlan/qca-wifi-host-cmn/hif/src/hif_napi.c:101-107`：`hif_deinit_rx_thread_napi` 有 `if (napii->rx_thread_napi.dev)` 保护，先 `napi_disable` 再 `netif_napi_del`；init 侧 `:92` 对应 `napi_enable`（`26b7833de` 修复点）。
  2. `hif/src/hif_napi.c:378-398`（CE NAPI）：`hif->napi_data.state == HIF_NAPI_CONF_UP` 时非 force 返回 `-EPERM` 不删（`:384-385`），force 时 `:380` 先 `napi_disable`；非 `CONF_UP` 状态表示 NAPI 未启用或已被 disable。内核 7.3 的 `napi_disable_locked` 会置 `NAPI_STATE_SCHED`（`net/core/dev.c:7756-7776`），`__netif_napi_del_locked` 检查的是 `WARN_ON(!test_bit(NAPI_STATE_SCHED, ...))`（`dev.c:7843-7852`），因此在 7.3 语义下 `hif_napi.c:398` 状态一致、不会 WARN，也无需对已 disabled 的 NAPI 再补 `napi_disable`（重复 disable 反而多余）。
  3. `hif/src/hif_exec.c:690-705`：`ctx->inited` 保护下 `napi_disable` 后 `netif_napi_del`，create 侧 `:736` 有 `napi_enable`。
  4. `qcacld-3.0/core/dp/txrx3.0/dp_rx_thread.c:799-800`：`napi_disable` + `netif_napi_del`，create 侧 `:787` 有 `napi_enable`。
  - 结合真机 IDLE_SHUTDOWN 实测 0 WARN，确认 NAPI 清理链已闭合，无遗漏的 NAPI 反注册点。
- **RX ring 尺寸 / 常规 INI 默认值**：未在 `qca_cld3` 发现 stock-only 配置字符串或 RX ring 默认宏相关字符串差异；ring 尺寸走 `wlan_cfg` 配置表和目标能力协商，按要求未展开无意义的通用参数表 diff，未发现指向稳定性的硬编码差异。

#### 4. 小模块逐项核对结果
- **`cnss_prealloc.ko`**：
  - 5 个池配置完全一致：8K×22、16K×16、32K×6、64K×8、128K×5（`drivers/net/wireless/cnss_prealloc/cnss_prealloc.c:52-58`）。stock `init_module@0x1494`（size 352）以 `i += 10`（qword 索引步长 10 = 80B 结构体）循环 `i != 50` 共 5 次，`kmem_cache_create_usercopy` 标志 `0x4000000`（`SLAB_ACCOUNT`）和 mempool 最小数匹配。
  - stock `wcnss_prealloc_put@0x1250` 通过检查页 slab cache 指针是否等于 5 个池 cache 之一（非 `page->slab_cache` 字段名，而是内联后的 `virt_to_slab` 得到 slab 结构再比 cache 指针）决定归还哪个池；ours `cnss_pool_get_index`（`cnss_prealloc.c:150-170`）使用 `kmem_cache_owns(cnss_pools[i].cache, mem)`（`09fa00a7d` 引入）正是 6.12+ `struct slab` 私有化的正确等价实现，且避免了用 `ksize()` 判断时把普通 `kmalloc-8k` 误归入 `cnss-pool-8k` 的错缓存释放。导出函数 `wcnss_prealloc_get/put/check_memory_leak` 均存在，`diff` 无 stock-only 导出或字符串。
- **`cnss_utils.ko`**：
  - stock 的所有导出函数（`cnss_utils_get/set_wlan_mac_address`、`get/set_wlan_derived_mac_address`、`get/set_wlan_unsafe_channel`、`get/set_wlan_dfs_nol`、`get/set_cc_source`、`get/increment_driver_load_cnt`）在 ours 均存在（stock-only 函数 **0 个**，stock-only 字符串 **0 条**）。
  - debugfs 目录名 `"cnss_utils"` 与文件名 `"mac_address"` 与 stock 字符串完全一致（`cnss_utils.c:432-440`），MAC 读写逻辑一致。
- **`cnss_nl.ko`**：
  - stock `cld80211_fam`（`.data..ro_after_init` size 104）数据 dump：`name` 内联字符数组为 `"cld80211"`，`+24` version = 1，`+28` maxattr = 5（与 `include/net/cnss_nl.h:29-38` 的 `CLD80211_ATTR_MAX` = 5 一致），policy 指针 `+40` → `.rodata+0`，ops 指针 `+64` → `.bss` 大小 `0x8c0`（40 × 56B = 2240B，对应 `CLD80211_MAX_COMMANDS = 40` 及 `cnss_nl.c:160-171` 的 `cmd` 1..40 循环），组播名 `"svc_msgs"`。
  - ours `cnss_nl.c` 的命令/policy 长度（`NLA_U32` / `NLA_BINARY` 等）与 family 参数一致，`diff` 无 stock-only 字符串或函数。`CLD80211` genl family 名、cmd 范围 1..40、attr max 5 均与 stock ABI 相同。
- **`mi_cnss_statistic.ko`**：
  - 直接 dump stock ELF `cnss_statistic_genl_family`（`.data` size 104）：`name = "cnss_statistic"`、`version`（`+24`）= 1、`maxattr`（`+28`）= 3、`mcgrps` 指向 `"events"`；`cnss_statistic_genl_ops`（size 168 = 3 × 56B）3 项的 `.cmd` 字段分别为 **2、3、4**，`doit` 分别指向 `cnss_statistic_genl_debug`、`cnss_statistic_genl_enable`、`cnss_statistic_genl_disable`。
  - ours `src/ack-7.3/drivers/net/wireless/mi_cnss_statistic/genl.c:27-50, 76-105`：命令枚举 `UNSPEC=0, EVENT_WOW_WAKEUP=1, DEBUG=2, ENABLE=3, DISABLE=4`，故三个 op 的 cmd 正是 2、3、4；`ATTR` 枚举 `UNSPEC=0, PROTO_SUBTYPE=1, SRC_PORT=2, DST_PORT=3, MAX=3`，policy 3 项全为 `NLA_U16`。family 名、版本、maxattr、mcgrp、policy 类型与 stock 完全一致。
  - 用户态 ABI 交叉核对说明：预置的 `tmpdev/audit-full-20261227/userspace-abi/` 只有 3 个文本摘要文件（`hal-sys-dev-proc-paths.txt`、`selected-hal-strings.txt`、`vendor-rc-entries.txt`），其中未检索到 `cnss_statistic` / `cld80211` 字符串；因此 genl ABI 结论基于上述 stock `.ko` 结构体精确 dump 与源码相等，未伪称反汇编了用户态 HAL 二进制。

#### 5. `wlan_firmware_service.ko` 与 `cnss_utils` / `cnss_plat_ipc_qmi` QMI（含 QLA）接口
- **`wlan_firmware_service.ko`**：该模块只提供 WLFW QMI 消息编码/解码表（`wlfw_*_msg_v01_ei`）供其他模块链接/引用，本身不在内核起 WLFW QMI server（WLFW 服务端在固件侧）。stock `init_module@0x6d0c`（size 116）仅 `of_find_node_with_property(0, "qcom,wlan")` 循环检查 `of_device_is_available`，找到返回 0、无可用节点返回 `4294967277LL`（`-ENODEV`）。ours `src/ack-7.3/drivers/net/wireless/cnss_utils/wlan_firmware_service_v01.c:5918-5941` 的 `wlfw_is_valid_dt_node_found` / `wlfw_init` 与之完全等价，`WLFW_SERVICE_ID_V01 = 0x45`、`WLFW_SERVICE_VERS_V01 = 0x01`（头文件 `wlan_firmware_service_v01.h:11-12`），导出的 `ei` 表符号无 stock-only 缺失。
- **`cnss_plat_ipc_qmi_svc`（QMI/QLA 接口核对）**：
  - ABI 一致：service ID `CNSS_PLATFORM_SERVICE_ID_V01`（vers、instance 与 stock `qmi_add_server` 参数一致）；`cnss_plat_ipc_qmi_req_handlers` 4 个 `QMI_REQUEST`（`CNSS_PLAT_IPC_QMI_REG_CLIENT_REQ_V01`、`INIT_SETUP_REQ_V01`、`FILE_DOWNLOAD_REQ_V01`、`FILE_UPLOAD_REQ_V01`，`cnss_plat_ipc_qmi.c:734-768`）的 msg_id、decoded_size、`ei` 与回调与 stock `init_fn` 注册的 handler 表一致；`CNSS_PLAT_IPC_MAX_QMI_CLIENTS`、`MAX_USER` 等客户端数组边界逻辑一致。
  - QLA 差异及评估：stock `cnss_plat_ipc_qmi` 初始化用厂商 `qmi_init`（传入非 NULL 的 options/QLA 配置）；ours 使用 mainline GKI 内核 QMI 接口 `qmi_handle_init(svc->svc_hdl, CNSS_PLAT_IPC_QMI_MAX_MSG_SIZE_V01, &cnss_plat_ipc_qmi_ops, cnss_plat_ipc_qmi_req_handlers)`（`cnss_plat_ipc_qmi.c:871-879`）+ `qmi_add_server(..., ID, VERS, 0)`（`:894-900`）。内核 `qmi_handle_init` 内部已对接 GKI qmi/QLA 复用通道，用户态 QMI socket 能正常路由到该 service handle，无需改回厂商 `qmi_init` options 结构体。
  - 实测运行证据（`tmpdev/t6_live_dmesg.txt`）：5.079s `cnss_plat: CNSS Platform IPC QMI Service is started`；18.920965s `cnss_plat: cnss_plat_ipc_qmi_reg_client_req_handler: QMI Client Connected. QMI Socket Node: 1 Port: 16468 ID: 1` —— `cnss-daemon` 已通过 mainline `qmi_handle_init` 服务端成功建立 QMI 客户端连接（client ID 1）。模块 `init_module` 对 DT `"qcom,wlan"` available 节点的加载门控也与 stock `cnss_plat_ipc` 门控一致，当前 DTS 具备该节点。

---
### J. F07：QSEECOM / FastRPC / Sensors SSC / IPC-Lite / ramdump

> 以下摘自 `F07.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F07-*.c`）：

### QSEECOM（`qseecom-mod.ko` 对照 `src/ack-7.3/drivers/misc/qseecom.c`）

1. **64 位 ioctl 命令表与结构体 size 一致**：`qseecom_ioctl@0x21b04`（`F07-qseecom-ioctl.c`）与 `include/uapi/linux/qseecom.h:305-412`、`qseecom.c:7633-8362`（36 个命令，magic `0x97`）。用 Python `ctypes` LP64 计算全部结构体 size 并生成 `_IOC` 命令码，与原厂反编译 switch 常量逐一比对一致（反编译中成串连续 case 标签只是跳转表空洞，落入 default 返回 `-ENOIOCTLCMD`）。重点核对：`SEND_MODFD_CMD` `0xc0409704` 与 `SEND_MODFD_CMD_64` `0xc0409723`（原厂均走 `_qseecom_send_modfd_cmd` 带 is64 标志）、`QTEEC_OPEN` `0xc040971e`（copy size `0x40`）、`QTEEC_INVOKE` `0xc0409720`、`QTEEC_CANCEL` `0xc0409721`、`GET_QSEOS_VERSION` `0xc004970a`、`IS_ES_ACTIVATED` `0xc0049714`、`SET_BUS_SCALING` `0xc0049717`、`WIPE_KEY` `0xc0089712`、`MDTP` `0xc0209722`（copy size `0x20`）。无 `MAP_IMAGES`/`MAP_DMABUF` 独立命令（两侧均通过 `SEND_MODFD_CMD` 的 dma-buf fd 或 `SET_MEM_PARAM` 实现）。
2. **MDTP DIP 参数边界与 shmbridge 分配一致**：`qseecom_ioctl@0x21b04` 内联 MDTP 分支（`F07-qseecom-ioctl.c:1207-1245`）检查 `in_buf/out_buf` 非空、`!((size-1)>>17)`（即 `0 < size <= 0x20000` = 128 KiB）和 `direction < 2`，缓冲区按 `(size + 4095) & 0xFFFFF000` PAGE_ALIGN 分配并 `memset` 清零、flush cache，SCM ID `533` (`0x215`)。与我们 `qseecom_mdtp_cipher_dip`（`qseecom.c:6907-6983`）的 `MAX_DIP = 0x20000`（`:88`）、`req.direction > 1`（`:6934`）、`PAGE_ALIGN`（`:6941,6959`）完全一致。
3. **open / release / fops 一致**：`qseecom_open@0x2f598` / `qseecom_release@0x2f65c` 与 `qseecom.c:8366-8467` 一致：`open` 分配私有结构、设 `type=QSEECOM_GENERIC(4)`，分配 32 字节 `sglistinfo_shm`（`qtee_shmbridge_allocate_shm(32, &...)`）并清零，失败 `-ENOMEM`；`release` 按 `type`（1 client app / 2 listener / 3/4 unmap dmabuf / 5 free 及 keymaster 特殊处理）回收并 `qtee_shmbridge_free_shm`。两侧 `file_operations` 均只有 `open/release/unlocked_ioctl/compat_ioctl`，**无 `.mmap`**（我们 `qseecom.c:8469-8477`）。
4. **SHMBRIDGE 注册逻辑一致**：
   - `qseecom_dmabuf_map@0x2af90`（及内联 `create_bridge_for_secbuf`）对照我们 `qseecom_dmabuf_map`（`qseecom.c:1322-1371`）：attach + map_attachment 后检查 `qtee_shmbridge_is_enabled()`、`qtee_shmbridge_query(phys)` 已注册则跳过、`!exclusive_owner || nents != 1` 跳过、读取 `vmperm` 后 `qtee_shmbridge_register`（`PERM_READ|PERM_WRITE=6`），`-EEXIST` 视为成功并挂 destructor。
   - `qseecom_register_heap_shmbridge@0x2f4cc` 对照我们 `qseecom.c:9575-9604`：从 reserved_mem 取 pa/size，以 `VMID_HLOS = 0x3`（`include/dt-bindings/firmware/qcom,scm.h:12`）、`ns_vm_perm = PERM_READ|PERM_WRITE = 6`（`QCOM_SCM_PERM_READ 0x4 | PERM_WRITE 0x2`，`include/linux/firmware/qcom/qcom_scm.h:56-59`）、`ns_vmid_num=1` 注册，与原厂常量 `n3=3, n6=6` 完全一致。`qseecom_register_shmbridge`（`:9606-9639`）同样注册 `qseecom_ta_mem`、`qseecom_mem`、`user_contig_mem`（受 DT `no-user-contig-mem-support` 控制）。
   - `src/ack-7.3/drivers/firmware/qcom/qtee_shmbridge.c` 的 register 参数校验（非空、`ns_vmid_num <= MAXSHMVMS`）、`allocate_shm` 的 `default_bridge` size 上限与 `min_alloc_order` 对齐、`free/flush/inv` 均与 shmbridge 语义一致，原厂 `qseecom` 不依赖 `CONFIG_QCOM_SMCINVOKE`。
5. **QSEECom SCM 调用与重试一致**：`qseecom_scm_call@0x27a08`（TZSCHEDULER case 1..31 命令映射）与我们的 QSEOS 命令宏一致；`__qseecom_scm_call2_locked`（原厂内联可见，伪代码行 1252-1273）在返回 `-EBUSY(-16)` 或 TZ 返回 `-315`（`-QSEE_RESULT_FAIL_APP_BUSY`）时解锁 `msleep(30)` 后重试，最多 67 次、剩余约 34 次时打 warning，随后 disable clk，与我们 `qseecom.c:479-500` 完全一致。SCM 底层经 `qcom_scm_qseecom_call` 发包。

#### FastRPC / ADSPRPC（`frpc-adsprpc.ko` 对照 `src/ack-7.3/drivers/char/adsprpc.c`、`adsprpc_compat.c`）

6. **ioctl ABI 命令码与结构体 size 全量匹配**：`fastrpc_device_ioctl@0x352e8` 与 `adsprpc_shared.h:10-35` 的 21 个命令（含 `INVOKE` `0xc0105201`、`MMAP` `0xc0205202`、`INVOKE_FD` `0xc0105204`、`SETMODE` `0xc0045205`、`INIT` `0xc01c5206`、`CONTROL` `0xc00c520c`、`GETINFO` `0xc0045208`、`MMAP_64` `0xc020520e`、`INVOKE2` `0xc0185212`、`MEM_MAP` `0xc0405213`（size 64）、`MEM_UNMAP` `0xc0305214`（size 48）、`NOTIF_RSP` `0xc00c5216`（size 12）、`INIT_ATTRS` `0xc024520a` 等）经 `ctypes` 计算与原厂 switch 常量完全一致。`fops` 两侧均只有 open/release/unlocked_ioctl/compat_ioctl，无 `.mmap`/`.poll`（我们 `:7214-7219`）。只创建 minor0 `adsprpc-smd` 与 minor1 `adsprpc-smd-secure` 两个节点、`class="fastrpc"`（我们 `:190, :768, :7955-7987`）与原厂 `init_module@0x47f04`/`fastrpc_probe@0x33190` 一致。
7. **MEM_MAP / MEM_UNMAP 参数顺序与错误码一致**：原厂 `fastrpc_device_ioctl` 内联 mem_map/unmap（参数从 fd、attrs、vaddrin、length、flags 依次取自结构体 offset 0/20/24/32/16）与 compat 辅助函数 `compat_get_fastrpc_ioctl_mem_map@0x43758`、`compat_put_fastrpc_ioctl_mem_map@0x44b4c`、`compat_get_fastrpc_ioctl_mem_unmap@0x44e2c` 对照我们 `MEM_MAP/MEM_UNMAP`（`adsprpc.c:5207-5308`）：调用 `fastrpc_mmap_create` 参数顺序、`raddr` 非空 `-EEXIST`、`flags` 允许值与 `-EBADMSG(-74)` 校验一致；`fastrpc_mmap_create` 内检查 `dsp_proc_init == 1`（我们 `:5213,5261` 等 `VERIFY`）与原厂一致。
8. **IOMMU/SMMU 映射 vmid 与 hypervisor 权限赋值一致**：`fastrpc_mmap_create@0x2b130`（另用 `objdump` 核对 `0x3a30-0x3a7c`）`srcVM = {VMID_HLOS(3)}`（1 个）、`destVM = {3, chan->vmid}`（2 个）、`destVMperm = {6, 7}`（RW 与 RWX）与我们 `adsprpc.c:1718-1735`（`srcVM={VMID_HLOS}`、`destVM={VMID_HLOS, vmid}`、`destVMperm={PERM_READ|PERM_WRITE=6, RWX=7}`）一致；`adsprpc_hyp_assign_phys`（`adsprpc.c:87-110`）`qcom_scm_assign_mem` 时 `srcvm |= BIT(vmid)` 与原厂 hyp 赋权位运算一致。解除映射 `fastrpc_mmap_free@0x2c1c0`（`objdump` `0x4474-0x44bc`）`srcVM={HLOS,vmid}`、`dest={HLOS}`、perm=7 与我们 `adsprpc.c:1436-1457` 一致。`fastrpc_internal_mmap@0x38c5c`、`fastrpc_mmap_remove@0x39278`、`fastrpc_mmap_on_dsp@0x2bf18` 主流程亦核对一致。
9. **SETMODE / CONTROL / RPC_POLL 一致**：原厂 `SETMODE`（`0xc0045205`）mode 0/1/2/4，mode 4（session 模式）检查 `untrusted_process` 后设 `sessionid=1` 并置 `SESSION_ID_MASK`，与我们 `fastrpc_setmode`（`adsprpc.c:6482-6511`）一致；`CONTROL`（`0xc00c520c`）支持 req 1/3/4/5/6/7（无 case 2，default 返回 `-EBADRQC(-56)`）与我们 `fastrpc_internal_control`（`:6356-6461`）一致；case 7 `RPC_POLL` 仅允许 CDSP (`cid==3`) 且 `proc_flags==1`、timeout<=10000、超时错码与我们 `fastrpc_manage_poll_mode`（`:6325-6354`）一致。`GETINFO` 返回 SMMU enable 标志与 `fastrpc_get_info_from_kernel` 逻辑一致。
10. **unsigned PD 与 secure 设备策略一致**：原厂 `init_module@0x47f04` 默认所有 domain `secure=1, unsigned_support=0`，仅 CDSP(idx 3) `secure=0, unsigned_support=1`（`gfa+74392/74396` 写 0/1），与我们 `adsprpc.c:3224-3235` 完全一致；原厂对 `unsigned_support=1 && secure==1` 通道禁止 unsigned PD 打开（`fastrpc_device_open` 处检查 `gfa + 24248*cid + 1648/1652`），以及 `is_unsigned_pd` 时禁止 `ADSP_MMAP_REMOTE_HEAP_ADDR`（`-EINVAL`）也与我们一致。我们 DT `sm8475-xiaomi-liuqin.dts:3392` 的 `qcom,unsigned-support-domains = <0x09>` 与原厂合并 DT `tmpdev/stock/dtbs_dts/dtb-08.dts:9761` 完全一致（dmesg 已确认 domain 0/3 `unsigned_support=1`，保证 `sscrpcd sensorspd` 打开 domain 0 不失败，12-25 修复有效）。`qcom,fastrpc-gids = <0xb5c>`（`:3390`，即 2908）与原厂一致；`untrusted_process`（`current->tgid != fl->tgid_open`）及 privileged GID 位处理（`adsprpc.c:4053-4066`、`:6184-6185`）一致。
11. **invoke / open / release / SSR 其余阶段一致**：`fastrpc_internal_invoke@0x2d374` 主流程（context 分配、句柄校验、SCM 翻译、异步队列、SMMU fault 检查）与我们一致（原厂在 ioctl INVOKE 分支额外早查 `dsp_proc_init==1` 否则 `-EHOSTDOWN(-112)`，我们在 init 后 `sctx` 建立的路径返回 `-EBADR` 且正常客户端必先 init，差异仅为未初始化调用的早期错误码，不单列问题）。`fastrpc_device_open@0x37a70`、`fastrpc_device_release@0x37c78`、`fastrpc_channel_open@0x38744`、`fastrpc_release_current_dsp_process@0x384ac`（file_close 状态机、`PROCESS_GROUP` handle=1 method=1 关闭 DSP 进程）与我们逻辑一致。SSR `BEFORE_SHUTDOWN`（ssrcount++、`reinit_completion`、`SUBSYSTEM_RESTARTING`，我们 `:7104-7121`）、`AFTER_SHUTDOWN`（`SUBSYSTEM_DOWN`、唤醒 shutdown completion，我们 `:7122-7137` 用 `complete_all` 是原厂 `complete` 的安全超集）、`AFTER_POWERUP`（`SUBSYSTEM_UP`，`:7156-7163`）及 `fastrpc_notify_users@0x39a54` / `fastrpc_notify_users_staticpd_pdr@0x34f18` 均已核对。12-25 旧审计的 `complete`/`mmap` hyp unassign 问题均已落实。
12. **FastRPC compat ioctl 一致**：`compat_fastrpc_device_ioctl@0x3accc` 与 `src/ack-7.3/drivers/char/adsprpc_compat.c:917-1021` 支持的转换命令（INVOKE、FD、ATTRS、CRC、PERF、CONTROL、GET_DSP_INFO、GETINFO、SETMODE、INVOKE2、MEM_MAP/MEM_UNMAP、MMAP/MUNMAP 等）命令码与结构体尺寸一致（如 32 位 INVOKE_FD `0xc0105204` size 16、INIT_ATTRS `0xc024520a` size 36）。顶层 default 我们返回 `-ENOTTY`、原厂返回 `-ENOIOCTLCMD`，内核 `do_ioctl` 会将后者统一转换为用户态 `ENOTTY`，非差异。全 vendor 仅 5 个 Hexagon skel `.so` 含 `fastrpc` 字符串，无 ARM32 Linux FastRPC 客户端二进制。

#### Sensors SSC（`sensors_ssc.ko` 对照 `src/ack-7.3/drivers/soc/qcom/sensors_ssc.c`）

13. **全量 12 个非 thunk 函数核对一致**：`sensors_ssc_ioctl@0x1168` 只处理 `0x80046403` 与 `0x80086403` 两个命令，读取 ARM 通用定时器 `CNTVCT_EL0 * 16 / 0x249F`（慢时钟 Hz 换算为 µs 时钟源计数）后 `put_user` u32，其余命令 `-EINVAL`；`sensors_ssc_open@0x1334` / `sensors_ssc_release@0x1344` 返回 0，无 read/write/poll/mmap。与我们 `sensors_ssc.c:334-355` 完全一致。
14. **probe / sysfs / 字符设备 / rproc 启动一致**：`sensors_ssc_probe@0x1354`（检查 `qcom,rproc-handle`、`rproc_get_by_phandle` 失败 `-EPROBE_DEFER`、`kernel_kobj` 下建 `boot_slpi` kobject 与 `boot`/`ssr` 属性 mode `0220`、`class="ssc"`、`DRV_NAME="sensors"` 生成 `/dev/sensors`、`INIT_WORK` 不立即 schedule）与 `slpi_load_fw@0x174c`（`qcom,firmware-name` 仅 `"slpi2.mdt"` 时 `rproc_set_firmware` 后 `rproc_boot`）及 `slpi_boot_store@0x1910` / `slpi_ssr_store@0x19e0` 均与我们 `sensors_ssc.c:29-30, 75-141, 357-443` 一致。`/dev/sensors` 只提供慢时钟 timer ioctl，真实传感器数据走 FastRPC `sensors_pdr_sdsprpc`（dmesg PDR up），70 传感器真机已验收。

#### IPC Lite（`qcom_ipc_lite.ko` 对照 `src/ack-7.3/drivers/media/platform/msm/synx/qcom_ipc_lite.c`）

15. **全部 6 个核心函数核对一致**：`ipc_lite_register_client@0x115c`、`ipc_lite_msg_send@0x11ac`、`ipc_lite_rpmsg_probe@0x1234`、`ipc_lite_rpmsg_remove@0x128c`、`ipc_lite_rpmsg_callback@0x12b0`、`init_module@0x13b0` 与 `qcom_ipc_lite.c:19-107` 完全一致：rpmsg 匹配名 `"ipcliteglink-apps-dsp"`、driver name `"qcom,msm_ipclite_rpmsg"`、导出 `ipc_lite_register_client` / `ipc_lite_msg_send`（调 `rpmsg_send` / `rpmsg_trysend` 发送 8 字节）、callback 以 `IPCC_CLIENT_CDSP = 6` 和 `*(uint64_t *)data` 回调客户端。不创建字符设备，无 ioctl，供 camera synx 栈使用；符号与字符串 diff 无差异。

#### qcom_ramdump 与模块符号（除差异 4 外）

16. **4 个核心 ramdump 函数与 `devcoredump` 语义一致**：`dump_enabled@0x116c`、`qcom_dump@0x1188`、`qcom_elf_dump@0x1378`、`qcom_fw_elf_dump@0x16a0` 与我们 `src/ack-7.3/drivers/soc/qcom/qcom_ramdump.c:49-251` 一致：构造 ELF32/64 `PT_LOAD` program header、跳过 `QCOM_MDT_TYPE_HASH` 段、`dev_coredumpm` + completion 同步等待用户态读取、`qcom_devcd_readv@0x1a88` 用 `memory_read_from_buffer`、`qcom_devcd_freev@0x1aec` `vfree` + `complete_all` 唤醒释放。真机 `frpc-adsprpc.ko` 与 `cnss2.ko` 所需符号全部满足。

#### 7.3 后 27 个提交回归排查

针对 `92015eb1b..19a6975c3` 窗口，本批 6 个模块未发现新引入的 P0 级崩溃/越界/UAF 回归；差异 1 属于 12-25 旧审计修复残留不完整，差异 2/3/4 属于配置与早期移植裁剪（`compat_qseecom.c` 注释自述 6.12 移植桩）遗留。

---
### K. F08：Battery / Charger / UCSI / Type-C

> 以下摘自 `F08.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F08-*.c`）：

1. **`qcom-battery` class 属性全集与 power_supply 属性数组完全一致**：stock `battery_class_attrs`（ELF 重定位解析，195 项） vs 我们 7.3 编译产物 `battery_class_attrs`（195 项），集合差为 0；旧报告 B8-5 的 8 个节点（`atest/batt_sn/blank_status/last_node/max_life_temp/max_life_vol/over_vol_duration/screen_cctog`）及 `XM_PROP_LAST_NODE=190` 均已补齐（我们 `:6470-6478,6387-6417` 等）。`battery_props`（24 项）、`usb_props`（8 项）、`wls_props`（6 项）逐位置符号映射与 stock（`battery_props` 数组）一一对应；`wls_psy_set_prop` 两边都是空桩（stock `wls_psy_set_prop@0xa554` vs 我们 `:1404-1415`）。
2. **GLINK BC 报文头、字段顺序、opcode、owner 与同步写流程一致**：`MSG_OWNER_BC=32778`、`BC_BATTERY_STATUS_GET/SET=0x30/0x31` 等全部 opcode 与 `include/linux/soc/qcom/pmic_glink.h:18-22` 12B hdr 及 `:393-398` `battery_id/property_id/value` 顺序与 stock `battery_chg_probe@0x69d4`、`battery_chg_callback@0x839c` 一致；`battery_chg_write`（stock `0x6908` vs 我们 `:737-765`）等待超时 `BC_WAIT_TIME_MS=1000`、`block_tx`/`PMIC_GLINK_STATE_DOWN` 处理一致。
3. **认证相关节点读写逻辑一致**：`authentic_show/store`（stock `0xbf68`/`0xc038` vs 我们 `:2919-2954`）、`pd_verifed_show/store`（stock `0xcdd4`/`0xce84` vs 我们 `:3769-3803`）、`verify_digest_show/store`（stock `0xb9d0`/`0xbaf4` vs 我们 `:2753-2813`，32B digest 与 slave_fg 标志）、`batt_sn_show`（stock `0x10fe0` vs 我们 `:6314-6335`，均发 `XM_PROP_WLS_DEBUG (0x4C)`、`type=2` 的 220B 请求）、`request_vdm_cmd` UVDM 状态机（stock `0xc498`/`0xc818` vs 我们 `:3576-3704`）。
4. **PD/PPS 与 USB 类型属性一致**：`apdo_max_show`（stock `0xf5cc` vs 我们 `:4113-4127`，prop 45）、`fastchg_mode_show`（stock `0xdbc0` vs 我们 `:4097-4111`，prop 0x26=38）、`real_type_show`（stock `0xb834` vs 我们 `:2720-2735` + `:1436-1456`）、`power_max_show`（stock `0x13f70` vs 我们 `:6177-6213`，prop 0x2E=46，usb/wls online 任一在线才读）、`input_suspend_show/store`（stock `0xda3c`/`0xdaec` vs 我们 `:4061-4095`，prop 0x25=37）。`usb_psy_get/set_prop`（stock `0x99bc`/`0x9ba0` vs 我们 `:1633-1703`）和 `battery_psy_get/set_prop`（stock `0x9f24`/`0xa134` vs 我们 `:1783-1882`）的数值缩放与可写属性一致；`usb_psy_desc.type` 随 USB 类型映射在 stock `battery_chg_update_usb_type_work@0x7688` 与我们 `:1176-1221` 一致。
5. **probe / DT 解析 / 类注册 / 关机与船运模式一致**：`battery_chg_probe`（stock `0x69d4` vs 我们 `:7075-7223`）`num_thermal_levels=16`（`MAX_THERMAL_LEVEL`）、`default restrict fcc = 1000000`、`reboot_notifier` 优先级 255、`qcom-battery` class_register、`dev_type_xiaomi_uevent`、panel notifier 延迟 5s 注册一致；`battery_chg_parse_dt`（我们 `:6745-6790`）与 stock probe 内联 DT 解析一致；`battery_chg_ship_mode`（stock `0x93c4` vs 我们 `:6792-6813`）均在 `ship_mode_en && code == SYS_POWER_OFF (0x0003)` 时发 16B opcode `0x36` 船运模式命令。
6. **micharge HAL 在 liuqin（taro）所选路径与 `batterysecret`/`mi_thermald` 必需节点全部提供**：包括 `qcom-battery/{soh,resistance,authentic,pd_verifed,apdo_max,real_type,quick_charge_type,fastchg_mode,soc_decimal,soc_decimal_rate,input_suspend,night_charging,smart_batt,shipmode_count_reset,bt_state,rx_cr,tx_adapter,reverse_chg_mode,wls_car_adapter,power_max,has_dp,adapter_id,adapter_svid,current_state,verify_digest,verify_process,verify_slave_flag,request_vdm_cmd,pdo2,slave_authentic,connector_temp}`，以及 `/sys/class/power_supply/battery/charge_control_limit`、`battery/current_now` 等。仅有 4 个路径（`cool_mode`、`bt_transfer_start`、`wireless/reverse_pen_soc`、`is_old_hw`）两边内核都未实现，非移植回归。
7. **pen 充电通知与 hBoost 通知闭环一致**：`register_hboost_event_notifier`/`unregister_hboost_event_notifier`（stock 导出 vs 我们 `:7271-7281` 导出，`swr-haptics.c:837,875` 消费）一致；pen 充电 hall3/hall4 状态变化经 `pen_charge_notifier_work`（stock `0x10ff0` vs 我们 `:1273-1300`）通知触控（通过内建 `nt36xxx.c` 的通知链符号闭环）。
8. **`ucsi_glink` GLINK UCSI 报文长度/对齐与 notifier ABI 一致**：64B write / 12B read / 64B read_ack（ret_code 偏移 60）/ 16B write_ack（ret_code 偏移 12）/ 24B notify 及 opcode `0x11/0x12/0x13` 与 stock `ucsi_qti_glink_write@0x21e4`、`ucsi_qti_read@0x1dd4`、`ucsi_callback@0x1698` 一致；`register_ucsi_glink_notifier` 的 `ucsi_glink_constat_info` 字段布局与 CONSTAT 位域（`CONNECTED`=bit19、`PARTNER_TYPE`=bits29..31、`partner_change`=bit11、USB/ALT flag=bit21/22）经 `5e8f3422b` 改为 `UCSI_CONSTAT` 宏后仍与 stock `ucsi_qti_notify@0x2054` 完全等价；role switch / PPM reset 依赖的 `async_control`/`poll_cci`/`read_cci` 回调齐备。
9. **`qcom-i2c-pmic.ko` 与 `xm_power.ko` 确认无需打包**：前者 DT 节点/compatible 在 liuqin 完全不存在，电荷泵由 ADSP GLINK 管理；后者纯 10s 周期 printk wakelock 调试模块，无任何用户态 ABI 节点，与 stock `power_info_dump_func@0x10d8`/`init_module@0x12a4` 逻辑一致。
### L. F09：小米私有模块已核实无风险项

> 以下摘自 `F09.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F09-*.c`）：

1. **`mmhardware_sysfs` 7.3 源码与原厂路径、属性名、注册语义一致**：原厂 `mmhardware_initialize_sysfs@0x1390`、`mm_register_show@0x10fc`、`register_kobj_under_mmsysfs@0x1444` vs 我们 `src/ack-7.3/drivers/misc/mmhardware_sysfs.c:13-95, 103-115, 136-157`；确认创建在 `/sys/mm_hardware`（`kernel_kobj->parent`）而非 `/sys/kernel/mm_hardware`。当前未加载不影响音频（7.3 音频 `.ko` 不导入 `register_kobj_under_mmsysfs`），属打包遗漏而非源码差异。
2. **`hardwareinfo` 无 `/proc/hardwareinfo` ABI，用户态零依赖**：原厂 `xiaomi_hardwareinfo_probe@0x14bc`、`show_xiaomi_hardw_info@0x16b4`、`set_xiaomi_hardw_info@0x16f4`、`xiaomi_hardwareinfo_register@0x112c` 证明其实际接口仅为平台设备 sysfs `hardw_info` 属性 + Minidump 区域 `"HARDW_INFO"`；`vendor/xiaomi`/`device/xiaomi`/`citsensorservice` 均无任何引用，rc 无权限配置，310 个 stock `.ko` 无 `xiaomi_hardwareinfo_register` 导入。矩阵里“`/proc/hardwareinfo`”的旧注释是误猜，我们 7.3 不移植不会丢失 `/proc` ABI。
3. **`binder_gki` 由主线 binder 接管导致 `binder_prio`/`binderinfo`/`millet_binder` 的钩子 ABI 在 7.3 不存在**：原厂分别依赖 `android_vh_binder_set_priority`/`trans`/`priority_skip`（`binder_prio init_module@0x1414`）、`android_vh_binder_transaction_init`/`print_transaction_info`（`binderinfo init_module@0x12a4`）、`oem_register_binder_hook`（`millet_binder init_module@0x2034`），在 `src/ack-7.3` 均 0 命中；与矩阵第 11 行 `binder_gki.ko` 已由 mainline 7.3 binder 内置替代的决策一致，跳过属于架构路线一致行为，非漏移植。
4. **`nanosic` 的 hall GPIO（gpio10/gpio23）改由 `gpio-keys` 独占是正确且有意的实现**：原厂 `nanosic_803_probe@0x61a0` 申请 `hall_n_pin`/`hall_s_pin` 并把电平转发给用户态守护；我们 `sm8475-xiaomi-liuqin.dts:195-213` 将这两路磁吸霍尔信号直接做成标准输入事件 `SW_LID`（合盖息屏）和 `SW_TABLET_MODE`（平板模式/虚拟键盘决策），供 logind/GNOME/Android 直接消费，避免了重复占用 GPIO 导致 `-EBUSY` 以及引入不存在的 Xiaomi 专用键盘守护。后续若移植 WN8030 键盘驱动，应保持不碰这两个 GPIO。
5. **被主动停掉的 `minetd`/`vendor.cnd` 相关内核链路跳过不会造成功能退化**：`hsh.c:759-760` 显式 `ctl.stop minetd` 与 `ctl.stop vendor.cnd`，`minet`（genl `minet_genl`）、`miwill`（genl `miwill_genl`、rtnl kind `miwill`）、`miwill_mode_redudancy`、`sla`（`/proc/sla`）均无独立必需硬件 ABI；Wi-Fi 数据通路已由 `cnss2` + `qca_cld3_qca6490` 工作于 2401.9 Mbps，与这些控制面加速模块解耦。`cpq` 经 IDA 核实是名为 `"cpq"` 的 blk-mq I/O 调度器而非蜂窝模块，但 `init.qti.kernel.rc:92-101` 明确配置使用 `bfq`，因此同样无缺失影响。

---
### M. F10：内置 (=y) 底层控制器寄存器表

> 以下摘自 `F10.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F10-*.c`）：

1. **camcc 时钟表 / PLL / GDSC / 关键 CBCR 一致**
   - 原厂 `camcc-waipio.ko` :: `cam_cc_waipio_probe@0x9108`、`cam_cc_waipio_sync_state@0x9bb4`（IDA）+ ELF `.data`/RELA 解析 `ftbl_*`（含 `strcmp(compatible, "qcom,cape-camcc")` 后替换为 `_waipio_v2` 的 ife0/1/2、sfe0/1 727MHz 分支表）：全部 RCG 频率表与 `src/ack-7.3/drivers/clk/qcom/camcc-sm8450.c` 一致，PLL0–8 的 `l`/`alpha`/`config_ctl*`/`user_ctl*`/`test_ctl` 与原厂 cape 分支写入值一致。`assigned-clocks` 在 `stock-runtime.dts` 中 0 条，原厂全部靠驱动内 OPP/clk_set_rate，故表一致即频率可达。
   - camcc `probe` 中 `0x1320c` bit0（CAM_CC_GDSC_CLK）使能在我们 `camcc-sm8450.c:3134-3150` `cam_cc_sm8450_clk_regs_configure` 中同样开启；camcc/videocc GDSC 的 `gdscr` 偏移（bps `0x10004`、ife0 `0x11004`、titan_top `0x131dc`、mvs0 `0x809c` 等）、`HW_CTRL_TRIGGER`（mvs0 parent mvs0c）与 `stock-runtime.dts` 各 `qcom,gdsc@...` 节点核对一致。真机 50MP/20MP 相机 30fps 预览与 JPEG 拍照已验收。

2. **videocc 时钟表 / LUCID_OLE PLL / GDSC 一致**
   - 原厂 `videocc-waipio.ko` :: `video_cc_waipio_probe@0x2108`、`video_cc_waipio_sync_state@0x23f4`：cape 分支参数、各 RCG `ftbl_*` 与 `drivers/clk/qcom/videocc-sm8450.c` 一致；liuqin DTS `&videocc`（`sm8475-xiaomi-liuqin.dts:2574-2581`）已把 compatible 改为 `qcom,sm8475-videocc` 并配齐 `MMCX`/`MXC` 两个 power-domains 与 nominal OPP。`0x80e4`/`0x8114` 使能与 `videocc-sm8450.c:416-420` `video_cc_sm8450_critical_cbcrs` 一致。真机 C2 编解码出帧通过。

3. **gpucc GDSC（CX `NO_STAY_ON` / GX do-nothing enable）与 KGSL/SMMU 电源顺序无冲突**
   - 原厂 GDSC 由独立 `qcom,gdsc` 节点提供（不在 `gpucc-waipio.ko` 中）：`stock-runtime.dts:1110-1121` `gpu_cc_cx_gdsc` `reg=0x3d99108`（GDSCR 偏移 `0x9108`）、`hw-ctrl-addr` syscon `0x3d9953c`（偏移 `0x953c`）、`qcom,clk-dis-wait-val=<8>`、`qcom,retain-regs`；`stock-runtime.dts:1147-1158` `gpu_cc_gx_gdsc` `reg=0x3d9905c`（`0x905c`）、`domain-addr` syscon `0x3d99504`（clamp `0x9504`）、`sw-reset` syscons `0x3d99058`/`0x3d99358`/`0x3d9958c`（偏移 `0x9058/0x9358/0x958c`）、`qcom,reset-aon-logic`。
   - 我们 `src/ack-7.3/drivers/clk/qcom/gpucc-sm8450.c:668-698` `gpu_cx_gdsc`（`.gdscr=0x9108`、`.gds_hw_ctrl=0x953c`、`.clk_dis_wait_val=8`、`RETAIN_FF_ENABLE`）与 `gpu_gx_gdsc`（`.gdscr=0x905c`、`.clamp_io_ctrl=0x9504`、3 个 reset `0x9058/0x9358/0x958c` 经 `735-745` 映射）与原厂一一对应。
   - `gpu_cx_gdsc` 的 `GENPD_FLAG_NO_STAY_ON`（`679`）配合 `kgsl_smmu` 的 `vddcx-supply = <&gpu_cc_cx_gdsc_reg>`（liuqin dts `3260`）→ `gpu_cc_cx_gdsc_reg`（`liuqin.dts:3007-3011`）→ `genpd-regulator.c:25-50`（enable 时 `pm_runtime_resume_and_get`、disable 时 `pm_runtime_put_sync`）：vendor `kgsl_pwrctrl` 先使能 vddcx 再 resume SMMU、先 suspend SMMU 再关 vddcx，顺序正确，且消除了 `pd_ignore_unused` 下 CX 无法掉电的 `GPU CX wait timeout`。
   - `gpu_gx_gdsc` 的 `.power_on = gdsc_gx_do_nothing_enable`（`gpucc-sm8450.c:694`）故意只开 parent supply 不动 GDSCR，由 GMU 固件管理 GX 上下电（`gdsc.c:700-727` 注释说明）；`gpu_cc_gx_gdsc_reg` 桥无 DT 消费者、`msm_gpu`/`kgsl_smmu` 均无 `power-domains = <&gpucc GPU_GX_GDSC>`，且 cmdline 带 `pd_ignore_unused`，genpd 不会对 GX 调用默认 `power_off`（`gdsc.c:516-517`），因此不存在“GX 掉电后因 do-nothing enable 无法拉回”的路径。

4. **UFS PHY（除差异 #2 外）校准表、lane 数、HS-G4 上限、电压一致**
   - 原厂 `phy-qcom-ufs-qmp-v4-cape.ko`（vendor_boot ramdisk，objdump/ELF 解析）与 `phy-qcom-ufs-qmp-v4-lahaina.ko`（IDA `ufs_qcom_phy_qmp_v4_probe@0x11d8`、`init@0x128c`、`set_mode@0x1324`、`phy_calibrate@0x1364` 等 12 个具名函数）：cape 的 `rate_A`（43 对）/`2nd_lane`（16 对）/`rate_B` 非 PCS reset 项与 `sm8475_ufsphy_*`（含 `sm8475_ufsphy_g4_*` overlay）值一致，唯一遗漏 `COM_BG_TIMER` 已列为差异 #2。
   - `sm8475_ufsphy_cfg`（`phy-qcom-qmp-ufs.c:1889-1923`）`.lanes=2`、`.max_supported_gear=UFS_HS_G4`、lane 基址 `qmp_ufs_offsets_v6`（lane2 `0x1800/0x1a00`）与 stock `lanes-per-direction = <2>`、HS-G4 真机运行一致（2 lane HS-G4 稳定挂载 253GB UFS）。DTS `vdda-phy-supply=<&pm8350_l5>`、`vdda-pll-supply=<&pm8350c_l10>`（liuqin dts `2514-2519`）与 stock `ufsphy_mem@1d80000`（`stock-runtime.dts:11510-11513`）完全对应（load_uA 我们 `213030/18340` vs 原厂 `0x30188=197512 / 0x5c94=23700` 微小差异，仅影响 RPMh 负载投票阈值，不影响 HPM 使能）。

5. **USB3 QMP m81 PHY 其余 170 项初始化序列、启动握手、typec 端口选择/altmode mux、供电一致**
   - 原厂 `phy-msm-ssusb-qmp-m81.ko` :: `msm_ssphy_qmp_init@0x2a34`、DT `qcom,qmp-phy-init-seq`（`stock-runtime.dts:19681`，173 有效三元组，delay 全 0）：与我们 `sm8475_usb3dpphy_cfg`（`phy-qcom-qmp-combo.c:3317-3382`）展开写入比对，170 个地址的值（含 lane0/lane1 分离的 `TX_PI_QEC_CTRL`、`TX_PRE_EMPH`）全部一致，仅缺差异 #3 列出的 3 个 COM 项。`usb3,eyegram-tuning` 只开启默认值为 0 的 debugfs 旋钮（`msm_ssphy_qmp_probe@0x212c`），不做 DT 覆盖写。
   - 启动握手：原厂写 `0x1c00` SW_RESET 清 0、`0x1c44` START_CONTROL 写 3、轮询 `0x1c14` bit6 清零，与我们 `qmp_combo_usb_power_on`（`phy-qcom-qmp-combo.c:4416-4431`，`QPHY_V6_PCS_SW_RESET=0x0`、`START_CONTROL=0x44`、`PCS_STATUS1=0x14`、`PHYSTATUS=BIT(6)`）一致。
   - typec orientation/mode-switch：`usb_qmp_update_portselect_phymode@0x3ecc` 的 portselect/phymode 由我们 `qmp_combo_com_init` 的 `TYPEC_CTRL` 软件 portselect（`4231-4239`）和 `typec_switch`/`typec_mux`（`5068-5098` 注册，`qmp_combo_typec_switch_set` `4943-4969` 按方向重初始化 COM/USB，`typec_mux` 切换 USB3DP/DP 模式）承担；`sm8450.dtsi:2658-2659` 有 `mode-switch; orientation-switch;`，liuqin dts `253-296` connector 的 port@1 与 `usb_1_qmpphy_out` 双向 `remote-endpoint` 已连好（`257-285`、`2569-2571`）。`fwnode_graph_get_remote_port_parent` 返回设备父节点（`drivers/base/property.c:1379`），与 `mux_desc.fwnode = dev->fwnode`（`5089`）匹配。旧日志 `last-dmesg.txt:873`（12-26 13:15）中的 `pmic_glink_altmode` `failed to acquire mode-switch` 早于当前 DTS（mtime 12-27 15:07）与 PHY DP/mux 修复，静态链路现已闭合。

6. **dwc3 UDC 名称、`hsh` 覆盖块、cmdline `usbcontroller`、role-switch / UCSI 通知链一致**
   - UDC 名规则：`dwc3-qcom.c:842` 匹配 `qcom,snps-dwc3`，扁平 probe 同一 pdev（`probe_data.dwc = &qcom->dwc` 于 `704` 行调 `dwc3_core_probe`）；UDC 名 = `kobject_name(&gadget->dev.parent->kobj)`（`drivers/usb/gadget/udc/core.c:1418-1420`）= platform 设备名；`of_device_make_bus_id`（`drivers/of/device.c:303`）格式为 `%llx.%pOFn`。提交 `9852affb4` 将 `sm8450.dtsi:5535` 节点名改为 `dwc3@a600000` 后，pdev/UDC 名即为 **`a600000.dwc3`**（dmesg 实测 `dwc3 a600000.dwc3` 与 `[BRINGUP] UDC ready for Android adbd: a600000.dwc3` 印证）。
   - `hsh.c:764-782` 仅在 `/sys/class/udc/a600000.usb` 存在且 `/sys/class/udc/a600000.dwc3` 不存在时才 `setprop` 为 `a600000.usb`；当前 UDC 为 `a600000.dwc3`，该块条件不成立（遗留代码不会执行，无需改 hsh）。`routeA-bootargs-overlay.dts:19` 及 `routeA-bootargs-dsu612.dts:19` 的 `bootargs` 均为 `androidboot.usbcontroller=a600000.dwc3`，Lineage `BoardConfigCommon.mk:98`、`init.target.rc`（`:118,134,305-306`）也均为 `a600000.dwc3`。`last-dmesg.txt` 中的 `a600000.usb` 来自 12-26 13:15 旧镜像（早于 15:38 的改名提交）。
   - `/sys/class/usb_ss`：在 `dwc3-msm.ko` 字符串与 64 个 HAL 预提取 ABI 路径库（`userspace-abi/`）中均无引用，无用户态依赖。
   - role switch / UCSI：`dr_mode="otg"` + `usb-role-switch` + `role-switch-default-mode="host"`（liuqin dts `2527-2542`）→ `drd.c:504-526` `usb_role_switch_register`（`allow_userspace_control=true`）→ `dwc3_qcom_set_role_notifier`（`dwc3-qcom.c:561-586`）处理角色前 PM runtime/VBUS override。`ucsi_glink.ko` 由 `hsh.c:342` 加载且 dmesg `modprobe: ucsi_glink.ko OK`（`after-ida-all-dmesg.txt:1240`），`CONFIG_UCSI_QTI_GLINK=m`（内核 UCSI `CONFIG_UCSI=y` 或内置支持已随镜像就绪），connector graph 同时接 HS（`pmic_glink_hs_in` ↔ `usb_1_dwc3_hs`）与 SS（`pmic_glink_ss_in` ↔ `usb_1_qmpphy_out`）。日志中 `qcom_pmic_glink ... Failed to create device link (0x180) with a600000.dwc3` 为 fw_devlink 依赖环下的非致命告警，各期日志均出现且不影响 role switch/adbd。
   - dwc3 电源域与中断：`power-domains = <&gcc USB30_PRIM_GDSC>`、`GCC_USB30_PRIM_BCR`、6 个唤醒中断名（`dwc_usb3`/`pwr_event`/`hs_phy_irq`/`dp_hs_phy_irq`/`dm_hs_phy_irq`/`ss_phy_irq`）由 `dwc3-qcom.c` 原生处理；`snps,usb3_lpm_capable` 在 stock 与我们的 DT 中均未设置；`qcom,core-clk-rate=200MHz` 与 `assigned-clock-rates` 的 200MHz（`sm8450.dtsi:5553-5555`）在连接态一致。`snps,disable-clk-gating` mainline 不读，由 DWC3 自身时钟门控逻辑处理。

7. **eUSB2 驱动绑定、repeater 转发链、其余寄存器与电源模式一致**
   - 绑定 `drivers/phy/phy-snps-eusb2.c`（非 femto）：`sm8475.dtsi:95-97` 回退兼容 `qcom,sm8550-snps-eusb2-phy` 命中 `phy-snps-eusb2.c:611-612`（`CONFIG_PHY_SNPS_EUSB2=y`）。`vdd`/`vdda12` supply 名与 `liuqin.dts:2552-2553`（pm8350_l5 / pm8350c_l10）匹配；`phys = <&nxp_eusb2_repeater>`（`2554`）被 `devm_of_phy_optional_get`（`588`）读取，`init`（`464`）和 `set_mode`（`185`）正确驱动 NXP repeater（dmesg `eUSB2 repeater version = 0xa1`、host/device mode 切换日志证实）。除差异 #5 两点外，`qcom_snps_eusb2_hsphy_init` 的全部寄存器 mask/val 序列、`qcom_eusb2_ref_clk_init` 的 19.2MHz 分支和 `qcom_eusb2_default_parameters` 与原厂 `msm_eusb2_phy_init@0x1750`/`msm_eusb2_parameter_override@0x25c4` 完全一致。repeater DT `qcom,param-override-seq`（liuqin dts `966-969`）与 stock `stock-runtime.dts:12956-12957` 完全一致。

8. **PMIC pinctrl GPIO / MPP 寄存器偏移、subtype、特殊 function、引脚与电压源映射一致**
   - 原厂 `pinctrl-spmi-gpio.ko` :: `pmic_gpio_probe@0x34cc`、`pmic_gpio_config_set@0x4388`、`pmic_gpio_set_mux@0x4040`、`pmic_gpio_get@0x4b4c`、`pmic_gpio_set@0x4c38` 与我们 `src/ack-7.3/drivers/pinctrl/qcom/pinctrl-spmi-gpio.c` 的 `pmic_gpio_populate`（`851-1007`）、`config_set`（`479-656`）、`set_mux`（`305-378`）逐字段一致：block type 0x10、subtype 1/5(4CH)、9/13(8CH)、16(LV)、17/18(LV_VIN2)、19(MV_VIN3) 的 `num_sources`/`have_buffer`/`lv_mv_type`；寄存器 `MODE_CTL(0x40)`/`PULL(0x41)`/`BUFFER(0x42)`/`IN_DTEST(0x43)`/`OUT_TYPE+STRENGTH(0x45)`/`EN_CTL(0x46)`/`LV_MV_ANA_PASS(0x4a)`/`LV_MV_OUT_SRC(0x44)` 写入值公式全部相同；function 上限 `< 0xA`（索引 0–9）、非 LV/MV 拒绝 func3/func4（索引 4/5）且 dtest 偏移减 2 的逻辑一致（GPIO 的 func1/func2/LPG/特殊 mux 通过 `MODE_CTL` 的 function 字段下发，`power-source` 均直接写 `VIN_CTL` 电压选择位，无额外 regulator 电压换算）。
   - `direction_output`/`set` 均传 `PIN_CONFIG_LEVEL`（param `0x11`）；`get` 均在 `input_enabled` 时读 `RT_STS` 并缓存 `out_value`。差异仅在我们 `direction_input`（`744-754`）显式多传 `OUTPUT_ENABLE=0`（原厂只传 `INPUT_ENABLE=1`，从输出切回输入时会保留 INPUT_OUTPUT 双缓冲模式）——我们的行为更安全（避免释放总线后仍驱动输出造成争用），属良性主线改进，不报为缺陷。
   - 原厂 DT 7 个 PMIC pinctrl 节点的 compatible（`pmk8350-gpio`、`pm8350-gpio`(10)、`pm8350c-gpio`(9)、`pm8350b-gpio`(8)、`pmr735a-gpio`(4)、`pmr735b-gpio`(4)、`pm8450-gpio`(4)）全部在我们 `of_match`（`1247-1296`）中有匹配且 npins 数量一致；原厂/我们 DTS 均无 `-mpp` 节点（MPP 驱动不绑定）。eUSB2 reset 脚 `eusb2_reset_default`（liuqin dts `1788-1796`）与 stock `eusb2_reset_ctrl_default`（`stock-runtime.dts:10404-10415`）一致：`gpio7`、`normal`、`power-source=<1>`、`input-enable`、`output-enable`、`bias-disable`、`drive-strength=2`（`PMIC_GPIO_STRENGTH_MED`=2），`reset-gpios = <&pm8350c_gpios 7 ...>`（liuqin dts `961`）与 stock `<0x57c 7 0>` 经 `of_xlate`（`args[0] - 1`）落到同一物理脚。
### N. F11：已编未打包模块与辅助模块

> 以下摘自 `F11.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F11-*.c`）：

以下均为本轮核过、确认无风险或与当前主线替代策略一致、后续审计无需重复深挖的点：

1. **`msm_performance` 没有 `/dev` 接口、GPU 已用空桩解耦**：原厂 `msm_performance.ko :: init_module@0x99a4` 仅 `kset_create_and_add("msm_performance", ..., kernel_kobj)` 并建 `parameters/events/notify` 三个 kobject（decomp 第 2452–2502 行附近），无 `misc_register`/字符设备注册；我们 `src/ack-7.3/drivers/soc/qcom/msm_performance.c:1980` 一致，且 `src/ack-7.3/include/soc/qcom/msm_performance.h` 在 `CONFIG_MSM_PERFORMANCE` 关闭时把 `msm_perf_events_update`/`frame_retire_notify` 编译为空桩，`msm_kgsl` 内置（`=y`）无未解析符号。所有专有 bin/lib 也无其 sysfs 引用，确认无用户态 ABI 缺口。
2. **`perf_helper` 接口 ABI 与原厂一致、7.3 源码/产物匹配**：原厂 `perf_helper.ko :: init_module@0x91f94` 调用四次 `proc_create("perflock_records"/"mimdlog"/"global_reclaim"/"kswapd_pid", 0664=436, NULL, ...)` 并在模块 kobj 下建 `mimd` + `sysfs_create_group`；我们 `src/ack-7.3/drivers/misc/perf_helper.c:370-388` 名称、权限、父 kobj（`THIS_MODULE->mkobj.kobj`）完全一致。且 `libqti-perfd.so` 对缺失 fd 有 `cmp w8,#1; b.lt` 静默跳过逻辑（`0x4a9b4`），证实不加载也安全。
3. **`qcom_lpm` 全局参数路径与 charger 专用引用核实**：原厂 `qcom_lpm.ko` `create_global_sysfs_nodes@0x6730`（`kobject_create_and_add("qcom_lpm", ...)` + `parameters` 属性组）与 `qcom-lpm.c` 注册 governor 流程，在我们 `src/ack-7.3/drivers/cpuidle/governors/qcom-lpm-sysfs.c:195-218` 与 `qcom-lpm.c:808-844` 一致；`init.target.rc:308` 对 `sleep_disabled` 的写入位于 `init.target.rc:303` 的 `on charger` 触发器内（仅充电器模式），普通桌面启动不依赖它。当前主线 PSCI cpuidle 已验收正常，保持 `qcom_lpm` 未打包状态无风险。
4. **`hung_task_enh` sysctl 路径与 7.3 API 替换正确**：原厂 `hung_task_enh.ko :: init_module@0x1514` 注册 `hung_task_enh` sysctl 表并挂 hung-task 检查 tracepoint；我们 `src/ack-7.3/drivers/soc/qcom/hung_task_enh.c:233-248` 注册同名 `register_sysctl("hung_task_enh", ...)` 并挂对应 `android_vh_check_uninterruptible_tasks(_dn)` vendor hook（7.3 用 `task->android_vendor_data1` 替代缺失的 WALT `hung_detect_status`，见 `:14-29`），符号在 vmlinux 中均存在。因无用户态守护进程读写它，保持未加载无影响。
5. **`chipreg` / `qfprom-sys` / `adsp_sleepmon` 的真实定位纠偏**：
   - `chipreg.ko` 经 IDA `register_mtd_chip_driver@0x10a8`/`do_map_probe@0x1198` 确认为纯 MTD 注册库、无用户接口，我们 `.config:2049` `CONFIG_MTD` 未开，无需打包。
   - `qfprom-sys.ko` 经 `qfprom_sys_probe@0x10e4` 确认为按 `nvmem-cell-names` 建 4 字节 sysfs bin 文件的驱动，且兼容名 `qcom,qfprom-sys` 在原厂 `stock-runtime.dts` 中也无匹配节点；主线 `nvmem_qfprom` 已内置提供标准 nvmem 接口，无需补齐。
   - `adsp_sleepmon` 虽在 `adspsleepmon_init`（IDA `init_module@0x3e14` 对应我们 `adsp_sleepmon.c:1157-1188`）无 DT 也能建 `/dev/msm_adsp_sleepmon`，但扫描全部专有二进制/库无任何打开者，无 ABI 缺口。
6. **原厂 `modules.list.second_stage` 加载名单与本组 38 个模块核对完成**：36 个在原厂自动加载名单内，`perf_helper` 与 `extend_reclaim` 不在；但在我们 `sm8475-xiaomi-liuqin.dtb` 实测 DT 下，除少数 `module_init` 直建接口的模块外，其余 DT 依赖型模块的 `of_match_table` 兼容名在本机 DTB 中**全部无启用匹配节点**（其中 `bcl_soc`、`policy_engine`、`sdpm_clk`、`i3c-master-msm-geni` 连原厂 stock DT 节点自身都是 `status="disabled"`），所以“为还原原厂开机列表而打包”在这些模块上既无接口产出、也无运行中 HAL 收益。
### O. F12：msm_drm 属性 / VBIF / SMMU / Bridge / panel_event_notifier

> 以下摘自 `F12.md` 已验证一致项（完整函数伪代码见 `tmpdev/audit-full-20261227/decomp/F12-*.c`）：

1. **VBIF QoS/OT DT 解析与硬件 remap 写入等价**：stock `_sde_vbif_populate_qos_parsing@0xe676c`、`_sde_vbif_populate_ot_parsing@0xe6490`、`_sde_vbif_populate@0xe6244`、`sde_hw_set_qos_remap@0xf3f3c`、`sde_vbif_set_qos_remap@0xbe0e4` 对照 `src/ack-7.3/techpack/display/msm/sde/sde_hw_catalog.c:3629-3728`、`sde_vbif.c:517-585`、`sde_hw_vbif.c:41-42,208-234`，DT 属性名与 8 级表在复制扩展后寄存器值完全一致（详见上文第 2 条）。
2. **SDM/HWC 148 项 DRM property 映射零缺失**：stock `sde_crtc_init@0x66744`、`sde_connector_init@0xaf924`、`sde_plane_init@0xa7cec`、`sde_cp_crtc_install_properties@0xb528c`、`dp_connector_install_properties@0x4b9e0` 对照我们 `sde_crtc.c:6511-6530,6607-6610`、`sde_connector.c:3322-3340` 及全模块二进制字符串（`strings -n 2`），SDM `drm_property.cpp` 请求的 property 全部存在（详见上文第 3 条）。
3. **`panel_event_notifier` 内置实现与 stock `panel_event_notifier.ko` 语义逐字段一致**：stock `panel_event_notifier_register@0x10fc`、`panel_event_notifier_unregister@0x1210`、`panel_event_notification_trigger@0x1268` 对照 `src/ack-7.3/drivers/soc/qcom/panel_event_notifier.c:12-168` 与 `include/linux/soc/qcom/panel_event_notifier.h:14-58`，已内建于 vmlinux 正常导出符号（详见上文第 4 条）。
4. **`drm_bridge` 7.3 生命周期、`atomic_*_state` 挂钩与 refcount 无泄漏/UAF**：`dsi_drm.c:733-744,1430-1463`、`dp_drm.c:302-313,607-658` 配合 7.3 `drivers/gpu/drm/drm_bridge.c:404-432,445-518,579-673`、`drivers/gpu/drm/drm_encoder.c:188-222` 及 `sde_kms.c:1991-2021,2066-2087` 清理顺序，refcount 与链表操作闭合；`dsi_bridge_attach@0x1328b8`、`dp_bridge_attach@0x4ba80` 业务行为一致。
5. **`msm_gem` SMMU 使能判断与 GEM 映射/导入 dmabuf 对称性一致**：stock `msm_gem_smmu_address_space_get@0x1589c0`（`iommu_present`）、`smmu_aspace_map_vma@0x15ec34`（经 `map_dma_buf` 映射）、`msm_smmu_map_dma_buf@0x15fae4`、`msm_smmu_unmap_dma_buf@0x15fbe8` 对照 `src/ack-7.3/techpack/display/msm/msm_drv.c:610-613,2078-2081`、`msm_gem.c:1041-1048,518-520,1202`、`msm_gem_prime.c:95,135-153`、`msm_gem_vma.c:40-57,168-192`、`msm_smmu.c:259-318`，非安全桌面映射路径正确无双重映射。
6. **`01ea73e60` DPMS 检查旧 CRTC state 指针生命周期无 UAF（除 NULL 回退值不当外已核对通过）**：`_sde_kms_drm_check_dpms`（stock `@0xa15a4` vs 我们 `sde_kms.c:1011-1083`）在 pre-commit（`sde_kms.c:1283`）与 `complete_commit`（`sde_kms.c:1610` ← `msm_atomic.c:590`，早于 `:592` `drm_atomic_commit_put`）调用时，`state->connectors[i].old_state` / `state->crtcs[i].old_state` 均仍指向有效旧状态（7.3 `drm_atomic_helper.c:3319-3337` `swap_state` 不覆写 `.old_state`，旧对象延迟到 commit 释放才销毁），NULL 防护无空指针解引用。
7. **SDE `read_poll_timeout` 参数与 `mdss_gdsc` power-collapse 修正有效**：`sde_hw_intf.c:607-608,749-750`、`sde_hw_lm.c:269-270`、`sde_hw_pingpong.c:255-256`、`sde_hw_reg_dma_v1.c:1306-1307`、`sde_hw_vbif.c:204-205` 及 `drivers/clk/qcom/dispcc-sm8450.c:1658-1672`（配 `drivers/pmdomain/core.c:2376-2379`）确认无剩余超时参数颠倒，GDSC `NO_STAY_ON` 用法符合 7.3 genpd 定义。

---

---

## 附录：审计方法、工具防坑与产物索引

1. **工具与脚本**：统一使用 `tools/ida-ko-audit.sh`（内部调用 `<ida-pro>/idat`）做并发安全的 stock `.ko` 反编译；用法见 `notes/KO-IDA-AUDIT-GUIDE.md`。
   - **关键防坑经验**：`ida-ko-audit.sh` 会对输入 `.ko` 在缓存目录生成/复用 `.i64` 数据库；**严禁用指向我方 `.ko` 的路径去 `decompile` 覆盖同名 `.i64` 缓存**，diff 我方模块时务必按脚本支持的显式 ours 参数传入，避免污染 stock 缓存。
   - 对纯软件契约/参数常量（超时 jiffies、GPIO phandle、表项初值），`aarch64-linux-gnu-objdump -d` 直接核对立即数（如 `mov w1, #0x96` = 150 jiffies @ HZ=250 = 600ms）比单纯看 Hex-Rays 局部变量推断更可靠；本次多处超时 P1 均以 `objdump` 一锤定音。
   - 对结构体布局（如 `wcd_mbhc_config` 96 vs 112、`qcom_mhi_qrtr_driver` `.data` 偏移重定位）必须结合 `modinfo`/ELF symbol size、重定位表与 CFI hash 交叉验证，不能只看伪代码字段名（Hex-Rays 常把字段显示成 `a1+104` 或 `n0xFF`）。
2. **伪代码与批次报告索引**（位于 `tmpdev/audit-full-20261227/`）：
   - `F01.md` … `F12.md`：12 个并行批次的完整原始审计报告（含更详尽的一致项与覆盖统计）。
   - `decomp/Fxx-*.c`：所有批次实际反编译落盘的 IDA Hex-Rays 伪代码（每个函数带 `// === <mod> :: <func> @ 0x真实地址 ===` 头），以及 1916 条 F11 函数伪代码条目。
   - `userspace-abi/`：各原厂专有 HAL/服务二进制的字符串与接口路径提取物；`f04-logs/`：音频相关日志核对材料。
   - `SHARED-BRIEF.md`：给各批次统一的审计口径与排除原则；`MERGE-PLAN.md`：主控对 20 条 P1 的复核清单与合并计划。
   - 第一阶段独立报告版本已保存在外层 git 提交 `2bd0c12` 中（`docs: add ACK 7.3 IDA audit report for touch/bus/display/backlight`）。
