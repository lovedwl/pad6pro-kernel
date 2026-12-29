# Pad 6 Pro 侧边指纹点亮与 DSU 启动备忘（2026-12-28 — 已全通收口 ✅）

> **✅ 收口结论（2026-12-28 22:55，`src/ack-7.3` @ `54e88c9262` + `dsu-v15`）**：
> 1. **21 秒重启根因（已 100% 定位并修复）**：`pm8350c_l9`（`&pmic5_pldo` 严格 8 mV 步进）被写成固定 `3300000 µV`（合法步进为 `3296000` / `3304000 µV`），导致 `devm_regulator_register()` 返 `-EINVAL` 打崩整颗 `pm8350c-rpmh-regulators`；且首次崩机后 `gsi_tool` 将 DSU 置为 `disabled`，后续测试一直在拿 Android 17 ramdisk 引导 HyperOS 3。
> 2. **额外修复的 3 个真机坑**：(a) `&spi10` 恢复 `status = "disabled"`（归 QTEE `fpcliu` TA 独占）；(b) `fpc1020_tee.c:644` 修复 mainline `qcom-rpmh-regulator` 未使能前 `regulator_is_enabled()` 返 `-ENOTRECOVERABLE (-131)` 被当 `true` 跳过供电的致命 Gap（同步修掉 `sde_io_util.c` / `sde_rotator_io_util.c` / `btpower.c` 三处同款坑）；(c) 删除 `fpc1020_tee.c:970` 悬空 `schedule_work(&fpc1020->work)`（消除息屏解锁 `__queue_work` `WARNING`）。
> 3. **实机验证全绿**：`fpc1552.ko` + `xiaomifp.ko` 已纳入 `/vendor_dlkm/lib/modules`（共 58 `.ko`），`boot-los24-native.img`（`7.3.6-g54e88c9262db`，0.000s 纯 Enforcing 零 `hsh`）冷启动直通 `fpcliu` TA（`HWID 0x2012` Truly 模组、自检 `status:0, dead pixels:0`），录入 + 4/4 解锁全通、0 `WARN`、0 指纹 `avc: denied`。安全一键 DSU 安装已固化至 `tools/install-los24-dsu.sh`（固定 `KEY_ENABLE_WHEN_COMPLETED=false` + `gsi_tool enable -s` 一次性启动）。
>
> ---
> *以下为 DeepSeek 原始排障交接记录（保留备查）：*
>
> 关联状态：`STATUS.md` 主线 `7.3.6-g429963df8129`；本文记录侧边指纹排障根因、DSU 启动机制（来自 Cursor `gemini-4-neon` 会话 `fe715a42-99c3-41d8-98a8-98cbb6cf1a27` 原始命令复盘）与“用户外出、禁止大数据传输”期间的轻量调试约束。

## 0. 当前阶段硬约束（用户明确要求）
- 用户人在外面，**禁止传输/重灌 3.8 GB 整包 DSU zip**（不走 `VerificationActivity` 全包重装流程）。
- 不动 `.config`、不刷任何分区（含 `boot` / UFS 写分区），只做一次性 `fastboot boot` 或纯内存操作。
- 通过 vivo 与平板之间的 C-to-C 线操作平板（vivo 已配好 USB host 自动模块 `/data/adb/modules/usb_host_auto` + Termux `pad-adb` / `usb-auto-on` / `usb-auto-off`）。

## 1. “vivo 当电脑”直连平板调试通道（已真机验证）
- vivo 通过 `echo host > /sys/class/typec/port0/data_role` 成为 USB host，同时 `power_role=sink`（平板继续给 vivo 充电）。
- vivo 上 root `adb`（`/data/data/com.termux/files/usr/bin/adb`，需 `LD_LIBRARY_PATH` 指向 Termux lib）已连接平板 `<DEVICE_SERIAL>`（可用 `pad-adb` 自动带 `-s <DEVICE_SERIAL>`）。
- **vivo Termux 自带 `fastboot`（`usr/bin/fastboot` 37.0.1）**：平板进 `fastboot` 后，vivo 作为 USB host 可直接在 vivo 上用 root `fastboot -s <DEVICE_SERIAL> boot <img>` 给平板喂一次性启动镜像，**全程无需把 USB 线从平板换到 PC**。
- 文件传输：PC → vivo 走 `remote put`（或局域网 HTTP `curl`），只需传约 **24 MB** 的 `boot.img`（或几十 KB 的 `.ko`），不要传 3.8 GB 整包。

## 2. DSU + ACK 7.3 启动机制与坑（Gemini 会话复盘 + 实测核对）
- 产物区分（勿混用）：
  - `tmpdev/ack7.3/boot-los24-dsu.img`：带 `hsh`/`busybox` 的调试救援 ramdisk（`tools/repack-los24-dsu-boot.sh` 生成）。
  - `tmpdev/ack7.3/boot-los24-native.img`：**0.000s 纯 Enforcing、零 `hsh`** 的 1.5 MB 纯原生 ramdisk（`los24-native-ramdisk.cpio.gz`：Android 17 `init.stock` 改名 `/init` + `first_stage_ramdisk/fstab.*`），DTB 为去掉 `selinux_force_permissive`/`selinux_permissive_kernel` 参数的 `boot-ack73-native.sym.dtb`。
- 当前平板 DSU 元数据实测：`install_status=disabled`、`active=dsu`、`one_shot_boot=1`、`ro.gsid.image_running=1`。
  - **普通重启会自动掉回 HyperOS 3（5.10 内核）**——天然安全兜底，DSU 镜像不会丢。
- 不重装 DSU zip 时（DSU 已装好）拉起 LineageOS 的正确姿势：
  1. 在当前系统里执行 `gsi_tool enable -s`（写入一次性启用标志，避免持久锁死）；
  2. `reboot bootloader`；
  3. `fastboot boot tmpdev/ack7.3/boot-los24-native.img`（boot.img 头 cmdline 留空，参数全在 DT `/chosen/bootargs`）。
- Gemini 踩坑记录：`VerificationActivity` 只认 `KEY_ENABLE_WHEN_COMPLETED`，乱传 `--ez KEY_ONE_SHOT true` 会被设为持久启用（sticky），导致正常重启拿原厂 5.10 内核挂 7.3 模块黑屏。若真到了需重灌 DSU zip 那一步（**需用户人在设备旁且明确批准**），安装必须传 `--ez KEY_ENABLE_WHEN_COMPLETED false` 且在 HyperOS 3 已解锁状态下安装。

## 3. 指纹“我同意”按钮无法点击的根因链（已全部实锤）
1. **UI 层**：`uiautomator` dump 显示 `FingerprintEnrollIntroductionInternal` 的 `我同意` 按钮 `enabled=false clickable=true`（被代码禁用，非触摸或遮挡）。
2. **HAL 层**：`/vendor/bin/hw/android.hardware.biometrics.fingerprint-service.xiaomi` 在 `createSession` → `Session::Session` 内 **SIGSEGV 读地址 `0xc0`** 崩溃（`tombstone` 连续多份，属性 `sys.init.updatable_crashing_process_name=vendor.fingerprint-default`）。
   - IDA 反编译 `fp-hal-xiaomi`：崩点在 `Session` 构造函数末尾 `(*(_QWORD *)(mDevice + 192))(...)` 调用 `mDevice` 方法表偏移 `0xc0`，而 **`mDevice`（`Fingerprint+144`）为 NULL**（`createSession` 未判空）。
   - `mDevice` 为 NULL 的原因：`Fingerprint` 构造函数遍历 `hw_get_module_by_class("fingerprint", id)` 尝试打开 `fpc`（`/vendor/lib64/hw/fingerprint.fpc.default.so`），`methods->open()` 失败后将 `mDevice` 置 0 并设置 `persist.vendor.sys.fp.vendor=none`（平板实测该属性正是 `none`），但 `main` 仍注册服务，后续 `createSession` 即崩。
   - `fpc_hal_open`（IDA 反编译 `fingerprint.fpc.default.so`）首个失败点：`fpc_hw_resource_init()` 在 `/sys/bus/platform/devices/*/modalias` 中搜索 **`fingerprint_fpc`** 失败。找到后它会依次写三个 sysfs：
     - `power_cfg` ← `"3V3"`（驱动把 `power_cfg` 置 1，走 `fp_vdd_vreg` 电源分支）
     - `request_vreg` ← `"enable"`（请求 `fpc,gpio_irq` 并申请 IRQ）
     - `device_prepare` ← `"enable"`（使能 `fp_vdd_vreg`、pinctrl reset 复位、IRQ setup）
     - 此外 HAL 还会打开 `/sys/bus/platform/devices/soc:xiaomi_fingerprint/`（失败仅打日志不致命，但建上节点更干净）。
3. **驱动 / DT 层（根源）**：
   - Pad 6 Pro 有电源键侧边 FPC 指纹（`persist.vendor.fingerprint.type=side`），原厂模块为 `fpc1552.ko`（platform driver，`compatible="fpc,fpc1020"`，源码 `drivers/input/fingerprint/fpc_ta/fpc1020_tee.c`）和 `xiaomifp.ko`（`compatible="xiaomi-fingerprint"`）。`STOCK-310-KO-MATRIX.md` 旧条目误标“Pad 6 Pro 无指纹”导致未纳入 56 模块清单。
   - 本树 `.config` 已将二者编为 `=m`，`out/ack-7.3/.../fpc1552.ko` 与 `xiaomifp.ko` 已编出且 vermagic 正好为 `7.3.6-g429963df8129`、`depends` 为空、`panel_event_notifier_*`/`of_drm_find_panel` 由 vmlinux 导出。
   - **现有 DTS 两处错**：
     a) `fingerprint@0` 被挂在 `&spi10` 下当 SPI 子节点，永远匹配不上 `platform_driver`（且 `&spi10` 当前未枚举出 spi 子设备）；
     b) ABL overlay 带来的 `fingerprint_fpc` 被 `--sink-phandle` 收进 `/liuqin-abl-overlay-sink/fingerprint_fpc`，其 `fp_vdd_vreg-supply`、GPIO、pinctrl 的 phandle 均被改写成 `0x1fd` 指向 sink 容器本身，全部不可用。

## 4. 对齐后的正确 DT / SELinux 参数（静态核对完成）
- **节点位置与命名**：必须挂在 `&soc` 下、节点名为 `fingerprint_fpc` 和 `xiaomi_fingerprint`：
  - 内核 sysfs 路径为 `/devices/platform/soc/soc:fingerprint_fpc`，对应 `/sys/bus/platform/devices/soc:fingerprint_fpc`；
  - 与 SELinux 现有 `genfscon` 完全吻合：`/devices/platform/soc/soc:fingerprint_fpc`（含 `wakeup_enable`）标签为 `vendor_sysfs_fingerprint`，`hal_fingerprint_default` 已有其 `rw_file_perms` 及通用 `sysfs:file write`；
  - `/soc/xiaomi_fingerprint` 生成 `soc:xiaomi_fingerprint`，对应 HAL 硬编码的 `/sys/bus/platform/devices/soc:xiaomi_fingerprint/`。
- **电源 `fp_vdd_vreg-supply`**：必须为 `&pm8350c_l9`（PM8350C LDO9），且 stock 供电为 **3.3 V（3,300,000 µV，`0x325aa0`）**（我们 DTS 里之前写成了 2.96–3.008 V，本 LDO 无其他外设引用，应改回 stock 3.3 V）。
- **pinctrl（mainline 扁平格式）**：`pinctrl-names = "fpc1020_reset_reset", "fpc1020_reset_active", "fpc1020_irq_active"`，三个 pinctrl 状态挂为 `&tlmm` 子节点：
  - `reset_reset`：`gpio41`，`function="gpio"`，`drive-strength=<2>`，`bias-disable`，`output-low`
  - `reset_active`：`gpio41`，`function="gpio"`，`drive-strength=<2>`，`bias-disable`，`output-high`
  - `irq_active`：`gpio40`，`function="gpio"`，`drive-strength=<2>`，`bias-pull-down`，`input-enable`
  - `fpc,gpio_irq = <&tlmm 40 0>`、`fpc,gpio_rst = <&tlmm 41 0>`，不加 `fpc,enable-on-boot`（由 HAL 写 `device_prepare` 控制上电，避免开机自动强拉）。
- **模块自动加载（纯 Enforcing 零策略豁免）**：Android 17 `system/core/init/first_stage_init.cpp` 中 `LoadKernelModules`（第 456 行）先于 `selinux_setup`（第 572 行）执行，会读取 ramdisk `/lib/modules/modules.load` 通过 `finit_module` 加载 `.ko`。因此把 `fpc1552.ko`、`xiaomifp.ko` + `modules.load`/`modules.dep` 放进测试用 `boot.img` 的 ramdisk `/lib/modules/`，即可在策略加载前加载驱动并立即 probe DT 平台节点。
- **后续可能还需要的 sepolicy 规则（先不動分区，测了看缺口）**：`system_app`（设置 App）直接向 `hal_fingerprint_default` 发 binder 的权限缺失（现有策略允许 `system_server` 和 `su` 调用，`platform_app` 也有，唯独 `system_app` 只有反向回调）。若 HAL 不崩后点击“我同意”仍被该 AVC 拦截，再补 `(allow system_app hal_fingerprint_server (binder (call transfer)))`（最终固化仅需重打 912 KB 的 `odm.img` 或走正式 DSU 包，待用户回来再做大包操作）。

---

## 5. 外援交接现场（2026-12-28 14:08 暂停点，用户主动叫停）
用户外出且不希望继续经历重启掉回小米内核的过程，决定找外援接手。当前**平板已自行稳定回到 HyperOS 3**（`kernel 5.10.236`，SELinux Enforcing，USB 通过 vivo `<DEVICE_SERIAL> device` 已连接且 `adb` 可用）；远端 vivo 上所有测试脚本、残留 `fastboot`/`adb` 测试进程均已清理，无后台任务在碰平板。

### 5.1 代码/产物当前状态（精确）
- **`src/ack-7.3`（分支 `liuqin-7.3-rebase`）**：
  - HEAD 仍为 `429963df81`，工作区**只有 1 个未提交文件改动**：`arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts`（外援可用 `git diff arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts` 查看或回退）：
    - `&soc` 下新增 `fingerprint_fpc`（`compatible="fpc,fpc1020"`，`fpc,gpio_irq=<&tlmm 40 0>`，`fpc,gpio_rst=<&tlmm 41 0>`，`fp_vdd_vreg-supply=<&pm8350c_l9>`，`pinctrl-names` 为三个驱动要求的 name）和 `xiaomi_fingerprint`（`compatible="xiaomi-fingerprint"`）；
    - 删除了原先错挂在 `&spi10` 下的 `fingerprint@0` SPI 子节点；
    - `&tlmm` 下把旧 `fingerprint_irq`/`fingerprint_rst` 换成 `fp_reset_reset`/`fp_reset_active`/`fp_irq_active`（mainline 扁平 pinctrl 格式）；
    - `pm8350c_l9`（LDO9，全机只有指纹引用）电压上下限从 `2960000~3008000` 改回 stock `3300000`（3.3 V）。
- **`.config` 与构建目录状态（重要提醒！）**：
  - `out/ack-7.3/.config` 已恢复与 `notes/routeA-ack7.3.config` **字节一致**（sha256 `5f3358e93e011de6973955dd3c627a4b618316a9029894ae8ada33b17fe99c11`）。
  - `out/ack-7.3/arch/arm64/boot/Image` **未被重编**（仍是 08:07:31 的原镜像，对应运行内核 `7.3.6-g429963df8129`）。
  - **坑**：期间一次手动 `make` 没带 `ARCH=arm64` 跑了 x86 `syncconfig`，污染了 `out/ack-7.3/.config` 和 `include/config/auto.conf`，后续一次失败 make 删除了 `include/generated/autoconf.h` 与 `include/generated/rustc_cfg`。**虽然 `.config` 已恢复，但 `out/ack-7.3/include/generated/` 下的自动头文件/auto.conf 不完整**——若外援要增量编译或编新 `.ko`，请先走 `./tools/build-ack73.sh`（或正确 `ARCH=arm64` 全量恢复 auto.conf）再编模块，不要直接手敲裸 `make dtb`/模块 target！
- **已编好的两个指纹 `.ko`（在原 `Image` 同批编出，vermagic=`7.3.6-g429963df8129`，MODVERSIONS 全部 CRC 核对 0 失配，`CONFIG_MODULE_SIG` 未开）**：
  - `out/ack-7.3/drivers/input/fingerprint/fpc_ta/fpc1552.ko`（`depends` 空，`panel_event_notifier_*` 与 `of_drm_find_panel` 由 vmlinux 导出）
  - `out/ack-7.3/drivers/input/fingerprint/xiaomi_fp/xiaomifp.ko`
- **测试镜像**（均使用原 `Image` + 新指纹 DTB，0 `.config` 变化、boot.img cmdline 留空、纯 Enforcing 参数）：
  - `tmpdev/ack7.3/fp-test/boot-los24-native-fp.img`（fp1）：在原生 ramdisk 的 `/lib/modules/` 加入了 `fpc1552.ko`、`xiaomifp.ko`、`modules.load`（两行 `.ko` 名）和手写的 `modules.dep`（`fpc1552.ko:` / `xiaomifp.ko:`）。通过 vivo `fastboot boot` 测试**自动重启掉回 HyperOS 3**。
  - `tmpdev/ack7.3/fp-test/boot-los24-native-fp2.img`（fp2）：DTB 的 `/chosen/bootargs` 额外加了 `androidboot.first_stage_console=2`（Android `FirstStageConsoleParam::IGNORE_FAILURE`），ramdisk 同 fp1。测试**仍自动重启掉回 HyperOS 3**。
  - Gemini 原始验证过的 `tmpdev/ack7.3/boot-los24-native.img` **未被覆盖**（08:09 原文件），可用它确认基线仍可正常启动 DSU。

### 5.2 已知失败现象与尚未确认的原因（不要当结论，需日志实锤）
- **现象**：fp1、fp2 从 vivo `fastboot boot` 下发本身都成功（Sending/Booting OKAY 共 <1s），但平板未进入 adbd（或短暂起来又断），约 **21 秒**后触发 vivo USB 控制器重建并重启，随后 ABL 回退启动默认槽位 HyperOS 3（5.10 内核）；用户两次手动长按电源键进 fastboot（冷复位把 RAM pstore 清掉了）。
- **分析（未实锤）**：21 秒与“内核约 t≈11s 发生 panic + bootargs `panic=10` 等 10 秒后复位”的时间吻合。`first_stage_console=2` 只能豁免 first-stage `init` 的 `LoadKernelModules` `LOG(FATAL)`（`first_stage_init.cpp` 第 456 行），**无法豁免模块代码/驱动 probe/延迟 work 触发的内核 Oops/panic**，也无法排除 DSU 挂载或 bootargs 参数本身问题。
- **没拿到崩溃栈的原因**：
  - 我们 DT 里 `ramoops` 被配置为不记录 crash record（`sm8475-xiaomi-liuqin.dts` 第 324 行注释说明 `record-size=0` 导致 `/sys/fs/pstore` 无 `dmesg-ramoops` 文件）；
  - 失败后用户 10 秒长按强启又清了 RAM，所以 `/sys/fs/pstore` 为空。
- **下次抓栈建议（别再盲试）**：
  1. 先做 **DT-only 单变量对照**：同一新 DTB + **完全原版未改动的 `los24-native-ramdisk.cpio.gz`**（**不放 `/lib/modules`**）打包测试——若也重启，说明是 DT/打包流水线问题；若正常进 DSU，则 100% 锁定是 `/lib/modules` 加载模块或驱动 probe 触发。
  2. 抓栈手段二选一：
     - 测试 bootargs 把 `panic=10` 改成 **`panic=0`**：内核一旦 panic **停在 panic 屏幕不重启**，请现场人员拍一张带栈帧的屏幕照片即可；
     - 或保持 `panic=10`（让它自己回 HyperOS 3，不手动长按），但从 adbd 一上线（不等 `boot_completed`）就在宿主机侧运行 `timeout 8 adb exec-out dmesg` 每 1 秒刷一次快照保存到宿主机文件（`dmesg` 命令跑完即退出，**绝不要用 `cat /dev/kmsg` 长流式后台管道**，会在远端卡住脚本）。**绝不要手动 10 秒长按**，否则 warm reset 与现场都被破坏。

### 5.3 关于“纯 Enforcing 下直接 insmod 测试”为什么不可行（已用策略文件实锤）
- 从平板拉取 `/sys/fs/selinux/policy` 并用 LineageOS 同源 `libsepol.a` 转出 CIL 核查（工具脚本与文件仍在 PC `/tmp/pad-sepolicy.bin`、`/tmp/pad-policy.cil`、`/tmp/pdb2cil.c`）：
  - `module_load`（`system` 类）全策略只放行 5 个组合：`modprobe`/`kcmdlinemodprobe`→`system_dlkm_file`，`ueventd`/`vendor_init`/`vendor_modprobe`→`vendor_file`；**`su` 域只有 `dontaudit` 拒绝（静默 EPERM）**，且无 `dyntransition` 到这些域（只能 transition 到 `dumpstate`/`incident`/`odrefresh`/`perfetto`/`su_virtualizationmanager`）。
  - `security:load_policy` **没有任何 `allow` 规则**（只有 `dontaudit`），Android 设计上禁止运行时重载策略（我们已验证用同源 `secilc -m -M true -G -N -c 30` 能把改后的 CIL 编成合法二进制策略，但策略文件在只读 erofs `/odm` 上，只能最终随 `odm.img` 固化，不能免重启替换）。
  - 因此前期验证驱动/DT 只有两条轻量路径：boot ramdisk `/lib/modules`（first-stage init 在 `selinux_setup` 之前加载）或先做 DT-only 测试排查。

### 5.4 vivo ↔ Pad 桥接操作速查（外援可直接用）
- 本机宿主机通过 `remote` 工具连设备 `V2314A`（device_id 前缀 `d004855460d21b67`），`tool="bash"` 执行 `su 0 ...` 免密拿 `u:r:ksu:s0`。
- vivo 端 Termux 二进制目录 `/data/data/com.termux/files/usr/bin`（`adb`、`fastboot` 均在其中），root 调用前必须设置：
  `export LD_LIBRARY_PATH=/data/data/com.termux/files/usr/lib HOME=/data/data/com.termux/files/home PREFIX=/data/data/com.termux/files/usr TMPDIR=/data/local/tmp`
- **注意（本次踩过的远端脚本坑）**：
  - `fastboot -s <DEVICE_SERIAL> getvar ...` 在设备不在线时会**无限阻塞**，远端调用务必加 `timeout 4`；`fastboot devices` 不带 `-s` 不阻塞。
  - USB 设备重枚举后 vivo 上的 root `adb server` 可能不认新节点：出现“`ls /sys/bus/usb/devices` 有 `serial=<DEVICE_SERIAL>` 但 `adb devices` 没有”时，在 vivo 上 `pkill -9 -x adb` 后重启 root `adb` 即可。
  - `adb` 列表里的 `emulator-5554` 是 vivo 自身的 5555 adbd，平板操作一律加 `-s <DEVICE_SERIAL>`（或用 `pad-adb`）。
  - 单次 `remote call` 远端命令总时长建议 <90 秒，避免 QUIC 帧超时导致远端脚本继续跑、宿主机却拿不到回执。

### 5.5 剩余 SELinux 缺口备忘（驱动/HAL 通了之后再验）
- 当前策略已允许：`system_server -> hal_fingerprint_server` binder call/transfer、`su -> hal_fingerprint_server` binder、`hal_fingerprint_default` 访问 `vendor_sysfs_fingerprint`（genfscon `/devices/platform/soc/soc:fingerprint_fpc`）、`sysfs:file write`、`tee_device`（`/dev/qseecom`）、`vendor_fingerprint_data_file`（`/data/vendor/fpc`）及 dmabuf qseecom heap。
- 缺的规则：`system_app`（设置 App 内的 `AsyncTask` 直连 HAL binder）到 `hal_fingerprint_server` 的 `binder call`（实测 `dmesg` 有 `avc: denied { call } scontext=u:r:system_app:s0 tcontext=u:r:hal_fingerprint_default:s0 tclass=binder`）。
- 若 DT/驱动/HAL 跑通、HAL 不再崩但“我同意”仍未点亮或点击报错，需要补 `(allow system_app hal_fingerprint_server (binder (call transfer)))` 并更新 `odm.img`（仅 912 KB）或后续正式 DSU 包（需用户批准且人在设备旁）。

### 5.6 第二轮纯离线 IDA / 静态对照补充结论（2026-12-28 14:16，未碰设备）
1. **原厂 `xiaomifp.ko`（IDA 全函数反编译）与我们的 `xiaomi_fingerprint.c` 逻辑等价**：仅注册 `fingerdown` 0600 sysfs 属性，无 GPIO/IRQ/电源/regulator 操作，**可 100% 排除它导致内核 panic**。后续单变量测试可暂时只加载 `fpc1552.ko` 而不加载 `xiaomifp.ko`（HAL `fpc_hal_open` 末尾打开 `/sys/bus/platform/devices/soc:xiaomi_fingerprint/` 失败只打日志返回 -1 处不致命——IDA `fpc_hal_open` 显示该 open 失败后仅打印错误并继续，真正决定成败的是后面的 `fpc_tee_sensor_broken_test`；但把 `xiaomifp` 节点保留在 DT 里不加载 `.ko` 也不会影响 `fpc1552`）。
2. **原厂 `fpc1552.ko`（IDA）与我们的 `fpc1020_tee.c` 在 `init_module`（仅 `platform_driver_register`）、`probe`、IRQ handler、5 秒延迟 `fpc_register_panel_notifier_work` 上逻辑一致**：
   - 原厂 `probe` 也无 `reset-gpio` 请求（`reset_gpio_res` 只把 `irq_gpio` 置 `-1`），`request_vreg` 写 `"enable"` 才请求 `fpc,gpio_irq`（GPIO40）和 IRQ；复位通过 `select_pin_ctl` 切 `fpc1020_reset_reset`/`active` 完成。
   - `panel_event_notifier_register`：我们 ACK 7.3 源码与原厂 `panel_event_notifier.ko` IDA 对比，两边都有 `tag` 和 `client_handle` 越界检查（7.3 `MAX=9`、原厂 `MAX=10`，指纹 `client=8` 均合法），错误返回 `ERR_PTR` 且不崩。
   - **结论**：驱动 `.ko` 的 `init_module` 和 `probe` 本身静态看无明显空指针崩点。
3. **自打包 DTB 与 Gemini 验证可用的 `boot-ack73-native.sym.dtb` 全量结构对比**：1440 个完全同名同索引公共节点的非数值单元格属性 **0 差异**；节点增删仅为我们预期的 3 个指纹相关删除/替换组和 2 个新增 `/soc` 平台节点，外加 `pm8350c_l9` 电压值改动。说明手动 `cpp`+`dtc` + `fdtoverlay` + `abl-dtb-ids` + `abl-symbols` 流水线打包本身干净，DTB 没有把无关子系统改坏。
4. **时间点与执行顺序确认**：`first_stage_init.cpp` 中 `LoadKernelModules`（456 行）在 first-stage 挂载 DSU 根/vendor 之前执行，此时 `msm_drm.ko`（在 DSU `vendor_dlkm` 里）尚未加载；模块 5 秒延迟 work 触发时正值 `msm_drm`/DSI panel 并发 probe 窗口，是一个值得外部用 `panic=0` 抓栈验证的候选方向（非结论）。
