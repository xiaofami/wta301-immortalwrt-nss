# 01 硬件型号与实机只读调查

日期：2026-12-25。来源：三台设备的只读诊断（未写 mtd、未重启、未改配置）、原厂 1.0.12 备份、同型号公开资料交叉核对。

> 公开文档中对设备唯一标识做了脱敏：MAC 只保留前 3 字节，SN 不列出，管理地址最后一段用通配符。原始值保存在私有调查记录中。

## 1. 设备与角色

三台设备同型号、同固件、同硬件配置，角色分别为：

| 角色 | 位置说明 | 启动槽（`boot_flag`） | 硬件/固件一致性 |
|---|---|---|---|
| `master` | 主节点 / CAP | `02`（高槽活跃） | 与 r1/r2 完全一致 |
| `r1` | 从节点 1 / RE | `01`（低槽活跃） | 同上 |
| `r2` | 从节点 2 / RE | `02`（高槽活跃） | 同上 |

它们的共同信息：

| 项目 | 值 |
|---|---|
| 型号 / 分支 | TP-Link WTA301，设备名 `WTA301scv1`（电信定制，`domainName=router.ctc`，管理域 `router.ctc`） |
| 硬件版本 | 1.1（`custom_model.xml` 写 `hwVersion=1.1`、`cpuModel=IPQ0509`；实际 SoC 为高通 IPQ5018） |
| 当前固件 | **1.0.12 Build 231228 Rel.45413n**；`SYS_SOFTWARE_REVISION=0x5001000C` |
| 内核 | `Linux (none) 4.4.60 #1 SMP PREEMPT Thu Dec 28 12:53:19 CST 2023 armv7l` |
| 构建主机串 | `jenkins@wlcilnx1`，GCC `OpenWrt GCC 5.2.0 6cc8228f…`，QSDK 厂商内核 |
| 运行设备树 | `Qualcomm Technologies, Inc. IPQ5018/AP-MP03.1`，`compatible="qcom,ipq5018-mp03.1 qcom,ipq5018"` |
| CPU | 2 核 ARMv7（Cortex-A53 part `0x801`），特性含 vfpv3/vfpv4/neon；系统以 32 位 `armv7l` 运行 |
| 内存 | 物理 256 MiB（DT `/memory` 写 512 MiB，u-boot fixup 为 `0x10000000`；`MemTotal: 165876 kB`） |
| 闪存 | 128 MiB SPI-NAND（逻辑地址 0x0–0x8000000，擦除块 128 KiB） |
| 管理地址 | 三台在同一局域网，地址脱敏为 `10.89.2.25*` |
| 登录面 | 研究时三台已有持久化 root（SSH 22 + telnet 23），root 口令不在本仓库公开 |

## 2. 硬件构成（原厂 DT + 实测）

### 2.1 SoC 与无线

- **IPQ5018**：双核 ARMv7（Cortex-A53 32 位模式），集成 2.4 GHz Wi-Fi（`wifi@c000000`，`board_id=0x10`）以及 NSS/交换相关控制器。
- **QCN6122**：5 GHz Wi-Fi 协处理器，**只有一颗**。实机运行 DT 中 `wifi1@c000000` 为 ok（`board_id=0x50`），
  `wifi2@c000000` 为 disabled，`wifi3/wifi4` disabled；`q6v5_wcss_userpd3` 不存在，只有 `userpd1`、`userpd2`。
- 实机无线接口：`phy#0` 2.4 GHz + `phy#1` 5 GHz 各一路，无 `phy#2`。
  - 2.4 GHz 上有 `wifi0`/`ath0`/`guest0`/`mssid_10`/`mssid_20`/`wifi50`/`bhap0`/`wdscli0`；
  - 5 GHz 上有 `wifi1`/`ath1`/`guest1`/`mssid_11`/`mssid_21`/`wifi51`/`bhap1`/`wdscli1`；
  - 研究时 master 的 5 GHz 配置为 160 MHz（center1 5250 MHz）、2.4 GHz 为 40 MHz。
- 校准数据：`/lib/firmware/qcn6122/` 只有 `caldata_1.bin`（无 `caldata_2.bin`），IPQ5018 与 QCN6122 各有一份校准；
  r1 的 ART 解包后 qcn6122 第二份校准区（偏移 311296）全 0，进一步印证只有一颗 QCN6122。
- DT 中仍保留 `q6_qcn6122_data2`、`m3_dump_qcn6122_2`、`q6_qcn6122_etr_2` 三块第二颗 QCN6122 的预留内存
  （单颗硬件上多余但无害）。

### 2.2 交换与以太网

- 物理以太网只有 **一个 GMAC**：`eth0`（`soc/dp`，`qcom,nss-dp`，`qcom,id=2`、`qcom,mactype=2`、`reg=0x39d00000`、`phy-mode=sgmii`）。
  `eth0.1`~`eth0.6` VLAN、`br-lan` 以及 `eth0.6_itv`（master 上观察到）都建立在这个 GMAC 上；没有 eth1/wan 等独立 GMAC。
- **RTL8367S 交换机**（原厂驱动 `rtl8367sc_gsw.ko`，family C）通过 SGMII 接到 GMAC，4 LAN + 1 WAN 端口由交换机扩展。
  实机 DT：`soc/rtl-instace`（`compatible="qualcomm,rtk-gsw"`，status ok，`switch-reset-gpio`=GPIO29），
  `ess-switch@0x39c00000` 的 `switch_mac_mode=0x0c`、`device_id=0`、无 `phy-reset-gpio`；
  `qcom,port_phyinfo` 的 `port@1` 为 `forced-speed=0x9c4`（2500）、`forced-duplex=1`，即 CPU 口标称 2.5 Gbps SGMII。
- `mdio@90000` 带 `phy-reset-gpio`=GPIO39；`ether-phy@0..3`（reg 0..3）在该总线上；`mdio@88000` 的 `phy@0 reg=7` 是内部 GE PHY。
- 研究时 dmesg 启动段已滚出，无法从日志回放初始化顺序；从 `/sys/module` 确认 `rtl8367sc_gsw` 已加载并由 `qca_nss_dp` 持有，
  `qca_ssdk`、`qca_nss_dp`、`umac`/`qca_nss_drv` 均在场。**没有逐口物理插拔测速**，4 LAN + 1 WAN 端口对应关系依据 DTS/驱动。

### 2.3 GPIO、按键、LED、串口

实机 1.0.12 MP03.1 的 pinctrl/按键/LED 定义（三台一致）：

| 功能 | GPIO / 引脚 | 备注 |
|---|---|---|
| WPS 按键 | `wps_button` = GPIO31 | 无 Linux `gpio_keys` 节点，按钮由用户态/私有脚本管理 |
| Reset 按键 | `reset_button` = GPIO32 | 同上 |
| Mesh/系统 LED | `mesh_led_pin` = GPIO19 | DT 中唯一的 LED 相关 pinctrl；`/sys/class/leds` 为空 |
| 交换机复位 | `rtl-instace switch-reset-gpio` = GPIO29（phandle 6, flags 0） | 原厂由驱动/引导释放，不能复用为 UART |
| PHY 复位 | `mdio@90000 phy-reset-gpio` = GPIO39（0x27） | flags 0 |
| 调试串口 | `blsp0_uart_pins` = GPIO20/21（`blsp0_uart0`，ttyMSM0） | 115200 8n8，console=ttyMSM0,115200n8 |
| NAND | `qspi_nand_pins` | QPIC SPI-NAND |
| MDIO 引脚 | GPIO36/37 | 原厂 `mdio_pinmux` |

- 原厂 1.0.12 的 MP03.1 DTB 里**没有 `gpio_keys`、也没有 `leds` 节点**；`/sys/class/leds`、`/sys/class/input` 为空。
  所以按键/LED 的行为不能按 Linux 标准输入/leds 子系统推断；也解释了为什么 OpenWrt 主线 DTS 需要额外处理。
- 实机运行 DT 与本地 1.0.12 FIT 的 `fdt@mp03.1` 对比：393 项硬件相关属性完全一致；唯一差异是 `/memory/reg`
  （DTB 内 512 MiB，u-boot 运行期 fixup 成 256 MiB）。所以三台确实运行 `config@mp03.1`。
- 之前公开资料中 HeRockOne 的板级 DTS 用的是另一套 GPIO（UART 28/29、Reset 20、WPS 17、switch-reset 26 等），
  与这三台 scv1 不一致，不能直接照搬（详见 `docs/06-immortalwrt-postmortem.md`）。

### 2.4 存储与分区布局

原厂 RedBoot/TP 分区表在物理闪存上的槽位地址：

| 用途 | 低槽 = image_1（B 槽） | 高槽 = image_2（A 槽） | 大小 |
|---|---|---|---|
| 二级 u-boot | `0x0700000` | `0x4700000` | `0x40000`（256 KiB） |
| TP 槽头 tphdr | `0x0800000` | `0x4800000` | `0x20000`（128 KiB） |
| kernel（FIT） | `0x0880000` | `0x4880000` | `0x400000`（4 MiB，可声明到 0x740000） |
| rootfs（SquashFS） | `0x0FC0000` | `0x4FC0000` | `0xC00000`（12 MiB） |
| rootfs_data 共享数据区 | `0x6A00000` 起 | 同左 | `0x1600000`（22 MiB，UBI） |
| `boot_flag` | `0x4000000` | 同左 | `0x20000`（128 KiB，两槽共用） |

固定原始分区（原厂 `/proc/mtd` 15+2 项）：

| 编号 | 名称 | 大小 | 说明 |
|---|---|---|---|
| mtd0 | `factory_boot` | `0x3c0000` | 一级引导（含双镜像校验、Web failsafe）；内含 32 位 U-Boot ELF（加载地址 `0x4a920000`） |
| mtd1 | `factory_info` | `0x20000` | **逐台唯一**：设备 MAC/SN/密钥/PN 等 |
| mtd2 | `art` | `0x20000` | **逐台唯一**：Wi-Fi 校准（IPQ5018 + QCN6122） |
| mtd3 | `config` | `0x200000` | 出厂/用户配置（UBI，挂到 `ubi.mtd=3`） |
| mtd4 | `normal_boot` | `0x40000` | 活跃槽二级 u-boot（LZMA 压缩，解压 372,268 B） |
| mtd5 | `kernel` | `0x400000` | 活跃槽 kernel FIT |
| mtd6 | `rootfs` | `0xc00000` | 活跃槽 rootfs SquashFS |
| mtd7 | `rootfs_data` | `0x1600000` | 共享 persistent overlay（UBI；`ubi.mtd=7`） |
| mtd8 | `firmware` | `0x2620000` | 活跃槽聚合区（tphdr+kernel+rootfs 及后部数据） |
| mtd9 | `normal_boot_bak` | `0x40000` | 非活跃槽二级 u-boot |
| mtd10 | `kernel_bak` | `0x400000` | 非活跃槽 kernel |
| mtd11 | `rootfs_bak` | `0xc00000` | 非活跃槽 rootfs |
| mtd12 | `rootfs_data_bak` | `0x1600000` | 与 mtd7 物理同一区域（别名） |
| mtd13 | `firmware_bak` | `0x2620000` | 非活跃槽聚合区（写入目标） |
| mtd14 | `boot_flag` | `0x20000` | 启动槽标志 |
| mtd15/16 | `0`（UBI 卷） | `0x139e000` / `0x3e000` | UBI 卷 `config`/`rootfs_data` 在虚拟 MTD 上的投影 |

**重要：`/proc/mtd` 的活动槽命名规则**

三台启动槽不同，但三台的 `/proc/mtd` 名称列表完全相同：`mtd4 normal_boot`、`mtd5 kernel`、`mtd6 rootfs`、
`mtd8 firmware`、`mtd9..13 *_bak`。备份文件反推表明这些编号/名称是**按当前活跃槽摆放**的：

- r1（`boot_flag=01`，低槽物理活跃）：`mtd8` 头是低槽几何 `0x0800000`，`mtd5/6` 是 1.0.12 Dec-2023 内容；
  `mtd13` 头是高槽几何 `0x4800000`，`mtd10/11` 是 2 月版 1.0.8 内容。
- master/r2（`boot_flag=02`，高槽物理活跃）：`mtd8` 头是高槽几何 `0x4800000`，`mtd5/6` 是 1.0.12 内容；
  `mtd13` 头是低槽几何 `0x0800000`，`mtd10/11` 是 1.0.8 内容。

内核 1.0.12 与 1.0.18 都含字符串 `Booting from image_1(partition table)` / `Booting from image_2(partition table)`
以及同名分区表，说明内核启动时按当前槽选分区表，从而让 `root=/dev/mtdblock6` 始终指向活跃槽 rootfs。
因此：

1. 判断物理槽位要按**物理偏移**或 `boot_flag`，不能只看 `mtdX` 或 `_bak` 名字；
2. 写非活跃槽时，用 mtd13（聚合区）或 mtd10/11/13 组合，不要碰活跃槽 mtd4/5/6/8；
3. 槽头模板必须取**目标非活跃槽自己的头**（对 r1 是 mtd13 的高槽头；对 master/r2 是 mtd13 的低槽头）。

### 2.5 软件栈与用户态 ABI

- 固件是老的 OpenWrt Chaos Calmer 15.05.1 派生 + TP-Link/QSDK 私有组件：`/etc/rc.common` + `/etc/rc.d/S*`，
  **没有 procd、没有 uci**；init 为 busybox 1.19.4。
- 用户态为 **32 位 ARM EABI5 soft-float（armel）**，musl **1.1.16**，`/lib/ld-musl-arm.so.1`；内核 4.4.60 有 35 个模块。
  不能直接使用 armhf/aarch64 包；LEDE 17.01.7 `arm_arm926ej-s`（同为 musl 1.1.16）的二进制可运行。
- 无线/交换/NSS 栈：
  - `qca-nss-drv.ko`、`qca-nss-ecm`、`qca-nss-dp`、`qca-ssdk`、`rtl8367sc_gsw.ko`（family C）、`umac`；
  - 固件 `lib/firmware/qca-nss0-retail.bin`（1.0.12 md5 `1010192e…`；1.0.18 为 `0a0d05f0…`）；
  - 2.4 GHz `IPQ5018/bdwlan.b10`，5 GHz `qcn6122/bdwlan.b50`，校准由 `read_caldata_to_fs.sh` 从 mtd2 ART 读取。
- 根文件系统：SquashFS 4.0 / xz / 256 KiB block；1.0.12 rootfs `bytes_used=0xaadfda`（11,198,426 B，1390 inodes），
  装入 `0xC00000` 分区；overlay 为 mtd7 上的 UBI 卷（`ubi0_0`，约 15–16 MiB 可用，另有 mtd3 config 卷）。
- 运行 cmdline（三台一致）：
  `console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3 rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122`。
- 软件包构成（1.0.12）：`/data/plugin/` 有 12 个旧版插件（ddns、dmz、guest_network、ip_mac_bind、permission、reboot_timer、
  virtual_server、wds、wlan_access、wlan_isolate、wlan_power、wlan_timer_switch）。无 dropbear；原厂只用 `psh`/telnet；
  研究时三台的 SSH/telnet 来自 overlay 持久化，不在只读 rootfs 中。

## 3. 实机调查方法与局限

- 调查脚本经 SSH stdin 在设备上只读执行，不改配置、不写 mtd、不重启；输出包中包含完整 `device-tree.tar.gz`、
  `/proc/mtd`、`/proc/cmdline`、`iw`、`/sys/class/net`、`/sys/module` 等。
- 已知采集局限：dmesg 启动段已滚出（看不到 Wi-Fi/交换机初始化日志）；`/sys/class/leds` 为空；没有逐口物理插拔；
  采集包里的 `05-wireless.txt` 含 ESSID/周边扫描与密钥，因此原始包不随本仓库分发，本仓库不引用其敏感内容。
- 未实测项：RTL8367S 每个物理口的对应/速率、按键与 LED 的物理行为、NAND 坏块分布、长时间稳定性。
