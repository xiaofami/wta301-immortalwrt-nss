# 02 原厂固件逐包分析、OEM 分支与 DTB 矩阵

本文基于用户提供的 5 个原始文件（4 个 `.bin` + 2 个压缩档）以及三台 `WTA301scv1` 的 1.0.12 备份进行逐字节分析。

## 1. 固件清单与校验值

所有 `.bin` 大小都是 `17,302,016 B`（`0x1080200`）。

| 仓库内文件名 | 版本 / 构建 | 原始文件名（或说明） | MD5 | SHA-256 |
|---|---|---|---|---|
| `WTA301_telecom_v1.1_1.0.18.bin` | 1.0.18 Build 230608 Rel.64964 | `WTA301 电信 V1.1_1.0.18_Build_230608_Rel.64964.bin`（7z 内同名） | `089f6d2a9ca3eb752274c6af3f469006` | `9d0b56bb716823c419accc051165fd488510e906b60ef1ae1ee4f6e1a0e373bb` |
| `wta301e3tyv1_1.0.10.bin` | 1.0.10 Build 240415 | `wta301e3tyv1_cn_1_0_10_up_boot(240415)_2024-04-15_10.37.56.bin` | `8fd62b68fc0d25d8bfe10d29300bec2f` | `93e2124da51ce9fb71778e3b56c1fcdec03b81c6e9f841b8d54968bcfab49b4c` |
| `wta301e3tymesh3v1_2.0.2.bin` | 2.0.2 Build 241204 | `wta301e3tymesh3v1_cn_2_0_2_up_boot(241204)_2024-12-04_18.15.13.bin` | `412eed6d132639db3f403844c1f53831` | `80f16358051c8262f494d8b1168dfd346432085f32d421e4b3e4507e6909d373` |
| `wta301shv1_2.1.2_xiaoyi.bin` | 2.1.2 Build 241204 | `wta301shv1_cn_2_1_2_up_boot(241204)_2024-12-04_16.55.43.bin`（rar 内） | `01b2ce9ed80c5edfbba7c7a55727c16c` | `e6795a6a6cc6d2e9d7052d7a6e6fd9addc76f25b1ee41d9aafd58c4d8bf6bd85` |
| `source-archives/WTA301_v1.1_1.0.18.7z` | 1.0.18 原档 | 内含同一个 1.0.18 bin（md5 `089f6d2a…`）和一份 `.mht` 升级说明 | `864790c95fbe3cc584bbd4b6763cd8c9` | `c87caaa0fb80ce432bba5b3b26492ea0eed3e988e8b5a7f4f8e585de471dd0ba` |
| `source-archives/wta301_v1.1_xiaoyi_2.1.2.rar` | 2.1.2 原档 | 内含 2.1.2 小翼管家 bin（md5 `01b2ce9e…`） | `8629bb466069db8423dbb25c3741484f` | `d98289c3ddf8943b17e81cf7f96771c88c5aec257ac147655f5fa37938fcca09` |

三台设备共同的 1.0.12 scv1 基线（从设备备份提取、三台逐字节一致）在 `firmware/scv1-1.0.12-baseline/`：
`kernel-1.0.12.fit`（4 MiB 的 mtd5，md5 `a81120599dc96e4107f0070ee8835207`）与 `rootfs-1.0.12.squashfs`
（12 MiB 的 mtd6，md5 `2c36e5412ed799d9517bdd7c099c0645`）。

## 2. `55 AA 4C 5E` 官方升级包格式

4 个官方 `.bin` 的结构完全相同：

```
偏移            长度/内容
0x000000        512 B 容器头，magic 55 AA 4C 5E；非“可直接写 Flash 的 TP 槽头”
0x000200        0x60000 字节：LZMA-Alone 压缩的二级 u-boot（解压后 372,268 B = 0x5AE2C）
0x060200        kernel FIT（FDT magic d00dfeed；totalsize 见下表，其后填充到 0x460200）
0x460200        rootfs SquashFS（magic hsqs；SquashFS 4.0 / xz / 256 KiB block）
0xFFFFFFFF…     尾部 0xFF 填充
```

- 这 4 个包和 1.0.12 的槽头（`00000100 55AA9DD1`）不是同一种格式。**不能把官方升级包整包 dd 到 Flash**；
  必须拆出 kernel/rootfs（可选 u-boot），按槽几何拼成 `tphdr + kernel + rootfs` 槽镜像并重算槽头 md5。
- 官方包里的 u-boot 是**二级 u-boot**（normal_boot）的 LZMA 压缩体，对应槽内 `0x40000` 的 256 KiB 区域。

各包拆包结果：

| 标签 | u-boot 版本串 / 解压 md5 | kernel FIT totalsize | rootfs `bytes_used` / inodes | 编译日期 |
|---|---|---|---|---|
| 1.0.12 scv1 基线 | `U-Boot 2016.01 (Dec 28 2023 - 12:39:19 +0800)` / `4ae4df01…`（注：mtd4 解压；包内 1.0.12 未在用户提供的 5 包中） | `0x27a034` | `0xaadfda` / 1390 | 2023-12-28 |
| 1.0.18 | `U-Boot 2016.01 (Jun 08 2023 - 18:06:09 +0800)` / `a428942bb19166d83a9cca6194e4dd19` | `0x285e10` | `0xba51dc` / 1421 | 2023-06-08 |
| 1.0.10 | `U-Boot 2016.01 (Apr 15 2024 - 10:09:58 +0800)` / `fa019fc052acdac3ee220b5f231880e8` | `0x278ba8` | `0xa817c6` / — | 2024-04-15 |
| 2.0.2 | `U-Boot 2016.01 (Dec 04 2024 - 17:42:55 +0800)` / `442955cea38dcd0e42a632927ab9a1a2` | `0x2859f8` | `0xbae8a5` / — | 2024-12-04 |
| 2.1.2 | `U-Boot 2016.01 (Dec 04 2024 - 16:23:04 +0800)` / `26e1c4048610de8d373d717043a634c0` | `0x2859c0` | `0xbc0d41` / — | 2024-12-04 |

所有包的内核都是 Linux 4.4.60 arm32 QSDK；所有 rootfs 都是 SquashFS 4.0 / xz / 256 KiB；均包含 NSS 栈
（`qca-nss-drv.ko`、`qca-nss-dp`、`ecm`、`rtl8367sc_gsw.ko`、`qca-ssdk`、`qca-nss0-retail.bin` 等）和
`IPQ5018/bdwlan.b10`、`qcn6122/bdwlan.b50`。

## 3. OEM 分支与 `oem.xml`

| 固件 | `conf/oem.xml` device | prodId | `conf/custom_model.xml` | `SYS_SOFTWARE_REVISION` | 备注 |
|---|---|---|---|---|---|
| 1.0.12（三台 scv1） | **`WTA301scv1`** | **`0x30101151`** | `wta301scv1`（hw 1.1, cpuModel IPQ0509） | `0x5001000C` | 三台实际固件，基线 |
| 1.0.18 | `WTA301v1` | `0x30101141` | `wta301e3tyv1`（hw 1.1, cpuModel IPQ0509） | `0x50010012` | 与 1.0.12 同 DTB 组 |
| 1.0.10 | `WTA301v1` | `0x30101041` | `wta301e3tyv1` | `0x5001000A` | B 组 DTB |
| 2.0.2 | `WTA301v1` | `0x30101041` | `wta301e3tyv1` | `0x50020002` | B 组 DTB |
| 2.1.2 | `WTA301v1` | `0x30101071` | `wta301shv1` | `0x50020102` | 小翼管家版，B 组 DTB |

> 注：`oem.xml` 里三台和多数包都写 `cpuModel=IPQ0509`，但实机 CPU 与驱动均为 IPQ5018（`ipq5018` 平台、`IPQ5018/AP-MP03.1` DT）。
> `IPQ0509`/`IPQ0518` 是常见营销/料号写法差异，不是另一颗 SoC。

## 4. DTB 矩阵（决定硬件兼容性的核心）

每个 kernel FIT 含 3 个 FDT 节点：`fdt@mp03.3`、`fdt@mp03.1`、`fdt@mp02.1`；FIT 的 `default` 都是 `config@mp02.1`，
但原厂二级 u-boot 会按板型选配置，实机运行的是 **`config@mp03.1`**（见 `docs/01-hardware.md` 与 `docs/03-boot-chain.md`）。

| 节点 | 1.0.12 scv1 / 1.0.18（A 组） | 1.0.10 / 2.0.2 / 2.1.2（B 组） |
|---|---|---|
| `fdt@mp03.3` | `2b963921f0630a2363a4b12d054e4a81` | `2b963921f0630a2363a4b12d054e4a81`（全组相同） |
| `fdt@mp03.1` | `41c65dea7125798c3ad273f2d1136e41` | `7b5f60d9818c248995c55ac33bf44f85` |
| `fdt@mp02.1` | `3dfa08fa59137b3b2ffd00561895dbf1` | `a82f281822e4ddd9f808e967e9bb0e04` |

结论：

- **1.0.18 的 3 个 DTB 与 1.0.12 逐字节相同**（不仅是 MP03.1）；因此硬件描述层面 1.0.18 是唯一与三台 scv1 匹配的包。
- 1.0.10 / 2.0.2 / 2.1.2 的三个 DTB 彼此完全一致，但和 scv1 的 1.0.12 不是同一套板型配置。
- 注意“相同 md5”只在上述 A 组之间；MP02.1 也不是 scv1 实际运行的 DTB（scv1 实际运行 MP03.1）。

### 4.1 A 组内部：scv1 实机（1.0.12 MP03.1）与 2.0.2 MP02.1 的差异

实机 `AP-MP03.1`（单 QCN6122、RTL8367S、单 GMAC、GPIO 31/32/19、switch-reset 29、phy-reset 39）与
2.0.2 的 `MP02.1` 功能骨架相近（wifi board_id 0x10 + wifi1 0x50，wifi2 disabled，单 dp + rtl-instace，macmode 0x0c），
但仍有 **44 项差异**，主要：

| 类别 | 实机 1.0.12 MP03.1 | 2.0.2 MP02.1 | 影响 |
|---|---|---|---|
| 根 model/compatible | `qcom,ipq5018-mp03.1` | `qcom,ipq5018-mp02.1` | 板型匹配不同 |
| `rtl-instace/switch-reset-gpio` | GPIO29 | GPIO26 | 交换机复位脚错误可能导致网口全挂 |
| `wps_button` / `reset_button` | GPIO31 / GPIO32 | GPIO17 / GPIO20 | 按键失效/错乱 |
| `mdio@90000/phy-reset-gpio` | GPIO39（存在） | 无此属性 | PHY 复位缺失 |
| `mdio@90000` PHY 节点 | phy@0..3（reg 0..3） | 仅 phy@0（reg 4） | PHY 地址/数量不同 |
| `blsp0_uart_pins` | GPIO20/21（uart0） | GPIO28/29（uart1） | 串口/引脚复用不同；GPIO29 被 UART 占用 |
| `reserved-memory` | q6 region 0x4500000，含第二颗 qcn6122 的三块预留 | q6 region 0x3400000，仅一套 qcn6122 预留 | 单颗 QCN6122 下多预留无害，但属于另一板型 |
| 其他 pinctrl | 无 btss/audio | 多出 `btss_pins`(GPIO4–7)、audio、I2C 等 | 明显是另一块板（带蓝牙/音频） |
| `ess-switch` LED 极性 | `low` | `high` | LED 行为差异 |

2.0.2 的 `MP03.1`（u-boot 实际会选中的那个）错配更严重：wifi1 disabled、wifi board_id 0x24、只有 userpd1、
QCN9000 PCIe 开启、switch-reset GPIO27、WPS 23/Reset 24、无 mesh LED 19、reserved-memory 只剩两块。
所以**直接刷 2.0.2 原包到 scv1 不可行**；要做 2.0.x 必须先替换 FIT 的 `fdt@mp03.1` 并重算 FIT hash（本次未做）。

## 5. 1.0.18 专题

### 5.1 为什么它是最接近的候选

- 3 个 DTB 与 scv1 的 1.0.12 **逐字节相同**（见 §4 矩阵），硬件描述层面完全匹配；
- 内核同为 4.4.60，FIT 配置名、分区几何、u-boot 槽头格式一致；
- 实机运行所需的关键驱动/NSS 栈都在（但版本不同，见下）。

### 5.2 差异与风险

| 项目 | 1.0.12 scv1（三台） | 1.0.18 | 说明 |
|---|---|---|---|
| OEM 分支 | `WTA301scv1` / `0x30101151` | `WTA301v1` / `0x30101141` | 官方 Web 会拒；用户态 OEM 配置不同 |
| 构建日期 | 2023-12-28（231228） | 2023-06-08（230608） | 版本号更高但构建更早；不是时间顺序升级 |
| 默认管理 IP | 192.168.1.1（oem facIp） | 192.168.2.1 | 取决于 oem.xml；旧 overlay 配置可能覆盖 |
| rootfs 差异 | 1101 文件量级（`find` 1279 条目） | 1127 文件量级（`find` 1308 条目） | `diff -rq` 337 个文件不同，另有 162 个仅 1.0.18 存在的条目 |
| 插件 | 12 个，2020–2021 版，含 `wds` | 13 个，2022 版，含 `multiband_wds` 1.1.8、`wired_extender` 1.0.10，无旧 `wds` | 网络/组网功能不同 |
| rootfs 模块/应用 | 旧 port_bind/url_redirect/iptv_port_detect/br_guest_mark/wlan_access_mng_notify 等 | 新增 br_storm_control/br_arp_defense/br_dhcp_filter/br_dhcpv6_filter/br_nd_filter/k_mwan_load_balance/k_wlan_assoc_info/wportal 等 | 软件功能集明显不同 |
| NSS 固件 | `qca-nss0-retail.bin` md5 `1010192e…` | md5 `0a0d05f0…` | 与各自内核/驱动配套，不能混搭 |
| 包内 u-boot | 1.0.12 当前槽 12 月版 `4ae4df01…`（f56b29c9 压缩前） | 6 月版 `a428942b…`（比三台非活跃槽的 2 月版还新，但比活跃 12 月版老） | 刷 1.0.18 时保留现有槽内 u-boot，不刷它的 u-boot |
| rootfs 压缩大小 | bytes_used `0xaadfda` | bytes_used `0xba51dc` | 原厂 rootfs 可装入 12 MiB 槽，但重新压缩后余量很小（见 §5.3） |

### 5.3 “支持易展 2.0”的离线证据

对 1.0.12 与 1.0.18 的 `bin/dms` 字符串对比：

- 1.0.18 独有字符串：
  - `New re is mesh2.0 device, do not send joinRequest for it!`
  - `error code CW_ERROR_MESH2_QUIT`、`error code CW_ERROR_MESH2_REJECT`
  - `get mesh2 join type failed`
- 1.0.12 的 `dms` 没有上述字符串。
- 插件层面：1.0.18 有 `multiband_wds`、`wired_extender` 等 2022 年插件；1.0.12 没有。

因此“1.0.18 属于带有易展/Mesh 2.0 逻辑的分支”有固件字符串和插件证据支持。
但以下问题**离线无法证明，必须真机验证**：

1. 1.0.18 节点与 1.0.12 节点能否混合组 Mesh 2.0（可能要求三台统一到 1.0.18）；
2. 1.0.18 的 `WTA301v1` 用户态在 `WTA301scv1` 的 `factory_info`（prodId/PN）与云配置下是否正常；
3. 1.0.18 的新 NSS 固件/驱动与当前硬件（RTL8367S family C、单 QCN6122）在实际流量下的表现；
4. 现有 1.0.12 overlay（`mtd7`，含 SSH/配置）被 1.0.18 继续使用时的兼容性。

### 5.4 1.0.18 rootfs 重打包限制

原厂 1.0.18 rootfs `bytes_used=0xba51dc`（12,210,652 B），距 12 MiB（12,582,912 B）槽上限只有约 372 KB 余量。
用 `mksquashfs 4.6.1` 加 dropbear 重新压缩后为 12,685,312 B，超过槽上限 12,582,912 B（超 102,400 B）。
因此离线研究中 1.0.18 槽镜像使用的是**原样官方 rootfs（不改内容）**；SSH/root 依赖设备现有 overlay，或在 1.0.12 官改验证后另行优化。
1.0.12 的 rootfs 余量更大（官改重打包后 11,608,064 B，余量约 974 KB），适合作为官改基线。

## 6. 官方 Web 升级器（`dms`）的校验

从 1.0.12 `bin/dms` 字符串/逻辑确认：

- `flashCheckRsaSign` / `rsaVerifySignByBase64EncodePublicKeyBlob`
- `Check product id failed.` / `Check pn failed.` / `Check firmware version error:%d` / `Rsa sign check error.` / `Rsa sign check pass.`
- `checkHwID`、`firmware support my HwID`
- `/conf/flash_sign_pk.pem` 是 148 字节 Microsoft `PUBLICKEYBLOB`：类型 `RSA1`、**bitlen=1024**、pubexp=65537。
  签名私钥不在设备里（`/conf/priv-key.pem` 是 512-bit 设备身份私钥，不是固件签名私钥）。

所以：

- **任何自编/官改包都无法通过官方 Web 升级**（无 TP RSA-1024 私钥，且 productId/PN/HwID 不匹配）。
- 即使包内容来自官方（如 1.0.18），官方 Web 也会因 prodId/PN/device 不同而拒绝。
- “免拆刷机”的实际含义是：设备已 root → 在系统内用 `mtd` 工具写非活跃槽 → 写 `boot_flag` 切换，
  不是从 Web 上传自编包。

## 7. 兼容性总表

| 目标 | 结论 | 依据 |
|---|---|---|
| WTA301scv1 1.0.12（三台） | 基准 | 运行中版本，三台 kernel/rootfs/u-boot 逐字节一致 |
| 1.0.18 原样 kernel+rootfs → 非活跃槽 | 引导链层面可行（修正槽头后）；业务层待验证 | DTB 相同；FIT/分区/内核 cmdline 相同；OEM/插件/NSS 固件不同 |
| 1.0.10 / 2.0.2 / 2.1.2 原包 | 不可直接用于 scv1 | DTB 板型错误（MP03.1 错配；MP02.1 仍有 44 项 GPIO/PHY 差异） |
| 2.0.x + 适配 DTB | 理论可行，未构建 | 需替换 FIT `fdt@mp03.1` 并重算 FIT hash，验证内核模块兼容 |
| 官方 Web 刷任意自编包 | 不可能 | RSA-1024 签名 + productId/PN/HwID 校验 |

## 8. 数据来源与可复现

- 拆包/DTB 哈希/rootfs 信息：`tools/firmware_inspect.py`（本仓库提供，见 `docs/07-evidence-index.md`）。
- 逐包 `oem.xml`、`custom_model.xml`、`etc/build_info.conf` 通过 `unsquashfs` 解出 rootfs 后读取。
- 原厂 1.0.12 scv1 基线来自三台设备的 mtd5（kernel）与 mtd6（rootfs）备份；二者三台逐字节一致。
