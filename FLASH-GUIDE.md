# WTA301 刷机指南（ImmortalWrt v25.12.2 + IPQ5018 NSS 固件）

> 适用：TP-Link WTA301 scv1（IPQ5018 + 单 QCN6122 + RTL8367S，256 MiB RAM / 128 MiB NAND）。
> 本指南依据三台实机只读调查（`/139/WTA301-backup/onddevice/`）修正：
> **DTS 已按 scv1 适配（UART gpio20/21 `blsp0_uart0`、按键 Reset=gpio32 / WPS=gpio31、
> 系统 LED=gpio19、RTL8367S 复位 gpio29 / PHY 复位 gpio39 保持低电平）；
> FIT 同时带 `config@mp03.1`（默认，原厂 u-boot 选择）与 `config@mp02.1`（kit 兼容）；
> rootfs 已瘦身到 12 MiB 分区以内。**
> ⚠️ 刷机有风险，**首次务必接 TTL 串口兜底**；本指南按「先稳后快」排序。

## 0. 前置检查（三台逐台确认）

每台机器唯一的身份数据是 `mtd1 factory_info`、`mtd2 art`（无线校准），**绝不能跨机混用**：

| 机器 | MAC | 当前 boot_flag | 对应备份目录 | 对应 BDF |
|---|---|---|---|---|
| master | 48:5F:08:39:46:4F | `02`（高槽 stock 活跃） | `master_10.89.2.253_...` | 需用本机 ART 生成 |
| r1 | 04:F9:F8:7C:B6:6F | `01`（低槽 stock 活跃） | `r1_10.89.2.252_...` | ✅ 已由 r1 ART 生成 |
| r2 | 3C:6A:48:87:0C:5D | `02`（高槽 stock 活跃） | `r2_10.89.2.251_...` | 需用本机 ART 生成 |

- **先刷 r1**（flag=01，可直接写高槽），确认通过 TTL/串口与 kit 验证后再动 master/r2。
- master/r2 构建前必须先各自备份 ART 再生成 BDF：

```bash
python3 scripts/gen-bdf.py --art <该机的 mtd2_art.bin> --outdir board/bdf
```

- `board-2.bin` 只是板型/variant 匹配；`12-wta301-caldata` 运行时会从**本机 ART** 提取校准。
  即便如此，仍建议每台用自己 ART 生成的 BDF 构建，避免跨机混用风险。
- 刷前复读当前三台 `boot_flag`（只读：`head -c 16 /dev/mtd14 | hexdump -C`）：
  55 AA 42 46 00 00 00 **01** = 低槽 B；**02** = 高槽 A。**三台值可能已变，以现场为准。**

## 1. 分区与槽位（最容易搞错的部分）

原厂 128 MiB NAND 有两个固件槽，本工程/HeRockOne 均把 **OpenWrt 固定装在高槽 A**：

| 绝对偏移 | 角色 | 说明 |
|---|---|---|
| `0x0000000` | 一级 u-boot (`factory_boot`) | 原厂，**永不写**，TTL 命脉 |
| `0x0400000` / `0x0480000` | factory_info / art | 设备唯一，**永不写** |
| `0x0080000`–`0x1bc0000` | 低槽 B（`normal_boot_bak` / `kernel_bak` / `rootfs_bak`） | 原生 stock 回退槽，**不要只写这里** |
| `0x4700000` | 高槽二级 u-boot (`normal_boot`) | kit 刷写入口 |
| `0x4800000` | 高槽 TP 头 (`tphdr`, 0x20000) | 一级/二级 u-boot 用它校验收槽 |
| `0x4880000` | 高槽内核 `kernel`（声明 0x740000 = 7.25 MiB） | 我们的 FIT 落点 |
| `0x4fc0000` | 高槽 rootfs（0xc00000 = 12 MiB） | 我们的 squashfs 落点 |
| `0x6a00000`–`0x8000000` | 原厂 overlay | 原厂数据 |
| `0x1bc0000`–`0x4000000` | OpenWrt overlay (`rootfs_data3`，UBI 卷 `wta301data`) | 配置/软件包持久化 |
| `0x4000000` | `boot_flag`（第 8 字节 01=B低槽 / 02=A高槽） | 只在需要切槽时经一级 u-boot `setflag` 修改 |

**关键规则（重新核对）：**

1. **kit 的二级 u-boot 先试高槽 A**（`image_2`，`0x4800000` 起），失败才试低槽 B；原厂一级 u-boot 按 `boot_flag` 选择先校验哪个槽，再跳到该槽的二级 u-boot。OpenWrt 镜像（sysupgrade / 本工程 DTS 的 `kernel`/`rootfs` 分区）**固定写高槽 A**。
2. **不能只写低槽 B**：只写低槽不会启动本固件（boot_flag=02 时仍回高槽原厂 stock；且 kit 首先尝试高槽 A）。
3. **r1（boot_flag=01）**：当前运行低槽 B 原厂，高槽 A 是非活动槽 → **可以直接写高槽 A**。
4. **master/r2（boot_flag=02）**：当前运行高槽 A 原厂 → 不能从正在运行的高槽系统内写高槽（同槽擦写会挂）。
   必须：**先切低槽原厂（`boot_flag=01`，在一级 u-boot 串口执行 `setflag --value 1` 后重启）→ 在低槽原厂里写高槽 A → 切回 `boot_flag=02`（`setflag --value 2`）→ 重启进高槽 OpenWrt**。
5. 高槽 A 写入后，低槽 B 原厂镜像（`kernel_bak`/`rootfs_bak`）保持不动，作为回退资产。
6. **overlay/插件空间**：可写 overlay 在 `rootfs_data3`（`0x1bc0000`–`0x4000000`，原始 36.25 MiB），
   是 UBI 卷 **`wta301data`**（UBIFS，autoresize）。首次启动后实际可用约 **27.9 MiB**（`df -h /overlay`），
   配置和后续 `apk` 安装的插件都放这里。**该 UBI 卷必须已存在**：
   - HeRockOne 的完整 web 包/kit 镜像会在安装时一并写入预制的 `ubi_rootfs_data3_wta301data.img`；
   - 若走纯原厂→本固件直刷（路线 B），必须额外把本发布包里的 `ubi_rootfs_data3_wta301data.img`
     写到绝对偏移 `0x1bc0000`（见路线 B），否则启动后没有持久 overlay、无法保存配置/安装插件。
   - 本版 `fstools` 已包含 `fstools_overlay_name` 补丁（`mount_root done()` 与 `factoryreset` 都认
     `wta301data`），不会再出现“每次重启清空 overlay”的问题。

## 2. 两种刷入路径（首次都建议用路线 A，且首次先 r1）

### 路线 A（推荐，TTL/kit，一次性装好引导）

1. **接好 TTL**：3.3V 电平，115200 8N1，GND 共地；确认能打断一级/二级 u-boot。
2. **完整备份**（已有三台备份可跳过，但动手前再核对）：17 个 mtd 的 `dd` 备份 + `md5` 清单。
3. **在一级 u-boot 确认/切换 boot_flag 到 01**（如当前不是 01；**r1 已是 01**）：
   TTL 打断进 `IPQ5018#` 后 `setflag --value 1`、重启，让设备从**低槽 B 原厂**运行。
   （master/r2 必须做这一步；否则后面会拒绝同槽写入或写坏正在运行的系统。）
4. **刷 u-boot kit 到 A、B 两个 u-boot 槽**（一级 `factory_boot` 不动）：
   用 HeRockOne 的 `wta301-uboot-p21c.bin`（md5 `d0ada9f76e4f1aba9b96a559a5220cee`），
   按他的 `deliver/kit` 工具菜单「[3] 只刷 u-boot kit」或 TTL 下 `nand erase/write`
   写 `0x4700000`（A 槽）与 `0x0700000`（B 槽），回读 md5 校验。
5. **写入高槽 A 的 OpenWrt 基础包**：
   - 设备当前从低槽 B 原厂启动时，用 HeRockOne kit 工具菜单「[2] 刷 OpenWrt」上传他的完整 web 包
     （或 TTL/TFTP 写 `0x4800000` 起的高槽区域，含 tphdr），工具会写 A 槽内核/rootfs 并回读校验；
     他的完整包会同时写入 `rootfs_data3`（`0x1bc0000`）的 UBI 卷 `wta301data`，这是后续 overlay 空间；
   - 或使用我们重出的 `sysupgrade.bin` 经 **先安装好的 OpenWrt 系统** 升级（下一步）。
6. **重启**：一级 u-boot 直接校验并进入高槽 A（`boot_flag=02`；如 kit 已刷入两个 u-boot 槽，
   即使暂时为 01，二级 kit 也会先试高槽 A）。若当前 flag=01，建议在确认高槽写入完成后
   用一级 u-boot `setflag --value 2` 切回 02。
7. 确认能进 OpenWrt（LuCI `192.168.1.1`），再刷本工程新固件：
   ```sh
   scp immortalwrt-qualcommax-ipq50xx-tplink_wta301-squashfs-sysupgrade.bin root@192.168.1.1:/tmp/
   ssh root@192.168.1.1 'sysupgrade -n /tmp/immortalwrt-qualcommax-ipq50xx-tplink_wta301-squashfs-sysupgrade.bin'
   ```
   （系统内升级只写高槽 A 的 `kernel`/`rootfs`，不动高槽 tphdr 和 overlay 卷 `wta301data`；
   本工程 `platform_check_image` 会检查 kernel ≤ 0x740000、rootfs ≤ 0xc00000、squashfs magic。）

### 路线 B（免 TTL：原厂 root 系统内写非活动槽）

仅当设备**当前从低槽 B 启动（boot_flag=01）** 时可直接做；master/r2（02）必须先按路线 A
的 TTL 步骤执行 `setflag --value 1` 切到低槽原厂，再执行下面步骤。**不要只写低槽 B。**

1. 原厂无 `mtd`/`nandwrite`，需先通过 root shell 放入静态 `mtd` 工具（`/tmp` 为 tmpfs）。
2. 准备高槽 A 与 overlay 内容（全部离线算好、回读校验）：
   - 内核（FIT，已含 `config@mp03.1` + `config@mp02.1`）≤ 0x740000；
   - rootfs（squashfs）≤ 0xc00000（本工程已瘦身，约 11.2 MiB，见构建产物）；
   - **overlay UBI 卷镜像 `ubi_rootfs_data3_wta301data.img`**（本发布包提供，1,966,080 B，
     md5 `7a8b003252c3cedd75169164374e8dee`）写到绝对偏移 `0x1bc0000`（原始 36.25 MiB 区，首启后
     UBIFS 可用约 27.9 MiB）；**不写它就没有持久 overlay/插件空间**；
   - 高槽 TP 头 `0x4800000` 的 `KERNEL_LEN`/`ROOTFS_LEN`/`+0x90` u-boot md5/`+0xa0` payload md5
     必须与写入内容匹配（**先装 kit 则还要把 A 槽二级 u-boot 写为 kit 并重算 +0x90**）。
   - 建议直接复用 HeRockOne 的打包/刷写工具或本工程发布产物中的完整槽包，**不要手改槽头**。
3. 在低槽原厂 root 中写高槽 A（必须按**绝对偏移**操作，别按 mtd 名字）：
   - u-boot kit → `0x4700000`（若尚未刷）；内核 → `0x4880000`；rootfs → `0x4fc0000`；
   - tphdr → `0x4800000`（`KERNEL_LEN`/`ROOTFS_LEN`/u-boot md5/payload md5 需匹配写入内容）；
   - 原厂 root 无 `mtd`/`nandwrite`，需先放入静态 `mtd` 工具；或直接使用 HeRockOne kit 的
     `flash-op`（它按绝对偏移解析 mtd 并做同槽检查）/ TTL 的 `nand erase + nand write`。
   - ⚠️ **原厂固件与 OpenWrt 下 mtd 编号/命名互为主备**（原厂 `mtd5=kernel@0x880000` 是低槽，
     OpenWrt `mtd5=kernel@0x4880000` 是高槽）；**写错槽会覆盖正在运行或回退的原厂镜像**。
4. 写完后回读 md5 校验；然后切 `boot_flag=02`（一级 u-boot `setflag --value 2` 或按已验证的写 flag 流程），重启进入高槽 OpenWrt。
5. 进入 OpenWrt 后改用 `sysupgrade` 升级后续版本（只写高槽 A 的 kernel/rootfs）。

> ⚠️ 切记：不要写 `factory_boot`（mtd0）、`factory_info`、`art`；不要在运行中的槽上擦写；
> 不要把 `boot_flag` 改错；不要在写入中途断电。一级 u-boot 有双槽校验回退，但只写低槽不会启动本固件。

## 3. 刷后验证清单（逐项打钩）

```sh
cat /etc/openwrt_release
cat /proc/cmdline
cat /sys/class/mtd/mtd5/size     # 0x740000 = 7602176（高槽 kernel 声明）
cat /sys/class/mtd/mtd6/size     # 0xc00000 = 12582912（高槽 rootfs）
# NSS / 交换
lsmod | grep -E 'qca_nss|qca_dwmac|rtl8365|ecm|qca_dsa'
dmesg | grep -iE 'qca-nss|nss|ecm|rtl8365|rtl8367'
cat /sys/kernel/debug/qca-nss-drv/stats/ipv4 | head
# 按键 / LED / 串口（scv1 适配项）
cat /sys/kernel/debug/gpio | grep -E 'gpio(19|29|31|32|39)'
ls /sys/class/leds/                 # 仅 green:system（其他 LED 未确认，不导出）
cat /sys/firmware/devicetree/base/aliases/serial0
# 串口 TTL：应能双向收发（115200 8N1）；按 Reset/WPS 观察 /etc/rc.button 事件
# 双频 Wi-Fi
iw dev
# 内存（256MB 板关键）
free -m
cat /proc/meminfo | grep -E 'MemTotal|MemAvailable'
# overlay / 插件空间（应为 ubi0_0，卷名 wta301data，约 27.9M 可用）
mount | grep ' on /overlay '
df -h /overlay
cat /sys/class/ubi/ubi0_0/name
dmesg | grep -i 'overlay filesystem has not been fully initialized' && echo 'BAD: fstools overlay state' || true
```

- 有线口应出现 DSA 端口（lan1..lan5）或按板型 VLAN；若 `rtl8365mb` probe 失败先查 GPIO29/39
  复位电平（应为低电平释放）与 MDIO 36/37。
- 5 GHz 应只有一路 QCN6122（phy#1），2.4 GHz 为 IPQ5018（phy#0）。

## 4. 回滚（回原厂）

- **低槽 B 原厂镜像（`kernel_bak@0x0880000` + `rootfs_bak@0x0fc0000`）全程保留**；
  在 OpenWrt 中写回低槽后把 `boot_flag` 切回 `01`（`setflag --value 1`）重启进原厂。
- 每台机器完整备份（17 个 mtd + MANIFEST.md5）在 OpenList `/WTA301-backup/`。
- 三台当前值：master/r2 = `02`（高槽），r1 = `01`（低槽）——动手前务必复核。

## 5. 已知限制（刷前心里有数）

- **未上真机验证**：本包通过本地编译与静态校验（FIT 双配置、rootfs 尺寸、NSS 模块/固件存在），
  真机首次启动、串口/按键/LED、NSS 实际卸载仍需逐项验证。
- **Wi-Fi offload 未编入**：`CONFIG_NSS_DRV_WIFIOFFLOAD_ENABLE` 未开，6.12 ath11k 无 `nss_offload`
  参数，Wi-Fi 走主机路径。
- **RTL8367S 交换口 NSS 卸载未打通**：scv1 为 family C（原厂 `rtl8367sc_gsw`），`qca-dsa-nss`
  需要 `tag_8021q` 而 `rtl8367s-nss` 只支持 family D；本包交换口预计仍走主机路径。
- **rootfs 已精简**：移除 USB 存储/文件系统（ext4/exfat/vfat/ntfs3、automount、e2fsprogs）、
  cpufreq/LuCI 主题 argon 等；本机无 USB 接口，CPU 定频，不影响基本路由/NSS 包。
  overlay 空间在 `rootfs_data3`（原始 36.25 MiB，UBIFS 可用约 27.9 MiB，卷名 `wta301data`），
  勿往只读 rootfs 塞大包；首次刷入必须确保 `wta301data` UBI 卷已写入（见 §1/§2）。
- **5GHz 满载温度高**（约 90°C），建议加散热片。
- **无独立 WAN 口**：本工程按 5 个交换口全部入 `br-lan` 配置（与实机 4 LAN+1 盲插一致）。
- **NSS 依赖闭源固件 blob**（`qca-nss0-retail.bin`）与 6.12 回移补丁；升级前先看
  `BUILD-LOG.md`、`BACKPORT-REPORT.md`、`BUILD-READINESS.md`。
- **CPU 口 SGMII 1Gbps**：NSS 收益是降低 CPU 转发占用，不突破千兆。

## 6. 故障速查

| 症状 | 可能原因 | 处理 |
|---|---|---|
| 刷完无输出 | 高槽 tphdr/u-boot 不对 | TTL 进一级 u-boot，按备份恢复低槽原厂或重刷高槽 |
| 串口无输出 | 串口引脚不对/未焊 | 本包已改 gpio20/21 `blsp0_uart0`；核对硬件 TTL 接线、波特率 115200 |
| 启动进原厂而非 OpenWrt | boot_flag 仍为 01 或高槽 tphdr 未通过 | 一级 u-boot `setflag --value 2`；核对高槽写入与 tphdr |
| 有线口不通 | RTL8367S 复位/MDIO（gpio29/39、36/37）或 DSA probe | `dmesg | grep rtl8365`；检查 gpio-hog 低电平与 pinctrl |
| 无 Wi-Fi | caldata/BDF 不匹配 | 核对本机 ART 与 `board-2.bin`；`dmesg | grep ath11k` |
| 按键无反应 | gpio31/32 与 pinctrl 未生效 | 检查 `gpio-keys` 设备与 `kmod-gpio-button-hotplug` |
| NSS 未启用/下载变慢 | 未加载驱动或交换口走主机路径 | `lsmod`、`dmesg | grep nss`、`/sys/kernel/debug/qca-nss-drv/` |
| 重启配置丢失 | overlay 卷名/分区问题 | 确认 `rootfs_data3` 卷 `wta301data` 挂载与 cmdline |
