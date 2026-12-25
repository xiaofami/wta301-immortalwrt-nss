# 原厂固件目录

本目录保存用户提供的 4 个官方 WTA301 升级包，以及三台 `WTA301scv1` 共有的 1.0.12 原厂基线。

## 官方升级包

四个文件都是 `55 AA 4C 5E` 易展工厂容器，大小 17,302,016 B，**不能整包写入 Flash**。

| 文件 | 版本 | OEM 分支 / DTB 组 |
|---|---|---|
| `WTA301_telecom_v1.1_1.0.18.bin` | 1.0.18 / 230608 | `WTA301v1`；A 组（与 scv1 1.0.12 相同） |
| `wta301e3tyv1_1.0.10.bin` | 1.0.10 / 240415 | `WTA301v1`；B 组（不匹配 scv1） |
| `wta301e3tymesh3v1_2.0.2.bin` | 2.0.2 / 241204 | `WTA301v1`；B 组 |
| `wta301shv1_2.1.2_xiaoyi.bin` | 2.1.2 / 241204 | `WTA301v1`；B 组 |

## 1.0.12 scv1 基线

来自三台设备的原厂备份（mtd5 kernel、mtd6 rootfs）；三台逐字节一致，不含逐台唯一数据。

| 文件 | 说明 |
|---|---|
| `scv1-1.0.12-baseline/kernel-1.0.12.fit` | 4 MiB，FIT totalsize `0x27a034`，尾部 0xFF 填充 |
| `scv1-1.0.12-baseline/rootfs-1.0.12.squashfs` | 12 MiB，SquashFS 4.0 / xz / 256K，`bytes_used=0xaadfda` |

## 校验值

校验文件为 `MD5SUMS.txt` 与 `SHA256SUMS.txt`（路径相对仓库根目录）。在仓库根目录：

```bash
sha256sum -c firmware/SHA256SUMS.txt     # macOS: shasum -a 256 -c
md5sum -c firmware/MD5SUMS.txt           # macOS: md5 -r -c
```

```text
MD5
089f6d2a9ca3eb752274c6af3f469006  WTA301_telecom_v1.1_1.0.18.bin
8fd62b68fc0d25d8bfe10d29300bec2f  wta301e3tyv1_1.0.10.bin
412eed6d132639db3f403844c1f53831  wta301e3tymesh3v1_2.0.2.bin
01b2ce9ed80c5edfbba7c7a55727c16c  wta301shv1_2.1.2_xiaoyi.bin
a81120599dc96e4107f0070ee8835207  scv1-1.0.12-baseline/kernel-1.0.12.fit
2c36e5412ed799d9517bdd7c099c0645  scv1-1.0.12-baseline/rootfs-1.0.12.squashfs

SHA-256
9d0b56bb716823c419accc051165fd488510e906b60ef1ae1ee4f6e1a0e373bb  WTA301_telecom_v1.1_1.0.18.bin
93e2124da51ce9fb71778e3b56c1fcdec03b81c6e9f841b8d54968bcfab49b4c  wta301e3tyv1_1.0.10.bin
80f16358051c8262f494d8b1168dfd346432085f32d421e4b3e4507e6909d373  wta301e3tymesh3v1_2.0.2.bin
e6795a6a6cc6d2e9d7052d7a6e6fd9addc76f25b1ee41d9aafd58c4d8bf6bd85  wta301shv1_2.1.2_xiaoyi.bin
514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e  scv1-1.0.12-baseline/kernel-1.0.12.fit
04db547b64dbdac3dce16378c7e013de87aac41d392d7a30f3b61fcc3100e347  scv1-1.0.12-baseline/rootfs-1.0.12.squashfs
```

## 注意

- 4 个官方包的 OEM 都是 `WTA301v1`，没有一个是三台实际使用的 `WTA301scv1`（prodId `0x30101151`）；
- 只有 1.0.18 的 3 个 DTB 与 scv1 1.0.12 逐字节相同；其余 3 个是另一套板型 DTB，不能直接刷；
- 逐台唯一的 `factory_info`、`art`、`config`、`rootfs_data` 不在本目录；
- 详细分析见 [`../docs/02-firmware-branches.md`](../docs/02-firmware-branches.md) 与 [`../docs/09-appendix-data.md`](../docs/09-appendix-data.md)。
