# pad6pro-kernel — 当前状态总表（2026-12-29）

> **历史详细日志与已完成 WIP 已归档至 `notes/archive/`。**
> **全景复盘与 310 模块矩阵**：[`notes/RETROSPECTIVE-ACK73-FULL-REPORT.md`](RETROSPECTIVE-ACK73-FULL-REPORT.md) · [`notes/STOCK-310-KO-MATRIX.md`](STOCK-310-KO-MATRIX.md) · [`notes/DEEPSEEK-IDA-AUDIT-REPORT.md`](DEEPSEEK-IDA-AUDIT-REPORT.md)。
> 动手前请先读 `AGENTS.md`（含红线 #16 原厂 `.ko` IDA 优先铁律）+ 本文件，并在 `src/ack-7.3` 跑 `git status -s`。
> **侧边指纹 FPC1552 已全通（2026-12-28 ✅）**：见 [`notes/FP-DSU-BRINGUP-NOTES.md`](FP-DSU-BRINGUP-NOTES.md)。
> **Mainline 语义 Gap 专项审计收口完成（2026-12-29 ✅）**：报告在 [`notes/MAINLINE-GAP-AUDIT-REPORT.md`](MAINLINE-GAP-AUDIT-REPORT.md)（78 条经逐条复核），已按安全与运行时攻击面筛选出 **全部 3/3 P1 + 20 核心安全/运行时 P2（含 `MLG-78` 回收 388.5 MiB 物理内存）** 并分 3 笔原子提交合入 `src/ack-7.3`（`68eac4de8`、`e029caf04`、`1ac973645`），真机全绿验收通过；其余 ~55 条纯 `rmmod`/`unbind`/极端 OOM 项确认无普通 App 攻击面、安全归档不修。

> **🏆 2026-12-29 23:40 最新里程碑 — ACK 7.3.6 (`786382091`, `dsu-v18`) 全芯片级 `CXSD` + `AOSD` (XO 晶振断电 117.5s / 99.6%) + `DDR LPM` + `200..3196 MHz` DVFS + 双面 USB 3.0 5000M (`219.2 MB/s`) + 防闪屏 `60↔120 Hz` 全面收官！**
> - **SoC 级深睡 `CXSD / AOSD / DDR LPM` 全通（实机 20s 拔线息屏验收 ✅）**：
>   - `src/device` (`72b1335`) 将 `abl-symbols.py` 的 `liuqin-abl-overlay-sink` 包装进无 `compatible` 容器 `/abl-overlay-sink`，消除伪 `platform_device` 与 `devices_deferred`，首次打通 `rpmhpd` (`17a00000.rsc:power-controller`) `state_synced = 1`；
>   - `notes/routeA-ack7.3.config` 开启 **`CONFIG_QCOM_ICC_BWMON=y`**，激活 `190b6400.pmu` (CPU) + `19091000.pmu` (LLCC) 硬件带宽监控，全部 11 个 Interconnect 节点 `state_synced = 1`，释放 `INT_MAX` (`2147483647`) 代理投票；
>   - `dispcc-sm8450.c` / `gcc-sm8450.c` (`786382091`) 标 `disp_cc_sleep_clk` `CLK_IS_CRITICAL`、标 bootloader splash 显示时钟 `CLK_IGNORE_UNUSED`，彻底拆除 `pd_ignore_unused` 与 `clk_ignore_unused`（`mdss_gdsc stuck = 0`、`devices_deferred` 空）；
>   - 配合 `mem_sleep_default=s2idle`，真机实测：**`CXSD = 8 次 / 117.50s`**、**`AOSD (XO 断电) = 551 次 / 117.08s` (99.6%)**、**`DDR LPM = 9 次 / 117.50s`**、**DDR 全 8 档降频 (`200 / 547 / 768 / 1555 / 1708 / 2092 / 2736 / 3196 MHz`)**！
> - **双面 USB 3.0 5000M SuperSpeed 全通（`fa5618f` + `786382091` ✅）**：
>   - `dwc3` Device 软复位后重设 `DWC3_LLUCTL_FORCE_GEN1`、`qmp-combo` 仅在已知方向时写 `SW_PORTSELECT_MUX`、`pmic-glink` 接 `orientation-gpios = <&tlmm 91>`，且 `ucsi_glink` probe 期（`t=1.09s`）即刻读取 `gpio91` 预置 QMP PHY 方向；实测正面 **`203.3 MB/s`**、反面 **`219.2 MB/s`**，冷启动反面一次锁上 `Bus 002 5000M`；
> - **`dsu-v18` + `boot-los24-native.img` 全对齐封包验证 ✅**：
>   - 46 `vendor_dlkm` + 14 `wlan_modules` `.ko` 全部重编并校验干净非 dirty `7.3.6-g786382091`；两个 `display_id_*.xml` 固化 `60 ↔ 120 Hz` + 低亮 `120 Hz` 阻断区 + 省电 `60 Hz`；`product.img` 内置免授权开箱即用 ADB；实机 32s 一次冷启全绿（48-bit VA `ffffdf792000`、纯 `Enforcing`、`MemTotal 7,523,948 kB`、`Bus 002 5000M`）。

> **🏆 2026-12-29 09:55 阶段里程碑 — ACK 7.3.6 (`1ac973645`, 48-bit VA + `NF_TABLES`) 真机一次点亮全绿（`dsu-v17`）！已打 tag `hyperos3-last-39bit` 封存 HyperOS 3 兼容基线 ✅！**
> - **48-bit VA（256 TB 用户态虚拟地址空间）+ `NF_TABLES` 解放（`dsu-v17` 真机全绿 ✅）**：
>   - 已在 `src/ack-7.3`（`1ac973645`）与外层仓双打 annotated tag **`hyperos3-last-39bit`**，归档 39-bit 配置至 `notes/routeA-ack7.3-hyperos3-39bit.config`（HyperOS 3 兼容到此 tag 为止）；
>   - 主线切换 `CONFIG_ARM64_VA_BITS=48`（`PGTABLE_LEVELS=4`、`ARCH_MMAP_RND_BITS_MAX=33`）并开启 `CONFIG_NF_TABLES=y`（`INET`/`NETDEV`/`CT`/`NAT`/`MASQ`/`REJECT`/`COMPAT`，与 `NETFILTER_XTABLES_LEGACY=y` 并存）；
>   - 现场排掉 `techpack/wlan/qca-wifi-host-cmn` 残留 39-bit `PAGE_OFFSET` (`0x8000000000`) `.o` 致 `qdf_nbuf` `virt_to_page()` 越界 `arm_lpae_map_pages` 的隐藏大坑，全量清空 `src/ack-7.3/techpack/` 重编后反汇编验证 `1ULL << 48`（`#0x1000000000000`）；
>   - 真机实测（`7.3.6-g1ac973645 #75`）：`/proc/self/maps` 栈址 **`ffffd24ab000`**（真 48-bit 用户态 VA）、**0 条 `RefBase` 报错**、0.000s 纯 `SELinux Enforcing` 零 `hsh`、全部 **58 `.ko`** 原生加载、`MemTotal 7,523,976 kB`、`set_idle_timer_ms=0` 零闪屏、侧边指纹 `HAL deaths: 0`、Wi-Fi 6 开启扫出 **25 AP**，长驻稳定 0 崩溃！
> - **Mainline-Gap 专项收口（3 笔独立提交，0 新增编译警告）**：
>   - `68eac4de8`（Batch 1，3 P1 + 7 运行时 P2）：显示 LTM 回滚 `[j]` (`MLG-36`)、`msm_gem` `import_attach`/aspace (`MLG-02/40`)；相机 `cam_iommu_map_sg` `ssize_t` (`MLG-37`) + `reserve_buf_region` (`MLG-44`) + SMMU 硬中断 `spinlock`+`schedule_work` (`MLG-75`) + SFE tasklet `GFP_ATOMIC` (`MLG-76`) + `cam_mem_mgr` 回滚 (`MLG-41/42`)；EVA `of_node_put(mem_node)` (`MLG-46`)。
>   - `e029caf04`（Batch 2，12 条安全 & 底座运行时 P2）：`smcinvoke` 栈数组越界/跨线程栈 UAF/fd 泄漏 (`MLG-55/56/59`)；`adsprpc` `hyp_assign` 错误码与 `KEEP_MAP` 回滚 (`MLG-57/58`)；`kgsl_open` `pm_runtime_put_noidle` (`MLG-49`)；`pci-msm` `clk_init` (`MLG-53`)；`gpi` `resume/pause` 回滚 (`MLG-60/61`)；音频 `wcd-mbhc` 400ms SSR 与 `swr`/`lpass-cdc` `pm_runtime_put` (`MLG-23/50/51`)。
>   - `1ac973645`（Batch 3，`MLG-78`）：禁用无消费者 `mpss_mem` (306 MiB) + `oem_vm_mem` (80 MiB)、删重复 `rmtfs_mem` (2.5 MiB)，保留 `trust_ui_vm_mem` → **`MemTotal` 从 `7,127,380 kB` 升至 `7,524,432 kB`（+387.7 MiB），4.16 GB 物理内存读写压测 0 XPU/SError ✅**。

---

## 1. 当前基线

| 项目 | 当前值 |
| --- | --- |
| **ACK 7.3 分支 & HEAD（主线 ✅）** | `src/ack-7.3` 分支 `liuqin-7.3-rebase`，HEAD = `786382091`（tag **`hyperos3-last-39bit`** 封存 HyperOS 3 39-bit 兼容；现主线为 **48-bit VA + `NF_TABLES` + `QCOM_ICC_BWMON=y` + 零 `clk/pd_ignore_unused`** 专供 LineageOS 24：`7.3.6-g786382091 #83` **纯 `SELinux Enforcing` + 零 `hsh` + `CXSD/AOSD` 117.5s (99.6%) + DDR 200..3196 MHz + 双面 USB 3.0 5000M (219 MB/s) + 防闪屏 `60↔120 Hz` 全绿** ✅） |
| 最新镜像产物 | `tmpdev/ack7.3/boot-los24-native.img`（48-bit 纯 Enforcing 零 `hsh` 零 `ignore_unused`，24 MB）、`$LINEAGE24_ROOT/out/dsu-v18/lineage24-liuqin-dsu.zip`（kernel `7.3.6-g786382091 #83`，全 58 `.ko` 对齐 + `display_id_*.xml` 60↔120 Hz + 开箱 ADB） |
| 黄金 `.config` | `notes/routeA-ack7.3.config`（**48-bit VA + `NF_TABLES=y`**，专供 LineageOS 24）；HyperOS 3 末代 39-bit 配置归档于 `notes/routeA-ack7.3-hyperos3-39bit.config`（tag `hyperos3-last-39bit`） |
| ACK 6.12 分支 & HEAD（长期参考基线 ✅） | `src/ack-6.12` 分支 `liuqin-6.12`，HEAD = `5dc13d14a`（已完结，工作区干净；镜像 `tmpdev/boot-desktop.img`） |
| 架构路线 | **Route A（锁定，禁止推翻）**：底层基础设施走 mainline `sm8475-xiaomi-liuqin.dts` + mainline 驱动，上层私有 ABI 走按子系统精选移植的 58 个 `.ko` + 7 个内置 vendor 驱动 |
| 目标设备串号 | `<DEVICE_SERIAL>`（所有 `adb`/`fastboot` 命令均需加 `-s <DEVICE_SERIAL>`） |
| 调试通道 | 原生 `adbd` + `hsh` root shell（`adb -s <DEVICE_SERIAL> forward tcp:2340 tcp:2340`） |

### 最近关键提交（`src/ack-7.3` `liuqin-7.3-rebase`）
- `786382091` — `port(clk,usb3)`: `disp_cc_sleep_clk` 标 `CLK_IS_CRITICAL`、`dispcc`/`gcc_disp_*` 标 `CLK_IGNORE_UNUSED` 拆除 `clk_ignore_unused`（配 `src/device` `72b1335` `/abl-overlay-sink` 与 `CONFIG_QCOM_ICC_BWMON=y`，实测 **`CXSD` 117.50s / `AOSD` 117.08s (99.6%) / `DDR LPM` 117.50s / DDR 200..3196 MHz**）；`ucsi_glink` probe 期预置 `gpio91` 方向修复反面冷启 USB 3.0 一次锁 5000M。
- `fa5618f` — `port(usb3,disp)`: 双面 USB 3.0 5000M SuperSpeed 全通（`dwc3/core.c` Device 模式软复位后补写 `DWC3_LLUCTL_FORCE_GEN1`、`phy-qcom-qmp-combo.c` 仅在已知方向时写 `SW_PORTSELECT_MUX`、`pmic-glink` 接 `orientation-gpios = <&tlmm 91>`，正反双面实测 **`203.3 MB/s` / `219.2 MB/s`**）；`disp_cc_mdss_core_gdsc` 补 `vin-supply = <&mmcx_gdsc_reg>` 成功移除 `pd_ignore_unused`（实测 `qcom_stats/apss` 飙升至 **996 次 / 75.2s**）。
- `6cfebe94e` — `port(usb3)`: 对齐原厂 `phy-qcom-qmp-combo.c` 3 个 SM8475 USB3 COM 寄存器（`SYS_CLK_CTRL=0x02`/`SW_RESET=0x20`/`CORE_CLK_EN=0x04`，`P2-47`）及 `&usb_1_dwc3` `maximum-speed = "super-speed"` + `tx-fifo-resize`（`P2-48`）；另核实 `P2-45`（GPU cape PLL）经 `sm8475.dtsi:242` 早已生效无需改动。
- `1ac973645` — `port(dts)`: `MLG-78` 禁用无消费者 `mpss_mem` (306M) + `oem_vm_mem` (80M)、删重复 `rmtfs_mem` (2.5M)，保留 `trust_ui_vm_mem`；实机 `MemTotal` 升至 `7,524,432 kB`（+387.7 MiB）并通过 4.16 GB 读写压测。
- `e029caf04` — **Mainline-Gap Batch 2**：`smcinvoke` 栈数组越界/跨线程栈 UAF/fd 泄漏 (`MLG-55/56/59`)、`adsprpc` `hyp_assign`/`KEEP_MAP` (`MLG-57/58`)、`kgsl_open` `pm_runtime_put_noidle` (`MLG-49`)、`pci-msm` `clk_init` (`MLG-53`)、`gpi` `resume/pause` 回滚 (`MLG-60/61`)、音频 `wcd-mbhc`/`swr`/`lpass-cdc` (`MLG-23/50/51`)。
- `68eac4de8` — **Mainline-Gap Batch 1（3/3 P1 + 7 运行时 P2）**：显示 LTM 回滚 `[j]` (`MLG-36`) & `msm_gem` (`MLG-02/40`)、相机 `cam_iommu_map_sg` `ssize_t` (`MLG-37`) + `reserve_buf_region` (`MLG-44`) + SMMU 硬中断 `spinlock`+`schedule_work` (`MLG-75`) + SFE `GFP_ATOMIC` (`MLG-76`) + `cam_mem_mgr` (`MLG-41/42`)、EVA `of_node_put(mem_node)` (`MLG-46`)。
- `54e88c926` — `port: liuqin`: 点亮 FPC1552 侧边指纹（`pm8350c_l9` 对齐 8 mV 步进 `3296000..3304000 µV`、禁用 HLOS `&spi10`、新增 `/soc/fingerprint_fpc` + `xiaomi_fingerprint` + `fingerprint-screen` + TLMM GPIO40/41 pinctrl；`fpc1020_tee.c` 修复 mainline `regulator_is_enabled()` 返 `-EINVAL` 跳过供电、`IS_ERR_OR_NULL` 防护与悬空 `schedule_work`），并顺手修复 `sde_io_util.c` / `sde_rotator_io_util.c` / `btpower.c` 3 处同款 `regulator_is_enabled()` 语义 Gap。
- `429963df8` — `port(usb/dwc3-qcom)`: 外设活跃态（`gadget->state == USB_STATE_CONFIGURED`）在 `dwc3_qcom_pm_suspend()` 返回 `-EBUSY` 阻止系统深睡强断 USB，拔线/总线挂起仍正常进 `deep` 深睡（真机实测息屏 15s 不断 ADB）；配合 `cfg80211.ko` 前置 `vendor_dlkm/modules.load` 使原生零 `hsh` Wi-Fi 6 一键开启并扫描 27 AP。
- `59114128b` — **P2 Batch C (`P2-33`, `P2-36`, `P2-38`, `P2-42`, `P2-43`, `P2-44`)**：音频 `waipio` 耳机按键对齐原厂 `{226, 257, 258}`、`cs35l41` 修 errata 失败泄漏 `ramp_wq`、`lpass-cdc-{tx,va}-macro` 回退解析原厂 `*-dmic-sample-rate`（TX DIV_4 / VA DIV_16）；`qti_battery_charger` 补 XM `0x50` `power_supply_changed` + `50ms` wakeup、放电+连接器 `>=60.1°C` 防烫归零、`request_vdm_cmd_store` 栈清零与 `%63s`/`sscanf` 校验。
- `901d6e60c` — **P2 Batch B (`P2-31`, `P2-32`)**：`cam_icp_hw_mgr` 栈 `buf_data = { 0 }` 清零并去多余 `dump_clk`；`msm-eva` 删 `rc != 0` 与 `EUNSUPPORTED` 两处多余 `cvp_hyp_assign_from_dsp()`。
- `9f8e6eb48` — **P2 Batch A (`P2-21`, `P2-23`, `P2-27`, `P2-28`)**：`ktz8866` 独立保存 `mi_clone_brightness` 并补 `sysfs_notify`；`sde_kms` `old_crtc_state == NULL` 复用未变 `crtc->state`；`qcom_secure_system_heap` 修未初始化栈 `non_secure_table` / 漏释放 / 回滚失败 `-EADDRNOTAVAIL`；`qcom_dma_heap` 注册 `qcom,cp_pixel` & `qcom,cp_non_pixel` 别名。
- `0065ac91a` — **Batch 7 (`P1-17`, `P1-01`)**：内置 `mi_thermal_interface.c`（`/sys/class/thermal/thermal_message` 24 属性 + `power_save` 2 属性 + `freq_qos` `cpu_limits` + `panel_event_notifier` + `usb_online`）与 `xiaomi_touch.c`（`/dev/xiaomi-touch` 双兼容 HyperOS 3 + LineageOS 24 ioctl ABI、`/sys/class/touch/touch_dev/*`、`/proc/last_touch_events` 并对接 `nt36523`）。
- `e74ba0531` + `7d71d075d` — **Batch 6 (`P1-15`)**：开启内置 `CONFIG_QCOM_SMCINVOKE=y` 导出 `/dev/smcinvoke`（`0660 system drmrpc`），补齐 `mem_buf_dma_buf_copy_vmperm()`，修复 `qcom_scm_invoke_callback_response` 2 参数 `arginfo` + `out_paddr` 与柔性数组 `[]` UBSAN；实机 `ssgtzd: served new env` 正常响应。
- `afc8ffc8f` — **Batch 5 (`P1-05`, `P1-13`, `P1-14`, `P1-18`)**：`dsi_panel_set_backlight` LP1/LP2 `is_backlight_set_skip`；`wcd-mbhc-v2` USB-C 模拟耳机 GPIO12 物理开关与拔出路径解除 `WCD_USBSS` 宏锁；`adsprpc` SSR 同 `cid` 入队 `FASTRPC_DSP_SSR`；清理误置 `&mdss_dp0 status="okay"`。
- `97e27a77e` — **Batch 4 (`P1-16`, `P1-19`, `P1-20`)**：禁内置 `CONFIG_BATTERY_QCOM_BATTMGR`（`BATTMGR_SPAM=0` 且 `USB powered: true` 恢复）；删 `qrtr-mhi` 多余 `.pm`；修复 `pci-msm` `ep_connected`/SSR 锁与通知顺序三处竞态。
- `a349c7250` — **Batch 3 (`P1-09`, `P1-10`, `P1-11`, `P1-12`)**：恢复原厂相机 CRM 看门狗 `5000ms`、IFE `config_done` `600ms`、CSIDv2 复位 `600ms`；修复 `synx` `SYNX_CAMERA_ID_TBL` 引用计数回归。
- `c7edc1bf9` — **Batch 2 (`P1-06`, `P1-07`, `P1-08`)**：`qcom,display` 移入 `&qcom_dma_heaps` 导出 `/dev/dma_heap/qcom,display` 并回收 164 MiB CMA；SMMU 安全页表白名单补齐 `qcom,smmu_sde_sec` & `fastrpc_compute_cb9`；收紧 `mem_buf_stub` `STATIC_VM` ACL 权限防 XPU。
- `d7c5fdb0c` + `92c16b047` + `19a6975c3` + `3f27204c4` + `c25c4ebbe` — **Batch 1 (`P1-02`, `P1-03`, `P1-04`, `P2-04`) & SPI/GPI 偶发卡顿根治**：`gpi.c` `readl`/`writel` + 门铃前 `wmb()` + 先 `list_del`/`kfree` 再回调 + 硬中断直排 IEOB + `dma-coherent`；`spi-geni-qcom.c` 双回调等待、`qcom,rt`、`runtime_suspend`/`resume` `dmaengine_pause`/`resume`、`250ms` autosuspend；`nt36xxx.c` WDT 恢复、`109B` 帧逐指压感、checksum/`0x77` 过滤、`SCHED_FIFO(99)` + `5000ms` wakeup（2,117 次触摸 **`SPI_TO=0` / `GPI_ERR=0`**）。
- `4a0a367ef` — `socinfo` 导出 `/sys/devices/soc0/{subset_parts,sku}`，修复 LineageOS 24.0 SDM 显示 HAL 回退假空屏。
- `26b7833de` — 修复 Linux 7.3 WLAN NAPI 卸载 WARN、`wifi_pos` UBSAN 及 `pci-msm` 早退 `spin_unlock_irqrestore`。
- `9a158284e` / `143a59eb1` / `ebc952e21` / `0fb571cbe` / `060d69d0b` — `cam_vana1` 并发电压对齐、`pinctrl-msm` `.strict=false`、`gpu_cx_gdsc off-0` + `3da0000.iommu` PM、PSCI `cpuidle` + MGLRU + `qcom_stats`、`mdss_gdsc` 息屏唤醒与 BT UART RTS 修复。

---

## 2. 子系统实机状态矩阵（ACK 7.3.6 `0065ac91a`）

| 子系统 | 状态 | 真机实测证据 | 剩余可选收尾项 |
| --- | :---: | --- | --- |
| **底座 / 存储 / USB / 安全** | ✅ | UFS 6 LUN + ICE `wrappedkey_v0`、ARM64 VA=39、`a600000.dwc3` + `adbd`、**SELinux Enforcing**、Android 17/18 GKI BTF/BPF、`/dev/smcinvoke` (`ssgtzd: served new env`)、`qseecom` SHMBRIDGE | USB3 物理口速率实测；`dwc3-qcom` 活跃连接阻止 `deep` 深睡防息屏断 USB |
| **内存 / DMA-Heap / SMMU** | ✅ | `/dev/dma_heap/qcom,display` 绑定 164 MiB `non-secure-display-region` CMA、`smmu_sde_sec` + `compute_cb9` 安全页表共享、`mem_buf_stub` `STATIC_VM` ACL 防 XPU、MGLRU (`0x0003`)、`SMMU_FAULT=0` | — |
| **电源管理 / 温控接口** | ✅ | 全 20+ GDSC & RPMh 域息屏落 `off-0`、PSCI `cpuidle` 全 8 核深睡、`qcom_stats`；**`mem_sleep_default=s2idle` 整机 Suspend-to-RAM 已实机跑通（`suspend_stats/success=1`、连续 37.63 秒零误唤醒硬件 APSS 掉电深睡、`IRQ 24 pmic_pwrkey` 秒醒）**；内置 `mi_thermal_interface` 导出 `thermal_message` (24 属性) & `power_save` (2 属性) | 进一步排查去掉 `clk_ignore_unused`/`pd_ignore_unused` 解锁 `CXSD`/`AOSD` 级超低功耗深睡 |
| **Display (`msm_drm.ko`)** | ✅ | 双 DSI 1800×2880@120Hz DSC、HyperOS 3 & LineageOS 24.0 零闪烁、多轮息屏 (`mdss_gdsc off-0`) ↔ 唤醒正常、`is_backlight_set_skip` LP1/LP2 门控、`DSI_ERR=0` | USB-C DP AltMode（需独立 vendor DP DT + `altmode-glink` 立项） |
| **GPU (`msm_kgsl`)** | ✅ | Adreno 730v3、硬件 I/O 一致性 (`CONFIG_QCOM_KGSL_IOCOHERENCY_DEFAULT=y`)、`gpu_cx_gdsc off-0`、`GPU_CX_TO=0`、`GPU_FAULT=0` | — |
| **Touch & 手写笔 (`nt36523` + `xiaomi_touch`)** | ✅ | 109B 帧真实逐指压感、WDT 自恢复、`SCHED_FIFO(99)`、GPI DMA 屏障修复后 2,117 次触摸 **`SPI_TO=0` / `GPI_ERR=0`**；`/dev/xiaomi-touch` + `/sys/class/touch/touch_dev/*` + `/proc/last_touch_events` 就绪（`NonUiNotifier` 0 报错） | — |
| **侧边指纹 (`fpc1552` + `xiaomifp`)** | ✅ | `pm8350c_l9` 3296000 µV + QTEE `fpcliu` TA (`HWID 0x2012` Truly，自检 `status:0, dead pixels:0`)，58 `.ko` 冷启动原生加载，录入 + 4/4 解锁全通，0 `WARN`、0 指纹 `avc: denied` | — |
| **Wi-Fi 6 & 蓝牙 (`qca6490`)** | ✅ | 5GHz 160MHz **2401.9 Mbps** 0% 丢包、`IDLE_SHUTDOWN`/`IDLE_RESTART` 0 WARN/UBSAN；BT `ttyHS0` 3.2 Mbps `state: ON` | BT 实际音频外设配对复测 |
| **音频 (4×CS35L41 + MBHC)** | ✅ | AudioReach + 4 颗 CS35L41 Halo DSP (`waipio-mtp-snd-card`) 外放与麦克风正常；`wcd-mbhc-v2` 已接通 USB-C 模拟耳机 GPIO12 物理开关 | Type-C 模拟耳机插拔物理复测 |
| **相机 + EVA + Synx + 闪光灯** | ✅ | 6 路摄像头（50MP/20MP 30fps 实景预览 + 拍照 JPEG 落盘 + PM8350C 闪光灯并发）、`msm-eva` (`/dev/cvp`)、`synx` 引用计数修复、CRM/IFE/CSIDv2 超时恢复原厂 5000/600/600ms | 长曝光 / 夜景实拍复测 |
| **视频编解码 (`msm_video`)** | ✅ | `/dev/video32,33` IRIS2 C2 H.264/HEVC 硬件编解码出帧 | — |
| **充电 / 电量 / 传感器** | ✅ | `qti_battery_charger_main_m81.ko` 独占 `pmic_glink` owner 32778（`BATTMGR_SPAM=0`、`authentic=1`、`AC/USB powered: true`）；SLPI/ADSP/CDSP 全 `running`、70 个 SSC 传感器、FastRPC SSR 通知补齐 | 高功率 PD/PPS 充电头物理复测 |

---

## 3. 标准构建与验证命令（ACK 7.3）

```bash
# 1. 全量构建 ACK 7.3 内核 + DTB + 全部 in-tree / 5 套外部 techpack 模块（改 .config 后严禁 SKIP_*=1）
$WORKSPACE/tools/build-ack73.sh

# 2. 打包 HyperOS 3 桌面启动镜像（tmpdev/ack7.3/boot-desktop-ack73.img）
$WORKSPACE/tools/build-desktop-ack73.sh

# 3. 同步至 LineageOS 24.0 设备树并重打 DSU 启动镜像（tmpdev/ack7.3/boot-los24-dsu.img）
$WORKSPACE/tools/sync-ack73-to-lineage24.sh
$WORKSPACE/tools/repack-los24-dsu-boot.sh

# 4. 一次性 fastboot boot 验证（严禁未经批准 fastboot flash 分区！）
fastboot -s <DEVICE_SERIAL> boot $WORKSPACE/tmpdev/ack7.3/boot-desktop-ack73.img
# 或启动 LineageOS 24.0 DSU（需提前在 /metadata/gsi/dsu/ 置 install_status="ok"、one_shot_boot="1"）：
fastboot -s <DEVICE_SERIAL> boot $WORKSPACE/tmpdev/ack7.3/boot-los24-dsu.img
```

> 底层 initrd/NCM 调试（ACK 6.12 参考基线）见 `AGENTS.md §3`；历史 6.12→7.3 rebase 过程与 2026-12-25 硬挂事故复盘保留于 `notes/archive/P4-ack7-rebase-wip.md` 及 `notes/incidents/2026-12-25-camera-diagnostic-kernel-hardhang.md`。
