# 03 启动机制：一级/二级 u-boot、双槽校验、槽头与 1.0.18 启动判定

本文为三台 `WTA301scv1` 的启动链离线逆向结果。输入：三台全分区备份（mtd0/mtd4/mtd9/mtd8/mtd13 等）、
mtd0 中 32 位 ARM ELF 与 mtd4/mtd9 解压 U-Boot 的 ARM 反汇编、1.0.12/1.0.18 kernel FIT 与 rootfs、
同型号公开移植资料中的串口记录（仅交叉印证）。

术语：

- **一级 u-boot**：mtd0 `factory_boot` 内的校验引导（含双镜像校验与 Web failsafe）。
- **二级 u-boot**：槽内 `normal_boot`（低槽 mtd4、高槽 mtd9），负责 `bootipq` → `bootm`。

## 1. 槽位与物理地址

| 逻辑 | 低槽 = image_1 | 高槽 = image_2 | 长度 |
|---|---|---|---|
| 二级 u-boot | `0x0700000` | `0x4700000` | `0x40000` |
| 槽头 tphdr | `0x0800000` | `0x4800000` | `0x20000` |
| kernel 区 | `0x0880000` | `0x4880000` | `0x400000` |
| rootfs 区 | `0x0FC0000` | `0x4FC0000` | `0xC00000` |
| `boot_flag` | `0x04000000` | 共用 | `0x20000` |

- 单槽有效镜像长度 `0x13C0000`（20,709,376 B）：`tphdr@0x0`、kernel `@0x80000`、rootfs `@0x7C0000`。
- 物理低槽 rootfs 止于 `0x1BC0000`；物理高槽 rootfs 止于 `0x5BC0000`。
- 聚合分区 mtd8/mtd13 各 `0x2620000`；槽镜像只覆盖前 `0x13C0000`，但整擦 `/dev/mtd13` 会擦掉非活跃槽整块（含旧 1.0.8 尾部数据）。
- mtd0 为 `0x3c0000`，内含多个 ELF/数据段；本文涉及的 32 位 ELF 在文件偏移 `0x320000`（加载地址 `0x4a920000`，
  `vaddr = 0x4a920000 + (fileoff - 0x323000)`，因为 ELF 文件头在 `0x320000`、可加载段从 `0x323000` 起）。
  文件偏移 `0x37e9be` 的字符串 `verifying %s partition...` 对应 `0x4a97b9be`。

## 2. `boot_flag` 格式与读写

位于 `0x04000000`（mtd14），前 8 字节：

```text
偏移  00 01 02 03 | 04 05 06 07
值    55 AA 42 46 | 00 00 00 01   → 1：首选低槽 image_1
      55 AA 42 46 | 00 00 00 02   → 2：首选高槽 image_2
其余 0x1FFF8 字节为 0xFF
```

三台初始值：master=`02`、r2=`02`、r1=`01`。

### 2.1 一级 `readBootFlag`（`0x4a962b80`）

从 `0x04000000` 读 8 字节：

- 前 4 字节（小端字）必须等于 `0x4642AA55`（即 `55 AA 42 46`），否则报错返回；
- 后 4 字节按大端解释为 1 或 2（内存小端字为 `0x01000000`/`0x02000000`，`rev` 后得 1/2），其他值报
  `invalid bootPriority`；
- 出错时返回负值（不修改 flash）。

### 2.2 一级 `writeBootFlag`（`0x4a962c10`）

- 只接受 1/2；
- 先擦除 `0x04000000` 起 `0x20000`，再写入 8 字节 `55 AA 42 46 00 00 00 <pri>`；
- 成功/失败都打印日志（`BootFlag is written succesfully…`）。

### 2.3 读取失败时的默认动作

双镜像校验入口（`0x4a9630e0`）若 `readBootFlag` 失败：打印
`error: Read BootFlag failed, so set it to default and write to flash.`，设 flag=1 并调用 `writeBootFlag(1)`，
然后按低槽优先继续校验。

## 3. 一级 u-boot：双镜像校验（`0x4a9630e0`）

### 3.1 槽几何常量

一级 u-boot 用三个全局地址传递当前校验槽：

| 槽 | u-boot 偏移 `[0x4a97cbc4]` | tphdr 偏移 `[0x4a97cbc8]` | kernel 偏移 `[0x4a97cbcc]` |
|---|---|---|---|
| image_1 低槽 | `0x00700000` | `0x00800000` | `0x00880000` |
| image_2 高槽 | `0x04700000` | `0x04800000` | `0x04880000` |

### 3.2 流程（反汇编还原）

```c
int dual_image_validate(void) {
    uint32_t flag;
    if (readBootFlag(&flag) != 0) {
        print("Read BootFlag failed, set default 1 and write flash");
        flag = 1;
        writeBootFlag(1);
    }
    if (flag == 1) {
        set_globals(LOW);
        print("Dual image validation, to check image_1 now");
        if (verify_slot() == 0) {
            print("Dual image validation, image_1 pass. So boot to image_1");
            return 0;
        }
        print("Image_1 check failed, to check image_2 now");
        set_globals(HIGH);
        if (verify_slot() != 0) return -1;     // 两槽都失败 → failsafe
        print("Dual image validation, image_2 pass. So boot to image_2");
        writeBootFlag(2);
        return 0;
    } else { // flag == 2
        set_globals(HIGH);
        print("Dual image validation, to check image_2 now");
        if (verify_slot() == 0) return 0;
        print("Image_2 check failed, to check image_1 now");
        set_globals(LOW);
        if (verify_slot() != 0) return -1;
        print("Dual image validation, image_1 pass. So boot to image_1");
        writeBootFlag(1);
        return 0;
    }
}
```

对应位置/字符串：

```text
0x4a963114  载入 0x4a97ba24  "…to check image_1 now"
0x4a963140  调用 verify_slot（0x4a962e84）
0x4a96314c  载入 0x4a97ba51  "Image_1 check failed, to check image_2 now"
0x4a963178  载入 0x4a97ba7d  "…image_2 pass. So boot to image_2"
0x4a963180  r0=2 → 0x4a963214 调 writeBootFlag
0x4a9631dc  载入 0x4a97bb1c  "Image_2 check failed, to check image_1 now"
0x4a963208  载入 0x4a97bab6  "…image_1 pass. So boot to image_1"
0x4a963210  r0=1 → writeBootFlag
```

### 3.3 单槽校验 `verify_slot`（`0x4a962e84`）

读槽 tphdr 前 `0xd0` 字节，然后：

**第一步：几何校验**（`0x4a962a34`）

| 偏移 | 字段 | 必须等于 |
|---|---|---|
| `+0x48` | u-boot offset | 槽 u-boot 偏移（0x700000 / 0x4700000） |
| `+0x4c` | u-boot len | `0x00040000` |
| `+0x50` | tphdr offset | 槽 tphdr 偏移（0x800000 / 0x4800000） |
| `+0x54` | tphdr len | `0x00020000` |
| `+0x58` | kernel offset | 槽 kernel 偏移（0x880000 / 0x4880000） |

（反汇编对 `+0x4c/+0x54` 用小端字面比较 `#0x400/#0x200`，等价于检查大端 `0x00040000/0x00020000`。）

**第二步：md5 校验**——4 个条目中前两个（factory info/radio data，元数据值 `0x100`/`0x200`）被
`tst sl,#3; beq skip` 跳过，只执行后两个：

| 条目名（字符串） | 读取范围 | 对比槽头 |
|---|---|---|
| `uboot` | `[+0x48]` 起 `[+0x4c]` 字节（0x40000） | `+0x90..+0x9f` |
| `kernel and romfs` | kernel：`[+0x58]` 起 `[+0x5c]`；紧跟 rootfs：`[+0x60]` 起 `[+0x64]` | `+0xa0..+0xaf` |

- 两块连续读入 `0x44000000`（rootfs 紧接在 kernel 之后），对 `kernel_len + rootfs_len` 求一个 md5；
  模板中 kernel_len=`0x400000`、rootfs_len=`0xC00000`。
- 不匹配时打印 `md5_check failed!` 并返回负值。
- 槽头其余字段（如 `+0x60` rootfs offset、`+0xb0`、`+0xc0` 机型串 `WTA301V1` + 槽号）不参与几何校验，
  但 `+0x60` 会被 md5 读取，必须保持模板原值；`+0xb0/+0xc0` 原厂保留，不应改动。

### 3.4 校验通过后的跳转（`0x4a927c8c` 附近）

1. 用最终选中槽的 tphdr 偏移重新读头：`nand read 0x44000000 <tphdr_off> 0x20000`；
2. 取 `+0x48`（u-boot offset）、`+0x4c`（u-boot len），`nand read` 该槽 u-boot 到 `0x44000000`；
3. 调 `0x4a94d02c` 做 LZMA 解压，目标 `0x49900000`；
4. `blx 0x49900000` 跳到二级 u-boot。

一级 u-boot 不启动 Linux 内核，只完成“选槽 + 双校验 + 解压并跳转二级 u-boot”。

### 3.5 自动回退的边界

- 回退只在**首选槽校验失败且另一槽通过**时发生，并把 `boot_flag` 改写为另一槽。保护范围：
  槽头几何错误、u-boot md5 错、payload md5 错、槽镜像损坏/漏写。
- **不含**：槽通过校验后内核 panic、rootfs 挂载失败、用户态启动失败、启动后网络不通。这些情况一级不会再切槽。
- 若两槽都失败，进入 failsafe/Web 恢复逻辑（`Firmware check failed! Enter recovery mode.` 等字符串在 mtd0 中）。

## 4. 二级 u-boot（normal_boot）：`bootipq`

### 4.1 文件与差异

- mtd4/mtd9 为 `0x40000` 的 LZMA 压缩 U-Boot；解压后 372,268 B（`0x5AE2C`），运行基址 `0x49900000`。
- 高槽版（12 月）与备份槽版（2 月）解压后**只有 8 字节不同**（文件偏移 287436 附近的编译时间）：
  `U-Boot 2016.01 (Dec 28 2023 - 12:39:19 +0800)` vs `... (Feb 23 2023 - 19:48:52 +0800)`。逻辑完全相同。
- 环境：`bootcmd=bootipq`，`bootdelay=0`，`bootargs=console=ttyMSM0,115200n8`，`verify=n`，`ipaddr=192.168.1.1`。

### 4.2 读取槽头（`0x4990333c`）

```c
int read_slot_header(uint32_t *kernel_off, uint32_t *kernel_len) {
    int flag = readBootFlag_2nd();   // 0x4990327c；无效时打印并返回 1
    uint32_t hdr_off = (flag == 2) ? 0x04800000 : 0x00800000;
    run_cmd("nand device 0 && nand read 0x44000000 0x%x 0x200", hdr_off);
    *kernel_off = be32(*(u32 *)(0x44000000 + 0x58));
    *kernel_len = transform_5c(*(u32 *)(0x44000000 + 0x5c));
    return 0;
}
```

- 二级 u-boot 的 `0x4990327c` 同样检查 magic `0x4642AA55` 与值 1/2；失败打印
  `Error in readBootFlag, but still try to boot the default image` 并返回 1。
- **不校验 `+0x90/+0xa0`，不读 rootfs**；只依赖槽头 `+0x58/+0x5c`（以及后面 FIT 自身）。
- `+0x5c` 的位运算把大端 `kernel_len` 变成“向上取整到 1 MiB 的严格上界”：`0x00100000→0x00200000`，
  `0x00400000→0x00500000`。即实际 `nand read` 可能比声明的 kernel 多读 1 MiB（读入填充区，不影响 FIT）。
  原厂头 `+0x5c=0x400000` 保持不变时行为与原厂一致。

### 4.3 `bootm`

主流程 `0x49903410`：

1. 用上面得到 `kernel_off/kernel_len`，按 flash 类型拼出
   `nand device 0 && nand read 0x44000000 <kernel_off> <len>` 并执行；
2. 对 `0x44000000` 用 genimg 格式检测：
   - FIT（返回 2）：`0x49902e88` 生成 `bootm 0x44000000` 或带 `config_name` 的 `bootm 0x44000000#<cfg>`；
   - legacy uImage（返回 1）：`bootm 0x44000000`；
3. 执行 `run_command` 启动；失败走 `0x49902b5c` 错误/复位路径，最终复位。

### 4.4 FIT 配置选择

- 1.0.12 与 1.0.18 的 FIT 结构相同：`kernel@1` + 3 个 FDT，配置 `config@mp03.3/mp03.1/mp02.1`，
  根 `default=config@mp02.1`。
- 实机运行 `AP-MP03.1` → 原厂二级 u-boot 按板型选 `config@mp03.1`，不使用 FIT default。
- 1.0.12 与 1.0.18 的 3 个 FDT 逐字节相同；2.0.x 的 `MP03.1` 是另一板型（见 `02-firmware-branches.md`）。

## 5. 内核、cmdline 与分区表

### 5.1 内核内置 cmdline

```text
1.0.12: console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3  rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122
1.0.18: console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3 rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122
```

只差 `ubi.mtd=3` 后的一个空格。rootfs 始终是 `/dev/mtdblock6`；overlay 为 mtd7（rootfs_data）和 mtd3（config）。

### 5.2 活动槽分区表

- 1.0.12 与 1.0.18 内核都含 `Booting from image_1(partition table)` / `Booting from image_2(partition table)`
  及分区名字符串（`factory_boot`、`factory_info`、`normal_boot`、`kernel`、`rootfs`、`rootfs_bak`、`firmware_bak`、
  `boot_flag` 等）。
- 三台启动槽不同，`/proc/mtd` 名称却相同，且 mtd8 的物理内容方向随设备变化（r1 低槽、master/r2 高槽）——
  说明内核按当前活跃槽选择分区表，活跃槽始终映射为 `mtd4/5/6/8`，另一槽为 `mtd9..13`。
- 推论：切槽后新活跃槽的 rootfs 会成为 `mtdblock6`；规划写入必须按物理偏移/槽头，不要照搬 `mtdX` 编号。

### 5.3 rootfs 挂载与 overlay

- `mtd6` SquashFS 挂为只读根；`ubi.mtd=7`（rootfs_data）+ `ubi.mtd=3`（config）提供可写 overlay。
- `lib/preinit/40_mount_jffs2` 中 `find_mount_jffs2()`：`ubimkvol /dev/ubi0 -N 0 -s <rootfs_data 大小>`，
  `ubimkvol /dev/ubi1 -N 0 -s <config 大小>`，再 `mount ubi0_0 /tmp/overlay -t ubifs`。
- 1.0.18 rootfs 的 preinit/mount_root 与 1.0.12 相同，仅多 `lib/preinit/71_mount_telnet_dir`（把 /etc、/tmp 等
  bind 到 /rom）。因此 1.0.18 会复用同一 overlay（mtd7）。

## 6. 槽头结构与构造规则

槽头位于槽起点前 0x20000；前 0xd0 字节是有效字段，其余为保留/填充。实测 r1 与 master 的四个槽头
（r1/mtd8 活跃低、r1/mtd13 非活跃高、master/mtd8 活跃高、master/mtd13 非活跃低）的 `0x00..0x47` 完全相同，
`0x70..0x8f` 为全 0；变化集中在几何字段、`+0x90`、`+0xa0`、`+0xc0` 末字节。完整 hexdump 见
[`09-appendix-data.md`](09-appendix-data.md) §1。

| 偏移 | 字段 | 说明 |
|---|---|---|
| `0x00` | 固定 magic/头 | `00 00 01 00 55 AA 9D D1`，后接 0x10 字节哈希/标识 |
| `0x48` | u-boot offset | 低 `0x700000` / 高 `0x4700000` |
| `0x4c` | u-boot len | `0x40000` |
| `0x50` | tphdr offset | 低 `0x800000` / 高 `0x4800000` |
| `0x54` | tphdr len | `0x20000` |
| `0x58` | kernel offset | 低 `0x880000` / 高 `0x4880000` |
| `0x5c` | kernel len | `0x400000` |
| `0x60` | rootfs offset | 低 `0xFC0000` / 高 `0x4FC0000` |
| `0x64` | rootfs len | `0xC00000` |
| `0x90` | u-boot md5 | 16 B，必须等于目标槽实际 u-boot 的 md5 |
| `0xa0` | payload md5 | 16 B，`md5(kernel_region ‖ rootfs_region)` |
| `0xb0` | 保留 md5 | 模板原值，不改 |
| `0xc0` | 机型/槽标 | `WTA301V1` + 7 个 0 + 槽标（活跃槽 `02`，非活跃槽 `00`） |

**四条硬规则**：

1. 目标槽头必须来自该设备自己的非活跃槽 `/dev/mtd13` 前 0x20000（或等价的备份）；不同设备/槽几何不可混用。
2. `+0x90` 不重算、不修改：保留目标模板原值，表示该槽现有 u-boot 的 md5。
   - 三台非活跃槽 u-boot（2 月版）md5 = `6a7785105b00d32ebf174f095ea51f32`；
   - 三台活跃槽 u-boot（12 月版）md5 = `f56b29c93db4192e44c7f0fc462fca5c`。
3. 改了 kernel/rootfs 时只改 `+0xa0..+0xaf`：

```python
payload_md5 = md5(kernel_region_0x400000 + rootfs_region_0xC00000)
# 不足补 0xFF；1.0.12 与 1.0.18 的槽头均只改这 16 字节
```

4. `+0x48..+0x64`、`+0x90`、`+0xb0`、`+0xc0` 均保持模板；不写 u-boot 区（0x700000/0x4700000）。

**踩坑案例（已修正）**：最初用 master 的活跃高槽 `mtd8` 头（`+0x90=f56b…`）构建 r1 高槽镜像。
r1 切 `boot_flag=02` 后，一级 u-boot 校验 image_2 时 `md5(u-boot@0x4700000)=6a77…` 与头 `f56b…` 不符 →
image_2 失败 → 校验低槽 image_1（原 1.0.12）通过 → 自动把 `boot_flag` 写回 1 并启动原槽。
结果安全但进不了 1.0.18。修正后 r1 高槽镜像改用 r1 自己的 `mtd13` 头（高槽几何 + 6a77）。

### 6.1 实测 md5/校验向量

```text
活跃槽 u-boot（Dec 2023，压缩体 md5）  f56b29c93db4192e44c7f0fc462fca5c
非活跃槽 u-boot（Feb 2023，压缩体 md5）6a7785105b00d32ebf174f095ea51f32
1.0.12 活跃槽 payload md5            7f8499219e4133982c8975f7c9fdce41   (mtd8 头 +0xa0)
1.0.12 非活跃槽原 payload md5        722c0f51e006a524bf49de1e5dad6caa   (mtd13 头 +0xa0，对应 1.0.8)
1.0.12mod payload md5                a01a7f38184f0f56cd412ca8e69010e4
1.0.18 payload md5                   68d10d626507e346a741dfd8031f4fa5
```

## 7. 1.0.18 刷入非活跃槽并切槽的判定

| 环节 | 修正后 r1 高槽 1.0.18 | master/r2 低槽 1.0.18 |
|---|---|---|
| 槽头几何 | r1 mtd13：高槽 | master/r2 mtd13：低槽 |
| `+0x90` 匹配目标 u-boot | 是（6a77…） | 是（6a77…） |
| `+0xa0` 匹配 payload | 是（68d10d62…） | 是（68d10d62…） |
| 一级校验 → 解压目标槽 u-boot | 2 月版 6a77（逻辑同 12 月版） | 2 月版 6a77 |
| 二级读 1.0.18 FIT → bootm | 应成功（totalsize 0x285e10 ≤ 0x400000） | 应成功 |
| 1.0.18 内核挂 rootfs | 应成功（DTB/cmdline/分区表一致） | 应成功 |

**结论**：修正后的镜像在引导链层面应能启动 1.0.18；旧错误 r1 高槽镜像会被一级校验拒绝并自动回退原 1.0.12。

### 7.1 尚未保证的环节

1. 一级校验通过后无自动回退：内核 panic、rootfs 挂载失败、用户态卡死、网络不通都不会切回原槽。
2. 1.0.18 属 `WTA301v1` 分支，三台是 `WTA301scv1`；factory_info 未变，云/Mesh/dms 读到不匹配 OEM 的行为未知。
3. 1.0.12 的 mtd7 overlay 会被 1.0.18 继续使用；旧配置/SSH 是否兼容未知。
4. 1.0.18 的 NSS 固件（`0a0d05f0…`）与 1.0.12（`1010192e…`）不同；配套关系是 1.0.18 内核+rootfs，但实际吞吐/稳定性未测。
5. Mesh 2.0 与 1.0.12 节点混用、以及三台是否必须全升 1.0.18，均未验证。

## 8. 校验与只读确认方法

```bash
# 离线校验槽镜像（对照目标设备 mtd13 前 0x20000 模板）
python3 tools/verify_slot_image.py \
  --image op_single_high_1.0.18_0x4800000.bin \
  --template r1_mtd13_header.bin --slot high

# 设备只读确认（不写 flash）：
head -c 16 /dev/mtd14 | hexdump -C
# r1 → 55 aa 42 46 00 00 00 01；master/r2 → ... 02

dd if=/dev/mtd13 bs=1 count=256 2>/dev/null | hexdump -C
# +0x50 为 04 80 00 00（r1，高槽）或 00 80 00 00（master/r2，低槽）
# +0x90 都为 6a 77 85 10 5b 00 d3 2e bf 17 4f 09 5e a5 1f 32
```

反汇编复核：mtd0 文件偏移 `0x323000` 起按 `0x4a920000` 反汇编 32 位 ARM；mtd4/mtd9 LZMA 解压后按
`0x49900000` 反汇编。关键函数地址表：

```text
0x4a962b80  readBootFlag（一级）
0x4a962c10  writeBootFlag
0x4a962a34  头部几何检查
0x4a962e84  verify_slot
0x4a9630e0  dual_image_validate
0x4a927c8c  校验后：重读槽头→解压 u-boot→跳转
0x4990327c  二级 readBootFlag
0x4990333c  二级读 512B 槽头并取 kernel_off/kernel_len
0x49903410  二级 bootipq 主流程（nand read kernel → bootm）
0x49902e88  FIT 配置选择（config_name / 生成 bootm 命令）
```
