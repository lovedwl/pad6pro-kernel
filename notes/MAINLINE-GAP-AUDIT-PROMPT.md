# ACK 7.3 vs 原厂 5.10 Mainline 语义 Gap 专项静态审计任务书（交接 DeepSeek）

> **背景**：2026-12-28 点亮 Pad 6 Pro 侧边指纹 FPC1552 时，连续踩中两类**编译 0 警告但运行时静默失效或崩机**的「Mainline 7.3 vs QCOM 5.10 语义 Gap」：
> 1. `drivers/regulator/qcom-rpmh-regulator.c` 在 mainline 中对 `pmic5_pldo` 严格校验 8 mV 步进（固定 `3300000 uV` 返回 `-EINVAL` 打崩整颗 `pm8350c`），且首次 enable 前 `regulator_is_enabled()` 返回 **`-ENOTRECOVERABLE (-131)`**（C 中 `if (regulator_is_enabled(vreg))` 误判为 `true`，直接跳过上电！随后全仓一扫又挖出 `sde_io_util.c`、`sde_rotator_io_util.c`、`btpower.c` 三处同款坑）。
> 2. `fpc1020_tee.c:970` 注释掉了 `INIT_WORK(&fpc1020->work, ...)`，但保留了 `schedule_work(&fpc1020->work)`，息屏解锁触发 `WARNING: kernel/workqueue.c:2440`。
>
> 本文档定义一轮**高命中率、低噪音、纯静态代码扫描**任务，专门清理已移植 vendor 驱动 + techpack 中潜伏的同源语义 Gap。

---

## 一、扫描范围（严格限定，不要扫未启用的上游驱动）

仅扫描我们实际编译进 `Image` 或 `vendor_dlkm` / `vendor_ramdisk` 的 **Pad 6 Pro (`liuqin`) 移植代码**（基线 `src/ack-7.3` 分支 `liuqin-7.3-rebase`，最新 commit ≥ `54e88c9262`）：

1. **Techpack 驱动**：
   - `src/ack-7.3/techpack/display/`
   - `src/ack-7.3/techpack/camera/`
   - `src/ack-7.3/techpack/video/`
   - `src/ack-7.3/techpack/eva/`
   - `src/ack-7.3/techpack/audio/`
   - `src/ack-7.3/techpack/wlan/qcacld-3.0/`
2. **已移植的 QCOM / 小米内核内联与模块驱动**：
   - `src/ack-7.3/drivers/gpu/msm/`（KGSL）
   - `src/ack-7.3/drivers/input/touchscreen/nt36523/`、`drivers/input/touchscreen/xiaomi/`
   - `src/ack-7.3/drivers/input/fingerprint/fpc_ta/`、`drivers/input/fingerprint/xiaomi_fp/`
   - `src/ack-7.3/drivers/power/supply/qti_battery_charger*.c`、`drivers/thermal/mi_thermal_interface.c`
   - `src/ack-7.3/drivers/net/wireless/cnss2/`、`cnss_utils/`、`cnss_genl/`、`cnss_prealloc/`、`mi_cnss_statistic/`
   - `src/ack-7.3/drivers/bluetooth/btpower.c`、`drivers/pci/controller/pci-msm*.c`
   - `src/ack-7.3/drivers/char/adsprpc*.c`、`drivers/soc/qcom/sensors_ssc*.c`、`drivers/soc/qcom/mem_buf*`、`drivers/soc/qcom/panel_event_notifier.c`
   - `src/ack-7.3/drivers/firmware/qcom/`（含 `qseecom`、`smcinvoke`、`tzmem`）
   - `src/ack-7.3/drivers/dma-buf/heaps/`、`drivers/media/platform/msm/synx/`
   - `src/ack-7.3/drivers/iommu/arm/arm-smmu/`、`drivers/dma/qcom/gpi.c`、`drivers/spi/spi-geni-qcom.c`、`drivers/usb/dwc3/dwc3-qcom.c`
3. **设备树**：
   - `src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts` 及包含的 `sm8475-liuqin-*.dtsi`

---

## 二、6 大必查语义 Gap 模式（逐类穷举，不得泛泛而谈）

### Gap 1：返回负 errno 的布尔式查询被当作 `true`
- **典型 API**：`regulator_is_enabled()`（mainline `qcom-rpmh-regulator` 未使能前返 `-ENOTRECOVERABLE (-131)`）、`__clk_is_enabled()`、`gpio_get_value()`/`gpiod_get_value()`（错误返回负值）、`pm_runtime_active()` / `pm_runtime_status_suspended()` 以外返回 `int` 的状态查询函数。
- **危险写法**：`if (regulator_is_enabled(r))`、`if (!regulator_is_enabled(r))`、`bool on = regulator_is_enabled(r);`。
- **正确写法**：明确判断 `> 0` 或 `<= 0`（并确认底层 provider 是 RPMh LDO/SMPS 还是 GDSC；若是 GDSC 标明低风险，若是 PMIC/RPMh regulator 标为 **P1**）。

### Gap 2：`ERR_PTR` 与 `NULL` 返回值混判（ACK 6.x → 7.3 重灾区）
- **典型 API**：
  - `iommu_paging_domain_alloc()`（7.3 从 `NULL` 改为返回 `ERR_PTR`，`if (!domain)` 必解引用错误指针 panic）
  - `regulator_get()` / `devm_regulator_get()` / `devm_regulator_get_optional()`
  - `clk_get()` / `devm_clk_get()`（注意 `_optional()` 返回 `NULL` 表示不存在、`ERR_PTR` 表示出错！）
  - `gpiod_get()` / `devm_gpiod_get()` / `devm_pinctrl_get()` / `pinctrl_lookup_state()`
  - `of_drm_find_panel()`、`devm_ioremap_resource()`、`dma_buf_attach()`、`dma_buf_map_attachment()`、`kthread_run()`、`create_singlethread_workqueue()` / `alloc_workqueue()`
- **危险写法**：对返回 `ERR_PTR` 的 API 只做 `if (!ptr)` / `if (ptr == NULL)`，或把 `ERR_PTR` 存入全局/结构体指针后在 `remove`/错误路径直接解引用（如 `regulator_disable(vreg)`）。

### Gap 3：悬空 / 未初始化同步与异步对象（`work_struct` / `timer_list` / `mutex` / `completion`）
- **排查重点**：
  - 所有 `schedule_work` / `queue_work` / `queue_delayed_work` / `mod_timer` / `hrtimer_start`：回溯确认对应的 `INIT_WORK` / `INIT_DELAYED_WORK` / `timer_setup` / `hrtimer_init` 是否真的在 probe/init 中执行（尤其注意 `#ifdef` / 注释屏蔽了 `INIT_WORK` 却漏删调用点，就像 `fpc1020_tee.c:970`！）。
  - 所有 `remove` / 错误退出路径：是否漏 `cancel_work_sync` / `cancel_delayed_work_sync` / `del_timer_sync` / `free_irq` 导致模块卸载或 probe 失败后 UAF。

### Gap 4：资源引用计数非对称与错误回滚漏洞（硬件级风险）
- **排查重点**：
  - `regulator_enable` / `regulator_disable`（尤其是跳过 `enable` 却执行 `disable`，触发 `_regulator_disable` `WARN_ON`）
  - `clk_prepare_enable` / `clk_disable_unprepare`、`pm_runtime_get_sync`（**经典坑**：`pm_runtime_get_sync()` 失败时仍会增加 usage_count，必须 `pm_runtime_put_noidle()` 或改用 `pm_runtime_resume_and_get()`！）
  - `hyp_assign_phys()` / `qcom_scm_assign_mem()` 分段失败未回滚至 HLOS（归还 buddy 后必炸 Stage-2 / XPU fault）
  - `drm_panel_add_follower()` / `of_find_node_by_*` / `of_parse_phandle`（漏 `of_node_put`）

### Gap 5：7.3 动态 GPIO base（512+）与老式 `gpio_*` 误用
- **排查重点**：
  - 在 7.3 上 TLMM GPIO base 已是 `551`（不再是 5.10 的 `0` 或 `300`）。
  - 查所有 `of_get_named_gpio()`、`gpio_request()`、`gpio_is_valid()`、`int gpio = 0`（默认 0 被 `gpio >= 0` 当有效 GPIO 误操作！）、以及把 Linux GPIO 号当成硬件 pin 偏移量去算寄存器/掩码的代码。

### Gap 6：`dma_map_sg` 长度一致、原子上下文睡眠与 DT/硬件资源冲突
- **排查重点**：
  - `dma_unmap_sg(dev, sgt->sgl, sgt->nents, ...)` 错传 `nents` 而非 `sgt->orig_nents`（IOMMU 合并段后会导致漏 unmap / SMMU 页表泄漏）。
  - 在 `spin_lock_irqsave` / `raw_spin_lock` / hard-IRQ handler 内调用可睡眠函数（`mutex_lock`、`kzalloc(..., GFP_KERNEL)`、`msleep`、`regulator_*`、`clk_prepare*`、`qcom_scm_*`）。
  - DT 中 `sm8475-xiaomi-liuqin.dts` 与 `tmpdev/stock/stock-runtime.dts` 对账：是否存在 **TZ/固件独占外设**（如 QUP SE SPI/I2C、reserved-memory、GPIO）被 HLOS 误开 `status = "okay"`，或 `qcom-rpmh-regulator` 电压区间不包含合法步进（`pmic5_pldo` 8 mV、`pmic5_nldo` 4/8 mV、`hfsmps`/`ftsmps` 4 mV）。

---

## 三、交付格式与硬约束（防噪音、防瞎改）

1. **只出报告，不直接改内核源码、不执行 `fastboot boot`**（避免动摇当前已验证的 `54e88c9262` 基线）。
2. 将报告写到 `notes/MAINLINE-GAP-AUDIT-REPORT.md`，每条发现必须包含：
   - **编号 & 严重度**：`P1`（会引发 panic / 硬件不上电 / 内存破坏 / UAF / 锁死）、`P2`（会引发内核 `WARN` / 泄漏 / 边缘场景异常）、`P3`（防御性加固）；**不要报纯代码风格或未编译进目标的死代码**。
   - **精确位置**：`文件路径:行号` + 函数名 + 2~5 行关键源码摘录。
   - **触发路径**：证明该代码确实被 Pad 6 Pro 实际执行（引用 `.config` 或模块清单，以及调用链）。
   - **最小修复补丁建议**（精确到 3~10 行 diff 思路）。
3. 报告末尾附一份「已验证无问题的扫描汇总表」（列出 6 大类各扫描了多少处、排除了多少误报），方便快速复核和逐条合入 `src/ack-7.3`。
