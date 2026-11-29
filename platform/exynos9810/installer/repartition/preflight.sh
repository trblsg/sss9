#!/sbin/sh

# Verify that the installed GPT layout can hold this build. The sizes are
# generated at build time from platform/exynos9810/config.sh (and the target
# overrides) into partition_sizes.prop, so the installer never duplicates the
# partition table constants.
#
# Exit codes: 0 = layout ready, 1 = a partition is missing or too small
# (repartition needed), 2 = a size could not be read (do not repartition).

BLOCK=/dev/block/platform/11120000.ufs/by-name
TOLERANCE_MIB=16
SELF_DIR="$(dirname "$0")"
SIZES_FILE="$SELF_DIR/partition_sizes.prop"

read_size()
{
    sed -n "s/^$1=//p" "$SIZES_FILE" 2>/dev/null | head -n 1 | tr -d '\r'
}

detect_target()
{
    case "$1" in
        starlte|star2lte|crownlte)
            echo "$1"
            return
            ;;
    esac

    bootloader="$(getprop ro.boot.bootloader 2>/dev/null)"
    case "$bootloader" in
        *N960*|*N965*)
            echo crownlte
            ;;
        *G965*)
            echo star2lte
            ;;
        *)
            echo starlte
            ;;
    esac
}

size_mib_of()
{
    node="$1"
    sectors="$(blockdev --getsz "$node" 2>/dev/null)"
    [ -n "$sectors" ] || sectors="$(busybox blockdev --getsz "$node" 2>/dev/null)"
    if [ -z "$sectors" ]; then
        real="$(readlink -f "$node" 2>/dev/null)"
        dev="$(basename "$real" 2>/dev/null)"
        sectors="$(cat "/sys/class/block/$dev/size" 2>/dev/null)"
    fi
    [ -n "$sectors" ] || return 1
    echo $((sectors / 2048))
}

check_partition()
{
    name="$1"
    required_mib="$2"
    node="$BLOCK/$name"

    if [ ! -e "$node" ]; then
        echo "E9810: missing $name partition"
        return 1
    fi

    actual_mib="$(size_mib_of "$node")" || {
        # Unknown is not "too small": never repartition (and wipe) on a
        # size we could not read.
        echo "E9810: cannot read $name partition size"
        return 2
    }

    minimum_mib=$((required_mib - TOLERANCE_MIB))
    if [ "$actual_mib" -lt "$minimum_mib" ]; then
        echo "E9810: $name is too small: ${actual_mib}MiB < ${required_mib}MiB"
        return 1
    fi

    echo "E9810: $name ok: ${actual_mib}MiB"
    return 0
}

target="$(detect_target "$1")"

if [ ! -f "$SIZES_FILE" ]; then
    echo "E9810: partition size file missing: $SIZES_FILE"
    exit 2
fi

system_size_mib="$(read_size system_mib)"
vendor_size_mib="$(read_size vendor_mib)"
odm_size_mib="$(read_size odm_mib)"
cache_size_mib="$(read_size cache_mib)"

for spec in \
    "system_mib $system_size_mib" \
    "vendor_mib $vendor_size_mib" \
    "odm_mib $odm_size_mib" \
    "cache_mib $cache_size_mib"; do
    set -- $spec
    case "$2" in
        ''|*[!0-9]*)
            echo "E9810: invalid $1 in partition_sizes.prop"
            exit 2
            ;;
        0)
            echo "E9810: missing $1 in partition_sizes.prop"
            exit 2
            ;;
    esac
done

echo "E9810: checking $target layout (system=${system_size_mib}MiB vendor=${vendor_size_mib}MiB odm=${odm_size_mib}MiB cache=${cache_size_mib}MiB)"

# Exit codes: 0 = layout ready, 1 = a partition is missing or too small
# (repartition needed), 2 = a size could not be read (do not repartition).
ok=0
for spec in "SYSTEM $system_size_mib" "VENDOR $vendor_size_mib" "ODM $odm_size_mib" "CACHE $cache_size_mib"; do
    # shellcheck disable=SC2086
    check_partition $spec
    rc=$?
    if [ "$rc" -eq 2 ]; then
        ok=2
    elif [ "$rc" -ne 0 ] && [ "$ok" -eq 0 ]; then
        ok=1
    fi
done

exit "$ok"
