SKIPUNZIP=1

# Exynos9810 fourteen final boot restore.
#
# This module runs after every unica/patches module and every unica/mods module,
# immediately before APKs/JARs are rebuilt. It is the only place where the
# final vendor/ODM image can be assembled: the upstream SELinux module appends
# rules to the target stock vendor, and the target stock vendor is not the
# vendor this port boots with.
#
# Boot-only scope:
#   - Note10 Lite (SM-N770F, Android 13 / VNDK 33) vendor + ODM baseline
#   - stock Galaxy S9/S9+/Note9 Keymaster 3.0 and its VNDK-29 ABI
#   - physical partition fstabs for the legacy non-dynamic layout
#   - /metadata bind mount for devices without a metadata partition
#   - known-good fs_config/file_context snapshots and source SYSTEM symlinks
#
# Full feature parity (audio bridge, camera bridge, RIL, Wi-Fi, Smart View,
# supplementary SELinux rules, ...) is intentionally not part of this module.

[ "${TARGET_PLATFORM:-}" = "exynos9810" ] || return 0

EXYNOS9810_PATCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXYNOS9810_METADATA_DIR="$SRC_DIR/platform/exynos9810/metadata"

# The Note10 Lite HXA3 firmware is the VNDK33 vendor/ODM donor. It is not the
# target firmware: TARGET_FIRMWARE stays on the S9/S9+/Note9 stock package so
# Keymaster 3.0, the VNDK-29 libraries and the device CSC keep coming from the
# matching device.
EXYNOS9810_VENDOR_FIRMWARE="${EXYNOS9810_VENDOR_FIRMWARE:-SM-N770F_PHN}"
EXYNOS9810_USE_N770_HXA3_VENDOR="${EXYNOS9810_USE_N770_HXA3_VENDOR:-true}"
EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY="${EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY:-true}"

# Experimental levers. Keep them off for the boot-only milestone.
#   SOFTWARE_KEYMASTER4: install the A16 software Keymaster 4 payload. The
#     proven A16 final image is Keymaster 3.0 only; enabling this replaces some
#     Keymaster support libraries and is only useful for diagnostics.
#   GRAPHICS_COMPAT: install the A16 graphics compatibility libraries. They are
#     Android 16 builds and are not ABI-matched to the fourteen system image;
#     enable only when debugging a gralloc/mapper failure.
#   SUPPLEMENTARY_SEPOLICY: reserved for the A16 allow-rule set, which has not
#     been validated against the fourteen S24 policy. It is a no-op here.
EXYNOS9810_ENABLE_SOFTWARE_KEYMASTER4="${EXYNOS9810_ENABLE_SOFTWARE_KEYMASTER4:-false}"
EXYNOS9810_APPLY_GRAPHICS_COMPAT="${EXYNOS9810_APPLY_GRAPHICS_COMPAT:-false}"
EXYNOS9810_APPLY_SUPPLEMENTARY_SEPOLICY="${EXYNOS9810_APPLY_SUPPLEMENTARY_SEPOLICY:-false}"

TARGET_FW="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"
TARGET_STOCK="$FW_DIR/$TARGET_FW"
VENDOR_DONOR="$FW_DIR/$EXYNOS9810_VENDOR_FIRMWARE"

_EXYNOS9810_DELETE_METADATA()
{
    local PARTITION="$1"
    local ENTRY="$2"
    local CONTEXT="$3"
    local RAW_CONTEXT
    local ESCAPED_CONTEXT

    touch "$WORK_DIR/configs/fs_config-$PARTITION" "$WORK_DIR/configs/file_context-$PARTITION"

    ENTRY="$ENTRY" awk '$1 != ENVIRON["ENTRY"] { print }' \
        "$WORK_DIR/configs/fs_config-$PARTITION" > "$WORK_DIR/configs/fs_config-$PARTITION.tmp"
    mv -f "$WORK_DIR/configs/fs_config-$PARTITION.tmp" "$WORK_DIR/configs/fs_config-$PARTITION"

    RAW_CONTEXT="$CONTEXT"
    ESCAPED_CONTEXT="/$(_HANDLE_SPECIAL_CHARS "${CONTEXT#/}")"
    RAW_CONTEXT="$RAW_CONTEXT" ESCAPED_CONTEXT="$ESCAPED_CONTEXT" awk \
        '$1 != ENVIRON["RAW_CONTEXT"] && $1 != ENVIRON["ESCAPED_CONTEXT"] { print }' \
        "$WORK_DIR/configs/file_context-$PARTITION" > "$WORK_DIR/configs/file_context-$PARTITION.tmp"
    mv -f "$WORK_DIR/configs/file_context-$PARTITION.tmp" "$WORK_DIR/configs/file_context-$PARTITION"
}

_EXYNOS9810_SET_METADATA_SAFE()
{
    local PARTITION="$1"
    local ENTRY="$2"
    local USER="$3"
    local GROUP="$4"
    local MODE="$5"
    local LABEL="$6"
    local PATTERN

    while [[ "${ENTRY:0:1}" == "/" ]]; do
        ENTRY="${ENTRY:1}"
    done
    [ "$PARTITION" != "system" ] && [[ "$ENTRY" != "$PARTITION/"* ]] && ENTRY="$PARTITION/$ENTRY"

    touch "$WORK_DIR/configs/fs_config-$PARTITION" "$WORK_DIR/configs/file_context-$PARTITION"
    PATTERN="/$(_HANDLE_SPECIAL_CHARS "$ENTRY")"

    ENTRY="$ENTRY" awk '$1 != ENVIRON["ENTRY"] { print }' \
        "$WORK_DIR/configs/fs_config-$PARTITION" > "$WORK_DIR/configs/fs_config-$PARTITION.tmp"
    mv -f "$WORK_DIR/configs/fs_config-$PARTITION.tmp" "$WORK_DIR/configs/fs_config-$PARTITION"
    echo "$ENTRY $USER $GROUP $MODE capabilities=0x0" >> "$WORK_DIR/configs/fs_config-$PARTITION"

    PATTERN="$PATTERN" awk '$1 != ENVIRON["PATTERN"] { print }' \
        "$WORK_DIR/configs/file_context-$PARTITION" > "$WORK_DIR/configs/file_context-$PARTITION.tmp"
    mv -f "$WORK_DIR/configs/file_context-$PARTITION.tmp" "$WORK_DIR/configs/file_context-$PARTITION"
    echo "$PATTERN $LABEL" >> "$WORK_DIR/configs/file_context-$PARTITION"
}

_EXYNOS9810_SET_FS_CONFIG_SAFE()
{
    local PARTITION="$1"
    local ENTRY="$2"
    local USER="$3"
    local GROUP="$4"
    local MODE="$5"

    while [[ "${ENTRY:0:1}" == "/" ]]; do
        ENTRY="${ENTRY:1}"
    done
    [ "$PARTITION" != "system" ] && [[ "$ENTRY" != "$PARTITION/"* ]] && ENTRY="$PARTITION/$ENTRY"

    touch "$WORK_DIR/configs/fs_config-$PARTITION"
    ENTRY="$ENTRY" awk '$1 != ENVIRON["ENTRY"] { print }' \
        "$WORK_DIR/configs/fs_config-$PARTITION" > "$WORK_DIR/configs/fs_config-$PARTITION.tmp"
    mv -f "$WORK_DIR/configs/fs_config-$PARTITION.tmp" "$WORK_DIR/configs/fs_config-$PARTITION"
    echo "$ENTRY $USER $GROUP $MODE capabilities=0x0" >> "$WORK_DIR/configs/fs_config-$PARTITION"
}

_EXYNOS9810_DEFAULT_MODE()
{
    local PARTITION="$1"
    local ENTRY="$2"
    local SOURCE="$3"

    if [ -L "$SOURCE" ]; then
        echo 777
        return 0
    fi
    if [ -d "$SOURCE" ]; then
        echo 755
        return 0
    fi

    case "$ENTRY" in
        "$PARTITION/bin/"*|"$PARTITION/bin"|"$PARTITION/xbin/"*|"$PARTITION/xbin")
            echo 755
            ;;
        *)
            echo 644
            ;;
    esac
}

# Reads a donor file_contexts file and returns the label matching $2, or $3.
# The stock module helper falls back to system_file, which is wrong for vendor
# and ODM files that the donor context file does not list explicitly.
_EXYNOS9810_LOOKUP_LABEL()
{
    local FC_FILE="$1"
    local FILE="$2"
    local DEFAULT_LABEL="$3"
    local LINE PATTERN LABEL=""

    [ -f "$FC_FILE" ] || {
        echo "$DEFAULT_LABEL"
        return 0
    }

    while IFS= read -r LINE; do
        [[ "$LINE" =~ ^[[:space:]]*# ]] && continue
        [[ -z "$LINE" ]] && continue
        PATTERN="${LINE%%[[:space:]]*}"
        [ -n "$PATTERN" ] || continue
        if [[ "$FILE" =~ ^$PATTERN$ ]]; then
            LABEL="${LINE#*[[:space:]]}"
            LABEL="${LABEL%%[[:space:]]*}"
            break
        fi
    done < <(tac "$FC_FILE" 2> /dev/null)

    echo "${LABEL:-$DEFAULT_LABEL}"
}

_EXYNOS9810_DEDUP_METADATA()
{
    local PARTITION="$1"
    local FILE

    for FILE in "$WORK_DIR/configs/fs_config-$PARTITION" "$WORK_DIR/configs/file_context-$PARTITION"; do
        [ -f "$FILE" ] || continue
        awk '{ if (!($1 in order)) keys[++n] = $1; order[$1] = $0 } END { for (i = 1; i <= n; i++) print order[keys[i]] }' \
            "$FILE" > "$FILE.tmp"
        mv -f "$FILE.tmp" "$FILE"
    done
}

_EXYNOS9810_SANITIZE_METADATA()
{
    local PARTITION="$1"
    local DEFAULT_LABEL="$2"

    if [ -f "$WORK_DIR/configs/fs_config-$PARTITION" ]; then
        awk 'NF >= 5 && $1 !~ /^[0-9]+$/ { print }' \
            "$WORK_DIR/configs/fs_config-$PARTITION" > "$WORK_DIR/configs/fs_config-$PARTITION.tmp"
        mv -f "$WORK_DIR/configs/fs_config-$PARTITION.tmp" "$WORK_DIR/configs/fs_config-$PARTITION"
    fi

    if [ -f "$WORK_DIR/configs/file_context-$PARTITION" ]; then
        awk -v label="$DEFAULT_LABEL" 'NF == 1 { print $1 " " label; next } NF >= 2 { print }' \
            "$WORK_DIR/configs/file_context-$PARTITION" > "$WORK_DIR/configs/file_context-$PARTITION.tmp"
        mv -f "$WORK_DIR/configs/file_context-$PARTITION.tmp" "$WORK_DIR/configs/file_context-$PARTITION"
    fi

    return 0
}

_EXYNOS9810_RESTORE_METADATA_SNAPSHOT()
{
    local PARTITION="$1"
    local FS_CONFIG="$EXYNOS9810_METADATA_DIR/known_good_fs_config-$PARTITION"
    local FILE_CONTEXT="$EXYNOS9810_METADATA_DIR/known_good_file_context-$PARTITION"

    [ -s "$FS_CONFIG" ] && [ -s "$FILE_CONTEXT" ] || return 1

    echo "- Restoring known-good /$PARTITION fs_config and file_context"
    cp -f "$FS_CONFIG" "$WORK_DIR/configs/fs_config-$PARTITION"
    cp -f "$FILE_CONTEXT" "$WORK_DIR/configs/file_context-$PARTITION"
}

_EXYNOS9810_ENSURE_TREE_METADATA()
{
    local PARTITION="$1"
    local ROOT="$2"
    local DEFAULT_LABEL="$3"
    local DEFAULT_USER="${4:-0}"
    local DEFAULT_GROUP="${5:-0}"
    local FS_CONFIG="$WORK_DIR/configs/fs_config-$PARTITION"
    local FILE_CONTEXT="$WORK_DIR/configs/file_context-$PARTITION"
    local DONOR_FS_CONFIG="$VENDOR_DONOR/fs_config-$PARTITION"
    local DONOR_FILE_CONTEXT="$VENDOR_DONOR/file_context-$PARTITION"
    local ENTRY REL MODE USER GROUP LABEL PATTERN SOURCE_LINE

    touch "$FS_CONFIG" "$FILE_CONTEXT"

    while IFS= read -r -d '' ENTRY; do
        REL="${ENTRY#$ROOT/}"
        [ "$REL" ] || continue
        [ "$PARTITION" != "system" ] && [[ "$REL" != "$PARTITION/"* ]] && REL="$PARTITION/$REL"

        if ! grep -q -F "$REL " "$FS_CONFIG" 2> /dev/null; then
            SOURCE_LINE="$(grep -F "$REL " "$DONOR_FS_CONFIG" 2> /dev/null | head -n 1 || true)"
            if [ -n "$SOURCE_LINE" ]; then
                echo "$SOURCE_LINE" >> "$FS_CONFIG"
            else
                MODE="$(_EXYNOS9810_DEFAULT_MODE "$PARTITION" "$REL" "$ENTRY")"
                USER="$DEFAULT_USER"
                GROUP="$DEFAULT_GROUP"
                if [ "$PARTITION" = "vendor" ] && \
                        { [ -d "$ENTRY" ] || [[ "$REL" == "vendor/bin/"* ]] || [[ "$REL" == "vendor/xbin/"* ]]; }; then
                    GROUP=2000
                fi
                echo "$REL $USER $GROUP $MODE capabilities=0x0" >> "$FS_CONFIG"
            fi
        fi

        PATTERN="$(_HANDLE_SPECIAL_CHARS "$REL")"
        if ! grep -q -F "/$PATTERN " "$FILE_CONTEXT" 2> /dev/null; then
            LABEL="$(_EXYNOS9810_LOOKUP_LABEL "$DONOR_FILE_CONTEXT" "/$REL" "$DEFAULT_LABEL")"
            echo "/$PATTERN $LABEL" >> "$FILE_CONTEXT"
        fi
    done < <(find "$ROOT" -mindepth 1 -print0)
}

_EXYNOS9810_SET_BUILD_PROP()
{
    local FILE="$1"
    local PROP="$2"
    local VALUE="$3"

    [ -f "$FILE" ] || return 0
    sed -i "/^$PROP=/d" "$FILE"
    echo "$PROP=$VALUE" >> "$FILE"
}

_EXYNOS9810_DELETE_BUILD_PROP()
{
    local FILE="$1"
    local PROP="$2"

    [ -f "$FILE" ] || return 0
    sed -i "/^$PROP=/d" "$FILE"
}

_EXYNOS9810_RESTORE_VENDOR_BASELINE()
{
    if [ "$EXYNOS9810_USE_N770_HXA3_VENDOR" != "true" ]; then
        echo "- Keeping target stock vendor (EXYNOS9810_USE_N770_HXA3_VENDOR=false)"
        return 0
    fi

    if [ ! -d "$VENDOR_DONOR/vendor" ]; then
        echo "E9810: Note10 Lite vendor donor is missing: $VENDOR_DONOR/vendor" >&2
        echo "E9810: Extract $EXYNOS9810_VENDOR_FIRMWARE into $FW_DIR, or add" >&2
        echo "E9810: \"SM-N770F/<CSC>/<IMEI>\" to TARGET_EXTRA_FIRMWARES in the target config." >&2
        return 1
    fi

    echo "- Restoring Note10 Lite VNDK33 vendor baseline from $EXYNOS9810_VENDOR_FIRMWARE"
    rm -rf "$WORK_DIR/vendor"
    mkdir -p "$WORK_DIR/vendor"
    cp -a "$VENDOR_DONOR/vendor"/. "$WORK_DIR/vendor"/
    rm -rf "$WORK_DIR/vendor/lost+found"

    if ! _EXYNOS9810_RESTORE_METADATA_SNAPSHOT "vendor"; then
        echo "- No known-good vendor metadata snapshot; deriving it from the donor"
        [ -f "$VENDOR_DONOR/file_context-vendor" ] && \
            cp -f "$VENDOR_DONOR/file_context-vendor" "$WORK_DIR/configs/file_context-vendor"
        [ -f "$VENDOR_DONOR/fs_config-vendor" ] && \
            cp -f "$VENDOR_DONOR/fs_config-vendor" "$WORK_DIR/configs/fs_config-vendor"
    fi
    _EXYNOS9810_ENSURE_TREE_METADATA "vendor" "$WORK_DIR/vendor" "u:object_r:vendor_file:s0" 0 0

    # init parses both init/ and init/hw/. Keep a single copy so every vendor
    # action and mount runs once. Prefer init/ when the donor ships both.
    if [ -f "$WORK_DIR/vendor/etc/init/init.samsungexynos9810.rc" ]; then
        if [ -e "$WORK_DIR/vendor/etc/init/hw/init.samsungexynos9810.rc" ]; then
            rm -f "$WORK_DIR/vendor/etc/init/hw/init.samsungexynos9810.rc"
            _EXYNOS9810_DELETE_METADATA "vendor" \
                "vendor/etc/init/hw/init.samsungexynos9810.rc" \
                "/vendor/etc/init/hw/init.samsungexynos9810.rc"
        fi
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/init/init.samsungexynos9810.rc" \
            0 0 644 "u:object_r:vendor_configs_file:s0"
    elif [ -e "$WORK_DIR/vendor/etc/init/hw/init.samsungexynos9810.rc" ]; then
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/init/hw/init.samsungexynos9810.rc" \
            0 0 644 "u:object_r:vendor_configs_file:s0"
    else
        echo "E9810: Donor vendor has no init.samsungexynos9810.rc: $WORK_DIR/vendor/etc/init" >&2
        return 1
    fi

    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/build.prop" 0 0 644 "u:object_r:vendor_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/selinux" 0 2000 755 "u:object_r:vendor_configs_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/selinux/vendor_file_contexts" \
        0 0 644 "u:object_r:vendor_configs_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/fs_config_dirs" 0 0 444 "u:object_r:vendor_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/fs_config_files" 0 0 444 "u:object_r:vendor_file:s0"
}

_EXYNOS9810_RESTORE_ODM_BASELINE()
{
    if [ "$EXYNOS9810_USE_N770_HXA3_VENDOR" != "true" ]; then
        echo "- Keeping target stock ODM (EXYNOS9810_USE_N770_HXA3_VENDOR=false)"
        return 0
    fi

    if [ ! -d "$VENDOR_DONOR/odm" ]; then
        echo "E9810: Note10 Lite ODM donor is missing: $VENDOR_DONOR/odm" >&2
        return 1
    fi

    echo "- Restoring Note10 Lite ODM baseline"
    rm -rf "$WORK_DIR/odm"
    mkdir -p "$WORK_DIR/odm"
    cp -a "$VENDOR_DONOR/odm"/. "$WORK_DIR/odm"/
    rm -rf "$WORK_DIR/odm/lost+found"

    if ! _EXYNOS9810_RESTORE_METADATA_SNAPSHOT "odm"; then
        echo "- No known-good ODM metadata snapshot; deriving it from the donor"
        [ -f "$VENDOR_DONOR/file_context-odm" ] && \
            cp -f "$VENDOR_DONOR/file_context-odm" "$WORK_DIR/configs/file_context-odm"
        [ -f "$VENDOR_DONOR/fs_config-odm" ] && \
            cp -f "$VENDOR_DONOR/fs_config-odm" "$WORK_DIR/configs/fs_config-odm"
    fi
    _EXYNOS9810_ENSURE_TREE_METADATA "odm" "$WORK_DIR/odm" "u:object_r:vendor_file:s0" 0 0

    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc" 0 0 755 "u:object_r:vendor_configs_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc/build.prop" 0 0 644 "u:object_r:vendor_configs_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc/selinux" 0 0 755 "u:object_r:vendor_configs_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc/fs_config_dirs" 0 0 444 "u:object_r:vendor_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc/fs_config_files" 0 0 444 "u:object_r:vendor_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc/group" 0 0 644 "u:object_r:vendor_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "odm" "odm/etc/passwd" 0 0 644 "u:object_r:vendor_file:s0"
}

_EXYNOS9810_DISABLE_FINAL_SECURITY_FEATURE_PROPS()
{
    local FILE

    # The donor ODM and the S24 system still advertise the CASS/VaultKeeper
    # feature stack that this module just removed. Enforcing kernels bootloop
    # when those services are expected but unavailable.
    echo "- Disabling legacy Samsung CASS/VaultKeeper feature props"
    for FILE in \
        "$WORK_DIR/vendor/build.prop" \
        "$WORK_DIR/odm/etc/build.prop" \
        "$WORK_DIR/system/odm/etc/build.prop" \
        "$WORK_DIR/system/system/build.prop"; do
        [ -f "$FILE" ] || continue
        sed -i \
            -e '/^ro\.security\.cass\.feature=/d' \
            -e '/^ro\.security\.vaultkeeper\.feature=/d' \
            -e '/^ro\.security\.vaultkeeper\.native=/d' \
            -e '/^ro\.config\.tima=/d' \
            "$FILE"
        {
            echo "ro.security.cass.feature=0"
            echo "ro.security.vaultkeeper.feature=0"
            echo "ro.security.vaultkeeper.native=0"
            echo "ro.config.tima=0"
        } >> "$FILE"
    done
}

_EXYNOS9810_ALIGN_TRUSTONIC_REGISTRY()
{
    local STOCK_REG="$TARGET_STOCK/vendor/app/mcRegistry"
    local REG="$WORK_DIR/vendor/app/mcRegistry"
    local F RC ARG

    [ -d "$STOCK_REG" ] || {
        echo "E9810: Stock Trustonic registry is missing: $STOCK_REG" >&2
        return 1
    }
    [ -d "$REG" ] || {
        echo "E9810: Donor Trustonic registry is missing: $REG" >&2
        return 1
    }
    [ -f "$REG/ffffffff00000000000000000000003e.tlbin" ] || {
        echo "E9810: Keymaster trustlet is missing: /vendor/app/mcRegistry/ffffffff00000000000000000000003e.tlbin" >&2
        return 1
    }

    echo "- Aligning the Trustonic registry with the stock $TARGET_FW firmware"
    for F in "$REG"/*; do
        [ -f "$F" ] || continue
        case "${F##*/}" in
            ffffffffd0000000000000000000000a.tlbin|ffffffffd00000000000000000000062.tlbin) ;;
            *) [ -e "$STOCK_REG/${F##*/}" ] && continue ;;
        esac
        echo "  - Dropping Trustonic registry entry ${F##*/}"
        rm -f "$F"
        _EXYNOS9810_DELETE_METADATA "vendor" \
            "vendor/app/mcRegistry/${F##*/}" "/vendor/app/mcRegistry/${F##*/}"
    done

    for RC in \
        "$WORK_DIR/vendor/etc/init/mobicore.rc" \
        "$WORK_DIR/vendor/etc/init/hw/mobicore.rc"; do
        [ -f "$RC" ] || continue
        for ARG in $(grep -o -- '-r /vendor/app/mcRegistry/[^ ]*' "$RC" | awk '{print $2}' | sort -u); do
            [ -f "$WORK_DIR$ARG" ] && continue
            echo "  - Removing unavailable mcDriverDaemon registration ${ARG##*/}"
            sed -i "s@[[:space:]]*-r ${ARG//./\\.}@@g" "$RC"
        done
    done
}

_EXYNOS9810_REPIN_KEYMASTER_PATCHLEVEL()
{
    local OLD="ro.build.version.security_patch"
    local NEW="ro.vendor.keymaster.os_patchlvl"
    local LEVEL CONTEXTS REL

    LEVEL="$(sed -n "s/^${OLD//./\\.}=//p" "$WORK_DIR/system/system/build.prop" 2> /dev/null | tail -n 1)"
    if ! [[ "$LEVEL" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        echo "E9810: Cannot pin the Keymaster patch level: no $OLD in system build.prop" >&2
        return 1
    fi
    echo "- Pinning the restored Keymaster 3.0 OS patch level to $LEVEL ($NEW)"

    for REL in \
        "lib/libkeymaster3device.so" \
        "lib64/libkeymaster3device.so" \
        "lib64/libkeymaster_helper_vendor.so" \
        "lib64/libsoftkeymasterdevice.so" \
        "lib64/libpuresoftkeymasterdevice.so"; do
        [ -f "$WORK_DIR/vendor/$REL" ] || continue
        if ! python3 - "$WORK_DIR/vendor/$REL" "$OLD" "$NEW" <<'PY'
import sys
path, old, new = sys.argv[1], sys.argv[2].encode() + b"\0", sys.argv[3].encode() + b"\0"
assert len(old) == len(new)
data = open(path, "rb").read()
if data.count(new) == 1 and data.count(old) == 0:
    sys.exit(0)
if data.count(old) != 1:
    sys.exit(f"{path}: expected one {old!r}, found {data.count(old)}")
open(path, "wb").write(data.replace(old, new, 1))
PY
        then
            echo "E9810: Keymaster patch-level pin failed: $REL" >&2
            return 1
        fi
    done

    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "$NEW" "$LEVEL"

    CONTEXTS="$WORK_DIR/vendor/etc/selinux/vendor_property_contexts"
    [ -f "$CONTEXTS" ] || {
        echo "E9810: Missing $CONTEXTS" >&2
        return 1
    }
    sed -i "\|^${NEW//./\\.}[[:space:]]|d" "$CONTEXTS"
    [ -z "$(tail -c 1 "$CONTEXTS")" ] || echo >> "$CONTEXTS"
    printf '%s u:object_r:vendor_security_patch_level_prop:s0 exact string\n' "$NEW" >> "$CONTEXTS"
}

_EXYNOS9810_SET_MANIFEST_KEYMASTER3()
{
    local MANIFEST="$WORK_DIR/vendor/etc/vintf/manifest.xml"

    [ -f "$MANIFEST" ] || return 0

    python3 - "$MANIFEST" <<'PY'
import re
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
block_re = re.compile(r'[ \t]*<hal\b[^>]*>.*?</hal>[ \t]*\n?', re.S)
seen = 0


def repl(match):
    global seen
    block = match.group(0)
    if '<name>android.hardware.keymaster</name>' not in block:
        return block
    seen += 1
    if seen > 1:
        return ''
    indent = re.match(r'[ \t]*', block).group(0)
    transport = re.search(r'<transport[^>]*>.*?</transport>', block, re.S)
    transport = transport.group(0) if transport else '<transport>hwbinder</transport>'
    inner = indent + '    '
    return (
        f'{indent}<hal format="hidl">\n'
        f'{inner}<name>android.hardware.keymaster</name>\n'
        f'{inner}{transport}\n'
        f'{inner}<version>3.0</version>\n'
        f'{inner}<interface>\n'
        f'{inner}    <name>IKeymasterDevice</name>\n'
        f'{inner}    <instance>default</instance>\n'
        f'{inner}</interface>\n'
        f'{inner}<fqname>@3.0::IKeymasterDevice/default</fqname>\n'
        f'{indent}</hal>\n'
    )


text = block_re.sub(repl, text)
if seen == 0:
    block = (
        '    <hal format="hidl">\n'
        '        <name>android.hardware.keymaster</name>\n'
        '        <transport>hwbinder</transport>\n'
        '        <version>3.0</version>\n'
        '        <interface>\n'
        '            <name>IKeymasterDevice</name>\n'
        '            <instance>default</instance>\n'
        '        </interface>\n'
        '        <fqname>@3.0::IKeymasterDevice/default</fqname>\n'
        '    </hal>\n'
    )
    text = text.replace('</manifest>', block + '</manifest>')
open(path, 'w', encoding='utf-8').write(text)
PY

    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/vintf/manifest.xml" \
        0 0 644 "u:object_r:vendor_configs_file:s0"
}

_EXYNOS9810_APPLY_STOCK_SECURITY_STACK()
{
    local ENTRY SRC RC

    [ -d "$TARGET_STOCK/vendor" ] || {
        echo "E9810: Target stock firmware is missing: $TARGET_STOCK/vendor" >&2
        return 1
    }

    echo "- Restoring stock $TARGET_FW Keymaster 3.0 and VNDK-29 ABI"

    # Retire the Note10 Lite Trustonic Keymaster 4 / CASS / VaultKeeper stack.
    # Its trustlets never become ready on the S9 family, so init restarts the
    # services forever and keystore2 never receives a working Keymaster.
    for ENTRY in \
        "lib64/libskeymaster4device.so" \
        "lib64/libkeymaster4_1support.so" \
        "lib64/android.hardware.keymaster@4.1.so" \
        "bin/cass" \
        "bin/vaultkeeperd" \
        "bin/vendor.samsung.hardware.security.vaultkeeper@2.0-service" \
        "etc/init/cass.rc" \
        "etc/init/vaultkeeper_common.rc" \
        "etc/vintf/manifest/vaultkeeper_manifest.xml" \
        "etc/vintf/manifest/android.hardware.keymaster@4.0.xml" \
        "etc/vintf/manifest/android.hardware.keymaster@4.1.xml" \
        "lib64/libsoft_attestation_cert.so" \
        "lib64/vendor.samsung.hardware.security.vaultkeeper@2.0.so" \
        "bin/hw/android.hardware.keymaster@4.0-service" \
        "etc/init/android.hardware.keymaster@4.0-service.rc"; do
        rm -rf "$WORK_DIR/vendor/$ENTRY"
        _EXYNOS9810_DELETE_METADATA "vendor" "vendor/$ENTRY" "/vendor/$ENTRY"
    done

    # The Keymaster 3.0 HAL and the AOSP core it links against must come from
    # the same stock firmware. Mixing the donor's newer VNDK33 keymaster core
    # with the stock HAL makes it fail to dlopen ("cannot locate symbol
    # keymaster::EcKeyFactory::CreateEmptyKey") and boot hangs at the splash.
    for ENTRY in \
        "bin/hw/android.hardware.keymaster@3.0-service" \
        "etc/init/android.hardware.keymaster@3.0-service.rc" \
        "lib/hw/android.hardware.keymaster@3.0-impl.so" \
        "lib64/hw/android.hardware.keymaster@3.0-impl.so" \
        "lib/libkeymaster3device.so" \
        "lib/libskeymaster3device.so" \
        "lib64/libkeymaster2_mdfpp.so" \
        "lib64/libkeymaster3device.so" \
        "lib64/libkeymaster_helper_vendor.so" \
        "lib64/libskeymaster3device.so"; do
        SRC="$TARGET_STOCK/vendor/$ENTRY"
        [ -f "$SRC" ] || {
            echo "E9810: Missing stock Keymaster component: $SRC" >&2
            return 1
        }
        mkdir -p "$(dirname "$WORK_DIR/vendor/$ENTRY")"
        cp -f "$SRC" "$WORK_DIR/vendor/$ENTRY"
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/$ENTRY" 0 0 644 "u:object_r:vendor_file:s0"
    done

    for ENTRY in \
        "lib/libkeymaster_portable.so" \
        "lib/libkeymaster_messages.so" \
        "lib/libpuresoftkeymasterdevice.so" \
        "lib/libsoftkeymasterdevice.so" \
        "lib/android.hardware.keymaster@3.0.so" \
        "lib64/libkeymaster_portable.so" \
        "lib64/libkeymaster_messages.so" \
        "lib64/libpuresoftkeymasterdevice.so" \
        "lib64/libsoftkeymasterdevice.so" \
        "lib64/android.hardware.keymaster@3.0.so"; do
        SRC="$TARGET_STOCK/system/system/${ENTRY%%/*}/vndk-29/${ENTRY#*/}"
        [ -f "$SRC" ] || {
            echo "E9810: Missing stock VNDK-29 component: $SRC" >&2
            return 1
        }
        mkdir -p "$(dirname "$WORK_DIR/vendor/$ENTRY")"
        cp -f "$SRC" "$WORK_DIR/vendor/$ENTRY"
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/$ENTRY" 0 0 644 "u:object_r:vendor_file:s0"
    done

    _EXYNOS9810_SET_METADATA_SAFE "vendor" \
        "vendor/bin/hw/android.hardware.keymaster@3.0-service" \
        0 2000 755 "u:object_r:hal_keymaster_default_exec:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" \
        "vendor/etc/init/android.hardware.keymaster@3.0-service.rc" \
        0 0 644 "u:object_r:vendor_configs_file:s0"

    RC="$WORK_DIR/vendor/etc/init/android.hardware.keymaster@3.0-service.rc"
    if [ -f "$RC" ] && ! grep -q 'interface android.hardware.keymaster@3.0::IKeymasterDevice default' "$RC"; then
        awk '
            {
                print
                if ($0 ~ /^service vendor\.keymaster-3-0 /) {
                    print "    interface android.hardware.keymaster@3.0::IKeymasterDevice default"
                }
            }
        ' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"
    fi

    _EXYNOS9810_ALIGN_TRUSTONIC_REGISTRY || return 1
    _EXYNOS9810_SET_MANIFEST_KEYMASTER3
    _EXYNOS9810_REPIN_KEYMASTER_PATCHLEVEL || return 1
}

_EXYNOS9810_APPLY_SOFTWARE_KEYMASTER4()
{
    local SRC="$EXYNOS9810_PATCH_DIR/keymaster4/vendor"
    local REL

    [ -x "$SRC/bin/hw/android.hardware.keymaster@4.0-service" ] || {
        echo "E9810: Missing software Keymaster 4.0 payload: $SRC" >&2
        return 1
    }

    echo "W: E9810: Installing the experimental software Keymaster 4.0 payload" >&2
    echo "W: E9810: It replaces the Keymaster support libraries restored from stock firmware" >&2

    while IFS= read -r -d '' REL; do
        REL="${REL#$SRC/}"
        mkdir -p "$(dirname "$WORK_DIR/vendor/$REL")"
        cp -a "$SRC/$REL" "$WORK_DIR/vendor/$REL"
        case "$REL" in
            bin/hw/*)
                _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/$REL" \
                    0 2000 755 "u:object_r:hal_keymaster_default_exec:s0"
                ;;
            etc/init/*)
                _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/$REL" \
                    0 0 644 "u:object_r:vendor_configs_file:s0"
                ;;
            *)
                _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/$REL" \
                    0 0 644 "u:object_r:vendor_file:s0"
                ;;
        esac
    done < <(find "$SRC" -type f -print0)
}

_EXYNOS9810_USE_SENSORS_HAL_1_0()
{
    # The Exynos9810 sensor libraries are legacy HAL 1.0 modules; the Note10
    # Lite vendor ships the 2.0 multihal service, which finds no sub-HAL and
    # registers nothing. Restore the stock 1.0 service and declare it in VINTF.
    local FW_VENDOR="$TARGET_STOCK/vendor"
    local MISSING=false
    local F

    for F in "bin/hw/android.hardware.sensors@1.0-service" \
             "etc/init/android.hardware.sensors@1.0-service.rc"; do
        [ -f "$FW_VENDOR/$F" ] || MISSING=true
    done
    for F in "lib/hw/android.hardware.sensors@1.0-impl.so" \
             "lib64/hw/android.hardware.sensors@1.0-impl.so" \
             "etc/sensors/hals.conf"; do
        [ -f "$WORK_DIR/vendor/$F" ] || MISSING=true
    done

    if $MISSING; then
        echo "- Keeping the 2.0 multihal sensors HAL (stock 1.0 components unavailable)"
        return 0
    fi

    echo "- Switching sensors HAL 2.0 multihal -> 1.0 service"

    install -D -m 755 "$FW_VENDOR/bin/hw/android.hardware.sensors@1.0-service" \
        "$WORK_DIR/vendor/bin/hw/android.hardware.sensors@1.0-service" || return 1
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/bin/hw/android.hardware.sensors@1.0-service" \
        0 2000 755 "u:object_r:hal_sensors_default_exec:s0"

    install -D -m 644 "$FW_VENDOR/etc/init/android.hardware.sensors@1.0-service.rc" \
        "$WORK_DIR/vendor/etc/init/android.hardware.sensors@1.0-service.rc" || return 1
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/init/android.hardware.sensors@1.0-service.rc" \
        0 0 644 "u:object_r:vendor_configs_file:s0"

    for F in "bin/hw/android.hardware.sensors@2.0-service.multihal" \
             "etc/init/android.hardware.sensors@2.0-service-multihal.rc" \
             "etc/vintf/manifest/android.hardware.sensors@2.0-multihal.xml"; do
        if [ -e "$WORK_DIR/vendor/$F" ]; then
            rm -f "$WORK_DIR/vendor/$F"
            _EXYNOS9810_DELETE_METADATA "vendor" "vendor/$F" "/vendor/$F"
        fi
    done

    mkdir -p "$WORK_DIR/vendor/etc/vintf/manifest"
    cat > "$WORK_DIR/vendor/etc/vintf/manifest/android.hardware.sensors@1.0.xml" <<'EOF'
<manifest version="1.0" type="device">
    <hal format="hidl">
        <name>android.hardware.sensors</name>
        <transport>hwbinder</transport>
        <version>1.0</version>
        <interface>
            <name>ISensors</name>
            <instance>default</instance>
        </interface>
        <fqname>@1.0::ISensors/default</fqname>
    </hal>
</manifest>
EOF
    _EXYNOS9810_SET_METADATA_SAFE "vendor" \
        "vendor/etc/vintf/manifest/android.hardware.sensors@1.0.xml" \
        0 0 644 "u:object_r:vendor_configs_file:s0"
}

_EXYNOS9810_FINAL_WRITE_PHYSICAL_FSTABS()
{
    local FSTAB

    echo "- Writing physical Exynos9810 filesystem tables"
    mkdir -p "$WORK_DIR/vendor/etc"

    for FSTAB in fstab.samsungexynos9810 fstab.exynos9810; do
        cat > "$WORK_DIR/vendor/etc/$FSTAB" <<'EOF'
# Android fstab file for legacy Exynos9810 physical partitions.
# First-stage system/vendor/odm mounts are supplied by the boot DTB.

#<src>                                                  <mnt_point>             <type>  <mnt_flags and options>                                                                  <fs_mgr_flags>

##/dev/block/platform/11120000.ufs/by-name/SYSTEM       /system                 ext4    ro                                                                                       wait,first_stage_mount
##/dev/block/platform/11120000.ufs/by-name/VENDOR       /vendor                 ext4    ro                                                                                       wait,first_stage_mount
##/dev/block/platform/11120000.ufs/by-name/ODM          /odm                    ext4    ro                                                                                       wait,first_stage_mount

/dev/block/platform/11120000.ufs/by-name/CACHE          /cache                  ext4    noatime,nosuid,nodev,noauto_da_alloc,discard,journal_checksum,data=ordered,errors=panic  wait,check
/dev/block/platform/11120000.ufs/by-name/USERDATA       /data                   ext4    noatime,nosuid,nodev,noauto_da_alloc,discard,journal_checksum,data=ordered,errors=panic  wait,check,quota,reservedsize=128M,length=-20480
/dev/block/platform/11120000.ufs/by-name/USERDATA       /data                   f2fs    noatime,nosuid,nodev,discard,usrquota,grpquota,fsync_mode=nobarrier,reserve_root=32768,resgid=5678 wait,check,quota,reservedsize=128M,checkpoint=fs,length=-20480
/dev/block/platform/11120000.ufs/by-name/EFS            /mnt/vendor/efs         ext4    noatime,nosuid,nodev,noauto_da_alloc,discard,journal_checksum,data=ordered,errors=panic  wait,check
/dev/block/platform/11120000.ufs/by-name/CPEFS          /mnt/vendor/cpefs       ext4    noatime,nosuid,nodev,noauto_da_alloc,discard,journal_checksum,data=ordered,errors=panic  wait,check,nofail
/dev/block/platform/11120000.ufs/by-name/MISC           /misc                   emmc    defaults                                                                                 defaults

/dev/block/platform/11120000.ufs/by-name/HIDDEN         /preload                ext4    noatime,nosuid,nodev,noauto_da_alloc,discard,journal_checksum,data=ordered,errors=panic  voldmanaged=preload:auto,check
/devices/platform/11500000.dwmmc2/mmc_host*             auto                    vfat    defaults                                                                                 voldmanaged=sdcard:auto
/devices/platform/10c00000.usb/10c00000.dwc3*           auto                    auto    defaults                                                                                 voldmanaged=usb:auto

/dev/block/zram0                                        none                    swap    defaults                                                                                 zramsize=50%,max_comp_streams=8,auto_configure
EOF
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/$FSTAB" 0 0 644 "u:object_r:vendor_configs_file:s0"
        if [ "$FSTAB" = "fstab.samsungexynos9810" ]; then
            sed -i '1c\# Android fstab file for Galaxy S9/S9+/Note9 physical partitions.' \
                "$WORK_DIR/vendor/etc/$FSTAB"
            sed -i '/by-name\/HIDDEN/i\# VOLD - fstab.samsungexynos9810' \
                "$WORK_DIR/vendor/etc/$FSTAB"
            sed -i '/^\/dev\/block\/zram0/i\# Samsung RAM Plus' \
                "$WORK_DIR/vendor/etc/$FSTAB"
        else
            sed -i '2c\# Kept in sync with fstab.samsungexynos9810 for services that request the SoC fstab name.' \
                "$WORK_DIR/vendor/etc/$FSTAB"
        fi
        grep -q '/dev/block/platform/11120000.ufs/by-name/USERDATA[[:space:]]*/data[[:space:]]*f2fs' \
            "$WORK_DIR/vendor/etc/$FSTAB" || {
            echo "E9810: Final Exynos9810 $FSTAB is missing the f2fs USERDATA fallback" >&2
            return 1
        }
        if grep -q 'forceencrypt=footer' "$WORK_DIR/vendor/etc/$FSTAB"; then
            echo "E9810: Final Exynos9810 $FSTAB still enables incompatible forceencrypt=footer" >&2
            return 1
        fi
    done
}

_EXYNOS9810_ADD_METADATA_BIND_MOUNT()
{
    local RC

    for RC in \
        "$WORK_DIR/vendor/etc/init/hw/init.samsungexynos9810.rc" \
        "$WORK_DIR/vendor/etc/init/init.samsungexynos9810.rc"; do
        [ -f "$RC" ] || continue

        python3 - "$RC" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()

# Drop a previous insertion so incremental work dirs stay idempotent.
text = re.sub(
    r"\n[ \t]*# UN1CA Exynos9810 metadata bind mount.*?restorecon_recursive /metadata(?:/ksu)?\n",
    "\n",
    text,
    flags=re.S,
)

block = (
    "\n    # UN1CA Exynos9810 metadata bind mount for devices without a metadata partition.\n"
    "    mkdir /cache/metadata 0771 root system\n"
    "    mount none /cache/metadata /metadata bind\n"
    "    restorecon_recursive /metadata\n"
    "    mkdir /metadata/ksu 0755 root root\n"
    "    restorecon_recursive /metadata/ksu\n"
)

match = re.search(r"(?m)^([ \t]*mount_all [^\n]*--late[^\n]*)$", text)
if match:
    text = text[:match.end()] + block.rstrip("\n") + text[match.end():]
else:
    text = text.rstrip("\n") + "\n\non late-fs" + block + "\n"

path.write_text(text)
PY
        echo "- Added the /metadata bind mount to ${RC#$WORK_DIR/}"
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "${RC#$WORK_DIR/}" \
            0 0 644 "u:object_r:vendor_configs_file:s0"
    done
}

_EXYNOS9810_REMOVE_DEBUG_INIT_RCS()
{
    local REL

    for REL in \
        "vendor/etc/init/unica_enforcing_vendor_debug.rc" \
        "vendor/etc/init/unica_exynos9810_trace.rc"; do
        [ -e "$WORK_DIR/$REL" ] || continue
        echo "- Removing debug init script /$REL"
        rm -f "$WORK_DIR/$REL"
        _EXYNOS9810_DELETE_METADATA "vendor" "$REL" "/$REL"
    done
}

_EXYNOS9810_APPLY_LEGACY_VENDOR_COMPAT()
{
    echo "- Applying legacy vendor compatibility props"

    _EXYNOS9810_DELETE_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.boot.dynamic_partitions"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "dalvik.vm.dex2oat64.enabled" "true"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.incremental.enable" "yes"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.hardware.keystore" "mdfpp"
    _EXYNOS9810_DELETE_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.hardware.keystore_desede"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.security.keystore.keytype" "gak"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.zygote.disable_gl_preload" "true"
}

_EXYNOS9810_PATCH_FINAL_VENDOR_BOOT_COMPAT()
{
    local RC

    echo "- Applying final vendor boot compatibility props"

    if [ "$EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY" = "true" ]; then
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.vendor.build.security_patch" "2023-07-01"
    else
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.vendor.build.security_patch" "2026-05-05"
    fi
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.hardware.keystore" "mdfpp"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.security.keystore.keytype" "gak"
    _EXYNOS9810_DELETE_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.hardware.keystore_desede"

    RC="$WORK_DIR/vendor/etc/init/android.hardware.health@2.1-service-samsung.rc"
    if [ -f "$RC" ] && ! grep -q 'interface android.hardware.health@2.1::IHealth default' "$RC"; then
        awk '
            {
                print
                if ($0 ~ /^service health-hal-2-1-samsung /) {
                    print "    interface android.hardware.health@2.1::IHealth default"
                }
            }
        ' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"
    fi
    if [ -f "$RC" ] && ! grep -q 'interface android.hardware.health@2.0::IHealth default' "$RC"; then
        awk '
            {
                print
                if ($0 ~ /^service health-hal-2-1-samsung /) {
                    print "    interface android.hardware.health@2.0::IHealth default"
                }
            }
        ' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"
    fi

    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/build.prop" 0 0 644 "u:object_r:vendor_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/etc/init/android.hardware.health@2.1-service-samsung.rc" \
        0 0 644 "u:object_r:vendor_configs_file:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/bin/hw/android.hardware.gatekeeper@1.0-service" \
        0 0 755 "u:object_r:hal_gatekeeper_default_exec:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/bin/hw/android.hardware.health@2.1-service-samsung" \
        0 0 755 "u:object_r:hal_health_default_exec:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/bin/secril_config_svc" \
        0 2000 755 "u:object_r:vendor_secril_config_svc_exec:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/bin/hw/lhd" 0 0 755 "u:object_r:lhd_exec:s0"
    _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/bin/hw/gpsd" 0 0 755 "u:object_r:gpsd_exec:s0"
}

_EXYNOS9810_APPLY_TARGET_IDENTITY()
{
    local MODEL NAME INCREMENTAL FIRST_API FILE PREFIX

    case "$TARGET_CODENAME" in
        starlte)
            MODEL="SM-G960F"
            NAME="starltexx"
            INCREMENTAL="G960FXXUHFVG4"
            FIRST_API=26
            ;;
        star2lte)
            MODEL="SM-G965F"
            NAME="star2ltexx"
            INCREMENTAL="G965FXXUHFVG4"
            FIRST_API=26
            ;;
        crownlte)
            MODEL="SM-N960F"
            NAME="crownltexx"
            INCREMENTAL="N960FXXUHFVG4"
            FIRST_API=27
            ;;
        *)
            echo "E9810: Unsupported Exynos9810 target: $TARGET_CODENAME" >&2
            return 1
            ;;
    esac

    echo "- Applying $TARGET_CODENAME product/vendor identity"

    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/system/system/build.prop" "ro.product.device" "$TARGET_CODENAME"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/system/system/build.prop" "ro.product.model" "$MODEL"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/system/system/build.prop" "ro.product.name" "$NAME"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/system/system/build.prop" "ro.build.flavor" "$NAME-user"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/system/system/build.prop" "ro.factory.model" "$MODEL"

    for FILE in \
        "$WORK_DIR/vendor/build.prop:vendor" \
        "$WORK_DIR/vendor/vendor_dlkm/etc/build.prop:vendor_dlkm" \
        "$WORK_DIR/vendor/odm_dlkm/etc/build.prop:odm_dlkm" \
        "$WORK_DIR/odm/etc/build.prop:odm"; do
        PREFIX="${FILE##*:}"
        FILE="${FILE%:*}"
        [ -f "$FILE" ] || continue

        _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.brand" "samsung"
        _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.manufacturer" "samsung"

        if [ "$EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY" = "true" ] && \
                [ "$PREFIX" != "odm" ]; then
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.device" "r7"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.model" "SM-N770F"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.name" "r7naxx"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.$PREFIX.build.fingerprint" \
                "samsung/r7naxx/r7:13/TP1A.220624.014/N770FXXS8GVI2:user/release-keys"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.$PREFIX.build.version.incremental" "N770FXXS8GVI2"
        else
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.device" "$TARGET_CODENAME"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.model" "$MODEL"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.$PREFIX.name" "$NAME"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.$PREFIX.build.fingerprint" \
                "samsung/$NAME/$TARGET_CODENAME:10/QP1A.190711.020/$INCREMENTAL:user/release-keys"
            _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.$PREFIX.build.version.incremental" "$INCREMENTAL"
        fi
        _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.factory.model" "$MODEL"
    done

    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.vendor.build.version.sdk" "33"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.vndk.version" "33"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.product.board" "exynos9810"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.hardware.gralloc" "exynos9810"
    _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.board.platform" "universal9810"
    if [ "$EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY" = "true" ]; then
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.product.first_api_level" "29"
        sed -i '/^ro\.board\.first_api_level=/d; /^ro\.vendor\.api_level=/d; /^ro\.board\.api_level=/d' \
            "$WORK_DIR/vendor/build.prop" 2> /dev/null || true
    else
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.product.first_api_level" "$FIRST_API"
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.board.first_api_level" "$FIRST_API"
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.vendor.api_level" "33"
        _EXYNOS9810_SET_BUILD_PROP "$WORK_DIR/vendor/build.prop" "ro.board.api_level" "33"
    fi

    for FILE in \
        "$WORK_DIR/system/system/product/etc/build.prop" \
        "$WORK_DIR/system/product/etc/build.prop"; do
        _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.page_size" "4096"
        _EXYNOS9810_SET_BUILD_PROP "$FILE" "ro.product.cpu.pagesize.max" "4096"
    done
}

_EXYNOS9810_RESTORE_SOURCE_SYSTEM_SYMLINKS()
{
    local MANIFEST="$EXYNOS9810_METADATA_DIR/source_system_symlinks"
    local REL TARGET DST RESTORED=0

    [ -f "$MANIFEST" ] || {
        echo "E9810: Missing source SYSTEM symlink manifest" >&2
        return 1
    }

    while IFS=$'\t' read -r REL TARGET; do
        case "$REL" in
            ""|\#*) continue ;;
        esac

        DST="$WORK_DIR/system/$REL"
        if [ -L "$DST" ]; then
            if [ "$(readlink "$DST")" != "$TARGET" ]; then
                rm -f -- "$DST"
                ln -s "$TARGET" "$DST" || return 1
                RESTORED=$((RESTORED + 1))
            fi
        elif [ ! -e "$DST" ]; then
            mkdir -p "$(dirname "$DST")"
            ln -s "$TARGET" "$DST" || return 1
            RESTORED=$((RESTORED + 1))
        fi
    done < "$MANIFEST"

    echo "- Restored $RESTORED missing source SYSTEM symlinks"

    while read -r REL TARGET; do
        DST="$WORK_DIR/system/$REL"
        if [ ! -L "$DST" ] || [ "$(readlink "$DST")" != "$TARGET" ]; then
            echo "E9810: Required SYSTEM symlink is missing: /$REL -> $TARGET" >&2
            return 1
        fi
    done <<'EOF'
system/bin/app_process app_process64
system/bin/getprop toolbox
system/bin/ls toybox
system/bin/mount toybox
system/bin/ueventd init
EOF
}

_EXYNOS9810_REMOVE_STALE_PRECOMPILED_SEPOLICY()
{
    local FILE REL

    echo "- Removing stale vendor/ODM precompiled SELinux policies"

    for FILE in \
        "vendor/etc/selinux/precompiled_sepolicy" \
        "vendor/etc/selinux/precompiled_sepolicy.plat_sepolicy_and_mapping.sha256" \
        "vendor/etc/selinux/precompiled_sepolicy.system_ext_sepolicy_and_mapping.sha256" \
        "odm/etc/selinux/precompiled_sepolicy" \
        "odm/etc/selinux/precompiled_sepolicy.plat_sepolicy_and_mapping.sha256" \
        "odm/etc/selinux/precompiled_sepolicy.system_ext_sepolicy_and_mapping.sha256"; do
        for REL in "$WORK_DIR/$FILE" "$WORK_DIR/system/$FILE" "$WORK_DIR/system/system/$FILE"; do
            rm -f "$REL"
        done
        case "$FILE" in
            vendor/*)
                _EXYNOS9810_DELETE_METADATA "vendor" "$FILE" "/$FILE"
                ;;
            odm/*)
                _EXYNOS9810_DELETE_METADATA "odm" "$FILE" "/$FILE"
                ;;
        esac
        _EXYNOS9810_DELETE_METADATA "system" "$FILE" "/$FILE"
    done
}

_EXYNOS9810_APPLY_GRAPHICS_COMPAT()
{
    local ROOT="$EXYNOS9810_PATCH_DIR/exynos9810_graphics"
    local REL SRC DST LABEL

    [ -d "$ROOT" ] || {
        echo "E9810: Missing graphics compatibility payload: $ROOT" >&2
        return 1
    }

    echo "W: E9810: Installing the experimental A16 graphics compatibility libraries" >&2

    for REL in \
        lib/android.hardware.graphics.mapper@2.0.so \
        lib/android.hardware.graphics.mapper@2.1.so \
        lib/libgralloctypes.so \
        lib/libnativewindow.so \
        lib64/android.hardware.graphics.mapper@2.0.so \
        lib64/android.hardware.graphics.mapper@2.1.so \
        lib64/libgralloctypes.so \
        lib64/libnativewindow.so; do
        SRC="$ROOT/system/$REL"
        [ -f "$SRC" ] || {
            echo "E9810: Missing system graphics component: $SRC" >&2
            return 1
        }
        DST="$WORK_DIR/system/system/$REL"
        mkdir -p "$(dirname "$DST")"
        cp -af "$SRC" "$DST" || return 1
        case "$REL" in
            *android.hardware.graphics.mapper*|*libgralloctypes*)
                LABEL="u:object_r:same_process_hal_file:s0"
                ;;
            *)
                LABEL="u:object_r:system_lib_file:s0"
                ;;
        esac
        _EXYNOS9810_SET_METADATA_SAFE "system" "system/$REL" 0 0 644 "$LABEL"
    done

    for REL in \
        lib/libgralloctypes-v33.so \
        lib64/libgralloctypes-v33.so \
        lib64/stock-vndk29-graphics/android.hardware.graphics.allocator@2.0.so \
        lib64/stock-vndk29-graphics/android.hardware.graphics.common@1.0.so \
        lib64/stock-vndk29-graphics/android.hardware.graphics.mapper@2.0.so \
        lib64/stock-vndk29-graphics/libc++.graphics.so; do
        SRC="$ROOT/vendor/$REL"
        [ -f "$SRC" ] || {
            echo "E9810: Missing vendor graphics component: $SRC" >&2
            return 1
        }
        DST="$WORK_DIR/vendor/$REL"
        mkdir -p "$(dirname "$DST")"
        cp -af "$SRC" "$DST" || return 1
        _EXYNOS9810_SET_METADATA_SAFE "vendor" "vendor/$REL" 0 0 644 "u:object_r:vendor_file:s0"
    done
}

_EXYNOS9810_FIX_SYSTEM_PERMISSION_CASE()
{
    local UPPER="$WORK_DIR/system/system/etc/Permissions"
    local LOWER="$WORK_DIR/system/system/etc/permissions"

    [ -d "$UPPER" ] || return 0
    if [ -d "$LOWER" ] && [ "$UPPER" -ef "$LOWER" ]; then
        [ -f "$WORK_DIR/configs/fs_config-system" ] && \
            sed -i 's|system/etc/Permissions|system/etc/permissions|g' "$WORK_DIR/configs/fs_config-system" || true
        [ -f "$WORK_DIR/configs/file_context-system" ] && \
            sed -i 's|/system/etc/Permissions|/system/etc/permissions|g' "$WORK_DIR/configs/file_context-system" || true
        return 0
    fi

    echo "- Normalizing /system/etc/permissions directory case"
    mkdir -p "$LOWER"
    cp -a "$UPPER"/. "$LOWER"/
    rm -rf "$UPPER"

    [ -f "$WORK_DIR/configs/fs_config-system" ] && \
        sed -i 's|system/etc/Permissions|system/etc/permissions|g' "$WORK_DIR/configs/fs_config-system" || true
    [ -f "$WORK_DIR/configs/file_context-system" ] && \
        sed -i 's|/system/etc/Permissions|/system/etc/permissions|g' "$WORK_DIR/configs/file_context-system" || true
}

_EXYNOS9810_RESTORE_VENDOR_BIN_GROUPS()
{
    local ROOT="$WORK_DIR/vendor/bin"
    local FS_CONFIG="$WORK_DIR/configs/fs_config-vendor"
    local ENTRY
    local REL
    local MODE

    [ -d "$ROOT" ] || return 0
    touch "$FS_CONFIG"

    # Samsung vendor executables use group 2000 (shell). The donor metadata and
    # the appends above can leave individual binaries with group 0; normalize
    # the whole tree once, after every other metadata edit.
    while IFS= read -r -d '' ENTRY; do
        REL="vendor/bin${ENTRY#$ROOT}"
        MODE="$(_EXYNOS9810_DEFAULT_MODE "vendor" "$REL" "$ENTRY")"
        _EXYNOS9810_SET_FS_CONFIG_SAFE "vendor" "$REL" 0 2000 "$MODE"
    done < <(find "$ROOT" -mindepth 0 -print0)
}

_EXYNOS9810_VERIFY()
{
    local MANIFEST="$WORK_DIR/vendor/etc/vintf/manifest.xml"
    local ENTRY REL

    for ENTRY in \
        "vendor/bin/hw/android.hardware.keymaster@3.0-service" \
        "vendor/etc/init/android.hardware.keymaster@3.0-service.rc" \
        "vendor/lib/hw/android.hardware.keymaster@3.0-impl.so" \
        "vendor/lib64/hw/android.hardware.keymaster@3.0-impl.so" \
        "vendor/lib/libkeymaster3device.so" \
        "vendor/lib/libskeymaster3device.so" \
        "vendor/lib64/libkeymaster2_mdfpp.so" \
        "vendor/lib64/libkeymaster3device.so" \
        "vendor/lib64/libkeymaster_helper_vendor.so" \
        "vendor/lib64/libskeymaster3device.so" \
        "vendor/lib64/libsoftkeymasterdevice.so" \
        "vendor/etc/fstab.samsungexynos9810" \
        "vendor/etc/fstab.exynos9810" \
        "odm/etc/build.prop"; do
        [ -e "$WORK_DIR/$ENTRY" ] || {
            echo "E9810: Required boot component is missing: /$ENTRY" >&2
            return 1
        }
    done

    if [ "$EXYNOS9810_ENABLE_SOFTWARE_KEYMASTER4" != "true" ]; then
        for ENTRY in \
            "vendor/bin/hw/android.hardware.keymaster@4.0-service" \
            "vendor/etc/init/android.hardware.keymaster@4.0-service.rc" \
            "vendor/lib64/libskeymaster4device.so" \
            "vendor/bin/cass" \
            "vendor/bin/vaultkeeperd" \
            "vendor/etc/init/cass.rc" \
            "vendor/etc/init/vaultkeeper_common.rc"; do
            [ -e "$WORK_DIR/$ENTRY" ] && {
                echo "E9810: Incompatible security component remains: /$ENTRY" >&2
                return 1
            }
        done
    fi

    [ -f "$MANIFEST" ] || {
        echo "E9810: Vendor manifest is missing: $MANIFEST" >&2
        return 1
    }
    if ! python3 - "$MANIFEST" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
blocks = re.findall(r"<hal\b[^>]*>.*?</hal>", text, re.S)
keymaster = [b for b in blocks if "<name>android.hardware.keymaster</name>" in b]
if len(keymaster) != 1:
    sys.exit(f"expected one keymaster HAL block, found {len(keymaster)}")
block = keymaster[0]
if "<version>3.0</version>" not in block:
    sys.exit("keymaster HAL block does not declare 3.0")
if "@3.0::IKeymasterDevice/default" not in block:
    sys.exit("keymaster HAL block does not declare @3.0::IKeymasterDevice/default")
for forbidden in ("<version>4.0</version>", "@4.0::IKeymasterDevice"):
    if forbidden in block:
        sys.exit(f"keymaster HAL block still declares {forbidden}")
PY
    then
        echo "E9810: Vendor manifest does not declare Keymaster 3.0 only" >&2
        return 1
    fi

    if [ "$EXYNOS9810_ENABLE_SOFTWARE_KEYMASTER4" != "true" ]; then
        # libsoftkeymasterdevice.so (VNDK-29) must find its keymaster core ABI.
        grep -qaF '_ZNK9keymaster12EcKeyFactory14CreateEmptyKeyEONS_16AuthorizationSetES2_PNS_9UniquePtrINS_13AsymmetricKeyENS_13DefaultDeleteIS4_EEEE' \
            "$WORK_DIR/vendor/lib64/libkeymaster_portable.so" || {
            echo "E9810: vendor libkeymaster_portable.so does not match the Keymaster 3.0 (VNDK-29) ABI" >&2
            return 1
        }
        for ENTRY in \
            libkeymaster_portable.so \
            libkeymaster_messages.so \
            libpuresoftkeymasterdevice.so \
            libsoftkeymasterdevice.so \
            android.hardware.keymaster@3.0.so; do
            if ! python3 - "$WORK_DIR/vendor/lib64/$ENTRY" \
                "$TARGET_STOCK/system/system/lib64/vndk-29/$ENTRY" <<'PY'
import sys

built, stock = (open(p, "rb").read() for p in sys.argv[1:3])
pinned = b"ro.vendor.keymaster.os_patchlvl\0"
sys.exit(0 if built.replace(pinned, b"ro.build.version.security_patch\0") == stock else 1)
PY
            then
                echo "E9810: vendor/lib64/$ENTRY is not the stock VNDK-29 build the Keymaster 3.0 HAL needs" >&2
                return 1
            fi
        done
    fi

    [ ! -e "$WORK_DIR/vendor/app/mcRegistry/ffffffffd0000000000000000000000a.tlbin" ] || {
        echo "E9810: Mismatched Trustonic secure driver remains: ...0000000a.tlbin" >&2
        return 1
    }
    for REL in $(grep -ho -- '-r /vendor/app/mcRegistry/[^ ]*' \
            "$WORK_DIR/vendor/etc/init/mobicore.rc" 2> /dev/null | awk '{print $2}'); do
        [ -f "$WORK_DIR$REL" ] || {
            echo "E9810: mobicore.rc registers a missing trustlet: $REL" >&2
            return 1
        }
    done

    grep -q '/dev/block/platform/11120000.ufs/by-name/USERDATA[[:space:]]*/data[[:space:]]*f2fs' \
        "$WORK_DIR/vendor/etc/fstab.samsungexynos9810" || {
        echo "E9810: Final fstab.samsungexynos9810 is missing the f2fs USERDATA fallback" >&2
        return 1
    }
    grep -q '^ro\.security\.cass\.feature=0$' "$WORK_DIR/vendor/build.prop" || {
        echo "E9810: vendor build.prop is missing ro.security.cass.feature=0" >&2
        return 1
    }
    if grep -Rqs '^ro\.security\.cass\.feature=1' \
            "$WORK_DIR/vendor/build.prop" \
            "$WORK_DIR/odm/etc/build.prop" \
            "$WORK_DIR/system/odm/etc/build.prop" \
            "$WORK_DIR/system/system/build.prop"; then
        echo "E9810: A legacy CASS feature prop is still enabled; enforcing kernels may bootloop" >&2
        return 1
    fi
    grep -q '^ro\.vendor\.keymaster\.os_patchlvl=' "$WORK_DIR/vendor/build.prop" || {
        echo "E9810: vendor build.prop is missing the Keymaster OS patch level" >&2
        return 1
    }

    if ! grep -qF '(allow hal_keymaster_default sec_poc_file' \
            "$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil" 2> /dev/null; then
        echo "W: E9810: vendor policy lacks the Keymaster sec_poc_file rules; boot permissive first" >&2
    fi

    if [ "$EXYNOS9810_APPLY_SUPPLEMENTARY_SEPOLICY" = "true" ]; then
        echo "W: E9810: Supplementary SELinux rules are not implemented for fourteen yet" >&2
    fi
}

echo ""
echo "- Exynos9810 fourteen final boot restore"

_EXYNOS9810_RESTORE_VENDOR_BASELINE || return 1
_EXYNOS9810_RESTORE_ODM_BASELINE || return 1
_EXYNOS9810_APPLY_STOCK_SECURITY_STACK || return 1
if [ "$EXYNOS9810_ENABLE_SOFTWARE_KEYMASTER4" = "true" ]; then
    _EXYNOS9810_APPLY_SOFTWARE_KEYMASTER4 || return 1
fi
_EXYNOS9810_USE_SENSORS_HAL_1_0 || return 1
_EXYNOS9810_DISABLE_FINAL_SECURITY_FEATURE_PROPS
_EXYNOS9810_FINAL_WRITE_PHYSICAL_FSTABS || return 1
_EXYNOS9810_ADD_METADATA_BIND_MOUNT || return 1
_EXYNOS9810_REMOVE_DEBUG_INIT_RCS
_EXYNOS9810_APPLY_LEGACY_VENDOR_COMPAT
_EXYNOS9810_PATCH_FINAL_VENDOR_BOOT_COMPAT
_EXYNOS9810_REMOVE_STALE_PRECOMPILED_SEPOLICY
if [ "$EXYNOS9810_APPLY_GRAPHICS_COMPAT" = "true" ]; then
    _EXYNOS9810_APPLY_GRAPHICS_COMPAT || return 1
fi
_EXYNOS9810_APPLY_TARGET_IDENTITY || return 1
_EXYNOS9810_RESTORE_SOURCE_SYSTEM_SYMLINKS || return 1
_EXYNOS9810_FIX_SYSTEM_PERMISSION_CASE
_EXYNOS9810_RESTORE_VENDOR_BIN_GROUPS
_EXYNOS9810_VERIFY || return 1

_EXYNOS9810_DEDUP_METADATA "system"
_EXYNOS9810_DEDUP_METADATA "vendor"
_EXYNOS9810_DEDUP_METADATA "odm"
_EXYNOS9810_SANITIZE_METADATA "system" "u:object_r:system_file:s0"
_EXYNOS9810_SANITIZE_METADATA "vendor" "u:object_r:vendor_file:s0"
_EXYNOS9810_SANITIZE_METADATA "odm" "u:object_r:vendor_file:s0"

echo "- Exynos9810 fourteen boot restore complete"
