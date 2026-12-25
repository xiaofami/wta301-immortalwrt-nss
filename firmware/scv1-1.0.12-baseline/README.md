# 三台 WTA301scv1 共同的 1.0.12 原厂基线

这两个文件来自三台设备（master / r1 / r2）的只读备份，分别对应原厂 1.0.12 的 mtd5（kernel）与 mtd6（rootfs）。
三台设备上的对应分区逐字节一致，因此可以公开作为 scv1 的 1.0.12 基线。

| 文件 | 来源 | 大小 | MD5 | SHA-256 |
|---|---|---|---|---|
| `kernel-1.0.12.fit` | mtd5（4 MiB） | 4,194,304 B | `a81120599dc96e4107f0070ee8835207` | `514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e` |
| `rootfs-1.0.12.squashfs` | mtd6（12 MiB） | 12,582,912 B | `2c36e5412ed799d9517bdd7c099c0645` | `04db547b64dbdac3dce16378c7e013de87aac41d392d7a30f3b61fcc3100e347` |

- `kernel-1.0.12.fit`：FIT totalsize `0x27a034`，含 `kernel@1` 与 `fdt@mp03.3` / `fdt@mp03.1` / `fdt@mp02.1`；
  FIT 结束后到 0x400000 为 0xFF 填充。
- `rootfs-1.0.12.squashfs`：SquashFS 4.0 / xz / 256 KiB block，`bytes_used=0xaadfda`，1390 inodes；
  文件系统结束后到 0xC00000 为 0xFF 填充。解包：`unsquashfs rootfs-1.0.12.squashfs`。
- 对应的 1.0.12 原厂槽头、u-boot、1.0.12mod rootfs 等不在本目录；逐台唯一的 mtd1/mtd2 等也不在。
