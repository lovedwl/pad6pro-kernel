# ACK 7.3 vs 原厂 5.10 Mainline 语义 Gap 专项静态审计报告

> 任务依据：[`MAINLINE-GAP-AUDIT-PROMPT.md`](MAINLINE-GAP-AUDIT-PROMPT.md)
> 审计执行与逐条复核：**Kimi（本机 7 个并行审计子会话 + 主线程确定性扫描与逐条源码验真）** · 完成日期：2026-12-28
> 内核基线：`src/ack-7.3` 分支 `liuqin-7.3-rebase` @ **`54e88c9262`**（FPC1552 侧边指纹全通基线）。
> **真机实测环境（重要）**：当前 Pad 6 Pro（`<DEVICE_SERIAL>`）运行的是 **LineageOS 24.0 DSU（`dsu-v15`）**，`uname -r` = **`7.3.6-g54e88c9262db`**，LSM/SELinux 0.000s 纯 Enforcing。审计中的模块加载状态、`Used by` 引用计数、驱动绑定（`/sys/bus/platform/drivers/...`）、设备节点权限、`/proc/cmdline`、`MemTotal` 均**直接来自这台真机当前 DSU 环境的只读查询**，未混淆 HyperOS 分区或刷机态。
> **硬约束遵守声明**：全程**只读**审计——未修改 `src/ack-7.3` 或任何内核源码、未改 `.config`、未执行 `make` 或 `fastboot`、未刷写或写 UFS。本报告内全部 **78 条确认发现的 ```diff 补丁**均由脚本从磁盘真实源码按行生成，并在 `/tmp` 隔离临时副本上逐条通过 `git apply --check -p1` 验证可干净套用（**未应用到真仓库**）。

---

## 0. 执行摘要与定级口径

- **最终确认上报：78 条**（**P1 = 3 条、P2 = 49 条、P3 = 26 条**）。全部代码摘录均逐字匹配当前 HEAD 源码，全部补丁均通过 `git apply --check`。
- **子代理候选 → 主审终审过滤**：7 个并行子代理共产出 **90 条确认候选 + 6 条待复核**。主审对全部 90 条逐条重读内核上下文、底层 API 在 7.3 的真实实现/返回值约定与 liuqin DSU 实机绑定状态后：
  - **原始 90 条候选中未采纳 13 条**（编号：`G1-12`、`G1-14`、`G1-4`、`G1-5`、`G1-6`、`G2-15`、`G3-11`、`G3-12`、`G4-06`、`G6-9`、`G7-03`、`G7-07`、`G7-09`）：主要是 liuqin 已禁用 DP 的死路径（`G1-4/5/6/14`）、本机不可达的芯片/DT 分支（`G3-11`、`G3-12`）、需开启非默认调试开关的 tasklet 分配（`G2-15`），以及纯 OF 引用计数风格项或需多重前置叠加/上游容错的低优先级项（明细见附录 A.2）。
  - **降级 / 合并 / 纠正子代理论证后采纳**：把纯 `rmmod`/unbind 触发的清理项从 P1 降到 P2，修正多处触发路径描述；
  - **覆盖与合并关系**：77 个被采纳的原始条目映射为 **76 个最终条目**（`G7-10` 与 `G7-11` 合为 1 条），再加上 **2 条独立补充/转正**（`M-D` 主线程独立发现的 EVA 回收失败释放页；`MSM_AUDIO_ION_UNASSIGN` 子代理 G4 待复核项中的确定性子点转正）= **78 条最终确认条目**。
- **审计方法（双层防漏 + 防误报）**：
  1. **Ground truth 过滤**：以磁盘上真实存在的 `.o` 编译产物 + `tools/build-ack73.sh` + `.config` 确定实际参与编译的 **889 个 `.c` 文件**；以当前 DSU 实跑 **`lsmod`（58 个加载模块）**和 **`/sys/bus/platform/drivers` 绑定状态**判断真机加载与 probe。
  2. **7 个子会话按子系统分块深扫**：显示 / 相机+synx / video+eva+KGSL / 音频+触控+指纹 / WLAN+CNSS+PCI+BT / 平台+TZ+DT / SMMU+GPI+GENI SPI+DWC3，做函数级调用链与锁区间追踪。
  3. **主线程独立确定性脚本复扫**（覆盖全部 889 文件）：`regulator_is_enabled`（共 17 处）、`pm_runtime_get_sync`（共 30 处）、`gpio_get_value` 类（39 处）、`iommu_paging_domain_alloc`、非 optional getter 的 `!ptr` 检查、`dma_buf_map_attachment` 赋值、`schedule_work`/`mod_timer` 与 `INIT_*` 配对、`dma_unmap_sg` 的 `->nents`、spin_lock 区间睡眠调用、非同步 `cancel_delayed_work` 等。**所有主线程独立发现与子代理报告交叉去重**。
  4. **反编译运行时 DTB 核对**：用内核自带 `out/ack-7.3/scripts/dtc/dtc` 反编译从 `tmpdev/ack7.3/boot-los24-native.img` 实际解包出的 FDT（与 `boot-ack73-native.sym.dtb` 逐字节一致）核对 `reserved-memory` 与 QUP SE，不依赖源码肉眼推测 ABL 叠加结果。

### 0.1 严重度定级口径（与任务书 P1/P2/P3 对齐，并结合 DSU 可达性防夸大）

- **P1（3 条）**：在 DSU 当前**正常业务 ioctl、用户态参数、或硬件中断事件**路径上即可触发，造成确定性内核 Oops/panic（本机 **`CONFIG_PANIC_ON_OOPS=y`**，cmdline `panic=10` → panic 后 10 秒自动重启）、硬中断死锁或严重内存破坏。
- **P2（49 条）**：后果为内核 WARN、资源/引用/IOVA/内存泄漏、UAF/越界写/类型混淆或状态机错乱，但触发受明确前置条件限制——报告逐条用 **`触发场景`** 标明属于以下哪类：
  - `运行时可达`（含运行时 ioctl 错误分支、SSR/电源管理失败路径、并发窗口——优先修！）
  - `probe / bind / 回滚失败路径`（如吞掉 `-EPROBE_DEFER` 或资源申请中途失败回滚）
  - `需 rmmod / unbind`（本机 `msm_drm` 设了 `.suppress_bind_attrs = true` 禁 sysfs unbind，其余未设的可 root 写 unbind；模块能否直接 rmmod 取决于真机 lsmod 的 `Used by` 引用计数，正文已注明）
- **P3（26 条）**：防御性加固（如 OOM 极端条件下的小资源泄漏、返回值未透传、计数清理瑕疵等），修复风险低，建议顺手打包。
- **`panic_on_warn` 说明**：`.config` 未开启 `CONFIG_PANIC_ON_WARN`、cmdline 无 `panic_on_warn`（sysctl 在非 root adb shell 下权限拒绝读取），故报告把 `WARN` 按任务书归为 **P2 而不是直接吹成 P1 panic**；但 **`Oops` 确定会 panic（`CONFIG_PANIC_ON_OOPS=y`）**，凡是指向 ERR_PTR/NULL 解引用的项均已注明这一点。

### 0.2 建议合入优先级（遵循 AGENTS 红线：每次只动 1 个子系统/1 个变量，先静态审 diff 再逐个验证）

**第一批（运行时无需 rmmod/unbind 即可触发、后果明确、补丁小且独立）：**

1. **显示 1 项**：`MLG` LTM 回滚 `[i]`→`[j]`（见索引中 P1 LTM 项，先确认 `LTM_BUFFER_SIZE` 常量与 `kva` 字段后单测）。
2. **相机 SMMU 2 项**：`cam_iommu_map_sg` `size_t` 吞 `ssize_t`（配套修 3 个调用点与 `size < 0`）、相机 SMMU 硬中断 fault handler 改 `spinlock` + `schedule_work`（这两条是标准 Mainline-vs-5.10 Gap，优先修）。
3. **相机内存与 PM**：`cam_mem_util_buffer_alloc` `dma_buf_fd` 失败漏 put（fd 耗尽即可稳定触发泄漏）、`cam_soc_util` `clk_get` / sensor/eeprom/ois `devm_clk_get` 的 `IS_ERR`（保住 `-EPROBE_DEFER` 语义）、`put_regulator` 去掉未使能先 disable 的 WARN。
4. **KGSL / Video**：`kgsl_open` `pm_runtime_get_sync` 失败补 `pm_runtime_put_noidle`（1 行核心改动）。
5. **PCIe / Wi-Fi**：`msm_pcie_clk_init` 时钟失败补 `break` + 回滚后 `return rc`（避免往已掉电 GDSC 写寄存器炸 external abort）。
6. **音频运行时路径**：`wcd_mbhc_stop/deinit` 调已有的 `wcd_cancel_btn_work`（SSR 与按键竞争）；`swrm_connect_port` 与 `lpass-cdc core_vote` 错误分支补 `pm_runtime_put`。
7. **DT 回收内存（零代码风险但需真机 boot 验证）**：禁用无消费者的 `mpss_mem`（306 MiB）与 `oem_vm_mem`（80 MiB）、还原 `rmtfs_mem` 删除（2.5 MiB），合计释放约 **388.5 MiB** RAM（**切勿动 `trust_ui_vm_mem`**）。

**第二批（probe 失败回滚、`smcinvoke` 安全加固、需 rmmod/unbind 的生命周期清理）：** 按子系统分组逐批做，每次改完用 `./tools/build-ack73.sh`（遵守禁裸 make、改 config 禁 SKIP_*）编译，并在用户在场且明确批准后才 `fastboot boot` 验证。

---

## 1. 确认发现速览总表（按严重度排序，点击编号到对应章节查看 diff）

| 编号 | 严重度 | Gap | 位置（主文件） | 一句话结论 | 触发场景 |
|---|---|---|---|---|---|
| **MLG-36** | P1 | Gap 4 | `techpack/display/msm/sde/sde_color_processing.c:4081` | _sde_cp_crtc_set_ltm_buffer 失败回滚循环误用 [i] 而非 [j]，确定性 NULL 解引用 | 运行时可达 |
| **MLG-37** | P1 | Gap 4 | `techpack/camera/drivers/cam_utils/cam_compat.c:622-633` | cam_iommu_map_sg 用 size_t 吞掉 7.3 iommu_map_sg 的 ssize_t 负错误码，映射失败谎报成功并写入巨大 len | 运行时可达 |
| **MLG-75** | P1 | Gap 6 | `techpack/camera/drivers/cam_smmu/cam_smmu_api.c:893-897` | 相机 SMMU context fault 在硬中断 handler 内 mutex_lock 并直接同步调用含 mutex_lock 的 work 函数 | 运行时硬件事件可达 |
| **MLG-01** | P2 | Gap 2 | `techpack/display/msm/msm_drv.c:684-693` | msm_drm_display_thread_create 在 kthread_run 的 IS_ERR 检查前即 queue/flush work，失败永久 D 态死等 | 显示 probe 创建内核线程失败 |
| **MLG-02** | P2 | Gap 2 | `techpack/display/msm/msm_gem.c:477-483` | msm_gem_get_iova_locked 失败后将 ERR_PTR 留在 obj->import_attach 字段中 | 跨 SMMU 设备重映射/延迟导入时 dma_buf |
| **MLG-03** | P2 | Gap 2 | `techpack/camera/drivers/cam_utils/cam_soc_util.c:3046-3052` | cam_soc_util_request_platform_resource 用 !ptr 检查 clk_get，吞掉 ERR_PTR（含 -EPROBE_DEFER）后续解引用 panic | 相机资源 probe 路径 |
| **MLG-04** | P2 | Gap 2 | `techpack/camera/drivers/cam_sensor_module/cam_sensor/cam_sensor_soc.c:297` | sensor / eeprom / ois 的 devm_clk_get 用 !ptr 漏判 ERR_PTR | 相机 sensor/eeprom/ois probe |
| **MLG-05** | P2 | Gap 2 | `drivers/soc/qcom/sensors_ssc.c:395-399` | sensors_ssc probe 对 class_create 返回值只判 NULL，ERR_PTR 漏判后继续传给 device_create 解引用 | class_create 失败 |
| **MLG-12** | P2 | Gap 3 | `drivers/media/platform/msm/synx/synx.c:1936-1955` | synx_exit 未销毁/排空 work_queue 即 kfree(synx_dev)（另 IPC lite 回调无注销接口） | 需先卸载 camera/msm_eva 再 rmmo |
| **MLG-13** | P2 | Gap 3 | `techpack/eva/msm/eva/cvp_hfi.c:4745-4756` | cvp_iris_hfi_delete_device 先 mutex_destroy/destroy_workqueue 后 free_irq，且忽略传入的 device 参数 | 需 rmmod/unbind 或 deinit 释放 |
| **MLG-14** | P2 | Gap 3 | `techpack/eva/msm/eva/cvp_hfi.c:4694-4720` | EVA __add_device 在 workqueue 创建失败回滚时漏 free_irq，残留指向已 kfree hdevice 的中断 | probe/设备添加时 create_singlet |
| **MLG-15** | P2 | Gap 3 | `techpack/eva/msm/eva/cvp.c:543` | msm_cvp_remove 及 probe 失败回滚未 cancel_work_sync(&core->ssr_work) 即 kfree(core) | 需 rmmod/unbind，或 probe 后期失 |
| **MLG-16** | P2 | Gap 3 | `drivers/gpu/msm/kgsl.c:5194-5201` | kgsl_device_platform_remove 用非同步 timer_delete 且未取消 lockless_workqueue 上的 work_period_ws | adreno_unbind 或 probe 失败回滚 |
| **MLG-17** | P2 | Gap 3 | `techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-tx-macro.c:3058-3065` | lpass_cdc_tx_macro_remove 漏取消投到全局 system_freezable_wq 的 tx_hpf_work 延迟任务 | 需 root rmmod 模块 |
| **MLG-18** | P2 | Gap 3 | `techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c:2801-2807` | lpass_cdc_va_macro_remove 只取消 dec_unmute，漏取消 va_hpf_work 与 va_mute_dwork | 需 root rmmod/unbind 且 40/1 |
| **MLG-19** | P2 | Gap 3 | `techpack/audio/asoc/codecs/cs35l41/cs35l41.c:4182-4192` | cs35l41 remove 未取消全局 workqueue 上的 delta_work 与 boot_work 即拆锁关电 | 需卸载依赖后 rmmod/unbind |
| **MLG-20** | P2 | Gap 3 | `techpack/audio/soc/swr-mstr-ctrl.c:4153-4171` | swrm_remove 的 if/else-if 链使 swrm->wake_irq 分支永远进不去，漏 free_irq 残留 IRQ 回调 | 需 unbind/rmmod 模块 |
| **MLG-21** | P2 | Gap 3 | `techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc.c:1588-1595` | lpass_cdc remove 未取消 add_child_devices_work，且手工创建的子设备用 of_platform_depopulate 清理为空操作 | 需卸载声卡依赖后 rmmod/unbind，与正在  |
| **MLG-22** | P2 | Gap 3 | `techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:5084-5093` | RX 与 VA macro add_child_devices_work 未在 remove 取消，与释放 swr_ctrl_data/子设备并发 UAF | 需 rmmod/unbind 且子设备创建 work |
| **MLG-23** | P2 | Gap 3 | `techpack/audio/asoc/codecs/wcd-mbhc-v2.c:1912` | wcd_mbhc stop/deinit 未调用已有的 wcd_cancel_btn_work，400ms 按键延迟 work 在 SSR 期间读断电 codec | 运行时耳机按键按住 400ms 窗口内发生 ADSP |
| **MLG-24** | P2 | Gap 3 | `drivers/pci/controller/pci-msm.c:6156-6167` | msm_pcie_remove 未取消 link_recover_wq 和 handle_wake_work 即反初始化并释放资源 | 需 root rmmod |
| **MLG-25** | P2 | Gap 3 | `drivers/net/wireless/cnss2/pci.c:5656-5657` | cnss_pci_remove 用非同步 timer_delete 删除会自重启/访问 mhi_ctrl 的定时器 | 需 root rmmod cnss2 |
| **MLG-26** | P2 | Gap 3 | `drivers/power/supply/qti_battery_charger.c:7238-7263` | qti_battery_charger battery_chg_remove 不取消任何 work，batt_update_work 每 10/20s 无条件自重启导致卸载后 UAF | 需先 rmmod leds_qti_flash 再  |
| **MLG-27** | P2 | Gap 3 | `drivers/soc/qcom/sensors_ssc.c:388-442` | sensors_ssc sysfs 先于 INIT_WORK 暴露且 probe 失败回滚不拆 sysfs（留下零初始化 work 可被调度），remove 也未取消 work 先关 rproc | ① probe 在 :388-429 之间失败 |
| **MLG-28** | P2 | Gap 3 | `drivers/dma/qcom/gpi.c:2057-2073` | gpi_free_chan_resources 在 PAUSE 状态下释放通道：跳过 GPI_EV_CMD_DEALLOC 和关 IRQ 却释放 EV ring DMA | 触摸空闲进入 autosuspend |
| **MLG-38** | P2 | Gap 4 | `techpack/display/msm/msm_gem.c:1939-1950` | dsi_ctrl_buffer_deinit 对多个 ctrl 共享的 tx_cmd_buf 直接调 msm_gem_free_object，导致重复释放/链表破坏 | 组件 bind 失败回滚 |
| **MLG-39** | P2 | Gap 4 | `techpack/display/msm/sde/sde_kms.c:4645-4649` | sde_kms_pd_enable genpd power_on 的 pm_runtime_get_sync 失败漏 pm_runtime_put_noidle | genpd power_on 调用 pm_runti |
| **MLG-40** | P2 | Gap 4 | `techpack/display/msm/msm_gem.c:1336-1344` | msm_gem_get_buffer 丢弃 msm_gem_smmu_address_space_get 返回值，检查 NULL aspace 得 PTR_ERR(NULL)=0 假成功并在 exit 误减 vmap_count | 运行时 CRTC 属性设置含 NULL-aspace |
| **MLG-41** | P2 | Gap 4 | `techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c:789-795` | cam_mem_util_buffer_alloc 在 dma_buf_fd 失败（如 fd 耗尽 -EMFILE）时少放一次引用，永久泄漏整块 dmabuf | 运行时可达 |
| **MLG-42** | P2 | Gap 4 | `techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c:1033-1039` | cam_mem_mgr_alloc_and_map 失败回滚漏解绑已建立的 SMMU 映射，且泄漏已安装但用户不可见的 fd | 运行时 alloc_and_map 在 map_hw |
| **MLG-43** | P2 | Gap 4 | `techpack/camera/drivers/cam_utils/cam_soc_util.c:3166-3174` | cam_soc_util put_regulator 回滚对从未 enable 的 regulator 调 regulator_disable，触发 unbalanced disable WARN | 相机 probe 后续 clk/pinctrl/GP |
| **MLG-44** | P2 | Gap 4 | `techpack/camera/drivers/cam_smmu/cam_smmu_api.c:2004-2008` | cam_smmu_reserve_buf_region 映射失败回滚后 return rc（rc==0）谎报成功，调用方拿到 IOVA=0 | 运行时相机预留内存区域 ioctl 映射失败时 |
| **MLG-45** | P2 | Gap 4 | `techpack/eva/msm/eva/cvp.c:522-537` | msm_cvp_remove 未过滤子设备，将 bus 子设备的 iris_hfi_device* drvdata 当 msm_cvp_core* 释放 | 需 root 执行 rmmod msm_eva 或写 |
| **MLG-46** | P2 | Gap 4 | `techpack/eva/msm/eva/msm_cvp_res_parse.c:410-415` | msm_cvp_populate_mem_cdsp 对 dev->of_node 错调 of_node_put，同时漏放 mem_node | 每次 boot `msm-eva` probe 执行 |
| **MLG-47** | P2 | Gap 4 | `techpack/eva/msm/eva/cvp_hfi.c:4756-4757` | cvp_iris_hfi_delete_device 对 devm_ioremap 映射手动 iounmap，devres 残留导致解绑时二次 vunmap WARN | 需 rmmod/unbind |
| **MLG-48** | P2 | Gap 4 | `techpack/video/driver/vidc/src/msm_vidc_probe.c:41-45` | msm_vidc_deinit_irq 对 devm_request_threaded_irq 申请的 IRQ 直接 free_irq 而非 devm_free_irq | msm_video remove 或 probe 后 |
| **MLG-49** | P2 | Gap 4 | `drivers/gpu/msm/kgsl.c:1456-1461` | kgsl_open 中 pm_runtime_get_sync 失败直接 return 漏 pm_runtime_put，永久泄漏 usage_count | GPU runtime suspend 后打开 /d |
| **MLG-50** | P2 | Gap 4 | `techpack/audio/soc/swr-mstr-ctrl.c:2432-2433` | swrm_connect_port 忽略 pm_runtime_get_sync 返回值且在 port_fail/mem_fail 错误路径漏 pm_runtime_put_autosuspend | 运行时 SoundWire 音频开流连接端口失败 |
| **MLG-51** | P2 | Gap 4 | `techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:4535-4540` | lpass-cdc RX/VA（及 WSA/WSA2）macro core_vote enable 的 -ENOTSYNC 分支漏 pm_runtime_put_autosuspend | 运行时 codec 时钟使能 core_vote 票 |
| **MLG-52** | P2 | Gap 4 | `drivers/net/wireless/cnss2/pci.c:4198-4203` | cnss_pci_enable_msi 在 pci_alloc_irq_vectors 返回负值时返回 0，并置空 msi_config 继续注册 MHI | Wi-Fi 加载/复位重初始化时 pci_alloc |
| **MLG-53** | P2 | Gap 4 | `drivers/pci/controller/pci-msm.c:3145-3170` | msm_pcie_clk_init 时钟使能失败不 break 且回滚块末尾漏 return rc，错误码被 reset 循环覆盖为 0 | 运行时 PCIe enable/resume/lin |
| **MLG-54** | P2 | Gap 4 | `drivers/pci/controller/pci-msm.c:6156-6158` | msm_pcie_remove 不检查 power_on 无条件 clk/vreg deinit，liuqin boot-option=1 下必触发未使能 regulator disable WARN | 需 unbind/rmmod |
| **MLG-55** | P2 | Gap 4 | `drivers/soc/qcom/smcinvoke.c:2045-2059` | smcinvoke marshal_out_tzcb_req 用全局下标 i 索引 15 槽局部栈数组 tzhandles_to_release 与 arr_filp，越界写内核栈 | TZ 回调请求 `counts` 使 OO 段全局下 |
| **MLG-56** | P2 | Gap 4 | `drivers/soc/qcom/smcinvoke.c:1450` | smcinvoke cb_txn->filp_to_release 借用调用者栈数组，超时/信号返回与 accept 线程存在跨线程栈 UAF 写竞争 | 并发窗口：accept 线程已通过 find_cbt |
| **MLG-57** | P2 | Gap 4 | `drivers/char/adsprpc.c:4849-4867` | adsprpc fastrpc_mmap_on_dsp 中 hyp_assign 失败的错误码被随后的 unmap 覆盖为 0，向用户态谎报成功 | 运行时 mmap REMOTE_HEAP ioctl |
| **MLG-58** | P2 | Gap 4 | `drivers/char/adsprpc.c:1599-1602` | adsprpc fastrpc_mmap_create KEEP_MAP 预置 refs=2 后未入链表即失败回滚，fastrpc_mmap_free(map,0) 提前返回泄漏 map | 用户态带 FASTRPC_ATTR_KEEP_MAP |
| **MLG-59** | P2 | Gap 4 | `drivers/soc/qcom/smcinvoke.c:931-934` | smcinvoke get_server_id 对非 remote-obj fd 提前 return 漏 fput，用户态传任意 fd 可确定性泄漏 file 引用 | 用户态在可控 uhandle |
| **MLG-60** | P2 | Gap 4 | `drivers/dma/qcom/gpi.c:1608-1617` | gpi_resume 先 enable_irq 后 START 且失败不回滚，重试必触发 Unbalanced enable WARN 并让掉电 SE 保持 IRQ 开启 | 触摸唤醒 runtime_resume 中 gpi_ |
| **MLG-61** | P2 | Gap 4 | `drivers/dma/qcom/gpi.c:1573-1578` | gpi_pause 第二个通道 STOP 失败时把已 STOP 的通道 0 留在半停止态直接返回错误 | 触摸空闲挂起时 TX 通道 STOP 成功但 RX  |
| **MLG-76** | P2 | Gap 6 | `techpack/camera/drivers/cam_isp/isp_hw_mgr/isp_hw/sfe_hw/sfe_top/cam_sfe_top.c:272` | SFE 错误中断 tasklet bottom half 无条件 kcalloc(GFP_KERNEL)，在 softirq 上下文睡眠分配 | 运行时相机 SFE violation/overfl |
| **MLG-77** | P2 | Gap 6 | `drivers/misc/qseecom.c:9723-9746` | qseecom_remove 在 spin_lock_irqsave 关中断区间调 mutex_lock 和 qseecom_unload_app 等可睡眠函数 | 需 root 写 /sys/bus/platform |
| **MLG-78** | P2 | Gap 6 | `arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:339-346` | DT reserved-memory 残留 388.5 MiB 无消费者 no-map 内存（mpss_mem 306M + oem_vm_mem 80M + rmtfs_mem 2.5M） | 每次开机必生效：物理 DDR 被永久 no-map  |
| **MLG-06** | P3 | Gap 2 | `techpack/camera/drivers/cam_sensor_module/cam_res_mgr/cam_res_mgr.c:742-749` | cam_res_mgr_shared_pinctrl_init 查 suspend pinctrl state 后误检查 .active 字段 | 共享 pinctrl 的 suspend state |
| **MLG-07** | P3 | Gap 2 | `techpack/camera/drivers/cam_cdm/cam_cdm_virtual_core.c:301-305` | cam_virtual_cdm_probe 未检查 alloc_workqueue 返回 NULL，probe 成功后 queue_work 解引用空 workqueue | probe 时 alloc_workqueue OO |
| **MLG-08** | P3 | Gap 2 | `techpack/eva/msm/eva/msm_cvp.c:1096-1101` | cvp_fence_thread_start 对 kthread_run 返回值用 if (!thread) 漏判 ERR_PTR | session 启动创建 fence 内核线程失败 |
| **MLG-09** | P3 | Gap 2 | `techpack/audio/asoc/codecs/cs35l41/cs35l41.c:4013-4015` | cs35l41 未判空 create_singlethread_workqueue 返回值（ramp_wq），OOM 时后续 queue_work 解引用 NULL | 创建 ramp_wq OOM 失败后仍继续 prob |
| **MLG-10** | P3 | Gap 2 | `techpack/audio/asoc/codecs/wcd-mbhc-v2.c:2196-2199` | wcd_mbhc_init 先 goto 后写 ret = PTR_ERR，失败返回 0 并残留 ERR_PTR extdev 与已释放 IRQ/已销毁锁 | devm_extcon_dev_allocate 失 |
| **MLG-11** | P3 | Gap 2 | `drivers/bluetooth/btpower.c:1370-1375` | btpower_init 用 == NULL 判断 device_create（返回 ERR_PTR），失败时漏回滚并返回 0 导致 /dev/btpower 缺失 | 启动时 device_create 失败 |
| **MLG-29** | P3 | Gap 3 | `techpack/display/msm/sde_dbg.c:2723` | sde_dbg_destroy 未 cancel_work_sync 就释放 dump_work 访问的列表/缓冲并 mutex_destroy | 主组件 unbind 被禁，仅 `msm_drm_u |
| **MLG-30** | P3 | Gap 3 | `techpack/display/msm/dsi/dsi_display.c:6267-6271` | dsi_display_dev_probe 失败/-EPROBE_DEFER 出口漏 destroy_workqueue 且残留 boot_displays/drvdata 指向已释放 display | 显示资源未齐 `-EPROBE_DEFER` 或 d |
| **MLG-31** | P3 | Gap 3 | `techpack/camera/drivers/cam_sync/cam_sync.c:1271-1280` | cam_sync_component_unbind 与 bind 失败回滚漏 destroy_workqueue | 组件 bind 在 wq 创建后失败或 unbind |
| **MLG-32** | P3 | Gap 3 | `techpack/camera/drivers/cam_sensor_module/cam_cci/cam_cci_soc.c:231-237` | CCI write_wq 创建后从未 destroy_workqueue，remove/unbind 泄漏工作队列与 kworker | CCI 设备 remove/unbind 时 |
| **MLG-33** | P3 | Gap 3 | `techpack/audio/dsp/spf-core.c:443-447` | spf-core add_chld_dev_work 最长等 APM 5 分钟，remove 未取消即置全局 spf_core_priv=NULL | 需 root unbind 父平台设备 |
| **MLG-34** | P3 | Gap 3 | `drivers/net/wireless/cnss2/main.c:3530-3533` | cnss_misc_deinit 未取消 recovery_work 且非同步删除 fw_boot_timer | 模块卸载/unbind 与 recovery_wor |
| **MLG-35** | P3 | Gap 3 | `drivers/pci/controller/pci-msm.c:6949-6985` | pci-msm pcie_init/pcie_exit 回滚与反注册顺序错误，漏注销 PCI/rpmsg 驱动 | 模块 init 部分失败或 rmmod 退出路径 |
| **MLG-62** | P3 | Gap 4 | `techpack/display/msm/dsi/dsi_clk_manager.c:208-212` | dsi_clk_prepare_enable 中 pixel_clk 使能失败不回滚 byte_clk（调用点 dsi_display.c:4759 还忽略返回值） | 动态时钟切换 byte_clk 成功但 pixel_ |
| **MLG-63** | P3 | Gap 4 | `drivers/gpu/msm/kgsl_pwrscale.c:756-778` | kgsl_pwrscale_init 部分失败路径漏 destroy_workqueue(devfreq_wq)，且调用方刻意忽略返回值 | TZ governor / QoS notifier |
| **MLG-64** | P3 | Gap 4 | `drivers/input/fingerprint/fpc_ta/fpc1020_tee.c:228-233` | fpc1020 sysfs request_vreg 对 devm 申请的 GPIO 手调 gpio_free，且申请失败分支会误释放他人占用的 GPIO | root 写 `0200` 权限 sysfs `re |
| **MLG-65** | P3 | Gap 4 | `techpack/audio/dsp/msm_audio_ion.c:939` | msm_audio_ion 卸载与回滚时 unregister_chrdev_region 传 0 而不是真实已分配 dev_t | probe 回滚与 remove 注销时 |
| **MLG-66** | P3 | Gap 4 | `drivers/bluetooth/btpower.c:1091-1101` | bt_power_probe 在 rfkill 注册失败时返回 ret=0 并留下悬空全局 bt_power_pdata | btpower_rfkill_probe 失败 |
| **MLG-67** | P3 | Gap 4 | `drivers/pci/controller/pci-msm.c:3377-3403` | pcie_phy_init 丢弃 msm_pcie_pipe_clk_init 错误返回值，直接走到 return 0 | msm_pcie_pipe_clk_init 失败但 |
| **MLG-68** | P3 | Gap 4 | `drivers/firmware/qcom/qtee_shmbridge.c:484-491` | qtee_shmbridge_remove 释放并解映射 bridge 后不关闭 enabled 状态、不置空 genpool/vaddr | 需 root 写 sysfs unbind 后仍有路 |
| **MLG-69** | P3 | Gap 4 | `drivers/dma/qcom/gpi.c:1997-2005` | gpi_ch_init 错误回滚循环误用外层参数 gchan，反复重置同一通道并漏释放其它通道 ring | GSI 通道 START/ALLOCATE 超时失败 |
| **MLG-70** | P3 | Gap 4 | `drivers/spi/spi-geni-qcom.c:438-447` | spi-geni 定制时钟缓存先更新 cur_speed_hz/cur_bits_per_word 再调 get_spi_clk_cfg，失败留下不一致缓存 | get_spi_clk_cfg 或 dev_pm_o |
| **MLG-71** | P3 | Gap 4 | `drivers/iommu/arm/arm-smmu/arm-smmu.c:894-912` | arm_smmu_destroy_domain_context 在 arm_smmu_rpm_get 失败时直接 return，跳过解绑 CB/IRQ/位图释放 | 域销毁时 SMMU runtime PM 恢复失败 |
| **MLG-72** | P3 | Gap 4 | `drivers/usb/dwc3/dwc3-qcom.c:380-398` | dwc3_qcom_resume 错误路径不回滚已禁用的 wakeup IRQ（clk 失败）且忽略 interconnect 使能失败返回 0 | USB resume 时 clk_bulk_prep |
| **MLG-73** | P3 | Gap 4 | `techpack/eva/msm/eva/msm_smem.c:478-505` | EVA free_dma_mem / fail_map 回收 DSP 内存所有权失败仍清标志并把物理页释放回 HLOS 堆 | 仅当 `mem_buf_lend` 返回 -EOPN |
| **MLG-74** | P3 | Gap 4 | `techpack/audio/dsp/msm_audio_ion.c:654-664` | msm_audio_hyp_unassign 在 SCM 归还内存失败时仍无条件清 hyp_assign=false，抹掉失败状态 | qcom_scm_assign_mem 归还 LPA |

---

## Gap 1：返回负 errno 的布尔式查询被当作 true（确认 0 条）

**本章确认新增问题为 0 条。** 全 889 个已编译文件中 `regulator_is_enabled` 一共只有 **17 处**调用，主审在主线程逐行看完：**当前 HEAD `54e88c9262` 没有遗留会跳过上电的危险 `if (regulator_is_enabled(r))` 写法**。详细复核证据见附录 A.1。

## Gap 2：ERR_PTR 与 NULL 返回值混判（确认 11 条）

### [MLG-01] P2 Gap 2 — msm_drm_display_thread_create 在 kthread_run 的 IS_ERR 检查前即 queue/flush work，失败永久 D 态死等

- **原分组候选编号**：`G1-1`
- **精确位置**：`src/ack-7.3/techpack/display/msm/msm_drv.c:684-693（另 :702-721、:749-759）`
- **函数 / 所属模块（DSU 实测状态）**：msm_drm_display_thread_create（msm_drm.ko，DSU 已加载）
- **触发场景**：显示 probe 创建内核线程失败（ENOMEM/EAGAIN）
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/msm_drv.c:688-692`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		kthread_init_work(&priv->thread_priority_work,
  				  msm_drm_display_thread_priority_worker);
  		kthread_queue_work(&priv->disp_thread[i].worker, &priv->thread_priority_work);
  		kthread_flush_work(&priv->thread_priority_work);
  ```
- **触发路径与根因**：

  `kthread_run` 创建内核线程失败时返回 `ERR_PTR(-ENOMEM/-EAGAIN)`，不是 `NULL`。此处先执行 `kthread_init_work`（688）、`kthread_queue_work`（690）和 `kthread_flush_work`（691），直到 693 才判断 `IS_ERR`。event_thread（703-720）与 pp_event_thread（749-759）完全同病。
  底层证据：`kernel/kthread.c:1183-1186` 的 `kthread_insert_work` 将 work 加入 `worker->work_list`，仅当 `worker->task` 非 NULL 才唤醒；而 `kthread_create` 失败时 `worker->task` 从未设置（NULL）。随后 `kthread_flush_work` 在 `kernel/kthread.c:1353-1364` 发现 `work->node` 非空（刚入队的 work 还在无人消费的链表上），便向同一 worker 再插入 barrier work `fwork`，并在 1364 执行 `wait_for_completion(&fwork.done)`。由于永远不会有线程消费该 worker 队列，`fwork.done` 永不完成，调用线程进入永久不可中断睡眠（D 状态）且持有 DRM/KMS 锁，后续显示操作连带卡死。此外 755-760 pp_event_thread 失败分支直接 `return ret`，没有 `kthread_stop` 前面循环已创建的 per-CRTC disp/event 线程（泄漏运行中的内核线程）。

  **主审补充 / 合入注意事项**：7.3 `kernel/kthread.c:1185` 仅当 `worker->task` 非 NULL 才唤醒，`kthread_flush_work`（:1353-1364）发现 work 入队后插入 barrier 并无条件 `wait_for_completion`，在无消费者线程时永久 D 态睡眠。本补丁把 flush 放进 `else` 分支，并顺带补齐 pp_event 失败时未停前序 disp/event 线程的回滚。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/msm_drv.c
  +++ b/techpack/display/msm/msm_drv.c
  @@ -685,14 +685,14 @@
   			kthread_run(kthread_worker_fn,
   				&priv->disp_thread[i].worker,
   				"crtc_commit:%d", priv->disp_thread[i].crtc_id);
  -		kthread_init_work(&priv->thread_priority_work,
  -				  msm_drm_display_thread_priority_worker);
  -		kthread_queue_work(&priv->disp_thread[i].worker, &priv->thread_priority_work);
  -		kthread_flush_work(&priv->thread_priority_work);
  -
   		if (IS_ERR(priv->disp_thread[i].thread)) {
   			DISP_DEV_ERR(dev, "failed to create crtc_commit kthread\n");
   			priv->disp_thread[i].thread = NULL;
  +		} else {
  +			kthread_init_work(&priv->thread_priority_work,
  +				  msm_drm_display_thread_priority_worker);
  +			kthread_queue_work(&priv->disp_thread[i].worker, &priv->thread_priority_work);
  +			kthread_flush_work(&priv->thread_priority_work);
   		}
   
   		/* initialize event thread */
  @@ -710,14 +710,14 @@
   		 * frame_pending counters beyond 2. This can lead to commit
   		 * failure at crtc commit level.
   		 */
  -		kthread_init_work(&priv->thread_priority_work,
  -				  msm_drm_display_thread_priority_worker);
  -		kthread_queue_work(&priv->event_thread[i].worker, &priv->thread_priority_work);
  -		kthread_flush_work(&priv->thread_priority_work);
  -
   		if (IS_ERR(priv->event_thread[i].thread)) {
   			DISP_DEV_ERR(dev, "failed to create crtc_event kthread\n");
   			priv->event_thread[i].thread = NULL;
  +		} else {
  +			kthread_init_work(&priv->thread_priority_work,
  +				  msm_drm_display_thread_priority_worker);
  +			kthread_queue_work(&priv->event_thread[i].worker, &priv->thread_priority_work);
  +			kthread_flush_work(&priv->thread_priority_work);
   		}
   
   		if ((!priv->disp_thread[i].thread) ||
  @@ -748,16 +748,21 @@
   	kthread_init_worker(&priv->pp_event_worker);
   	priv->pp_event_thread = kthread_run(kthread_worker_fn,
   			&priv->pp_event_worker, "pp_event");
  -	kthread_init_work(&priv->thread_priority_work, msm_drm_display_thread_priority_worker);
  -	kthread_queue_work(&priv->pp_event_worker, &priv->thread_priority_work);
  -	kthread_flush_work(&priv->thread_priority_work);
  -
  -	if (IS_ERR(priv->pp_event_thread)) {
  -		DISP_DEV_ERR(dev, "failed to create pp_event kthread\n");
  -		ret = PTR_ERR(priv->pp_event_thread);
  -		priv->pp_event_thread = NULL;
  -		return ret;
  -	}
  +		if (IS_ERR(priv->pp_event_thread)) {
  +			DISP_DEV_ERR(dev, "failed to create pp_event kthread\n");
  +			ret = PTR_ERR(priv->pp_event_thread);
  +			priv->pp_event_thread = NULL;
  +			for (i = priv->num_crtcs - 1; i >= 0; i--) {
  +				if (priv->disp_thread[i].thread)
  +					kthread_stop(priv->disp_thread[i].thread);
  +				if (priv->event_thread[i].thread)
  +					kthread_stop(priv->event_thread[i].thread);
  +			}
  +			return ret;
  +		}
  +		kthread_init_work(&priv->thread_priority_work, msm_drm_display_thread_priority_worker);
  +		kthread_queue_work(&priv->pp_event_worker, &priv->thread_priority_work);
  +		kthread_flush_work(&priv->thread_priority_work);
   
   	return 0;
   }
  ```

### [MLG-02] P2 Gap 2 — msm_gem_get_iova_locked 失败后将 ERR_PTR 留在 obj->import_attach 字段中

- **原分组候选编号**：`G1-2`
- **精确位置**：`src/ack-7.3/techpack/display/msm/msm_gem.c:477-483`
- **函数 / 所属模块（DSU 实测状态）**：msm_gem_get_iova_locked（msm_drm.ko，DSU 已加载）
- **触发场景**：跨 SMMU 设备重映射/延迟导入时 dma_buf_attach 返回 ERR_PTR
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/msm_gem.c:477-481`，逐字摘自 HEAD 磁盘文件）：
  ```c
  			obj->import_attach = dma_buf_attach(dmabuf, dev);
  			if (IS_ERR(obj->import_attach)) {
  				DRM_ERROR("dma_buf_attach failure, err=%ld\n",
  						PTR_ERR(obj->import_attach));
  				ret = PTR_ERR(obj->import_attach);
  ```
- **触发路径与根因**：

  在跨 SMMU 设备重映射或 `msm_obj->obj_dirty` 分支（450-452 行）中，代码先 `dma_buf_unmap_attachment` + `dma_buf_detach` 释放旧 attachment（473-475），随后 477 直接把 `dma_buf_attach(dmabuf, dev)` 返回值写进结构体字段 `obj->import_attach`，478 `IS_ERR` 命中后 481-482 仅取 `PTR_ERR` 返回，未把字段复位为 NULL 或恢复旧值。
  底层证据：`dma_buf_attach`（`drivers/dma-buf/dma-buf.c:1086-1090`）直接转调 `dma_buf_dynamic_attach`，后者失败返回 `ERR_PTR(-EINVAL)`/`ERR_PTR(-ENOMEM)` 等（`drivers/dma-buf/dma-buf.c:1045,1049,1074`）。因此失败后 `obj->import_attach` 是非 NULL 的非法地址：后续 `msm_gem_delayed_import` 在 `msm_gem.c:1139` 只判 `!obj->import_attach`（ERR_PTR 通过检查），1145 行执行 `attach->dma_map_attrs |= ...` 直接往 `ERR_PTR` 偏移地址写内存；GEM 释放路径 `msm_gem_free_object` 在 `msm_gem.c:890` 同样只判 `if (obj->import_attach)`，904 行调 `drm_prime_gem_destroy`（`drivers/gpu/drm/drm_prime.c:1113-1114`）读取 `attach->dmabuf` 并 `dma_buf_detach`（`dma-buf.c:1104-1108` 的 `WARN_ON` 宏内部即解引用 `attach->dmabuf` 访问 ERR_PTR 地址），触发内核 oops。

  **主审补充 / 合入注意事项**：后续释放路径 `msm_gem_free_object`（`msm_gem.c:890`）只判 `if (obj->import_attach)` 就会在 `drm_prime_gem_destroy` 解引用 ERR_PTR→`attach->dmabuf` 导致 oops/panic；`msm_gem_delayed_import`（:1139）也只判 `!obj->import_attach`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/msm_gem.c
  +++ b/techpack/display/msm/msm_gem.c
  @@ -479,6 +479,7 @@
   				DRM_ERROR("dma_buf_attach failure, err=%ld\n",
   						PTR_ERR(obj->import_attach));
   				ret = PTR_ERR(obj->import_attach);
  +				obj->import_attach = NULL;
   				return ret;
   			}
   			/*
  ```

### [MLG-03] P2 Gap 2 — cam_soc_util_request_platform_resource 用 !ptr 检查 clk_get，吞掉 ERR_PTR（含 -EPROBE_DEFER）后续解引用 panic

- **原分组候选编号**：`G2-1`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_utils/cam_soc_util.c:3046-3052（回滚 :3145-3157）`
- **函数 / 所属模块（DSU 实测状态）**：cam_soc_util_request_platform_resource（camera.ko，DSU 已加载）
- **触发场景**：相机资源 probe 路径（时钟 provider 未就绪返 -EPROBE_DEFER 或时钟名不匹配）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_utils/cam_soc_util.c:3046-3050`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		soc_info->clk[i] = clk_get(soc_info->dev,
  			soc_info->clk_name[i]);
  		if (!soc_info->clk[i]) {
  			CAM_ERR(CAM_UTIL, "get failed for %s",
  				soc_info->clk_name[i]);
  ```
- **触发路径与根因**：

  7.3 `clk_get()`（`drivers/clk/clkdev.c:100-112`）经 `of_clk_get_hw` -> `clk_hw_create_clk`（`drivers/clk/clk.c:4261-4262` 对 `IS_ERR(hw)` 直接 `return ERR_CAST(hw)`）或 `__clk_get_sys` 返回 `ERR_PTR(-ENOENT/-EPROBE_DEFER)`，**永不返回 NULL**。`if (!soc_info->clk[i])` 永远漏判 `ERR_PTR`：若非 shared/aggregate/src 时钟，循环结束后函数在 `:3134` 返回 `rc = 0`（成功），把 `ERR_PTR` 留在 `soc_info->clk[i]`；后续上电 `cam_soc_util_clk_enable`（`:1579`）调用 `clk_prepare_enable(clk)`，或 `cam_soc_util_set_clk_rate`（`:1222`）调用 `clk_get_rate(clk)`。7.3 `clk_prepare`（`drivers/clk/clk.c:1244-1247`）和 `clk_get_rate`（`:2054-2058`）只判 `!clk`，随后直接访问 `clk->core`——对 `-2` 等 `ERR_PTR` 读取地址 `0xfffffffffffffffe` 附近，立即内核 Oops。若在 shared/src 分支进入错误回滚，`clk_put`（`drivers/clk/clk.c:4842`）也会触发 `WARN_ON_ONCE(IS_ERR(clk))`。本组 `camera` 组件在真机 probe，只要任一相机子设备时钟名/DT phandle 查找失败或 `-EPROBE_DEFER`（而非返回干净错误）即触发。

  **主审补充 / 合入注意事项**：主审强调：把 `-EPROBE_DEFER` 正确传回给 probe 可让内核稍后重试，而原代码吞掉后返回 0，后续 `clk_prepare_enable`（7.3 `clk.c` 只判 `!clk`）解引用 `clk->core` 在 `CONFIG_PANIC_ON_OOPS=y` 下必 panic；置 NULL 后再 goto `put_clk` 也避免回滚循环对 ERR_PTR 调 `clk_put`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_utils/cam_soc_util.c
  +++ b/techpack/camera/drivers/cam_utils/cam_soc_util.c
  @@ -3045,11 +3045,13 @@
   	for (i = 0; i < soc_info->num_clk; i++) {
   		soc_info->clk[i] = clk_get(soc_info->dev,
   			soc_info->clk_name[i]);
  -		if (!soc_info->clk[i]) {
  +		if (IS_ERR_OR_NULL(soc_info->clk[i])) {
   			CAM_ERR(CAM_UTIL, "get failed for %s",
   				soc_info->clk_name[i]);
  -			rc = -ENOENT;
  +			rc = IS_ERR(soc_info->clk[i]) ? PTR_ERR(soc_info->clk[i]) : -ENOENT;
  +			soc_info->clk[i] = NULL;
   			goto put_clk;
  +		}
   		}
   
   		/* Create a wrapper entry if this is a shared clock */
  ```

### [MLG-04] P2 Gap 2 — sensor / eeprom / ois 的 devm_clk_get 用 !ptr 漏判 ERR_PTR

- **原分组候选编号**：`G2-2`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_sensor/cam_sensor_soc.c:297（另 cam_eeprom_soc.c:374、cam_ois_soc.c:77）`
- **函数 / 所属模块（DSU 实测状态）**：cam_sensor_parse_dt / cam_eeprom_parse_dt / cam_ois_get_dt_data（camera.ko，DSU 已加载）
- **触发场景**：相机 sensor/eeprom/ois probe 时钟查询失败或 -EPROBE_DEFER
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_sensor/cam_sensor_soc.c:297-301`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		soc_info->clk[i] = devm_clk_get(soc_info->dev,
  					soc_info->clk_name[i]);
  		if (!soc_info->clk[i]) {
  			CAM_ERR(CAM_SENSOR, "get failed for %s",
  				 soc_info->clk_name[i]);
  ```
- **触发路径与根因**：

  三处结构完全相同。7.3 `devm_clk_get`（`drivers/clk/clk-devres.c:63-66` -> `:31-39`）在 `devres_alloc` 失败或底层 `clk_get` 返回 `IS_ERR` 时返回 `ERR_PTR`，从不返回 `NULL`。`if (!soc_info->clk[i])` 漏判后，三处函数均继续执行并返回成功，`soc_info->clk[i]` 中保留 `ERR_PTR`（尤其是 `clk_get` 可返回 `-EPROBE_DEFER`，这里会把 `-EPROBE_DEFER` 吞掉并把 probe 伪装成成功）。liuqin 厂商相机 DT 中 `cam_eeprom0` / `cam-sensor0` 均为 `status = "okay"`（`arch/arm64/boot/dts/qcom/sm8475-liuqin-camera-vendor.dtsi:539,571`）；一旦某时钟查找失败（例如时钟名/索引与主线路 camcc 表不匹配或 provider 未就绪），后续 `cam_sensor_core_power_up` 走 `cam_soc_util_clk_enable` -> `clk_prepare_enable` / `clk_get_rate` 访问 `clk->core`（`drivers/clk/clk.c:1247,2058`）空指针页错误。

  **主审补充 / 合入注意事项**：三处 `devm_clk_get` 均永不返回 NULL（失败返 `ERR_PTR`），原 `!clk` 把 `-EPROBE_DEFER` 等错误吞成成功；改为 `IS_ERR_OR_NULL` 并透传 `PTR_ERR`，同时与原 `regulator` 循环使用 `IS_ERR_OR_NULL` 的风格一致。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_sensor_module/cam_sensor/cam_sensor_soc.c
  +++ b/techpack/camera/drivers/cam_sensor_module/cam_sensor/cam_sensor_soc.c
  @@ -296,11 +296,12 @@
   	for (i = 0; i < soc_info->num_clk; i++) {
   		soc_info->clk[i] = devm_clk_get(soc_info->dev,
   					soc_info->clk_name[i]);
  -		if (!soc_info->clk[i]) {
  +		if (IS_ERR_OR_NULL(soc_info->clk[i])) {
   			CAM_ERR(CAM_SENSOR, "get failed for %s",
   				 soc_info->clk_name[i]);
  -			rc = -ENOENT;
  -			return rc;
  +			rc = IS_ERR(soc_info->clk[i]) ? PTR_ERR(soc_info->clk[i]) : -ENOENT;
  +			return rc;
  +		}
   		}
   	}
   	/* Initialize regulators to default parameters */
  
  --- a/techpack/camera/drivers/cam_sensor_module/cam_eeprom/cam_eeprom_soc.c
  +++ b/techpack/camera/drivers/cam_sensor_module/cam_eeprom/cam_eeprom_soc.c
  @@ -373,11 +373,13 @@
   	for (i = 0; i < soc_info->num_clk; i++) {
   		soc_info->clk[i] = devm_clk_get(soc_info->dev,
   			soc_info->clk_name[i]);
  -		if (!soc_info->clk[i]) {
  +		if (IS_ERR_OR_NULL(soc_info->clk[i])) {
  +			if (IS_ERR(soc_info->clk[i])) rc = PTR_ERR(soc_info->clk[i]);
  +			else rc = -ENOENT;
   			CAM_ERR(CAM_EEPROM, "get failed for %s",
  -				soc_info->clk_name[i]);
  -			rc = -ENOENT;
  +				 soc_info->clk_name[i]);
   			return rc;
  +		}
   		}
   	}
   
  
  --- a/techpack/camera/drivers/cam_sensor_module/cam_ois/cam_ois_soc.c
  +++ b/techpack/camera/drivers/cam_sensor_module/cam_ois/cam_ois_soc.c
  @@ -76,11 +76,12 @@
   	for (i = 0; i < soc_info->num_clk; i++) {
   		soc_info->clk[i] = devm_clk_get(soc_info->dev,
   			soc_info->clk_name[i]);
  -		if (!soc_info->clk[i]) {
  +		if (IS_ERR_OR_NULL(soc_info->clk[i])) {
  +			rc = IS_ERR(soc_info->clk[i]) ? PTR_ERR(soc_info->clk[i]) : -ENOENT;
   			CAM_ERR(CAM_SENSOR, "get failed for %s",
  -				soc_info->clk_name[i]);
  -			rc = -ENOENT;
  +				 soc_info->clk_name[i]);
   			return rc;
  +		}
   		}
   	}
   
  ```

### [MLG-05] P2 Gap 2 — sensors_ssc probe 对 class_create 返回值只判 NULL，ERR_PTR 漏判后继续传给 device_create 解引用

- **原分组候选编号**：`G6-1`
- **精确位置**：`src/ack-7.3/drivers/soc/qcom/sensors_ssc.c:395-399`
- **函数 / 所属模块（DSU 实测状态）**：sensors_ssc_probe（sensors_ssc 模块，DSU 已 probe，本条针对失败回滚路径）
- **触发场景**：class_create 失败（类名重复 -EEXIST 或 ENOMEM）时
- **关键源码摘录**（`src/ack-7.3/drivers/soc/qcom/sensors_ssc.c:395-399`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	sns_ctl.dev_class = class_create(CLASS_NAME);
  	if (sns_ctl.dev_class == NULL) {
  		pr_err("%s: class_create fail.\n", __func__);
  		goto res_err;
  	}
  ```
- **触发路径与根因**：

  调用链：`sensors_ssc_probe` → `class_create(CLASS_NAME)`（:395）→ `device_create(sns_ctl.dev_class, ...)`（:407）→ 失败/卸载时 `class_destroy(sns_ctl.dev_class)`（:440/:453）。
    - API 返回约定证据：内核 7.3 中 `class_create` 定义于 `src/ack-7.3/drivers/base/class.c:266-289`，失败路径 `error:` 在 **:288** 返回 `ERR_PTR(retval)`（如 `-ENOMEM` 或类名重复 `-EEXIST`），**永远不会返回 `NULL`**。
    - 根因：驱动用 `if (sns_ctl.dev_class == NULL)` 检查。一旦 `class_create` 返回 `ERR_PTR`，判断为假继续往下执行，把非法指针（如 `0xfffffffffffffff4`）作为 `struct class *` 传入 `device_create`（:407）和回滚 `class_destroy`（:440），触发内核 Oops/非法地址解引用。
    - 关联问题（在 G6-3 中一并处理）：走到 `res_err` 时 probe 已执行过 `slpi_loader_init_sysfs`（:388），`/sys/kernel/boot_slpi` 仍未清理。

  **主审补充 / 合入注意事项**：7.3 `drivers/base/class.c:266-288` `class_create` 失败返回 `ERR_PTR(retval)` 永不返回 NULL。漏判后 `device_create(sns_ctl.dev_class=ERR_PTR,...)`（:407）和 `class_destroy` 会解引用错误地址。置 NULL 后跳 `res_err`（若同时合入 G6-3 的 `res_err` 调 `slpi_loader_remove` 亦可安全执行，因 `slpi_loader_remove` 只操作 sysfs/rproc 不碰 dev_class）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/soc/qcom/sensors_ssc.c
  +++ b/drivers/soc/qcom/sensors_ssc.c
  @@ -393,8 +393,9 @@
   	}
   
   	sns_ctl.dev_class = class_create(CLASS_NAME);
  -	if (sns_ctl.dev_class == NULL) {
  +	if (IS_ERR(sns_ctl.dev_class)) {
   		pr_err("%s: class_create fail.\n", __func__);
  +		sns_ctl.dev_class = NULL;
   		goto res_err;
   	}
   
  ```

### [MLG-06] P3 Gap 2 — cam_res_mgr_shared_pinctrl_init 查 suspend pinctrl state 后误检查 .active 字段

- **原分组候选编号**：`G2-3`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_res_mgr/cam_res_mgr.c:742-749`
- **函数 / 所属模块（DSU 实测状态）**：cam_res_mgr_shared_pinctrl_init（camera.ko）
- **触发场景**：共享 pinctrl 的 suspend state 查找失败但 active 成功时（probe/配置错误路径）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_res_mgr/cam_res_mgr.c:742-746`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		cam_res->pctrl_res[i].suspend =
  			pinctrl_lookup_state(cam_res->pinctrl,
  			pctrl_suspend);
  		if (IS_ERR_OR_NULL(cam_res->pctrl_res[i].active)) {
  			CAM_ERR(CAM_RES,
  ```
- **触发路径与根因**：

  第 745 行复制粘贴错误：刚给 `.suspend` 赋值，却检查前面已验证过非 `ERR` 的 `.active`（第 737 行已通过检查）。当 `pinctrl_lookup_state(..., pctrl_suspend)` 返回 `ERR_PTR`（如某个设备缺少对应 `_suspend` pinctrl state）时，代码继续把 `pstatus` 置为 `PINCTRL_STATUS_GOT` 并在第 753 行置全局 `PINCTRL_STATUS_GOT`。之后共享 GPIO 释放路径 `cam_res_mgr_gpio_free`（`:638`）-> `cam_res_mgr_shared_pinctrl_select_state(idx, false)`（`:379-380`）把 `cam_res->pctrl_res[idx].suspend` 传给 `pinctrl_select_state`。7.3 `pinctrl_select_state`（`drivers/pinctrl/core.c:1422-1427`）不检查 `IS_ERR(state)`，`pinctrl_commit_state` 在 `:1342` 直接 `list_for_each_entry(setting, &state->settings, node)`，解引用 `ERR_PTR` 地址导致内核 Oops。注：当前 liuqin DT（`sm8475-liuqin-camera-vendor.dtsi:2092-2094`）提供了 `"cam_wide_suspend"`，故本条在现有 DT 下为潜在缺陷（定 P3），一旦 pinctrl 映射解析失败即触发。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_sensor_module/cam_res_mgr/cam_res_mgr.c
  +++ b/techpack/camera/drivers/cam_sensor_module/cam_res_mgr/cam_res_mgr.c
  @@ -742,10 +742,11 @@
   		cam_res->pctrl_res[i].suspend =
   			pinctrl_lookup_state(cam_res->pinctrl,
   			pctrl_suspend);
  -		if (IS_ERR_OR_NULL(cam_res->pctrl_res[i].active)) {
  +		if (IS_ERR_OR_NULL(cam_res->pctrl_res[i].suspend)) {
   			CAM_ERR(CAM_RES,
  -				"Failed to get the active state pinctrl handle");
  +				"Failed to get the suspend state pinctrl handle");
   			return -EINVAL;
  +		}
   		}
   		cam_res->pctrl_res[i].pstatus = PINCTRL_STATUS_GOT;
   	}
  ```

### [MLG-07] P3 Gap 2 — cam_virtual_cdm_probe 未检查 alloc_workqueue 返回 NULL，probe 成功后 queue_work 解引用空 workqueue

- **原分组候选编号**：`G2-4`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_cdm/cam_cdm_virtual_core.c:301-305（queue_work 调用 :196）`
- **函数 / 所属模块（DSU 实测状态）**：cam_virtual_cdm_probe（camera.ko）
- **触发场景**：probe 时 alloc_workqueue OOM 返回 NULL 后仍注册并返回成功，后续提交 CDM 命令时
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_cdm/cam_cdm_virtual_core.c:301-304`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	cdm_core->work_queue = alloc_workqueue(cdm_core->name,
  		WQ_UNBOUND | WQ_MEM_RECLAIM | WQ_SYSFS,
  		CAM_CDM_INFLIGHT_WORKS);
  	cdm_core->ops = NULL;
  ```
- **触发路径与根因**：

  7.3 `alloc_workqueue` 失败返回 `NULL` 而非 `ERR_PTR`（BRIEF 亦点名）。这里 `work_queue` 赋值后没有任何非空检查，CPAS 注册和接口注册成功后 `:333` 返回 0。若 probe 时内存不足返回 NULL，`cdm_core->work_queue` 保持 NULL；之后 CDM 提交命令走到 `cam_virtual_cdm_submit_bl` 的 `queue_work(core->work_queue, &payload->work)`（`:196`），进入 `queue_work_on` -> `__queue_work` 后在 `kernel/workqueue.c:2341` 第一处语句即读 `wq->flags`，NULL 指针解引用。若 CPAS/接口注册碰巧失败进入 `:338-339`，`flush_workqueue`/`destroy_workqueue` 同样面对 NULL 指针风险。

  **主审补充 / 合入注意事项**：主审提醒：:297 函数持有 `mutex_lock(&cdm_hw->hw_mutex)`，上面提前 return 前补了 `mutex_unlock`，避免 mutex 死锁。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_cdm/cam_cdm_virtual_core.c
  +++ b/techpack/camera/drivers/cam_cdm/cam_cdm_virtual_core.c
  @@ -301,8 +301,11 @@
   	cdm_core->work_queue = alloc_workqueue(cdm_core->name,
   		WQ_UNBOUND | WQ_MEM_RECLAIM | WQ_SYSFS,
   		CAM_CDM_INFLIGHT_WORKS);
  +	if (!cdm_core->work_queue) {
  +		mutex_unlock(&cdm_hw->hw_mutex);
  +		return -ENOMEM;
  +	}
   	cdm_core->ops = NULL;
  -
   	cpas_parms.cam_cpas_client_cb = cam_cdm_cpas_cb;
   	cpas_parms.cell_index = cdm_hw->soc_info.index;
   	cpas_parms.dev = &pdev->dev;
  ```

### [MLG-08] P3 Gap 2 — cvp_fence_thread_start 对 kthread_run 返回值用 if (!thread) 漏判 ERR_PTR

- **原分组候选编号**：`G3-9`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/msm_cvp.c:1096-1101`
- **函数 / 所属模块（DSU 实测状态）**：cvp_fence_thread_start（msm-eva.ko，DSU lsmod 已加载）
- **触发场景**：session 启动创建 fence 内核线程失败（ENOMEM/EAGAIN）时
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/msm_cvp.c:1096-1100`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		thread = kthread_run(cvp_fence_thread, inst, tname);
  		if (!thread) {
  			dprintk(CVP_ERR, "%s create %s fail", __func__, tname);
  			rc = -ECHILD;
  			goto exit;
  ```
- **触发路径与根因**：

  会话启动创建 `inst->prop.fthread_nr` 个 fence 线程时，`kthread_create` 分配失败返回 `ERR_PTR(-ENOMEM)`。7.3 中 `kthread_run` 宏定义于 `include/linux/kthread.h:69-76`，注释明确 `Returns the kthread or ERR_PTR(-ENOMEM)`，失败时返回 `ERR_PTR` 而非 `NULL`。此处 `if (!thread)` 对 `ERR_PTR` 求值为假，导致失败分支不执行，`cvp_fence_thread_start` 返回 `0`（成功），但 fence 处理线程数少于 `fthread_nr`（甚至为 0），后续 fence 队列处理不完整、会话挂起或 fence 超时；错误回滚 `if (rc)`（L1110）也不会触发。

  **主审补充 / 合入注意事项**：`kthread_run` 失败返回 `ERR_PTR` 不返回 NULL；漏判后返回成功并把队列置 `QUEUE_START`（:1104-1107），fence 线程缺失导致会话 fence 挂起直到超时。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/msm_cvp.c
  +++ b/techpack/eva/msm/eva/msm_cvp.c
  @@ -1094,9 +1094,9 @@
   
   		snprintf(tname, sizeof(tname), "fthread_%d", tnum++);
   		thread = kthread_run(cvp_fence_thread, inst, tname);
  -		if (!thread) {
  +		if (IS_ERR(thread)) {
  +			rc = PTR_ERR(thread);
   			dprintk(CVP_ERR, "%s create %s fail", __func__, tname);
  -			rc = -ECHILD;
   			goto exit;
   		}
   	}
  ```

### [MLG-09] P3 Gap 2 — cs35l41 未判空 create_singlethread_workqueue 返回值（ramp_wq），OOM 时后续 queue_work 解引用 NULL

- **原分组候选编号**：`G4-01`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/cs35l41/cs35l41.c:4013-4015`
- **函数 / 所属模块（DSU 实测状态）**：cs35l41 初始化（cs35l41_dlkm，DSU lsmod 已加载）
- **触发场景**：创建 ramp_wq OOM 失败后仍继续 probe 并返回成功
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/cs35l41/cs35l41.c:4013-4015`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	cs35l41->vol_ctl.ramp_wq =
  		create_singlethread_workqueue("cs35l41_ramp");
  	INIT_WORK(&cs35l41->vol_ctl.ramp_work, cs35l41_vol_ramp);
  ```
- **触发路径与根因**：

  create_singlethread_workqueue 底层为 alloc_workqueue，分配失败返回 NULL 而非 ERR_PTR。cs35l41.c:4013-4014 创建 ramp_wq 后无任何判空，紧接着 :4015 就初始化 ramp_work，而随后的音量斜坡控制路径（cs35l41.c:1024、:1374、:2137）直接 queue_work 到该指针，:990 也会 flush_workqueue(ramp_wq)；remove（:4185）更是无条件 destroy_workqueue(cs35l41->vol_ctl.ramp_wq)。对比同文件 :4132-4136 对另一个 cs35l41->wq 明确做了 `if (... == NULL)` 判空并返回 -ENOMEM，唯独漏掉 ramp_wq。底层证据：kernel/workqueue.c:2499-2510 queue_work_on 调 __queue_work，后者在 :2341 直接读取 `wq->flags`；kernel/workqueue.c:6151-6163 destroy_workqueue 在 :6160 进入 workqueue_sysfs_unregister（:7775 读 `wq->wq_dev`）并在 :6163 `mutex_lock(&wq->mutex)`。因此一旦 probe 阶段创建 workqueue 遇到 OOM 返回 NULL，后续 probe 内 ramp 流程或 remove/unbind（i2c cs35l41 驱动未设 suppress_bind_attrs，:123-132）立即空指针 Oops。因触发前提是 OOM，定为 P3。

  **主审补充 / 合入注意事项**：合入前核对本函数在 :4013 之前是否已申请需回滚的资源（如 devres regulator 由框架自动回滚；若有非 devm 资源，goto 既有错误标签代替裸 `return -ENOMEM`）。同文件另一 workqueue `cs35l41->wq` 在 :4132-4136 有判空可参照。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/cs35l41/cs35l41.c
  +++ b/techpack/audio/asoc/codecs/cs35l41/cs35l41.c
  @@ -4012,6 +4012,8 @@
   	cs35l41->vol_ctl.prev_active_dev = CS35L41_OUTPUT_DEV_SPK;
   	cs35l41->vol_ctl.ramp_wq =
   		create_singlethread_workqueue("cs35l41_ramp");
  +	if (!cs35l41->vol_ctl.ramp_wq)
  +		return -ENOMEM;
   	INIT_WORK(&cs35l41->vol_ctl.ramp_work, cs35l41_vol_ramp);
   
   	ret = devm_request_threaded_irq(cs35l41->dev, cs35l41->irq, NULL,
  ```

### [MLG-10] P3 Gap 2 — wcd_mbhc_init 先 goto 后写 ret = PTR_ERR，失败返回 0 并残留 ERR_PTR extdev 与已释放 IRQ/已销毁锁

- **原分组候选编号**：`G4-02`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/wcd-mbhc-v2.c:2196-2199（返回 :2235）`
- **函数 / 所属模块（DSU 实测状态）**：wcd_mbhc_init（mbhc_dlkm / wcd938x_dlkm，DSU 已加载）
- **触发场景**：devm_extcon_dev_allocate 失败（-ENOMEM）时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/wcd-mbhc-v2.c:2196-2199`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		if (IS_ERR(mbhc->extdev)) {
  			goto err_ext_dev;
  			ret = PTR_ERR(mbhc->extdev);
  		}
  ```
- **触发路径与根因**：

  devm_extcon_dev_allocate 返回 struct extcon_dev * 或 ERR_PTR(-ENOMEM)（drivers/extcon/devres.c:65-78，:72 直接 `return ERR_PTR(-ENOMEM)`）。此处进入分支前最后一次 request_irq 已在 :2187 `if (ret)` 检查为 0，且 :2187-2196 之间无其他 ret 赋值，因此 ret 必为 0。但 :2197 先 `goto err_ext_dev`，:2198 `ret = PTR_ERR(mbhc->extdev)` 永远执行不到，跳转至 :2210-2235 释放刚申请成功的全部 7 个中断、注销 notifier、destroy `codec_resource_lock`，最后在 :2235 `return ret` 返回 **0（成功）**。调用方 wcd938x-mbhc.c:1098-1105 `if (ret)` 认为 MBHC 初始化成功继续 probe（wcd938x.c:4038），导致声卡带着已释放的 IRQ、已销毁的 mutex 运行；同时 `mbhc->extdev` 保留为 ERR_PTR 而非 NULL，若后续重试 `wcd_mbhc_init`，:2192 `if (!mbhc->extdev)` 因非 NULL 跳过分配，直接拿 ERR_PTR 调 devm_extcon_dev_register（drivers/extcon/devres.c:127 -> extcon_dev_register），在 drivers/extcon/extcon.c:1251 `edev->supported_cable` 对负地址解引用直接 Oops。另若失败后走 wcd938x-mbhc.c:1142 `wcd_mbhc_deinit`（:2243-2254）会对已 free 的 7 个 IRQ 二次 free_irq。触发条件为分配 extdev 时 OOM，定为 P3。

  **主审补充 / 合入注意事项**：原代码先 `goto err_ext_dev` 导致下一行 `ret = PTR_ERR` 永远执行不到；进入分支前最后一次 request_irq 已使 `ret=0`，于是回滚释放 7 个 IRQ、注销 notifier、`mutex_destroy` 后 `return 0` 假成功，且 `mbhc->extdev` 留着 ERR_PTR。上方补丁保存错误码并把字段清 NULL。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/wcd-mbhc-v2.c
  +++ b/techpack/audio/asoc/codecs/wcd-mbhc-v2.c
  @@ -2194,8 +2194,9 @@
   			devm_extcon_dev_allocate(component->dev,
   				mbhc_ext_dev_supported_table);
   		if (IS_ERR(mbhc->extdev)) {
  +			ret = PTR_ERR(mbhc->extdev);
  +			mbhc->extdev = NULL;
   			goto err_ext_dev;
  -			ret = PTR_ERR(mbhc->extdev);
   		}
   		ret = devm_extcon_dev_register(component->dev, mbhc->extdev);
   		if (ret) {
  ```

### [MLG-11] P3 Gap 2 — btpower_init 用 == NULL 判断 device_create（返回 ERR_PTR），失败时漏回滚并返回 0 导致 /dev/btpower 缺失

- **原分组候选编号**：`G5-1`
- **精确位置**：`src/ack-7.3/drivers/bluetooth/btpower.c:1370-1375`
- **函数 / 所属模块（DSU 实测状态）**：btpower_init（内置 =y，DSU 当前已成功创建设备节点，修复针对异常分支）
- **触发场景**：启动时 device_create 失败（ENOMEM 或 sysfs 名称冲突）
- **关键源码摘录**（`src/ack-7.3/drivers/bluetooth/btpower.c:1370-1374`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (device_create(bt_class, NULL, MKDEV(bt_major, 0),
  		NULL, "btpower") == NULL) {
  		pr_err("%s: failed to allocate char dev\n", __func__);
  		goto device_err;
  	}
  ```
- **触发路径与根因**：

  `btpower_init` -> `device_create()`。mainline `device_create` 在失败时返回 `ERR_PTR` 而非 `NULL`：文档注释明确写 “Returns &struct device pointer on success, or ERR_PTR() on error”（`src/ack-7.3/drivers/base/core.c:4490`），底层 `device_create_groups_vargs` 错误分支执行 `put_device(dev); return ERR_PTR(retval);`（`drivers/base/core.c:4466-4468`），`device_create` 原样透传（`drivers/base/core.c:4499-4502`）。当 `device_create` 失败返回 `ERR_PTR`（如 `-ENOMEM` 或 sysfs 冲突）时，`== NULL` 为假，直接走到 `return 0`（`:1375`）：跳过 `device_err` 处已有的 `class_destroy`/`unregister_chrdev`/`platform_driver_unregister` 回滚，init 却报告成功，且 `/dev/btpower` 字符设备节点未创建，QTI BT HAL 后续无法 open `/dev/btpower` 对 combo 芯片做上电时序控制。

  **主审补充 / 合入注意事项**：`device_create`（`drivers/base/core.c`）失败返回 `ERR_PTR`，返回指针未被存储所以无 ERR_PTR 解引用，但 `== NULL` 为假导致跳过 `device_err` 的 `class_destroy`/`unregister_chrdev`/`platform_driver_unregister` 回滚并 `return 0`，QTI BT 上电控制节点缺失。若要精确透传错误码可用临时变量接返回值再 `IS_ERR`/`PTR_ERR`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/bluetooth/btpower.c
  +++ b/drivers/bluetooth/btpower.c
  @@ -1367,10 +1367,11 @@
   	}
   
   
  -	if (device_create(bt_class, NULL, MKDEV(bt_major, 0),
  -		NULL, "btpower") == NULL) {
  -		pr_err("%s: failed to allocate char dev\n", __func__);
  -		goto device_err;
  +		if (IS_ERR(device_create(bt_class, NULL, MKDEV(bt_major, 0),
  +			NULL, "btpower"))) {
  +			pr_err("%s: failed to allocate char dev\n", __func__);
  +			goto device_err;
  +		}
   	}
   	return 0;
   
  ```

---

## Gap 3：悬空 / 未初始化 work、timer 与退出漏取消（确认 24 条）

### [MLG-12] P2 Gap 3 — synx_exit 未销毁/排空 work_queue 即 kfree(synx_dev)（另 IPC lite 回调无注销接口）

- **原分组候选编号**：`G2-5`
- **精确位置**：`src/ack-7.3/drivers/media/platform/msm/synx/synx.c:1936-1955（work_queue 创建 :1905）`
- **函数 / 所属模块（DSU 实测状态）**：synx_exit（synx_driver.ko，DSU lsmod Used by=2 被 camera/msm_eva 引用）
- **触发场景**：需先卸载 camera/msm_eva 再 rmmod synx_driver（rmmod 受限但代码路径确实未清理 workqueue）
- **关键源码摘录**（`src/ack-7.3/drivers/media/platform/msm/synx/synx.c:1952-1955`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	}
  	mutex_destroy(&synx_dev->dev_table_lock);
  	mutex_destroy(&synx_dev->error_lock);
  	kfree(synx_dev);
  ```
- **触发路径与根因**：

  1. `synx_init` 在 `synx.c:1905` 创建 `synx_dev->work_queue` 并在多处投递工作（`:347` `synx_ipc_signal`、`:563`/`:656` `synx_util_cb_dispatch`、`:1872` `synx_ipc_signal_handler`，以及 `synx_util.c:1192` `synx_client_cleanup`）。但 `synx_exit` 完全没有 `cancel_work_sync` / `flush_workqueue` / `destroy_workqueue`，直接 `kfree(synx_dev)`（`:1955`）。未执行的工作在卸载后运行模块 text 中的回调（执行后代码段已释放 -> 跳到已释放模块内存），若读取 `synx_dev` 则 UAF；即使没有排队工作，`work_queue` 结构体本身也永久泄漏。
    2. `synx_init:1920` 通过 `ipc_lite_register_client(synx_ipc_callback, NULL)` 把 `synx_ipc_callback`（`synx.c` 内模块函数）存入 `qcom_ipc_lite` 的全局 `ipc_client.callback`（`qcom_ipc_lite.c:26`），且不持有 `synx_driver` 的模块引用。`qcom_ipc_lite.c` 没有任何注销接口，唯一入口 `ipc_lite_register_client` 还在 `:23-24` 拒绝 NULL 回调。`synx_exit` 未清除该指针；卸载 `synx_driver` 而保留 `qcom_ipc_lite`（或卸载窗口期）后，CDSP 经 `ipcliteglink-apps-dsp` rpmsg 通道发来消息时，`ipc_lite_rpmsg_callback` 在 `:59-61` 调用 `ipc_client.callback` -> 跳入已卸载 `synx_driver` 的代码并访问已释放的 `synx_dev->work_queue`（`synx.c:1872`），造成确定性 UAF / 指令取指崩溃。

  **主审补充 / 合入注意事项**：`destroy_workqueue` 会先排空已排队 work 再销毁队列，消除卸载后跳模块代码段/访问 `synx_dev` 的窗口（放在 `mutex_destroy` 与 `kfree` 之前）。另 `synx_init:1920` 向 `qcom_ipc_lite` 注册的 `ipc_client.callback`（`qcom_ipc_lite.c:26`）无注销接口且拒绝传 NULL，彻底卸载 `synx_driver` 后 CDSP rpmsg 消息仍可能回调已卸载模块地址——需给 `qcom_ipc_lite` 增加 `unregister_client` 接口或在 synx_exit 里置 NULL 跳过回调，作为配套项列出。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/media/platform/msm/synx/synx.c
  +++ b/drivers/media/platform/msm/synx/synx.c
  @@ -1949,7 +1949,8 @@
   		node) {
   		list_del(&err_node->node);
   		kfree(err_node);
  -	}
  +	if (synx_dev->work_queue)
  +		destroy_workqueue(synx_dev->work_queue);
   	mutex_destroy(&synx_dev->dev_table_lock);
   	mutex_destroy(&synx_dev->error_lock);
   	kfree(synx_dev);
  ```

### [MLG-13] P2 Gap 3 — cvp_iris_hfi_delete_device 先 mutex_destroy/destroy_workqueue 后 free_irq，且忽略传入的 device 参数

- **原分组候选编号**：`G3-2`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:4745-4756`
- **函数 / 所属模块（DSU 实测状态）**：cvp_iris_hfi_delete_device（msm-eva.ko）
- **触发场景**：需 rmmod/unbind 或 deinit 释放路径
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:4752-4756`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	mutex_destroy(&dev->lock);
  	destroy_workqueue(dev->cvp_workq);
  	destroy_workqueue(dev->iris_pm_workq);
  	free_irq(dev->cvp_hal_data->irq, dev);
  	iounmap(dev->cvp_hal_data->register_base);
  ```
- **触发路径与根因**：

  `msm_eva` 模块卸载/unbind 走 `cvp_hfi_deinitialize`（`cvp_core_hfi.c:48`）调用本函数。硬中断 handler `iris_hfi_isr`（`cvp_hfi.c:3077-3084`）执行 `disable_irq_nosync(irq); queue_work(device->cvp_workq, &iris_hfi_work);`。在 L4753 `destroy_workqueue(dev->cvp_workq)` 与 L4755 `free_irq` 之间，`dev->cvp_workq` 指针未置 NULL，IRQ 线此前在运行态可被重新 `enable_irq`（`cvp_hfi.c:3067/3927`），一旦中断触发，ISR 对已销毁的 workqueue 调 `queue_work`（写已释放的 `workqueue_struct` 链表/plist 节点）造成内核 UAF/oops。此外 L4752 先 `mutex_destroy(&dev->lock)`，而 work handler `iris_hfi_core_work_handler` 在 `cvp_hfi.c:3009` 调用 `mutex_lock(&device->lock)`，若在途 work 尚未结束或此后运行即操作已销毁 mutex。

  **主审补充 / 合入注意事项**：最小修复只调整顺序（见上方 diff）：先 `free_irq` 阻止 ISR 继续向 `cvp_workq` 投递，再 destroy mutex/workqueue。另注意 :4745 忽略了参数 `device` 而硬取 `cvp_driver->cores` 首元素，多核/二次调用场景建议改为使用传入的 `device`（作为 HFI 子设备释放路径一并核对）。G3-3 的 `iounmap` 问题独立修。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/cvp_hfi.c
  +++ b/techpack/eva/msm/eva/cvp_hfi.c
  @@ -4749,10 +4749,10 @@
   	if (!dev)
   		return;
   
  +	free_irq(dev->cvp_hal_data->irq, dev);
   	mutex_destroy(&dev->lock);
   	destroy_workqueue(dev->cvp_workq);
   	destroy_workqueue(dev->iris_pm_workq);
  -	free_irq(dev->cvp_hal_data->irq, dev);
   	iounmap(dev->cvp_hal_data->register_base);
   	iounmap(dev->cvp_hal_data->gcc_reg_base);
   	kfree(dev->cvp_hal_data);
  ```

### [MLG-14] P2 Gap 3 — EVA __add_device 在 workqueue 创建失败回滚时漏 free_irq，残留指向已 kfree hdevice 的中断

- **原分组候选编号**：`G3-4`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:4694-4720（request_irq :3131）`
- **函数 / 所属模块（DSU 实测状态）**：__add_device（msm-eva.ko，DSU lsmod 已加载）
- **触发场景**：probe/设备添加时 create_singlethread_workqueue 失败（OOM）回滚路径（无需 rmmod，IRQ 立即残留）
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:4696-4700`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (!hdevice->cvp_workq) {
  		dprintk(CVP_ERR, ": create cvp workq failed\n");
  		goto err_cleanup;
  	}
  ```
- **触发路径与根因**：

  L4684 先调用 `__init_regs_and_interrupts(hdevice, res)`，其内部在 `cvp_hfi.c:3131` 通过非 devm 的 `request_irq(res->irq, iris_hfi_isr, IRQF_TRIGGER_HIGH, "msm_cvp", device)` 成功注册中断（dev_id 为 `hdevice`）。随后 L4694 或 L4701 的 `create_singlethread_workqueue` 任一失败返回 NULL 时 `goto err_cleanup`，L4713-4720 只销毁 workqueue、释放 `response_pkt`/`raw_packet`/`hdevice`，**既没有 `free_irq` 也没有释放 `hal` 或注销 IRQ**。此后硬件/共享 IRQ 触发 `iris_hfi_isr(irq, dev)`，`dev` 指向已 `kfree` 的 `hdevice`，执行 `queue_work(device->cvp_workq, ...)` 访问已释放内存导致 UAF/oops。

  **主审补充 / 合入注意事项**：`__init_regs_and_interrupts`（:3131）用非 devm `request_irq(..., device)` 注册中断，且成功后 :3138 只是 `disable_irq_nosync`（IRQ action 仍在）；`err_cleanup` 原代码直接 `kfree(hdevice)`，硬件/后续 `enable_irq` 触发中断时 ISR 使用已释放的 `dev` 指针。`__init_regs_and_interrupts` 自身失败路径（:4685）不跳 `err_free_irq`，只对 workqueue 创建失败路径跳该标签，确保只 free 已成功 request 的 IRQ。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/cvp_hfi.c
  +++ b/techpack/eva/msm/eva/cvp_hfi.c
  @@ -4695,14 +4695,15 @@
   		"msm_cvp_workerq_iris");
   	if (!hdevice->cvp_workq) {
   		dprintk(CVP_ERR, ": create cvp workq failed\n");
  -		goto err_cleanup;
  +		goto err_free_irq;
   	}
   
   	hdevice->iris_pm_workq = create_singlethread_workqueue(
   			"pm_workerq_iris");
   	if (!hdevice->iris_pm_workq) {
   		dprintk(CVP_ERR, ": create pm workq failed\n");
  -		goto err_cleanup;
  +		goto err_free_irq;
  +	}
   	}
   
   	mutex_init(&hdevice->lock);
  @@ -4710,6 +4711,8 @@
   
   	return hdevice;
   
  +err_free_irq:
  +	free_irq(hdevice->cvp_hal_data->irq, hdevice);
   err_cleanup:
   	if (hdevice->iris_pm_workq)
   		destroy_workqueue(hdevice->iris_pm_workq);
  ```

### [MLG-15] P2 Gap 3 — msm_cvp_remove 及 probe 失败回滚未 cancel_work_sync(&core->ssr_work) 即 kfree(core)

- **原分组候选编号**：`G3-6`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/cvp.c:543（probe 失败 kfree :478，INIT_WORK :151）`
- **函数 / 所属模块（DSU 实测状态）**：msm_cvp_remove（msm-eva.ko）
- **触发场景**：需 rmmod/unbind，或 probe 后期失败回滚且 SSR work 已排队时
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/cvp.c:540-544`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	dev_set_drvdata(&pdev->dev, NULL);
  	mutex_destroy(&core->lock);
  	mutex_destroy(&core->clk_lock);
  	kfree(core);
  }
  ```
- **触发路径与根因**：

  `core->ssr_work` 在 `msm_cvp_initialize_core`（`cvp.c:151`，在 `msm_probe_cvp_device` L345 调用）中 `INIT_WORK`。其调度点为 `msm_cvp_common.c:1297` `schedule_work(&core->ssr_work)`——`schedule_work` 挂在全局 `system_wq` 上，**不是** `core` 或 `device` 的私有 workqueue，因此后续销毁任何私有 workqueue 都不会等待它。该 work 可由真实硬件/固件致命错误路径触发：`cvp_hfi.c:4303` 调用 `msm_cvp_trigger_ssr(core, SSR_ERR_FATAL)`。`msm_cvp_remove`（L522-544）及 probe 失败 `err_fail_sub_device_probe` 路径（`cvp.c:463` 后跳至 L478 `kfree(core)`）全程没有任何 `cancel_work_sync(&core->ssr_work)`。`msm_eva` 为可加载模块，卸载或 unbind 时 `kfree(core)` 且模块代码页被释放后，仍在 pending 或重试循环（`msm_cvp_ssr_handler` L1342-1362 含 `goto send_again` 与 `usleep_range`）中的 work 会读写已释放 `core` 并执行已卸载模块的函数地址，造成 UAF 代码执行。回调内部还使用 `core->lock`（`msm_cvp_common.c:1343`），而 remove 在 L541 已 `mutex_destroy(&core->lock)`。

  **主审补充 / 合入注意事项**：`core->ssr_work`（`msm_cvp_common.c:1297` `schedule_work`）挂在全局 `system_wq` 上，私有 workqueue 销毁管不到它；回调含重试循环与 `usleep_range` 且拿 `core->lock`。probe 失败路径（:477 前 `INIT_WORK` 于 :151 已执行）同样需要 cancel（本补丁已包含两处）。与 G3-1 同函数但根因独立，可分开或同批合入。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/cvp.c
  +++ b/techpack/eva/msm/eva/cvp.c
  @@ -475,6 +475,7 @@
   	sysfs_remove_group(&pdev->dev.kobj, &msm_cvp_core_attr_group);
   err_core_init:
   	dev_set_drvdata(&pdev->dev, NULL);
  +	cancel_work_sync(&core->ssr_work);
   	kfree(core);
   	return rc;
   }
  @@ -538,6 +539,7 @@
   	msm_cvp_free_platform_resources(&core->resources);
   	sysfs_remove_group(&pdev->dev.kobj, &msm_cvp_core_attr_group);
   	dev_set_drvdata(&pdev->dev, NULL);
  +	cancel_work_sync(&core->ssr_work);
   	mutex_destroy(&core->lock);
   	mutex_destroy(&core->clk_lock);
   	kfree(core);
  ```

### [MLG-16] P2 Gap 3 — kgsl_device_platform_remove 用非同步 timer_delete 且未取消 lockless_workqueue 上的 work_period_ws

- **原分组候选编号**：`G3-8`
- **精确位置**：`src/ack-7.3/drivers/gpu/msm/kgsl.c:5194-5201（timer_setup :5176，自重启回调 :1099）`
- **函数 / 所属模块（DSU 实测状态）**：kgsl_device_platform_remove（内置 KGSL，桌面活跃）
- **触发场景**：adreno_unbind 或 probe 失败回滚路径（`CONFIG_QCOM_KGSL=y` 内置不可 rmmod，但探针/解绑回滚可达）
- **关键源码摘录**（`src/ack-7.3/drivers/gpu/msm/kgsl.c:5196-5198`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	timer_delete(&device->work_period_timer);
  
  	if (device->events_wq) {
  ```
- **触发路径与根因**：

  - `work_period_timer` 在 `kgsl.c:5176` `timer_setup`，提交普通绘制命令对象时（`kgsl_drawobj.c:1170`）即被 `mod_timer` 启动，是日常桌面 GPU 负载期间处于活跃状态的定时器。
    - 其回调 `kgsl_work_period_timer`（`kgsl.c:1099-1104`）向**全局** `kgsl_driver.lockless_workqueue` 投递 `device->work_period_ws`；该 work 回调 `_log_gpu_work_events`（`kgsl.c:1031`）访问 `device->work_period_lock`、`device->gpu_period`、`device->flags`，并在 `kgsl.c:1088` 条件满足时重新 `mod_timer(&device->work_period_timer, ...)` 自重启定时器。
    - `timer_delete` 在 7.3 是 `__timer_delete(timer, false)`（`kernel/time/timer.c:1408-1411`），不等待正在其它 CPU 上执行的 timer 回调。本函数既不调用 `timer_delete_sync`，也从不 `cancel_work_sync(&device->work_period_ws)`（L5198 的 `destroy_workqueue(device->events_wq)` 只销毁 `events_wq`，管不到 `lockless_workqueue` 上的 `work_period_ws`）。之后 `adreno_unbind`（`adreno.c:1467` 调用本函数）或 probe 失败回滚（`adreno.c:1310`）返回后，`adreno_dev` 所依附的 devres/设备内存在解绑释放时被回收，仍在执行的 timer/work 回调对已释放 `device` 解引用形成 UAF（且自重启会让 timer 在 remove 后复活）。

  **主审补充 / 合入注意事项**：`work_period_timer` 回调在 `lockless_workqueue`（非本函数的 `events_wq`）投递 `work_period_ws`（`_log_gpu_work_events` 且条件满足时重新 `mod_timer` 自重启），7.3 `timer_delete` 不等执行中的回调，仅销毁 `events_wq` 管不到它。同时先 `timer_delete_sync` 阻止重排再 `cancel_work_sync` 清已投递 work（若 work 内先 mod_timer 再执行到末尾，建议配合状态位或把 cancel_work_sync 后再做一次 timer_delete_sync 更稳妥——上方 3 行最小组合在绝大多数交错下可终止，彻底杜绝可循环 check `device->pwrctrl` 状态或再加一次 `timer_delete_sync`）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/gpu/msm/kgsl.c
  +++ b/drivers/gpu/msm/kgsl.c
  @@ -5193,7 +5193,8 @@
   
   void kgsl_device_platform_remove(struct kgsl_device *device)
   {
  -	timer_delete(&device->work_period_timer);
  +	timer_delete_sync(&device->work_period_timer);
  +	cancel_work_sync(&device->work_period_ws);
   
   	if (device->events_wq) {
   		destroy_workqueue(device->events_wq);
  ```

### [MLG-17] P2 Gap 3 — lpass_cdc_tx_macro_remove 漏取消投到全局 system_freezable_wq 的 tx_hpf_work 延迟任务

- **原分组候选编号**：`G4-03`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-tx-macro.c:3058-3065（入队 :1233-1238，INIT :2877）`
- **函数 / 所属模块（DSU 实测状态）**：lpass_cdc_tx_macro_remove（lpass_cdc_tx_macro_dlkm，DSU lsmod Used by=0，rmmod 不被内核引用计数拦截）
- **触发场景**：需 root rmmod 模块（或设备解绑）且 300ms HPF 延迟任务处于 pending 时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-tx-macro.c:3058-3061`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	for (dai_idx = 0; dai_idx < LPASS_CDC_TX_MACRO_MAX_DAIS; ++dai_idx)
  		cancel_delayed_work_sync(
  				&tx_priv->tx_dec_unmute_work[dai_idx].dwork);
  	pm_runtime_disable(&pdev->dev);
  ```
- **触发路径与根因**：

  tx_priv 在 :2947 由 devm_kzalloc 分配。DAC/ADC DAPM 上电路径（:1233-1238）在 `tx_hpf_work[decimator].hpf_cut_off_freq != CF_MIN_3DB_150HZ` 时，先 `lpass_cdc_tx_macro_wake_enable(tx_priv, 1)`（:1235），再把 `tx_hpf_work[i].dwork` 投到全局 `system_freezable_wq`（INIT_DELAYED_WORK 在 :2877，延时 hpf_delay 为 300ms，宏定义在 :50-51）。回调（:433-445）从 `hpf_work->tx_priv` 取出私有结构体和 `component` 写寄存器（:495-503），并在 :505 调用 `lpass_cdc_tx_macro_wake_enable(tx_priv, 0)`，后者在 :180 对 `tx_priv->wlock` 执行 mutex_lock。remove（:3042-3066）只取消了 `tx_dec_unmute_work[]`（:3058-3060，上面 5 行摘录即铁证），完全没有 cancel `tx_hpf_work[]`，随后 :3063-3064 直接 `mutex_destroy` mclk_lock/wlock，:3065 注销 macro。虽然 platform driver 设了 `suppress_bind_attrs = true`（:3098），但该模块在真机 lsmod 中 Used by = 0，`rmmod lpass_cdc_tx_macro_dlkm` 可直接执行 delete_module 调 remove。投到全局 `system_freezable_wq` 的 work 不会持有所属 .ko 的模块引用：只要 DAPM PRE_PMD 的 cancel_delayed_work_sync（:1274）与本次 rmmod 未撞上，最多 300ms 后回调就会在 remove 返回之后执行——devm `tx_priv` 已被释放、`wlock` 已被 destroy，且回调函数指针指向已卸载模块的代码段，直接造成 use-after-free / 跳转到已释放模块文本崩溃。

  **主审补充 / 合入注意事项**：回调会写寄存器并 `lpass_cdc_tx_macro_wake_enable`（拿 `tx_priv->wlock` mutex），remove 随后 destroy `wlock` 并释放 devm `tx_priv`、卸载模块代码段；投到全局 `system_freezable_wq` 的任务不持模块引用，300ms 内触发即 UAF/跳到已释放模块代码。用 `ARRAY_SIZE` 避免依赖具体宏名。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-tx-macro.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-tx-macro.c
  @@ -3058,6 +3058,8 @@
   	for (dai_idx = 0; dai_idx < LPASS_CDC_TX_MACRO_MAX_DAIS; ++dai_idx)
   		cancel_delayed_work_sync(
   				&tx_priv->tx_dec_unmute_work[dai_idx].dwork);
  +	for (dai_idx = 0; dai_idx < ARRAY_SIZE(tx_priv->tx_hpf_work); ++dai_idx)
  +		cancel_delayed_work_sync(&tx_priv->tx_hpf_work[dai_idx].dwork);
   	pm_runtime_disable(&pdev->dev);
   	pm_runtime_set_suspended(&pdev->dev);
   	mutex_destroy(&tx_priv->mclk_lock);
  ```

### [MLG-18] P2 Gap 3 — lpass_cdc_va_macro_remove 只取消 dec_unmute，漏取消 va_hpf_work 与 va_mute_dwork

- **原分组候选编号**：`G4-04`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c:2801-2807（入队 :1151-1160）`
- **函数 / 所属模块（DSU 实测状态）**：lpass_cdc_va_macro_remove（lpass_cdc_va_macro_dlkm，DSU lsmod Used by=0）
- **触发场景**：需 root rmmod/unbind 且 40/100ms `va_mute_dwork` 或 300ms `va_hpf_work` pending 时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c:2801-2805`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	cancel_delayed_work_sync(
  		&va_priv->va_dec_unmute_work.dwork);
  	pm_runtime_disable(&pdev->dev);
  	pm_runtime_set_suspended(&pdev->dev);
  	lpass_cdc_unregister_macro(&pdev->dev, VA_MACRO);
  ```
- **触发路径与根因**：

  与 TX macro 同源缺陷：VA 上电 PRE_PMU 分支在 :1150/:1157 各调一次 `lpass_cdc_va_macro_wake_enable(va_priv, 1)`，并在 :1151-1153 将 `va_mute_dwork[decimator]`（延时 40/100ms，:53-54/:63）和 :1158-1160 将 `va_hpf_work[decimator]`（延时 300ms，:55-56）投入全局 `system_freezable_wq`（INIT_DELAYED_WORK 分别在 :2349 与 :2342）。虽然 PRE_PMD 路径（:1172/:1199）有取消，但 remove（:2778-2807）如摘录所示仅取消了 `va_dec_unmute_work.dwork`（:2801-2802），对 `va_hpf_work[]` 和 `va_mute_dwork[]` 一个都没取消。两个回调分别解引用 `va_priv->component`（:695-696、:793-795）写寄存器并调 `lpass_cdc_va_macro_wake_enable(va_priv, 0)`（:756、:803），该函数在 :197 锁 `va_priv->wlock`——而 remove 在 :2806-2807 已 destroy mclk_lock/wlock，且 `va_priv` 是 :2564 devm_kzalloc 的内存在 remove 返回后释放。liuqin DT 中 va_macro 节点 enabled（sm8475-liuqin-audio-vendor.dtsi:522-523，无 disabled），模块在真机 lsmod 且 Used by 0（`suppress_bind_attrs=true` 只禁 sysfs unbind，不妨碍 root 执行 `rmmod lpass_cdc_va_macro_dlkm`）。有麦克风采集正在启动/关闭或模块栈重载时，延迟任务可在模块卸载、私有内存释放后触发，访问已释放 `va_priv`、已 destroy 互斥锁乃至已卸载模块代码。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c
  @@ -2798,6 +2798,10 @@
   				va_priv->pdev_child_devices[count]);
   	}
   
  +	for (count = 0; count < ARRAY_SIZE(va_priv->va_hpf_work); count++) {
  +		cancel_delayed_work_sync(&va_priv->va_hpf_work[count].dwork);
  +		cancel_delayed_work_sync(&va_priv->va_mute_dwork[count].dwork);
  +	}
   	cancel_delayed_work_sync(
   		&va_priv->va_dec_unmute_work.dwork);
   	pm_runtime_disable(&pdev->dev);
  ```

### [MLG-19] P2 Gap 3 — cs35l41 remove 未取消全局 workqueue 上的 delta_work 与 boot_work 即拆锁关电

- **原分组候选编号**：`G4-05`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/cs35l41/cs35l41.c:4182-4192`
- **函数 / 所属模块（DSU 实测状态）**：cs35l41_remove（cs35l41_dlkm，DSU lsmod Used by=4）
- **触发场景**：需卸载依赖后 rmmod/unbind（本机 4 颗功放正在使用时，fast_switch 或 DSP preload work 在途）
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/cs35l41/cs35l41.c:4182-4185`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	destroy_workqueue(cs35l41->wq);
  	sysfs_remove_group(&cs35l41->dev->kobj, &cs35l41_attribute_group);
  	mutex_destroy(&cs35l41->hb_lock);
  	destroy_workqueue(cs35l41->vol_ctl.ramp_wq);
  ```
- **触发路径与根因**：

  cs35l41.c:17 定义了 FAST_SWITCH_WORKAROUND。当 `Fast Use Case Switch Enable` 控制把 `cs35l41->fast_switch_en` 置 1（:773）后，切换 delta tuning 文件 kcontrol 的 put（:821-826）在 `!cs35l41->dsp.running` 时执行 `queue_work(system_highpri_wq, &cs35l41->dsp.delta_work)`；`dsp` 是指向 devm 分配 `cs35l41`（cs35l41-i2c.c:72）内嵌结构体的指针，`delta_work` 在 :3404 INIT_WORK。回调 `cs35l41_fast_switch_file_put_work`（:778-801）会在 :786 `wait_for_completion_timeout(&dsp->halo_booted_done, 500ms)` 最长睡眠 500ms，唤醒后仍访问 `cs35l41->dev`（:788）并在 :797 执行 `cs35l41_do_fast_switch(cs35l41)`。另一路更重的 work 是 `dsp->boot_work`：DSP1 Preload DAPM PRE_PMU 在 `halo_booted == false` 时调 `wm_adsp_early_event`（cs35l41.c:236-237），于 wm_adsp.c:3505 `queue_work(system_unbound_wq, &dsp->boot_work)`（INIT_WORK 在 :3766），回调 `wm_adsp_boot_work`（wm_adsp.c:3305-3334）持 `dsp->pwr_lock` 依次 enable_memory/enable_core/wm_adsp_load/setup_algs/load_coeff 下载固件，耗时可达数十至数百毫秒。remove（:4180-4193，见摘录）既没有 `cancel_work_sync(&cs35l41->dsp.delta_work)` 也没有取消 `boot_work`，反而先 :4189 `wm_adsp2_remove`、:4191 关电、:4192 注销 component。`cs35l41_i2c_driver`（cs35l41-i2c.c:123-132）未设 `suppress_bind_attrs`，root 向 `/sys/bus/i2c/drivers/cs35l41/unbind` 写入 BDF 即可绕过模块引用计数直接执行 remove，remove 返回后 devres 立即释放 `cs35l41`，而全局 workqueue 上仍在等待/运行的回调继续访问已释放的 `cs35l41` 与 regmap 造成 UAF。

  **主审补充 / 合入注意事项**：`delta_work` 投到 `system_highpri_wq`（:826）、`boot_work` 投到 `system_unbound_wq`（wm_adsp.c:3505），都不属于 `cs35l41->wq` 私有队列，`destroy_workqueue(cs35l41->wq)` 管不到它们；而 remove 在 :4189 就调 `wm_adsp2_remove`、:4191 关电。放在 `destroy_workqueue(cs35l41->wq)` 附近取消。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/cs35l41/cs35l41.c
  +++ b/techpack/audio/asoc/codecs/cs35l41/cs35l41.c
  @@ -4180,6 +4180,8 @@
   int cs35l41_remove(struct cs35l41_private *cs35l41)
   {
   	destroy_workqueue(cs35l41->wq);
  +	cancel_work_sync(&cs35l41->dsp.delta_work);
  +	cancel_work_sync(&cs35l41->dsp.boot_work);
   	sysfs_remove_group(&cs35l41->dev->kobj, &cs35l41_attribute_group);
   	mutex_destroy(&cs35l41->hb_lock);
   	destroy_workqueue(cs35l41->vol_ctl.ramp_wq);
  ```

### [MLG-20] P2 Gap 3 — swrm_remove 的 if/else-if 链使 swrm->wake_irq 分支永远进不去，漏 free_irq 残留 IRQ 回调

- **原分组候选编号**：`G4-07`
- **精确位置**：`src/ack-7.3/techpack/audio/soc/swr-mstr-ctrl.c:4153-4171（非 devm request_threaded_irq :4569-4579）`
- **函数 / 所属模块（DSU 实测状态）**：swrm_remove（swr_ctrl_dlkm，DSU 已加载）
- **触发场景**：需 unbind/rmmod 模块（liuqin va_swr_master 已注册 swr_master_irq 与 wake_irq）
- **关键源码摘录**（`src/ack-7.3/techpack/audio/soc/swr-mstr-ctrl.c:4168-4171`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		free_irq(swrm->irq, swrm);
  	} else if (swrm->wake_irq > 0) {
  		free_irq(swrm->wake_irq, swrm);
  	}
  ```
- **触发路径与根因**：

  liuqin 真机路径完整可证：DT `va_swr_master`（sm8475-liuqin-audio-vendor.dtsi:534-546）无 status=disabled，配置了 `swr_master_irq`（GIC_SPI 496）与 `swr_wake_irq`（GIC_SPI 520）；va_macro 有 `qcom,is-used-swr-gpio = <1>`（:528），va-macro.c:2743 将 `swr_plat_data.handle_irq/reg_irq` 等留 NULL，使 swr-mstr probe 走 :3939-3949 `swrm->irq = platform_get_irq_byname("swr_master_irq")` 并成功 `request_threaded_irq`，因此 `swrm->irq > 0` 且 `swrm->reg_irq == NULL`。同时 machine_dlkm 的声卡 `qcom,waipio-asoc-snd`（DT :767）绑定 waipio.c，RX_CDC_DMA_RX_0 BE link（waipio.c:744-753，`rx_dma_rx0` 含 `lpass-cdc` 与 `wcd938x_codec`，msm_dailink.h:179-183）`.init = msm_rx_tx_codec_init` 在 waipio.c:1639 调 `lpass_cdc_register_wake_irq(component, false)` -> lpass-cdc.c:1116-1118 调 VA macro `reg_wake_irq` -> va-macro.c:2523-2526 `swrm_wcd_notify(..., SWR_REGISTER_WAKE_IRQ, &ipc_wakeup=0)` -> swr-mstr-ctrl.c:4836-4844 调 `swrm_register_wake_irq`，最终在 :4569-4579 对 `"swr_wake_irq"`（GIC_SPI 520）非 devm `request_threaded_irq(..., swrm_wakeup_interrupt, ...)` 并置 `swrm->wake_irq = irq`。但 remove 在 :4153-4171 用 `if (reg_irq) ... else if (swrm->irq) ... else if (swrm->wake_irq > 0) free_irq(wake_irq)`：由于 `swrm->irq` 非零，唤醒中断分支永远进不去，`wake_irq` 既不 free 也不 `irq_set_irq_wake(irq, 0)`。随后 :4172 取消 `wakeup_work`、:4177 `mutex_destroy(&swrm->irq_lock)`，并在 :4187 `devm_kfree(&pdev->dev, swrm)`。handler `swrm_wakeup_interrupt`（:3035-3058）在中断到来时用 `swrm` 指针 `mutex_lock(&swrm->devlock)` 并锁 `irq_lock`（:3055）——对已释放内存和已销毁锁操作，构成 UAF；且残留的 IRQ action 使后续重注册或重 probe 在 :4569 返回 -EBUSY。probe 错误回滚 `err_mstr_fail`（:4111-4122）同样只按 `if/else if` 释放 `swrm->irq`，漏掉 wake_irq。（注：swr-mstr 设了 `suppress_bind_attrs = true` 且 `swr_ctrl_dlkm` Used by 4，触发场景为音频 SWR 模块栈按序 rmmod 卸载或 probe 中途失败回滚，故定 P2 而非 P1。）

  **主审补充 / 合入注意事项**：liuqin DT `va_swr_master` 同时配置了 `swr_master_irq` 与 `swr_wake_irq`（GIC_SPI 496/520），声卡 init 经 `swrm_register_wake_irq`（:4569）以非 devm `request_threaded_irq` 注册唤醒中断，但 remove 里 `else if (swrm->wake_irq > 0)` 被前面非空的 `swrm->irq` 永久遮蔽，IRQ 永不释放。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/soc/swr-mstr-ctrl.c
  +++ b/techpack/audio/soc/swr-mstr-ctrl.c
  @@ -4166,7 +4166,9 @@
   			device_init_wakeup(swrm->dev, false);
   		}
   		free_irq(swrm->irq, swrm);
  -	} else if (swrm->wake_irq > 0) {
  +	}
  +	if (swrm->wake_irq > 0) {
  +		irq_set_irq_wake(swrm->wake_irq, 0);
   		free_irq(swrm->wake_irq, swrm);
   	}
   	cancel_work_sync(&swrm->wakeup_work);
  ```

### [MLG-21] P2 Gap 3 — lpass_cdc remove 未取消 add_child_devices_work，且手工创建的子设备用 of_platform_depopulate 清理为空操作

- **原分组候选编号**：`G4-08`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc.c:1588-1595（手工创建子设备 :1324-1338）`
- **函数 / 所属模块（DSU 实测状态）**：lpass_cdc_remove（lpass_cdc_dlkm，DSU lsmod Used by=7）
- **触发场景**：需卸载声卡依赖后 rmmod/unbind，与正在 `platform_device_add` 的子设备创建 work 并发时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc.c:1588-1592`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (priv->lpass_cdc_proc_entry)
  		proc_remove(priv->lpass_cdc_proc_entry);
  
  	of_platform_depopulate(&pdev->dev);
  	mutex_destroy(&priv->macro_lock);
  ```
- **触发路径与根因**：

  probe 在 :1521 `INIT_WORK`、:1569 `schedule_work` 异步执行 `lpass_cdc_add_child_devices`，该 work 遍历子节点用 `platform_device_alloc` + `platform_device_add`（:1324、:1338）手工创建子平台设备并设 `pdev->dev.parent = priv->dev`（:1331）。remove（:1575-1595）存在三重问题：(1) 未 `cancel_work_sync(&priv->lpass_cdc_add_child_devices_work)`，若 remove 时 work 仍在 `platform_device_add`（内部同步探测子驱动，耗时较长）或后续迭代中，remove 继续 destroy `macro_lock/io_lock/clk_lock/vote_lock`（:1592-1595），返回后 devm `lpass_cdc_priv`（:1447 分配）被释放，worker 继续使用 `priv` 造成 UAF；(2) remove 仅靠 :1591 `of_platform_depopulate(&pdev->dev)` 清理子设备，但底层 drivers/of/platform.c:646-652 只有在父节点带 `OF_POPULATED_BUS` 标志时才注销子设备，而 `lpass_cdc` probe 全程没有调用 `of_platform_populate`（手工 `platform_device_alloc/add` 也不会设置该标志），因此这次 depopulate 是空操作——所有手工创建的子 pdev 在父设备移除后依然注册在总线上，保留指向即将释放的 `priv->dev` 的父指针与 platdata 指针（:1334 指向 `&priv->plat_data`）；(3) worker 错误路径 :1343 对失败的当前 pdev `platform_device_put` 后 `goto fail_pdev_add`，但 :1353-1355 循环对已注册并加入 `pdev_child_devices[]` 的历史子设备也只调 `platform_device_put`（而非 `platform_device_unregister`），仅丢一次引用却不从设备树/总线注销，子设备永久泄漏；:1347-1350 超出 MAX 时直接 `goto err` 更是连清理循环都不进。

  **主审补充 / 合入注意事项**：修正 `cancel_work_sync` 位置（放在 of_platform_depopulate 之前最合理——上方 diff 顺序写反了，请以下方正文 diff 为准：先 cancel_work_sync 等待子设备 work 退出，再清理子设备与 mutex）。另外 7.3 `of_platform_depopulate`（`drivers/of/platform.c:648`）只在 `OF_POPULATED_BUS` 置位时遍历销毁子设备，而 `lpass-cdc` probe 只 `platform_device_alloc`/`platform_device_add` 手工建子设备、从未调 `of_platform_populate`，因此 :1591 depopulate 实际是空操作，手工子 pdev 会在父 remove 后继续挂在总线上（指针指向 `&priv->plat_data`）。建议在 remove 里像 RX macro 那样按 `priv->child_count` 循环 `platform_device_unregister`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc.c
  @@ -1588,6 +1588,7 @@
   	if (priv->lpass_cdc_proc_entry)
   		proc_remove(priv->lpass_cdc_proc_entry);
   
  +	cancel_work_sync(&priv->lpass_cdc_add_child_devices_work);
   	of_platform_depopulate(&pdev->dev);
   	mutex_destroy(&priv->macro_lock);
   	mutex_destroy(&priv->io_lock);
  ```

### [MLG-22] P2 Gap 3 — RX 与 VA macro add_child_devices_work 未在 remove 取消，与释放 swr_ctrl_data/子设备并发 UAF

- **原分组候选编号**：`G4-09`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:5084-5093（VA techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c:2735,2766,2792-2798）`
- **函数 / 所属模块（DSU 实测状态）**：lpass_cdc_rx_macro_remove / lpass_cdc_va_macro_remove（rx_macro Used by=1、va_macro Used by=0，均 DSU 已加载）
- **触发场景**：需 rmmod/unbind 且子设备创建 work 仍在 `platform_device_add` 同步 probe 中阻塞时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:5083-5086`，逐字摘自 HEAD 磁盘文件）：
  ```c
  
  	for (count = 0; count < rx_priv->child_count &&
  		count < LPASS_CDC_RX_MACRO_CHILD_DEVICES_MAX; count++)
  		platform_device_unregister(rx_priv->pdev_child_devices[count]);
  ```
- **触发路径与根因**：

  RX macro 在 :4992 无条件 `INIT_WORK` 并在 :5058 无条件 `schedule_work(&rx_priv->lpass_cdc_rx_macro_add_child_devices_work)`；worker（:4780-4880）不持任何锁地更新 `rx_priv->child_count = 0`（:4812）、写入 `rx_priv->swr_ctrl_data = swr_ctrl_data`（:4861）并填充 `rx_priv->pdev_child_devices[rx_priv->child_count++] = pdev`（:4872-4874），中间穿插同步执行子驱动 probe 的 `platform_device_add`（:4864）。而 remove（:5068-5093，见摘录）一上来就按 `rx_priv->child_count` 循环 `platform_device_unregister`，并在 :5091-5092 `mutex_destroy` mclk_lock/swr_clk_lock、:5093 `kfree(rx_priv->swr_ctrl_data)`，全程没有 `cancel_work_sync`。当 remove 与正在 `platform_device_add` 中等待的 worker 并发时：remove 先释放 `swr_ctrl_data` 并注销子设备，worker 恢复执行后进入下一轮循环在 :4847 对已经释放的局部 `swr_ctrl_data` 调 `krealloc(swr_ctrl_data, ...)`，或继续改写 `rx_priv->child_count`/`pdev_child_devices`；remove 返回后 devm `rx_priv`（:4916 分配）也被释放，形成 slab UAF / 重复注销。VA macro 是完全复制的同款：:2735 INIT_WORK、:2766 schedule_work（`is_used_va_swr_gpio` 在 liuqin DT :528 为 1），remove 在 :2792-2798 无 cancel_work_sync 地 `kfree(va_priv->swr_ctrl_data)` 并循环 `platform_device_unregister`，与 worker :2448-2462 的 krealloc/写入 `va_priv->swr_ctrl_data` 竞争；且 VA 模块在真机 lsmod 中 Used by 0，可直接 rmmod 触发。

  **主审补充 / 合入注意事项**：RX remove 先 cancel_work_sync 再按 child_count 注销子设备；VA 注意原 :2793-2794 在注销循环**之前**就 `kfree(va_priv->swr_ctrl_data)` 而 worker 还会写 `swr_ctrl_data`（krealloc），应先 cancel work、再 unregister 子设备、最后再 kfree `swr_ctrl_data`（上方 VA hunk 把 cancel 放在 kfree 前，位置正确）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c
  @@ -5081,8 +5081,8 @@
   		goto exit;
   	}
   
  +	cancel_work_sync(&rx_priv->lpass_cdc_rx_macro_add_child_devices_work);
   	for (count = 0; count < rx_priv->child_count &&
  -		count < LPASS_CDC_RX_MACRO_CHILD_DEVICES_MAX; count++)
   		platform_device_unregister(rx_priv->pdev_child_devices[count]);
   
   	pm_runtime_disable(&pdev->dev);
  
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c
  @@ -2789,6 +2789,8 @@
   		rc = -EINVAL;
   		goto exit;
   	}
  +	if (va_priv->is_used_va_swr_gpio)
  +		cancel_work_sync(&va_priv->lpass_cdc_va_macro_add_child_devices_work);
   	if (va_priv->is_used_va_swr_gpio) {
   		if (va_priv->swr_ctrl_data)
   			kfree(va_priv->swr_ctrl_data);
  ```

### [MLG-23] P2 Gap 3 — wcd_mbhc stop/deinit 未调用已有的 wcd_cancel_btn_work，400ms 按键延迟 work 在 SSR 期间读断电 codec

- **原分组候选编号**：`G4-10`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/wcd-mbhc-v2.c:1912（wcd_mbhc_stop 开头；deinit :2239）`
- **函数 / 所属模块（DSU 实测状态）**：wcd_mbhc_stop / wcd_mbhc_deinit（mbhc_dlkm、wcd938x_dlkm 均在 DSU lsmod）
- **触发场景**：运行时耳机按键按住 400ms 窗口内发生 ADSP/codec SSR_DOWN（wcd938x_mbhc_ssr_down 调 stop+deinit）
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/wcd-mbhc-v2.c:1908-1912`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (mbhc->current_plug != MBHC_PLUG_TYPE_NONE) {
  		if (mbhc->mbhc_cb && mbhc->mbhc_cb->skip_imped_detect)
  			mbhc->mbhc_cb->skip_imped_detect(mbhc->component);
  	}
  	mbhc->current_plug = MBHC_PLUG_TYPE_NONE;
  ```
- **触发路径与根因**：

  耳机按键按下（:1321-1322）先 `lock_sleep(mbhc, true)` 再 `schedule_delayed_work(&mbhc->mbhc_btn_dwork, 400ms)`；回调 `wcd_btn_lpress_fn` 会 `snd_soc_component_read` 读硬件寄存器并 `lock_sleep(mbhc, false)`。本文件专门提供了配对解锁的 `wcd_cancel_btn_work`（:407-419，`cancel_delayed_work_sync` 成功取消时补 `lock_sleep(false)`），但 `wcd_mbhc_stop`（:1904）和 `wcd_mbhc_deinit`（:2239）都没调用它；deinit 随后释放 7 个 IRQ 并 `mutex_destroy(&mbhc->codec_resource_lock)`（:2263）。在耳机按键按住期间发生 codec SSR，延迟 work 在断电/复位中的 codec 上执行读寄存器及操作已 destroy 的锁。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/wcd-mbhc-v2.c
  +++ b/techpack/audio/asoc/codecs/wcd-mbhc-v2.c
  @@ -1905,6 +1905,7 @@
   {
   	pr_debug("%s: enter\n", __func__);
   
  +	wcd_cancel_btn_work(mbhc);
   	if (mbhc->current_plug != MBHC_PLUG_TYPE_NONE) {
   		if (mbhc->mbhc_cb && mbhc->mbhc_cb->skip_imped_detect)
   			mbhc->mbhc_cb->skip_imped_detect(mbhc->component);
  @@ -2240,6 +2241,7 @@
   {
   	struct snd_soc_component *component = mbhc->component;
   
  +	wcd_cancel_btn_work(mbhc);
   	mbhc->mbhc_cb->free_irq(component, mbhc->intr_ids->mbhc_sw_intr, mbhc);
   	mbhc->mbhc_cb->free_irq(component, mbhc->intr_ids->mbhc_btn_press_intr,
   				mbhc);
  ```

### [MLG-24] P2 Gap 3 — msm_pcie_remove 未取消 link_recover_wq 和 handle_wake_work 即反初始化并释放资源

- **原分组候选编号**：`G5-2`
- **精确位置**：`src/ack-7.3/drivers/pci/controller/pci-msm.c:6156-6167（INIT :6074/:5238，schedule :2843/:5039）`
- **函数 / 所属模块（DSU 实测状态）**：msm_pcie_remove（pci_msm_drv.ko，DSU lsmod 已加载，无 suppress_bind_attrs）
- **触发场景**：需 root rmmod（Used by=2，需先卸载 cnss2/mhi）或写 sysfs unbind；liuqin DT 启用了 config-recovery 与 wake-gpio
- **关键源码摘录**（`src/ack-7.3/drivers/pci/controller/pci-msm.c:6156-6160`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	msm_pcie_irq_deinit(&msm_pcie_dev[rc_idx]);
  	msm_pcie_vreg_deinit(&msm_pcie_dev[rc_idx]);
  	msm_pcie_clk_deinit(&msm_pcie_dev[rc_idx]);
  	msm_pcie_gpio_deinit(&msm_pcie_dev[rc_idx]);
  	msm_pcie_release_resources(&msm_pcie_dev[rc_idx]);
  ```
- **触发路径与根因**：

  1. `link_recover_wq`：liuqin DT `&pcie0` 含 `qcom,config-recovery;`，故 `msm_pcie_probe` 在 `drivers/pci/controller/pci-msm.c:6074` 执行 `INIT_WORK(&pcie_dev->link_recover_wq, handle_link_recover)`。配置空间写路径 `msm_pcie_wr_conf` 读到 `PCIE_LINK_DOWN`（`:2836-2843`）时 `schedule_work(&dev->link_recover_wq)`。回调 `handle_link_recover`（`:4867-4874`）调用 `msm_pcie_notify_client` 通知上层客户端。
    2. `handle_wake_work`：liuqin DT `wake-gpio = <&tlmm 96 GPIO_ACTIVE_HIGH>` 有效，`msm_pcie_irq_init` 在 `:5238` 执行 `INIT_WORK(&dev->handle_wake_work, handle_wake_func)`，wake 硬中断 `handle_wake_irq` 在未 `enumerated` 时于 `:5039` `schedule_work(&dev->handle_wake_work)`。回调 `handle_wake_func`（`:4834-4864`）持有 `recovery_lock` 并调用 `msm_pcie_enumerate(dev->rc_idx)`，会操作 `enum_ep_list`/`susp_ep_list` 链表、clk/vreg/phy 电源时序及客户端回调。
    `msm_pcie_remove`（`:6130-6178`）释放/清空了上述链表节点（`:6162-6174`）、关掉并释放了 clk/vreg/资源（`:6156-6160`），却**从未调用** `cancel_work_sync(&...link_recover_wq)` 或 `cancel_work_sync(&...handle_wake_work)`。模块卸载/unbind（`rmmod pci_msm_drv` 或 RC0 unbind）与 link down/wake 中断并发时，已入队的 work 会在 teardown 完成后执行，访问已释放的链表节点或重新使能已释放的电源/时钟资源，造成 UAF 或死电域 MMIO 访问。

  **主审补充 / 合入注意事项**：`link_recover_wq`（`handle_link_recover`）和 `handle_wake_work`（`handle_wake_func` 操作 enum/susp 链表与电源时序）均在 `msm_pcie_remove` 清空链表/释放 clk/vreg 前未被取消。放在 `msm_pcie_irq_deinit` 前一起取消可避免回滚再触发。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/pci/controller/pci-msm.c
  +++ b/drivers/pci/controller/pci-msm.c
  @@ -6153,6 +6153,8 @@
   		pci_load_and_free_saved_state(msm_pcie_dev[rc_idx].dev,
   				      &msm_pcie_dev[rc_idx].default_state);
   
  +	cancel_work_sync(&msm_pcie_dev[rc_idx].link_recover_wq);
  +	cancel_work_sync(&msm_pcie_dev[rc_idx].handle_wake_work);
   	msm_pcie_irq_deinit(&msm_pcie_dev[rc_idx]);
   	msm_pcie_vreg_deinit(&msm_pcie_dev[rc_idx]);
   	msm_pcie_clk_deinit(&msm_pcie_dev[rc_idx]);
  ```

### [MLG-25] P2 Gap 3 — cnss_pci_remove 用非同步 timer_delete 删除会自重启/访问 mhi_ctrl 的定时器

- **原分组候选编号**：`G5-3`
- **精确位置**：`src/ack-7.3/drivers/net/wireless/cnss2/pci.c:5656-5657（回调 :5081-5109、:5059-5079）`
- **函数 / 所属模块（DSU 实测状态）**：cnss_pci_remove（cnss2.ko，DSU 已加载，QCA6490 分支）
- **触发场景**：需 root rmmod cnss2（先卸载 qca_cld3_qca6490）或 PCI unbind
- **关键源码摘录**（`src/ack-7.3/drivers/net/wireless/cnss2/pci.c:5656-5657`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		timer_delete(&pci_priv->boot_debug_timer);
  		timer_delete(&pci_priv->dev_rddm_timer);
  ```
- **触发路径与根因**：

  - `timer_delete` 即原非同步 `del_timer`（`include/linux/timer.h:167` 与 `:166` 的 `timer_delete_sync` 区分），只将 timer 从链表摘除，**不等待**正在其他 CPU 上执行的回调结束。
    - `cnss_boot_debug_timeout_hdlr`（`:5081-5109`）末尾在 `:5107` 通过 `mod_timer(&pci_priv->boot_debug_timer, ...)` 重新武装定时器，并执行 `cnss_mhi_debug_reg_dump`/`cnss_pci_dump_bl_sram_mem` 访问 `pci_priv`。
    - `cnss_dev_rddm_timeout_hdlr`（`:5059-5079`）在 `:5072` 解引用 `mhi_get_exec_env(pci_priv->mhi_ctrl)`。
    `cnss_pci_remove` 在 `:5656-5657` 非同步摘除后，紧接着在 `:5663` 调用 `cnss_pci_unregister_mhi` -> `kfree(mhi_ctrl->irq); mhi_free_controller(mhi_ctrl);`（`:5364-5365`），随后 `pci_priv`（probe 中 `devm_kzalloc` 分配，`:5531`）在 PCI 设备释放时被自动释放。若 remove 时定时器回调正在另一核执行，`timer_delete` 立即返回后回调继续使用已释放的 `mhi_ctrl`（UAF），且 `boot_debug_timer` 回调末尾的 `mod_timer` 会在 remove 后重新把定时器挂回系统，形成对已释放 `pci_priv` 的延时 UAF。

  **主审补充 / 合入注意事项**：`cnss_boot_debug_timeout_hdlr`（:5107）末尾会重新 `mod_timer` 自重启；`cnss_dev_rddm_timeout_hdlr`（:5072）解引用随后 :5663 `cnss_pci_unregister_mhi` 释放的 `mhi_ctrl`。非同步 `timer_delete` 后立即释放 `mhi_ctrl`/devm `pci_priv` 存在跨核 UAF 窗口。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/net/wireless/cnss2/pci.c
  +++ b/drivers/net/wireless/cnss2/pci.c
  @@ -5653,8 +5653,8 @@
   	case QCA6490_DEVICE_ID:
   	case KIWI_DEVICE_ID:
   		cnss_pci_wake_gpio_deinit(pci_priv);
  -		timer_delete(&pci_priv->boot_debug_timer);
  -		timer_delete(&pci_priv->dev_rddm_timer);
  +			timer_delete_sync(&pci_priv->boot_debug_timer);
  +			timer_delete_sync(&pci_priv->dev_rddm_timer);
   		break;
   	default:
   		break;
  ```

### [MLG-26] P2 Gap 3 — qti_battery_charger battery_chg_remove 不取消任何 work，batt_update_work 每 10/20s 无条件自重启导致卸载后 UAF

- **原分组候选编号**：`G6-2`
- **精确位置**：`src/ack-7.3/drivers/power/supply/qti_battery_charger.c:7238-7263（自重启 :6754，调度 :7226）`
- **函数 / 所属模块（DSU 实测状态）**：battery_chg_remove（qti_battery_charger_main_m81，DSU lsmod 已加载 Used by=1 被 leds_qti_flash 引用，无 suppress_bind_attrs）
- **触发场景**：需先 rmmod leds_qti_flash 再 rmmod 本模块，或直接写 sysfs unbind
- **关键源码摘录**（`src/ack-7.3/drivers/power/supply/qti_battery_charger.c:7258-7262`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		} else {
  		}
  	}
  #endif
  ```
- **触发路径与根因**：

  触发路径与根因：
    1. `CONFIG_BQ_FG_UPDATE=y`（`config:3615`），probe 在 `INIT_DELAYED_WORK`（:7153）后于 **:7226** `schedule_delayed_work(&bcdev->batt_update_work, 0)` 立即启动 `xm_batt_update_work`。该回调在 :6754 **无条件** `schedule_delayed_work(&bcdev->batt_update_work, interval * HZ)`（灭屏 20s，亮屏 10s）自我重启。
    2. `battery_chg_remove`（:7238-7263）从头到尾**没有任何** `cancel_work_sync` / `cancel_delayed_work_sync`。probe 期间还调度/可能被回调调度了：`subsys_up_work`、`usb_type_work`（:7206 及通知回调 :1332）、`battery_check_work`（glink 回调 :1328）、`xm_prop_change_work`、`pen_notifier_work`（:1338-1339）、`charger_debug_info_print_work`（:7207 及 :1399/:1674）、`notify_blankstate_work`（panel 回调 :6881/:6897）、`panel_notify_register_work` / `panel_sec_notify_register_work`（:7219/:7222 及 5s 重试 :6932/:6982）。
    3. 回调均用 `container_of(work, struct battery_chg_dev, ...)` 访问 `bcdev`（如 :6743），而 `bcdev` 是 `devm_kzalloc`（:7096）分配的，`.remove` 返回后由 devres 自动释放；模块卸载时 work 回调代码位于已卸载模块文本段 → `rmmod`（需先卸载依赖模块 `leds_qti_flash`）或 sysfs unbind 后触发确定性 UAF/跳转已释放模块代码。
    4. 顺序也错：`remove` 在 :7248 先注销 `pmic_glink` client，到 :7251-7258 才注销 panel notifier，中间未设 `initialized = false`/`debug_work_en = 0` 且从不停止自重启源，取消动作（即使在调用者侧补）也无法在 remove 后阻断新调度。probe 的 `error:` 标签（:7229-7235）在 :7173 `pmic_glink_client_register` 和 :7175 `bcdev->initialized = true` 之后才执行 `battery_chg_parse_dt`（:7183）/`battery_chg_init_psy`（:7191），失败回滚同样漏取消已触发 work。

  **主审补充 / 合入注意事项**：`CONFIG_BQ_FG_UPDATE=y` 下 probe 以 delay 0 启动 `batt_update_work`（:7226），回调每 10s（亮屏）/20s（灭屏）无条件重新 schedule（:6754）；remove 没有任何 cancel_delayed_work_sync，`.remove` 返回后 devm `bcdev` 释放、模块代码段卸载，work 再触发即 UAF。上方最小补丁先取消 `batt_update_work`；其余 work（`usb_type_work`/`battery_check_work` 等，字段名见 :7206/:1328 附近）建议同样在 unregister pmic_glink client 和 panel notifier 之后按依赖顺序补齐 cancel_delayed_work_sync/cancel_work_sync。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/power/supply/qti_battery_charger.c
  +++ b/drivers/power/supply/qti_battery_charger.c
  @@ -7240,6 +7240,7 @@
   	struct battery_chg_dev *bcdev = platform_get_drvdata(pdev);
   	int rc;
   
  +	cancel_delayed_work_sync(&bcdev->batt_update_work);
   	device_init_wakeup(bcdev->dev, false);
   	debugfs_remove_recursive(bcdev->debugfs_dir);
   	class_unregister(&bcdev->battery_class);
  ```

### [MLG-27] P2 Gap 3 — sensors_ssc sysfs 先于 INIT_WORK 暴露且 probe 失败回滚不拆 sysfs（留下零初始化 work 可被调度），remove 也未取消 work 先关 rproc

- **原分组候选编号**：`G6-3`
- **精确位置**：`src/ack-7.3/drivers/soc/qcom/sensors_ssc.c:388-442（remove :278-296,445-454）`
- **函数 / 所属模块（DSU 实测状态）**：sensors_ssc_probe / sensors_ssc_remove / slpi_loader_do（sensors_ssc 模块 DSU 已加载 Used by=0，已绑定 soc:qcom,msm-ssc-sensors，`/sys/kernel/boot_slpi` 已存在）
- **触发场景**：① probe 在 :388-429 之间失败（class_create/chrdev/cdev 失败）后 root 写残留 sysfs；② rmmod/unbind（Used by=0）与 slpi_load_fw work 并发
- **关键源码摘录**（`src/ack-7.3/drivers/soc/qcom/sensors_ssc.c:429-431`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	INIT_WORK(&slpi_ldr_work, slpi_load_fw);
  
  	return 0;
  ```
- **触发路径与根因**：

  主审核实三个叠加事实：
  1. `/sys/kernel/boot_slpi` 在 `slpi_loader_init_sysfs`（:257 sysfs_create_group，:264 `slpi_private = pdev`）就暴露，而静态全局 `slpi_ldr_work` 的 `INIT_WORK` 直到 :429 才执行；:395-426 任一步失败跳 `res_err`（:441）直接 `return -ENODEV`，既不拆 sysfs 也未 INIT_WORK。此后 root 写 `boot_slpi` 经 `slpi_boot_store`→`slpi_loader_do`（:146）对 list 指针全 NULL 的零初始化 `work_struct` `schedule_work` → 链表写入 NULL 崩溃（`CONFIG_PANIC_ON_OOPS=y` 直接整机 panic）。
  2. `slpi_loader_remove`（:278）先 `rproc_shutdown(priv->pil_h)`（:288）再 `sysfs_remove_group`（:293），全程没有 `cancel_work_sync(&slpi_ldr_work)`，work 可与 rproc_shutdown/sysfs 拆除并发。
  3. 附带小 bug：`sysfs_create_group` 错误分支和 remove 用了 `kobject_del` 未 `kobject_put`（引用泄漏，次要）。

  **主审补充 / 合入注意事项**：把 INIT_WORK 提到 sysfs 暴露之前、probe 失败 `res_err` 补调 `slpi_loader_remove(pdev)`（此时 `priv->pil_h` 尚未置位，`platform_get_drvdata` 已在 `slpi_loader_init_sysfs` :233 设置，判空安全；若 `slpi_loader_init_sysfs` 自身提前失败在 :392 已直接 return 不经过 `res_err`，不重复拆），并在 `slpi_loader_remove` 开头先 `cancel_work_sync` 再 `rproc_shutdown`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/soc/qcom/sensors_ssc.c
  +++ b/drivers/soc/qcom/sensors_ssc.c
  @@ -283,7 +283,7 @@
   
   	if (!priv)
   		return 0;
  -
  +	cancel_work_sync(&slpi_ldr_work);
   	if (priv->pil_h) {
   		rproc_shutdown(priv->pil_h);
   		priv->pil_h = NULL;
  @@ -385,6 +385,7 @@
   		return -EPROBE_DEFER;
   	}
   
  +	INIT_WORK(&slpi_ldr_work, slpi_load_fw);
   	ret = slpi_loader_init_sysfs(pdev);
   
   	if (ret != 0) {
  @@ -425,8 +426,6 @@
   		pr_err("%s: cdev_add fail.\n", __func__);
   		goto cdev_add_err;
   	}
  -
  -	INIT_WORK(&slpi_ldr_work, slpi_load_fw);
   
   	return 0;
   
  @@ -439,6 +438,7 @@
   alloc_chrdev_region_err:
   	class_destroy(sns_ctl.dev_class);
   res_err:
  +	slpi_loader_remove(pdev);
   	return -ENODEV;
   }
   
  ```

### [MLG-28] P2 Gap 3 — gpi_free_chan_resources 在 PAUSE 状态下释放通道：跳过 GPI_EV_CMD_DEALLOC 和关 IRQ 却释放 EV ring DMA

- **原分组候选编号**：`G7-01`
- **精确位置**：`src/ack-7.3/drivers/dma/qcom/gpi.c:2057-2073（关联 gpi_pause :1581-1588 与 :2024-2040）`
- **函数 / 所属模块（DSU 实测状态）**：gpi_free_chan_resources（gpi 内置；由 spi_geni_qcom 释放 DMA 通道触发，DSU lsmod Used by=0）
- **触发场景**：触摸空闲进入 autosuspend（gpii->pm_state=PAUSE_STATE 且 IRQ 被 disable_irq 禁用）后 unbind/rmmod spi_geni_qcom
- **关键源码摘录**（`src/ack-7.3/drivers/dma/qcom/gpi.c:2066-2070`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (cur_state == ACTIVE_STATE)
  		gpi_send_cmd(gpii, NULL, GPI_EV_CMD_DEALLOC);
  
  	gpi_free_ring(&gpii->ev_ring, gpii);
  ```
- **触发路径与根因**：

  主审核实的具体链条：① `gpi_pause` 只把 `gpii->pm_state` 设为 `PAUSE_STATE`（:1587），不改 `gchan->pm_state`（仍为 ACTIVE），且调用了 `disable_irq`（:1581）。② 随后在 :2032 `if (cur_state == ACTIVE_STATE)`（cur_state 取的是 `gchan->pm_state`）里对通道发 STOP/RESET 等需 IRQ completion 完成的 `gpi_send_cmd` → IRQ 被禁，命令空等超时。③ 释放最后一个通道时 :2057 重新读 `cur_state = gpii->pm_state`（此时为 `PAUSE_STATE`），于是 :2066 `if (cur_state == ACTIVE_STATE)` 为假，**跳过 `GPI_EV_CMD_DEALLOC` 和 `gpi_disable_interrupts`**（devres `free_irq` 在 disabled 计数 1 的 IRQ 上释放也不平衡），紧接着 :2069 `gpi_free_ring(&gpii->ev_ring, ...)` 把事件环 DMA 内存释放，而硬件 GSI 事件环从未去分配 → GSI 后续写事件到已释放内存的 UAF 风险。

  **主审补充 / 合入注意事项**：`gpi_disable_interrupts`（内部 `devm_free_irq`）用于正常释放 IRQ 路径——本补丁在 `cur_state == PAUSE_STATE` 时先把 pause 禁掉的那次 IRQ `enable_irq` 恢复配对并视为可正常去分配状态，随后照常 `GPI_EV_CMD_DEALLOC` → `gpi_free_ring` → `gpi_disable_interrupts` 顺序走。同时 :2024 处 `cur_state = gchan->pm_state` 在 `gpi_pause` 后也为 ACTIVE，导致前面通道级 reset 命令在 IRQ 禁用下空等，建议同批让 `gpi_pause` 同步把 `gchan->pm_state` 一并置为 `PAUSE_STATE` 或在 free_chan_resources 中先恢复 IRQ 再做通道关停。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/dma/qcom/gpi.c
  +++ b/drivers/dma/qcom/gpi.c
  @@ -2062,13 +2062,16 @@
   	/* wait for threads to complete out */
   	tasklet_kill(&gpii->ev_task);
   
  -	/* send command to de allocate event ring */
  +	/* send command to de allocate event ring (re-enable IRQ temporarily if paused) */
  +	if (cur_state == PAUSE_STATE) {
  +		enable_irq(gpii->irq);
  +		cur_state = ACTIVE_STATE;
  +	}
   	if (cur_state == ACTIVE_STATE)
   		gpi_send_cmd(gpii, NULL, GPI_EV_CMD_DEALLOC);
   
   	gpi_free_ring(&gpii->ev_ring, gpii);
   
  -	/* disable interrupts */
   	if (cur_state == ACTIVE_STATE)
   		gpi_disable_interrupts(gpii);
   
  ```

### [MLG-29] P3 Gap 3 — sde_dbg_destroy 未 cancel_work_sync 就释放 dump_work 访问的列表/缓冲并 mutex_destroy

- **原分组候选编号**：`G1-7`
- **精确位置**：`src/ack-7.3/techpack/display/msm/sde_dbg.c:2723（work 调度 :1487）`
- **函数 / 所属模块（DSU 实测状态）**：sde_dbg_destroy（msm_drm.ko；`msm_drm` 设了 suppress_bind_attrs=true）
- **触发场景**：主组件 unbind 被禁，仅 `msm_drm_uninit` 回滚（probe 失败）与已排队的 dump_work（需 debugfs 开启相关 dump 控制）并发时
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/sde_dbg.c:2723-2726`，逐字摘自 HEAD 磁盘文件）：
  ```c
  void sde_dbg_destroy(void)
  {
  	vfree(sde_dbg_base.regbuf.buf);
  	memset(&sde_dbg_base.regbuf, 0, sizeof(sde_dbg_base.regbuf));
  ```
- **触发路径与根因**：

  `dump_work` 在 `sde_dbg_init` 2658 行 `INIT_WORK(&sde_dbg_base.dump_work, _sde_dump_work)` 初始化，并由 `sde_dbg_dump` 在 1487 行 `schedule_work` 投递到 `system_wq`。`_sde_dump_work`（`sde_dbg.c:1431-1434`）调用 `_sde_dump_array`，后者在 `sde_dbg.c:1261` `mutex_lock(&dbg_base->mutex)`、1263 遍历寄存器转储（遍历 `reg_base_list`）。而 `sde_dbg_destroy` 不做任何 work 同步，直接 vfree `regbuf.buf`、销毁 `evtlog`/`reglog`、`sde_dbg_reg_base_destroy()` 释放 `reg_base_list` 节点（`kfree(range_node)`/`kfree(blk_base)`），最后 2736 `mutex_destroy(&sde_dbg_base.mutex)`。
  触发链：DSI underrun 中断回调在 `sde/sde_encoder.c:3577` 调 `SDE_DBG_CTRL("panic_underrun")`，若用户通过 debugfs `debugfs_ctrl` 使能了 panic underrun 位（`sde_dbg.c:1528-1531`，需 `DBG_CTRL_PANIC_UNDERRUN` 使能，非默认开启），即走 `SDE_DBG_DUMP_WQ` -> `sde_dbg_dump(SDE_DBG_DUMP_IRQ_CTX, ...)` 调度该 work。若卸载/组件 unbind（如 `msm_drv.c:872-873 pm_runtime_error` 或主组件解绑）与排队的 dump work 并发，`sde_dbg_destroy` 释放完资源返回后 work 才开始运行，即在已 destroy 的 mutex 上加锁、遍历已 kfree 的 `reg_base_list` 节点并对已释放硬件基址做寄存器读取，导致 UAF/oops。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/sde_dbg.c
  +++ b/techpack/display/msm/sde_dbg.c
  @@ -2722,6 +2722,7 @@
    */
   void sde_dbg_destroy(void)
   {
  +	cancel_work_sync(&sde_dbg_base.dump_work);
   	vfree(sde_dbg_base.regbuf.buf);
   	memset(&sde_dbg_base.regbuf, 0, sizeof(sde_dbg_base.regbuf));
   	_sde_dbg_debugfs_destroy();
  ```

### [MLG-30] P3 Gap 3 — dsi_display_dev_probe 失败/-EPROBE_DEFER 出口漏 destroy_workqueue 且残留 boot_displays/drvdata 指向已释放 display

- **原分组候选编号**：`G1-8`
- **精确位置**：`src/ack-7.3/techpack/display/msm/dsi/dsi_display.c:6267-6271（workq 创建 :6180，全局赋值 :6227）`
- **函数 / 所属模块（DSU 实测状态）**：dsi_display_dev_probe（msm_drm.ko）
- **触发场景**：显示资源未齐 `-EPROBE_DEFER` 或 dsi_display_init 失败回滚路径
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/dsi/dsi_display.c:6266-6270`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	return 0;
  end:
  	if (display)
  		devm_kfree(&pdev->dev, display);
  ```
- **触发路径与根因**：

  probe 在 6180-6181 用 `create_singlethread_workqueue` 创建 `display->post_cmd_tx_workq`，6227 将 `display` 存入全局静态数组 `boot_displays[].disp`，6235 调 `platform_set_drvdata(pdev, display)`。随后若 `dsi_display_validate_res` 失败（6237-6240 置 `-EPROBE_DEFER`）或 `dsi_display_init` 失败（6261-6263），跳 `end:` 仅执行 `devm_kfree(&pdev->dev, display)`。`devm_kfree` 底层立即 kfree 对象（devres 随后被注销），于是：
  1) `post_cmd_tx_workq` 永远没人 `destroy_workqueue`，每次 `-EPROBE_DEFER` 重试都永久泄漏一个 workqueue 结构与配套 kworker 线程（deferral 循环可重复多次）；
  2) 全局 `boot_displays[index].disp`（`index` 初始化 `DSI_PRIMARY` 于 6164，可能 6209 改为 `DSI_SECONDARY`）仍保存指向已释放内存的非 NULL 指针，后续通过 `boot_displays[].disp` 查找显示对象的路径会解引用悬空指针；
  3) `platform drvdata` 也未清空（remove 6285-6286 会 `platform_get_drvdata` 并检查非空后使用）。
  附带 OF 引用泄漏：6188 `of_parse_phandle(..., "qcom,mdp", 0)` 取得的 `mdp_node` 引用在 probe 成功与失败全路径均无 `of_node_put`（全文件仅在 6188/6195/6215 使用）；失败 `end` 分支的 `panel_node`（6215/6220 获取，+1 引用）同样漏 `of_node_put`（remove 6292 只 put `display->panel_node`，而 probe 失败不会调用 remove；成功路径 6266 直接 `return 0` 不进 `end`，故在 `end` 里 `of_node_put(panel_node)` 不会与 remove 双重 put）。

  **主审补充 / 合入注意事项**：`boot_disp` 局部指针在函数前部已定义（:6226 使用 `boot_disp->node`），这里直接复用且只在 `boot_disp->disp == display` 时清 NULL，安全避免悬空全局指针；同时销毁已创建的私有 workqueue 防 defer 循环泄漏 kworker。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/dsi/dsi_display.c
  +++ b/techpack/display/msm/dsi/dsi_display.c
  @@ -6265,8 +6265,14 @@
   
   	return 0;
   end:
  -	if (display)
  +	if (display) {
  +		platform_set_drvdata(pdev, NULL);
  +		if (boot_disp && boot_disp->disp == display)
  +			boot_disp->disp = NULL;
  +		if (display->post_cmd_tx_workq)
  +			destroy_workqueue(display->post_cmd_tx_workq);
   		devm_kfree(&pdev->dev, display);
  +	}
   
   	return rc;
   }
  ```

### [MLG-31] P3 Gap 3 — cam_sync_component_unbind 与 bind 失败回滚漏 destroy_workqueue

- **原分组候选编号**：`G2-6`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_sync/cam_sync.c:1271-1280,1299-1303（分配 :1249）`
- **函数 / 所属模块（DSU 实测状态）**：cam_sync_component_unbind / cam_sync_component_bind（camera.ko）
- **触发场景**：组件 bind 在 wq 创建后失败或 unbind 时
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_sync/cam_sync.c:1279-1281`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	mutex_destroy(&sync_dev->table_lock);
  	kfree(sync_dev);
  	return rc;
  ```
- **触发路径与根因**：

  `cam_sync_component_bind` 在 `:1249` 通过 `alloc_workqueue` 创建 `sync_dev->work_queue`。但 `cam_sync_component_unbind` 只释放 v4l2/debugfs 并 `kfree(sync_dev)`，**从未调用 `destroy_workqueue`**。文件中唯一的 `flush_workqueue(sync_dev->work_queue)` 位于 `:934`（仅当用户文件 `open_cnt` 减到 0 的 release 分支里执行），unbind 和 `:1266` 注册 synx bind ops 失败跳到 `v4l2_fail`（`:1271-1280`）的路径均不会执行它。结果：
    1. 每次组件 unbind 或 bind 在 wq 创建后失败，工作队列资源永久泄漏（camera 模块卸载/重载或组件解绑即发生）。
    2. unbind 不 flush/cancel 在途 `sync_cb->cb_dispatch_work`（`cam_sync.c:139` 以及 `cam_sync_util.c:368` 投递），`:1302` 释放 `sync_dev` 并置 NULL 后，排队的 `cam_sync_util_cb_dispatch`（`cam_sync_util.c:330-344`）仍会去调用外部注册的 `sync_data(cb_info->sync_obj, ...)` 回调，与已解绑的 ISP/上下文状态竞争，甚至回调已释放的 `ctx`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_sync/cam_sync.c
  +++ b/techpack/camera/drivers/cam_sync/cam_sync.c
  @@ -1277,6 +1277,8 @@
   	video_device_release(sync_dev->vdev);
   vdev_fail:
   	mutex_destroy(&sync_dev->table_lock);
  +	if (sync_dev->work_queue)
  +		destroy_workqueue(sync_dev->work_queue);
   	kfree(sync_dev);
   	return rc;
   }
  @@ -1298,7 +1300,8 @@
   
   	for (i = 0; i < CAM_SYNC_MAX_OBJS; i++)
   		spin_lock_init(&sync_dev->row_spinlocks[i]);
  -
  +	if (sync_dev->work_queue)
  +		destroy_workqueue(sync_dev->work_queue);
   	kfree(sync_dev);
   	sync_dev = NULL;
   }
  ```

### [MLG-32] P3 Gap 3 — CCI write_wq 创建后从未 destroy_workqueue，remove/unbind 泄漏工作队列与 kworker

- **原分组候选编号**：`G2-7`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_cci/cam_cci_soc.c:231-237（创建 :411-416）`
- **函数 / 所属模块（DSU 实测状态）**：cam_cci_soc_remove（camera.ko）
- **触发场景**：CCI 设备 remove/unbind 时
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_sensor_module/cam_cci/cam_cci_soc.c:231-235`，逐字摘自 HEAD 磁盘文件）：
  ```c
  void cam_cci_soc_remove(struct platform_device *pdev,
  	struct cci_device *cci_dev)
  {
  	struct cam_hw_soc_info *soc_info = &cci_dev->soc_info;
  ```
- **触发路径与根因**：

  每个 CCI 设备在 `cam_cci_parse_dt_info` 中创建 `MASTER_MAX` 个 `create_singlethread_workqueue` 写入队列。全仓组内检索 `write_wq` 仅有初始化、非空检查和 `flush_workqueue`（`cam_cci_soc.c:74,141,412,414,454,455`），**没有任何 `destroy_workqueue`**。`cam_cci_soc_remove`（`:231-237`）只调用 `cam_soc_util_release_platform_resource`，随后 `cam_cci_component_unbind` 在 `cam_cci_dev.c:558` 执行 `devm_kfree(&pdev->dev, cci_dev)`。后果：每次 CCI 组件解绑（`camera` 模块卸载/重载时发生）泄漏全部 `write_wq` 工作队列及其 worker；且 unbind 前若 CCI 未走正常 `release` 把 `ref_count` 清零，尚未排空的异步写 work（`cam_cci_core.c:1659` `queue_work`）仍可能访问已 `devm_kfree` 的 `cci_dev` -> UAF。另外 `cam_cci_parse_dt_info` 在 `:414-415` 遇到 wq 创建失败仅打印日志仍返回 0（后续 `cam_cci_init` 在 `cam_cci_soc.c:141` 会检查并拒绝，故 `queue_work(NULL)` 不作为本条目主证据）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_sensor_module/cam_cci/cam_cci_soc.c
  +++ b/techpack/camera/drivers/cam_sensor_module/cam_cci/cam_cci_soc.c
  @@ -233,8 +233,11 @@
   {
   	struct cam_hw_soc_info *soc_info = &cci_dev->soc_info;
   
  +	for (int i = 0; i < MASTER_MAX; i++) {
  +		if (cci_dev->write_wq[i])
  +			destroy_workqueue(cci_dev->write_wq[i]);
  +	}
   	cam_soc_util_release_platform_resource(soc_info);
  -}
   
   static void cam_cci_init_cci_params(struct cci_device *new_cci_dev)
   {
  ```

### [MLG-33] P3 Gap 3 — spf-core add_chld_dev_work 最长等 APM 5 分钟，remove 未取消即置全局 spf_core_priv=NULL

- **原分组候选编号**：`G4-11`
- **精确位置**：`src/ack-7.3/techpack/audio/dsp/spf-core.c:443-447（schedule :302-303，APM 等待 :369-380）`
- **函数 / 所属模块（DSU 实测状态）**：spf_core_platform_driver_remove（spf_core_dlkm，DSU lsmod Used by=6）
- **触发场景**：需 root unbind 父平台设备（rmmod 被引用计数拦截）且 work 在等 APM 时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/dsp/spf-core.c:444-447`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	//snd_event_client_deregister(&pdev->dev);
          gpr_driver_unregister(&qcom_spf_core_driver);
  	spf_core_priv = NULL;
  	digital_cdc_rsc_mgr_exit();
  ```
- **触发路径与根因**：

  probe 在 :407 `devm_kzalloc` 分配并赋给全局 `spf_core_priv`，:415 `INIT_WORK`，:417 置 `is_initial_boot = true`；gpr 子设备 probe `spf_core_probe` 在 :302-303 若 `is_initial_boot` 为真则 `schedule_work(&spf_core_priv->add_chld_dev_work)` 到全局 system_wq。回调 `spf_core_add_child_devices`（:369-400）首先调 `spf_core_is_apm_ready(ADD_CHILD_DEVICES_APM_TIMEOUT_MS)`，该宏为 300000ms（:36，即 5 分钟）：函数 :172 持有 `spf_core_priv->lock` 互斥锁并在循环里 `usleep_range(50ms)`（:187）最长等待 300s 后才在 :196 解锁。更关键的是无论该函数返回 true 还是 false，回调都紧接着解引用全局 `spf_core_priv->dev`（:375 或 :378），随后 :392 还用 `spf_core_priv->dev->of_node` 做 `of_platform_populate`。remove（:439-447，见摘录）既没有 `cancel_work_sync`，又先调 `gpr_driver_unregister`（同步触发 `spf_core_exit`，后者在 :316 也抢同一把 `spf_core_priv->lock`，最长被阻塞 300s），等锁释放后在 :446 直接执行 `spf_core_priv = NULL`。锁释放瞬间 worker 的 `spf_core_is_apm_ready` 返回与 remove 的 :446 赋值构成竞争：worker 走到 :375/:378（false 分支同样解引用 `spf_core_priv->dev`！）时 `spf_core_priv` 已被置 NULL 而直接空指针 Oops，或在 :390-398 访问 remove 返回后已 devm 释放的结构体（UAF）。`spf_core_driver`（:458-466）未设 `suppress_bind_attrs`，sysfs unbind 即可触发 remove；`is_initial_boot` 在 :398 首次执行后永久置 false，因此窗口限定在初始引导枚举阶段或 ADSP/APM 未及时 ready 的最长 300s 等待期，故定 P3。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/dsp/spf-core.c
  +++ b/techpack/audio/dsp/spf-core.c
  @@ -442,9 +442,10 @@
   #endif
   {
   	//snd_event_client_deregister(&pdev->dev);
  -        gpr_driver_unregister(&qcom_spf_core_driver);
  +	if (spf_core_priv)
  +		cancel_work_sync(&spf_core_priv->add_chld_dev_work);
  +	gpr_driver_unregister(&qcom_spf_core_driver);
   	spf_core_priv = NULL;
  -	digital_cdc_rsc_mgr_exit();
   #if LINUX_VERSION_CODE < KERNEL_VERSION(6, 10, 0)
   	return 0;
   #endif
  ```

### [MLG-34] P3 Gap 3 — cnss_misc_deinit 未取消 recovery_work 且非同步删除 fw_boot_timer

- **原分组候选编号**：`G5-4`
- **精确位置**：`src/ack-7.3/drivers/net/wireless/cnss2/main.c:3530-3533`
- **函数 / 所属模块（DSU 实测状态）**：cnss_misc_deinit（cnss2.ko）
- **触发场景**：模块卸载/unbind 与 recovery_work 或 fw_boot_timer 并发时
- **关键源码摘录**（`src/ack-7.3/drivers/net/wireless/cnss2/main.c:3528-3532`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	unregister_reboot_notifier(&plat_priv->reboot_nb);
  	unregister_pm_notifier(&cnss_pm_notifier);
  	timer_delete(&plat_priv->fw_boot_timer);
  	wakeup_source_unregister(plat_priv->recovery_ws);
  	cnss_deinit_sol_gpio(plat_priv);
  ```
- **触发路径与根因**：

  本内核配置中 `CONFIG_MSM_SUBSYSTEM_RESTART` 未启用（`/tmp/audit/config` 中无该项），故编译的是 `:1586-1605` 非空 `cnss_recovery_work_handler` 分支（执行 `cnss_bus_dev_shutdown`/`ramdump`/`msleep(POWER_RESET_MIN_DELAY_MS)`/`cnss_bus_dev_powerup` 并在失败时 `__pm_relax(plat_priv->recovery_ws)`）。该 work 由 EXPORT_SYMBOL 导出的 `cnss_device_crashed` 在 `:1615` `schedule_work(&plat_priv->recovery_work)` 入队到 `system_wq`（不在 `event_wq` 上，`cnss_event_work_deinit` 的 `destroy_workqueue(event_wq)` 不会刷掉它）。`cnss_misc_deinit` 既不 `cancel_work_sync(&plat_priv->recovery_work)`，也用非同步 `timer_delete(&plat_priv->fw_boot_timer)`，随后就 `wakeup_source_unregister(plat_priv->recovery_ws)`。`plat_priv` 为 `devm_kzalloc` 分配（`:3644`），模块卸载/unbind 后释放，未完成的 work 或定时器回调会访问已注销的 `recovery_ws` 及已释放的 `plat_priv`（UAF）。

  **主审补充 / 合入注意事项**：工作名 `recovery_work` 请在合入前与 `struct cnss_plat_data` 声明核对（若实际字段名不同以声明为准，核心改动是 `timer_delete`→`timer_delete_sync` 并在释放 `sram_dump`/wakeup_source 前 `cancel_work_sync`）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/net/wireless/cnss2/main.c
  +++ b/drivers/net/wireless/cnss2/main.c
  @@ -3527,7 +3527,9 @@
   	device_init_wakeup(&plat_priv->plat_dev->dev, false);
   	unregister_reboot_notifier(&plat_priv->reboot_nb);
   	unregister_pm_notifier(&cnss_pm_notifier);
  -	timer_delete(&plat_priv->fw_boot_timer);
  +	cancel_work_sync(&plat_priv->recovery_work);
  +	complete_all(&plat_priv->recovery_complete);
  +	timer_delete_sync(&plat_priv->fw_boot_timer);
   	wakeup_source_unregister(plat_priv->recovery_ws);
   	cnss_deinit_sol_gpio(plat_priv);
   	kfree(plat_priv->sram_dump);
  ```

### [MLG-35] P3 Gap 3 — pci-msm pcie_init/pcie_exit 回滚与反注册顺序错误，漏注销 PCI/rpmsg 驱动

- **原分组候选编号**：`G5-5`
- **精确位置**：`src/ack-7.3/drivers/pci/controller/pci-msm.c:6949-6985`
- **函数 / 所属模块（DSU 实测状态）**：pcie_init / pcie_exit（pci_msm_drv.ko，subsys_initcall_sync）
- **触发场景**：模块 init 部分失败或 rmmod 退出路径
- **关键源码摘录**（`src/ack-7.3/drivers/pci/controller/pci-msm.c:6949-6953`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	mpcie_wq = alloc_ordered_workqueue("mpcie_wq",
  						WQ_MEM_RECLAIM | WQ_HIGHPRI);
  	if (!mpcie_wq)
  		return -ENOMEM;
  ```
- **触发路径与根因**：

  1. `pcie_exit` 在 `:6977` 先 `destroy_workqueue(mpcie_wq)`，之后 `:6979` 才 `platform_driver_unregister(&msm_pcie_driver)`。而 `drv_disable_pc_work`/`drv_enable_pc_work` 是通过 `queue_work(mpcie_wq, ...)`（`:6861`、`:8045`）入队到 `mpcie_wq` 的，且 `msm_pcie_drv_notify_client`/`msm_pcie_pm_control` 在 remove 回调或并发 DRV 事件路径中仍可访问它们——先销毁 workqueue 再反注册触发 remove 的驱动属于典型退出顺序倒置。
    2. `pcie_exit` 完全没有 `pci_unregister_driver(&msm_pci_driver)`（`:6945` 注册）、没有 `unregister_rpmsg_driver(&msm_pcie_drv_rpmsg_driver)`（`:6958` 注册），也没有 `cancel_work_sync(&pcie_drv.drv_connect)`（`drv_connect` 用 `schedule_work` 入队 `system_wq`，`:4750`、`:6641`、`:8127`）。模块代码被卸载后这些仍注册的内核回调指向已释放内存（UAF）。
    3. `pcie_init` 在 `:6945` `pci_register_driver` 成功后，若 `:6949` `alloc_ordered_workqueue` 返回 NULL，`:6952` 直接 `return -ENOMEM`，漏掉 `pci_unregister_driver(&msm_pci_driver)`，同样留下指向已卸载模块代码的注册态 `pci_driver`。

  **主审补充 / 合入注意事项**：原代码先 `destroy_workqueue(mpcie_wq)` 再 `platform_driver_unregister`（remove 里 DRV 通知可能往该 wq 投 work），且退出从不调 `pci_unregister_driver`/`unregister_rpmsg_driver`，init 失败回滚同样漏注销。若 rpmsg 注册失败但 `ret` 被后续 `platform_driver_register` 覆盖成 0，反注册未注册的 rpmsg driver 是安全的（内核按链表遍历匹配）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/pci/controller/pci-msm.c
  +++ b/drivers/pci/controller/pci-msm.c
  @@ -6948,8 +6948,10 @@
   
   	mpcie_wq = alloc_ordered_workqueue("mpcie_wq",
   						WQ_MEM_RECLAIM | WQ_HIGHPRI);
  -	if (!mpcie_wq)
  +	if (!mpcie_wq) {
  +		pci_unregister_driver(&msm_pci_driver);
   		return -ENOMEM;
  +	}
   
   	pcie_drv.nb.notifier_call = msm_pcie_ssr_notifier;
   	INIT_WORK(&pcie_drv.drv_connect, msm_pcie_drv_connect_worker);
  @@ -6961,8 +6963,11 @@
   			ret);
   
   	ret = platform_driver_register(&msm_pcie_driver);
  -	if (ret)
  +	if (ret) {
  +		unregister_rpmsg_driver(&msm_pcie_drv_rpmsg_driver);
   		destroy_workqueue(mpcie_wq);
  +		pci_unregister_driver(&msm_pci_driver);
  +	}
   
   	return ret;
   }
  @@ -6973,10 +6978,11 @@
   
   	pr_info("PCIe: %s\n", __func__);
   
  +	platform_driver_unregister(&msm_pcie_driver);
  +	unregister_rpmsg_driver(&msm_pcie_drv_rpmsg_driver);
  +	pci_unregister_driver(&msm_pci_driver);
   	if (mpcie_wq)
   		destroy_workqueue(mpcie_wq);
  -
  -	platform_driver_unregister(&msm_pcie_driver);
   
   	msm_pcie_debugfs_exit();
   
  ```

---

## Gap 4：资源引用计数非对称、错误回滚与映射/状态漏洞（确认 39 条）

### [MLG-36] P1 Gap 4 — _sde_cp_crtc_set_ltm_buffer 失败回滚循环误用 [i] 而非 [j]，确定性 NULL 解引用

- **原分组候选编号**：`G1-9`
- **精确位置**：`src/ack-7.3/techpack/display/msm/sde/sde_color_processing.c:4081（分配循环 :4012）`
- **函数 / 所属模块（DSU 实测状态）**：_sde_cp_crtc_set_ltm_buffer（msm_drm.ko，DSU 已加载；LTM CRTC 属性注册于 :3098）
- **触发场景**：运行时可达（DRM master 提交 LTM buffer blob 属性 ioctl）
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/sde/sde_color_processing.c:4081-4085`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	for (j = 0; j < i; j++) {
  		if (sde_crtc->ltm_buffers[i]->aspace)
  			msm_gem_put_iova(sde_crtc->ltm_buffers[i]->gem,
  				sde_crtc->ltm_buffers[i]->aspace);
  		if (sde_crtc->ltm_buffers[i]->gem)
  ```
- **触发路径与根因**：

  分配循环 `for (i = 0; i < num; i++)`（4012，`num = buf_cfg->num_of_buffers` 限制在 `1..LTM_BUFFER_SIZE`，`LTM_BUFFER_SIZE=5` 见 `techpack/display/include/uapi/display/drm/msm_drm_pp.h:490`，数组成员 `ltm_buffers[LTM_BUFFER_SIZE]` 见 `sde_crtc.h:430`）任一槽位失败均 `goto exit`。`exit` 回滚循环 `for (j = 0; j < i; j++)` 内部所有访问却写的是索引 `[i]` 而非 `[j]`：
  - **触发链**：CRTC blob 属性 `SDE_DSPP_LTM_SET_BUF_V1` 注册于 `sde_color_processing.c:3098-3102`，经 `_set_ltm_buffers_feature`（`641-661`）调用本函数。用户（持 DRM master 或经过授权 ioctl 的进程）提交 `num_of_buffers = 3`，`fds[0]`、`fds[1]` 为合法且尺寸达标的 framebuffer ID，`fds[2]` 填不存在的 ID。循环在 `i=2` 时 4019 `drm_framebuffer_lookup` 返回 NULL（4020-4023）`goto exit`。
  - **崩溃过程**：`j=0` 第一轮就释放并 `kfree(ltm_buffers[2])` 再置 `ltm_buffers[2] = NULL`（4089-4090）；`j=1` 第二轮 4082 立即执行 `sde_crtc->ltm_buffers[2]->aspace`，解引用 NULL 导致内核 oops。若槽位 `i` 的 `kzalloc` 在 4015 返回 NULL（`-ENOMEM`），`j=0` 第一轮即 NULL 解引用。若 `i>1` 且第一轮 kfree 后地址又被并发复用，还会反复 `msm_gem_put_iova`/`drm_framebuffer_put` 同一槽位造成引用下溢。
  - **反向泄漏**：当 `i=0` 失败（如 `fds[0]` 不存在）时 `j < 0` 循环一次都不执行，已分配在 `ltm_buffers[0]` 的结构体与 `drm_framebuffer_lookup` 引用全部泄漏（`ltm_buffer_cnt` 仍为 0 无人回收）。修复为遍历整个固定数组槽位并跳过 NULL 槽，同时只在 `kva` 已获取时 `msm_gem_put_vaddr`（对应 `msm_gem_put_vaddr` 内 `WARN_ON(vmap_count < 1)`，`msm_gem.c:773`）。

  **主审补充 / 合入注意事项**：主审补充：若第 i>0 次迭代 kzalloc 返回 NULL 或 lookup 失败，原回滚循环第一轮就解引用 ltm_buffers[i]（为 NULL 或刚 kfree 后置 NULL），在 `CONFIG_PANIC_ON_OOPS=y`（cmdline `panic=10`）下直接整机 panic 重启。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/sde/sde_color_processing.c
  +++ b/techpack/display/msm/sde/sde_color_processing.c
  @@ -4078,16 +4078,19 @@
   
   	return;
   exit:
  -	for (j = 0; j < i; j++) {
  -		if (sde_crtc->ltm_buffers[i]->aspace)
  -			msm_gem_put_iova(sde_crtc->ltm_buffers[i]->gem,
  -				sde_crtc->ltm_buffers[i]->aspace);
  -		if (sde_crtc->ltm_buffers[i]->gem)
  -			msm_gem_put_vaddr(sde_crtc->ltm_buffers[i]->gem);
  -		if (sde_crtc->ltm_buffers[i]->fb)
  -			drm_framebuffer_put(sde_crtc->ltm_buffers[i]->fb);
  -		kfree(sde_crtc->ltm_buffers[i]);
  -		sde_crtc->ltm_buffers[i] = NULL;
  +	for (j = 0; j < LTM_BUFFER_SIZE; j++) {
  +		if (!sde_crtc->ltm_buffers[j])
  +			continue;
  +		if (sde_crtc->ltm_buffers[j]->aspace)
  +			msm_gem_put_iova(sde_crtc->ltm_buffers[j]->gem,
  +				sde_crtc->ltm_buffers[j]->aspace);
  +		if (sde_crtc->ltm_buffers[j]->gem &&
  +				!IS_ERR_OR_NULL(sde_crtc->ltm_buffers[j]->kva))
  +			msm_gem_put_vaddr(sde_crtc->ltm_buffers[j]->gem);
  +		if (sde_crtc->ltm_buffers[j]->fb)
  +			drm_framebuffer_put(sde_crtc->ltm_buffers[j]->fb);
  +		kfree(sde_crtc->ltm_buffers[j]);
  +		sde_crtc->ltm_buffers[j] = NULL;
   	}
   }
   
  ```

### [MLG-37] P1 Gap 4 — cam_iommu_map_sg 用 size_t 吞掉 7.3 iommu_map_sg 的 ssize_t 负错误码，映射失败谎报成功并写入巨大 len

- **原分组候选编号**：`G2-8`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_utils/cam_compat.c:622-633（调用方 techpack/camera/drivers/cam_smmu/cam_smmu_api.c:2120,2178-2195）`
- **函数 / 所属模块（DSU 实测状态）**：cam_iommu_map_sg / cam_smmu_map_buffer_validate（camera.ko，DSU 已加载 Used by=44）
- **触发场景**：运行时可达（相机 SMMU SHARED 区域 IOVA 映射失败，如 GFP_ATOMIC 页表分配 -ENOMEM/-EINVAL）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_smmu/cam_smmu_api.c:2178-2182`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		size = cam_iommu_map_sg(domain, iova, table->sgl, table->orig_nents,
  				prot);
  
  		if (size < 0) {
  			CAM_ERR(CAM_SMMU, "IOMMU mapping failed");
  ```
- **触发路径与根因**：

  主审核实的 ACK 7.3 返回类型语义 Gap：
  1. 7.3 `iommu_map_sg` 原型为 `ssize_t`（`include/linux/iommu.h:978`、`drivers/iommu/iommu.c:2904`），失败（如页表分配失败、参数错误、sync 失败）时在内部回滚已映射部分后 `return ret`（负 errno，:2977-2981）。
  2. 相机兼容封装 `cam_iommu_map_sg` 返回类型却是 `size_t`（`cam_compat.c:622` 及 :635 另一版本分支），内部 `size_t size = iommu_map_sg(..., GFP_ATOMIC)`（:626-631）把负错误码转成 `0xfffffffffffffff4` 级别的巨大无符号整数。
  3. 调用方 `cam_smmu_map_buffer_validate` 的 `size` 也是 `size_t`（`cam_smmu_api.c:2120`），`if (size < 0)`（:2181）恒为假，走进 `else` 把 `*paddr_ptr = iova`（有效非零 IOVA）和 `*len_ptr = size`（巨大值）写入（:2193-2194），`:2261` 非零检查通过并在 `:2278` `return 0` 谎报成功。`mapping_info->len` 随后带着巨大值挂入 `smmu_buf_list`，释放路径 `cam_smmu_unmap_buf_and_remove_from_list` 以 `mapping_info->len` 做 `iommu_unmap`（:2405）与 `cam_smmu_free_iova`（:2416），会破坏相邻 IOVA 映射和分配器元数据。
  4. 另有第三处调用点 `:2692` 用 `cam_iommu_map_sg(...) != virt_len` 判断（负值转无符号后不等于 `virt_len`，能识别失败），本补丁重点修 `:2178` 分支（另 `:1999` 的 `cam_smmu_reserve_buf_region` 局部 `size` 也是 `size_t`，需配合 G2-9 一起改为 `ssize_t` 或做负值判断）。

  **主审补充 / 合入注意事项**：底层铁证：7.3 `drivers/iommu/iommu.c:2904` `iommu_map_sg` 返回 `ssize_t`，`out_err:`（:2977-2981）回滚已映射页后返回负 `ret`；`cam_compat.c:628` 以 `GFP_ATOMIC` 调用并将其赋给 `size_t`。原代码 `:2194` 会把 `0xfffffffffffffff4` 之类的巨大值写进 `*len_ptr`，`:2261` 非零检查通过并 `return 0`，后续按巨大 `mapping_info->len` 做 `iommu_unmap`/`free_iova` 破坏相邻映射和 IOVA 分配器。注意 `:1915`/`1999-2004` 的 `cam_smmu_reserve_buf_region` 局部 `size` 也是 `size_t`，合入本补丁时应一并改为 `ssize_t`（与 G2-9 合并改）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_utils/cam_compat.c
  +++ b/techpack/camera/drivers/cam_utils/cam_compat.c
  @@ -619,11 +619,11 @@
   #endif
   
   #if KERNEL_VERSION(6, 2, 0) <= LINUX_VERSION_CODE
  -size_t cam_iommu_map_sg(struct iommu_domain *domain,
  +ssize_t cam_iommu_map_sg(struct iommu_domain *domain,
   	dma_addr_t iova_start, struct scatterlist *sgl,
   	uint64_t orig_nents, int prot)
   {
  -	size_t size = 0;
  +	ssize_t size = 0;
   
   	size = iommu_map_sg(domain,
   			iova_start,
  @@ -632,11 +632,11 @@
   	return size;
   }
   #else
  -size_t cam_iommu_map_sg(struct iommu_domain *domain,
  +ssize_t cam_iommu_map_sg(struct iommu_domain *domain,
   	dma_addr_t iova_start, struct scatterlist *sgl,
   	uint64_t orig_nents, int prot)
   {
  -	size_t size = 0;
  +	ssize_t size = 0;
   
   	size = iommu_map_sg(domain, iova_start,
   			sgl, orig_nents,
  
  --- a/techpack/camera/drivers/cam_utils/cam_compat.h
  +++ b/techpack/camera/drivers/cam_utils/cam_compat.h
  @@ -97,7 +97,7 @@
   	size_t firmware_start, phys_addr_t fw_hdl, size_t firmware_len,
   	int prot);
   
  -size_t cam_iommu_map_sg(struct iommu_domain *domain,
  +ssize_t cam_iommu_map_sg(struct iommu_domain *domain,
   	dma_addr_t iova_start, struct scatterlist *sgl, uint64_t orig_nents,
   	int prot);
   
  
  --- a/techpack/camera/drivers/cam_smmu/cam_smmu_api.c
  +++ b/techpack/camera/drivers/cam_smmu/cam_smmu_api.c
  @@ -2117,7 +2117,7 @@
   	struct dma_buf_attachment *attach = NULL;
   	struct sg_table *table = NULL;
   	struct iommu_domain *domain;
  -	size_t size = 0;
  +	ssize_t size = 0;
   	unsigned long iova = 0;
   	int rc = 0;
   	struct timespec64 ts1, ts2;
  @@ -2180,12 +2180,12 @@
   
   		if (size < 0) {
   			CAM_ERR(CAM_SMMU, "IOMMU mapping failed");
  -			rc = cam_smmu_free_iova(iova,
  -				size, iommu_cb_set.cb_info[idx].handle);
  -			if (rc)
  +			rc = (int)size;
  +			if (cam_smmu_free_iova(iova, *len_ptr,
  +					iommu_cb_set.cb_info[idx].handle))
   				CAM_ERR(CAM_SMMU, "IOVA free failed");
  -			rc = -ENOMEM;
   			goto err_unmap_sg;
  +		}
   		} else {
   			CAM_DBG(CAM_SMMU,
   				"iommu_map_sg returned iova=%pK, size=%zu",
  ```

### [MLG-38] P2 Gap 4 — dsi_ctrl_buffer_deinit 对多个 ctrl 共享的 tx_cmd_buf 直接调 msm_gem_free_object，导致重复释放/链表破坏

- **原分组候选编号**：`G1-10`
- **精确位置**：`src/ack-7.3/techpack/display/msm/msm_gem.c:1939-1950（共享赋值 dsi_display.c:560，释放循环 :6064）`
- **函数 / 所属模块（DSU 实测状态）**：dsi_ctrl_buffer_deinit（msm_drm.ko）
- **触发场景**：组件 bind 失败回滚（dsi_display.c:5882/6012）或主组件 deinit 时（`msm_drm` suppress_bind_attrs=true 禁 sysfs unbind，但 bind 错误路径日常可达）
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/dsi/dsi_ctrl.c:1939-1943`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (dsi_ctrl->tx_cmd_buf) {
  		aspace = dsi_ctrl_get_aspace(dsi_ctrl,
  				MSM_SMMU_DOMAIN_UNSECURE);
  		if (!aspace) {
  			DSI_CTRL_ERR(dsi_ctrl, "failed to get address space\n");
  ```
- **触发路径与根因**：

  `display->tx_cmd_buf` 在 `dsi_display.c:506` 只 `msm_gem_new` 一次，并在 `:554-561` 无 `drm_gem_object_get` 地赋给每个 ctrl（`dsi_ctrl_buffer_init` 全仓无调用者，非独立分配）。`msm_gem_free_object`（`msm_gem.c:864-916`）注释明确 `don't call directly! Use drm_gem_object_put()`，内部直接 `list_del(&msm_obj->mm_list)`、`drm_gem_object_release`、`kfree`。liuqin 双控下两个 ctrl 的 `tx_cmd_buf` 指向同一对象，任一循环连续调用 `dsi_ctrl_drv_deinit`（如 `dsi_display_bind` :5882/:6012 失败回滚或 unbind :6064）都会对同一 GEM 二次 `list_del`/`kfree`。

  **主审补充 / 合入注意事项**：最小完整修复：`dsi_ctrl_buffer_deinit` 只清借用指针 `dsi_ctrl->tx_cmd_buf = NULL`（上方 diff 已验证）；同时在 `dsi_display` 唯一所有者处（`_dsi_display_dev_deinit` 或 `dsi_display_unbind` 末尾）对 `display->tx_cmd_buf` 执行一次 `msm_gem_put_vaddr(display->tx_cmd_buf); drm_gem_object_put(display->tx_cmd_buf); display->tx_cmd_buf = NULL;`（`msm_gem_put_iova` 在 7.3 `msm_gem.c:596-605` 为空 TODO 实现）。这样每个借用方只置 NULL，所有者释放且仅释放一次，彻底消除二次 free。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/dsi/dsi_ctrl.c
  +++ b/techpack/display/msm/dsi/dsi_ctrl.c
  @@ -1934,21 +1934,8 @@
   
   static int dsi_ctrl_buffer_deinit(struct dsi_ctrl *dsi_ctrl)
   {
  -	struct msm_gem_address_space *aspace = NULL;
  -
  -	if (dsi_ctrl->tx_cmd_buf) {
  -		aspace = dsi_ctrl_get_aspace(dsi_ctrl,
  -				MSM_SMMU_DOMAIN_UNSECURE);
  -		if (!aspace) {
  -			DSI_CTRL_ERR(dsi_ctrl, "failed to get address space\n");
  -			return -ENOMEM;
  -		}
  -
  -		msm_gem_put_iova(dsi_ctrl->tx_cmd_buf, aspace);
  -
  -		msm_gem_free_object(dsi_ctrl->tx_cmd_buf);
  -		dsi_ctrl->tx_cmd_buf = NULL;
  -	}
  +	/* tx_cmd_buf is owned by dsi_display and shared by all ctrls */
  +	dsi_ctrl->tx_cmd_buf = NULL;
   
   	return 0;
   }
  ```

### [MLG-39] P2 Gap 4 — sde_kms_pd_enable genpd power_on 的 pm_runtime_get_sync 失败漏 pm_runtime_put_noidle

- **原分组候选编号**：`G1-13`
- **精确位置**：`src/ack-7.3/techpack/display/msm/sde/sde_kms.c:4645-4649`
- **函数 / 所属模块（DSU 实测状态）**：sde_kms_pd_enable（msm_drm.ko，DSU 已加载）
- **触发场景**：genpd power_on 调用 pm_runtime_get_sync 返回负错误时
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/sde/sde_kms.c:4645-4649`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	rc = pm_runtime_get_sync(sde_kms->dev->dev);
  	rc = (rc > 0) ? 0 : rc;
  	SDE_EVT32(rc, genpd->device_count);
  
  	return rc;
  ```
- **触发路径与根因**：

  genpd `power_on` 回调 `sde_kms_pd_enable` 调用 `pm_runtime_get_sync` 后将正值归一化为 0，负值原样 `return rc`（4645-4649），对应的 `sde_kms_pd_disable`（4652-4658）则执行 `pm_runtime_put_sync`。
  底层证据：`include/linux/pm_runtime.h:511-514` 的 `pm_runtime_get_sync` 直接 `return __pm_runtime_resume(dev, RPM_GET_PUT);`，文档规定即使返回错误调用者仍需补一次 `put`（同文件 516-527 行 `pm_runtime_get_active` 就是正确范例：`ret = __pm_runtime_resume(...)` 后 `if (ret < 0) { pm_runtime_put_noidle(dev); return ret; }`，而 `pm_runtime_resume_and_get` 内部已代做这一步）。因此每次 resume 失败，本回调都会净增 1 个未配对 `usage_count`，累积后设备无法进入 runtime suspend。

  **主审补充 / 合入注意事项**：与 G3-7 `kgsl_open` 同一机制（`pm_runtime.h:505-506`）：usage_count 在失败时已 +1，直接 `return rc` 泄漏引用，导致 `sde_kms->dev->dev` 后续无法正常 runtime suspend。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/sde/sde_kms.c
  +++ b/techpack/display/msm/sde/sde_kms.c
  @@ -4643,6 +4643,8 @@
   	SDE_DEBUG("\n");
   
   	rc = pm_runtime_get_sync(sde_kms->dev->dev);
  +	if (rc < 0)
  +		pm_runtime_put_noidle(sde_kms->dev->dev);
   	rc = (rc > 0) ? 0 : rc;
   	SDE_EVT32(rc, genpd->device_count);
   
  ```

### [MLG-40] P2 Gap 4 — msm_gem_get_buffer 丢弃 msm_gem_smmu_address_space_get 返回值，检查 NULL aspace 得 PTR_ERR(NULL)=0 假成功并在 exit 误减 vmap_count

- **原分组候选编号**：`G1-3`
- **精确位置**：`src/ack-7.3/techpack/display/msm/msm_gem.c:1336-1344（exit :1364-1367）`
- **函数 / 所属模块（DSU 实测状态）**：msm_gem_get_buffer（msm_drm.ko；调用方 sde_crtc.c:2652 帧数据 buffer 属性路径）
- **触发场景**：运行时 CRTC 属性设置含 NULL-aspace 或过小 GEM buffer 时
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/msm_gem.c:1336-1340`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	msm_gem_smmu_address_space_get(dev, MSM_SMMU_DOMAIN_UNSECURE);
  
  	if (PTR_ERR(msm_gem->aspace) == -ENODEV) {
  		DRM_DEBUG("IOMMU not present, relying on VRAM.");
  	} else if (IS_ERR_OR_NULL(msm_gem->aspace)) {
  ```
- **触发路径与根因**：

  1336 行只调用 `msm_gem_smmu_address_space_get(...)` 却丢弃返回值，1338-1343 检查的仍是旧的 `msm_gem->aspace` 字段：若该字段非 NULL 但本次查询已失败，或字段为 NULL（`msm_gem.c:1008-1011` 在 GEM 创建时若取 aspace 失败就把 `msm_obj->aspace` 置为 `NULL`），会走 `else if (IS_ERR_OR_NULL(msm_gem->aspace))` 分支执行 `ret = PTR_ERR(msm_gem->aspace)` —— 当字段为 NULL 时 `PTR_ERR(NULL) == 0`，`goto exit` 后 1367 `return ret` 返回 **0 成功**，而 `msm_gem_get_iova`（1346）根本没执行，`msm_gem->iova` 保持 0 或旧值，后续硬件按该 iova 取帧数据地址。
  底层证据：`msm_gem_smmu_address_space_get`（`techpack/display/msm/msm_drv.c:2072-2099`）所有失败分支均返回 `ERR_PTR(-ENODEV/-EINVAL)`，永不返回 NULL。另外，aspace 失败跳到 `exit` 时 1365 调用 `msm_gem_put_buffer`，后者无条件调 `msm_gem_put_vaddr`（`msm_gem.c:768-775`：`WARN_ON(msm_obj->vmap_count < 1); msm_obj->vmap_count--`），但本路径尚未调用 `msm_gem_get_vaddr`（1352），会触发 WARN 并把 `vmap_count` 减成 -1。上述修复在 aspace 失败分支直接 `return ret` 避开不平衡 put，并用 `IS_ERR(aspace) ? PTR_ERR(aspace) : -EINVAL` 保证错误码非 0；`-ENODEV` 走 VRAM 分支时保持原代码继续用旧 `msm_gem->aspace` 调 `msm_gem_get_iova` 的最小原语义（`msm_gem_get_aspace_device(NULL)` 在 `msm_gem_vma.c:304` 对 NULL aspace 安全返回 NULL）。

  **主审补充 / 合入注意事项**：主审修正：原补丁只在 aspace 分支绕开 `exit` 还不够——:1331 尺寸检查失败和 :1347 `msm_gem_get_iova` 失败跳 `exit` 时同样还没执行 :1352 `msm_gem_get_vaddr`，而 `msm_gem_put_buffer`（:1311）无条件调 `msm_gem_put_vaddr`（:773 `WARN_ON(vmap_count < 1)` 并把计数减成 -1）。上面补丁对未 get_vaddr 的错误路径直接 return，避开不平衡 WARN/计数下溢，同时修正 `aspace` 取值与 `NULL` 判断（原代码丢弃查询返回值且 `PTR_ERR(NULL)=0` 返回假成功）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/msm_gem.c
  +++ b/techpack/display/msm/msm_gem.c
  @@ -1333,14 +1333,20 @@
   		goto exit;
   	}
   
  -	msm_gem_smmu_address_space_get(dev, MSM_SMMU_DOMAIN_UNSECURE);
  -
  -	if (PTR_ERR(msm_gem->aspace) == -ENODEV) {
  -		DRM_DEBUG("IOMMU not present, relying on VRAM.");
  -	} else if (IS_ERR_OR_NULL(msm_gem->aspace)) {
  -		ret = PTR_ERR(msm_gem->aspace);
  -		DRM_ERROR("failed to get aspace");
  -		goto exit;
  +	{
  +		struct msm_gem_address_space *aspace =
  +			msm_gem_smmu_address_space_get(dev, MSM_SMMU_DOMAIN_UNSECURE);
  +
  +		if (IS_ERR(aspace)) {
  +			if (PTR_ERR(aspace) == -ENODEV) {
  +				DRM_DEBUG("IOMMU not present, relying on VRAM.");
  +			} else {
  +				ret = PTR_ERR(aspace);
  +				return ret;
  +			}
  +		} else {
  +			msm_gem->aspace = aspace;
  +		}
   	}
   
   	ret = msm_gem_get_iova(gem, msm_gem->aspace, &msm_gem->iova);
  @@ -1362,6 +1368,8 @@
   	return 0;
   
   exit:
  +	if (ret != 0)
  +		return ret;
   	msm_gem_put_buffer(gem);
   
   	return ret;
  ```

### [MLG-41] P2 Gap 4 — cam_mem_util_buffer_alloc 在 dma_buf_fd 失败（如 fd 耗尽 -EMFILE）时少放一次引用，永久泄漏整块 dmabuf

- **原分组候选编号**：`G2-10`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c:789-795（put_buf :803-805）`
- **函数 / 所属模块（DSU 实测状态）**：cam_mem_util_buffer_alloc（camera.ko；CAM_MEM_ALLOC ioctl 路径）
- **触发场景**：运行时可达（可访问相机控制节点的进程占满 RLIMIT_NOFILE 后反复分配内存）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c:789-793`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	get_dma_buf(*dmabuf);
  
  	*fd = dma_buf_fd(*dmabuf, O_CLOEXEC);
  	if (*fd < 0) {
  		CAM_ERR(CAM_MEM, "get fd fail, *fd=%d", *fd);
  ```
- **触发路径与根因**：

  7.3 `dma_buf_fd`（`drivers/dma-buf/dma-buf.c:789-804`）内部先 `get_unused_fd_flags`，若返回负值（如用户进程 fd 数达到 RLIMIT_NOFILE 触发 `-EMFILE`、系统 `-ENFILE`）在 `:797-798` **直接 `return fd`，不会调用 `fd_install`，也不消耗任何引用**。而相机此处先用 `dma_heap_buffer_alloc` 拿到初始引用（refcount=1），又在 `:789` 额外 `get_dma_buf(*dmabuf)` 把 refcount 加到 2（设计意图是 fd 持 1 份、slot 持 1 份）。当 `dma_buf_fd` 失败时进入 `put_buf` 只执行 **一次** `dma_buf_put`，refcount 停在 1，永远无人再释放这块缓冲区。攻击/异常路径确定性可达：拥有相机节点访问权限的进程只需打开大量文件占满自身 fd 上限，再反复调用相机内存分配 ioctl，每次失败都永久泄漏一块相机堆 dmabuf（常见几 MB 到几十 MB），直至系统内存耗尽；若命中 `PROTECTED_MODE`（经 `mem_buf_lend` 借给 CP_VM 的内存），还会导致安全内存无法正常回收。

  **主审补充 / 合入注意事项**：主审核实：`dma_buf_fd`（`drivers/dma-buf/dma-buf.c:796-798`）在 `get_unused_fd_flags` 失败时直接 return 负值，不消耗引用；此前 :789 `get_dma_buf` 已多加 1 份引用，故失败时需在落到 :804 `put_buf` 再 `dma_buf_put` 一次之前先补放一份（共 2 次 put，refcount 2→0）。顺带 `rc = *fd` 保留真实 `-EMFILE/-ENFILE` 而非统一覆盖成 `-EINVAL`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c
  +++ b/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c
  @@ -791,8 +791,10 @@
   	*fd = dma_buf_fd(*dmabuf, O_CLOEXEC);
   	if (*fd < 0) {
   		CAM_ERR(CAM_MEM, "get fd fail, *fd=%d", *fd);
  -		rc = -EINVAL;
  +		rc = *fd;
  +		dma_buf_put(*dmabuf);
   		goto put_buf;
  +	}
   	}
   
   	CAM_DBG(CAM_MEM, "Alloc success : len=%zu, *dmabuf=%pK, fd=%d, i_ino=%lu",
  ```

### [MLG-42] P2 Gap 4 — cam_mem_mgr_alloc_and_map 失败回滚漏解绑已建立的 SMMU 映射，且泄漏已安装但用户不可见的 fd

- **原分组候选编号**：`G2-11`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c:1033-1039,1074-1080（fd 安装于 :791/:960，fd_install 不可撤销）`
- **函数 / 所属模块（DSU 实测状态）**：cam_mem_mgr_alloc_and_map（camera.ko）
- **触发场景**：运行时 alloc_and_map 在 map_hw_va 成功后 KMD vmap 失败或 slot 获取/map_hw_va 失败
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c:1074-1078`，逐字摘自 HEAD 磁盘文件）：
  ```c
  map_kernel_fail:
  	mutex_unlock(&tbl.bufq[idx].q_lock);
  map_hw_fail:
  	cam_mem_put_slot(idx);
  slot_fail:
  ```
- **触发路径与根因**：

  两处独立回滚缺陷：
    1. **SMMU 映射泄漏**：当同时指定 `CAM_MEM_FLAG_KMD_ACCESS` 和 `HW_READ_WRITE`/`HW_SHARED_ACCESS` 时，代码先在 `:999` 成功完成 `cam_mem_util_map_hw_va`（为 1~N 个 SMMU handle 建立 IOVA 映射并把 `mapping_info` 挂到 `smmu_buf_list`），随后在 `:1034` 调 `cam_mem_util_map_cpu_va` 做 `dma_buf_vmap`。若 vmap 失败（内存碎片/vmalloc 区压力）`goto map_kernel_fail`，路径直接 `cam_mem_put_slot` 并 `dma_buf_put`，**从未调用 `cam_mem_util_unmap_hw_va` / `cam_smmu_unmap_user_iova`**。结果 SMMU 页表映射与 IOVA 区间永久泄漏，`smmu_buf_list` 里残留指向已被释放/复用状态 dmabuf 的 `mapping_info`。
    2. **已安装 fd 泄漏**：`cam_mem_util_buffer_alloc` 内部已调用 `dma_buf_fd` -> `fd_install` 把 fd 安装进当前 ioctl 进程的文件描述符表。`:1064` 只在成功时才把 `fd` 写进 `cmd->out.fd` 告知用户态。在 `:975` 之后（slot 获取失败、SMMU map 失败、`map_kernel_fail`）所有失败出口都只 `dma_buf_put(dmabuf)`，没有关闭已安装的 `fd`：用户态根本不知道这个 fd 号无法关闭，fd 和对应 dmabuf 文件引用一直挂到进程退出才回收（对于 `mem_buf_lend` 的受保护内存，意味着借出状态无法随失败及时回收）。7.3 源码 `drivers/dma-buf/dma-buf.c:811-815` 的注释也明确指出 `fd_install` 一旦发布便不能安全撤销，必须放在所有易失败工作之后或显式 `close_fd`（`close_fd` 在 `fs/file.c:746` 已 `EXPORT_SYMBOL`，模块可用）。

  **主审补充 / 合入注意事项**：主审纠正子代理细节：① `cam_mem_util_map_hw_va` 自身失败（:911-917 `multi_map_fail`）已回滚部分 SMMU 映射，故只有 `map_kernel_fail`（map_hw_va 已成功、map_cpu_va 失败）漏解 SMMU；② `cam_mem_util_unmap_hw_va(idx,...)` 此时不可用（`tbl.bufq[idx].dma_buf/hdls/num_hdl` 要到 :1047-1052 才填），所以上方 diff 直接用本地参数 `cmd->mmu_hdls`/`fd`/`dmabuf` 循环 unmap（SHARED 区域；IO 区域若定制使用可对应替换 region 常量）；③ 已 `fd_install` 的 fd 用户态收不到号（`cmd->out.fd` 仅在 :1064 成功时写），三条失败路径最终都汇到 `slot_fail`，在此处 `close_fd(fd)` 配 `dma_buf_put` 完整释放。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c
  +++ b/techpack/camera/drivers/cam_req_mgr/cam_mem_mgr.c
  @@ -5,7 +5,7 @@
    */
   
   #include <linux/module.h>
  -#include <linux/types.h>
  +#include <linux/fdtable.h>
   #include <linux/mutex.h>
   #include <linux/slab.h>
   #include <linux/dma-buf.h>
  @@ -1072,10 +1072,18 @@
   	return rc;
   
   map_kernel_fail:
  +	for (int i = 0; i < cmd->num_hdl; i++) {
  +		if (cmd->flags & CAM_MEM_FLAG_PROTECTED_MODE)
  +			cam_smmu_unmap_stage2_iova(cmd->mmu_hdls[i], fd, dmabuf);
  +		else
  +			cam_smmu_unmap_user_iova(cmd->mmu_hdls[i], fd, dmabuf, CAM_SMMU_REGION_SHARED);
  +	}
   	mutex_unlock(&tbl.bufq[idx].q_lock);
   map_hw_fail:
   	cam_mem_put_slot(idx);
   slot_fail:
  +	if (fd >= 0)
  +		close_fd(fd);
   	dma_buf_put(dmabuf);
   	return rc;
   }
  ```

### [MLG-43] P2 Gap 4 — cam_soc_util put_regulator 回滚对从未 enable 的 regulator 调 regulator_disable，触发 unbalanced disable WARN

- **原分组候选编号**：`G2-12`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_utils/cam_soc_util.c:3166-3174（get 于 :3021/:2498）`
- **函数 / 所属模块（DSU 实测状态）**：cam_soc_util_request_platform_resource（camera.ko，DSU 已加载）
- **触发场景**：相机 probe 后续 clk/pinctrl/GPIO/irq 申请失败回滚时（GPIO 被占用 -EBUSY 等场景可触发）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_utils/cam_soc_util.c:3169-3173`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	for (i = i - 1; i >= 0; i--) {
  		if (soc_info->rgltr[i]) {
  			regulator_disable(soc_info->rgltr[i]);
  			regulator_put(soc_info->rgltr[i]);
  			soc_info->rgltr[i] = NULL;
  ```
- **触发路径与根因**：

  该函数在 `:3015-3025` 只做 `cam_soc_util_get_regulator`（内部 `regulator_get`，见 `:2498`）获取 regulator 句柄，整个函数没有任何 `regulator_enable` 调用（正常释放函数 `cam_soc_util_release_platform_resource` 在 `:3222` 也只调 `regulator_put`）。但错误回滚标签 `put_regulator` 却对每个已获取的 `rgltr[i]` 先调 `regulator_disable`。7.3 `_regulator_disable`（`drivers/regulator/core.c:3263-3265`）有 `if (WARN(regulator->enable_count == 0, "unbalanced disables for %s\n", ...)) return -EIO;`——一旦失败回滚经过这里，每个已获取的 regulator 都会打出一条 `WARN` 调用栈 splat（若内核带 `panic_on_warn` 则直接 panic），随后才 `regulator_put`。
    触发条件并不罕见：只要前若干个 regulator get 成功（`i` 计数 >= 1），后续任意一步失败——例如 `request_irq` 失败（`:3038` 跳 `put_regulator`）、`clk_get` 或 shared clk wrapper 注册失败（`:3076`/`:3099`/`:3114`）、`cam_soc_util_request_pinctrl` 失败（`:3122`）、`cam_soc_util_request_gpio_table` 返回非零（`:3128`，GPIO 被占用 `-EBUSY` 时该函数返回非零）——都会跳进 `put_clk`（循环结束时 `i` 为 -1）再落进 `put_regulator`（`:3167-3168` 把 `i` 重置为 `num_rgltr`），对所有 regulator 执行非平衡 disable。

  **主审补充 / 合入注意事项**：`cam_soc_util_get_regulator`（:2498）只做 `regulator_get`，整个函数无 `regulator_enable`；正常释放函数（:3222）也只 `regulator_put`。7.3 `drivers/regulator/core.c:3263` `_regulator_disable` 有 `WARN(regulator->enable_count == 0, "unbalanced disables")`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_utils/cam_soc_util.c
  +++ b/techpack/camera/drivers/cam_utils/cam_soc_util.c
  @@ -3168,9 +3168,9 @@
   		i = soc_info->num_rgltr;
   	for (i = i - 1; i >= 0; i--) {
   		if (soc_info->rgltr[i]) {
  -			regulator_disable(soc_info->rgltr[i]);
   			regulator_put(soc_info->rgltr[i]);
   			soc_info->rgltr[i] = NULL;
  +		}
   		}
   	}
   
  ```

### [MLG-44] P2 Gap 4 — cam_smmu_reserve_buf_region 映射失败回滚后 return rc（rc==0）谎报成功，调用方拿到 IOVA=0

- **原分组候选编号**：`G2-9`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_smmu/cam_smmu_api.c:2004-2008（rc 初值 :1917，return :2030）`
- **函数 / 所属模块（DSU 实测状态）**：cam_smmu_reserve_buf_region（camera.ko，调用方 cam_mem_mgr.c:1877）
- **触发场景**：运行时相机预留内存区域 ioctl 映射失败时
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_smmu/cam_smmu_api.c:2004-2008`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (region_info->iova_len < size) {
  		CAM_ERR(CAM_SMMU,
  			"IOMMU mapping failed for size=%zu available iova_len=%zu",
  			size, region_info->iova_len);
  		goto err_unmap_sg;
  ```
- **触发路径与根因**：

  在 `cam_smmu_reserve_buf_region` 中，`rc` 在 `:1917` 被初始化为 `0`，执行到 `:1999` `cam_iommu_map_sg` 之前没有任何地方修改 `rc`。当 `size` 为 0（映射为空）或超出保留区域长度（包括 G2-8 中负错误码转成巨大 `size_t` 的情况）时，`if (region_info->iova_len < size)` 成立并跳到 `err_unmap_sg`（`:2019-2030`）：该标签做了 `cam_compat_dmabuf_unmap_attach` / `dma_buf_detach` / `dma_buf_put` 回滚，最后 `return rc`，返回的却是 **`rc == 0`（成功）**！
    调用者 `cam_mem_mgr_reserve_memory_region`（`cam_mem_mgr.c:1877-1883`）只凭 `if (rc)` 判断成败，因此把失败当成成功继续申请 slot（`:1888`），写入 `tbl.bufq[idx].vaddr = iova`（局部 `iova` 仍为 0，因为 `*iova` 只在成功分支 `:2012` 才赋值）并输出 `out->iova = 0`、`out->len = request_len`（若 `KMD_ACCESS` 则 `request_len` 为 `dmabuf->size`）。固件/相机引擎拿到未映射的 IOVA 0 去读写 -> 立即触发 SMMU fault / 数据写到错误地址；且此时 SMMU 内部 `is_buf_allocated` 仍为 false，后续释放与状态不一致。

  **主审补充 / 合入注意事项**：`rc` 从 :1917 初始化为 0 后到 :2008 无任何赋值，原代码 goto `err_unmap_sg` 清理后走到 :2030 `return rc` 返回 0；调用方 `cam_mem_mgr.c:1877-1883` 只判 `if (rc)`，于是拿局部 `iova=0` 写进 buffer 队列给硬件用，引发 SMMU fault。若与 G2-8 的 `ssize_t` 补丁一起合入，把判断条件改为 `size <= 0 || region_info->iova_len < (size_t)size` 并把局部 `size` 改为 `ssize_t`（同时 :2006 `%zu` 改 `%zd`）即可。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_smmu/cam_smmu_api.c
  +++ b/techpack/camera/drivers/cam_smmu/cam_smmu_api.c
  @@ -2001,11 +2001,13 @@
   		buf_info->table->sgl,
   		buf_info->table->orig_nents,
   		prot);
  -	if (region_info->iova_len < size) {
  +	if (size == 0 || region_info->iova_len < size) {
   		CAM_ERR(CAM_SMMU,
   			"IOMMU mapping failed for size=%zu available iova_len=%zu",
   			size, region_info->iova_len);
  +		rc = -EIO;
   		goto err_unmap_sg;
  +	}
   	}
   
   	*is_buf_allocated = true;
  ```

### [MLG-45] P2 Gap 4 — msm_cvp_remove 未过滤子设备，将 bus 子设备的 iris_hfi_device* drvdata 当 msm_cvp_core* 释放

- **原分组候选编号**：`G3-1`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/cvp.c:522-537（bus drvdata 设置 cvp_hfi.c:3297）`
- **函数 / 所属模块（DSU 实测状态）**：msm_cvp_remove（msm-eva.ko，DSU lsmod Used by=0，msm_cvp 驱动无 suppress_bind_attrs）
- **触发场景**：需 root 执行 rmmod msm_eva 或写 /sys/bus/platform/drivers/msm_cvp/unbind
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/cvp.c:531-535`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	core = dev_get_drvdata(&pdev->dev);
  	if (!core) {
  		dprintk(CVP_ERR, "%s invalid core", __func__);
  		return;
  	}
  ```
- **触发路径与根因**：

  1. `msm_cvp_driver` 的 `.probe = msm_cvp_probe`、`.remove = msm_cvp_remove`（`cvp.c:589-596`），其 `of_match_table = msm_cvp_plat_match` 同时匹配 `"qcom,msm-cvp"`、`"qcom,msm-cvp,context-bank"`、`"qcom,msm-cvp,bus"`、`"qcom,msm-cvp,mem-cdsp"`（`cvp.c:321-327`）。liuqin DT（`sm8475-xiaomi-liuqin.dts:2794-2845`）为每个 cvp 节点配置了 2 个 bus、3 个 context-bank、1 个 mem-cdsp 子节点，均被 `of_platform_populate` 创建并绑定同一 platform_driver。
    2. 这些子设备的 `dev_set_drvdata` 不是 `struct msm_cvp_core *`：bus 子设备在 `msm_cvp_populate_bus`（`msm_cvp_res_parse.c:500`）中设置 `bus->dev = dev`（即 bus 子设备自身的 `&pdev->dev`，调用链 `msm_cvp_probe_bus` -> `cvp_read_bus_resources_from_dt` L1134 传 `&pdev->dev`），随后 `__init_bus`（`cvp_hfi.c:3297`）执行 `dev_set_drvdata(bus->dev, device)`——这里的 `device` 是 **`struct iris_hfi_device *`**！context-bank / mem-cdsp 子设备则保持 drvdata = NULL。
    3. 移除路径：`msm_cvp_remove` 对所有子设备统一把 `dev_get_drvdata` 当作 `struct msm_cvp_core *`，执行 `cvp_hfi_deinitialize(core->hfi_type, core->device)`、`msm_cvp_free_platform_resources(&core->resources)`、`mutex_destroy(&core->lock)` 和 `kfree(core)`。
    4. 正常卸载顺序下，父设备或先解绑的 `msm_cvp_remove` 已通过 `cvp_hfi_deinitialize` -> `cvp_iris_hfi_delete_device` 把 `struct iris_hfi_device *` 在 `cvp_hfi.c:4761` `kfree(dev)` 释放。而 `cvp_iris_hfi_delete_device`（`cvp_hfi.c:4737-4762`）**不调用** `__deinit_bus` 或 `__deinit_resources`（`__deinit_bus` 只在 `__deinit_resources` `cvp_hfi.c:3474` 中被调用，后者在 remove 路径不执行），因此 bus 子设备的 `dev->driver_data` 仍是已释放的 `iris_hfi_device` 悬空指针（即便先 unbind bus 子设备，`device` 也是类型错误的结构体）。
    5. 结果：轮到任一 bus 子设备 unbind/remove 时，`msm_cvp_remove` 对已释放内存做类型混淆解释，`core->device` 取到垃圾偏移字段作为 `hdev` 传入 `cvp_hfi_deinitialize`，进而 `cvp_iris_hfi_delete_device(hdev->hfi_device_data)` 对野指针执行 `destroy_workqueue`/`free_irq`/`kfree`，最后 `kfree(core)` 对已释放的 `iris_hfi_device` 二次释放。在真机执行 `rmmod msm_eva` 或 `/sys/bus/platform/drivers/msm_cvp/unbind` 时构成确定性内核崩溃/内存破坏（日常桌面不卸载模块时不触发，但属于已加载模块的真实 remove 路径）。

  **主审补充 / 合入注意事项**：`msm_cvp_probe`（:504-515）区分了 `"qcom,msm-cvp"` 父设备与 bus/context-bank/mem-cdsp 子设备，而 `msm_cvp_remove` 未区分。bus 子设备 drvdata 被 `__init_bus`（:3297）设为 `struct iris_hfi_device *`，强转成 `msm_cvp_core *` 后访问 `core->hfi_type`/`core->resources`/`core->lock` 并 `kfree` → 类型混淆 + 二次释放。`msm_eva` 在 DSU lsmod 中 `Used by = 0`（context-bank/mem-cdsp drvdata 为 NULL 被 :532 挡住，bus 子设备非 NULL 必踩）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/cvp.c
  +++ b/techpack/eva/msm/eva/cvp.c
  @@ -527,9 +527,10 @@
   		dprintk(CVP_ERR, "%s invalid input %pK", __func__, pdev);
   		return;
   	}
  +	if (!of_device_is_compatible(pdev->dev.of_node, "qcom,msm-cvp"))
  +		return;
   
   	core = dev_get_drvdata(&pdev->dev);
  -	if (!core) {
   		dprintk(CVP_ERR, "%s invalid core", __func__);
   		return;
   	}
  ```

### [MLG-46] P2 Gap 4 — msm_cvp_populate_mem_cdsp 对 dev->of_node 错调 of_node_put，同时漏放 mem_node

- **原分组候选编号**：`G3-10`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/msm_cvp_res_parse.c:410-415`
- **函数 / 所属模块（DSU 实测状态）**：msm_cvp_populate_mem_cdsp（msm-eva.ko；liuqin DT mem-cdsp 节点配了 memory-region，probe 时必执行）
- **触发场景**：每次 boot `msm-eva` probe 执行（非 rmmod 专属路径！）
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/msm_cvp_res_parse.c:410-414`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	mem_node = of_parse_phandle(dev->of_node, "memory-region", 0);
  	if (mem_node) {
  		ret = of_reserved_mem_device_init_by_idx(dev,
  				dev->of_node, 0);
  		of_node_put(dev->of_node);
  ```
- **触发路径与根因**：

  调用链为子设备 `msm_cvp_probe_mem_cdsp`（`cvp.c:514`）-> `cvp_read_mem_cdsp_resources_from_dt` -> `msm_cvp_populate_mem_cdsp(&pdev->dev, ...)`（`msm_cvp_res_parse.c:1157`）。liuqin DT 中 `msm-cvp,mem-cdsp` 节点含 `memory-region = <&cdsp_eva_mem>`（`sm8475-xiaomi-liuqin.dts:2844`），故 `if (mem_node)` 在 probe 时成立。存在两处引用计数错误：
    1. L414 `of_node_put(dev->of_node)` 对 `dev->of_node` 执行了 `kobject_put`（`drivers/of/dynamic.c:47-51`），但此处从未对 `dev->of_node` 调过 `of_node_get`。该节点引用由 `platform_device_set_of_node` -> `platform_device_set_fwnode` 中 `fwnode_handle_get` 持有（`drivers/base/platform.c:743`），属于 platform 设备自身。未 get 先 put 会偷走设备持有的一份 kobject 引用；当后续设备释放或 DT 节点 put 时，该 `device_node` 的 kobject 引用会多减一次，存在引用下溢/节点提前释放风险。
    2. `mem_node` 来自 `of_parse_phandle`（+1 引用），函数无论成功或 `if (ret)` 失败返回（L419）均未调用 `of_node_put(mem_node)`，每次调用泄漏一个引用。作者本意应是对临时节点 `mem_node` 配对 `of_node_put` 却误写成了 `dev->of_node`。

  **主审补充 / 合入注意事项**：主审升级理由：`of_parse_phandle`（:410）给 `mem_node` +1 引用；`of_reserved_mem_device_init_by_idx`（`drivers/of/of_reserved_mem.c:715-725`）内部自己 parse 并 put 了它自己的 `target`，不会接管 `mem_node`。原代码错调 `of_node_put(dev->of_node)`——`dev->of_node` 属于设备核心持有引用，驱动多 put 一次导致活跃设备节点引用计数被错误递减（多次重试/热插拔可致节点提前释放 UAF），而 `mem_node` 反被漏放。改为 `of_node_put(mem_node)` 同时修正过放和漏放。注意 :419 `if (ret) return ret` 早退分支在改后也已先释放 `mem_node`，无泄漏。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/msm_cvp_res_parse.c
  +++ b/techpack/eva/msm/eva/msm_cvp_res_parse.c
  @@ -411,7 +411,7 @@
   	if (mem_node) {
   		ret = of_reserved_mem_device_init_by_idx(dev,
   				dev->of_node, 0);
  -		of_node_put(dev->of_node);
  +		of_node_put(mem_node);
   		if (ret) {
   			dprintk(CVP_ERR,
   				"Failed to initialize reserved mem, ret %d\n",
  ```

### [MLG-47] P2 Gap 4 — cvp_iris_hfi_delete_device 对 devm_ioremap 映射手动 iounmap，devres 残留导致解绑时二次 vunmap WARN

- **原分组候选编号**：`G3-3`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:4756-4757（devm_ioremap :3110,:3121）`
- **函数 / 所属模块（DSU 实测状态）**：cvp_iris_hfi_delete_device（msm-eva.ko）
- **触发场景**：需 rmmod/unbind（随后 devres_release_all 必触发）
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/cvp_hfi.c:4755-4758`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	free_irq(dev->cvp_hal_data->irq, dev);
  	iounmap(dev->cvp_hal_data->register_base);
  	iounmap(dev->cvp_hal_data->gcc_reg_base);
  	kfree(dev->cvp_hal_data);
  ```
- **触发路径与根因**：

  `hal->register_base` 是在 `__init_regs_and_interrupts`（`cvp_hfi.c:3114`）通过 `devm_ioremap(&res->pdev->dev, ...)` 分配的，`hal->gcc_reg_base` 在 L3122 同样通过 `devm_ioremap` 分配（未配置 `res->gcc_reg_base` 时保持 NULL）。`devm_ioremap` 会在父 `pdev`（`&res->pdev->dev`）的 devres 链表中登记 `devm_ioremap_release`（`lib/devres.c:17-20` 调 `iounmap(*(void __iomem **)res)`）。本函数直接用裸 `iounmap` 释放虚拟映射而不移除 devres 记录：第一次 `iounmap` 已通过 `generic_iounmap`（`mm/ioremap.c:60-65`）执行 `vunmap` 释放了 `vm_struct`。随后当父 pdev 解绑/释放触发 `devres_release_all`（`drivers/base/dd.c:598`）时，devres 再次对同一虚拟地址调 `iounmap` -> `vunmap`；7.3 `vunmap` 在 `mm/vmalloc.c:3535-3537` 对找不到 `vm_struct` 的地址直接 `WARN(1, "Trying to vunmap() nonexistent vm area (%p)\n")`。因此每次模块卸载/unbind 都触发确定性内核 WARN（若开启 `panic_on_warn` 则直接 panic）。

  **主审补充 / 合入注意事项**：`hal->register_base`（:3110）和 `gcc_reg_base`（:3121）均由 `devm_ioremap` 分配并登记在 pdev devres 链。手动 `iounmap` 后 devres 记录仍在，设备 detach `devres_release_all` 会再次 `iounmap` 同一地址，7.3 `vunmap` 找不到 `vm_struct` 触发 `WARN(1, "Trying to vunmap() nonexistent vm area")`。删除这两行裸 `iounmap` 交由 devres 释放即可（注意 `hal->gcc_reg_base` 在未配置时为 NULL 原先 iounmap(NULL) 无害，删掉后同样安全）。与 G3-2 改相邻行，合入时放在同一个 hunk 手工合并。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/cvp_hfi.c
  +++ b/techpack/eva/msm/eva/cvp_hfi.c
  @@ -4753,8 +4753,7 @@
   	destroy_workqueue(dev->cvp_workq);
   	destroy_workqueue(dev->iris_pm_workq);
   	free_irq(dev->cvp_hal_data->irq, dev);
  -	iounmap(dev->cvp_hal_data->register_base);
  -	iounmap(dev->cvp_hal_data->gcc_reg_base);
  +	/* register_base and gcc_reg_base are devm-managed; released by devres */
   	kfree(dev->cvp_hal_data);
   	kfree(dev->response_pkt);
   	kfree(dev->raw_packet);
  ```

### [MLG-48] P2 Gap 4 — msm_vidc_deinit_irq 对 devm_request_threaded_irq 申请的 IRQ 直接 free_irq 而非 devm_free_irq

- **原分组候选编号**：`G3-5`
- **精确位置**：`src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_probe.c:41-45（申请 :72-73，remove 调用 :357，probe 失败 :449->:522）`
- **函数 / 所属模块（DSU 实测状态）**：msm_vidc_deinit_irq（msm_video.ko，DSU lsmod 已加载）
- **触发场景**：msm_video remove 或 probe 后期 init_core_caps_fail 失败路径（devres_release_all 必走）
- **关键源码摘录**（`src/ack-7.3/techpack/video/driver/vidc/src/msm_vidc_probe.c:41-44`，逐字摘自 HEAD 磁盘文件）：
  ```c
  
  	if (dt->irq)
  		free_irq(dt->irq, core);
  	dt->irq = 0;
  ```
- **触发路径与根因**：

  IRQ 在 `msm_vidc_init_irq` 中通过 `devm_request_threaded_irq(&core->pdev->dev, dt->irq, ...)`（`msm_vidc_probe.c:72-73`）申请，devres 记录（`struct irq_devres`）保存在 `&core->pdev->dev` 上，其中冗余保存了原 IRQ 号和 `dev_id = core`。`msm_vidc_deinit_irq` 在 `__remove`（`msm_vidc_probe.c:357`）以及 probe 后期失败标签 `init_core_caps_fail`（`msm_vidc_probe.c:449` 跳转至 L522）被调用：它调用裸 `free_irq` 释放了 `irqaction`，却没有释放对应的 devm devres 节点（对照同函数 L47 的 `devm_iounmap` 是正确的配对释放方式，`free_irq` 的配对函数应为 `devm_free_irq`）。随后驱动框架 `device_unbind_cleanup`（`drivers/base/dd.c:598`，remove 后与 probe 失败时都会执行）调用 `devres_release_all` -> `devm_irq_release`（`kernel/irq/devres.c:23` `free_irq(this->irq, this->dev_id)`）第二次释放同一 IRQ：`dt->irq = 0` 挡不住 devres 里保存的原 IRQ 号，最终在 `kernel/irq/manage.c:1899` 命中 `WARN(1, "Trying to free already-free IRQ %d\n", irq)`。`msm_video` 在真机已加载，rmmod/unbind 或 `init_core_caps` 失败路径必现 WARN。

  **主审补充 / 合入注意事项**：devres 节点中保存的原 IRQ 号不因 `dt->irq = 0` 改变；裸 `free_irq` 后框架自动 `devres_release_all` -> `devm_irq_release` 再次 `free_irq` 触发 `Trying to free already-free IRQ` WARN 与异常释放路径。改用 `devm_free_irq` 会同时移除 devres 记录（需确认 dev_id 参数与 :72 传入的 `core` 一致——本补丁已写 `core`）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/video/driver/vidc/src/msm_vidc_probe.c
  +++ b/techpack/video/driver/vidc/src/msm_vidc_probe.c
  @@ -40,7 +40,7 @@
   		__func__, &dt->register_base, dt->register_size);
   
   	if (dt->irq)
  -		free_irq(dt->irq, core);
  +		devm_free_irq(&core->pdev->dev, dt->irq, core);
   	dt->irq = 0;
   
   	if (core->register_base_addr)
  ```

### [MLG-49] P2 Gap 4 — kgsl_open 中 pm_runtime_get_sync 失败直接 return 漏 pm_runtime_put，永久泄漏 usage_count

- **原分组候选编号**：`G3-7`
- **精确位置**：`src/ack-7.3/drivers/gpu/msm/kgsl.c:1456-1461`
- **函数 / 所属模块（DSU 实测状态）**：kgsl_open（内置 KGSL `CONFIG_QCOM_KGSL=y`，DSU `/dev/kgsl-3d0` 0666 桌面运行）
- **触发场景**：GPU runtime suspend 后打开 /dev/kgsl-3d0 时 runtime_resume 返回负错误
- **关键源码摘录**（`src/ack-7.3/drivers/gpu/msm/kgsl.c:1456-1460`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	result = pm_runtime_get_sync(&device->pdev->dev);
  	if (result < 0) {
  		dev_err(device->dev,
  			     "Runtime PM: Unable to wake up the device, rc = %d\n",
  			     result);
  ```
- **触发路径与根因**：

  `pm_runtime_get_sync` 在 7.3 定义为 `__pm_runtime_resume(dev, RPM_GET_PUT)`（`include/linux/pm_runtime.h:511-514`）。`__pm_runtime_resume`（`drivers/base/power/runtime.c:1198-1199`）在调用 `rpm_resume` **之前**先 `atomic_inc(&dev->power.usage_count)`，失败时不会自行回退 usage_count——这正是内核提供 `pm_runtime_resume_and_get` 的原因（`include/linux/pm_runtime.h:537-540` 调 `pm_runtime_get_active`，后者在 `include/linux/pm_runtime.h:521-524` 对 `<0` 显式执行 `pm_runtime_put_noidle(dev)`）。`kgsl_open` 在 `result < 0` 分支直接 `return result`（未走下方 `err:` 标签，故也拿不到 L1494 的 `pm_runtime_put`）。当 GPU 唤醒/GMU 上电失败导致 runtime resume 返回负值时，每次 open `/dev/kgsl-3d0` 都泄漏一次 `usage_count`；反复重试累积后 GPU 无法进入 runtime suspend/slumber 电源折叠，造成功耗上升和电源状态机异常。同组另一处 `msm_vidc_iris2.c:323-327` 已正确调用 `pm_runtime_put_noidle`，可作对照。

  **主审补充 / 合入注意事项**：铁证 `include/linux/pm_runtime.h:505-506` 文档原文：`the runtime PM usage counter of @dev remains incremented in all cases, even if it returns an error code`；同函数下方 `err:` 标签（:1496）有 `pm_runtime_put`，唯独这条提前 return 漏了。每次失败 open 泄漏 1 次 usage_count，累积后 GPU 永远无法 runtime suspend/slumber。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/gpu/msm/kgsl.c
  +++ b/drivers/gpu/msm/kgsl.c
  @@ -1458,7 +1458,9 @@
   		dev_err(device->dev,
   			     "Runtime PM: Unable to wake up the device, rc = %d\n",
   			     result);
  +		pm_runtime_put_noidle(&device->pdev->dev);
   		return result;
  +	}
   	}
   	result = 0;
   
  ```

### [MLG-50] P2 Gap 4 — swrm_connect_port 忽略 pm_runtime_get_sync 返回值且在 port_fail/mem_fail 错误路径漏 pm_runtime_put_autosuspend

- **原分组候选编号**：`G4-12`
- **精确位置**：`src/ack-7.3/techpack/audio/soc/swr-mstr-ctrl.c:2432-2433,2507-2513`
- **函数 / 所属模块（DSU 实测状态）**：swrm_connect_port（swr_ctrl_dlkm，DSU lsmod 已加载）
- **触发场景**：运行时 SoundWire 音频开流连接端口失败（swrm_get_master_port 找不到端口或 port_req kzalloc -ENOMEM）
- **关键源码摘录**（`src/ack-7.3/techpack/audio/soc/swr-mstr-ctrl.c:2507-2511`，逐字摘自 HEAD 磁盘文件）：
  ```c
  port_fail:
  mem_fail:
  	swr_port_response(master, portinfo->tid);
  	/* cleanup  port reqs in error condition */
  	swrm_cleanup_disabled_port_reqs(master);
  ```
- **触发路径与根因**：

  主审已核实：`swrm_connect_port` 在 :2432 若 `!swrm_is_port_en(master)`（`num_port==0`）先调 `pm_runtime_get_sync(swrm->dev)`，而 `master->num_port += ...` 直到全部成功后的 :2501 才执行。若中途 `goto port_fail`/`mem_fail`，:2507-2513 只清理 port_req 并 `return ret`，完全不 `put` → 每次失败永久泄漏 1 次 PM usage_count，SWR master 再也无法 runtime suspend。另 `pm_runtime_get_sync` 本身返回负值时也未处理。

  **排除子代理附加误报**：G4 报告还提到 `swrm_slvdev_datapath_control` :2308 漏 put，主审 grep 核实该函数（:2260-2400）内根本没有 `pm_runtime_get_sync`，故剔除该子项。

  **主审补充 / 合入注意事项**：2433 分支提前 `mutex_unlock(&swrm->mlock)` 已核对（正常路径 `mlock` 在 :2504/:2512 才释放，中途 2435-2500 未再次解锁，持锁调用一致）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/soc/swr-mstr-ctrl.c
  +++ b/techpack/audio/soc/swr-mstr-ctrl.c
  @@ -2429,8 +2429,14 @@
   		return -EINVAL;
   	}
   	mutex_unlock(&swrm->devlock);
  -	if (!swrm_is_port_en(master))
  -		pm_runtime_get_sync(swrm->dev);
  +	if (!swrm_is_port_en(master)) {
  +		ret = pm_runtime_get_sync(swrm->dev);
  +		if (ret < 0) {
  +			pm_runtime_put_noidle(swrm->dev);
  +			mutex_unlock(&swrm->mlock);
  +			return ret;
  +		}
  +	}
   
   	for (i = 0; i < portinfo->num_port; i++) {
   		ret = swrm_get_master_port(swrm, &mstr_port_id, &mstr_ch_msk,
  @@ -2506,6 +2512,10 @@
   
   port_fail:
   mem_fail:
  +	if (!swrm_is_port_en(master)) {
  +		pm_runtime_mark_last_busy(swrm->dev);
  +		pm_runtime_put_autosuspend(swrm->dev);
  +	}
   	swr_port_response(master, portinfo->tid);
   	/* cleanup  port reqs in error condition */
   	swrm_cleanup_disabled_port_reqs(master);
  ```

### [MLG-51] P2 Gap 4 — lpass-cdc RX/VA（及 WSA/WSA2）macro core_vote enable 的 -ENOTSYNC 分支漏 pm_runtime_put_autosuspend

- **原分组候选编号**：`G4-13`
- **精确位置**：`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:4535-4540（VA techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c:586-592；调用方 RX :1382-1388）`
- **函数 / 所属模块（DSU 实测状态）**：lpass_cdc_rx_macro_core_vote / lpass_cdc_va_macro_core_vote（rx/va_macro_dlkm 均 DSU 已加载）
- **触发场景**：运行时 codec 时钟使能 core_vote 票未就绪（lpass_cdc_check_core_votes 返回 false，如 ADSP SSR/下电时序竞争）时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c:4535-4539`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (enable) {
  		pm_runtime_get_sync(rx_priv->dev);
  		if (lpass_cdc_check_core_votes(rx_priv->dev))
  			rc = 0;
  		else
  ```
- **触发路径与根因**：

  RX macro 的 SWR master `core_vote` 回调在 enable=true 分支（:4535-4540，见摘录）先 `pm_runtime_get_sync(rx_priv->dev)`（忽略返回值），随后检查 `lpass_cdc_check_core_votes(rx_priv->dev)`，若为 false 则 `rc = -ENOTSYNC` 直接 `return rc`——只有 enable=false 分支（:4541-4543）才有 `pm_runtime_put_autosuspend`。`lpass_cdc_check_core_votes`（lpass-cdc.c:1713-1725）在 `!priv->pre_dev_up`（例如 ADSP SSR/下电期间）或 core hw/audio vote 计数未就绪时返回 false。而上游 `lpass_cdc_runtime_resume`（lpass-cdc.c:1627-1665）在 audio hw vote 使能失败（:1634-1638）或 core clk vote 失败（:1645-1650）时跳到 `done`，仍在 :1665 `return 0` 向 runtime PM 核心报告 resume 成功，使 `pm_runtime_get_sync` 自身返回非负，仅靠后续 `check_core_votes` 检查出票不齐而返回 -ENOTSYNC，但漏掉 put。各调用方拿到负返回值后同样不做配对释放：如 RX mclk 上电 `rx-macro.c:1382-1388` `if (ret < 0) goto exit`（正常路径的 `core_vote(false)` 在 :1393，被跳过），断电方向 :1448-1459 更是 `if (!ret) lpass_cdc_rx_macro_core_vote(rx_priv, false)`（ret<0 时不 put）。每次重试/SSR 时序竞争都会永久累加 `rx_priv->dev` 的 runtime PM usage_count，使 macro 设备无法正常 runtime suspend，持续占用 LPASS 电源/时钟投票并增加功耗。VA macro（va-macro.c:587-597）、WSA macro（wsa-macro.c:3542-3552）和 WSA2 macro（wsa2-macro.c:3674-3684）存在完全相同的分支。

  **主审补充 / 合入注意事项**：调用方 RX mclk 使能（:1382-1388）收到 `ret < 0` 直接 `goto exit` 跳过 :1393 的 `core_vote(false)`，因此漏 put 发生在 `core_vote` 内部最直接的 `-ENOTSYNC` 分支。WSA/WSA2 同型写法见 `lpass-cdc-wsa-macro.c:3542`、`lpass-cdc-wsa2-macro.c:3674`，建议按同一模式一并修（内部声明 `int ret` 若函数已有同名局部变量请改用现有变量，编译前核对局部变量名）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-rx-macro.c
  @@ -4533,11 +4533,18 @@
   	}
   
   	if (enable) {
  -		pm_runtime_get_sync(rx_priv->dev);
  +		rc = pm_runtime_get_sync(rx_priv->dev);
  +		if (rc < 0) {
  +			pm_runtime_put_noidle(rx_priv->dev);
  +			return rc;
  +		}
   		if (lpass_cdc_check_core_votes(rx_priv->dev))
   			rc = 0;
  -		else
  +		else {
  +			pm_runtime_put_autosuspend(rx_priv->dev);
   			rc = -ENOTSYNC;
  +		}
  +	}
   	} else {
   		pm_runtime_put_autosuspend(rx_priv->dev);
   		pm_runtime_mark_last_busy(rx_priv->dev);
  
  --- a/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c
  +++ b/techpack/audio/asoc/codecs/lpass-cdc/lpass-cdc-va-macro.c
  @@ -584,12 +584,18 @@
   	}
   
   	if (enable) {
  -		pm_runtime_get_sync(va_priv->dev);
  +		rc = pm_runtime_get_sync(va_priv->dev);
  +		if (rc < 0) {
  +			pm_runtime_put_noidle(va_priv->dev);
  +			return rc;
  +		}
   		if (lpass_cdc_check_core_votes(va_priv->dev)) {
   			rc = 0;
   		} else {
  +			pm_runtime_put_autosuspend(va_priv->dev);
   			rc = -ENOTSYNC;
   		}
  +	}
   	} else {
   		pm_runtime_put_autosuspend(va_priv->dev);
   		pm_runtime_mark_last_busy(va_priv->dev);
  ```

### [MLG-52] P2 Gap 4 — cnss_pci_enable_msi 在 pci_alloc_irq_vectors 返回负值时返回 0，并置空 msi_config 继续注册 MHI

- **原分组候选编号**：`G5-10`
- **精确位置**：`src/ack-7.3/drivers/net/wireless/cnss2/pci.c:4198-4203,4220-4223（调用方 :5573-5577）`
- **函数 / 所属模块（DSU 实测状态）**：cnss_pci_enable_msi（cnss2.ko，DSU 已加载）
- **触发场景**：Wi-Fi 加载/复位重初始化时 pci_alloc_irq_vectors 返回负错误码（如 -ENOSPC/-ENOMEM）
- **关键源码摘录**（`src/ack-7.3/drivers/net/wireless/cnss2/pci.c:4198-4202`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (num_vectors != msi_config->total_vectors) {
  		cnss_pr_err("Failed to get enough MSI vectors (%d), available vectors = %d",
  			    msi_config->total_vectors, num_vectors);
  		if (num_vectors >= 0)
  			ret = -EINVAL;
  ```
- **触发路径与根因**：

  - 函数开头 `int ret = 0;`（`:4172`），`cnss_pci_get_msi_assignment` 成功后 `ret` 仍为 0。
    - `pci_alloc_irq_vectors(pci_dev, min=total_vectors, max=total_vectors, PCI_IRQ_MSI)`（`:4194-4197`）因 min==max，成功时恒返回 `total_vectors`；进入 `if (num_vectors != total_vectors)` 分支几乎必然是失败返回**负 errno**（如 `-ENOSPC`/`-EINVAL`/`-ENOMEM`）。此时 `if (num_vectors >= 0)` 为假，`ret` 保持 **0**，经 `:4220-4223` 把 `pci_priv->msi_config = NULL` 后 `return ret` 返回 **0（假成功）**。
    - 后续影响链已核实：`cnss_pci_probe` 在 `:5574` 检查 `if (ret)` 被绕过，继续调用 `cnss_pci_register_mhi` -> `cnss_pci_get_mhi_msi` -> `cnss_get_user_msi_assignment`；后者因 `msi_config == NULL` 在 `:4246-4248` 返回 `-EINVAL`（打印误导性的 `"MSI is not supported."`），MHI 注册失败并回滚 probe。因此不会像直接 NULL 解引用那样立即 panic，但真实的 MSI 分配错误码被吞掉、`msi_config` 状态被破坏，且后续 probe 错误回滚走到 `disable_msi` 标签（`:5622`）对未成功分配的 MSI 再调 `cnss_pci_disable_msi`/`pci_free_irq_vectors`。

  **主审补充 / 合入注意事项**：`min==max` 时 `pci_alloc_irq_vectors` 失败返回负 errno，`if (num_vectors >= 0)` 为假导致 `ret` 保持 0。:4220 `reset_msi_config` 直接把 `pci_priv->msi_config = NULL` 后返回 0，调用方 :5573-5577 `if (ret)` 被绕过继续 `cnss_pci_register_mhi`（没有可用 MSI 且 `msi_config` 为空，同时原 `msi_config` 分配内存也因指针置 NULL 丢失）。补充 `ret = num_vectors` 让它走正常 `goto disable_bus` 失败回滚（另建议在 `cnss_pci_get_msi_assignment` 分配处确认 `msi_config` 释放归属，避免失败泄漏）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/net/wireless/cnss2/pci.c
  +++ b/drivers/net/wireless/cnss2/pci.c
  @@ -4200,6 +4200,8 @@
   			    msi_config->total_vectors, num_vectors);
   		if (num_vectors >= 0)
   			ret = -EINVAL;
  +		else
  +			ret = num_vectors;
   		goto reset_msi_config;
   	}
   
  ```

### [MLG-53] P2 Gap 4 — msm_pcie_clk_init 时钟使能失败不 break 且回滚块末尾漏 return rc，错误码被 reset 循环覆盖为 0

- **原分组候选编号**：`G5-6`
- **精确位置**：`src/ack-7.3/drivers/pci/controller/pci-msm.c:3145-3170,3175-3188`
- **函数 / 所属模块（DSU 实测状态）**：msm_pcie_clk_init（pci_msm_drv.ko；msm_pcie_enable :4341 每次链路 enable/resume 调用）
- **触发场景**：运行时 PCIe enable/resume/link recovery 时 clk_set_rate 或 clk_prepare_enable 返回负值
- **关键源码摘录**（`src/ack-7.3/drivers/pci/controller/pci-msm.c:3145-3149`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		rc = clk_prepare_enable(info->hdl);
  
  		if (rc)
  			PCIE_ERR(dev, "PCIe: RC%d failed to enable clk %s\n",
  				dev->rc_idx, info->name);
  ```
- **触发路径与根因**：

  主审确认并扩展子代理发现，本函数有两处叠加丢错误的缺陷：
  1. `:3145` `clk_prepare_enable` 失败仅打印日志**没有 `break`**，循环继续跑后续时钟，后续成功时钟把 `rc` 覆盖为 0 → `:3155 if (rc)` 进不去，直接带部分时钟未开的状态返回 0。
  2. 即便 `clk_set_rate` break 或最后一个 clk 失败进入 `:3155` 回滚（关闭已开时钟并 `regulator_disable(dev->gdsc)`），回滚块末尾**没有 `return rc`**，继续执行 :3172 reset 循环，在 liuqin `pcie_0_core_reset`/`pcie_0_phy_reset` 句柄非 NULL 时把 `rc` 覆盖成 `reset_control_deassert` 的 0。
  结果 `msm_pcie_enable`（:4341-4352）`if (ret)` 判断被绕过，在 **GDSC 已关、时钟已关** 的 PCIe RC 上继续写 PARF/DM_CORE 寄存器 → ARM64 synchronous external abort / SError 或总线挂死。

  **主审补充 / 合入注意事项**：补充说明：:3145 失败后 `break` 时失败时钟本身未 enable，`:3158 while (i--)` 只关下标 `< i` 的已开时钟，恰好正确（原来没有 break 时 `i` 走到 MAX 反而不准）。加上 `return rc` 后外层 `msm_pcie_enable` 正常进入 `clk_fail` 错误处理。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/pci/controller/pci-msm.c
  +++ b/drivers/pci/controller/pci-msm.c
  @@ -3144,10 +3144,11 @@
   
   		rc = clk_prepare_enable(info->hdl);
   
  -		if (rc)
  +		if (rc) {
   			PCIE_ERR(dev, "PCIe: RC%d failed to enable clk %s\n",
  -				dev->rc_idx, info->name);
  -		else
  +					dev->rc_idx, info->name);
  +			break;
  +		}
   			PCIE_DBG2(dev, "enable clk %s for RC%d.\n",
   				info->name, dev->rc_idx);
   	}
  @@ -3167,6 +3168,7 @@
   			clk_set_parent(dev->pipe_clk_mux, dev->ref_clk_src);
   
   		regulator_disable(dev->gdsc);
  +		return rc;
   	}
   
   	for (i = 0; i < MSM_PCIE_MAX_RESET; i++) {
  ```

### [MLG-54] P2 Gap 4 — msm_pcie_remove 不检查 power_on 无条件 clk/vreg deinit，liuqin boot-option=1 下必触发未使能 regulator disable WARN

- **原分组候选编号**：`G5-7`
- **精确位置**：`src/ack-7.3/drivers/pci/controller/pci-msm.c:6156-6158（vreg_deinit :3012，clk_deinit :3212）`
- **函数 / 所属模块（DSU 实测状态）**：msm_pcie_remove（pci_msm_drv.ko）
- **触发场景**：需 unbind/rmmod（liuqin DT `qcom,boot-option = <0x1>` 使 probe 后 `power_on` 为 0，或链路 suspend 后 `power_on=false`）
- **关键源码摘录**（`src/ack-7.3/drivers/pci/controller/pci-msm.c:6156-6158`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	msm_pcie_irq_deinit(&msm_pcie_dev[rc_idx]);
  	msm_pcie_vreg_deinit(&msm_pcie_dev[rc_idx]);
  	msm_pcie_clk_deinit(&msm_pcie_dev[rc_idx]);
  ```
- **触发路径与根因**：

  - `msm_pcie_vreg_deinit`（`:3012-3017`）对所有 `hdl != NULL` 的 vreg 无条件 `regulator_disable`，无任何 `enabled` 状态判断；liuqin `pcie0` 配置了 `vreg-1p8-supply = <&pm8350c_l10>` 和 `vreg-0p9-supply = <&pm8350_l5>`，二者 `hdl` 非 NULL。
    - `msm_pcie_clk_deinit`（`:3212-3214`、`:3239`）对所有 `hdl != NULL` 的 `dev->clk` 无条件 `clk_disable_unprepare`，并无条件 `regulator_disable(dev->gdsc)`（`gdsc-vdd` 对应 `pcie0_gdsc_reg`），同样不看是否 enable 过。
    - liuqin `pcie0` 带 `qcom,boot-option = <0x1>`（`MSM_PCIE_NO_PROBE_ENUMERATION = BIT(0)`，定义于 `:376`），probe 在 `:6094-6099` 直接返回 0，`power_on` 保持 0、vreg/gdsc 从未被本驱动 enable。另外链路挂起或 link down 走 `msm_pcie_disable`（`:4565-4566` 已执行 `clk_deinit`/`vreg_deinit` 并置 `power_on = false`，`:4551`）后，`power_on` 同样为 0。
    此时若 `pci_msm_drv` 被 rmmod 或 RC0 设备 unbind，`msm_pcie_remove` 再次调用上述两个 deinit：`regulator_disable` 遇到本 consumer `enable_count == 0` 触发 `WARN(regulator->enable_count == 0, "unbalanced disables...")` 并返回 `-EIO`（`src/ack-7.3/drivers/regulator/core.c:3263-3265`），`clk_disable_unprepare` 对 `prepare_count`/`enable_count` 为 0 的时钟触发 `WARN`（`src/ack-7.3/drivers/clk/clk.c:1317`、`:1258`）。

  **主审补充 / 合入注意事项**：liuqin `pcie0` 配置了 `pm8350c_l10`/`pm8350_l5`（`hdl` 非 NULL），`msm_pcie_vreg_deinit` 对所有非 NULL 句柄无条件 `regulator_disable`，`clk_deinit` 也对所有非 NULL clk/gdsc 无条件关闭。若 `power_on==0`（本板 probe `boot-option=1` 未上电，或 suspend 后已 `msm_pcie_disable`），在 `pm8350c_l10`/`pm8350_l5` 上触发 `core.c:3263` 的 `WARN(regulator->enable_count == 0, "unbalanced disables")`。注意 `msm_pcie_clk_deinit` 上方缩进请保持两个语句同在一个 `{}` 内（生成器已用标准大括号块生成 diff）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/pci/controller/pci-msm.c
  +++ b/drivers/pci/controller/pci-msm.c
  @@ -6154,8 +6154,10 @@
   				      &msm_pcie_dev[rc_idx].default_state);
   
   	msm_pcie_irq_deinit(&msm_pcie_dev[rc_idx]);
  -	msm_pcie_vreg_deinit(&msm_pcie_dev[rc_idx]);
  -	msm_pcie_clk_deinit(&msm_pcie_dev[rc_idx]);
  +	if (msm_pcie_dev[rc_idx].power_on) {
  +		msm_pcie_vreg_deinit(&msm_pcie_dev[rc_idx]);
  +		msm_pcie_clk_deinit(&msm_pcie_dev[rc_idx]);
  +	}
   	msm_pcie_gpio_deinit(&msm_pcie_dev[rc_idx]);
   	msm_pcie_release_resources(&msm_pcie_dev[rc_idx]);
   
  ```

### [MLG-55] P2 Gap 4 — smcinvoke marshal_out_tzcb_req 用全局下标 i 索引 15 槽局部栈数组 tzhandles_to_release 与 arr_filp，越界写内核栈

- **原分组候选编号**：`G6-4`
- **精确位置**：`src/ack-7.3/drivers/soc/qcom/smcinvoke.c:2045-2059（数组定义 :2012 与 :1710，FOR_ARGS 宏 :82）`
- **函数 / 所属模块（DSU 实测状态）**：marshal_out_tzcb_req（smcinvoke 内置 `CONFIG_QCOM_SMCINVOKE=y`，DSU `/dev/smcinvoke` 0660 system:drmrpc，驱动已 probe）
- **触发场景**：TZ 回调请求 `counts` 使 OO 段全局下标 i 超出 [0,14]（如 BI+BO+OI 偏大导致 i>=15）且用户态 server 以 result==0 应答时
- **关键源码摘录**（`src/ack-7.3/drivers/soc/qcom/smcinvoke.c:2054-2058`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		ret = get_tzhandle_from_uhandle(tmp_arg.o.fd,
  				tmp_arg.o.cb_server_fd, &arr_filp[i],
  				&(tz_args[i].handle));
  		if (ret)
  			goto out;
  ```
- **触发路径与根因**：

  主审核实：`SMCI_OBJECT_COUNTS_INDEX_OO(counts) = NUM_BI + NUM_BO + NUM_OI`（`smci_object.h:44-50`，`NUM_*` 各取低 4 bit 最大 15），`FOR_ARGS`（:82-86）按全局参数槽索引 `i` 迭代；但 `tzhandles_to_release` 局部数组只有 15 个 `int32_t`（:2012），传入的 `arr_filp` 也是 `prepare_send_scm_msg` 栈上 15 元素 `struct file *` 数组（:1710）。当 `i >= 15` 时 :2055 `&arr_filp[i]` 越界传栈指针给 `get_tzhandle_from_uhandle`（`is_remote_obj` 内部 `*filp = tmp_filp` 写入内核 `struct file *` 堆指针），:2059 `tzhandles_to_release[i]` 越界写栈。
  对照同文件 `marshal_in_invoke_req`（:1880 附近）使用独立紧凑计数器 `&arr_filp[j++]`，证明此处是笔误（`tz_args[i]` 与 `user_req->buf_addr + i*sizeof` 按全局布局应保留 `i`，仅 `arr_filp` 和 `tzhandles_to_release` 改紧凑 `j`）。release 端兼容：`release_filp`（:389-398）与 `release_tzhandles`（`release_tzhandle_locked(0)` 返回错误不做操作，:836-843）都能安全处理紧凑下标与全 0 空槽。

  **主审补充 / 合入注意事项**：可选再加一层保险：在 `marshal_out_tzcb_req` 进入循环前检查 `SMCI_OBJECT_COUNTS_INDEX_OO(...) + SMCI_OBJECT_COUNTS_NUM_OO(...)` 或 `j < SMCI_OBJECT_COUNTS_MAX_OO`，超限直接 `ret = -EINVAL; goto out;`，彻底限制 TZ 侧畸形 counts。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/soc/qcom/smcinvoke.c
  +++ b/drivers/soc/qcom/smcinvoke.c
  @@ -2008,7 +2008,7 @@
   		struct smcinvoke_cb_txn *cb_txn,
   		struct file **arr_filp)
   {
  -	int ret = -EINVAL, i = 0;
  +	int ret = -EINVAL, i = 0, j = 0;
   	int32_t tzhandles_to_release[SMCI_OBJECT_COUNTS_MAX_OO] = {0};
   	struct smcinvoke_tzcb_req *tzcb_req = cb_txn->cb_req;
   	union smcinvoke_tz_args *tz_args = tzcb_req->args;
  @@ -2052,11 +2052,11 @@
   			goto out;
   		}
   		ret = get_tzhandle_from_uhandle(tmp_arg.o.fd,
  -				tmp_arg.o.cb_server_fd, &arr_filp[i],
  +				tmp_arg.o.cb_server_fd, &arr_filp[j],
   				&(tz_args[i].handle));
   		if (ret)
   			goto out;
  -		tzhandles_to_release[i] = tz_args[i].handle;
  +		tzhandles_to_release[j++] = tz_args[i].handle;
   
   		trace_marshal_out_tzcb_req(i, tmp_arg.o.fd,
   				tmp_arg.o.cb_server_fd, tz_args[i].handle);
  ```

### [MLG-56] P2 Gap 4 — smcinvoke cb_txn->filp_to_release 借用调用者栈数组，超时/信号返回与 accept 线程存在跨线程栈 UAF 写竞争

- **原分组候选编号**：`G6-5`
- **精确位置**：`src/ack-7.3/drivers/soc/qcom/smcinvoke.c:1450,1534-1567,1710/1791,2218-2236`
- **函数 / 所属模块（DSU 实测状态）**：process_tzcb_req / process_accept_req（smcinvoke 内置）
- **触发场景**：并发窗口：accept 线程已通过 find_cbtxn_locked 拿到 cb_txn（持 kref）并放锁后，invoke 线程因超时或信号退出栈帧
- **关键源码摘录**（`src/ack-7.3/drivers/soc/qcom/smcinvoke.c:1448-1451`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	cb_txn->cb_req = cb_req;
  	cb_txn->cb_req_bytes = buf_len;
  	cb_txn->filp_to_release = arr_filp;
  	kref_init(&cb_txn->ref_cnt);
  ```
- **触发路径与根因**：

  触发路径与根因：
    1. `process_tzcb_req` 在 :1450 直接保存 `cb_txn->filp_to_release = arr_filp`，其中 `arr_filp` 是调用者 `prepare_send_scm_msg` 栈上 :1710 的局部数组（:1791 传入）。该指针只有在 `process_tzcb_req`/`prepare_send_scm_msg` 栈帧尚未销毁时才有效。
    2. `process_tzcb_req` 可以在回调未完成/未被正常响应时退出：server DEFUNCT 时 :1457-1466 `goto out`；重试超时后 :1524 退出循环到 `out:`（:1537 打印 `CBObj timed out! No more retries`）。`out:` 在 :1534-1567 持 `g_smcinvoke_lock` 执行 `hash_del`、`kref_put(&cb_txn->ref_cnt, ...)`（:1563）后解锁返回（:1567），随即返回上层 `prepare_send_scm_msg` 继续执行后续循环/SCM 甚至函数退出。
    3. 与此同时 `process_accept_req`（accept 线程）可在超时前已通过 `find_cbtxn_locked`（:2219，内部 :891 `kref_get`、:892 `hash_del`）拿到 `cb_txn` 并持有自己的 kref，在 **:2221 释放 `g_smcinvoke_lock` 后** 才于 :2235-2236 调用 `marshal_out_tzcb_req(&user_args, cb_txn, cb_txn->filp_to_release)`。此时 `process_tzcb_req` 线程可已完成 :1566 解锁并从 `prepare_send_scm_msg` 返回，原栈上的 `arr_filp` 所在栈内存已被后续调用覆盖；accept 线程在 `marshal_out_tzcb_req` :2055（含 G6-4 修复后的 `&arr_filp[j]`）写 `*filp = tmp_filp`（`is_remote_obj` :962）即为**对另一内核线程已复用栈帧的 UAF 写**（写内核指针值）。此外正常清理依赖 `prepare_send_scm_msg` :1758-1759 在 `SMCINVOKE_CB_RSP_CMD` 时 `release_filp` 局部 `arr_filp` 中的指针，超时/异常退出路径也可能与 accept 线程写指针发生数据竞争导致漏 `fput` 或对垃圾指针 `fput`。
    - `kref` 本身保证 `cb_txn` 结构体在双方 `kref_put` 前不会被释放（`delete_cb_txn_locked` :856-867），因此最小且线程安全的修法是让 `filp_to_release` 数组由 `cb_txn` 自己持有并在 `delete_cb_txn_locked` 中 `kfree`，文件引用释放在 `process_accept_req` 完成 `marshal_out_tzcb_req` 后、`kref_put`（:2246）之前且未持有 `g_smcinvoke_lock` 时执行（避免在 `g_smcinvoke_lock` 内做可能睡眠/重入的 `fput`；`release_filp` 会把槽位置 NULL，零初始化剩余槽安全）。

  **主审补充 / 合入注意事项**：修复思路：不再借用 prepare_send_scm_msg 的栈数组，改为在堆分配且由 kref 保护的 cb_txn 内嵌 filp_storage，并把 release_filp 收口到双方都释放 kref 后才运行的 delete_cb_txn_locked。这样即使 invoke 线程超时先返回，cb_txn->filp_storage 内存仍因 accept 线程持有的 kref 而存活，写完 marshal_out 后双方 kref 归零时统一 fput，栈 UAF 与 filp 泄漏同时消除。原 prepare_send_scm_msg 栈上 arr_filp 不再写入（其 release_filp 扫描全 NULL 为无操作），保留无害。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/soc/qcom/smcinvoke.c
  +++ b/drivers/soc/qcom/smcinvoke.c
  @@ -241,6 +241,7 @@
   	struct smcinvoke_tzcb_req *cb_req;
   	size_t cb_req_bytes;
   	struct file **filp_to_release;
  +	struct file *filp_storage[SMCI_OBJECT_COUNTS_MAX_OO];
   	struct hlist_node hash;
   	struct kref ref_cnt;
   };
  @@ -861,6 +862,7 @@
   	if (SMCI_OBJECT_OP_METHODID(cb_txn->cb_req->hdr.op) == SMCI_OBJECT_OP_RELEASE)
   		release_tzhandle_locked(cb_txn->cb_req->hdr.tzhandle);
   
  +	release_filp(cb_txn->filp_to_release, SMCI_OBJECT_COUNTS_MAX_OO);
   	kfree(cb_txn->cb_req);
   	hash_del(&cb_txn->hash);
   	kfree(cb_txn);
  @@ -1447,7 +1449,7 @@
   	cb_txn->state = SMCINVOKE_REQ_PLACED;
   	cb_txn->cb_req = cb_req;
   	cb_txn->cb_req_bytes = buf_len;
  -	cb_txn->filp_to_release = arr_filp;
  +	cb_txn->filp_to_release = cb_txn->filp_storage;
   	kref_init(&cb_txn->ref_cnt);
   
   	mutex_lock(&g_smcinvoke_lock);
  ```

### [MLG-57] P2 Gap 4 — adsprpc fastrpc_mmap_on_dsp 中 hyp_assign 失败的错误码被随后的 unmap 覆盖为 0，向用户态谎报成功

- **原分组候选编号**：`G6-6`
- **精确位置**：`src/ack-7.3/drivers/char/adsprpc.c:4849-4867（调用方 :5376-5382）`
- **函数 / 所属模块（DSU 实测状态）**：fastrpc_mmap_on_dsp（frpc-adsprpc.ko，DSU lsmod 已加载 Used by=6）
- **触发场景**：运行时 mmap REMOTE_HEAP ioctl：DT 已配 `qcom,adsp-remoteheap-vmid`，当 adsprpc_hyp_assign_phys 返回错误时
- **关键源码摘录**（`src/ack-7.3/drivers/char/adsprpc.c:4859-4863`，逐字摘自 HEAD 磁盘文件）：
  ```c
  			err = -EADDRNOTAVAIL;
  			err = fastrpc_unmap_on_dsp(fl,
  				*raddr, phys, size, flags);
  			if (err) {
  				ADSPRPC_ERR(
  ```
- **触发路径与根因**：

  主审核实：`adsprpc.c:4851` `adsprpc_hyp_assign_phys` 返回非零后，代码在 :4859 设 `err = -EADDRNOTAVAIL`，紧接着 :4860 `err = fastrpc_unmap_on_dsp(...)` 覆盖了 `err`。只要 DSP 侧 unmap 成功返回 0，:4871 `return err` 就返回 **0（成功）**；同时 :4836 已写入的 `*raddr` 非零未清。调用方 `fastrpc_internal_mmap`（:5376-5382）`if (err) goto bail` 被绕过，把已 unmap 的 DSP 虚拟地址记入 map 并返回给用户态 → 后续 DSP 访问触发 SMMU fault。liuqin DT（`sm8475-xiaomi-liuqin.dts:3420`）已配置 `qcom,adsp-remoteheap-vmid`，条件可达。上方补丁把 unmap 返回值独立到块内局部变量记录日志，保留 hyp 失败的错误码并清零 `*raddr`。

  **主审补充 / 合入注意事项**：主审提示：上方 diff 用了局部 `int unmap_err`（内核 gnu11 允许块内声明，但为与文件风格一致可把函数顶部已有临时变量复用或写 `err = fastrpc_unmap_on_dsp(...);` 前先保存 hyp_err 的等价写法）。子代理原 diff 更稳妥地保留外层变量（直接保存 `hyp_err` 或只在 unmap 成功时保持原 hyp 错误码）：`ret_unmap = fastrpc_unmap_on_dsp(...)`。同时注意 :4836 已写 `*raddr = routargs.vaddrout`，`goto bail` 前应将 `*raddr = 0` 清零，避免调用方误用。下方 `git apply --check` 校验的是语法与上下文，变量编译名请按上方说明选用。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/char/adsprpc.c
  +++ b/drivers/char/adsprpc.c
  @@ -4856,14 +4856,16 @@
   			ADSPRPC_ERR(
   				"rh hyp assign failed with %d for phys 0x%llx, size %zu\n",
   				err, phys, size);
  +			{
  +				int unmap_err = fastrpc_unmap_on_dsp(fl,
  +						*raddr, phys, size, flags);
  +				if (unmap_err)
  +					ADSPRPC_ERR(
  +						"failed to unmap %d for phys 0x%llx, size %zd\n",
  +						unmap_err, phys, size);
  +			}
   			err = -EADDRNOTAVAIL;
  -			err = fastrpc_unmap_on_dsp(fl,
  -				*raddr, phys, size, flags);
  -			if (err) {
  -				ADSPRPC_ERR(
  -					"failed to unmap %d for phys 0x%llx, size %zd\n",
  -					err, phys, size);
  -			}
  +			*raddr = 0;
   			goto bail;
   		}
   	}
  ```

### [MLG-58] P2 Gap 4 — adsprpc fastrpc_mmap_create KEEP_MAP 预置 refs=2 后未入链表即失败回滚，fastrpc_mmap_free(map,0) 提前返回泄漏 map

- **原分组候选编号**：`G6-7`
- **精确位置**：`src/ack-7.3/drivers/char/adsprpc.c:1599-1602,1747（fastrpc_mmap_free :1403-1407）`
- **函数 / 所属模块（DSU 实测状态）**：fastrpc_mmap_create / fastrpc_mmap_free（frpc-adsprpc.ko，DSU 已加载）
- **触发场景**：用户态带 FASTRPC_ATTR_KEEP_MAP 属性 mmap 后，dma_buf_get/attach/map_attachment 等中途失败
- **关键源码摘录**（`src/ack-7.3/drivers/char/adsprpc.c:1743-1747`，逐字摘自 HEAD 磁盘文件）：
  ```c
  bail:
  	if (map)
  		ktime_get_real_ts64(&map->map_end_time);
  	if (err && map)
  		fastrpc_mmap_free(map, 0);
  ```
- **触发路径与根因**：

  触发路径与根因：
    1. `fastrpc_mmap_create` 分配 `map`（:1525 `kzalloc`，`map->refs` 初值 1 在 :1533，`map->hn` 仅 `INIT_HLIST_NODE` :1531，尚未 `fastrpc_mmap_add` 入链表，:1740 才入链表）。若非 `ADSP_MMAP_HEAP_ADDR`/`REMOTE_HEAP_ADDR` 路径且用户属性带 `FASTRPC_ATTR_KEEP_MAP`（`0x8`，定义于 `drivers/char/adsprpc_shared.h:60`），在 :1599-1602 将 `map->refs = 2`。
    2. 1602 之后、`fastrpc_mmap_add`（:1740）之前存在多处可失败点：`dma_buf_get(fd)`（:1617，对非 dmabuf fd 失败走 :1622 `goto bail`）、`dma_buf_attach`（:1652）、`dma_buf_map_attachment`（:1677）、`map->size` 检查（:1710，失败走 :1715 `goto bail`）。任一失败跳到 `bail:`，:1747 调用 `fastrpc_mmap_free(map, 0)`（`flags` 参数传 0）。
    3. `fastrpc_mmap_free` 非 HEAP 分支（:1403-1407）先 `map->refs--`（2→1），接着 `if (map->refs > 0 && !flags) return;` 因 `refs == 1` 且 `!flags` 为真**直接返回**。此时 `map` 从未加入任何哈希链表（`hlist_del_init` 也不会执行，因为 `!map->refs` 为假）、`*ppmap` 未赋值，调用者拿到非零 `err` 后也没有 `map` 指针可释放 → 每次失败调用永久泄漏一个 `kzalloc` 的 `fastrpc_mmap`；若失败发生在 `dma_buf_map_attachment` 之后，还会一并泄漏 dmabuf 引用、attach 和 SMMU IOVA 映射。即使把 :1747 改为 `flags=1` 只修了非 HEAP 分支（:1406），同函数 HEAP/REMOTE_HEAP 分支 :1396 `if (map->refs > 0)` 不看 `flags` 仍会在 `refs=2→1` 时提前返回。因此最干净的最小修复是在未发布对象上把 `map->refs` 重置为 1 并以 `flags=1` 调用释放。
    - 用户态触发路径：`FASTRPC_IOCTL_MEM_MAP`（`_IOWR('R', 19, ...)`，`drivers/char/adsprpc_shared.h:29`；分发于 `adsprpc.c` ioctl 中 `fastrpc_internal_mem_map`）在 `fl->dsp_proc_init == 1`（:5216）时直接透传用户 `ud->m.attrs` 与 `ud->m.fd` 给 `fastrpc_mmap_create`（:5226-5228）。传 `attrs = FASTRPC_ATTR_KEEP_MAP` 和普通非 dmabuf fd 即可确定性触发泄漏，无需特殊硬件时序。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/char/adsprpc.c
  +++ b/drivers/char/adsprpc.c
  @@ -1743,8 +1743,10 @@
   bail:
   	if (map)
   		ktime_get_real_ts64(&map->map_end_time);
  -	if (err && map)
  -		fastrpc_mmap_free(map, 0);
  +	if (err && map) {
  +		map->refs = 1;
  +		fastrpc_mmap_free(map, 1);
  +	}
   	return err;
   }
   
  ```

### [MLG-59] P2 Gap 4 — smcinvoke get_server_id 对非 remote-obj fd 提前 return 漏 fput，用户态传任意 fd 可确定性泄漏 file 引用

- **原分组候选编号**：`G6-8`
- **精确位置**：`src/ack-7.3/drivers/soc/qcom/smcinvoke.c:931-934（调用方 :1010）`
- **函数 / 所属模块（DSU 实测状态）**：get_server_id <- get_tzhandle_from_uhandle（smcinvoke 内置，/dev/smcinvoke system:drmrpc 可访问）
- **触发场景**：用户态在可控 uhandle（负 CB_OBJ 值触发 :1009 分支）处传入一个已打开但非 smcinvoke 的 fd（如 /dev/null）反复触发
- **关键源码摘录**（`src/ack-7.3/drivers/soc/qcom/smcinvoke.c:931-934`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	struct file *tmp_filp = fget(cb_server_fd);
  
  	if (!tmp_filp || !FILE_IS_REMOTE_OBJ(tmp_filp))
  		return server_id;
  ```
- **触发路径与根因**：

  触发路径与根因：`fget(cb_server_fd)`（:931）成功后返回引用计数加 1 的 `struct file *`。:933-934 写为 `if (!tmp_filp || !FILE_IS_REMOTE_OBJ(tmp_filp)) return server_id;`，当 `cb_server_fd` 是一个有效 fd 但其 `f_op` 不是 `g_smcinvoke_fops`（例如任意打开的 `/dev/null` 或普通文件）时，`tmp_filp != NULL` 直接 return，漏掉了 :939 成功路径上的 `fput(tmp_filp)`。
    触发链：`get_tzhandle_from_uhandle`（:1010）在 `UHANDLE_IS_CB_OBJ(uhandle)` 分支调用 `get_server_id(server_fd)`。`server_fd` 来自用户态 ioctl 传入的 `cb_server_fd`（`marshal_in_invoke_req` :1881 或 `marshal_out_tzcb_req` :2055 均透传 `tmp_arg.o.cb_server_fd`）。用户只需传一个合法的 CB_OBJ 类型负 uhandle（或进入检查分支前的对应编码）搭配任意一个非 smcinvoke 的普通打开 fd，即可每次调用泄漏一个 `struct file` 引用（连带 inode/path/底层模块引用计数不释放，即使用户态 close 该 fd 也永远不回收），可被本地未授权进程用于资源耗尽攻击。
    - 修复：对 `tmp_filp` 非空但不是 remote obj 的分支先 `fput(tmp_filp)` 再返回。

  **主审补充 / 合入注意事项**：`tmp_arg.o.fd` 与 `tmp_arg.o.cb_server_fd` 经 `copy_from_user`（如 :2048-2052）来自用户态；uhandle 为 `UHANDLE_IS_CB_OBJ`（< -1）时进入 `get_server_id(server_fd)`，`fget` 成功后若不匹配 `FILE_IS_REMOTE_OBJ` 直接 return 漏掉 :939 的 `fput`，每次调用泄漏一次 `struct file` 引用计数。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/soc/qcom/smcinvoke.c
  +++ b/drivers/soc/qcom/smcinvoke.c
  @@ -930,8 +930,12 @@
   	struct smcinvoke_file_data *svr_cxt = NULL;
   	struct file *tmp_filp = fget(cb_server_fd);
   
  -	if (!tmp_filp || !FILE_IS_REMOTE_OBJ(tmp_filp))
  +	if (!tmp_filp)
   		return server_id;
  +	if (!FILE_IS_REMOTE_OBJ(tmp_filp)) {
  +		fput(tmp_filp);
  +		return server_id;
  +	}
   
   	svr_cxt = tmp_filp->private_data;
   	if (svr_cxt && svr_cxt->context_type == SMCINVOKE_OBJ_TYPE_SERVER)
  ```

### [MLG-60] P2 Gap 4 — gpi_resume 先 enable_irq 后 START 且失败不回滚，重试必触发 Unbalanced enable WARN 并让掉电 SE 保持 IRQ 开启

- **原分组候选编号**：`G7-02`
- **精确位置**：`src/ack-7.3/drivers/dma/qcom/gpi.c:1608-1617（调用方 spi-geni-qcom.c:1221-1231）`
- **函数 / 所属模块（DSU 实测状态）**：gpi_resume <- dmaengine_resume <- spi_geni_runtime_resume（gpi 内置 =y，spi_geni_qcom 在 DSU lsmod 已加载、触摸 SPI 250ms autosuspend 频繁经过）
- **触发场景**：触摸唤醒 runtime_resume 中 gpi_send_cmd(GPI_CH_CMD_START) 失败/超时（本板历史有 GSI 同步超时）
- **关键源码摘录**（`src/ack-7.3/drivers/dma/qcom/gpi.c:1608-1612`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	enable_irq(gpii->irq);
  
  	/* send start command to start the channels */
  	for (i = 0; i < MAX_CHANNELS_PER_GPII; i++) {
  		ret = gpi_send_cmd(gpii, &gpii->gchan[i], GPI_CH_CMD_START);
  ```
- **触发路径与根因**：

  - `gpi_pause` 执行了 `disable_irq(gpii->irq)`（depth 0->1）。恢复时 `gpi_resume` 在 `:1608` 先调用 `enable_irq(gpii->irq)`（depth 1->0，IRQ 立即打开），随后循环发送 `GPI_CH_CMD_START`。若任意一次 `gpi_send_cmd` 失败（`:1612-1616`，例如 GSI 在 runtime PM 时钟/OPP 切换后 START 超时 250ms——本项目提交 `92c16b0477`/`19a6975c36` 正是为修复本板反复出现的 GSI CH STOP/START 同步超时），函数直接解锁返回负值：既不把 IRQ 再 `disable_irq` 回去，也不处理已在循环前面成功 START 的通道（如 `i=0` 成功、`i=1` 失败），`gpii->pm_state` 也仍为 `PAUSE_STATE`。
    - 外层 `spi_geni_runtime_resume` 在 `dmaengine_resume` 失败时跳到 `err_power_off`（`spi-geni-qcom.c:1222-1231`），调用 `power_off` 关闭 QUP SE 电源/时钟并返回 `ret`。于是出现 **QUP SE 已掉电但 GSI IRQ 处于 enabled（depth=0）** 的不一致状态。
    - Linux PM 在 runtime_resume 返回错误后保持 runtime status 为 `RPM_SUSPENDED`。下一次触摸触发 `pm_runtime_resume_and_get` 重试 resume：`gpi_resume` 因 `gpii->pm_state` 仍为 `PAUSE_STATE` 再次走到 `:1608 enable_irq(gpii->irq)`，此时 IRQ depth 已经是 0，命中 `kernel/irq/manage.c:776-783 __enable_irq` 的 `case 0: WARN(1, "Unbalanced enable for IRQ %d\n")`，每次重试稳定产生一次内核 WARN 堆栈，并持续在未正确恢复的通道状态上尝试收发。
    - 另一路同源触发：`spi_geni_runtime_suspend` 在 `power_off` 失败时于 `:1195` 调用 `dmaengine_resume` 做回滚但忽略其返回值；若该回滚 `gpi_resume` 失败，同样把 IRQ 留在 enabled 状态后直接返回挂起错误。

  **主审补充 / 合入注意事项**：`gpi_pause`（:1581）做过一次 `disable_irq(gpii->irq)`，本函数 :1608 `enable_irq` 抵消一次；START 失败若不补 `disable_irq`，`gpii->pm_state` 仍是 `PAUSE_STATE`，外层 `spi_geni_runtime_resume` 跳 `err_power_off`（spi-geni-qcom.c:1229-1232）关掉 QUP SE 电源但 IRQ 仍处于开启态。下次触摸重试 resume 再次走到 :1608 `enable_irq` 时 IRQ depth 已为 0，命中 `__enable_irq` 的 `WARN(1, "Unbalanced enable for IRQ")`。（已在前面成功 START 的通道 `0..i-1` 若需彻底干净也可发 STOP，最小止血先补 `disable_irq` 配对消除 WARN 与带电中断。）
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/dma/qcom/gpi.c
  +++ b/drivers/dma/qcom/gpi.c
  @@ -1612,6 +1612,7 @@
   		ret = gpi_send_cmd(gpii, &gpii->gchan[i], GPI_CH_CMD_START);
   		if (ret) {
   			dev_err(gpii->gpi_dev->dev, "Error starting chan, ret:%d\n", ret);
  +			disable_irq(gpii->irq);
   			mutex_unlock(&gpii->ctrl_lock);
   			return ret;
   		}
  ```

### [MLG-61] P2 Gap 4 — gpi_pause 第二个通道 STOP 失败时把已 STOP 的通道 0 留在半停止态直接返回错误

- **原分组候选编号**：`G7-04`
- **精确位置**：`src/ack-7.3/drivers/dma/qcom/gpi.c:1573-1578（调用方 spi-geni-qcom.c:1186-1188）`
- **函数 / 所属模块（DSU 实测状态）**：gpi_pause <- dmaengine_pause <- spi_geni_runtime_suspend（触摸 SPI autosuspend 路径）
- **触发场景**：触摸空闲挂起时 TX 通道 STOP 成功但 RX 通道 STOP 超时失败
- **关键源码摘录**（`src/ack-7.3/drivers/dma/qcom/gpi.c:1573-1577`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	for (i = 0; i < MAX_CHANNELS_PER_GPII; i++) {
  		ret = gpi_stop_chan(&gpii->gchan[i]);
  		if (ret) {
  			mutex_unlock(&gpii->ctrl_lock);
  			return ret;
  ```
- **触发路径与根因**：

  - `gpi_pause` 按 `i = 0`（TX）、`i = 1`（RX）顺序 `gpi_stop_chan`。如果 TX（通道 0）STOP 成功，而 RX（通道 1）STOP 因 GSI 命令超时返回 `-EIO`（本板历史上确实出现过 GSI `CH STOP` 超时，见提交 `19a6975c36`/`92c16b0477` 的根因记录），这里立即解锁返回错误：既不重新 START 已停掉的通道 0，也不恢复任何软件状态。
    - 返回后 `gpii->pm_state` 与两个 `gchan->pm_state` 都仍是 `ACTIVE_STATE`，IRQ 也未 disable（因为 `:1581 disable_irq` 尚未执行），但从硬件 GSI 角度看通道 0 已 STOP。外层 `spi_geni_runtime_suspend`（`spi-geni-qcom.c:1186-1188`）原样返回该错误，runtime PM 认为挂起失败、设备继续保持 active；随后触摸中断发起下一笔传输，`gpi_issue_pending` 正常向 `ch_ring` 写 TRE 并敲 TX doorbell，但硬件 TX 通道处于 STOP 状态不消费 TRE，导致每次 SPI 传输 200ms 超时并走 `handle_gpi_timeout`（重试窗口内触摸严重卡顿/失效）。

  **主审补充 / 合入注意事项**：`MAX_CHANNELS_PER_GPII` 为 2，软件 `gpii->pm_state` 与 `gchan->pm_state` 在失败时保持 `ACTIVE_STATE`、IRQ 未 disable，但硬件 TX 通道已被 STOP；上层认为挂起失败设备仍 active，下一笔触摸 SPI 传输照常敲门铃但 TX 不消费 TRE → 反复 200ms SPI 超时。失败时把本轮已停止的通道重新 START 恢复原 ACTIVE 状态，保证“pause 失败则通道仍可用”。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/dma/qcom/gpi.c
  +++ b/drivers/dma/qcom/gpi.c
  @@ -1573,9 +1573,12 @@
   	for (i = 0; i < MAX_CHANNELS_PER_GPII; i++) {
   		ret = gpi_stop_chan(&gpii->gchan[i]);
   		if (ret) {
  +			while (i-- > 0)
  +				gpi_send_cmd(gpii, &gpii->gchan[i], GPI_CH_CMD_START);
   			mutex_unlock(&gpii->ctrl_lock);
   			return ret;
   		}
  +	}
   	}
   
   	disable_irq(gpii->irq);
  ```

### [MLG-62] P3 Gap 4 — dsi_clk_prepare_enable 中 pixel_clk 使能失败不回滚 byte_clk（调用点 dsi_display.c:4759 还忽略返回值）

- **原分组候选编号**：`G1-11`
- **精确位置**：`src/ack-7.3/techpack/display/msm/dsi/dsi_clk_manager.c:208-212（调用方 dsi_display.c:4759）`
- **函数 / 所属模块（DSU 实测状态）**：dsi_clk_prepare_enable（msm_drm.ko）
- **触发场景**：动态时钟切换 byte_clk 成功但 pixel_clk 失败时
- **关键源码摘录**（`src/ack-7.3/techpack/display/msm/dsi/dsi_clk_manager.c:208-212`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	rc = clk_prepare_enable(clk->pixel_clk);
  	if (rc) {
  		DSI_ERR("failed to enable pixel src clk %d\n", rc);
  		return rc;
  	}
  ```
- **触发路径与根因**：

  `dsi_clk_prepare_enable`（全仓库 grep 确认唯一调用点为 `dsi_display.c:4759`）先 `clk_prepare_enable(clk->byte_clk)` 成功（202），随后若 `clk_prepare_enable(clk->pixel_clk)` 返回错误（如 PLL parent 未就绪返回负 errno），208-211 直接 `return rc`，不回滚已使能的 `byte_clk`。`byte_clk` 的 prepare/enable 计数被额外 +1 而无人减，后续正常关闭路径只减一次，导致 DSI 时钟无法真正关闭（休眠漏电或时钟引用计数失衡）。
  更直接的是唯一调用者 `_dsi_display_dyn_update_clks`（`dsi_display.c:4759`）写成裸调用 `dsi_clk_prepare_enable(enable_clk);` 丢弃返回值，即使 `byte_clk`/`pixel_clk` 开启失败也继续执行 4761 `dsi_display_phy_configure` 与后续频率切换（尽管上层 4898 会接住 `_dsi_display_dyn_update_clks` 的返回 `rc` 并在函数末尾 `return rc`，4759 吞错后继续跑 PHY 配置与调频本身已属错误传播丢失）。

  **主审补充 / 合入注意事项**：调用方 `_dsi_display_dyn_clk` 路径（`dsi_display.c:4759`）当前直接忽略返回值 `dsi_clk_prepare_enable(enable_clk);` 后继续 `dsi_display_phy_configure`，建议调用方也检查返回非零并提前返回错误，否则即使时钟没开齐也会去配 PHY。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/display/msm/dsi/dsi_clk_manager.c
  +++ b/techpack/display/msm/dsi/dsi_clk_manager.c
  @@ -208,6 +208,7 @@
   	rc = clk_prepare_enable(clk->pixel_clk);
   	if (rc) {
   		DSI_ERR("failed to enable pixel src clk %d\n", rc);
  +		clk_disable_unprepare(clk->byte_clk);
   		return rc;
   	}
   
  ```

### [MLG-63] P3 Gap 4 — kgsl_pwrscale_init 部分失败路径漏 destroy_workqueue(devfreq_wq)，且调用方刻意忽略返回值

- **原分组候选编号**：`G3-13`
- **精确位置**：`src/ack-7.3/drivers/gpu/msm/kgsl_pwrscale.c:756-778（创建 :749，调用方 adreno.c:1335 忽略返回值）`
- **函数 / 所属模块（DSU 实测状态）**：kgsl_pwrscale_init（内置 KGSL）
- **触发场景**：TZ governor / QoS notifier / devfreq 注册失败路径
- **关键源码摘录**（`src/ack-7.3/drivers/gpu/msm/kgsl_pwrscale.c:766-770`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (ret) {
  		dev_err(device->dev, "Unable to register notifier call for thermal: %d\n", ret);
  		device->pwrscale.enabled = false;
  		msm_adreno_tz_exit();
  		return ret;
  ```
- **触发路径与根因**：

  `devfreq_wq` 在 `kgsl_pwrscale.c:749` 通过 `create_freezable_workqueue` 创建成功（非 NULL）。此后 `msm_adreno_tz_init` 失败（L756-760）、`dev_pm_qos_add_notifier` 失败（L766-770）或 `devfreq_add_device` 失败（L775-778）三条路径都直接 `return` 而没有 `destroy_workqueue(pwrscale->devfreq_wq)`。调用方 `adreno.c:1335` 特意注释 `/* Ignore return value, as driver can still function without pwrscale enabled */` 忽略返回值，使设备继续存活。而清理函数 `kgsl_pwrscale_close`（`kgsl_pwrscale.c:825-826`）开头是 `if (!pwrscale->devfreqptr) return;`——这三条失败路径里 `pwrscale->devfreqptr` 均未赋值（保持 NULL），所以后续 `adreno_unbind` 调 `kgsl_pwrscale_close` 时也会提前返回，永远漏掉销毁这个 workqueue，造成 workqueue 资源永久泄漏。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/gpu/msm/kgsl_pwrscale.c
  +++ b/drivers/gpu/msm/kgsl_pwrscale.c
  @@ -757,6 +757,8 @@
   	if (ret) {
   		dev_err(device->dev, "Failed to add adreno tz governor: %d\n", ret);
   		device->pwrscale.enabled = false;
  +		destroy_workqueue(pwrscale->devfreq_wq);
  +		pwrscale->devfreq_wq = NULL;
   		return ret;
   	}
   
  @@ -767,6 +769,8 @@
   		dev_err(device->dev, "Unable to register notifier call for thermal: %d\n", ret);
   		device->pwrscale.enabled = false;
   		msm_adreno_tz_exit();
  +		destroy_workqueue(pwrscale->devfreq_wq);
  +		pwrscale->devfreq_wq = NULL;
   		return ret;
   	}
   
  @@ -775,6 +779,8 @@
   	if (IS_ERR_OR_NULL(devfreq)) {
   		device->pwrscale.enabled = false;
   		msm_adreno_tz_exit();
  +		destroy_workqueue(pwrscale->devfreq_wq);
  +		pwrscale->devfreq_wq = NULL;
   		return IS_ERR(devfreq) ? PTR_ERR(devfreq) : -EINVAL;
   	}
   
  ```

### [MLG-64] P3 Gap 4 — fpc1020 sysfs request_vreg 对 devm 申请的 GPIO 手调 gpio_free，且申请失败分支会误释放他人占用的 GPIO

- **原分组候选编号**：`G4-14`
- **精确位置**：`src/ack-7.3/drivers/input/fingerprint/fpc_ta/fpc1020_tee.c:228-233（devm 申请 :997-1003，sysfs store :352-354）`
- **函数 / 所属模块（DSU 实测状态）**：request_vreg_gpio / fpc1020_request_named_gpio（fpc1552.ko，DSU 已加载且指纹可用）
- **触发场景**：root 写 `0200` 权限 sysfs `request_vreg`（写 "disable" 再 "enable" 或在 GPIO 被占用时写 "enable"）
- **关键源码摘录**（`src/ack-7.3/drivers/input/fingerprint/fpc_ta/fpc1020_tee.c:229-233`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		if (gpio_is_valid(fpc1020->irq_gpio)) {
  			gpio_free(fpc1020->irq_gpio);
  			fpc1020->irq_gpio = FPC_GPIO_NO_DEFAULT;
  			dev_info(dev, "fpc irq gpio released successfully!\n");
  		}
  ```
- **触发路径与根因**：

  主审核实：`fpc1020_request_named_gpio`（:997）在 `devm_gpio_request_one`（:999）**之前**就把有效 GPIO 号写进 `*gpio`，devm 失败（如 `-EBUSY` 被别的驱动占用）返回时 `irq_gpio` 仍保留有效编号并 goto `release_irq_gpio`（:189）→ :229 `gpio_is_valid` 为真，对**别人正在持有的 GPIO**直接调非 devm `gpio_free`（gpiolib 只看 `GPIOD_FLAG_REQUESTED` 位，会把属主释放掉）。另一方面正常 `disable` 路径对已 devm 申请的 GPIO 手动 `gpio_free` 但 devres 释放动作仍在 devres 链里，后续设备 detach 还会再释放一次（若编号已复用则误伤新属主）。注：本驱动内核树无 `devm_gpio_free` API（已全仓 grep 确认），所以最小一致修法是让申请与释放统一走非 devm 配对。

  **主审补充 / 合入注意事项**：将 `devm_gpio_request_one` 改为非 devm `gpio_request_one` 后，:230 手动 `gpio_free` 正好配对、不再残留 devres 释放项；同时失败时把 `*gpio` 复位为 `FPC_GPIO_NO_DEFAULT (-1)`，使跳往 `release_irq_gpio` 时 `gpio_is_valid` 为假，绝不误 free 他人 GPIO。改后需真机回归验证指纹录入/解锁（本次审计只做静态验证未改动）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/input/fingerprint/fpc_ta/fpc1020_tee.c
  +++ b/drivers/input/fingerprint/fpc_ta/fpc1020_tee.c
  @@ -996,9 +996,10 @@
   	}
   	*gpio = rc;
   
  -	rc = devm_gpio_request_one(dev, *gpio, GPIOF_IN, label);
  +	rc = gpio_request_one(*gpio, GPIOF_IN, label);
   	if (rc) {
   		dev_err(dev, "failed to request gpio %d\n", *gpio);
  +		*gpio = FPC_GPIO_NO_DEFAULT;
   		return FPC_GPIO_REQUEST_FAIL;
   	}
   
  ```

### [MLG-65] P3 Gap 4 — msm_audio_ion 卸载与回滚时 unregister_chrdev_region 传 0 而不是真实已分配 dev_t

- **原分组候选编号**：`G4-15`
- **精确位置**：`src/ack-7.3/techpack/audio/dsp/msm_audio_ion.c:939,948`
- **函数 / 所属模块（DSU 实测状态）**：msm_audio_ion_reg_chrdev / unreg_chrdev（audpkt_ion_dlkm，DSU lsmod 已加载）
- **触发场景**：probe 回滚与 remove 注销时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/dsp/msm_audio_ion.c:943-947`，逐字摘自 HEAD 磁盘文件）：
  ```c
  static int msm_audio_ion_unreg_chrdev(struct msm_audio_ion_private *ion_data)
  {
  	cdev_del(&ion_data->cdev);
  	device_destroy(ion_data->ion_class, ion_data->ion_major);
  	class_destroy(ion_data->ion_class);
  ```
- **触发路径与根因**：

  probe 在 :1062 调用 `msm_audio_ion_reg_chrdev`，后者于 :904-905 执行 `alloc_chrdev_region(&ion_data->ion_major, 0, MINOR_NUMBER_COUNT, ...)`（MINOR_NUMBER_COUNT=1，:53），由内核分配一个动态 major（fs/char_dev.c:233-237 把申请的 major 写入 `ion_data->ion_major`，初参 0 表示动态分配）。但失败回滚 `err_class:`（:939）和正常注销函数 `msm_audio_ion_unreg_chrdev`（:948，由 remove :1079 调用）却都写成 `unregister_chrdev_region(0, MINOR_NUMBER_COUNT)`。底层 fs/char_dev.c:308-318 的 `unregister_chrdev_region` 用 `MAJOR(from)`（这里是 `MAJOR(0) = 0`）去查找并注销该号段；动态分配的真实 major 不是 0，因此针对 major 0 的查找什么也找不到，而 :904 申请到的 `ion_major` 对应的 `char_device_struct` 与 major 号槽位永远残留在全局 chrdevs 哈希表中。正常模块退出路径 `msm_audio_ion_exit`（:1110-1117）注销 platform driver 就会走到 :948；虽然 :945-947 已 `cdev_del`/`device_destroy`/`class_destroy`，但每次 rmmod/reload `audpkt_ion_dlkm`（需先卸载引用它的 `audio_pkt_dlkm`）或 class/device/cdev_add 失败重试都会永久泄漏一个动态 major 号及内核结构体内存，反复多次最终耗尽动态 major 导致申请失败。定为 P3。

  **主审补充 / 合入注意事项**：`ion_data->ion_major` 存的是 `alloc_chrdev_region(&ion_data->ion_major, ...)` 写入的 `dev_t`（可直接传给 `device_destroy`/`unregister_chrdev_region`）。传 0 会尝试注销 major 0 区间并漏注销本驱动真实分配的字符设备号区间。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/dsp/msm_audio_ion.c
  +++ b/techpack/audio/dsp/msm_audio_ion.c
  @@ -936,7 +936,7 @@
   err_device:
   	class_destroy(ion_data->ion_class);
   err_class:
  -	unregister_chrdev_region(0, MINOR_NUMBER_COUNT);
  +	unregister_chrdev_region(ion_data->ion_major, MINOR_NUMBER_COUNT);
   	return ret;
   }
   
  @@ -945,7 +945,7 @@
   	cdev_del(&ion_data->cdev);
   	device_destroy(ion_data->ion_class, ion_data->ion_major);
   	class_destroy(ion_data->ion_class);
  -	unregister_chrdev_region(0, MINOR_NUMBER_COUNT);
  +	unregister_chrdev_region(ion_data->ion_major, MINOR_NUMBER_COUNT);
   	return 0;
   }
   static int msm_audio_ion_probe(struct platform_device *pdev)
  ```

### [MLG-66] P3 Gap 4 — bt_power_probe 在 rfkill 注册失败时返回 ret=0 并留下悬空全局 bt_power_pdata

- **原分组候选编号**：`G5-8`
- **精确位置**：`src/ack-7.3/drivers/bluetooth/btpower.c:1091-1101`
- **函数 / 所属模块（DSU 实测状态）**：bt_power_probe（btpower 内置 =y，DSU 已 probe：绑定 `soc:bt_qca6490` 且 `/dev/btpower` 存在）
- **触发场景**：btpower_rfkill_probe 失败（rfkill_alloc/register 失败）路径
- **关键源码摘录**（`src/ack-7.3/drivers/bluetooth/btpower.c:1091-1095`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (btpower_rfkill_probe(pdev) < 0)
  		goto free_pdata;
  
  	btpower_aop_mbox_init(bt_power_pdata);
  ```
- **触发路径与根因**：

  - 进入 `btpower_rfkill_probe` 前，`ret` 只可能是 `0`（`bt_power_populate_dt_pinfo` 成功返回 0，`:1068` 存入 `ret`；`else` 分支 `:1088` 也以 `ret=0` 跳入，该分支因 liuqin 有 `of_node` 不走）。
    - 若 `btpower_rfkill_probe` 返回负值（`rfkill_alloc` 失败或 `rfkill_register` 失败，`:757`、`:771-775`），执行 `goto free_pdata`：`kfree(bt_power_pdata)` 释放了全局指针 `bt_power_pdata` 指向的堆内存，但**既不把 `bt_power_pdata` 置 NULL，也不把 `ret` 改为错误码，也不调用 `bt_power_vreg_put()` 归还 `regulator_get` 取得的 regulator 句柄**（`:811` 非 devm 的 `regulator_get`），最终 `return ret` 返回 **0**。
    - 后果：驱动核心认为 probe 成功、platform device 保持 bound 状态，而 `bt_power_pdata` 是悬空非 NULL 指针：
      1) 之后 `bt_power_remove`（`:1104-1112`）调用 `bt_power_vreg_put()`（访问已释放内存里的 `vreg_info`）并再次 `kfree(bt_power_pdata)`（double-free）。
      2) 其他导出符号调用者仅判空不判 `probe_finished`：如 `btpower_register_slimdev`（`:1118-1122`）检查 `if (!bt_power_pdata || (dev == NULL))`，悬空非 NULL 通过检查后直接执行 `bt_power_pdata->slim_dev = dev;` 写坏已释放的 slab 对象。

  **主审补充 / 合入注意事项**：精简且安全的 3 行修复：`kfree` 后立刻 `bt_power_pdata = NULL`（消除 `bt_power_remove` :1112 二次 kfree 及 `btpower_register_slimdev` :1118 悬空写），并用 `ret ? ret : -EINVAL` 修掉 rfkill 失败分支 `ret==0` 假成功。另注意 `bt_power_remove`（:1110-1112）里 `kfree` 后也未置 NULL，可顺手在 remove 末尾加 `bt_power_pdata = NULL`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/bluetooth/btpower.c
  +++ b/drivers/bluetooth/btpower.c
  @@ -1098,7 +1098,8 @@
   
   free_pdata:
   	kfree(bt_power_pdata);
  -	return ret;
  +	bt_power_pdata = NULL;
  +	return ret ? ret : -EINVAL;
   }
   
   static void bt_power_remove(struct platform_device *pdev)
  ```

### [MLG-67] P3 Gap 4 — pcie_phy_init 丢弃 msm_pcie_pipe_clk_init 错误返回值，直接走到 return 0

- **原分组候选编号**：`G5-9`
- **精确位置**：`src/ack-7.3/drivers/pci/controller/pci-msm.c:3377-3403`
- **函数 / 所属模块（DSU 实测状态）**：pcie_phy_init（pci_msm_drv.ko）
- **触发场景**：msm_pcie_pipe_clk_init 失败但 PHY ready 时序仍满足时
- **关键源码摘录**（`src/ack-7.3/drivers/pci/controller/pci-msm.c:3377-3380`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	ret = msm_pcie_pipe_clk_init(dev);
  
  	/* ensure that changes propagated to the hardware */
  	wmb();
  ```
- **触发路径与根因**：

  - `msm_pcie_pipe_clk_init`（`:3244-3322`）对 `pipeclk[i]` 做 `clk_set_rate`/`clk_prepare_enable`（liuqin `pipeclk[0]` 为 `pcie_0_pipe_clk` = `GCC_PCIE_0_PIPE_CLK`，默认 freq 125MHz），失败时在 `:3282-3288` 已执行回滚 `while (i--) clk_disable_unprepare(...)`，并在 `:3321` 返回非零 `rc`（liuqin DT `reset-names` 不含 `pipe_reset` 的名字 `"pcie_0_phy_pipe_reset"`，故 `:3292` `pipe_reset_info->hdl` 为 NULL，`:3290` reset 循环不会覆盖 `rc`）。
    - 但在 `pcie_phy_init` 中，`ret` 在 `:3353` 声明后于 `:3377` 被赋值，**全函数后续从不读取 `ret`**：PHY ready 则 `:3403` 返回 0，PHY 未 ready 则 `:3398` 返回 `-ENODEV`（丢失了 pipe clk 的真实错误码，且未使能 pipe clk 时仍盲等 PHY 状态寄存器）。
    - 若返回 `-ENODEV`（`:3398`），调用方 `msm_pcie_enable` 跳 `link_fail`（`:4401` -> `:4519`）执行 `msm_pcie_pipe_clk_deinit(dev)`（`:3330-3333` 无条件 `clk_disable_unprepare`），对刚才已被 `msm_pcie_pipe_clk_init` 内部回滚禁用的 pipe clock **重复 `clk_disable_unprepare`**，触发 `drivers/clk/clk.c:1317` `WARN(core->prepare_count == 0, ...)`。

  **主审补充 / 合入注意事项**：原代码 :3377 接收 `ret` 后无任何判断，循环被 `pcie_phy_is_ready` break 后在 :3403 直接 `return 0`。pipe_clk_init 内部失败已自做部分回滚，直接 `if (ret) return ret` 交给外层 `msm_pcie_clk_init`/错误回滚统一处理（注意确认外层 `msm_pcie_enable` 对 `pcie_phy_init` 失败标签是否重复 disable pipe clk——若外层 `pipe_clk_fail` 标签会再调 `msm_pcie_pipe_clk_deinit`，应同步核对外层回滚标签或在外层标签移除重复 deinit，保持单一属主）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/pci/controller/pci-msm.c
  +++ b/drivers/pci/controller/pci-msm.c
  @@ -3375,6 +3375,8 @@
   
   	/* Enable the pipe clock */
   	ret = msm_pcie_pipe_clk_init(dev);
  +	if (ret)
  +		return ret;
   
   	/* ensure that changes propagated to the hardware */
   	wmb();
  ```

### [MLG-68] P3 Gap 4 — qtee_shmbridge_remove 释放并解映射 bridge 后不关闭 enabled 状态、不置空 genpool/vaddr

- **原分组候选编号**：`G6-10`
- **精确位置**：`src/ack-7.3/drivers/firmware/qcom/qtee_shmbridge.c:484-491`
- **函数 / 所属模块（DSU 实测状态）**：qtee_shmbridge_remove（qtee_shmbridge 内置，DSU 已 probe，无 suppress_bind_attrs）
- **触发场景**：需 root 写 sysfs unbind 后仍有路径查询 enabled/genpool 状态时
- **关键源码摘录**（`src/ack-7.3/drivers/firmware/qcom/qtee_shmbridge.c:484-488`，逐字摘自 HEAD 磁盘文件）：
  ```c
  static void qtee_shmbridge_remove(struct platform_device *pdev)
  {
  	qtee_shmbridge_deregister(default_bridge.handle);
  	gen_pool_destroy(default_bridge.genpool);
  	dma_unmap_single(&pdev->dev, default_bridge.paddr, default_bridge.size,
  ```
- **触发路径与根因**：

  触发路径与根因：
    1. `qtee_shmbridge_driver`（:499-506）未设 `.suppress_bind_attrs`，DT 节点 `qtee_shmbridge` 无 `status="disabled"` 且已 probe 成功，因此可通过 `/sys/bus/platform/drivers/shared_memory_bridge/unbind` 触发 `qtee_shmbridge_remove`。
    2. `qtee_shmbridge_remove`（:484-491）调用 `qtee_shmbridge_deregister(default_bridge.handle)`（其中 `qcom_scm_delete_shm_bridge` 失败时还会提前 return 不从内部 bridge 链表删除，:268-274）、销毁 `default_bridge.genpool`、释放 pages，但**从不把 `qtee_shmbridge_enabled` 清为 `false`**（只有 `qtee_shmbridge_enable(false)` :109 会清它），也**不把 `default_bridge.vaddr` 和 `default_bridge.genpool` 置 `NULL`**。
    3. 之后 `qcom_scm` 仍在正常运行（`qcom_scm` 的 `.suppress_bind_attrs = true` 不受影响），`qtee_shmbridge_is_enabled()`（:130-133）依然返回 `true`。调用方如 `smcinvoke.c:1138`、`qseecom.c` shmbridge 路径只检查 `qtee_shmbridge_is_enabled()` 后调用 `qtee_shmbridge_allocate_shm`，它会在 :304 对已 `gen_pool_destroy` 释放的 `default_bridge.genpool` 调 `gen_pool_alloc`、并在 :311 对刚 `free_pages` 的物理页 `memset` → 已释放内存/结构体 UAF。
    4. 另一个确定的路径错误：probe/init 的 :441-449 中 `qtee_shmbridge_register` 已返回 `ret != 0`（注册失败，`default_bridge` 尚未被 TZ 接受或 handle 未成功建立），却 `goto exit_deregister_default_bridge`（:449 → :461-462）调用 `qtee_shmbridge_deregister(default_bridge.handle)` 去删除一个并未成功注册的 handle（初值为 0 或残留值）。

  **主审补充 / 合入注意事项**：建议在 remove 开头或 `qtee_shmbridge_deregister` 处同步将驱动全局 `enabled` 标志置 false（变量名以文件内声明为准），防止后续共享内存桥分配路径继续访问已销毁的 `genpool`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/firmware/qcom/qtee_shmbridge.c
  +++ b/drivers/firmware/qcom/qtee_shmbridge.c
  @@ -488,7 +488,9 @@
   	dma_unmap_single(&pdev->dev, default_bridge.paddr, default_bridge.size,
   			DMA_TO_DEVICE);
   	free_pages((long)default_bridge.vaddr, get_order(default_bridge.size));
  -}
  +	default_bridge.vaddr = 0;
  +	default_bridge.genpool = NULL;
  +	default_bridge.handle = 0;
   
   static const struct of_device_id qtee_shmbridge_of_match[] = {
   	{ .compatible = "qcom,tee-shared-memory-bridge"},
  ```

### [MLG-69] P3 Gap 4 — gpi_ch_init 错误回滚循环误用外层参数 gchan，反复重置同一通道并漏释放其它通道 ring

- **原分组候选编号**：`G7-05`
- **精确位置**：`src/ack-7.3/drivers/dma/qcom/gpi.c:1997-2005`
- **函数 / 所属模块（DSU 实测状态）**：gpi_ch_init（gpi 内置 =y，触摸 SPI DMA 通道初始化路径）
- **触发场景**：GSI 通道 START/ALLOCATE 超时失败回滚（本板有 GSI 超时历史）
- **关键源码摘录**（`src/ack-7.3/drivers/dma/qcom/gpi.c:1997-2001`，逐字摘自 HEAD 磁盘文件）：
  ```c
  error_start_chan:
  	for (i = i - 1; i >= 0; i--) {
  		gpi_stop_chan(&gpii->gchan[i]);
  		gpi_send_cmd(gpii, gchan, GPI_CH_CMD_RESET);
  	}
  ```
- **触发路径与根因**：

  - `gpi_ch_init(struct gchan *gchan)` 的参数 `gchan` 是发起本次分配的**某一个通道**（通道 0 或 1），而 `gpi_ch_init` 初始化的是整对通道（`gpii->gchan[0]`、`gpii->gchan[1]`）。当事件环或任一通道 ALLOCATE/START 失败（如 GSI `EV_CMD_ALLOCATE`/`CH_CMD_ALLOCATE`/`CH_CMD_START` 超时）跳到回滚标签时：
      - `error_start_chan` 循环里 `gpi_stop_chan(&gpii->gchan[i])` 用对了索引 `i`，但紧接着 `gpi_send_cmd(gpii, gchan, GPI_CH_CMD_RESET)` 传的是**外层固定的 `gchan`**，把同一个通道反复 RESET 多次，另一通道从未 RESET。
      - 随后 `:2002 i = 2;` 与 `:2005 gpi_reset_chan(gchan, GPI_CH_CMD_DE_ALLOC)` 也是对外层 `gchan` 连续调用两次 DE_ALLOC，而不是对 `&gpii->gchan[i]` 各去分配一次。对通道重复 DE_ALLOC 会触发额外命令超时或状态错乱，另一硬件通道的 GSI 分配状态残留。
      - 同时 `gpi_alloc_chan_resources`（`:2094-2103`）在 `gpi_ch_init` 返回负 `ret` 后直接解锁返回，**不释放刚分配的 `gchan->ch_ring`**（`gpi_alloc_ring` 已将 `ring->configured = true`，`:1457`），也不把 `gchan->pm_state` 从 `CONFIG_STATE` 恢复。因为 `dma_request_chan` 在 alloc 回调失败时不会调用 `device_free_chan_resources`，这块 `dma_alloc_coherent` 内存及 `ch_ring` 分配状态永久泄漏；客户端后续重试 `dma_request_chan` 会在 `:2094` 再次 `gpi_alloc_ring` 覆盖 `ch_ring` 指针，再次泄漏并叠加硬件通道未去分配问题。

  **主审补充 / 合入注意事项**：`gpi_ch_init` 初始化的是通道对 `gpii->gchan[0..1]`，回滚循环 `for (i=...)` 循环体内却用参数 `gchan`（单个发起通道），导致对同一通道重复 reset/dealloc、另一通道漏处理。与 G1-9 同属索引变量笔误，但触发在失败回滚且后果为 DMA ring 泄漏/错通道复位，定 P3。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/dma/qcom/gpi.c
  +++ b/drivers/dma/qcom/gpi.c
  @@ -1997,12 +1997,12 @@
   error_start_chan:
   	for (i = i - 1; i >= 0; i--) {
   		gpi_stop_chan(&gpii->gchan[i]);
  -		gpi_send_cmd(gpii, gchan, GPI_CH_CMD_RESET);
  +		gpi_send_cmd(gpii, &gpii->gchan[i], GPI_CH_CMD_RESET);
   	}
   	i = 2;
   error_alloc_chan:
   	for (i = i - 1; i >= 0; i--)
  -		gpi_reset_chan(gchan, GPI_CH_CMD_DE_ALLOC);
  +		gpi_reset_chan(&gpii->gchan[i], GPI_CH_CMD_DE_ALLOC);
   error_alloc_ev_ring:
   	gpi_disable_interrupts(gpii);
   error_config_int:
  ```

### [MLG-70] P3 Gap 4 — spi-geni 定制时钟缓存先更新 cur_speed_hz/cur_bits_per_word 再调 get_spi_clk_cfg，失败留下不一致缓存

- **原分组候选编号**：`G7-06`
- **精确位置**：`src/ack-7.3/drivers/spi/spi-geni-qcom.c:438-447`
- **函数 / 所属模块（DSU 实测状态）**：spi_geni 传输配置路径（spi_geni_qcom.ko，DSU lsmod 已加载，触摸 SPI）
- **触发场景**：get_spi_clk_cfg 或 dev_pm_opp_set_rate 失败返回时（我们自己的缓存优化代码）
- **关键源码摘录**（`src/ack-7.3/drivers/spi/spi-geni-qcom.c:438-442`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (xfer->bits_per_word != mas->cur_bits_per_word ||
  	    xfer->speed_hz != mas->cur_speed_hz || !mas->cur_sclk_hz) {
  		mas->cur_bits_per_word = xfer->bits_per_word;
  		mas->cur_speed_hz = xfer->speed_hz;
  		ret = get_spi_clk_cfg(mas->cur_speed_hz, mas,
  ```
- **触发路径与根因**：

  - 这是提交 `c25c4ebbe5` 为省去每次 `get_spi_clk_cfg` 而新增的缓存逻辑（上游原版每次都调 `get_spi_clk_cfg`）。进入分支时 `:440-441` **在确认 `get_spi_clk_cfg` 成功之前**就把 `mas->cur_bits_per_word` 和 `mas->cur_speed_hz` 写成了新请求值。
    - 若 `get_spi_clk_cfg` 失败返回（`geni_se_clk_freq_match` 失败，或 `dev_pm_opp_set_rate` 在 `:157` 返回 RPMh/OPP 错误）：`mas->cur_sclk_hz` 仍是**上一次成功的旧频率（非 0）**，而 `mas->cur_speed_hz` 已经变成本次失败的请求频率；此外 `get_spi_clk_cfg` 在 `:152` 和 `geni_se_clk_freq_match` 中已提前写出了 `clk_idx`/`clk_div`，它们可能与新 `cur_clk_src`/`cur_clk_div` 部分一致但与当前实际 OPP 频率不匹配。
    - 下一次传输若继续使用同一个 `speed_hz` 和 `bits_per_word`，`:438-439` 的三个或条件 `bits_per_word != cur_bits_per_word || speed_hz != cur_speed_hz || !cur_sclk_hz` **全部不成立**，于是跳过 `get_spi_clk_cfg` 和 `dev_pm_opp_set_rate`，直接用陈旧/部分更新的 `cur_clk_src`/`cur_clk_div`（`:472-473`）下发 GSI CONFIG0 TRE——控制器实际 SE 时钟与 TRE 分频假设不一致，输出错误波特率或产生乱码，且错误被静默掩盖。

  **主审补充 / 合入注意事项**：原代码在确认 `get_spi_clk_cfg` 成功前就把 `cur_bits_per_word`/`cur_speed_hz` 改成新值；若 `get_spi_clk_cfg` 失败，`cur_sclk_hz` 仍是旧值而新 `cur_speed_hz` 已写入，下一次同参数请求直接跳过缓存分支，带着未更新的 `cur_clk_src`/`cur_clk_div` 做传输。把赋值移到成功之后即可（`cur_clk_src`/`cur_clk_div` 若 get_spi_clk_cfg 内部部分写入失败，理想情况下也应用临时变量接收成功后再提交）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/spi/spi-geni-qcom.c
  +++ b/drivers/spi/spi-geni-qcom.c
  @@ -437,14 +437,14 @@
   
   	if (xfer->bits_per_word != mas->cur_bits_per_word ||
   	    xfer->speed_hz != mas->cur_speed_hz || !mas->cur_sclk_hz) {
  -		mas->cur_bits_per_word = xfer->bits_per_word;
  -		mas->cur_speed_hz = xfer->speed_hz;
  -		ret = get_spi_clk_cfg(mas->cur_speed_hz, mas,
  +		ret = get_spi_clk_cfg(xfer->speed_hz, mas,
   				      &mas->cur_clk_src, &mas->cur_clk_div);
   		if (ret) {
   			dev_err(mas->dev, "Err in get_spi_clk_cfg() :%d\n", ret);
   			return ret;
   		}
  +		mas->cur_bits_per_word = xfer->bits_per_word;
  +		mas->cur_speed_hz = xfer->speed_hz;
   	}
   
   	if (xfer->tx_buf && xfer->rx_buf) {
  ```

### [MLG-71] P3 Gap 4 — arm_smmu_destroy_domain_context 在 arm_smmu_rpm_get 失败时直接 return，跳过解绑 CB/IRQ/位图释放

- **原分组候选编号**：`G7-08`
- **精确位置**：`src/ack-7.3/drivers/iommu/arm/arm-smmu/arm-smmu.c:894-912（调用方 :946）`
- **函数 / 所属模块（DSU 实测状态）**：arm_smmu_destroy_domain_context（SMMU 内置 =y）
- **触发场景**：域销毁时 SMMU runtime PM 恢复失败（rpm_get < 0）
- **关键源码摘录**（`src/ack-7.3/drivers/iommu/arm/arm-smmu/arm-smmu.c:894-896`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	ret = arm_smmu_rpm_get(smmu);
  	if (ret < 0)
  		return;
  ```
- **触发路径与根因**：

  - 在 `arm_smmu_init_domain_context`（`:526`）中 `smmu->cbs[cfg->cbndx].cfg = cfg`，而 `cfg = &smmu_domain->cfg`（`:685`）是**内嵌在堆分配 `smmu_domain` 里的地址**，不是独立对象。
    - 当销毁域时 `arm_smmu_destroy_domain_context` 在 `:894-896` 调 `arm_smmu_rpm_get`（内部 `pm_runtime_resume_and_get`）失败便直接返回，跳过了 `:902` 的 `smmu->cbs[cfg->cbndx].cfg = NULL`、`:903` 的硬件 CB 禁用、`:907` 的 IRQ 释放、`:910` 的 `free_io_pgtable_ops` 和 `:911` 的 `context_map` bitmap 释放。唯一调用者 `arm_smmu_domain_free`（`:946-947`）**无条件接着 `kfree(smmu_domain)`**。
    - 触发条件与可达性：`apps_smmu` 没有 `power-domains`（`pm_runtime_enabled` 为假，`arm_smmu_rpm_get` 直接返回 0），但 **`adreno_smmu` 有 `power-domains = <&gpucc GPU_CX_GDSC>`（`sm8450.dtsi:2624`）**，probe 时会 `pm_runtime_enable` 并开 20ms autosuspend（`arm-smmu.c:2248-2251`）。KGSL 的 user/LPAC 域挂在此 SMMU 上；当 GPU_CX GDSC 上电或 SMMU 时钟使能失败导致 `pm_runtime_resume_and_get` 返回负值，同时 KGSL 释放/销毁 domain（probe 失败回滚或运行期重建），就会触发上述早退。
    - 后果不只是泄漏：`smmu->cbs[cbndx].cfg` 变成指向已 `kfree` 内存的悬空指针，`context_map` 位仍置位，硬件 CB 仍处于开启状态。之后 `adreno_smmu` 下一次 runtime resume（`arm_smmu_runtime_resume:2296` 调 `arm_smmu_device_reset`）会遍历所有 context bank 调 `arm_smmu_write_context_bank(smmu, i)`（`:1675-1676`），后者读取非 NULL 的 `cb->cfg` 并解引用 `cfg->cbar`、`cfg->fmt`、`cb->ttbr` 等——形成对刚释放 `smmu_domain` 的 **use-after-free 读并据此重写 SMMU 硬件上下文**。
    - 同源隐患：`arm_smmu_map_pages`（`:1277`）、`arm_smmu_unmap_pages`（`:1295`）、`arm_smmu_flush_iotlb_all`（`:1308`）、`arm_smmu_iotlb_sync`（`:1323`）也都忽略 `arm_smmu_rpm_get` 返回值；若 resume 失败导致时钟仍关，后续 `iotlb_sync`/unmap 内的 TLB MMIO 写入与轮询（`:252`、`:1326`）会在未上电时钟的 SMMU 寄存器上执行，造成超时甚至总线卡死。销毁路径至少必须无条件清理软件状态与指针，避免把悬空 `cb->cfg` 留给下次全局 reset。

  **主审补充 / 合入注意事项**：`arm_smmu_domain_free`（:946 附近）调用本函数后仍会释放 `smmu_domain`；若 `rpm_get` 失败直接 return，`smmu->cbs[cbndx].cfg` 仍指向即将释放的 `&smmu_domain->cfg` 且 context bitmap 未回收，后续新 domain 分配到同 CB 或 fault handler 遍历 cbs 时发生 UAF。使失败时仍执行清理（或仅跳过寄存器写但清软件指针 `cfg=NULL` 与释放页表/位图）更安全。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/iommu/arm/arm-smmu/arm-smmu.c
  +++ b/drivers/iommu/arm/arm-smmu/arm-smmu.c
  @@ -893,8 +893,7 @@
   
   	ret = arm_smmu_rpm_get(smmu);
   	if (ret < 0)
  -		return;
  -
  +		dev_warn(smmu->dev, "rpm_get failed on domain teardown: %d\n", ret);
   	/*
   	 * Disable the context bank and free the page tables before freeing
   	 * it.
  ```

### [MLG-72] P3 Gap 4 — dwc3_qcom_resume 错误路径不回滚已禁用的 wakeup IRQ（clk 失败）且忽略 interconnect 使能失败返回 0

- **原分组候选编号**：`G7-10-11`
- **精确位置**：`src/ack-7.3/drivers/usb/dwc3/dwc3-qcom.c:380-398`
- **函数 / 所属模块（DSU 实测状态）**：dwc3_qcom_resume（dwc3-qcom 内置 =y，DSU USB 控制器运行中）
- **触发场景**：USB resume 时 clk_bulk_prepare_enable 或 icc enable 失败
- **关键源码摘录**（`src/ack-7.3/drivers/usb/dwc3/dwc3-qcom.c:380-384`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (dwc3_qcom_is_host(qcom) && wakeup)
  		dwc3_qcom_disable_interrupts(qcom);
  
  	ret = clk_bulk_prepare_enable(qcom->num_clocks, qcom->clks);
  	if (ret < 0)
  ```
- **触发路径与根因**：

  - 当控制器处于 host 角色且 `wakeup == true`（liuqin `role-switch-default-mode = "host"`，外接 USB dock/U 盘时满足 `dwc3_qcom_is_host(qcom)`；`dwc3_qcom_runtime_suspend`/`resume` 也固定传 `wakeup = true`，`:822,831`）时，`dwc3_qcom_resume` 先调 `dwc3_qcom_disable_interrupts`（`:380-381`）对 `dp_hs_phy`、`dm_hs_phy`、`ss_phy`、`qusb2_phy` IRQ 执行 `disable_irq_nosync` + `disable_irq_wake`（`:271-272`）。`disable_irq_nosync` 每次都会使 IRQ `desc->depth` 加 1。
    - 若随后的 `clk_bulk_prepare_enable` 返回负值（`:383-385`，时钟父源/PLL 或 RPMh 投票瞬时失败），函数直接返回：没有重新 enable 刚才禁掉的 IRQ。Linux runtime/system PM 遇到 resume 失败后，后续总线访问或 PM 操作会重试 resume；每次重试 `dwc3_qcom_resume` 都会因 `is_suspended` 仍为 `true` 再次执行 `dwc3_qcom_disable_interrupts`，使 `depth` 从 1 涨到 2、3……
    - 即使某次 `clk_bulk_prepare_enable` 后来成功，本次 resume 过程里 `is_suspended` 被置为 `false` 后也没有调用 `enable_interrupts`（代码只在 suspend `:364` 里 enable IRQ）——因此中断要一直等到**下一次挂起**才只被 `enable_irq` 一次，剩余累积的 `disable` 深度（depth > 0）让所有 USB 唤醒中断继续保持禁用，表现为插拔/远端唤醒失效。

  另一条同函数问题（dwc3_qcom_interconnect_enable 失败仅打印 dev_warn 后仍置 is_suspended=false 并返回 0）：- `icc_enable`/`icc_disable` 经 `__icc_enable`（`drivers/interconnect/core.c:768-786`）修改 `reqs[i].enabled` 后调用 `icc_set_bw`，后者会把带宽/投票下发给 QCOM interconnect provider，**provider 设置失败时会返回负 errno**。liuqin `usb_1` 的 `usb-ddr`（`aggre1_noc -> SLAVE_EBI1` DDR 路径）与 `apps-usb` 都是真实 NOC 路径，不是 dummy。
    - 在 `dwc3_qcom_interconnect_enable`（`:135-143`）中，若 `icc_enable(ddr)` 成功而 `icc_enable(apps)` 失败，helper 会尝试 `icc_disable(ddr)` 回滚（且忽略回滚返回值）并返回负 `ret`。但 `dwc3_qcom_resume` 在 `:387-389` 只 `dev_warn` 不返回错误，继续访问 `qscratch_base` MMIO（`:393-395`），并在 `:398` 把 `is_suspended` 清成 `false`、`:400` 返回 0。
    - 外层随后无条件推进 DWC3 核心 resume：`dwc3_qcom_pm_resume` 在 `:791` 调 `dwc3_pm_resume`（`core.c:2834 dwc3_resume_common` -> `dwc3_core_init_for_resume` 重新初始化 DWC3 核心寄存器），或 `dwc3_qcom_runtime_resume` 在 `:835` 调 `dwc3_runtime_resume`（`core.c:2745 dwc3_resume_common`）。即在 **interconnect 投票被回滚/缺失**的情况下对 USB 控制器做寄存器与 DMA 访问，可能造成 NOC 无响应超时、USB 控制器状态机锁死或设备掉线无法恢复。
    - 对称的 `dwc3_qcom_suspend` 在 `:351` 先 `clk_bulk_disable_unprepare` 关了时钟，`:353` `dwc3_qcom_interconnect_disable` 失败后也只 `dev_warn` 并继续把 `is_suspended` 置 `true` 返回 0（`:367-369`）。若 `icc_disable(apps)` 失败且内部 `icc_enable(ddr)` 回滚也失败（`:156` 未检查回滚返回值），便留下部分互联关闭/部分开启而软件自报“已正常挂起”的分裂状态。
    - 另外 `dwc3_qcom_pm_suspend`（`:765-771`）与 `dwc3_qcom_runtime_suspend`（`:818-822`）目前都假设 `dwc3_qcom_suspend` 不会失败（在 `dwc3_pm_suspend`/`dwc3_runtime_suspend` 成功之后才调用它，失败时直接返回而不回滚 core suspend）；修复下面代码使其可返回错误时，外层也必须同步加 core 回滚（`dwc3_pm_resume` / `dwc3_runtime_resume`），否则会引入新的 suspend/resume 不对称。

  **主审补充 / 合入注意事项**：在 host + wakeup 路径 :381 先 `dwc3_qcom_disable_interrupts` 关掉一组唤醒 IRQ，若 :383 clk 使能失败直接 return 不恢复，下一次 resume 重试会再次 disable 触发 IRQ disable 计数失衡/WARN。:387 interconnect 使能失败只 warn 还继续把 `is_suspended=false` 返回 0，让 USB 在 DDR 带宽投票未生效下传输。上方 diff 在两类失败都回滚恢复 IRQ 和时钟（`dwc3_qcom_enable_interrupts` 已在 :330 定义）。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/usb/dwc3/dwc3-qcom.c
  +++ b/drivers/usb/dwc3/dwc3-qcom.c
  @@ -381,13 +381,19 @@
   		dwc3_qcom_disable_interrupts(qcom);
   
   	ret = clk_bulk_prepare_enable(qcom->num_clocks, qcom->clks);
  -	if (ret < 0)
  -		return ret;
  +	if (ret < 0) {
  +		if (dwc3_qcom_is_host(qcom) && wakeup)
  +			dwc3_qcom_enable_interrupts(qcom);
  +		return ret;
  +	}
   
   	ret = dwc3_qcom_interconnect_enable(qcom);
  -	if (ret)
  -		dev_warn(qcom->dev, "failed to enable interconnect: %d\n", ret);
  -
  +	if (ret) {
  +		clk_bulk_disable_unprepare(qcom->num_clocks, qcom->clks);
  +		if (dwc3_qcom_is_host(qcom) && wakeup)
  +			dwc3_qcom_enable_interrupts(qcom);
  +		return ret;
  +	}
   	/* Clear existing events from PHY related to L2 in/out */
   	for (i = 0; i < qcom->num_ports; i++) {
   		dwc3_qcom_setbits(qcom->qscratch_base,
  ```

### [MLG-73] P3 Gap 4 — EVA free_dma_mem / fail_map 回收 DSP 内存所有权失败仍清标志并把物理页释放回 HLOS 堆

- **原分组候选编号**：`M-D`
- **精确位置**：`src/ack-7.3/techpack/eva/msm/eva/msm_smem.c:478-505（fail_map :457-464，need_hyp_assign 条件 :391-394）`
- **函数 / 所属模块（DSU 实测状态）**：free_dma_mem / alloc_dma_mem（msm-eva.ko，DSU lsmod 已加载）
- **触发场景**：仅当 `mem_buf_lend` 返回 -EOPNOTSUPP 走 cvp_scm_assign_sgt 兜底 hyp_assign 后，reclaim 回 HLOS 的 SCM 调用又失败时
- **关键源码摘录**（`src/ack-7.3/techpack/eva/msm/eva/msm_smem.c:478-482`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	if (mem->hyp_assigned_vmid && mem->mapping_info.table) {
  		int hrc = cvp_scm_assign_sgt(mem->mapping_info.table,
  					     mem->hyp_assigned_vmid, VMID_HLOS,
  					     QCOM_SCM_PERM_RWX);
  		if (hrc)
  ```
- **触发路径与根因**：

  在 `free_dma_mem`（:478-487）与 `fail_map`（:457-462）中，把页面从非 HLOS VMID 归还 `VMID_HLOS` 的 `cvp_scm_assign_sgt` 若返回失败，代码只打印日志（`fail_map` 连返回值都不看），随后无条件把 `mem->hyp_assigned_vmid = 0`，继续解映射 IOVA、`dma_heap_buffer_free` 把物理页还给堆/buddy。若页仍归 DSP/VMID 所有，被内核重新分配后访问将触发 Stage-2 XPU fault。

  主审已核实触发前提较窄：`need_hyp_assign` 仅在 `mem_buf_lend(dbuf,&arg)` 返回 `-EOPNOTSUPP`（:391-394）时才为真（liuqin 正常路径 `mem_buf_lend` 在 `mem_buf_stub.c` 已实现，通常不走兜底），且还需 reclaim 失败，故定 P3 防御性加固。宁可泄漏一块 smem/dmabuf 也绝不能把 DSP 拥有的页还给 buddy。

  **主审补充 / 合入注意事项**：`free_dma_mem` 提前 `return hrc` 会跳过后面 `dma_heap_buffer_free`，物理页仍保留在 smem 引用中不会回到 buddy（虽然 `msm_cvp_smem_free` 部分调用方忽略返回值，宁可泄漏也不能错误释放）；`fail_map:` 路径同理，reclaim 失败时不应直接落入 `fail_unmap_device`/`dma_heap_buffer_free`，应保持 `hyp_assigned_vmid` 并延后回收。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/eva/msm/eva/msm_smem.c
  +++ b/techpack/eva/msm/eva/msm_smem.c
  @@ -479,10 +479,11 @@
   		int hrc = cvp_scm_assign_sgt(mem->mapping_info.table,
   					     mem->hyp_assigned_vmid, VMID_HLOS,
   					     QCOM_SCM_PERM_RWX);
  -		if (hrc)
  -			dprintk(CVP_ERR,
  -				"Failed to reclaim dmabuf from vmid %d: %d\n",
  +		if (hrc) {
  +			dprintk(CVP_ERR, "Failed to reclaim dmabuf from vmid %d: %d\n",
   				mem->hyp_assigned_vmid, hrc);
  +			return hrc;
  +		}
   		mem->hyp_assigned_vmid = 0;
   	}
   
  ```

### [MLG-74] P3 Gap 4 — msm_audio_hyp_unassign 在 SCM 归还内存失败时仍无条件清 hyp_assign=false，抹掉失败状态

- **原分组候选编号**：`MSM_AUDIO_ION_UNASSIGN`
- **精确位置**：`src/ack-7.3/techpack/audio/dsp/msm_audio_ion.c:654-664`
- **函数 / 所属模块（DSU 实测状态）**：msm_audio_hyp_unassign（audpkt_ion_dlkm，DSU lsmod 已加载；/dev/msm_audio_ion 为 root:audio 0666）
- **触发场景**：qcom_scm_assign_mem 归还 LPASS/ADSP_HEAP 内存给 HLOS 返回负错误时
- **关键源码摘录**（`src/ack-7.3/techpack/audio/dsp/msm_audio_ion.c:655-659`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		ret = qcom_scm_assign_mem(msm_audio_fd_data->paddr, msm_audio_fd_data->plen,
  			&src_vmid_unmap_list, dst_vmids_unmap, ARRAY_SIZE(dst_vmids_unmap));
  		if (ret < 0) {
  			pr_err("%s: qcom assign unmap failed result = %d addr = 0x%llx size = %zu\n",
  			__func__, ret, msm_audio_fd_data->paddr, msm_audio_fd_data->plen);
  ```
- **触发路径与根因**：

  来自 G4 待复核项的**确定性代码事实部分**（不依赖用户态调用顺序）：`qcom_scm_assign_mem` 返回 `ret < 0` 时仅打印 `pr_err`，紧接着 :661 依然执行 `hyp_assign = false`；而 crash handler（:691-692）靠 `if (hyp_assign)` 决定是否重试 unassign，标志一清，失败借出的内存再也没机会回收。

  **主审补充 / 合入注意事项**：另一子点（放入待复核，不计入确认数）：`IOCTL_UNMAP_PHYS_ADDR` 若用户态未先 `UNMAP_HYP_ASSIGN` 就直接解映射释放 fd 记录，`msm_audio_delete_fd_entry` 不检查 `hyp_assign`，建议真机核对音频守护进程释放顺序后再决定是否在该 ioctl 里强制先 unassign。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/audio/dsp/msm_audio_ion.c
  +++ b/techpack/audio/dsp/msm_audio_ion.c
  @@ -656,7 +656,8 @@
   			&src_vmid_unmap_list, dst_vmids_unmap, ARRAY_SIZE(dst_vmids_unmap));
   		if (ret < 0) {
   			pr_err("%s: qcom assign unmap failed result = %d addr = 0x%llx size = %zu\n",
  -			__func__, ret, msm_audio_fd_data->paddr, msm_audio_fd_data->plen);
  +				__func__, ret, msm_audio_fd_data->paddr, msm_audio_fd_data->plen);
  +			return ret;
   		}
   		msm_audio_fd_data->hyp_assign = false;
   		pr_debug("%s: qcom scm unmap success\n", __func__);
  ```

---

## Gap 5：7.3 动态 GPIO base（551+）与老式 gpio_* 误用（确认 0 条）

**本章在 liuqin 当前实际执行路径上确认 0 条。** 主线程对 `1 << gpio` / `BIT(gpio)` 做了全量扫描（0 命中），28 处 `of_get_named_gpio` 均检查了后续 `gpio_is_valid` / `<0` 守卫；唯一一处有逻辑瑕疵的 `dp_power_request_gpios` 回滚（原 G1-14）因 `&mdss_dp0` 在 liuqin DT 中为 `status = "disabled"` 不可达，按任务书“不报未执行死代码”移入附录 A.2 备查。

## Gap 6：dma 映射长度、原子上下文睡眠与 DT/固件/电压资源冲突（确认 4 条）

### [MLG-75] P1 Gap 6 — 相机 SMMU context fault 在硬中断 handler 内 mutex_lock 并直接同步调用含 mutex_lock 的 work 函数

- **原分组候选编号**：`G2-13`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_smmu/cam_smmu_api.c:893-897（同步调用体 :539-558，INIT_WORK :4538）`
- **函数 / 所属模块（DSU 实测状态）**：cam_smmu_iommu_fault_handler / cam_smmu_page_fault_work（camera.ko，DSU 已加载）
- **触发场景**：运行时硬件事件可达（任意相机 context bank SMMU 页错误）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_smmu/cam_smmu_api.c:893-897`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	mutex_lock(&iommu_cb_set.payload_list_lock);
  	list_add_tail(&payload->list, &iommu_cb_set.payload_list);
  	mutex_unlock(&iommu_cb_set.payload_list_lock);
  
  	cam_smmu_page_fault_work(&iommu_cb_set.smmu_work);
  ```
- **触发路径与根因**：

  主审逐层核实的硬中断证据链：
  1. `cam_smmu_api.c:4283-4285` 通过 `iommu_set_fault_handler` 注册本回调；liuqin 相机 SMMU 挂在非 Adreno 的 `apps_smmu`（`sm8450.dtsi` compatible `"qcom,sm8450-smmu-500", "arm,mmu-500"`）下。
  2. `arm-smmu-qcom.c:744-747` 对非 Adreno `qcom_smmu_500_impl` 的 `.context_fault_needs_threaded_irq = true` 包在 `#ifdef CONFIG_ARM_SMMU_QCOM_DEBUG` 内，而 `.config` 实测 `# CONFIG_ARM_SMMU_QCOM_DEBUG is not set`。
  3. 因此 `drivers/iommu/arm/arm-smmu/arm-smmu.c:858-866` 走 `else` 用 `devm_request_irq` 注册 `arm_smmu_context_fault` → 回调在**硬中断上下文**执行。
  4. `:882` 分配 payload 时作者特意用了 `GFP_ATOMIC`（证明知道不可睡眠），但 `:893` 却 `mutex_lock` 链表锁，且 `:897` 直接同步调用 `cam_smmu_page_fault_work(...)`（函数指针调用而非 `schedule_work`，使 `:4538` 的 `INIT_WORK` 形同虚设）；后者 `:547` 再次 `mutex_lock` 并执行 `cam_check_iommu_faults`、回调 `handler[j]` 和寄存器 dump。
  一旦硬中断与正持有 `payload_list_lock` 的进程上下文竞争（关中断抢占持锁者），`mutex_lock` 睡眠即形成**死锁**；即使无竞争，硬中断内睡眠调度也违反原子上下文铁律。

  **主审补充 / 合入注意事项**：附注：work 函数目前每次只取 1 个 payload，在极端多 fault 并发下可改成 while 循环排空链表（摘节点时持 spinlock，出锁后做睡眠处理与回调）。另注意 handler 返回 `-ENOSYS` 会触发 mainline SMMU fault 返回语义，保持原返回值不动。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_smmu/cam_smmu_api.c
  +++ b/techpack/camera/drivers/cam_smmu/cam_smmu_api.c
  @@ -182,7 +182,7 @@
   	u32 cb_num;
   	u32 cb_init_count;
   	struct work_struct smmu_work;
  -	struct mutex payload_list_lock;
  +	spinlock_t payload_list_lock;
   	struct list_head payload_list;
   	u32 non_fatal_fault;
   	struct dentry *dentry;
  @@ -543,19 +543,17 @@
   	struct cam_smmu_work_payload *payload;
   	uint32_t buf_info;
   	struct cam_smmu_pf_info pf_info;
  -
  -	mutex_lock(&iommu_cb_set.payload_list_lock);
  +	unsigned long flags;
  +
  +	spin_lock_irqsave(&iommu_cb_set.payload_list_lock, flags);
   	if (list_empty(&iommu_cb_set.payload_list)) {
  -		CAM_ERR(CAM_SMMU, "Payload list empty");
  -		mutex_unlock(&iommu_cb_set.payload_list_lock);
  +		spin_unlock_irqrestore(&iommu_cb_set.payload_list_lock, flags);
   		return;
   	}
  -
   	payload = list_first_entry(&iommu_cb_set.payload_list,
  -		struct cam_smmu_work_payload,
  -		list);
  +		struct cam_smmu_work_payload, list);
   	list_del(&payload->list);
  -	mutex_unlock(&iommu_cb_set.payload_list_lock);
  +	spin_unlock_irqrestore(&iommu_cb_set.payload_list_lock, flags);
   
   	cam_check_iommu_faults(payload->domain, &pf_info);
   
  @@ -850,7 +848,7 @@
   	char *cb_name;
   	int idx;
   	struct cam_smmu_work_payload *payload;
  -
  +	unsigned long irq_flags;
   	if (!token) {
   		CAM_ERR(CAM_SMMU,
   			"token is NULL, domain = %pK, device = %pK,iova = %lX, flags = %d",
  @@ -890,11 +888,11 @@
   	payload->token = token;
   	payload->idx = idx;
   
  -	mutex_lock(&iommu_cb_set.payload_list_lock);
  +	spin_lock_irqsave(&iommu_cb_set.payload_list_lock, irq_flags);
   	list_add_tail(&payload->list, &iommu_cb_set.payload_list);
  -	mutex_unlock(&iommu_cb_set.payload_list_lock);
  -
  -	cam_smmu_page_fault_work(&iommu_cb_set.smmu_work);
  +	spin_unlock_irqrestore(&iommu_cb_set.payload_list_lock, irq_flags);
  +
  +	schedule_work(&iommu_cb_set.smmu_work);
   
   	return -ENOSYS;
   }
  @@ -4536,7 +4534,7 @@
   	struct device *master_dev, void *data)
   {
   	INIT_WORK(&iommu_cb_set.smmu_work, cam_smmu_page_fault_work);
  -	mutex_init(&iommu_cb_set.payload_list_lock);
  +	spin_lock_init(&iommu_cb_set.payload_list_lock);
   	INIT_LIST_HEAD(&iommu_cb_set.payload_list);
   	cam_smmu_create_debug_fs();
   
  ```

### [MLG-76] P2 Gap 6 — SFE 错误中断 tasklet bottom half 无条件 kcalloc(GFP_KERNEL)，在 softirq 上下文睡眠分配

- **原分组候选编号**：`G2-14`
- **精确位置**：`src/ack-7.3/techpack/camera/drivers/cam_isp/isp_hw_mgr/isp_hw/sfe_hw/sfe_top/cam_sfe_top.c:272（bottom half 调用点 :1419）`
- **函数 / 所属模块（DSU 实测状态）**：cam_sfe_top_print_debug_reg_info <- cam_sfe_top_handle_err_irq_bottom_half（camera.ko，DSU 已加载，SFE DT enabled）
- **触发场景**：运行时相机 SFE violation/overflow 错误中断（tasklet softirq 上下文）
- **关键源码摘录**（`src/ack-7.3/techpack/camera/drivers/cam_isp/isp_hw_mgr/isp_hw/sfe_hw/sfe_top/cam_sfe_top.c:270-274`，逐字摘自 HEAD 磁盘文件）：
  ```c
  	num_reg = common_data->common_reg->num_debug_registers;
  	mem_base = soc_info->reg_map[SFE_CORE_BASE_IDX].mem_base;
  	reg_val    = kcalloc(num_reg, sizeof(uint32_t), GFP_KERNEL);
  	if (!reg_val)
  		return;
  ```
- **触发路径与根因**：

  `cam_sfe_top_start` 在 `:1614-1623` 订阅 SFE 错误中断，bottom half 指定为 `cam_sfe_top_handle_err_irq_bottom_half`，并显式传入 `&tasklet_bh_api`（`:1622`）。`tasklet_bh_api` 的入队函数是 `cam_tasklet_enqueue_cmd`（`cam_tasklet_util.c:78-81`），底层通过 `tasklet_init(&tasklet->tasklet, cam_tasklet_action, ...)`（`:257`）注册，最终在 `cam_tasklet_action` 中以 `tasklet_cmd->bottom_half_handler(...)`（`:347`）回调执行。tasklet 属于 softirq 上下文（BH disabled / `in_serving_softirq()` 为真），**不可睡眠**。但 `cam_sfe_top_handle_err_irq_bottom_half` 只要命中 `error_irq_mask` 就在 `:1419` 无条件调用 `cam_sfe_top_print_debug_reg_info`，后者在 `:272` 执行 `kcalloc(..., GFP_KERNEL)`。liuqin DT 中 SFE 节点为 `status = "okay"`，SFE violation/overflow 错误中断在异常相机流中即可触发；GFP_KERNEL 分配在 tasklet 内遇到内存回收/页换出时会睡眠，触发 atomic sleep（`might_sleep` 告警、`scheduling while atomic` 甚至死锁）。该路径不受 debugfs 开关控制。

  **主审补充 / 合入注意事项**：`cam_sfe_top_start`（:1614-1623）注册 bottom half 传入 `&tasklet_bh_api`，底层 `tasklet_init` 在 softirq（BH disabled）上下文执行；`GFP_KERNEL` 分配在内存紧张时会触发直接回收睡眠，违反 AGENTS 红线 #15。最小改 `GFP_ATOMIC`。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/techpack/camera/drivers/cam_isp/isp_hw_mgr/isp_hw/sfe_hw/sfe_top/cam_sfe_top.c
  +++ b/techpack/camera/drivers/cam_isp/isp_hw_mgr/isp_hw/sfe_hw/sfe_top/cam_sfe_top.c
  @@ -269,7 +269,7 @@
   	soc_info = common_data->soc_info;
   	num_reg = common_data->common_reg->num_debug_registers;
   	mem_base = soc_info->reg_map[SFE_CORE_BASE_IDX].mem_base;
  -	reg_val    = kcalloc(num_reg, sizeof(uint32_t), GFP_KERNEL);
  +	reg_val    = kcalloc(num_reg, sizeof(uint32_t), GFP_ATOMIC);
   	if (!reg_val)
   		return;
   
  ```

### [MLG-77] P2 Gap 6 — qseecom_remove 在 spin_lock_irqsave 关中断区间调 mutex_lock 和 qseecom_unload_app 等可睡眠函数

- **原分组候选编号**：`G6-11`
- **精确位置**：`src/ack-7.3/drivers/misc/qseecom.c:9723-9746`
- **函数 / 所属模块（DSU 实测状态）**：qseecom_remove（qseecom 内置 `CONFIG_QSEECOM=y`，DSU 已 probe，`/dev/qseecom` 活跃）
- **触发场景**：需 root 写 /sys/bus/platform/drivers/qseecom/unbind（未设 suppress_bind_attrs）且已注册内核 client 时
- **关键源码摘录**（`src/ack-7.3/drivers/misc/qseecom.c:9735-9739`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		list_del(&kclient->list);
  		mutex_lock(&app_access_lock);
  		ret = qseecom_unload_app(kclient->handle->dev, false);
  		mutex_unlock(&app_access_lock);
  		if (!ret) {
  ```
- **触发路径与根因**：

  触发路径与根因：
    - 锁区间：:9723 `spin_lock_irqsave(&qseecom.registered_kclient_list_lock, flags)` 同时关本地中断并持自旋锁，直到 :9746 才 `spin_unlock_irqrestore`。
    - 锁内可睡眠调用：锁区间内 :9736 `mutex_lock(&app_access_lock)`（睡眠锁），:9737 `qseecom_unload_app` 内部还会 `mutex_lock`、在 `__qseecom_cleanup_app` 中 :3052 解锁 `app_access_lock` 后 `wait_event_interruptible`（:3054-3055，进程睡眠）、重新拿 `app_access_lock`（:3062），并在 `__qseecom_unload_app` 中发起 `qseecom_scm_call`（:3077）处理 TZ 重入/阻塞（`__qseecom_process_reentrancy_blocked_on_listener` :3105，可能等待用户态 listener 回调），以及 `kfree_sensitive`（正常 kfree 非阻塞，但整体路径大量睡眠点）。
    - 触发方式：`qseecom_plat_driver`（:9888-9897）没有设置 `.suppress_bind_attrs`，root 通过写 `/sys/bus/platform/drivers/qseecom/unbind`（或设备树/总线触发 remove）即可直接进入该路径。在持自旋锁且 IRQ 关闭状态下睡眠，内核开启 `CONFIG_DEBUG_ATOMIC_SLEEP` 时必报 `BUG: scheduling while atomic` / `might_sleep` 栈警告；未开 debug 时会造成关中断长睡眠、死锁风险（尤其 `__qseecom_cleanup_app` 在 :3052 `mutex_unlock(&app_access_lock)` 试图释放锁外锁模型）及中断丢失。

  **主审补充 / 合入注意事项**：原代码 `spin_lock_irqsave`（关本地中断）与 `spin_unlock_irqrestore` 之间直接 `mutex_lock(&app_access_lock)` 并调 `qseecom_unload_app`（内部有 `wait_event_interruptible` 和 TZ SCM 调用）；`kclient->handle==NULL` 分支还边遍历边删链表节点。改为自旋锁内只摘链表节点、出锁后再做 mutex 与 unload（`for(;;)` 循环每次重新持锁取首节点，避免边遍历边释放当前节点导致迭代器失效），与 G6 提供的 list_splice 思路等价且更紧凑。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/drivers/misc/qseecom.c
  +++ b/drivers/misc/qseecom.c
  @@ -9720,19 +9720,22 @@
   	int ret = 0;
   
   	atomic_set(&qseecom.qseecom_state, QSEECOM_STATE_NOT_READY);
  -	spin_lock_irqsave(&qseecom.registered_kclient_list_lock, flags);
  -
  -	list_for_each_entry_safe(kclient, kclient_tmp,
  -		&qseecom.registered_kclient_list_head, list) {
  -
  -		/* Break the loop if client handle is NULL */
  +
  +	for (;;) {
  +		spin_lock_irqsave(&qseecom.registered_kclient_list_lock, flags);
  +		kclient = list_first_entry_or_null(&qseecom.registered_kclient_list_head,
  +					struct qseecom_registered_kclient_list, list);
  +		if (!kclient) {
  +			spin_unlock_irqrestore(&qseecom.registered_kclient_list_lock, flags);
  +			break;
  +		}
  +		list_del_init(&kclient->list);
  +		spin_unlock_irqrestore(&qseecom.registered_kclient_list_lock, flags);
  +
   		if (!kclient->handle) {
  -			list_del(&kclient->list);
   			kfree_sensitive(kclient);
  -			break;
  -		}
  -
  -		list_del(&kclient->list);
  +			continue;
  +		}
   		mutex_lock(&app_access_lock);
   		ret = qseecom_unload_app(kclient->handle->dev, false);
   		mutex_unlock(&app_access_lock);
  @@ -9742,8 +9745,6 @@
   			kfree_sensitive(kclient);
   		}
   	}
  -
  -	spin_unlock_irqrestore(&qseecom.registered_kclient_list_lock, flags);
   
   	if (qseecom.qseos_version > QSEEE_VERSION_00)
   		qseecom_unload_commonlib_image();
  ```

### [MLG-78] P2 Gap 6 — DT reserved-memory 残留 388.5 MiB 无消费者 no-map 内存（mpss_mem 306M + oem_vm_mem 80M + rmtfs_mem 2.5M）

- **原分组候选编号**：`G6-12`
- **精确位置**：`src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:339-346（继承自 sm8450.dtsi 的 mpss_mem 与 oem_vm_mem 未禁用；:22 /delete-node/ 被 :339 重建抵消）`
- **函数 / 所属模块（DSU 实测状态）**：early_init_dt_scan_reserved_mem（开机必生效；已用内核 dtc 反编译当前 DSU `boot-los24-native.img` 内 FDT 逐字节核对）
- **触发场景**：每次开机必生效：物理 DDR 被永久 no-map 预留但无任何活跃驱动或消费者 phandle（当前 DSU 实测 MemTotal 仅 7,127,380 kB）
- **关键源码摘录**（`src/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts:339-342`，逐字摘自 HEAD 磁盘文件）：
  ```c
  		rmtfs_mem: memory@f8700000 {
  			compatible = "qcom,rmtfs-mem";
  			reg = <0x0 0xf8700000 0x0 0x280000>;
  			no-map;
  ```
- **触发路径与根因**：

  主审在真机 DSU 当前 `boot-los24-native.img` 解包出的 FDT（与 `boot-ack73-native.sym.dtb` 逐字节相同，335565 B）上用 `out/ack-7.3/scripts/dtc/dtc` 反编译，并直接对照 `tmpdev/stock/stock-runtime.dts` 复核，结论如下（**修正并剔除子代理的一处事实错误**）：

  1. **`mpss_mem`（`memory@8bc00000`，0x13200000 = 306 MiB，`no-map`，phandle `<0xd7>`）**：合并 DTB 中引用 `<0xd7>` 的唯一消费者是 `remoteproc@4080000`（`compatible = "qcom,sm8450-mpss-pas"`），其 **`status = "disabled"`**；stock `mpss_region@8bc00000` 同样明确 `status = "disabled"`。无任何活跃消费者，306 MiB 纯浪费。
  2. **`oem_vm_mem`（`memory@bb000000`，0x5000000 = 80 MiB，`no-map`）**：合并 DTB 中**没有 phandle**，不可能被任何 `memory-region` 引用；stock `reserved-memory` 没有覆盖该地址的节点，且 stock `/memory` 首段 `reg = <0x00 0x80000000 0x00 0x6a000000>`（`0x80000000..0xea000000`）把 `0xbb000000` 包含在普通可用 Linux RAM 内。80 MiB 纯浪费。
  3. **`rmtfs_mem`（`memory@f8700000`，0x280000 = 2.5 MiB，`no-map`）**：liuqin dts :22 本意 `/delete-node/ &rmtfs_mem;`，但同文件后面 :339-346 又在 `&reserved-memory` 内重新声明同名节点，DTC 顺序处理后节点依然完整存在（合并 DTB 确认无 phandle、无消费者）；`# CONFIG_QCOM_RMTFS_MEM is not set` 无驱动接管，stock 该地址也无保留区。2.5 MiB 纯浪费。

  **合计确定浪费 = 306 + 80 + 2.5 = 388.5 MiB（407,232 KiB）**，开机被永久排除出 buddy/可用 RAM。

  **主审拦下子代理误报（切勿禁用！）**：G6 原报告还把 `trust_ui_vm_mem`（`memory@e0b00000`，约 74.95 MiB）列为无消费者浪费（合计虚报为 463.45 MiB）。主审核实 stock `stock-runtime.dts:227-230` **同样存在 `trust_ui_vm_region@e0b00000`（`no-map`）**，只是 stock 节点只写了单元名地址、没写 `reg` 属性导致脚本漏配；stock 中它由 `qcom,gh_vm_loader_sec@e0b00000`（`memory-region = <0xb8>`，TrustUI/secure VM）引用。该保留区可能关系 QTEE TrustUI 固定物理地址约定，**明确排除、不要动它**。

  **主审补充 / 合入注意事项**：将 rmtfs_mem 重声明块删除（还原 :22 `/delete-node/` 本意），并在 dts 末尾对 `mpss_mem` 与 `oem_vm_mem` 设 `status = "disabled"`（内核 `of_reserved_mem.c` 会跳过不可用节点，同时 label 保留在 dts 里清晰可逆）。`trust_ui_vm_mem` 保持原样不动。合入编译后需用 `scripts/dtc/dtc -I dtb` 反编译产物确认三处节点均 disabled/消失，真机 `fastboot boot` 前须经用户批准。
- **最小修复补丁建议**（已在 `/tmp` 副本通过 `git apply --check -p1` 验证，**未应用到仓库**）：
  ```diff
  --- a/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts
  +++ b/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts
  @@ -336,14 +336,6 @@
   			no-map;
   		};
   
  -		rmtfs_mem: memory@f8700000 {
  -			compatible = "qcom,rmtfs-mem";
  -			reg = <0x0 0xf8700000 0x0 0x280000>;
  -			no-map;
  -
  -			qcom,client-id = <1>;
  -			qcom,vmid = <QCOM_SCM_VMID_MSS_MSA>;
  -		};
   
   		splash_region@b8000000 {
   			reg = <0x0 0xb8000000 0x0 0x2b00000>;
  @@ -3657,3 +3649,4 @@
   		qcom,shutdown-voltage = <0xd16>;
   	};
   };
  +
  &mpss_mem {
  	status = "disabled";
  };
  
  &oem_vm_mem {
  	status = "disabled";
  };
  ```

---

## 附录 A：已验证无问题的扫描项、被拦截的误报与不可达死路径（防瞎改必读）

这一节与确认清单同等重要：**审计中有多处子代理或简单正则初判“像 bug”，经主审读底层代码和 DSU 实机 DT 后被证实为误报或不可达**。如果盲目按未经复核的扫描结果改代码，会把当前全绿的 DSU 基线改坏。

### A.1 Gap 1 专项：17 处 `regulator_is_enabled` 与负 errno 细节校正

- **精确语义校正（不影响 Gap 结论但应知根知底）**：任务书背景写 `regulator_is_enabled()` 未使能前返回 `-ENOTRECOVERABLE (-131)`。主审读 7.3 `drivers/regulator/qcom-rpmh-regulator.c:289-294,542-543` 核实：该驱动 `is_enabled` 回调返回的是 `vreg->enabled`，其初值是 **`-EINVAL (-22)`**（`:542`）；`-ENOTRECOVERABLE (-131)` 是 `vreg->voltage_selector` 的初值（`:543`，会在电压读取路径体现）。两者都是**负 errno、非零 int**，所以“`if (regulator_is_enabled(r))` 把负值当真跳过上电”的 Gap 机制完全成立。同时 `regulator_is_enabled` 核心实现（`drivers/regulator/core.c:3545-3547`）会调 `regulator_lock()` 拿 **mutex**，因此在中断/spinlock 原子区间里也不能调用它。
- 17 处全量复核分布：
  - 已在 HEAD 正确修复（6 处）：`fpc1020_tee.c`（`<= 0` / `> 0` 判断 5 处及 sysfs 原值返回）与 `sde_io_util.c:440`（`<= 0` 判断）。
  - `btpower.c:1143`：已是 `regulator_is_enabled(handle->reg) > 0`，安全。
  - KGSL 的 5 处（`adreno.c:1600,1604`、`adreno_a6xx.c:549`、`kgsl_util.c:35,39`）：其 `pwr->cx_gdsc` / `pwr->gx_gdsc` 是 `devm_regulator_get(..., "vddcx"/"vdd")`（`kgsl_pwrctrl.c:1653-1656`），但在 liuqin DT（`sm8475-xiaomi-liuqin.dts:3325-3326`）中分别绑定到 `gpu_cc_cx_gdsc_reg` / `gpu_cc_gx_gdsc_reg`（**`compatible = "qcom,genpd-regulator"` GDSC 桥**，`:3041-3051`），`is_enabled` 返回非负状态；其中 `adreno_a6xx.c:549` 还属于本机不用的 a6xx 芯片分支。低风险不报。
  - `cvp_hfi.c:330,3557` 与 `venus_hfi.c:433,478`（4 处）：写法是 `if (!regulator_is_enabled(rinfo->regulator))` 检查接管状态，位于 `regulator_enable` 成功之后（或 HW 接管后），enable 成功后 `vreg->enabled` 已置 1（`qcom-rpmh-regulator.c:316`）；即便返回负错误，`!(-EINVAL)` 为 `false` 的方向是“认为已使能”而**不会跳过上电**（仅会漏报一次异常状态），不报。

### A.2 子代理候选中被主审拦截的误报 / 死路径清单

| 原候选编号 | 原报告主张 | 主审复核结论与证据 | 处理 |
|---|---|---|---|
| **G6-12 原稿子项** | 把 `trust_ui_vm_mem`（`e0b00000`，74.95 MiB）当无消费者保留区，建议一并 `status="disabled"`，总浪费报 463.45 MiB | **事实错误（险些造成严重后果）**：stock `stock-runtime.dts:227-230` 明明有 `trust_ui_vm_region@e0b00000 { no-map; phandle=<0xb8>; }`（供 TrustUI `gh_vm_loader_sec` 使用），只因该节点没写 `reg` 属性、只写了单元名地址，子代理脚本按 `reg` 匹配漏掉了它 | **剔除 `trust_ui_vm_mem`**，只确认其余 3 块 388.5 MiB；并在确认项中加粗警示禁止动 TrustUI |
| G1-4 / G1-5 / G1-6 | DP remove / GPIO HPD put / LPHW HPD put 的 workqueue/IRQ 释放与 UAF | 子代理自己也承认 liuqin `&mdss_dp0` 为 `status = "disabled"`（`sm8475-liuqin-sde-display.dtsi:34`），代码编进 `msm_drm.ko` 但 DP 子设备在本机从不 probe | 移出确认清单；将来若启用 DP alt-mode 需先修这三处 |
| G1-14 | `dp_power_request_gpios` 回滚误 free 未申请的 GPIO（唯一原报 Gap 5） | 同属 `dp_power.c` / `&mdss_dp0` disabled 不可达路径 | 移出确认清单（故 Gap 5 确认 0 条） |
| G3-11 | `adreno_a6xx.c:1352` `a6xx_gx_cpr_toggle` 把 `devm_ioremap_resource` 的 ERR_PTR 缓存进 static 指针后 readl | 代码缺陷本身存在，但 `a6xx_gx_cpr_toggle` 早退检查 `.gx_cpr_toggle`，该标志仅 `adreno-gpulist.h:995` 的 **A619/a615** 配置为 true；本机 DT `sm8475-xiaomi-liuqin.dts:3058` 为 `"qcom,adreno-gpu-gen7-4-0"` 走 gen7 | 按死路径移出确认清单（记录在此供以后支持 a615 机型时参考） |
| G3-12 | `kgsl_pwrctrl_init` `devm_clk_get("bimc_gpu_clk")` 未判 IS_ERR 存入 `gpu_bimc_int_clk` | `kgsl_pwrctrl.c:1602-1605` 该赋值被 `of_property_read_u32(..., "qcom,gpu-bimc-interface-clk-freq")` 成功为前置条件；全仓 rg 确认 liuqin 所有 dts/dtsi **均无此属性**，分支不进入，`gpu_bimc_int_clk` 恒 NULL | 移出确认清单 |
| G4-12 子项 2 | `swrm_slvdev_datapath_control` :2308 失败分支漏 PM put | 主审 grep 该函数 :2260-2400 全段，`pm_runtime` 仅有 :2290 与 :2395 两处 `put_autosuspend`，**根本没有 `pm_runtime_get_sync`** | 剔除该子项（保留已铁证的 `swrm_connect_port` 主项） |
| G5-8 原主张 | `bt_power_probe` 失败后 `/dev/btpower` ioctl 直接 UAF 写已释放内存 | 主审 grep `probe_finished`：ioctl 主入口 `:1181` 有 `if (!bt_power_pdata \|\| !probe_finished)` 拦截 | 降级为 P3，保留二次 kfree 与假返回 0 修复，删除夸大的 ioctl 直接 UAF 描述 |
| G1-12 | `dsi_pwr.c` 多处 `of_parse_phandle`/`of_get_child_by_name` 漏 `of_node_put` | 纯 OF 节点引用计数泄漏（probe 期小泄漏），不属于本次 6 类运行时高危语义 Gap 的核心风险 | 按“不报纯风格/低价值项”未纳入确认清单（未来大清理可顺手加 `of_node_put`） |
| G7-03 / G7-07 / G7-09 / G6-9 | GPI resume 残留 `gchan->pm_state`（需先叠 `gpi_terminate_all` 失败）、`arm-smmu` 上游原生 IRQ 容忍/probe 失败 bulk clk、`dynamic_page_pool` 非空 prerelease callback | 均依赖多重前置失败叠加或上游刻意容错设计，对当前稳定 DSU 运行路径无实证影响（`G7-07` 子代理已注明是上游原生写法） | 作为低优先级加固线索保留在原始底稿，不进主确认表以免噪音过大 |

- **补充说明两个未单列的原始候选**：`G4-06`（`wm_adsp` 匿名 `ctl_work` 无指针追踪，模块 remove 时 `wm_adsp2_remove` 释放 `ctl_list` 与 work 回调存在并发 UAF 窗口）——建议在修已上报的 cs35l41 `remove` work 清理项（正文 G4-05）时把匿名 `ctl_work` 纳入统一追踪/取消一并治理；`G2-15`（CSIPHY SOF 调试中断 tasklet 内 `kzalloc(GFP_KERNEL)`）——需 `sof_irq_triggered` 与非默认调试计数阈值同时满足才进入，属非默认调试路径，故未列入确认表。

### A.3 主线程机械扫描命中的典型误报与全绿项

- **`techpack/display/msm/msm_smmu.c:317` `dma_unmap_sg(..., sgt->nents, ...)`（全 889 文件唯一 `dma_unmap_sg` 直调 `->nents` 命中）**：核实同函数 map 处 `:274` 也是 `dma_map_sg_attrs(..., sgt->nents, ...)`，且 map 返回值赋给 `ret`、未改写 `sgt->nents`，map/unmap 入参完全一致，属对称调用，**不是 nents/orig_nents bug**。（7.3 `dma_unmap_sgtable` 内部本身使用 `orig_nents`，走该封装的路径也都安全。）
- **`hif_pm_runtime_get_sync` / `cnss_pci_pm_runtime_get_sync` 错误路径漏 put 嫌疑**：核实 `qca-wifi-host-cmn/hif/src/hif_runtime_pm.c:1052-1058` 在 `ret != 0` 时内部已调 `hif_pm_runtime_put`；`cnss2/pci.c` 多处 `if (ret < 0) goto runtime_pm_put` 对应标签均调用了 `cnss_pci_pm_runtime_put_autosuspend` → **全部排除**。
- **非 optional 的 `regulator_get` / `devm_regulator_get` / `clk_get` / `devm_clk_get` / `gpiod_get` 全量扫描**：除相机用数组下标 `soc_info->clk[i]` 写法的 4 处漏判（已作为确认项上报）外，其余**没有任何一处**只判 `!ptr` 而漏 `IS_ERR`（0 误报残留）。
- **`dma_buf_map_attachment`（7.3 已确认返回 `ERR_PTR`，`drivers/dma-buf/dma-buf.c` 实现里 NULL 也转成 `ERR_PTR(-ENOMEM)`）**：范围内 9 处赋值调用点全部配有 `IS_ERR` 判断，**0 问题**。
- **`alloc_workqueue`/`create_*_workqueue` 返回值检查**：对误用裸 `IS_ERR`（不加 `_OR_NULL`）的检查未发现；4 处 `IS_ERR_OR_NULL` 写法均安全（返回 NULL 不返回 ERR_PTR 的语义被正确覆盖）。
- **非同步 `cancel_delayed_work` 全仓扫描**：仅 `msm_vidc_driver.c:5712`（`msm_vidc_schedule_core_deinit`）1 处候选，核实它是取消旧延时后立即 `schedule_delayed_work` **重排同一个固件卸载 work**（延时合并逻辑），不是释放对象前的漏同步销毁 → **排除**。
- **Gap 5 动态 GPIO base（551）**：全仓正则 `1 << <含gpio/pin变量>` 与 `BIT(<含gpio/pin变量>)` 均 **0 命中**；GPIO 共享引脚（TLMM 80/81/82 与 204、camera sensor/eeprom 共享脚）与 stock 配置一致，属原方案双驱动约定共享而非误用。

## 附录 B：DT 专项（电压步进、QUP/TZ 独占外设、GPIO 冲突）完整对账结论

以下对账基于反编译运行时合并 DTB（含 ABL `entry.15` 叠加与 `abl-symbols.py` 处理后的真实结果）对照 `tmpdev/stock/stock-runtime.dts`，以及 `drivers/regulator/qcom-rpmh-regulator.c` 的真实网格表与 `machine_constraints_voltage` 源码逻辑：

### B.1 RPMh 电源电压步进：**除 HEAD 已修的 `pm8350c_l9` 外，无新增会导致 probe 崩溃的步进问题**

- 7.3 源码硬件网格（`qcom-rpmh-regulator.c`）：`pmic5_pldo`（`:901` 起点 1,504,000 µV，步进 **8000**）、`pmic5_pldo_lv`（`:914` 步进 **8000**）、`pmic5_nldo`（`:967` 起点 320,000 µV，步进 **8000**）、`pmic5_hfsmps510`（`:1006` 步进 **8000**）、`pmic5_hfsmps515`（`:1067` 步进 **16000**）、`pmic5_ftsmps510/520`（`:1018/:1030` 步进 **4000**）、`pmic5_bob`（`:1091` 步进 **32000**）。
- 注册夹紧逻辑（`drivers/regulator/core.c:1219-1307`）：`machine_constraints_voltage` 会把非网格的 `[min,max]` **自动夹紧到区间内最近的合法网格电压点**；**只有整个区间里一个网格点都没有**（夹紧后 `max_uV < min_uV`）才返回 `-EINVAL` 打挂整颗 PMIC rpmh probe。因此固定电压 `min == max` 不在网格上才高危（正好踩中当初 `pm8350c_l9 = 3300000` 的坑）。
- 我们 DT 中 **6 处 `min == max` 固定电压**经脚本逐一对硬件网格取模验证**全部精确落在网格上**：
  - `pm8350_s10 = 1800000`（selector 185）、`pm8350_l1 = 912000`（selector 74）、`pm8350c_l1 = 1800000`（37）、`pm8350c_l12 = 1800000`（37）、`pm8350c_l13 = 3304000`（225）、`pmr735a_l7 = 2800000`（162）。`pm8350c_l9` 已是合法的 `3296000..3304000`（不重报）。
- **7 处非固定区间端点虽不在网格上，但区间内均含 14~210 个合法网格点**（如 `pm8350_s11` `[382000,1170000]` 夹紧为 `[384000,1168000]`、`pm8350c_l4` 含 210 个网格点等），会被 core 自动夹紧，**不会触发 probe 失败**（排除误报）。GPIO 固定稳压器 `regulator-fixed` 不受 PMIC 步进限制，且电压与 stock 一致。

### B.2 TZ / 固件独占 QUP SE 冲突：**无误开，与 stock 一致**

按**物理地址**对照（注意 mainline `i2cX`/`spiX` 标签按 SE 编号而 stock `aliases` 映射顺序不同，不能按标签名比）：

| 我们 DT 标签 | 物理地址节点 | 本机 DT 状态 | stock 同地址节点状态 | 挂载设备 / 结论 |
|---|---|---|---|---|
| `&i2c1` | `i2c@984000` | `okay` | `"ok"` | `ktz8866@11`，与 stock HLOS 一致 |
| `&i2c5` | `i2c@994000` | `okay` | `"ok"` | `fsa4480@42`、`eusb2_repeater@4f`，一致 |
| `&i2c13` | `i2c@a94000` | `okay` | `"ok"` | `nanosic@4c`；同址 `spi@a94000` 双方均 disabled |
| `&i2c15` | `i2c@880000` | `okay` | `"ok"` | CS35L41 功放，一致 |
| `&i2c17` | `i2c@888000` | `okay` | `"ok"` | CS35L41 功放，一致 |
| `&spi4` | `spi@990000` | `okay` | `"ok"` | novatek 触控；同址 `i2c@990000` 双方均 disabled |
| `&uart7` | `serial@99c000` | `okay` | `"ok"` | geni console，一致 |
| `&uart20` | `serial@894000` | `okay` | `"ok"` | geni hs uart，一致 |

- QTEE `fpcliu` TA 独占的 SE10（`spi@a88000`）已在 `sm8475-xiaomi-liuqin.dts:2119-2122` 显式 `status = "disabled"`（已修项不重报）。三个 `qupv3` wrapper 均与 stock 一致启用，其下未使用 SE 子节点保持 disabled。

### B.3 GPIO 冲突与保留区其余项

- TLMM GPIO 80/81/82/204 在 `cnss-qca6490` 与 `bt_qca6490` 间的共享与 stock 相同；相机 sensor/eeprom 共享 GPIO 与 stock 数组值一致。
- `splash_region@b8000000`（43 MiB）stock 与本机都有相同范围保留（不属无消费者浪费，未计入回收体积）；`qseecom-region`/`adsp-heap` 等均有活跃消费者或 stock 对应保留。

## 附录 C：待复核项（依赖固件 ABI、用户态顺序或特定配置，未计入上面 78 条确认数）

以下各条代码事实清楚，但最终是否构成 bug 依赖外部不可静态确定的契约，单独列出供实机/反编译进一步验证，**不要未经确认直接套补丁**：

1. **`qcom_scm_delete_shm_bridge` 丢弃 `res.result[0]`（`drivers/firmware/qcom/qcom_scm.c:3335-3349`）**
   - 事实：同组 `enable`/`create` 都写 `return ret ? : res.result[0];`，唯独 `delete` 写 `return qcom_scm_call(__scm->dev, &desc, NULL);`（只返回 `a0` 映射结果、丢弃 `a1`）。调用方 `qtee_shmbridge_deregister`（`qtee_shmbridge.c:268`）靠非零返回值阻止从列表移除条目。
   - 待确认点：QTEE 的 `SHM_BRIDGE_DELETE` 命令是把错误码放在 `a1`（若如此则 TZ 删除失败会被误判成功、bridge 条目被错误移除）还是放在 `a0`（若如此则现状正常）。可用 IDA 对照原厂 qcom_scm 相关逻辑或 TZ 接口头确认 ABI 后再决定是否改为 `return ret ? : res.result[0];`。
2. **`msm_audio_ion` 的 `IOCTL_UNMAP_PHYS_ADDR` 不检查未回收的 `hyp_assign`（`msm_audio_ion.c:786-798` → `msm_audio_delete_fd_entry` :447-448）**
   - 事实：若用户态在没先调 `IOCTL_UNMAP_HYP_ASSIGN` 的情况下直接 `UNMAP_PHYS_ADDR`，记录会被 `list_del + kfree`，物理页仍归属 LPASS/ADSP VM。
   - 待确认点：真机 `audpkt_ion_dlkm`（`/dev/msm_audio_ion` 权限 `0666 root:audio`，DSU 实测）的实际用户态守护进程释放缓冲时是否总是严格先 unassign。若严格先 unassign 则只有异常/恶意用户态顺序可触发；而“unassign SCM 失败仍清标志”部分已作为 P3 确认项列入正文。
3. **`arm-smmu-vendor-api.c` 的 `qcom_iommu_get_asid_nr` 缺未初始化检查且与未加载模块同名导出**
   - 事实：内置 `arm-smmu-vendor-api.c:10` 直接返回 `smmu_domain->cfg.asid`（同文件 :24 的兄弟函数有 `!smmu_domain->smmu` 检查），并与 `drivers/iommu/qcom-iommu-util.c:350` 的 `EXPORT_SYMBOL(qcom_iommu_get_asid_nr)` 重名。真机 DSU lsmod **未加载** `qcom_iommu_util.ko`（内置符号优先解析），KGSL 正常路径 domain 已初始化。
   - 建议（P3 防御）：给 `get_asid_nr` 补与兄弟函数一致的参数检查，并给 KGSL shim 改名或用宏隔离避免未来有人加载 `qcom_iommu_util.ko` 时类型混淆。
4. **secure 页表 allocator 在原子上下文的拒分配/拒释放（`arm-smmu-qcom.c:468-472,507-508`）**
   - 事实：`qcom_secure_alloc_pages` 在 `in_atomic() || irqs_disabled()` 返回 NULL；`qcom_secure_free_pages` 在同条件下 `WARN_ON_ONCE` 后直接 return 不释放页。
   - 已核实缓解：mainline `iommu_map`/`iommu_unmap` 与 io-pgtable 在调用这些回调时不持 spinlock，本机使用 secure 页表的客户端（vidc/cvp secure cb 等）正常 map/unmap 都在进程上下文。仅需后续排查是否有 fastrpc/自定义路径在 spinlock 内做 secure map/unmap。
5. **仅在本机未配置的面板特性上触发的 2 处 DSI 问题（后续若启用需先修）**
   - `dsi_display.c:9012` POMS `poms_te_work` 首次 disable 时 `cancel_delayed_work_sync` 早于 `INIT_DELAYED_WORK`（:9033）——liuqin 面板 DT 无 `qcom,poms-align-panel-vsync` 属性，当前不触发。
   - `dsi_display.c:479/890` TE ESD `devm_request_irq` 配对裸 `free_irq` 且失败返回 void 仍 `enable_irq`——liuqin 面板 DT 未配 `qcom,panel-te-gpio` 且为 video mode 面板，当前入口即跳过。

## 附录 D：6 大 Gap 扫描与排除误报汇总表

### D.1 按 7 个并行子审计组的候选产出与主审终审对照表（真实数量，脚本统计自原始底稿）

| 组别 | 负责范围（已确认编译 `.c` 文件数） | 子代理原始确认候选数 | 进入主审最终确认清单数 | 主审处理说明 |
|---|---:|---:|---:|---|
| G1 | 显示 techpack/display + panel_event_notifier（117 个） | 14 | 9 | 剔除 DP disabled 死路径 4 条、纯 OF 风格泄漏 1 条；其余保留并调整严重度 |
| G2 | 相机 techpack/camera + synx（147 个） | 15 | 14 | 采纳 14 条（仅 `G2-15` 需非默认调试开关未单列，见附录 A 说明；含 Gap6 的 SMMU 硬中断 P1 主力项） |
| G3 | video + eva + KGSL（113 个） | 13 | 11 | 剔除不可达 a615 `gx_cpr` 与本机无 DT 属性的 bimc clk 2 条；部分 rmmod 项降为 P2 |
| G4 | 音频 + 触控 + 指纹（101 个） | 15 | 14 | 14 条原始候选被采纳（仅 `G4-06` 未单列、建议并入 G4-05 治理）；另有 1 条待复核转正补充未计入左侧 14 |
| G5 | WLAN qcacld + cnss* + pci-msm + btpower（377 个） | 10 | 10 | 10 条全部保留（部分在 P2/P3 间按 WARN/失败路径后果校准） |
| G6 | 平台/TZ/电源/dma-heap + DT 专项（26 个） | 12 | 11 | 原 G6-12 DT 修正剔除 `trust_ui_vm` 后保留为 1 条；`smcinvoke` 2 条栈/索引问题均保留并给出协同修复 |
| G7 | arm-smmu + gpi + spi-geni + dwc3-qcom（8 个） | 11 | 8 | 保留 gpi 3 条、spi-geni 1 条、arm-smmu 1 条；G7-10+G7-11 合并为 1 条（算覆盖 2 个原始候选）；其余多重叠加/上游容错项移入备查 |
| **合计** | **889 个已编译 `.c` 文件（去重后）+ 运行时合并 DTB** | **90** | **77（覆盖在 76 个最终条目里）** | 其中 `G7-10`+`G7-11` 合并为 1 条；再加独立补充/转正 2 条（`M-D`、`MSM_AUDIO_ION_UNASSIGN`）= **78 条最终确认** |
### D.2 按 6 大 Gap 分类的最终确认分布与扫描覆盖汇总表

> 说明：7 个子会话在各自目录内对 spinlock/IRQ/work 等还做了调用链扩展扫描（例如跨函数 spinlock→callee 的传递闭包分析、IRQ handler 注册点解析），单组扩展检索点数口径不一（原稿总和约 1400+ 检索点），因此下表“主线程统一机械扫描基数”一列采用**主线程在同一 889 文件全集上跑同一确定性正则得到的可复现精确命中数**（行首非 `*`/`//` 注释行），确保任意读者按同样规则重跑数字一致；最右列同时列出经复核后**确认上报数**与**主线程/子代理共同排除的典型误报类别**。

| Gap 类别 | 主线程统一机械扫描基数（889 文件） | 子代理补充专项覆盖 | 确认上报数（P1/P2/P3） | 主要排除误报类型与已验证无问题项 |
|---|---|---|---|---|
| Gap 1 负 errno 当布尔 | `regulator_is_enabled` 17 处；`gpio_get_value/gpiod_get_value` 39 处 | 各组另查 `__clk_is_enabled`（7.3 返回 bool 非负）、`pm_runtime_active` 等 | **0（0/0/0）** | HEAD 已修的 fpc1020/sde_io_util 不计；`btpower` 已 `>0`；KGSL cx/gx 为 genpd GDSC 桥非负；cvp/venus 在 enable 后检查方向安全（附录 A.1） |
| Gap 2 ERR_PTR/NULL 混判 | ERR_PTR 类 getter/分配器模式调用约 185 处（含各 optional 变体）；非 optional getter 漏 IS_ERR 主线程正则 0 处（数组下标表达式由组内 AST/括号匹配补抓出 4 处） | `class_create`、`device_create`、`alloc_workqueue`、`kthread_run` 的返回约定逐一核对 | **11（0/5/6）** | `dma_buf_map_attachment` 9 处全部已判 IS_ERR；workqueue 4 处 `IS_ERR_OR_NULL` 正确；`cx_gdsc` 非 ERR_PTR 等（附录 A.2） |
| Gap 3 work/timer/退出漏取消 | work/timer 投递类调用约 202 处 vs `INIT_*` 初始化点 158 处（跨文件 init 大量存在） | 各组对 INIT 被注释/条件编译屏蔽、remove/probe 回滚漏 cancel/destroy、IRQ 先释放顺序做逐一核对 | **24（0/17/7）** | 跨文件 `timer_setup`/`kthread_init_work` 40 余处误报全部排除；`msm_vidc_driver:5712` 取消后立即重排同一 work 排除 |
| Gap 4 引用计数/回滚/映射生命周期 | `pm_runtime_get_sync` 30 处全部人工逐行复核；`regulator_enable/disable`、`clk_prepare_enable` 等约 185 处；`hyp_assign`/`qcom_scm_assign_mem` 19 处 | 额外核对 7.3 `iommu_map_sg` `ssize_t` 返回类型、TZ 回调 `counts` 数组边界、`fd_install` 发布语义、`of_node_put` 所有权 | **39（2/24/13）** | `hif/cnss` 封装内部已 put；`iris2` 已 `put_noidle`；`msm_smem` 常规路径（非 -EOPNOTSUPP 兜底）不走危险 hyp_assign；`swrm` 2308 误报已剔除 |
| Gap 5 动态 GPIO base 551 | `of_get_named_gpio` 28 处；`BIT(gpio)` / `1<<gpio` 0 命中 | DT enabled 节点 `*gpios*` 与 stock 对比（GPIO 80/81/82/204 与相机共享脚均一致） | **0（0/0/0）** | `dp_power.c` 唯一回滚瑕疵因 DP disabled 不可达排除（附录 A.2）；camera sensor/eeprom 共享 GPIO 为原设计 |
| Gap 6 DMA 长度/原子睡眠/DT 与电压冲突 | `dma_(un)map_sg` 直接调用 13 处（其余走 `dma_map_sgtable`/`dma_buf_map_attachment` 封装）；spin_lock 同函数区间初步正则 3 候选；DT 全量解析 | 子组传递闭包 spinlock→睡眠函数、IRQ handler（含 threaded vs tasklet）调用树、合并 DTB 与 stock 全节点对账 | **4（1/3/0）** | `msm_smmu.c:317` `nents` 与 map 对称排除；`qseecom` 其余 spinlock 区间无睡眠；DT 6 处固定电压全在网格、7 处非网格区间自动夹紧合法、QUP SE 无误开 TZ 独占 |

---

## 合入后验证提醒（遵循 `AGENTS.md`）

1. 本报告**没有改任何代码**。下一步若开始修，请按“一次一个子系统 / 一次一个变量”挑选上面 MLG 条目，将 diff 应用到 `src/ack-7.3` 前先再次核对行上下文（本基线 `54e88c9262` 上已逐条验证可 apply）。
2. 涉及多文件/多调用点配套改的项（尤其 **`G2-8` 的 `cam_iommu_map_sg`** 要同步改 `cam_compat.h`、`.c` 两个分支和 3 个调用点变量类型，以及 **`G2-13` SMMU fault** 要把 `mutex_init`/`spinlock` 类型一起改）不要只抄单个 hunk。
3. 修改纯 C 不动 `.config` 时走 `./tools/build-ack73.sh` 对应模块构建流程；一旦涉及 `.config` 变化**严禁任何 `SKIP_*=1`**，并检查黄金 `.config` 红线（如 `CONFIG_PHY_SNPS_EUSB2` 命名变化等）。
4. 刷写/写 UFS 禁止；调试一律在用户人在场且明确同意后 `fastboot boot` 一次性测试（`fastboot boot` 后 30~60 秒无 USB 枚举立即停止重试并汇报）。DT 释放 `reserved-memory` 那一项合入后，优先验证开机 `MemTotal` 增量（预期 +386 MiB 左右）及相机/显示/TrustUI（指纹、人脸/支付相关 TA 若有）正常。

