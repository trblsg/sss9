# Copyright (c) 2026 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# Platform configuration file for Samsung Exynos 9810 devices (exynos9810)
#
# Target: UN1CA fourteen (Android 14 / One UI 6.1.1)
# Source: Galaxy S24 (Exynos) SM-S921B/EUX
#
# This platform layer keeps the Exynos9810 devices on their legacy,
# non-dynamic partition layout. The values below are the verified baseline
# used by the Android-16 tree and are intentionally kept in sync with the
# installer's GPT/repartition payload.

TARGET_PLATFORM="exynos9810"

# The Note10 Lite donor stack is Android 13 (API 33). Keep the target API at
# 33 so upstream patches take their legacy paths, while the framework itself
# comes from the Android 14 source firmware.
TARGET_API_LEVEL=33
TARGET_PRODUCT_FIRST_API_LEVEL=26
TARGET_VNDK_VERSION=33

# Exynos Single System Image. qssi is not usable on Exynos9810.
TARGET_SINGLE_SYSTEM_IMAGE="essi"
TARGET_OS_FILE_SYSTEM="erofs"
TARGET_OS_FILE_SYSTEM_TYPE="${TARGET_OS_FILE_SYSTEM}"

# Legacy non-dynamic partitions.
TARGET_USE_DYNAMIC_PARTITIONS=false
TARGET_SUPER_PARTITION_SIZE=0
TARGET_SUPER_GROUP_NAME="none"
TARGET_SUPER_GROUP_SIZE=0

# Exynos9810 has no product/system_ext partitions. Both are merged into the
# single system image.
TARGET_HAS_SYSTEM_EXT=false
TARGET_OS_BUILD_PRODUCT_PARTITION=false
TARGET_OS_BUILD_SYSTEM_EXT_PARTITION=false

TARGET_INSTALL_METHOD="zip"
# Exynos9810 by-name nodes are the GPT names (uppercase) under the UFS
# platform directory. The A16 installer used the same path.
TARGET_BOOT_DEVICE_PATH="/dev/block/platform/11120000.ufs/by-name"
TARGET_BOOT_DEVICE_PATH_UPPERCASE=true
# BOOT is owned by the DS-ACK kernel payload (ramdisk + kernel/dtb repack),
# not by the generic kernel image copy.
TARGET_KERNEL_PAYLOAD_HANDLES_BOOT=true
TARGET_DISABLE_AVB_SIGNING=true
TARGET_INCLUDE_PATCHED_VBMETA=false
TARGET_KEEP_ORIGINAL_SIGN=false

# Partitions
# Repartition baseline for One UI 6.1.1:
# system=9500MiB, vendor=1300MiB, odm=700MiB, cache=600MiB.
TARGET_BOOT_PARTITION_SIZE=57671680
TARGET_DTBO_PARTITION_SIZE=8388608
TARGET_CACHE_PARTITION_SIZE=629145600
TARGET_SYSTEM_PARTITION_SIZE=9961472000
TARGET_VENDOR_PARTITION_SIZE=1363148800
TARGET_ODM_PARTITION_SIZE=734003200

# SEC Product Feature
TARGET_AUDIO_SUPPORT_ACH_RINGTONE=false
TARGET_AUDIO_SUPPORT_DUAL_SPEAKER=true
TARGET_AUDIO_SUPPORT_VIRTUAL_VIBRATION=false
TARGET_AUTO_BRIGHTNESS_TYPE="3"
TARGET_DVFS_CONFIG_NAME="dvfs_policy_default"
TARGET_ESE_CHIP_VENDOR="none"
TARGET_ESE_COS_NAME="none"
TARGET_FP_SENSOR_CONFIG="google_touch_rear,swipe_enroll,settings=3,navi=1"
TARGET_HAS_HW_MDNIE=true
TARGET_HAS_MASS_CAMERA_APP=true
TARGET_HAS_QHD_DISPLAY=true
TARGET_HFR_MODE="0"
TARGET_HFR_SUPPORTED_REFRESH_RATE="60"
TARGET_HFR_DEFAULT_REFRESH_RATE="60"
TARGET_HFR_SEAMLESS_BRT="none"
TARGET_HFR_SEAMLESS_LUX="none"
TARGET_IS_ESIM_SUPPORTED=false
TARGET_MDNIE_SUPPORTED_MODES="65303"
TARGET_MDNIE_WEAKNESS_SOLUTION_FUNCTION="3"
TARGET_MULTI_MIC_MANAGER_VERSION="08020"
TARGET_SSRM_CONFIG_NAME="ssrm_default"
TARGET_SUPPORT_CUTOUT_PROTECTION=false

return 0
