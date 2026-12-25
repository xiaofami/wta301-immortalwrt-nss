# 09 附录：hexdump、DTB 差异、插件/模块与数据表

本附录收录正文放不下的原始数据，便于独立复核。所有 hexdump 来自三台备份；
公开数据不含逐台唯一的 factory_info/art 内容。

## 1. 槽头 0xd0 字节实测

四个槽头（r1/mtd13 非活跃高、master/mtd13 非活跃低、r1/mtd8 活跃低、master/mtd8 活跃高）的
`0x00..0x47` 完全相同：

```text
0000: 00 00 01 00 55 aa 9d d1 a8 c8 83 31 c9 69 fb bf
0010: bc f0 d4 32 70 c7 aa 55 41 08 00 00 41 08 00 00
0020: 00 00 00 00 00 00 00 09 00 00 00 00 00 3c 00 00
0030: 00 40 00 00 00 02 00 00 00 48 00 00 00 02 00 00
0040: 00 50 00 00 00 20 00 00
```

`0x70..0x8f` 四个也都是全 0；`0x48..0x6f`、`0x90..0xcf` 如下。

### 1.1 r1 mtd13（非活跃高槽，模板）

```text
0048: 04 70 00 00 00 04 00 00 04 80 00 00 00 02 00 00
0058: 04 88 00 00 00 40 00 00 04 fc 00 00 00 c0 00 00
0068: 06 a0 00 00 01 60 00 00 00 00 00 00 00 00 00 00
0090: 6a 77 85 10 5b 00 d3 2e bf 17 4f 09 5e a5 1f 32
00a0: 72 2c 0f 51 e0 06 a5 24 bf 49 de 1e 5d ad 6c aa
00b0: fe f9 01 5e 3e be b9 83 69 b7 7f df 2e 68 0e e3
00c0: 57 54 41 33 30 31 56 31 00 00 00 00 00 00 00 00
```

### 1.2 master / r2 mtd13（非活跃低槽，模板）

```text
0048: 00 70 00 00 00 04 00 00 00 80 00 00 00 02 00 00
0058: 00 88 00 00 00 40 00 00 00 fc 00 00 00 c0 00 00
0068: 06 a0 00 00 01 60 00 00 00 00 00 00 00 00 00 00
0090: 6a 77 85 10 5b 00 d3 2e bf 17 4f 09 5e a5 1f 32
00a0: 72 2c 0f 51 e0 06 a5 24 bf 49 de 1e 5d ad 6c aa
00b0: fe f9 01 5e 3e be b9 83 69 b7 7f df 2e 68 0e e3
00c0: 57 54 41 33 30 31 56 31 00 00 00 00 00 00 00 00
```

### 1.3 r1 mtd8（活跃低槽）

```text
0048: 00 70 00 00 00 04 00 00 00 80 00 00 00 02 00 00
0058: 00 88 00 00 00 40 00 00 00 fc 00 00 00 c0 00 00
0068: 06 a0 00 00 01 60 00 00 00 00 00 00 00 00 00 00
0090: f5 6b 29 c9 3d b4 19 2e 44 c7 f0 fc 46 2f ca 5c
00a0: 7f 84 99 21 9e 41 33 98 2c 89 75 f7 c9 fd ce 41
00b0: 65 5a e2 f1 70 52 f2 4a 29 82 b5 53 bf f4 cf eb
00c0: 57 54 41 33 30 31 56 31 00 00 00 00 00 00 00 02
```

### 1.4 master / r2 mtd8（活跃高槽）

```text
0048: 04 70 00 00 00 04 00 00 04 80 00 00 00 02 00 00
0058: 04 88 00 00 00 40 00 00 04 fc 00 00 00 c0 00 00
0068: 06 a0 00 00 01 60 00 00 00 00 00 00 00 00 00 00
0090: f5 6b 29 c9 3d b4 19 2e 44 c7 f0 fc 46 2f ca 5c
00a0: 7f 84 99 21 9e 41 33 98 2c 89 75 f7 c9 fd ce 41
00b0: 65 5a e2 f1 70 52 f2 4a 29 82 b5 53 bf f4 cf eb
00c0: 57 54 41 33 30 31 56 31 00 00 00 00 00 00 00 02
```

观察：

- `0x68..0x6b` 是 `0x06a00000`（900m? 约 106 MiB）与 `0x6c..0x6f` `0x01600000`（22 MiB），与根/overlay 区相关，
  四个头一致，保持不变。
- 活跃槽头 `+0x90=f56b…`、`+0xa0=7f849921…`、`+0xcf=02`；非活跃槽头 `+0x90=6a77…`、`+0xa0=722c0f51…`、`+0xcf=00`。
- 槽头 `0x00..0x47` 四个完全相同，说明这部分不像按槽变化；真正变的只有几何字段、md5 与末尾槽标。

## 2. OEM 字段（`conf/oem.xml`）

```text
版本     device       prodId       fullName/model/modelVer                 domainName  reboot/reset/upgrade
1.0.12   WTA301scv1   0x30101151   TP-LINK Wireless Router WTA301 / 1.1     router.ctc  45 / 50 / 125
1.0.18   WTA301v1     0x30101141   同上                                     router.ctc  105 / 110 / 185
1.0.10   WTA301v1     0x30101041   同上                                     router.ctc  45 / 50 / 125
2.0.2    WTA301v1     0x30101041   同上                                     router.ctc  105 / 110 / 185
2.1.2    WTA301v1     0x30101071   同上                                     router.ctc  105 / 110 / 185
```

1.0.12 → 1.0.18 的 `oem.xml` 完整字段差：

```text
only in 1.0.18: etherPortLayout, facIp(192.168.2.1), facMask,
                smbCloudSefDomain, smbCloudSrvDomain,
                wanPortIndexList, wanPortRateDescList, wanPortRateList
changed: prodId 0x30101151→0x30101141；
         rebootTime 45→105；resetTime 50→110；upgradeTime 125→185
only in 1.0.12: 无
```

## 3. 1.0.12 与 1.0.18 rootfs 差异（`diff -rq`）

| 目录 | 不同文件数 | 典型差异 |
|---|---:|---|
| `usr` | 167 | 大量 app/库/插件文件版本更新 |
| `bin` | 59 | `dms`、工具、shell 脚本 |
| `lib` | 32 | 内核模块、无线/NSS 相关文件、库 |
| `sbin` | 19 | 系统工具 |
| `web` | 17 | Web 页面/脚本 |
| `etc` | 15 | init 脚本、modules.d、默认配置 |
| `conf` | 14 | oem/custom_model/模板等 |
| `ctcap` | 9 | 云/管理组件 |
| `ipks` | 3 | 预装 ipk 元数据 |
| `ini` | 2 | 配置 |

仅存在于某版本的条目（按顶层归类的数量）：1.0.12 共 63 项，1.0.18 共 99 项：
其中 `data/plugin` 1.0.12 有 10 个旧文件、1.0.18 有 11 个新文件+2 个新插件（总数 12 vs 13）。
主要新增模块：`br_ap_iptv`、`br_arp_defense`、`br_dhcp_filter`、`br_dhcpv6_filter`、`br_nd_filter`、
`br_router_iptv`、`br_storm_control`、`front_vlan_filter`、`k_capwap`、`k_eventMngt`、`k_mwan_load_balance`、
`k_wlan_assoc_info`、`wportal` 等；删除模块：`br_guest_mark`、`iptv_port_detect`、`port_bind`、
`sc_iptv_port_detect`、`url_redirect`、`wlan_access_mng_notify` 等。
`qca-nss0-retail.bin` 是唯一不同的 `lib/firmware/*` 文件（md5 `1010192e…` → `0a0d05f0…`）。

## 4. 1.0.12 vs 2.0.2 MP02.1 的 DTB 重点差异

完整 FDT 属性 diff 会有 phandle/clock id 重编号噪声；去掉这些后与硬件相关的重点差异：

| 项目 | 1.0.12 MP03.1 | 2.0.2 MP02.1 |
|---|---|---|
| model | `.../AP-MP03.1` | `.../AP-MP02.1` |
| compatible | `qcom,ipq5018-mp03.1` | `qcom,ipq5018-mp02.1` |
| switch-reset-gpio | GPIO29 | GPIO26 |
| wps / reset 按键 | GPIO31 / GPIO32 | GPIO17 / GPIO20 |
| mdio PHY reset | GPIO39 | 无该属性 |
| mdio@90000 PHY | phy@0..3（reg 0..3） | 仅 phy@0（reg 4） |
| UART pinmux | blsp0_uart0，GPIO20/21 | blsp0_uart1，GPIO28/29 |
| 多出的 pinctrl | 无 btss/audio | btss_pins(GPIO4–7)、audio、I2C |
| 多出的 reserved | 3 个第二颗 QCN6122 区域（`0x4E400000`、`0x4F300000`、`0x4F400000`） | 无 |
| q6_mem_regions reg | 0x4B000000 + `0x4500000` | 0x4B000000 + `0x3400000` |
| `ess-switch` LED active | low | high |
| wifi2 compatible | `qcom,cnss-qcn9100`（disabled） | `qcom,qcn6122-wifi`（disabled） |

节点数：两边都是 308；只在 1.0.12 有的节点 7 个（3 个 reserved-memory、phy@1/2/3、uart pinctrl 子节点），
只在 2.0.2 有的节点 7 个（uart rx/tx 拆分、btss_pins 及 4 个 mux）。

## 5. 容器头观察到的小版本标志

四个官方包 `0xa0..0xaf` 的前 16 字节：

```text
1.0.18  00 01 00 0d ff f8 00 00 00 00 00 00 00 00 00 00
1.0.10  00 01 00 09 ff 80 00 00 00 00 00 00 00 00 00 00
2.0.2   00 01 00 0e ff fc 00 00 00 00 00 00 00 00 00 00
2.1.2   00 01 00 03 e0 00 00 00 00 00 00 00 00 00 00 00
```

这些字段的确切语义未在官方源码中确认（可能是版本/长度/标志位/签名段描述），仅记录观察，不要依赖它做校验。

1.0.18 与 1.0.10 的 `0xb0..` 之后有数据到约 0x14f（1.0.18）或 0x19f（2.0.2），2.1.2 在 `0xf0` 之后为 0；
`0xb0..0x9f` 与 `0xc0..0x14f` 等区域各包不同，可能包含签名/证书或校验值，未逆向完全。

## 6. mtd0 相关字符串与结构观察

mtd0（0x3c0000）不是单一映像，含多个 ELF 与数据段。本文用到的部分：

```text
文件偏移       内容
0x000000..     12 字节稀疏数据，0x2800 起是 32 位 ELF（entry 0x07001040，加载 0x07000000）
0x160000..     64 位 aarch64 ELF（entry 0x4ac00000，含多个 LOAD 段）
0x260000..     64 位 aarch64 ELF（entry 0x4ad1c000）
0x2c0000..     CDT（44 44 54 00 ...）
0x320000..     32 位 ARM ELF（entry 0x4a920000，程序头 5 个；含双镜像校验/Web failsafe）
```

`0x320000` ELF 里与启动相关的字符串（文件偏移 → 内容）：

```text
0x37e7ef  error: Bad argv for readBootFlag().
0x37e814  error: Reading BootFlag from flash failed.
0x37e840  error: BootFlag in flash don't match magicNumber.
0x37e873  error: BootFlag in flash has invalid bootPriority.
0x37e8cd  BootFlag is written succesfully, bootPriority = %d.
0x37e96b  error: factory info header magic not correct
0x37e9be  verifying %s partition...
0x37e9dd  error: Read BootFlag failed, so set it to default and write to flash.
0x37ea24  Dual image validation, to check image_1 now
0x37ea51  Image_1 check failed, to check image_2 now
0x37ea7d  Dual image validation, image_2 pass. So boot to image_2
0x37eab6  Dual image validation, image_1 pass. So boot to image_1
0x37eaef  Dual image validation, to check image_2 now
0x37eb1c  Image_2 check failed, to check image_1 now
0x37ee50  factory info       0x37ee5d radio data
0x37ee68  kernel and romfs
```

二级 u-boot（mtd4/mtd9 解压）中的关键字符串/地址：

```text
0x4993be42  nand device 0 &&nand read 0x%x 0x%x 0x%x
0x4993be6b  Error in readBootFlag, but still try to boot the default image
0x4993bebe  nand device %d && setenv mtdids ... ubi read ...
0x4993bf7e  bootm 0x%x
0x4993bfa7  Net:    / 0x4993bfaf bootipq / 0x4993bfb7 bootipq from flash device
```

## 7. 分区/寄存器速查

```text
物理槽几何
低槽 image_1：u-boot 0x0700000 | tphdr 0x0800000 | kernel 0x0880000 | rootfs 0x0FC0000
高槽 image_2：u-boot 0x4700000 | tphdr 0x4800000 | kernel 0x4880000 | rootfs 0x4FC0000
boot_flag：0x04000000（前 8 字节）

槽头 md5 来源（实测）
活跃槽 u-boot（压缩体） f56b29c93db4192e44c7f0fc462fca5c（解压 4ae4df01…，Dec 2023）
非活跃槽 u-boot        6a7785105b00d32ebf174f095ea51f32（Feb 2023）
1.0.12 活跃 payload    7f8499219e4133982c8975f7c9fdce41（mtd5‖mtd6）
1.0.12 非活跃旧 payload 722c0f51e006a524bf49de1e5dad6caa（mtd10‖mtd11）
```

## 8. 关键数据校验值（非仓库文件）

见 `07-evidence-index.md` §3.2；成品镜像（rootfs_mod / op_single_*）不在公开仓库。仓库内可校验的文件由
`firmware/SHA256SUMS.txt` 与 `official-mod/tools/SHA256SUMS.txt` 覆盖。
