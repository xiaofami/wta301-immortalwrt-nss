# 01 硬件型号与实机只读调查

日期：2026-12-25。来源：三台设备的只读诊断、原厂 1.0.12 备份、原厂 DTB 与固件拆包。
公开文档对设备唯一标识做了脱敏（MAC 仅前缀、不列 SN、管理地址最后一位通配）。

## 1. 设备与角色

| 角色 | 说明 | `boot_flag` |
|---|---|---|
| `master` | 主节点 / CAP | `02`（高槽活跃） |
| `r1` | 从节点 1 / RE | `01`（低槽活跃） |
| `r2` | 从节点 2 / RE | `02`（高槽活跃） |

三台共同信息（逐条列出，避免宽表格）：

- 型号：TP-Link WTA301；OEM 设备名 `WTA301scv1`；电信定制 `domainName=router.ctc`。
- 硬件版本：1.1（`custom_model.xml`: `hwVersion=1.1`、`cpuModel=IPQ0509`；实际 SoC 是 IPQ5018）。
- 当前固件：1.0.12 Build 231228 Rel.45413n；`SYS_SOFTWARE_REVISION=0x5001000C`。
- 内核：Linux 4.4.60 #1 SMP PREEMPT Thu Dec 28 12:53:19 CST 2023 armv7l。
- 构建环境：`jenkins@wlcilnx1`；OpenWrt GCC 5.2.0 `6cc8228f…`（QSDK 厂商内核）。
- 运行 DT：model `Qualcomm Technologies, Inc. IPQ5018/AP-MP03.1`；
  compatible `qcom,ipq5018-mp03.1 qcom,ipq5018`。
- CPU：2 核 ARMv7（Cortex-A53 part `0x801`），含 neon/vfpv3/vfpv4；32 位用户态。
- 内存：物理 256 MiB（DT 写 512 MiB，u-boot fixup 为 0x10000000；`MemTotal: 165876 kB`）。
- 闪存：128 MiB SPI-NAND，擦除块 128 KiB（`0x20000`）。
- 运行 cmdline：
  `console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3 rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122`。

## 2. SoC 与无线

| 项 | 事实 |
|---|---|
| SoC | 高通 IPQ5018（2× Cortex-A53，32 位运行；含 NSS/交换/2.4G Wi-Fi 控制器） |
| 5G 无线 | 单颗 QCN6122（`wifi1@c000000`，board_id `0x50`，status ok） |
| 2.4G 无线 | IPQ5018 内置（`wifi@c000000`，board_id `0x10`，status ok） |
| 禁用节点 | `wifi2@c000000` disabled；`wifi3@f00000`、`wifi4@f00000` disabled |
| userpd | 仅 `q6v5_wcss_userpd1`、`q6v5_wcss_userpd2`（无 userpd3） |
| 运行期 PHY | `phy#0` 2.4G + `phy#1` 5G 各一路；无 phy#2 |
| 校准 | `/lib/firmware/qcn6122/` 仅 `caldata_1.bin`（无 caldata_2.bin）；IPQ5018 与 QCN6122 各一份 |

- 研究时 master 的 5G 为 160 MHz（center1 5250 MHz）、2.4G 为 40 MHz；三台无线接口名：
  `phy#0` 上 `wifi0/ath0/guest0/mssid_10/mssid_20/wifi50/bhap0/wdscli0`，
  `phy#1` 上 `wifi1/ath1/guest1/mssid_11/mssid_21/wifi51/bhap1/wdscli1`。
- 单 QCN6122 的旁证：r1 的 ART 解包后 qcn6122_1 在偏移 157696 有校准数据，qcn6122_2 在偏移 311296 全 0；
  驱动只加载 2 个无线 PHY；无线固件目录只有一份 QCN6122 caldata。
- DT 仍保留第二颗 QCN6122 的三块 reserved-memory（`q6_qcn6122_data2@4E400000`、
  `m3_dump_qcn6122_2@4F300000`、`q6_qcn6122_etr_2@4F400000`）与 `q6_mem_regions@4B000000` 大小 `0x4500000`；
  单颗硬件下多预留无害，但这是 1.0.12 MP03.1 与 2.0.x 板型不同的一个标志。

## 3. 交换与以太网

| 项 | 值 |
|---|---|
| 物理 GMAC | 仅 `eth0`（`qcom,nss-dp`，`qcom,id=2`，`qcom,mactype=2`，`reg=0x39d00000`，`phy-mode=sgmii`） |
| 交换机 | RTL8367S（family C，原厂驱动 `rtl8367sc_gsw.ko`，绑定 `qualcomm,rtk-gsw`） |
| 交换机复位 | `rtl-instace switch-reset-gpio` = GPIO29（flags 0） |
| PHY 复位 | `mdio@90000 phy-reset-gpio` = GPIO39（flags 0） |
| 交换模式 | `ess-switch`：`switch_mac_mode=0x0c`、`device_id=0`、无 `phy-reset-gpio` |
| 端口配置 | `port@1`：`forced-speed=0x9c4`（2500）、`forced-duplex=1`；`mdio@90000` 下 phy@0..3（reg 0..3） |
| 运行期网络设备 | `eth0`、`eth0.1`~`eth0.6`、`eth0.6_itv`（master 上观察）、`br-lan`、无线 VAP 等 |
| NSS 模块状态 | `rtl8367sc_gsw` 已加载并由 `qca_nss_dp` 持有；`qca_ssdk`、`qca_nss_dp`、`umac`（`qca_nss_drv`）在场 |

说明：4 LAN + 1 WAN 由 RTL8367S 扩展；研究时只读调查未逐口插拔测速，物理口与 VLAN 的对应来自 DT/驱动与现场配置。
`qcom,port_phyinfo` 的 2.5G 强制速率来自原厂 DT；OpenWrt 路线曾因固定 1G SGMII 出现性能/连通性差异（见旧项目复盘）。

## 4. GPIO、按键、LED 与串口

| 功能 | GPIO | 说明 |
|---|---|---|
| WPS 按键 | 31 | pinctrl `wps_button`；无 `gpio_keys` 节点 |
| Reset 按键 | 32 | pinctrl `reset_button`；无 `gpio_keys` 节点 |
| Mesh/系统 LED | 19 | pinctrl `mesh_led_pin`；DT 中唯一明确 LED；`/sys/class/leds` 为空 |
| RTL8367S 复位 | 29 | `rtl-instace/switch-reset-gpio`，不可当 UART 用 |
| MDIO PHY 复位 | 39 | `mdio@90000/phy-reset-gpio` |
| 调试串口 | 20 / 21 | `blsp0_uart_pins` → `blsp0_uart0`（ttyMSM0，115200） |
| MDIO 引脚 | 36 / 37 | 原厂 `mdio_pinmux` 中的 pinctrl |
| SPI-NAND | — | `qspi_nand_pins`；QPIC NAND |

- 实机 `/sys/class/leds`、`/sys/class/input` 为空，`/proc/bus/input/devices` 不存在；按键/LED 由私有脚本/GPIO 控制，
  不能按标准 Linux input/leds 推断，也不代表物理上不存在。
- 实机 `/proc/device-tree` 与本地 1.0.12 FIT 的 `fdt@mp03.1` 对比：393 项白名单硬件属性完全一致；
  唯一差异是 `/memory/reg`（DTB 内 0x40000000+0x20000000，u-boot fixup 为 0x10000000+256 MiB）。

## 5. 存储分区与系统布局

### 5.1 物理槽位

| 区域 | 低槽（image_1） | 高槽（image_2） | 大小 |
|---|---|---|---|
| 二级 u-boot | `0x0700000` | `0x4700000` | `0x40000` |
| 槽头 tphdr | `0x0800000` | `0x4800000` | `0x20000` |
| kernel 区 | `0x0880000` | `0x4880000` | `0x400000` |
| rootfs 区 | `0x0FC0000` | `0x4FC0000` | `0xC00000` |
| 聚合分区 | `0x0800000` 起 `0x2620000` | `0x4800000` 起 `0x2620000` | — |
| `boot_flag` | `0x04000000` | 同左 | `0x20000` |

- 单槽有效镜像长度 `0x13C0000`（`tphdr` + `0x60000` 填充 + kernel 4 MiB + rootfs 12 MiB）；
  槽头 `+0x5c=0x400000`、`+0x64=0xC00000`、`+0x60` 分别指向 kernel、rootfs 区。
- 物理上低槽 rootfs 结束（`0x1bc0000`）到高槽开始（`0x4700000`）之间的空间不属于这两个槽镜像区；
  高槽 rootfs 结束于 `0x5bc0000`。

### 5.2 `/proc/mtd` 逻辑分区

| 编号 | 名称 | 大小 |
|---|---|---|
| mtd0 | `factory_boot` | `0x3c0000` |
| mtd1 | `factory_info` | `0x20000` |
| mtd2 | `art` | `0x20000` |
| mtd3 | `config` | `0x200000` |
| mtd4 | `normal_boot` | `0x40000` |
| mtd5 | `kernel` | `0x400000` |
| mtd6 | `rootfs` | `0xc00000` |
| mtd7 | `rootfs_data` | `0x1600000` |
| mtd8 | `firmware` | `0x2620000` |
| mtd9 | `normal_boot_bak` | `0x40000` |
| mtd10 | `kernel_bak` | `0x400000` |
| mtd11 | `rootfs_bak` | `0xc00000` |
| mtd12 | `rootfs_data_bak` | `0x1600000` |
| mtd13 | `firmware_bak` | `0x2620000` |
| mtd14 | `boot_flag` | `0x20000` |
| mtd15/16 | UBI 卷（`0`） | `0x139e000` / `0x3e000` |

补充：

- mtd10/mtd11 是非活跃槽的旧版（约 1.0.8，2023-02-23）；mtd9 是 2 月版 u-boot。
- mtd7 与 mtd12 指向同一物理区域（22 MiB），挂载为 UBI 卷（`ubi.mtd=7`，rootfs_data）；mtd3 config 也是 UBI（`ubi.mtd=3`）。
- 聚合区 mtd8/mtd13 覆盖各自槽的组成分区（重叠），因此所有分区大小直接相加会超过 128 MiB。

### 5.3 `/proc/mtd` 按活跃槽摆放（重要）

三台设备 `/proc/mtd` 的名称顺序相同，但**物理位置随活跃槽变化**：

| 设备 | `boot_flag` | 物理活跃槽（mtd8 头几何） | 物理非活跃槽（mtd13 头几何） |
|---|---|---|---|
| r1 | `01` | 低槽 `0x0800000` | 高槽 `0x4800000` |
| master / r2 | `02` | 高槽 `0x4800000` | 低槽 `0x0800000` |

- 证据：各台备份的 mtd8 头 `+0x50`、mtd5/6 内容（1.0.12）与 mtd10/11（1.0.8）；以及 1.0.12/1.0.18 内核里的
  `Booting from image_1(partition table)` / `Booting from image_2(partition table)` 字符串与分区表。
- 因此：活跃槽固定对应 `mtd4/5/6/8`，非活跃槽固定对应 `mtd9/10/11/13`；但物理低/高槽要看 `boot_flag`/槽头几何。
- 写非活跃槽选 `/dev/mtd13`；槽头模板取该设备 `mtd13` 的前 0x20000（不能拿另一台活跃槽的 `mtd8` 头）。
- 详细备份数据见 [`05-stock-backups.md`](05-stock-backups.md)。

## 6. 软件栈与用户态

- 系统是 OpenWrt Chaos Calmer 15.05.1 派生 + TP-Link/QSDK 私有组件：`/etc/rc.common` + `/etc/rc.d/S*`，
  **无 procd、无 uci**；init 为 busybox 1.19.4。
- 用户态：32 位 ARM EABI5 **soft-float（armel）**，musl **1.1.16**（`/lib/ld-musl-arm.so.1`）；
  不能直接使用 armhf/aarch64 包。LEDE 17.01.7 `arm_arm926ej-s`（musl 1.1.16）二进制可运行。
- 内核模块：1.0.12 约 34 个 `.ko`；1.0.18 约 42 个。`/etc/modules.d/` 1.0.12 为：

```
30-qca-ssdk-nohnat  30-rtl8367sc  31-qca-nss-dp  32-qca-nss-drv
46-ipt-nathelper-rtsp  46-xt_multiurl  51-qca-nss-drv-pppoe
52-qca-mcs  61-gpio-slp  80-url_redirect  99-map_filter  99-wan_port_detect_hook
```

- NSS/交换/无线组件：`qca-nss-drv.ko`、`qca-nss-ecm`、`qca_nss_dp`、`qca-ssdk`、`rtl8367sc_gsw.ko`、
  `umac`、`lib/firmware/qca-nss0-retail.bin`（1.0.12 md5 `1010192e…`）、`IPQ5018/bdwlan.b10`、`qcn6122/bdwlan.b50`。
- rootfs：SquashFS 4.0 / xz / 256 KiB block；1.0.12 `bytes_used=0xaadfda`（11,198,426 B，1390 inodes），
  8 位 `mkfs_time=2023-12-28`；mtd6 槽 12 MiB。
- overlay：mtd7 UBI（约 15–16 MiB 可用）+ mtd3 config；1.0.12 原厂 rootfs 无 dropbear，只有受限 `psh`/telnet；
  研究时三台的 SSH/telnet 来自 overlay 持久化（不在只读 rootfs 中）。
- `/data/plugin/`：1.0.12 有 12 个旧插件（ddns、dmz、guest_network、ip_mac_bind、permission、reboot_timer、
  virtual_server、wds、wlan_access、wlan_isolate、wlan_power、wlan_timer_switch）。

## 7. 实机只读调查记录（补充）

- 调查方式：SSH 执行只读脚本（不写 mtd、不重启、不改配置）；输出包含 `/proc/mtd`、`/proc/cmdline`、
  `/sys/class/net`、`/sys/module`、`iw dev`、完整 `/proc/device-tree` 打包、以及 `/proc/mtd` 大小等。
- 采集限制与未验证项：
  - dmesg 启动段已滚出，无完整启动/驱动 probe 日志；无 `logread`；
  - `/sys/class/leds` 为空，无 `gpio_keys`/`leds` 节点；按键/LED 物理行为未观察；
  - 未逐口插拔测速、未验证 2.5G SGMII 实际协商；
  - 原始 `05-wireless.txt` 含 ESSID/密钥/周边扫描，未公开、不在本仓库复制；
  - 未读 NAND 坏块/ECC 细节；未测长期稳定性与吞吐。
- 角色映射与设备唯一标识（完整 MAC/SN）只保存在私有调查记录，公开展示 MAC 只保留前 3 字节。

## 8. 关键硬件判断速查

| 判断 | 依据 |
|---|---|
| 三台是 `AP-MP03.1`，不是 MP02.1/MP03.3 | 运行中 DT model/compatible；与 1.0.12 FIT 的 `fdt@mp03.1` 一致 |
| 单颗 QCN6122 | DT `wifi2` disabled；只有 userpd1/2；ART 无第二份 caldata；只有 2 个 phy |
| RTL8367S family C | 加载 `rtl8367sc_gsw.ko`；`rtl-instace` compatible `qualcomm,rtk-gsw` |
| 单 GMAC + 交换芯片 | `/sys/class/net` 只有 eth0（+VLAN/桥）；DT 单 `soc/dp` + `rtl-instace` |
| UART/按键/LED/复位脚 | DT pinctrl/节点值直接读取（GPIO20/21, 31/32, 19, 29, 39） |
| 1.0.18 硬件描述一致但 OEM 不同 | 3 个 DTB 与 1.0.12 逐字节相同；prodId/device 不同（见 02） |
| 2.0.2/2.1.2/1.0.10 不直接通用 | 另一组 DTB（md5 不同，MP03.1 错配） |
