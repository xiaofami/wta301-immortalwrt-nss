# 三台 WTA301scv1 共同的 1.0.12 原厂基线

文件来自三台设备（master / r1 / r2）的只读备份，对应原厂 1.0.12 的 mtd5（kernel）与 mtd6（rootfs）；
三台逐字节一致，因此可作为 scv1 的 1.0.12 公共基线。逐台唯一数据不在本目录。

| 文件 | 说明 |
|---|---|
| `kernel-1.0.12.fit` | mtd5，4 MiB；FIT totalsize `0x27a034`，含 kernel@1 与 3 个 FDT；其后 0xFF 填充 |
| `rootfs-1.0.12.squashfs` | mtd6，12 MiB；SquashFS 4.0 / xz / 256 KiB；`bytes_used=0xaadfda`，1390 inodes |

```text
MD5
a81120599dc96e4107f0070ee8835207  kernel-1.0.12.fit
2c36e5412ed799d9517bdd7c099c0645  rootfs-1.0.12.squashfs

SHA-256
514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e  kernel-1.0.12.fit
04db547b64dbdac3dce16378c7e013de87aac41d392d7a30f3b61fcc3100e347  rootfs-1.0.12.squashfs
```

解包 rootfs：`unsquashfs rootfs-1.0.12.squashfs`。
1.0.12 对应的原厂槽头、u-boot、1.0.12mod rootfs 与逐台唯一分区不在本目录。
