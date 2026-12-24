# Target / board
CONFIG_TARGET_qualcommax=y
CONFIG_TARGET_qualcommax_ipq50xx=y
CONFIG_TARGET_qualcommax_ipq50xx_DEVICE_tplink_wta301=y

# NSS hardware offload (kuncy7/nss-packages;ipq50xx-rebase)
CONFIG_PACKAGE_kmod-qca-dwmac-nss=y
CONFIG_PACKAGE_kmod-qca-dsa-nss=y
CONFIG_PACKAGE_nss-tools-dwmac=y
CONFIG_PACKAGE_kmod-qca-nss-drv=y
CONFIG_PACKAGE_kmod-qca-nss-ecm=y
CONFIG_PACKAGE_nss-firmware=y
CONFIG_NSS_FIRMWARE_VERSION_12_2=y
CONFIG_NSS_MEM_PROFILE_LOW=y
CONFIG_PACKAGE_kmod-qca-nss-drv-pppoe=y
CONFIG_PACKAGE_kmod-qca-nss-drv-qdisc=y
CONFIG_PACKAGE_kmod-qca-nss-drv-igs=y
CONFIG_PACKAGE_sqm-scripts-nss=y

# 256 MiB RAM / ath11k memory profile (matches stock 8 MiB NSS carveout)
CONFIG_PACKAGE_kmod-ath11k=y
CONFIG_PACKAGE_ath11k-firmware-ipq5018-qcn6122=y

# Base system niceties
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_dropbear=y
