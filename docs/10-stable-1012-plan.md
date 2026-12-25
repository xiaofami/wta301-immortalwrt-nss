# 10 基于现有 1.0.12 的稳定使用方案

目标：**稳定优先**，三台设备继续跑已经验证过的原厂 1.0.12（`WTA301scv1`，AP-MP03.1，原厂 NSS/无线/交换/驱动完整），
不追求换 OEM 版本或新功能。核心原则是：**不碰 flash 的引导/内核/分区，不换槽；改动尽量只落在 overlay 里，
每一项都可撤销。**

## 1. 三台当前已经具备的能力

- 系统：原厂 1.0.12 Build 231228，内核 4.4.60，QSDK 原厂 NSS/ECM/RTL8367S/无线驱动齐全，运行稳定。
- 已有 root 与持久化 overlay（mtd7，ubi0_0），当前 overlay 里已经有：
  - dropbear SSH 22（root 口令登录）与 telnet 23；
  - `noelink`：hosts sinkhole + 暂停 `elinkclt`；
  - `nocloud`：拦截 50443/60443 出站 + hosts sinkhole；
  - `safety`：等待 10s，若 22/23 都未监听则拉起 2323 无口令 telnet 救援口。
- 三台全分区备份与 1.0.12 原厂基线已保存；非活跃槽仍是旧 1.0.8。

> 这些 overlay 持久化改动都经过线上运行（uptime 长、三台正常），是本方案要继续保留的基础；
> 不要在未验证前重写它们。

## 2. 推荐路线：只改 overlay，不再刷固件

**结论：对“稳定好用”来说，保持原厂 rootfs + 当前 overlay，比刷任何自编 rootfs 都稳。**
overlay 里的改动是文件级的，删除脚本/恢复备份即可回退，不涉及 NAND 槽切换、不受一级 u-boot 校验失败/回退影响。

建议的改动按优先级（每项单独做、验证后再做下一项）：

| 优先级 | 建议 | 说明 |
|---|---|---|
| P0 | 备份当前 overlay 关键文件 | 至少 `/etc/init.d`、`/etc/rc.d`、`/etc/config`、`/etc/hosts`、`/etc/passwd`、`/etc/shadow`、`/etc/profile` 打包到本地 |
| P0 | 确认 SSH 22 已由 overlay 自动启动 | 重启一次或已知线上运行；确认断网重启后仍可 SSH |
| P1 | 设置 hostname | 当前 hostname 为 `(none)`；通过 init 脚本或 `/etc/config/system` 写成 master/r1/r2 易辨认 |
| P1 | 只读状态脚本 `wta301-status` | 显示 uptime/负载/内存/温度/overlay 用量/SSH 监听/Wi-Fi 接口/`rtl8367sc_gsw` 状态/boot_flag；不写 mtd |
| P1 | 备份脚本 `wta301-backup-cfg` | 把 `/etc/config`、`/etc/init.d`、`/etc/rc.d`、`/etc/hosts`、`/etc/profile` 打包到指定路径 |
| P2 | 时间同步（可选） | 若 busybox 自带 `ntpd` 可用则启用；否则依赖上游 NTP；不稳定就不加 |
| P2 | 改善 `safety` 2323 救援口 | 2323 无口令 root shell 有风险；建议只在失败时临时开启，并用防火墙限制只允许 LAN 管理网段访问，或验证清晰后关闭 |
| P3 | 其他 | 不做无必要的守护进程、定时重启、内核参数或网络初始化改动 |

### 2.1 不建议做的事

- **不再考虑 1.0.18 / 2.0.x**：1.0.18 是另一 OEM 分支且构建早于 1.0.12；2.0.x 的 DTB 与 scv1 不匹配。
- **不刷 rootfs 到非活跃槽**：当前 overlay 已提供 SSH/持久化，刷 rootfs 的收益很小，却引入槽切换与运行时失败不回退的风险。
- **不动 u-boot、mtd0、内核、DTB、分区表、boot_flag**。
- **不删除 `ctcapd` / `mapd` / `eos` 等 Mesh/易展相关组件**：已有 `noelink`/`nocloud` 只处理 elink 云，不要扩大清理范围。
- **不替换 `libc`/`libubox` 等原厂库，不安装 armhf/aarch64、不按 OpenWrt 23+ 的方式安装 ipk/依赖 procd、uci 的包**。
- **不清空 overlay、不用 `dd of=/dev/mtd*`、不做计划外重启/断电**。
- 不把 `/tmp` 当持久化目录（重启会丢）；持久化只写 overlay 中的 `/etc`、`/usr/local` 等可写层。

## 3. 如果以后仍想做“干净可复现的 1.0.12 官改 rootfs”

当前已经离线构建好一个最小 1.0.12mod（只改 rootfs）：

- 基于三台相同的原厂 1.0.12 rootfs；
- 只加 dropbear 2017.75-5（SSH 22）、`/etc/init.d/dropbear` + `S51dropbear`、正常 ash（去 `psh`）、root 口令与标记；
- 不改内核 FIT、DTB、两级 u-boot、NSS/ECM/交换驱动与固件；
- SquashFS 11,608,064 B（≤ 12 MiB，余量 974,848 B）；槽头只改 `+0xa0`，不写 u-boot。

它适合作为**有 TTL 时的储备镜像**，不适合现在为了“更稳定”去刷——因为它相对当前 overlay 方案没有功能增益，
只是在 overlay 被清空时仍保留 SSH。若将来决定刷：

1. 先接好 TTL 或准备看门狗；
2. 只做 r1（当前低槽活跃 → 写高槽非活跃槽、槽头用 r1 mtd13 模板、切 02）；
3. 写入后回读 md5、确认 `boot_flag`、重启验收；
4. 保留原活跃槽 1.0.12 作为回退，不动 mtd0/1/2 与 u-boot。

## 4. 路线风险对比

| 路线 | 风险 | 收益 | 建议 |
|---|---|---|---|
| 保持原厂 1.0.12 + overlay 小改进 | 最低（只改 overlay 文件） | SSH/诊断/hostname 等好用性提升 | **推荐** |
| 刷 1.0.12mod 到非活跃槽 | 低-中（校验失败可自动回退，运行时失败不回退） | 清 overlay 仍有 SSH；当前并无额外功能 | 可选，有 TTL 时再做 |
| 刷 1.0.18 | 高（另一 OEM、较早构建、overlay/NSS/Mesh 未验证） | Mesh 2.0 实验可能 | 不推荐 |
| 刷 2.0.x | 很高（DTB 与 scv1 不匹配） | 新功能但需重做 DTB/FIT | 不推荐 |

## 5. 上线前检查与回退

- 每次 overlay 改动前备份对应文件；改后至少验证：SSH 22、telnet 23（或按需）、Web dms、2.4G/5G、LAN/WAN、Mesh。
- 新加 init 脚本用最小逻辑，失败时不阻塞原厂启动；不要改动原厂 rcS 顺序。
- 如果出现异常：删除新增的 `/etc/init.d/<script>` 与 `/etc/rc.d/S*` 链接，恢复备份文件，重启；overlay 不影响原厂只读 rootfs。
- 若发生登录失败：检查 `safety` 的 2323 是否开启；长期不建议保留无口令救援口。

## 6. 建议的具体 overlay 套件（可逆、无 flash 写入）

在不重新刷固件的前提下，建议只增加以下 2–3 个文件：

1. `/usr/local/sbin/wta301-status`：只读状态汇总。
2. `/etc/init.d/wta301-hostname`（或写入现有系统配置）：设置 hostname。
3. `/usr/local/sbin/wta301-backup-cfg`：把配置文件打包备份到 `/tmp` 或用户指定目录。

（如需要，可先离线生成脚本并审阅，再决定是否写入三台设备的 overlay；写入前先备份。）
