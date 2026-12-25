# >>> wta301 (v25.12.2) begin >>>
# TP-Link WTA301 v1.1 (China Telecom "天翼" AX3000), scv1 hardware
#   SoC    : IPQ5018 (2x Cortex-A53), 256 MiB DDR3, 128 MiB SPI-NAND (GD5F1GQ5REYIG)
#   Switch : Realtek RTL8367S (family C, rtl8367sc_gsw in stock), 5x GE
#   WiFi   : IPQ5018 internal 2.4 GHz + single QCN6122 5 GHz (WCSS MPD, no PCIe)
#
# Hardware GPIO/pinmux is taken from the three live scv1 units (stock 1.0.12
# AP-MP03.1 DT + read-only on-device survey): UART gpio20/21 blsp0_uart0,
# keys gpio31/32, mesh LED gpio19, RTL8367S reset gpio29, PHY reset gpio39.
#
# Factory geometry (from the 512-byte TP header at 0x04800000 / 0x00800000):
#   kernel 0x4880000, declared 0x400000, real cap 0x740000 (must end before
#   rootfs at 0x4fc0000)  |  rootfs 0x4fc0000, 0xc00000
#
# KERNEL_SIZE drives include/image-commands.mk Build/check-size.  It does NOT
# fail the build: it just deletes the kernel image, so the symptom of exceeding
# it is "a full build that produced no kernel".  0x740000 = 7424k.
define Device/tplink_wta301
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := TP-Link
	DEVICE_MODEL := WTA301
	DEVICE_DTS := ipq5018-wta301
	# Real scv1 units run AP-MP03.1 and the stock U-Boot selects the FIT
	# configuration named config@mp03.1.  Images built for the HeRockOne
	# ubootkit / older tooling expect config@mp02.1.  Ship both names sharing
	# the same kernel + DTB, with config@mp03.1 as the default.
	DEVICE_DTS_CONFIG := config@mp03.1
	DEVICE_DTS_CONFIG_ALIASES := config@mp02.1
	SOC := ipq5018
	BLOCKSIZE := 128k
	PAGESIZE := 2048
	NAND_SIZE := 128m
	KERNEL_SIZE := 7424k
	SUPPORTED_DEVICES += wta301
	# WTA301 has no USB port and a fixed-frequency CPU (no cpufreq scaling):
	# strip the target default USB / automount / cpufreq packages so the
	# rootfs squashfs stays inside the 12 MiB (0xc00000) rootfs partition.
	# automount alone pulls e2fsprogs + ext4/exfat/vfat/ntfs3 + USB storage.
	DEVICE_PACKAGES := \
		ath11k-firmware-ipq5018-qcn6122 \
		kmod-dsa-rtl8365mb \
		-automount \
		-luci-app-cpufreq \
		-kmod-usb3 \
		-kmod-usb-dwc3 \
		-kmod-usb-dwc3-qcom \
		-losetup
endef
TARGET_DEVICES += tplink_wta301
# <<< wta301 end <<<
