#!/usr/bin/env bash

# Build-time preparation of the Exynos9810 installer payload.
#
# This file is sourced by target/<codename>/installer/customize.sh after the
# generic updater-script has been generated. It stages the repartition tools,
# the boot ramdisk and the DS-ACK kernel package, writes the per-target
# partition sizes, and (for legacy ext4 builds) injects the vendor boot fix.

INSTALLER_DIR="$SRC_DIR/platform/exynos9810/installer"
TMP_INSTALLER_DIR="$TMP_DIR/exynos9810"
FS_TYPE="${TARGET_OS_FILE_SYSTEM_TYPE:-${TARGET_OS_FILE_SYSTEM:-erofs}}"
UPDATER_SCRIPT="$TMP_DIR/META-INF/com/google/android/updater-script"

installer_fail()
{
    echo "E9810: $*" >&2
    exit 1
}

to_mib()
{
    local BYTES="$1"

    case "$BYTES" in
        ''|none|0)
            echo 0
            return 0
            ;;
    esac
    case "$BYTES" in
        *[!0-9]*)
            echo 0
            return 0
            ;;
    esac
    echo $((BYTES / 1048576))
}

[ -d "$INSTALLER_DIR/repartition" ] || installer_fail "installer payload missing: $INSTALLER_DIR/repartition"
[ -f "$SRC_DIR/target/$TARGET_CODENAME/installer/install-start.edify" ] \
    || installer_fail "missing target installer hook: target/$TARGET_CODENAME/installer/install-start.edify"
[ -f "$SRC_DIR/target/$TARGET_CODENAME/installer/install-end.edify" ] \
    || installer_fail "missing target installer hook: target/$TARGET_CODENAME/installer/install-end.edify"

mkdir -p "$TMP_INSTALLER_DIR"
cp -a "$INSTALLER_DIR/repartition/." "$TMP_INSTALLER_DIR/"
chmod 0755 "$TMP_INSTALLER_DIR"/*.sh "$TMP_INSTALLER_DIR/sgdisk" 2> /dev/null || true

# The partition sizes are the single source of truth from config.sh. Convert
# bytes to MiB here so the on-device scripts never hardcode a layout.
SYSTEM_MIB="$(to_mib "${TARGET_SYSTEM_PARTITION_SIZE:-0}")"
VENDOR_MIB="$(to_mib "${TARGET_VENDOR_PARTITION_SIZE:-0}")"
ODM_MIB="$(to_mib "${TARGET_ODM_PARTITION_SIZE:-0}")"
CACHE_MIB="$(to_mib "${TARGET_CACHE_PARTITION_SIZE:-0}")"

for SPEC in "system $SYSTEM_MIB" "vendor $VENDOR_MIB" "odm $ODM_MIB" "cache $CACHE_MIB"; do
    SPEC_NAME="${SPEC%% *}"
    SPEC_VALUE="${SPEC##* }"
    [ "$SPEC_VALUE" -gt 0 ] || installer_fail "missing ${SPEC_NAME}_partition_size in config.sh"
done
unset SPEC SPEC_NAME SPEC_VALUE

{
    echo "target=$TARGET_CODENAME"
    echo "fs_type=$FS_TYPE"
    echo "system_mib=$SYSTEM_MIB"
    echo "vendor_mib=$VENDOR_MIB"
    echo "odm_mib=$ODM_MIB"
    echo "cache_mib=$CACHE_MIB"
} > "$TMP_INSTALLER_DIR/partition_sizes.prop"
printf 'fs_type=%s\n' "$FS_TYPE" > "$TMP_INSTALLER_DIR/fs_type.prop"

echo "- Exynos9810 layout: system=${SYSTEM_MIB}MiB vendor=${VENDOR_MIB}MiB odm=${ODM_MIB}MiB cache=${CACHE_MIB}MiB"

# Tested boot ramdisk (boot image v0 with no kernel). The DS-ACK kernel
# installer repacks this image with the matching kernel and DTB before it is
# written to BOOT.
EXYNOS9810_RAMDISK_IMG="${EXYNOS9810_RAMDISK_IMG:-$INSTALLER_DIR/ramdisk.img}"
EXYNOS9810_EXPECTED_RAMDISK_SHA256="${EXYNOS9810_EXPECTED_RAMDISK_SHA256:-6a6fe0cd652b22103e88547254c0b8b777aef9612b40309ab1150fe1d1ee410e}"
[ -f "$EXYNOS9810_RAMDISK_IMG" ] || installer_fail "boot ramdisk missing: $EXYNOS9810_RAMDISK_IMG"
if [ "${EXYNOS9810_SKIP_RAMDISK_SHA256_CHECK:-false}" != "true" ]; then
    RAMDISK_SHA256="$(sha256sum "$EXYNOS9810_RAMDISK_IMG" | awk '{print $1}')"
    [ "$RAMDISK_SHA256" = "$EXYNOS9810_EXPECTED_RAMDISK_SHA256" ] || installer_fail \
        "boot ramdisk SHA-256 mismatch (expected $EXYNOS9810_EXPECTED_RAMDISK_SHA256, got $RAMDISK_SHA256)"
fi
cp -a "$EXYNOS9810_RAMDISK_IMG" "$TMP_INSTALLER_DIR/ramdisk.img"

# arm64 Android sgdisk, pinned so a clean checkout never depends on a local
# recovery binary.
EXYNOS9810_EXPECTED_SGDISK_SHA256="876291fe8b0b4dcd0c46f16e06944a17560622d75442d1bd96dcca8773a05a06"
if [ "${EXYNOS9810_SKIP_SGDISK_SHA256_CHECK:-false}" != "true" ]; then
    SGDISK_SHA256="$(sha256sum "$TMP_INSTALLER_DIR/sgdisk" | awk '{print $1}')"
    [ "$SGDISK_SHA256" = "$EXYNOS9810_EXPECTED_SGDISK_SHA256" ] || installer_fail \
        "sgdisk SHA-256 mismatch (expected $EXYNOS9810_EXPECTED_SGDISK_SHA256, got $SGDISK_SHA256)"
fi
chmod 0755 "$TMP_INSTALLER_DIR/sgdisk"

# DS-ACK V1.14 kernel package. The ext4 package carries the non-EROFS DTBs;
# the EROFS package is required for the default build.
DS_ACK_KERNEL_VARIANT="${DS_ACK_KERNEL_VARIANT:-Enforcing-KernelSU-Next-v3.4.0-legacy-SuSFS}"
DS_ACK_EROFS_PREBUILT_ZIP="$SRC_DIR/platform/exynos9810/prebuilt/DS-ACK-V1.14-21.11.2026-Enforcing-KernelSU-Next-v3.4.0-legacy-SuSFS-erofs-dtb.zip"
DS_ACK_EROFS_PREBUILT_SHA256="c49ef67e4b4761cd957e67bc0624d0ba2d103bbf1932e146ec55b7d450b8b51b"
DS_ACK_EXT4_PREBUILT_ZIP="$SRC_DIR/platform/exynos9810/prebuilt/DS-ACK-V1.14-21.11.2026-Enforcing-KernelSU-Next-v3.4.0-legacy-SuSFS-ext4-dtb.zip"
DS_ACK_EXT4_PREBUILT_SHA256="86057280f250d535e7480ff82f868d6a80c0848a09e2c555a9a259fda78b762c"

case "$FS_TYPE" in
    erofs)
        DS_ACK_PREBUILT_ZIP="$DS_ACK_EROFS_PREBUILT_ZIP"
        DS_ACK_PREBUILT_SHA256="$DS_ACK_EROFS_PREBUILT_SHA256"
        ;;
    ext4)
        DS_ACK_PREBUILT_ZIP="$DS_ACK_EXT4_PREBUILT_ZIP"
        DS_ACK_PREBUILT_SHA256="$DS_ACK_EXT4_PREBUILT_SHA256"
        ;;
    *)
        installer_fail "unsupported Exynos9810 filesystem for kernel selection: $FS_TYPE"
        ;;
esac

EXYNOS9810_KERNEL_ZIP="${EXYNOS9810_KERNEL_ZIP:-$DS_ACK_PREBUILT_ZIP}"
[ -f "$EXYNOS9810_KERNEL_ZIP" ] || installer_fail \
    "DS-ACK kernel package not found: $EXYNOS9810_KERNEL_ZIP (provide it or set EXYNOS9810_KERNEL_ZIP)"

if [ "$EXYNOS9810_KERNEL_ZIP" = "$DS_ACK_PREBUILT_ZIP" ]; then
    KERNEL_SHA256="$(sha256sum "$EXYNOS9810_KERNEL_ZIP" | awk '{print $1}')"
    [ "$KERNEL_SHA256" = "$DS_ACK_PREBUILT_SHA256" ] || installer_fail \
        "DS-ACK kernel SHA-256 mismatch (expected $DS_ACK_PREBUILT_SHA256, got $KERNEL_SHA256)"
fi

unzip -tq "$EXYNOS9810_KERNEL_ZIP" > /dev/null || installer_fail \
    "DS-ACK kernel package failed ZIP integrity verification"

KERNEL_LIST="$(unzip -Z1 "$EXYNOS9810_KERNEL_ZIP")"
for DEVICE in G960F G960N G965F G965N N960F N960N; do
    for PAYLOAD in kernel dtb; do
        grep -Fxq "floyd/$DEVICE-$PAYLOAD" <<< "$KERNEL_LIST" || installer_fail \
            "DS-ACK kernel package is missing floyd/$DEVICE-$PAYLOAD"
    done
done

case "$(basename "$EXYNOS9810_KERNEL_ZIP")" in
    *[Pp]ermissive*) KERNEL_SELINUX_MODE="permissive" ;;
    *[Ee]nforcing*) KERNEL_SELINUX_MODE="enforcing" ;;
    *)
        case "$DS_ACK_KERNEL_VARIANT" in
            *[Ee]nforcing*) KERNEL_SELINUX_MODE="enforcing" ;;
            *) KERNEL_SELINUX_MODE="permissive" ;;
        esac
        ;;
esac

cp -a "$EXYNOS9810_KERNEL_ZIP" "$TMP_INSTALLER_DIR/kernel.zip"
printf '%s\n' "DS-ACK V1.14 ($KERNEL_SELINUX_MODE) [$FS_TYPE]" > "$TMP_INSTALLER_DIR/kernel_name"
echo "- Bundling DS-ACK V1.14 kernel package ($KERNEL_SELINUX_MODE, $FS_TYPE)"

# The generic build script skips boot.img when the target kernel payload owns
# BOOT. Catch a stale image instead of silently overwriting the kernel.
if [ -f "$TMP_DIR/boot.img" ]; then
    installer_fail "boot.img is present but the Exynos9810 kernel payload owns BOOT"
fi

# Legacy ext4 only: the EROFS vendor image is patched at build time instead.
if [ "$FS_TYPE" = "ext4" ] && [ "${EXYNOS9810_INJECT_VENDOR_BOOTFIX:-true}" = "true" ] \
    && [ -f "$TMP_INSTALLER_DIR/vendor_bootfix.sh" ] && [ -f "$UPDATER_SCRIPT" ]; then
    echo "- Injecting Exynos9810 vendor boot fixes"
    python3 - "$UPDATER_SCRIPT" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
script = path.read_text()
marker = 'abort("E2001: Failed to update vendor image.");'
block = '''ui_print("Applying Exynos9810 vendor boot fixes...");
package_extract_file("exynos9810/vendor_bootfix.sh", "/tmp/exynos9810/vendor_bootfix.sh");
run_program("/system/bin/chmod", "0755", "/tmp/exynos9810/vendor_bootfix.sh");
run_program("/sbin/sh", "/tmp/exynos9810/vendor_bootfix.sh") == 0 ||
    abort("E9810: Failed to apply vendor boot fixes.");'''

if "Applying Exynos9810 vendor boot fixes" not in script:
    index = script.find(marker)
    if index == -1:
        raise SystemExit("vendor image patch marker not found")
    index += len(marker)
    script = script[:index] + "\n" + block + script[index:]
    path.write_text(script)
PY
fi

true
