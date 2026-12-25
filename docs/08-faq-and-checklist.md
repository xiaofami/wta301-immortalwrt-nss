# 08 FAQ、刷机检查清单、故障排查与术语表

本文把散落在各文档中的常见问题集中回答，并给出可执行的检查清单。所有刷机步骤仍属未上机验证的离线方案。

## 1. 常见问题（FAQ）

### 1.1 固件与版本

**问：四个官方包能直接刷吗？**
不能。它们都是 `55 AA 4C 5E` 易展工厂容器，不是 Flash 槽镜像；官方 Web 还会因 productId/PN/HwID 与 RSA-1024 签名拒绝。
必须先拆出 kernel/rootfs，按槽几何拼槽镜像并重算槽头 md5。

**问：哪个官方包跟三台 WTA301scv1 最接近？**
1.0.18。它的 3 个 DTB（MP03.3/MP03.1/MP02.1）与三台 1.0.12 逐字节相同。但它属于 `WTA301v1` OEM 分支
（prodId `0x30101141`，三台是 `WTA301scv1`/`0x30101151`），构建日期 2023-06-08 早于 1.0.12 的 2023-12-28。

**问：1.0.18 真的支持易展 2.0 吗？**
有证据支持：1.0.18 的 `bin/dms` 含 1.0.12 没有的 `mesh2.0` 字符串（`New re is mesh2.0 device…`、
`CW_ERROR_MESH2_QUIT/REJECT`、`get mesh2 join type failed`），插件为 2022 版并新增 `multiband_wds`、
`wired_extender`。但能否与 1.0.12 节点混网、是否三台都要统一升 1.0.18，只能真机验证。

**问：2.0.2 / 2.1.2 / 1.0.10 能刷吗？**
不能直接刷。它们是另一组 DTB（B 组），原厂 u-boot 会选的 `config@mp03.1` 在这三个包里对应另一块板
（wifi1 disabled、QCN9000、switch-reset GPIO27、WPS23/Reset24 等）；其中 2.0.2 的 `MP02.1` 最接近实机，
但仍有 44 项 GPIO/PHY/保留内存差异。若要做 2.0.x，需替换 FIT 的 `fdt@mp03.1` 并重算 hash，本次未做。

**问：1.0.12 官方 scv1 包在哪里？**
用户提供的 4 个官方 pack 没有 1.0.12；三台设备实际运行的 1.0.12 scv1 的 kernel/rootfs 三台逐字节相同，
已作为 baseline 放在 `firmware/scv1-1.0.12-baseline/`。完整的原厂槽镜像请使用各台自己的备份。

**问：官方 Web 能不能刷官改包？**
不能。dms 校验 RSA-1024 签名（公钥在 rootfs，私钥不在设备）+ productId/PN/HwID。即使包内容来自官方
（如 1.0.18），只要 prodId 不匹配也会被拒。

### 1.2 启动与刷机

**问：root 能直接刷吗？**
已有 root 且非活跃槽的 u-boot 与目标槽头匹配时，可以从系统内用 `mtd` 写 `/dev/mtd13`（非活跃聚合区），
回读 md5 后再写 `/dev/mtd14` 切 `boot_flag`（见 `04-official-mod.md` §7）。不是官方 Web 升级，也不是刷
整个 `firmware_bak` 之外的分区。

**问：会不会变砖？**
- 如果新槽**一级校验失败**（槽头几何/u-boot md5/payload md5 不匹配）而原活跃槽完好：一级 u-boot 自动回退原槽并
  改写 `boot_flag`，通常可恢复；
- 如果新槽**通过一级校验**但内核 panic、rootfs 挂载失败或启动后网络不通：不会自动回退；无 TTL 时需要提前准备
  软件看门狗（仅对用户态可运行的情况有效），否则可能需要 TTL/编程器。
- 写入活跃槽、mtd0、mtd1、mtd2、mtd14（在验证前）或 `dd of=/dev/mtd*` 才会造成更大风险。

**问：为什么不能直接刷高槽？**
三台的非活跃槽不同：r1 低槽活跃 → 非活跃槽是高槽；master/r2 高槽活跃 → 非活跃槽是低槽。
写非活跃槽的物理位置不同，槽头也必须用各自 `/dev/mtd13` 的模板。若给 master/r2 写高槽就会覆盖当前 1.0.12。

**问：为什么 `mtd13` 在 r1 是高槽，在 master/r2 是低槽？**
`/proc/mtd` 的逻辑编号按当前活跃槽摆放。r1 活跃低槽时 mtd8 是低槽聚合区（低槽几何头），mtd13 是高槽聚合区；
master/r2 活跃高槽时反过来。证据见 `01-hardware.md` §5.3。

**问：没有 TTL 能刷吗？**
理论上可以（root + mtd 工具），但有校验通过后启动失败无法自动回退的风险。首次建议接 TTL 或至少先在读系统内
准备看门狗并确认 mtd 能运行；1.0.18 属实验分支，不建议无 TTL 首测。

**问：可以用 `dd` 写 `/dev/mtd*` 吗？**
不可以。`dd of=/dev/mtd*` 绕过 NAND ECC/坏块处理，可能写废分区。只能用 `mtd`/`nandwrite`/u-boot `nand write`。
`dd if=/dev/mtd*` 只读是可以的。

**问：清空 overlay 会怎样？**
1.0.12 官改 rootfs 已内置 dropbear，清空 overlay 后仍可用测试口令 SSH；1.0.18 原样 rootfs 没有 dropbear，
  清空 overlay 后可能只能用 telnet 或重新获取 root。清 overlay 会丢配置/持久化脚本，刷前先备份
  `mtd7_rootfs_data`。

### 1.3 硬件/备份/数据

**问：三台的 ART / BDF 通用吗？**
不通用。ART（mtd2）含每台唯一的 Wi-Fi 校准，factory_info 含唯一 MAC/SN/密钥；禁止跨机混用备份的 mtd1/mtd2。
rootfs 基线里只有公共固件，运行期校准从本机 mtd2 读取。

**问：为什么仓库没有三台全分区备份和官改成品？**
它们包含逐台唯一数据（factory_info/art/config/rootfs_data）、登录口令哈希或测试口令哈希，公开仓库不适合分发。
公开仓库只保留原厂升级包（用户提供且不含设备唯一数据）与三台逐字节一致的 1.0.12 kernel/rootfs 基线。

**问：三台的非活跃槽原来是 1.0.8，会丢吗？**
会，写入非活跃槽（mtd13 聚合区）会覆盖旧 1.0.8 备份槽。原活跃槽（1.0.12）不动，是真正的回退目标。

**问：1.0.12mod 与 1.0.18 的槽头 `+0x90` 是多少？**
三台非活跃槽 u-boot 都是 `6a7785105b00d32ebf174f095ea51f32`；三台活跃槽是 `f56b29c93db4192e44c7f0fc462fca5c`。
给非活跃槽做镜像时 `+0x90` 保持非活跃槽 u-boot md5 `6a77…`，不能抄 master 活跃 `mtd8` 头的 `f56b…`。

**问：`boot_flag` 写 01/02 分别是什么？**
01 = 首选物理低槽（0x0700000 起）；02 = 首选物理高槽（0x4700000 起）。它只是“首选”，一级校验失败会切到另一槽并改写它。

**问：备份/恢复时直接用备份文件名里的 mtd 编号可以吗？**
不要跨设备照搬。备份里的 mtd8/mtd5/mtd6 是当时活跃槽的逻辑编号；物理位置随活跃槽不同。按物理偏移/槽头判断更可靠。

### 1.4 硬件型号与 root 升级

**问：WTA301 到底有几种硬件型号？**
按现有 4 个官方包 + 1.0.12 备份能解出 **5 种互不相同的 DTB 硬件配置**（`A-MP03.1`、`A-MP02.1`、`A-MP03.3`、
`B-MP03.1`、`B-MP02.1`）；三台实机只验证了 `A-MP03.1`（IPQ5018 + 单 QCN6122 + RTL8367S + 单 GMAC）。
这 5 种是“固件覆盖的板级配置”，不等于零售型号总数；是否还有未流出的板型无法从现有材料证明。
`WTA301scv1`/`WTA301v1`/`e3tyv1`/`e3tymesh3v1`/`shv1` 是 OEM/运营商软件分支，不是硬件型号。

**问：有 root 后能“解除固件更新校验”升级 1.0.18 吗？**
- 不需要破解官方 Web 的 RSA/PN 校验：有 root 就可以直接用 `mtd` 写非活跃槽里的 1.0.18 槽镜像，再写
  `boot_flag` 切换（见 `04-official-mod.md` §7）。这是绕过官方升级器，而不是把官方升级器改造成能刷自编包。
- 若指修改 `dms` 里的 productId/PN/RSA 检查让官方 Web 接受 1.0.18：技术上可行但复杂且没必要；官方 bin 是
  工厂容器，仍需经平台升级逻辑拆包写槽；改坏了还可能破坏当前系统。一级 u-boot 的槽头 md5/几何校验无法跳过，
  但可按规则重算槽头通过。
- 1.0.18 能否升级成功：**引导链上可行**（用正确槽头重建的 r1 高槽 / master,r2 低槽镜像）；但 1.0.18 是
  `WTA301v1` 分支且构建早于 1.0.12，OEM 不匹配、旧 overlay、NSS/Wi-Fi/Mesh 2.0 兼容性未验证；校验通过后启动失败
  不会自动回退。建议先备份 overlay、接 TTL 或准备看门狗，先只试 r1。

## 2. 刷机前检查清单（若将来执行）

```text
[ ] 明确目标设备角色（r1 / master / r2）与当前 boot_flag：
      head -c 16 /dev/mtd14 | hexdump -C
[ ] 只读确认目标非活跃槽 mtd13 的槽头：
      +0x50 几何符合（r1 高槽 0x4800000；master/r2 低槽 0x800000）
      +0x90 == 6a7785105b00d32ebf174f095ea51f32
      与所用槽头模板前 0x20000 逐字节一致（除 +0xa0）
[ ] 有该设备最新的全分区备份（至少 mtd0–mtd14、mtd16；含 mtd1/mtd2/mtd7）
[ ] 不跨机混用 mtd1/mtd2/ART/factory_info
[ ] 校验槽镜像：verify_slot_image.py PASS；md5/sha256 与清单一致
[ ] 确认 mtd 工具能运行（/tmp/mtd 打印 Usage）；否则停止，不要换 dd
[ ] 确认目标槽镜像与目标槽对应（r1 高槽 / master,r2 低槽）与版本（1.0.12mod 或 1.0.18）
[ ] 接好 TTL（推荐）或已接受无 TTL 的失联风险并准备看门狗
[ ] 供电稳定、写入期间不断电
[ ] 原活跃槽与 mtd0/mtd1/mtd2/mtd14 在镜像回读通过前一律不写
```

## 3. 刷后验收清单

```text
[ ] 串口/日志：一级校验通过、二级 bootipq 读 kernel 的 offset/size 正确、FIT 选 config@mp03.1
[ ] /proc/cmdline 为预期 cmdline；/proc/mtd 17 项；挂载 rootfs 与 overlay 正常
[ ] SSH 22（1.0.12mod）或 telnet（1.0.18 视 overlay）可登录
[ ] dmesg 无致命报错；模型 IPQ5018/AP-MP03.1
[ ] 2.4G + 5G 各一路（iw dev：phy#0/phy#1）；VAP 正常
[ ] 4 LAN + 1 WAN 逐口链接/速率；NSS 模块 rtl8367sc_gsw/qca_nss_dp/qca_ssdk/qca_nss_drv 加载
[ ] Web dms 可访问；云/Mesh/易展 功能按需验证
[ ] 重启与断电重启后配置保留、overlay 数据在
[ ] 回滚演练：写回旧 boot_flag 后能回原槽
```

## 4. 故障排查

故障排查（按现象列）：

- **切槽后仍启动原 1.0.12**：一级判新槽校验失败自动回退（槽头几何、`+0x90`、`+0xa0` 或镜像写错）。
  回读 mtd13 头与镜像 md5；检查槽头模板/是否用错槽几何或活跃槽头。
- **卡在启动、无网络**：一级通过但二级/内核/rootfs 失败。需 TTL 在 u-boot 改回旧 `boot_flag` 或恢复备份；
  无 TTL 时看门狗仅在用户态能运行时有效。
- **5G 不可用 / 网口全挂**：刷了 2.0.x 等 B 组 DTB 固件（GPIO/PHY 不匹配）。不要直接刷；回到 1.0.12；
  需要 2.0.x 则替换 `fdt@mp03.1` 并重算 FIT hash。
- **官方 Web 拒升级**：prodId/PN/HwID 不匹配或包非 RSA 签名。预期行为；只能已 root mtd 或 TTL 写非活跃槽。
- **1.0.18 默认 IP 变了**：`oem.xml` 新增 `facIp=192.168.2.1`。尝试 192.168.2.1；旧 overlay 可能保留原网段配置。
- **刷后 SSH 不通（1.0.18）**：1.0.18 原样 rootfs 无 dropbear，依赖旧 overlay。使用旧 overlay 或后续重打包加入 SSH。
- **`/tmp/mtd` 报依赖/格式错误**：依赖的 libc/libubox 被 overlay 覆盖或权限不对。核对原厂库；不要用 `dd` 写 flash；
  改用 TTL。
- **写入后回读 md5 不一致**：写入中断/坏块/写错设备。不要切 flag；原活跃槽仍完好；重新检查或重启回原槽。
- **清 overlay 后无法登录**：1.0.18 无 dropbear/口令丢失。用原厂 telnet/恢复流程；1.0.12mod 可用内置测试口令。

## 5. 风险矩阵

| 事件 | 风险 | 处理 / 说明 |
|---|---|---|
| 一级校验失败（头/md5 错） | 低：自动回退原槽 | 用校验脚本降低概率 |
| 写错槽（活跃槽/u-boot） | 高：可能需 TTL/编程器 | 严格按非活跃槽矩阵 |
| 写 mtd13 时断电 | 中：原槽仍在，一级会回退 | 稳定供电，写后回读 |
| 校验通过后内核/rootfs 失败 | 高：无 TTL 时失联 | TTL / 看门狗 / 先在 r1 验证 |
| 1.0.18 用户态/OEM/overlay 异常 | 中：需手动切回 | 仅作实验候选 |
| 2.0.x 原包错配 DTB | 高：网口/无线异常且可能不回退 | 不直接刷 |
| ART/factory_info 跨机写错 | 高：不可逆 | 严格逐台备份 |

## 6. 术语表

| 术语 | 含义 |
|---|---|
| 一级 u-boot | mtd0 `factory_boot` 内的引导/校验程序（含 Web failsafe） |
| 二级 u-boot | 槽内 `normal_boot`，执行 `bootipq`/`bootm` |
| 槽 / image_1 / image_2 | 物理低槽（0x700000 起）/ 物理高槽（0x4700000 起） |
| 槽头 / tphdr | 每槽起点 0x20000 的 TP 头（magic `55 AA 9D D1`），含几何与 md5 |
| `boot_flag` | mtd14，0x04000000；前 8 字节决定首选槽（01/02） |
| payload md5 | 槽头 `+0xa0` = md5(kernel 0x400000 ‖ rootfs 0xC00000) |
| 聚合分区 | mtd8 `firmware` / mtd13 `firmware_bak`，覆盖各自槽的组成分区 |
| active-slot mtd mapping | `/proc/mtd` 按当前活跃槽摆放，mtd4/5/6/8 始终是活跃槽 |
| BDF / ART | Wi-Fi 板级数据文件 / 无线校准分区（mtd2） |
| dropbear | 轻量 SSH 服务；1.0.12mod 中为 2017.75-5 armel 版本 |
| 易展 / Mesh 2.0 | TP-Link 组网协议；1.0.18 的 dms 有 mesh2.0 分支逻辑 |
| NSS | Qualcomm Network Subsystem 硬件加速子系统 |
| family C / family D | RTL8367S 芯片家族；WTA301 是 family C（`rtl8367sc_gsw`） |
