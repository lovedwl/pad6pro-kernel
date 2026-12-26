# pstore / ramoops 结论与崩溃采集决策（2026-12-25）

## 结论

**在当前“崩溃后自动回 stock Android”的启动链路下，不能把 pstore/ramoops 当作跨重启的可靠 log 通道。**
重复 probe 的报错本身不是需要修的功能性故障；真正限制是 stock 启动会消费/清空 ramoops 记录，且硬挂本身不会触发 `kmsg_dump`。

因此，后续高风险测试的崩溃采集方案改为：

1. **post-boot 阶段崩溃**：继续用 USB + hsh 连续抓 `/proc/kmsg`（主机落盘 + 时间戳）；这是目前唯一验证可用的实时通道。
2. **早期启动/无 USB 阶段挂死**：只能靠 `earlycon=simplefb` 屏幕拍照（需要用户在现场）或串口；无法在无人值守下自动取回。
3. **不要把 pstore 作为上机前置阻断项**；不要再为它改 DTS/adjust 内存布局来冒险。

## 证据链

### 1. 两个 ramoops 实例是预期的

6.12 启动日志：

```text
pstore: Registered ramoops as persistent store backend
ramoops: using 0x400000@0xa7000000, ecc: 0
ramoops: already initialized
ramoops 0.ramoops: probe with driver ramoops failed with error -22
```

- 第一个实例：mainline DTS 里的 `ramoops@a7000000`（带 `record-size`/`console-size`/`pmsg-size`/`no-map`）。
- 第二个实例：ABL `entry.15` 叠加进来的 `ramoops@0xa7000000`（只有 console/pmsg，无 record）。
- `fs/pstore/ram.c` 已带项目补丁 `01856a763`：当 `cxt->size` 非零时拒绝第二个实例，避免重复 probe 在外设同步阶段造成异常。这个 `-22` 是**预期且无害**的，不需要“修复”。

### 2. 跨重启读取不可靠的原因

- 历史实验（`notes/handoff-20261221-stage2.md` §5、`notes/STATUS-archive-20261224.md`）：
  - 即使将布局调成与 vendor/ABL 完全一致，6.12 崩溃后设备先启动 stock 5.10；
  - stock 启动早期 KernelSU `DigestGenerator` 会读 ramoops 日志到 logcat，但到 adb 上线（~14–27s）时 `/sys/fs/pstore` 已被消费/清空；
  - 把区域扩到 6MB、把 console zone 挪到 stock 不知道的位置，也没有得到跨重启可读结果，且会有普通 RAM 覆盖/内存破坏风险。
- 另一方面，`pstore` 的 dmesg backend 依赖 `kmsg_dump`（panic/oops/reboot 路径）。这次的相机崩溃和 lockup 诊断内核挂死都可能是**硬挂而不是 panic**，本身就不会产生 dmesg record。

### 3. 当前还有的观测手段

- 相机复现（repro1–17）已经证明：只要 6.12 跑进 Android 且 USB 在线，USB `/proc/kmsg` 连续流可以拿到掉线前最后的日志和 host 侧精确时间线。
- 诊断内核早期挂死（repro18）没有 USB、没有 pstore，这是本次事故无法定位根因的直接原因；只能通过**提前存在的硬件 watchdog**或**现场 earlycon 拍照**兜底，二者都不能靠改 pstore 解决。

## 对事故文档/清单的修正

- 事故复盘 §6/§8/§9 中“先修 `ramoops/pstore`”的表述应理解为“确认 pstore 限制并准备 live capture/earlycon 兜底”，而不是继续调 ramoops 布局。
- 高风险 boot 前的门槛调整为：
  1. 用户在场，或已验证硬件 watchdog 自动复位；
  2. 连续 kmsg 捕获脚本就绪（记录 host 时间线、失败即停、不盲重试）；
  3. 现场 earlycon 拍屏准备（若用户在场）。
