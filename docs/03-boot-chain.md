# 03 启动机制：一级/二级 u-boot、双槽校验、槽头与 1.0.18 启动判定

本文是对三台 `WTA301scv1` 的启动链离线逆向结果。输入材料：

- 三台设备的 mtd0（factory_boot）、mtd4/mtd9（normal_boot / normal_boot_bak）、mtd8/mtd13（槽聚合区）等备份；
- mtd0 中 32 位 ARM ELF（加载地址 `0x4a920000`）与 mtd4/mtd9 解压后的 U-Boot 2016.01（加载/解压到 `0x49900000`）的 ARM 反汇编；
- 原厂 1.0.12 与 1.0.18 的 kernel FIT、DTB、rootfs 脚本对比；
- 同型号公开移植资料中的真机串口日志（仅用于交叉印证）。

为便于叙述，把直接执行双镜像校验的固件称为“一级 u-boot”（位于 mtd0 `factory_boot`），
把 `normal_boot`（槽内二级 u-boot）称为“二级 u-boot”。

---

## 1. 槽位与物理地址

| 逻辑 | 低槽 = image_1（B 槽） | 高槽 = image_2（A 槽） | 长度 |
|---|---|---|---|
| 二级 u-boot | `0x0700000` | `0x4700000` | `0x40000` |
| 槽头 tphdr | `0x0800000` | `0x4800000` | `0x20000` |
| kernel 区 | `0x0880000` | `0x4880000` | `0x400000`（槽头 `+0x5c` 声明；物理空隙可到 0x740000） |
| rootfs 区 | `0x0FC0000` | `0x4FC0000` | `0xC00000`（槽头 `+0x64` 声明） |
| `boot_flag` | `0x04000000` | 两槽共用 | `0x20000` |

- 单槽有效槽镜像长度：`tphdr(0x20000) + 0x60000 填充 + kernel(0x400000) + rootfs(0xC00000) = 0x13C0000`（20,709,376 B）。
  从槽起点算：槽头在 `+0x0`，kernel 在 `+0x80000`，rootfs 在 `+0x7C0000`。
- 低槽聚合区 `firmware_bak`（物理 0x800000 起）与高槽聚合区 `firmware`（物理 0x4800000 起）都是 `0x2620000`，
  但槽镜像只覆盖前 `0x13C0000`（到 rootfs 末尾）；写 `mtd13` 整个分区时会先全擦 `0x2620000`。
- `mtd0 factory_boot`（0x3c0000）内含多个 ELF/数据段：例如文件偏移 `0x320000` 处是 32 位 ARM ELF，
  program header 加载到 `0x4a920000`，大小 `0x76180`；`Dual image validation` 相关代码与字符串就在这段中。
  文件偏移 `0x323000` 对应虚拟地址 `0x4a920000`；文件偏移 `0x37e9be` 的字符串 `verifying %s partition...`
  对应 `0x4a97b9be`。
- 一级与二级 u-boot 的函数地址在下面给出，方便对照原始反汇编复核（反汇编基址 `0x4a920000` / `0x49900000`）。

---

## 2. `boot_flag` 格式与读写函数

`boot_flag` 位于闪存 `0x04000000`（mtd14），前 8 字节格式：

```
偏移:  00 01 02 03 | 04 05 06 07
字节:  55 AA 42 46 | 00 00 00 01    → bootPriority = 1（首选低槽 image_1）
       55 AA 42 46 | 00 00 00 02    → bootPriority = 2（首选高槽 image_2）
后 0x1FF... 全 0xFF（mtd14 擦除块 128 KiB）
```

三台初始实测值：`master=02`、`r2=02`、`r1=01`。

### 2.1 一级 u-boot：`readBootFlag`（`0x4a962b80`）

伪代码（从反汇编还原）：

```c
int readBootFlag(uint32_t *out) {
    uint8_t buf[8];
    if (nand_read(0x04000000, buf, 8) < 0) {
        print("error: Reading BootFlag from flash failed.");
        return -8;
    }
    uint32_t magic = *(uint32_t *)&buf[0];   // 内存小端，0x4642AA55 对应 55 AA 42 46
    if (magic != 0x4642AA55) {
        print("error: BootFlag in flash don't match magicNumber.");
        return -1;
    }
    uint32_t raw = *(uint32_t *)&buf[4];     // 大端 00 00 00 01/02，以小端读为 0x01000000/0x02000000
    uint32_t pri = bswap32(raw);             // 1 或 2
    if ((pri - 1) > 1) {
        print("error: BootFlag in flash has invalid bootPriority.");
        return -1;
    }
    *out = pri;
    return 0;
}
```

### 2.2 一级 u-boot：`writeBootFlag`（`0x4a962c10`）

先把 `boot_flag` 分区擦除 `0x20000`（erase 整个 mtd14 块），再写入 8 字节
`55 AA 42 46 00 00 00 <pri>`。只接受 1/2；其他值打印错误并返回（不写）。

### 2.3 `boot_flag` 读取失败时

双镜像校验入口（`0x4a9630e0`）先调用 `readBootFlag`；若失败，会打印
`error: Read BootFlag failed, so set it to default and write to flash.`，将默认值设为 1 并调用 `writeBootFlag(1)`，
然后按低槽优先继续校验。

---

## 3. 一级 u-boot：双镜像校验（`0x4a9630e0`）

### 3.1 槽几何常量

一级 u-boot 通过全局指针 `0x4a97cbc4 / 0x4a97cbc8 / 0x4a97cbcc` 传递当前校验槽的
u-boot 偏移 / tphdr 偏移 / kernel 偏移：

| 槽 | [0x4a97cbc4] | [0x4a97cbc8] | [0x4a97cbcc] |
|---|---|---|---|
| image_1 低槽 | `0x00700000` | `0x00800000` | `0x00880000` |
| image_2 高槽 | `0x04700000` | `0x04800000` | `0x04880000` |

### 3.2 流程（还原）

```c
int dual_image_validate_by_flag(void) {
    uint32_t flag;
    if (readBootFlag(&flag) != 0) {
        print("Read BootFlag failed, set default 1 and write flash");
        flag = 1;
        writeBootFlag(1);
    }
    if (flag == 1) {
        set_slot_globals(LOW);  // 0x700000 / 0x800000 / 0x880000
        print("Dual image validation, to check image_1 now");
        if (verify_slot() == 0) {
            print("Dual image validation, image_1 pass. So boot to image_1");
            return 0;           // 仍启动低槽
        }
        print("Image_1 check failed, to check image_2 now");
        set_slot_globals(HIGH); // 0x4700000 / 0x4800000 / 0x4880000
        if (verify_slot() != 0) return -ERROR; // 两槽都失败
        print("Dual image validation, image_2 pass. So boot to image_2");
        writeBootFlag(2);
        return 0;               // 全局仍指向高槽
    } else { // flag == 2
        set_slot_globals(HIGH);
        print("Dual image validation, to check image_2 now");
        if (verify_slot() == 0) return 0;   // 启动高槽
        print("Image_2 check failed, to check image_1 now");
        set_slot_globals(LOW);
        if (verify_slot() != 0) return -ERROR;
        print("Dual image validation, image_1 pass. So boot to image_1");
        writeBootFlag(1);
        return 0;
    }
}
```

证据：字符串引用与分支地址：

- `0x4a963114` 载入 `0x4a97ba24`（`to check image_1 now`），`0x4a963140` 调 `verify_slot`（`0x4a962e84`）；
- `0x4a96314c` 载入 `0x4a97ba51`（`Image_1 check failed, to check image_2 now`），切高槽常量；
- `0x4a963178` 载入 `0x4a97ba7d`（`image_2 pass. So boot to image_2`），`0x4a963180` 将 `r0` 设为 2 并走到
  `0x4a962c10`（`writeBootFlag`）；
- flag==2 分支在 `0x4a9631a4` 起，失败时 `0x4a9631dc` 载入 `0x4a97bb1c`（`Image_2 check failed, to check image_1 now`），
  校验低槽通过后 `0x4a963208` 载入 `0x4a97bab6`（`image_1 pass. So boot to image_1`），再写 `writeBootFlag(1)`。
- 两槽都失败时返回负值，进入 Web failsafe / 恢复逻辑（`Firmware check failed! Enter recovery mode.` 等字样在 mtd0 中）。

### 3.3 单槽校验 `verify_slot`（`0x4a962e84`）

从 `[0x4a97cbc8]`（槽 tphdr 地址）读 `0xd0` 字节头到栈上，然后：

1. **头部几何校验**（`0x4a962a34`）：

| 槽头偏移 | 字段 | 必须等于（大端 32 位） |
|---|---|---|
| `+0x48` | u-boot offset | `0x00700000`（低槽）/ `0x04700000`（高槽） |
| `+0x4c` | u-boot len | `0x00040000` |
| `+0x50` | tphdr offset | `0x00800000`（低槽）/ `0x04800000`（高槽） |
| `+0x54` | tphdr len | `0x00020000` |
| `+0x58` | kernel offset | `0x00880000`（低槽）/ `0x04880000`（高槽） |

   注意反汇编中 `+0x4c/+0x54` 的检查用的是小端字面比较（如 `0x4c` 处原始字节 `00 04 00 00` 被当作
   0x00000400 与 `#0x400` 比较），等价于检查大端值 `0x00040000`；本质仍是几何字段检查。

2. **只校验后两个分区**：代码中有 4 个条目（`factory info`、`radio data`、`uboot`、`kernel and romfs`），
   前两个的元数据值是 `0x100`/`0x200`，`tst sl,#3; beq skip` 会跳过它们（固件就是这样设计的）；
   实际执行的是：

   - **uboot 分区**（名称字符串 `uboot`）：从 `[+0x48]` 读 `[+0x4c]` 字节（0x40000）到 `0x44000000`，
     计算 md5，与槽头 `+0x90..+0x9f` 比较；
   - **kernel and romfs 分区**：
     - 读 kernel 到 `0x44000000`：地址 `[+0x58]`，长度 `[+0x5c]`（模板中为 `0x400000`）；
     - 读 rootfs 紧跟到 `0x44000000 + kernel_len`：地址 `[+0x60]`，长度 `[+0x64]`（模板中为 `0xC00000`）；
     - 对 `kernel_len + rootfs_len` 的连续缓冲计算 md5，与槽头 `+0xa0..+0xaf` 比较。
   - md5 不匹配则打印 `<efs> ... md5_check failed!` 返回错误；成功则继续。

3. **槽头其余字段**（如 `+0x60` rootfs offset 未被几何校验直接比较；但仍由 `+0xa0` 的读取逻辑使用，
   所以必须与模板匹配）。`+0xb0`、`+0xc0`（`WTA301V1` + 槽号/标志）等字段原厂保留，不要修改。

### 3.4 校验通过后的跳转（`0x4a927c8c` 附近）

- 使用最终选中的槽头重新读取（`*[0x4a97cbc8]`），构造并执行 `nand read 0x44000000 <tphdr_off> 0x20000`；
- 取头 `+0x48`（u-boot offset）与 `+0x4c`（u-boot len），从闪存读该槽 u-boot 到 `0x44000000`；
- 调用 LZMA 解压到 `0x49900000`（`0x4a94d02c`，参数包含源/目标/长度）；
- `blx 0x49900000` 跳到二级 u-boot。

所以一级 u-boot 的实际职责是：**选槽 + 校验（u-boot md5、kernel+rootfs md5）+ 解压并跳转到该槽的二级 u-boot**。
它自己不启动 Linux 内核。

### 3.5 自动回退的含义

- 如果首选槽（由 `boot_flag` 指定）的**槽头几何、u-boot md5、payload md5** 任一不通过，而另一槽完整通过，
  一级 u-boot 会**自动改写 `boot_flag` 并启动另一槽**。这对“槽镜像头写错/漏写/写坏”或“校验 md5 算错”是保护：
  设备不会卡死，会回退原槽（除非两槽都坏）。
- 但如果槽镜像通过了一级校验，之后二级 u-boot/内核/rootfs 起不来（panic、挂载失败、网络不通），
  一级 u-boot 不会重新校验其他槽，也不会自动切回。这是“校验通过后的启动失败”与“校验失败”的本质区别。

---

## 4. 二级 u-boot（normal_boot）：`bootipq`

### 4.1 文件形态

- `mtd4_normal_boot.bin` / `mtd9_normal_boot_bak.bin` 都是 262,144 B（`0x40000`）的 LZMA 压缩 U-Boot。
  解压后 372,268 B（`0x5AE2C`）；高槽版（12 月）与备份槽版（2 月）解压后**只有 8 字节不同**：
  位于文件偏移 `287436` 附近，是版本字符串里的编译日期/时间
  `U-Boot 2016.01 (Dec 28 2023 - 12:39:19 +0800)` vs `U-Boot 2016.01 (Feb 23 2023 - 19:48:52 +0800)`。
  逻辑代码完全相同。
- 解压后的 U-Boot 链接/运行基址为 `0x49900000`（文件偏移 0 对应 vaddr 0x49900000）。
  `bootcmd` 环境为 `bootipq`（原厂 `bootargs=console=ttyMSM0,115200n8`）。

### 4.2 `bootipq` 的槽头读取（`0x4990333c`）

反汇编逻辑（简化）：

```c
int read_slot_header(uint32_t *kernel_off, uint32_t *kernel_len) {
    int flag = readBootFlag();            // 0x4990327c 函数，返回 1 或 2；无效时打日志并返回 1
    uint32_t hdr_off = (flag == 2) ? 0x04800000 : 0x00800000;
    run_cmd("nand device 0 && nand read 0x44000000 0x%x 0x200", hdr_off);  // 读 512 字节槽头
    // 在 0x44000000 的槽头中读取：
    *kernel_off = be32(hdr[0x58]);        // 0x580000 → 0x4880000 / 0x880000
    *kernel_len = align_or_round(hdr[0x5c]); // 对 +0x5c 做位运算 +1（见下）
    return 0;
}
```

- 一级与二级 u-boot 的 `boot_flag` 解释一致：1→低槽 tphdr `0x0800000`，2→高槽 tphdr `0x4800000`。
- `0x4990327c` 的 flag 读取同样检查 magic `0x4642AA55` 与值 1/2，失败时打印
  `Error in readBootFlag, but still try to boot the default image` 并返回 1（默认低槽）。
- 注意二级 u-boot **不校验** `+0x90`/`+0xa0` 的 md5，也不读 rootfs。它只取 `kernel_off` 和 `kernel_len`。
  因此一级校验通过后，二级只依赖槽头的 `+0x58`/`+0x5c`（以及后面的 FIT 本身）。
- `+0x5c` 的位变换（文件偏移 `0x499033c0`–`0x499033e4`）经验证是对大端长度做“向上取整到 1 MiB 的严格上界”
  （例如 `0x00100000`→`0x00200000`，`0x00400000`→`0x00500000`），即实际 `nand read` 长度可能比 `kernel_len`
  大 1 MiB。读到的多出部分在 kernel 与 rootfs 之间（原厂为 0xFF 填充），不影响 FIT 解析。
  原厂头 `+0x5c=0x00400000` 保持不变时，这个行为与原厂完全一致。

### 4.3 读取 kernel 并启动

`0x49903410`（`bootipq` 的主流程）：

- 首次调 `0x4990333c` 得到 `kernel_off`、`kernel_len` 后，按 `flash_type` 分支（NAND 类型值 2/11 等）构造命令：
  `nand device 0 && nand read 0x44000000 <kernel_off> <kernel_len>`；
- 之后循环用 `genimg` 格式检测检查 `0x44000000`：
  - 如果检测到 FIT（返回 2），调用 `0x49902e88`（按 `config_name` 或 FIT 配置生成 `bootm 0x44000000[#config]`）；
  - 如果检测到 legacy uImage（返回 1），直接构造 `bootm 0x44000000`；
  - 执行 `run_command(buffer, 0)`（`0x4991a4c0` 类似 U-Boot `run_command`），即 `bootm`。
- 启动失败时调用 `0x49902b5c`（错误/复位路径），最终 `do_bootipq` 在返回 1 时复位。
- **二级 u-boot 对根文件系统无感知**：它不读 rootfs，也不传 rootfs 地址；rootfs 的挂载由内核 cmdline 决定。

---

## 5. 内核、FIT 与分区表

### 5.1 FIT 配置与 DTB 选择

- 1.0.12 与 1.0.18 的 FIT 结构相同：`images/{kernel@1, fdt@mp03.3, fdt@mp03.1, fdt@mp02.1}`，
  `configurations/{config@mp03.3, config@mp03.1, config@mp02.1}`，FIT 根 `default = config@mp02.1`。
- 实机运行设备树为 `AP-MP03.1`，说明原厂 u-boot 不会简单使用 FIT default，而是按硬件板型选 `config@mp03.1`
  （二级 u-boot 里有板型/配置选择逻辑；即使换 2.0.2 的 u-boot，其解压后代码与 1.0.12 只差 8 字节版本串，
  也会选择 `config@mp03.1`）。
- 1.0.12 与 1.0.18 的 3 个 FDT 逐字节相同（见 `docs/02-firmware-branches.md`），因此 1.0.18 内核在本板上的
  DTB 选择链路与 1.0.12 完全一致。
- 1.0.18 内核中同样存在 `Booting from image_1(partition table)` / `Booting from image_2(partition table)`
  字符串与同名分区表（`factory_boot`、`factory_info`、`normal_boot`、`kernel`、`rootfs`、`rootfs_data`、
  `normal_boot_bak`、`kernel_bak`、`rootfs_bak`、`rootfs_data_bak`、`firmware_bak`、`boot_flag` 等）。

### 5.2 内核内置 cmdline

1.0.12 与 1.0.18 的反解内核中都包含：

```
1.0.12:
console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3  rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122
1.0.18:
console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3 rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122
```

（只差 `ubi.mtd=3` 后的一个空格；语义相同）

- rootfs：`/dev/mtdblock6`（SquashFS）。
- overlay：`ubi.mtd=7`（rootfs_data）与 `ubi.mtd=3`（config），rootfs 的 `lib/preinit/40_mount_jffs2`
  会创建/挂载 `ubi0_0`（overlay，卷名 rootfs_data）和 `ubi1_0`（config）。
- 1.0.18 rootfs 的 `etc/preinit`、`lib/preinit/*`、`sbin/mount_root`、`lib/preinit/40_mount_jffs2`
  与 1.0.12 仅多一个 `lib/preinit/71_mount_telnet_dir`；overlay 逻辑相同。

### 5.3 活动槽分区表

- 三台设备在各自启动槽下 `/proc/mtd` 名称顺序完全相同（mtd4 normal_boot / mtd5 kernel / mtd6 rootfs /
  mtd7 rootfs_data / mtd8 firmware；mtd9..13 为 `*_bak`），但物理位置随活跃槽不同（r1 活跃低槽，master/r2 活跃高槽）。
- 原因是内核启动时会按当前槽选择分区表（字符串 `Booting from image_1(partition table)` /
  `Booting from image_2(partition table)`），所以活跃槽始终映射到 `mtdblock6` 作为根。
- 对刷机/启动分析的推论：
  1. 切换 `boot_flag` 后，新活跃槽的 rootfs 会占据 `mtdblock6`，新内核会挂载新槽 rootfs；
  2. 规划写入时必须以物理偏移/槽头为准，不能拿备份里的 `mtdN` 编号或 `_bak` 名字跨设备套用；
  3. 非活跃槽（mtd13）是唯一写入目标，活跃槽（mtd4/5/6/8）与 mtd0/1/2/14 在验证前不碰。

---

## 6. 槽头（tphdr）结构与构造规则

槽头在槽起点，前 0x20000 字节区域。实际用到的字段（大端 32 位，除非说明）：

| 偏移 | 字段 | 模板值 | 说明 |
|---|---|---|---|
| `0x00` | 固定头/magic | `00 00 01 00 55 AA 9D D1` | 不同槽模板前 0x48 字节有差异，保持模板原样 |
| `0x48` | u-boot offset | 低 `0x00700000` / 高 `0x04700000` | 一级几何校验 |
| `0x4c` | u-boot len | `0x00040000` | 一级几何校验 |
| `0x50` | tphdr offset | 低 `0x00800000` / 高 `0x04800000` | 一级几何校验 |
| `0x54` | tphdr len | `0x00020000` | 一级几何校验 |
| `0x58` | kernel offset | 低 `0x00880000` / 高 `0x04880000` | 一级几何校验；二级读取 kernel 地址 |
| `0x5c` | kernel len | `0x00400000` | 一级 payload md5 的 kernel 长度；二级读取长度来源 |
| `0x60` | rootfs offset | 低 `0x00FC0000` / 高 `0x04FC0000` | 一级 payload md5 的 rootfs 地址 |
| `0x64` | rootfs len | `0x00C00000` | 一级 payload md5 的 rootfs 长度 |
| `0x90..0x9f` | u-boot md5 | 目标槽当前 u-boot 的 md5 | 一级校验；不写 u-boot 时必须用**目标槽自己的**值 |
| `0xa0..0xaf` | payload md5 | `md5(kernel[0x400000] ‖ rootfs[0xC00000])` | 一级校验；改为新 kernel/rootfs 后须重算 |
| `0xa0` 前的 `0x70/0x80` | 其他 md5 槽 | 模板原值 | 一级只检验 `+0x90/+0xa0`，保持原样 |
| `0xb0..0xbf` | 原厂保留 | 模板原值 | 不要改 |
| `0xc0..0xcf` | 机型串 `WTA301V1` + 槽号/标志（`02` 或 `00`） | 模板原值 | 不要改 |

**关键规则（踩坑记录）**：

- `+0x90` 不是“高槽统一用某个固定 md5”。三台的非活跃槽 u-boot 都是 2 月版（解压 md5 `4ae4df01…` 的压缩体
  文件 md5 = `6a7785105b00d32ebf174f095ea51f32`），但三台的活跃槽 u-boot 是 12 月版（`f56b29c93db4192e44c7f0fc462fca5c`）。
- 因此：
  - 写 **r1 的非活跃高槽**：必须用 **r1 的 `mtd13` 头**（高槽几何 + `+0x90=6a778510…`）；
  - 写 **master/r2 的非活跃低槽**：用 **master/r2 的 `mtd13` 头**（低槽几何 + `+0x90=6a778510…`；两者前 0x20000 字节完全相同）。
- 如果错误地用 master 的活跃高槽 `mtd8` 头（`+0x90=f56b29c9…`）去做 r1 的高槽镜像，一级 u-boot 在
  flag=2 时会因为 `md5(u-boot@0x4700000) = 6a77 ≠ f56b` 判 image_2 失败，然后验证低槽 image_1（原 1.0.12）
  通过，自动把 `boot_flag` 写回 1 并启动原槽——设备安全，但不会进入目标系统。
- 构造槽镜像的最小变更：复制目标槽头 0x20000 字节 → 只改 `+0xa0` 16 字节为
  `md5(kernel_pad ‖ rootfs_pad)`；不改 `+0x48..+0x64`、`+0x90`、`+0xb0`、`+0xc0`。
  （若替换了 u-boot，才需要同步改 `+0x90` 并重算 u-boot 区；本项目不替换 u-boot。）

### 6.1 md5 payload 的精确计算

```python
payload_md5 = md5( kernel_region + rootfs_region )
# kernel_region: 0x400000 字节，FIT 实际长度后补 0xFF
# rootfs_region: 0xC00000 字节，SquashFS 实际压缩长度后补 0xFF
```

原厂 1.0.12 槽头 `+0xa0` 与 `md5(mtd5_kernel.bin ‖ mtd6_rootfs.bin)` 实测一致；重建后的所有镜像
（1.0.12mod、1.0.18）均按此自检通过。

---

## 7. 1.0.18 刷入非活跃槽并切槽的判定

以“把 1.0.18 的 kernel+rootfs 拼入目标槽聚合区、保留该槽原 u-boot、改 `boot_flag`”为前提：

| 环节 | 修正后的 r1 高槽 1.0.18 | master/r2 低槽 1.0.18 |
|---|---|---|
| 槽头几何 == 槽常量 | 是（r1 mtd13 头：高槽） | 是（master/r2 mtd13 头：低槽） |
| `+0x90` == 目标槽 u-boot md5 | 是（`6a778510…`） | 是（`6a778510…`） |
| `+0xa0` == md5(kernel4M ‖ rootfs12M) | 是 | 是 |
| 一级校验通过后解压目标槽 u-boot | 2 月版 6a77（逻辑与 12 月版相同） | 同左 |
| 二级 u-boot 读 1.0.18 FIT 并 `bootm` | 应成功（FIT totalsize `0x285e10` < 0x400000） | 应成功 |
| 1.0.18 内核挂载 rootfs | 应成功（DTB/cmdline/分区表与 1.0.12 相同） | 应成功 |

**结论**：修正后的镜像在引导链层面应能启动成功；旧错误 r1 高槽镜像会被一级校验判失败并自动回退原 1.0.12。

### 7.1 尚未由离线分析保证的环节

1. **一级校验之后的启动失败不会自动回退**：内核 panic、rootfs squashfs 挂载失败、用户态启动卡死、
   启动后无网络，都不会触发自动切槽。无 TTL 时需在旧槽 overlay 里预置一次性软件看门狗（N 分钟未确认
   自动把 `boot_flag` 写回原槽），但内核 panic 时看门狗不执行。
2. **OEM/用户态差异**：1.0.18 是 `WTA301v1`/prodId `0x30101141` 分支，三台是 `WTA301scv1`/`0x30101151`；
   factory_info 未变，1.0.18 rootfs 中的 dms/云/Mesh 应用读到不匹配的 OEM 数据时行为未知。
3. **overlay 兼容**：现有 1.0.12 的 mtd7 overlay（config/shadow/dropbear/网络设置）会被 1.0.18 继续挂载；
   可能保留 SSH 访问，也可能因版本配置差异出现异常。
4. **无线/NSS 功能**：NSS 固件（`qca-nss0-retail.bin`）在 1.0.12 与 1.0.18 不同，配合各自内核/驱动；
   1.0.18 内核+rootfs 是配套的，但实际吞吐、稳定性、Mesh 2.0 未验证。

## 8. 复核方法

- 一级 u-boot 反汇编：从 mtd0 文件偏移 `0x323000` 起按基址 `0x4a920000` 反汇编 32 位 ARM；
  也可直接查看本文引用的字符串地址与分支。
- 二级 u-boot：mtd4/mtd9 LZMA 解压后按基址 `0x49900000` 反汇编；`readBootFlag`、`read_slot_header`、
  `bootipq` 的偏移已在正文标出。
- 槽头自检：比较镜像头与设备自身 `mtd13` 头，应只有 `0xa0..0xaf` 不同；重算 payload md5 与 `+0xa0` 相等。
- 实机侧只读确认（刷前）：
  - `head -c 16 /dev/mtd14 | hexdump -C` 确认当前 `boot_flag`；
  - `dd if=/dev/mtd13 bs=1 count=256 2>/dev/null | hexdump -C` 确认非活跃槽头几何、`+0x90`；
  - 不要用 `dd of=/dev/mtd*` 写入 NAND。
