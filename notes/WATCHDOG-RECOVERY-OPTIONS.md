# 自动复位 / 硬件 watchdog 方案评估（2026-12-25）

## 结论先说

1. **当前没有任何“从 start_kernel 早期挂死自动复位”的已启用方案。**
   - `CONFIG_QCOM_WDT=n`、`CONFIG_QCOM_GH_WDT=n`、`CONFIG_ARM_SBSA_WATCHDOG=n`、`CONFIG_QCOM_GH_WDT` 项目红线。
   - mainline/stock DTB 里没有 APSS/PMIC hardware watchdog 节点；stock 只提供 Gunyah `qcom,gh-watchdog` 节点（ABL runtime overlay 注入）。
2. 厂商 `QCOM_WDT_CORE` 明确写着：**watchdog 框架不覆盖 bootup 阶段，不能捕获早期 lockup**。
   - 即使把完整 vendor `qcom_wdt_core + gh_virt_wdt` 移植进来，也只能覆盖 userspace 起来后的运行期挂死。
   - 对这次 repro18 这种在 `lockup_detector_init()`（`start_kernel()` 内、`smp_init()` 前）附近发生的早期挂死，**任何 late_initcall/module watchdog 都来不及武装**。
3. 因此高风险早期内核实验的硬门槛只能是 **人在设备旁** 或 **预先武装好的硬件/hypervisor watchdog**；目前没有后者。

## 可用候选方案盘点

### A. APSS/PMIC 传统硬件 watchdog（qcom-wdt）

- 当前树：`CONFIG_QCOM_WDT=n`，`drivers/watchdog/qcom-wdt.c` 只匹配 `qcom,kpss-wdt` / `qcom,kpss-timer` / `qcom,scss-timer`。
- stock 运行 FDT 里**没有** `qcom,kpss-wdt` 之类节点；没有可抄的地址/中断/时钟配置。
- 结论：没有现成可启用的 APSS watchdog；要自制 DT 节点风险高，暂不采用。

### B. Gunyah `qcom,gh-watchdog` 虚拟 watchdog

- stock FDT（ABL 注入）有节点：
  ```dts
  hypervisor {
      qcom,gh-watchdog {
          compatible = "qcom,gh-watchdog";
          interrupts = <0 0 1>;
      };
  };
  ```
- 6.12 树内已有 `drivers/virt/gunyah/gh_virt_wdt.c`（`CONFIG_GH_VIRT_WATCHDOG`），但：
  - 依赖 `QCOM_WDT_CORE`（vendor `drivers/soc/qcom/qcom_wdt_core.c`），当前树未 port；
  - vendor 自己的 Kconfig 说明该框架不覆盖 bootup 阶段；
  - 需要配套 `include/soc/qcom/watchdog.h`、bark irq/pet kthread、panic notifier 等一大套。
- 旧的最小 hack `drivers/soc/qcom/qcom-gh-wdt.c`（`CONFIG_QCOM_GH_WDT`）只存在于
  `backup/pre-cleanup-20261221/untracked/`：
  - 在 probe 里直接发 `ARM_SMCCC_OWNER_VENDOR_HYP` fastcall：`CONTROL=3`、`SET_TIME`、`PET`；
  - 定时 `bark_ms=5000`、`bite_ms=10000`，用 delayed work 每 2.5s 喂；
  - 属于项目红线（未验证 vendor hyp SMC 进 probe 路径 + 早期已删 hack），且同样不能保护 start_kernel 早期阶段。
- 结论：**不作为当前基线启用**。如果以后要做“userspace 起来后运行期挂死自动复位”，可以另开分支把 vendor `qcom_wdt_core + gh_virt_wdt` 完整 port 并先在有人值守时验证；不能拿它给早期 lockup 诊断背书。

### C. 通过 bootloader/ABL 预先武装 watchdog

- 目前没有证据显示 ABL 会为 Linux 留下已武装的 Gunyah/APSS watchdog；6.12 无喂狗也能稳定跑过几分钟。
- 没有不写分区/不改 bootloader 的方法让它预先武装；不做。

### D. 纯软件保护（lockup detector / panic）

- `panic=10`：只在发生过 panic/Oops 时有效；硬挂无效。
- `HARDLOCKUP_DETECTOR_BUDDY` / `SOFTLOCKUP_DETECTOR`：本身运行在 `start_kernel()` 早期，正是本次事故的首要怀疑；在它之上再加 `panic_on_*` 也不能修复早期挂死。
- `CONFIG_QCOM_GH_WDT` 红线保持；`CONFIG_PANIC_ON_OOPS` 在 initrd `/init` 里会被清 0，也不影响早期挂死。

## 因此后续测试策略

| 场景 | 可行兜底 |
| --- | --- |
| 需要改动/调试 `start_kernel()` 之前或 `smp_init()` 之前的早期路径（含 lockup detector、早期 SCM/clock） | **必须有人在设备旁**，准备长按电源；无自动复位方案 |
| userspace 已启动、USB 在线后的驱动/编解码/相机测试 | 连续 USB `/proc/kmsg` 捕获 + host 时间线；必要时后续验证 Gunyah vWDT 运行期复位 |
| 纯静态编译、DT 编译、7.3 rebase | 不需要 watchdog，不 boot 即可 |

## 如果要把“运行期自动复位”做成能力（后续）

前置步骤（等设备可用且有人值守）：
1. 在**基线 6.12** 上单独 port `QCOM_WDT_CORE + GH_VIRT_WATCHDOG`（不改 lockup detector）。
2. 通过 bootargs/模块参数选择较宽超时（注意 vWDT bark/bite 是 u16 ms，最大 ~65s），确认平时不会误复位。
3. 人为制造一个 userspace 后可恢复的挂死（例如 debugfs 触发），确认 60s 内自动复位回 stock。
4. 确认恢复后 USB 重新枚举、无内存/分区损坏；之后才允许用于高风险测试。
5. 保留 `CONFIG_QCOM_GH_WDT=n` 红线；不要把旧 minimal hack 重新加回 mainline。
