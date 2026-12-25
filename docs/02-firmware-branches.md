# 02 原厂固件逐包分析、OEM 分支与 DTB 矩阵

本文基于用户提供的 4 个官方 `.bin`、三台 `WTA301scv1` 的 1.0.12 基线，以及从各包 rootfs 中读出的
`conf/oem.xml`、`conf/custom_model.xml`、`etc/build_info.conf` 和 FIT 内的 DTB。

## 1. 固件清单

4 个官方包大小均为 17,302,016 B（`0x1080200`），都是 `55 AA 4C 5E` 易展工厂容器。

| 仓库文件 | 版本 | OEM / DTB 组 |
|---|---|---|
| `firmware/WTA301_telecom_v1.1_1.0.18.bin` | 1.0.18 | `WTA301v1`；A 组 |
| `firmware/wta301e3tyv1_1.0.10.bin` | 1.0.10 | `WTA301v1`；B 组 |
| `firmware/wta301e3tymesh3v1_2.0.2.bin` | 2.0.2 | `WTA301v1`；B 组 |
| `firmware/wta301shv1_2.1.2_xiaoyi.bin` | 2.1.2 | `WTA301v1`；B 组 |
| `firmware/scv1-1.0.12-baseline/kernel-1.0.12.fit` | 1.0.12 | `WTA301scv1`（4 MiB mtd5） |
| `firmware/scv1-1.0.12-baseline/rootfs-1.0.12.squashfs` | 1.0.12 | `WTA301scv1`（12 MiB mtd6） |

完整校验值（路径相对仓库根；由 `firmware/{MD5SUMS,SHA256SUMS}.txt` 维护）：

```text
MD5:
089f6d2a9ca3eb752274c6af3f469006  WTA301_telecom_v1.1_1.0.18.bin
8fd62b68fc0d25d8bfe10d29300bec2f  wta301e3tyv1_1.0.10.bin
412eed6d132639db3f403844c1f53831  wta301e3tymesh3v1_2.0.2.bin
01b2ce9ed80c5edfbba7c7a55727c16c  wta301shv1_2.1.2_xiaoyi.bin
a81120599dc96e4107f0070ee8835207  kernel-1.0.12.fit
2c36e5412ed799d9517bdd7c099c0645  rootfs-1.0.12.squashfs

SHA-256:
9d0b56bb716823c419accc051165fd488510e906b60ef1ae1ee4f6e1a0e373bb  WTA301_telecom_v1.1_1.0.18.bin
93e2124da51ce9fb71778e3b56c1fcdec03b81c6e9f841b8d54968bcfab49b4c  wta301e3tyv1_1.0.10.bin
80f16358051c8262f494d8b1168dfd346432085f32d421e4b3e4507e6909d373  wta301e3tymesh3v1_2.0.2.bin
e6795a6a6cc6d2e9d7052d7a6e6fd9addc76f25b1ee41d9aafd58c4d8bf6bd85  wta301shv1_2.1.2_xiaoyi.bin
514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e  kernel-1.0.12.fit
04db547b64dbdac3dce16378c7e013de87aac41d392d7a30f3b61fcc3100e347  rootfs-1.0.12.squashfs
```

## 2. 官方 `55 AA 4C 5E` 容器格式

4 个包的布局一致：

```text
偏移         大小/内容
0x000000     0x200    容器头（magic 55 AA 4C 5E；不是 Flash 槽头 55 AA 9D D1）
0x000200     0x60000  LZMA-Alone 二级 u-boot（解压 372,268 B = 0x5AE2C）
0x060200     0x40000  kernel FIT（实际长度 totalsize ≤ 0x285e10，后补 0xFF 到 0x460200）
0x460200     …        rootfs SquashFS 4.0 / xz / 256 KiB block；尾部 0xFF 填充
```

容器头观察（16 字节对齐差异）：

| 偏移 | 观察 |
|---|---|
| `0x00..0x1f` | 4 个包完全相同（`00000100 55aa4c5e 831f534b a1f8f7c9 18df8fbf 7da1aa55 02000000 0000000f`） |
| `0x20..0x9f` | 每包不同（32 字节 ×4 的摘要/签名类数据，未逐字段命名） |
| `0xa0..0xaf` | 每包不同的小版本/标志类数据（如 `0001000d fff80000…`） |
| `0xb0..` | 签名/证书/保留区；1.0.18 数据延伸超过 0x190，2.1.2 在 0xf0 后为 0；具体编码未完全逆向 |

拆包/查看命令：

```bash
python3 tools/firmware_inspect.py firmware/WTA301_telecom_v1.1_1.0.18.bin
python3 tools/firmware_inspect.py firmware/wta301e3tymesh3v1_2.0.2.bin --extract /tmp/wta301-2.0.2
# 得到 u-boot.lzma / kernel.fit / rootfs.squashfs；rootfs 用 unsquashfs 解开
```

注意：官方包里的 u-boot 是**二级 u-boot（normal_boot）**的 LZMA 压缩体；容器中的 rootfs 是完整 SquashFS。
把官方包整包写 Flash 一定错误——必须拆出 kernel/rootfs 再按槽几何拼槽镜像并重算槽头。

## 3. 逐包技术数据

```text
版本   u-boot 版本串（解压 md5）                               FIT totalsize  rootfs bytes_used
1.0.12 U-Boot 2016.01 (Dec 28 2023 12:39:19) / 4ae4df01…       0x27a034       0xaadfda (1390 inodes)
1.0.18 U-Boot 2016.01 (Jun 08 2023 18:06:09) / a428942b…       0x285e10       0xba51dc (1421 inodes)
1.0.10 U-Boot 2016.01 (Apr 15 2024 10:09:58) / fa019fc0…       0x278ba8       0xa817c6
2.0.2  U-Boot 2016.01 (Dec 04 2024 17:42:55) / 442955ce…       0x2859f8       0xbae8a5
2.1.2  U-Boot 2016.01 (Dec 04 2024 16:23:04) / 26e1c404…       0x2859c0       0xbc0d41
```

完整 u-boot 解压 md5：

```text
1.0.12  4ae4df017ec73002ccfd69eff0c681b4
1.0.18  a428942bb19166d83a9cca6194e4dd19
1.0.10  fa019fc052acdac3ee220b5f231880e8
2.0.2   442955cea38dcd0e42a632927ab9a1a2
2.1.2   26e1c4048610de8d373d717043a634c0
```

- 所有包内核都是 Linux 4.4.60 arm32 QSDK；rootfs 都是 SquashFS 4.0 / xz / 256 KiB；都含 NSS 栈
  （`qca-nss-drv.ko`、`qca-nss-dp`、`ecm`、`rtl8367sc_gsw.ko`、`qca-ssdk`、`qca-nss0-retail.bin`）和
  `IPQ5018/bdwlan.b10`、`qcn6122/bdwlan.b50`。
- 1.0.12 基线 rootfs mkfs 时间 2023-12-28；1.0.18 为 2023-06-08；1.0.10 为 2024-04-15；2.0.2/2.1.2 为 2024-12-04。
- 1.0.18 的 FIT 内 `kernel@1` 长度 2,467,798 B，LZMA 解压后约 6.88 MB；1.0.12 `kernel@1` 长度 2,419,194 B。

## 4. OEM 分支与 `oem.xml`

| 版本 | `oem.xml` device | prodId |
|---|---|---|
| 1.0.12（三台 scv1） | `WTA301scv1` | `0x30101151` |
| 1.0.18 | `WTA301v1` | `0x30101141` |
| 1.0.10 | `WTA301v1` | `0x30101041` |
| 2.0.2 | `WTA301v1` | `0x30101041` |
| 2.1.2 | `WTA301v1` | `0x30101071` |

`custom_model.xml` 与 OEM 配置差异：

- `custom_model`：1.0.12 = `wta301scv1`；1.0.18 / 1.0.10 / 2.0.2 = `wta301e3tyv1`；2.1.2 = `wta301shv1`。
- 1.0.12：`oem.xml` 无 `facIp`；reboot/reset/upgrade 超时 45/50/125。
- 1.0.18：新增 `facIp=192.168.2.1`、`facMask`、`etherPortLayout`、`wanPort*`、`smbCloud*`；超时 105/110/185。
- 1.0.10：超时 45/50/125；无 `facIp`。
- 2.0.2 / 2.1.2：`facIp=192.168.2.1`；超时 105/110/185。

- 三台实机 `oem.xml` 的 `prodId=0x30101151`，4 个官方包没有一个等于它。官方 Web 升级器（`dms`）会做
  productId/PN/HwID 校验，所以这 4 个包在官方 Web 都会被拒。
- 1.0.18 相对 1.0.12 在 `oem.xml` 中只新增/改动了上表这些字段，`fullName/modelName/modelVer/domainName/oemId` 一致：

```text
prodId: 0x30101151 → 0x30101141
rebootTime/resetTime/upgradeTime: 45/50/125 → 105/110/185
only in 1.0.18: etherPortLayout, facIp=192.168.2.1, facMask,
                smbCloudSefDomain, smbCloudSrvDomain,
                wanPortIndexList, wanPortRateDescList, wanPortRateList
only in 1.0.12: (无)
```

- `custom_model.xml` 里各包 `hwVersion=1.1`、`cpuModel=IPQ0509`；实际硬件是 IPQ5018（`oem.xml` 的 cpuModel 与实机 SoC 名称不一致是原厂写法/料号差异）。

## 5. DTB 矩阵（决定兼容性的核心）

每个 kernel FIT 含 3 个 FDT：`fdt@mp03.3`、`fdt@mp03.1`、`fdt@mp02.1`，`default=config@mp02.1`。
实际运行的是 `config@mp03.1`（原厂二级 u-boot 按板型选，不是 FIT default）。

| 节点 | A 组：1.0.12 scv1 / 1.0.18 | B 组：1.0.10 / 2.0.2 / 2.1.2 |
|---|---|---|
| `fdt@mp03.3` | `2b963921f063` | `2b963921f063`（各组相同） |
| `fdt@mp03.1` | `41c65dea7125` | `7b5f60d9818c` |
| `fdt@mp02.1` | `3dfa08fa5913` | `a82f281822e4` |

完整 md5：

```text
MP03.3（全部相同） 2b963921f0630a2363a4b12d054e4a81
A 组 MP03.1        41c65dea7125798c3ad273f2d1136e41
A 组 MP02.1        3dfa08fa59137b3b2ffd00561895dbf1
B 组 MP03.1        7b5f60d9818c248995c55ac33bf44f85
B 组 MP02.1        a82f281822e4ddd9f808e967e9bb0e04
```

- **1.0.18 的 3 个 DTB 与 1.0.12 逐字节相同**，是唯一与三台 scv1 硬件描述匹配的官方包。
- 1.0.10 / 2.0.2 / 2.1.2 的 DTB 彼此一致，但属于另一套板型配置。

### 5.1 scv1 `MP03.1` 与 2.0.2 `MP02.1` 的主要差异

2.0.2 三个 DTB 都不同于 scv1；其中 `MP02.1` 与实机功能骨架最接近，但仍有 GPIO/PHY 等差异：

| 项目 | 实机 1.0.12 MP03.1 | 2.0.2 MP02.1 |
|---|---|---|
| 根 model | `...IPQ5018/AP-MP03.1` | `...IPQ5018/AP-MP02.1` |
| switch-reset-gpio | GPIO29 | GPIO26 |
| WPS / Reset 键 | GPIO31 / GPIO32 | GPIO17 / GPIO20 |
| PHY reset（mdio@90000） | GPIO39 | 无该属性 |
| PHY 节点 | phy@0..3（reg 0..3） | 仅 phy@0（reg 4） |
| UART pinctrl | GPIO20/21（uart0） | GPIO28/29（uart1） |
| `q6_mem_regions` | `0x4500000`（含第二颗 QCN6122 预留） | `0x3400000`（仅一套） |
| 额外 pinctrl | 无 btss/audio | `btss_pins`（GPIO4–7）、audio、I2C 改动 |
| switch LED 极性 | low | high |

而 2.0.2 的 `MP03.1`（u-boot 实际会选中的）错配更严重：`wifi1` disabled、wifi board_id `0x24`、仅 userpd1、
QCN9000 PCIe 开启、switch-reset GPIO27、WPS/Reset 23/24、无 mesh LED 19、reserved-memory 仅两块。
因此 **2.0.2 原包不能直接刷 scv1**；要适配需替换 FIT 的 `fdt@mp03.1` 并重算 FIT hash（本次未做）。

### 5.2 其他 DTB 观察

- `MP03.3` 在所有 5 个固件中唯一，特征是 `wifi3@f00000` ok、board_id 0x23/0x60（另一板型），不是 scv1。
- 1.0.12 的 `MP02.1` 也不是实机板型：双 QCN6122 都 ok、userpd3、dp1+dp2、macmode 0x0f、WPS34/LED30；
  它只是旧分析报告误当作“实机 A 套”的节点。

### 5.3 全部 DTB 硬件配置速查（5 种）

从 4 个官方包 + 1.0.12 备份里共能解出 5 个**互不相同**的 DTB（MP03.3 在两组里完全相同）。它们代表固件覆盖的
板级硬件配置，不等于零售型号数；具体市售硬件批次/料号无法仅凭这些包给出完整总数。三台实机只验证了
`A-MP03.1` 这一种。

- **`A-MP03.1`**（1.0.12/1.0.18；三台实机）：wifi 0x10 + 单 QCN6122 0x50；单 dp；switch-reset GPIO29；
  macmode 0x0c；PHY reset GPIO39；4 个 PHY 节点；WPS31/Reset32/LED19。
- **`A-MP02.1`**（1.0.12/1.0.18）：双 QCN6122（wifi1 0x90 + wifi2 0x50 均 ok，userpd3）；dp1+dp2；
  macmode 0x0f；无 rtl-instace；PHY reset GPIO26；仅 1 个 PHY 节点；WPS34/LED30。
- **`A-MP03.3`**（全部固件）：QCN6122 0x60 + QCN9000（wifi3@f00000 ok，PCIe）；userpd1/2；dp1+dp2；
  macmode 0x0f；q6 region 0x3000000；有 qcn9000 PCIe 预留。
- **`B-MP03.1`**（1.0.10/2.0.2/2.1.2）：QCN6122 wifi1 disabled；QCN9000 wifi3 ok；wifi board_id 0x24；
  userpd1；单 dp；switch-reset GPIO27；macmode 0x0c；PHY reset GPIO39；4 个 PHY 节点；WPS23/Reset24；
  无 q6_mem_regions。
- **`B-MP02.1`**（1.0.10/2.0.2/2.1.2）：wifi 0x10 + 单 QCN6122 0x50；userpd1/2；单 dp；switch-reset GPIO26；
  macmode 0x0c；无 PHY reset；仅 1 个 PHY 节点；WPS17/Reset20/LED19；q6 region 0x3400000。

注意：

- 这些配置描述的是 DTB 里的硬件连接/使能（无线组合、GMAC 数、交换复位脚、PHY 节点、按键等），
  不能单凭一个属性就下结论“某种零售硬件一定存在/不存在”，但足以说明 **WTA301 不是单一硬件**。
- `oem.xml`/`custom_model.xml` 中的 `WTA301scv1`、`WTA301v1`、`wta301e3tyv1`、`wta301e3tymesh3v1`、`wta301shv1`
  是运营商/项目定制与软件分支，**不是硬件型号**；`cpuModel=IPQ0509` 在全部包里都写同样值，也不能用来区分硬件。
- 社区常说的“1.1 单/双屏蔽罩、IPQ0509/IPQ0518”等属于硬件批次/版本传闻；本档案能证实的是上述 5 种 DTB 配置
  以及三台实机属于 `A-MP03.1`（IPQ5018 + 单 QCN6122 + RTL8367S + 单 GMAC）。

## 6. 1.0.18 专题

### 6.1 与 1.0.12 的主要差异

| 项目 | 1.0.12 scv1 | 1.0.18 |
|---|---|---|
| 分支 | `WTA301scv1` / `0x30101151` | `WTA301v1` / `0x30101141` |
| 构建日期 | 2023-12-28（231228） | 2023-06-08（230608，更早） |
| 默认管理 IP | 无 `facIp`（实机由配置决定） | `oem.xml` 写 `facIp=192.168.2.1` |
| rootfs 文件 | 1390 inodes，used `0xaadfda` | 1421 inodes，used `0xba51dc`（12,210,652 B） |
| 文件变化 | 基线 | 337 个文件不同，另有 63 个仅 1.0.12、99 个仅 1.0.18 的条目（`diff -rq`） |
| 内核模块 | 34 个 `.ko` | 42 个 `.ko` |
| 插件 | 12 个，2020–2021，含 `wds` | 13 个，2022，含 `multiband_wds` 1.1.8、`wired_extender` 1.0.10 |
| NSS 固件 | `qca-nss0-retail.bin` md5 `1010192e…` | md5 `0a0d05f0…` |
| u-boot（包内） | 2023-12-28 / `4ae4df01…` | 2023-06-08 / `a428942b…`（更老，不刷它） |
| DTB | A 组 | A 组（3 个完全相同） |

### 6.2 1.0.18 根文件系统差异分布

```text
diff -rq 1.0.12 1.0.18：
Files differ 337（bin 59, conf 14, ctcap 9, etc 15, ini 2, ipks 3, lib 32, sbin 19, usr 167, web 17）
Only in 1.0.12：63 项（插件 10 个旧版、旧模块 br_guest_mark/iptv_port_detect/port_bind/
                sc_iptv_port_detect/url_redirect/wlan_access_mng_notify、旧 iptables 插件等）
Only in 1.0.18：99 项（新插件 2 个、新模块 8 个、新脚本 telnet_check.sh/eos_enable.sh、
                新配置模板等）
```

新增/删除的内核模块（`lib/modules/4.4.60`）：

```text
仅 1.0.18：br_ap_iptv, br_arp_defense, br_dhcp_filter, br_dhcpv6_filter, br_nd_filter,
           br_router_iptv, br_storm_control, front_vlan_filter, k_capwap, k_eventMngt,
           k_mwan_load_balance, k_wlan_assoc_info, wportal ...
仅 1.0.12：br_guest_mark, iptv_port_detect, port_bind, sc_iptv_port_detect,
           url_redirect, wlan_access_mng_notify ...
```

`/etc/modules.d/` 新增：`19-k_eventMngt`、`19-k_wlan_assoc_info`、`99-k_mwan_load_balance`；
去掉 `80-url_redirect`。

插件清单（文件名 `data/plugin/`）：

```text
1.0.12（12 个）：
ddns 1.0.8, dmz 1.0.6, guest_network 1.0.10, ip_mac_bind 1.0.10, permission 1.0.6,
reboot_timer 1.0.6, virtual_server 1.0.6, wds 1.0.0, wlan_access 1.0.10,
wlan_isolate 1.0.6, wlan_power 1.0.6, wlan_timer_switch 1.0.6

1.0.18（13 个）：
ddns 1.0.12, dmz 1.0.12, guest_network 1.1.4, ip_mac_bind 1.0.16,
multiband_wds 1.1.8, permission 1.0.8, reboot_timer 1.0.6, virtual_server 1.0.14,
wired_extender 1.0.10, wlan_access 1.1.6, wlan_isolate 1.0.6,
wlan_power 1.1.2, wlan_timer_switch 1.1.2
```

### 6.3 “支持易展 2.0”的证据

1.0.18 `bin/dms` 中有 1.0.12 没有的字符串：

```text
New re is mesh2.0 device, do not send joinRequest for it!
error code CW_ERROR_MESH2_QUIT
error code CW_ERROR_MESH2_REJECT
get mesh2 join type failed
```

1.0.12 的 `dms` 中没有这些字符串；加上插件差异（`multiband_wds`、`wired_extender`），
可以认为“1.0.18 属于带易展/Mesh 2.0 逻辑的分支”。但以下仍未知：

- 1.0.18 节点与 1.0.12 节点能否混合组网（可能三台都要升 1.0.18）；
- 1.0.18 的 `WTA301v1` 用户态在 scv1 的 `factory_info`/prodId 下是否正常；
- 新 NSS 固件（`0a0d05f0…`）在 RTL8367S 单 QCN6122 上的实际性能/稳定性；
- 现有 1.0.12 overlay 被 1.0.18 继续挂载时的配置兼容性。

### 6.4 rootfs 体积限制

1.0.18 rootfs `bytes_used=0xba51dc`（12,210,652 B），距 12 MiB 槽上限（12,582,912 B）约 372 KB 余量。
用 `mksquashfs 4.6.1` 加入 dropbear 重压缩后为 12,685,312 B，超出槽上限 102,400 B。
因此 1.0.18 实验镜像采用**原样官方 rootfs**，未改内容；SSH 访问依赖现有 overlay。

## 7. 官方 Web 升级器（`dms`）的校验

从 1.0.12 `bin/dms` 的字符串/逻辑确认存在：

```text
flashCheckRsaSign / rsaVerifySignByBase64EncodePublicKeyBlob
Check product id failed. / Check pn failed. / Check firmware version error:%d
Rsa sign check error. / Rsa sign check pass.
checkHwID / firmware support my HwID
```

- `conf/flash_sign_pk.pem` 为 148 字节的 Microsoft `PUBLICKEYBLOB`：类型 RSA1、bitlen=1024、pubexp=65537；
  私钥不在设备里。`conf/priv-key.pem` 是 512-bit 设备身份密钥，不是固件签名私钥。
- 结论：官方 Web 升级和原厂 failsafe 都要求 TP RSA-1024 签名 + productId/PN/HwID 匹配。
  **自编/官改包不可能从官方 Web 升级**；“免拆刷机”只能靠已 root 系统内的 mtd 或 TTL u-boot 写非活跃槽。

## 8. 兼容性结论

| 目标 | 结论 | 关键依据 |
|---|---|---|
| 三台 scv1 原厂 1.0.12 | 基准 | 运行中；kernel/rootfs/u-boot 三台逐字节一致 |
| 1.0.18 原样 kernel+rootfs → 非活跃槽 | 引导链可行（修正槽头后）；业务层待验证 | DTB 完全相同；FIT/分区/cmdline 相同；OEM/插件/NSS 固件不同 |
| 1.0.10 / 2.0.2 / 2.1.2 原包 | 不可直接用于 scv1 | DTB 为 B 组；MP03.1 错配；MP02.1 有 GPIO/PHY 等差异 |
| 2.0.x + 适配 DTB | 理论可行，未构建 | 需替换 `fdt@mp03.1` 并重算 FIT hash，验证模块兼容 |
| 官方 Web 刷自编/官改包 | 不可能 | RSA-1024 + productId/PN/HwID |

数据来源：`firmware/` 的 4 个官方包拆包结果、1.0.12 备份、`tools/firmware_inspect.py` 输出、各包 rootfs 的
`conf/oem.xml` 与 `etc/build_info.conf`。未验证项见 [`07-evidence-index.md`](07-evidence-index.md)。
