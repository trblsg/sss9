# Exynos9810 fourteen final boot restore

This module is the final build stage for the Exynos9810 `fourteen` port. It runs
after every `unica/patches` and `unica/mods` module, immediately before APKs and
JARs are recompiled, and assembles the vendor/ODM image that the legacy
Exynos9810 boot chain can actually start.

It is a build-time module (`SKIPUNZIP=1`); it edits the work directory directly
instead of copying a payload tree.

## Why a final stage is required

Upstream UN1CA builds against the source firmware's vendor. For this port the
source is a Galaxy S24 (Exynos) and the target is a Galaxy S9/S9+/Note9 with a
legacy, non-dynamic partition layout. The upstream SELinux module also appends
its rules to the target stock vendor before this module runs. Replacing the
vendor earlier would lose those rules; replacing it later would lose the final
image. This module therefore runs last and rebuilds the boot-critical vendor
state from known-good inputs.

## Boot-only scope

The milestone is a device that reaches the boot animation and `adbd`, not full
feature parity. The module deliberately covers only:

- the Note10 Lite VNDK 33 vendor and ODM baseline;
- the stock Galaxy S9/S9+/Note9 Keymaster 3.0 stack and its VNDK-29 ABI;
- the stock sensors HAL 1.0 service;
- physical-partition fstabs for the repartitioned layout;
- a `/metadata` bind mount for devices without a metadata partition;
- the compatibility properties, target identity and SYSTEM symlinks the
  fourteen system image expects.

Audio, camera, RIL, Wi-Fi, Smart View and supplementary SELinux policy are not
ported here yet. Boot with a permissive kernel first, then turn real denials
into policy.

The common Note10 Lite vendor/ODM baseline is used for all three targets. The
per-target A16 hardware overlay (camera, audio, NFC) is not part of this
milestone: its payload is not present in this repository. Add it only after the
common baseline boots, so hardware changes cannot hide boot regressions.

## Required firmware

Two firmware trees must be present under `$FW_DIR`:

| Tree | Default | Purpose |
| --- | --- | --- |
| Target stock firmware | `$FW_DIR/SM-G960F_PHN`, `SM-G965F_PHN` or `SM-N960F_PHN` | Keymaster 3.0, VNDK-29 libraries, Trustonic registry, CSC |
| Vendor donor | `$FW_DIR/SM-N770F_PHN` | VNDK 33 vendor and ODM baseline |

The vendor donor is a Note10 Lite (SM-N770F) Android 13 firmware. The A16 port
called this baseline "HXA3"; any Note10 Lite Android 13 package that ships a
VNDK 33 vendor and ODM works, because the donor's own build identity is pinned
separately (see `EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY`).

### Providing the donor

Preferred, when an IMEI is available: add the donor to the target config so the
normal download/extract flow handles it.

```sh
TARGET_EXTRA_FIRMWARES=("SM-N770F/PHN/<IMEI>")
```

`download_fw.sh` uses `samfirm` and always fetches the latest firmware for that
model/CSC. Extraction requires a Linux host with `lpunpack`, `simg2img`,
`lz4`, `fuse.erofs`, `mount`, `getfattr` and `python3`.

Without an IMEI, extract the AP package on a Linux host and copy the resulting
`SM-N770F_PHN` directory into `$FW_DIR`. The directory must contain:

```
$FW_DIR/SM-N770F_PHN/vendor/
$FW_DIR/SM-N770F_PHN/odm/
$FW_DIR/SM-N770F_PHN/fs_config-vendor          # optional but recommended
$FW_DIR/SM-N770F_PHN/file_context-vendor       # optional but recommended
$FW_DIR/SM-N770F_PHN/fs_config-odm             # optional but recommended
$FW_DIR/SM-N770F_PHN/file_context-odm          # optional but recommended
```

The repository already carries known-good vendor and ODM metadata snapshots in
`platform/exynos9810/metadata/`. The donor metadata files are only used to label
files that the snapshots do not list; when they are absent, unknown files fall
back to `vendor_file`.

The target stock firmware is the normal `TARGET_FIRMWARE` entry in the device
config and is downloaded by the regular build flow. It must provide:

```
vendor/bin/hw/android.hardware.keymaster@3.0-service
vendor/lib64/libkeymaster3device.so
vendor/lib64/libskeymaster3device.so
system/system/lib/vndk-29/...
system/system/lib64/vndk-29/...
```

## What the module changes

1. **Vendor and ODM baseline** - replaces `$WORK_DIR/vendor` and
   `$WORK_DIR/odm` with the donor trees, restores the known-good metadata
   snapshots, then fills any missing `fs_config`/`file_context` entries. It also
   keeps a single `init.samsungexynos9810.rc` so init does not run every vendor
   action twice.
2. **Trustonic registry** - keeps only registry entries that also exist in the
   stock firmware, drops the known-mismatched secure drivers, and removes
   `mobicore` registrations for entries that no longer exist.
3. **Security stack** - removes the Note10 Lite Keymaster 4, CASS and
   VaultKeeper services, restores the stock Keymaster 3.0 HAL, its
   implementation libraries and the VNDK-29 ABI, rewrites the vendor manifest
   to declare Keymaster 3.0 only, and binary-patches the Keymaster libraries so
   `ro.vendor.keymaster.os_patchlvl` matches the system security patch. It also
   disables the CASS/VaultKeeper feature properties in the vendor, ODM and
   system build props.
4. **Sensors** - swaps the 2.0 multihal service for the stock 1.0 service when
   all stock components are available; otherwise it keeps the multihal.
5. **Fstabs** - writes `vendor/etc/fstab.samsungexynos9810` and
   `vendor/etc/fstab.exynos9810` for the physical layout, including the ext4
   and f2fs `/data` entries, and refuses `forceencrypt=footer`.
6. **`/metadata`** - inserts a `/cache/metadata` bind mount after
   `mount_all ... --late` in `init.samsungexynos9810.rc`.
7. **Compatibility properties** - pins the legacy keystore, dex2oat, zygote and
   incremental settings, and pins the vendor API/VNDK level to 33.
8. **Identity** - applies the target product identity and, by default, keeps
   the vendor fingerprint on the Note10 Lite identity that the donor libraries
   were built for.
9. **SYSTEM symlinks** - restores the symlinks the source SYSTEM image expects
   (`app_process`, `getprop`, `ls`, `mount`, `ueventd`).
10. **SELinux** - removes stale precompiled vendor/ODM policies so the
    fourteen policy is compiled at boot, and de-duplicates/sanitizes the
    metadata files.

## Flags

All flags are read from the environment and default to the boot-only values.

| Flag | Default | Effect |
| --- | --- | --- |
| `EXYNOS9810_VENDOR_FIRMWARE` | `SM-N770F_PHN` | Donor folder under `$FW_DIR` |
| `EXYNOS9810_USE_N770_HXA3_VENDOR` | `true` | Replace vendor/ODM with the donor; `false` keeps the target stock vendor/ODM |
| `EXYNOS9810_PRESERVE_N770_VENDOR_IDENTITY` | `true` | Keep the N770F vendor fingerprint and 2023-07-01 vendor security patch; `false` uses the S9/S9+/Note9 identity |
| `EXYNOS9810_ENABLE_SOFTWARE_KEYMASTER4` | `false` | Install the experimental A16 software Keymaster 4 payload |
| `EXYNOS9810_APPLY_GRAPHICS_COMPAT` | `false` | Install the experimental A16 graphics mapper libraries |
| `EXYNOS9810_APPLY_SUPPLEMENTARY_SEPOLICY` | `false` | Reserved for A16 supplementary rules; currently a warning only |

The software Keymaster 4 and graphics payloads are Android 16 builds kept for
diagnostics. They are not ABI-matched to the fourteen image and are not part of
the boot-only milestone.

## Build-time checks

The build fails with an `E9810:` message when a required input is missing,
including:

- the donor `vendor/` or `odm/` tree;
- a stock Keymaster 3.0 component or VNDK-29 library;
- a VNDK-29 library that is not byte-identical to the stock build (apart from
  the Keymaster patch-level pin);
- the security patch string needed to pin the Keymaster patch level;
- the f2fs `/data` fallback in the generated fstab;
- the Keymaster 3.0 declaration in the vendor manifest;
- the CASS/VaultKeeper feature properties after they are disabled;
- a required SYSTEM symlink.

These are intentional: a partial vendor image produces a splash-screen hang
that is much harder to diagnose than a failed build.

## Notes

- The reused boot ramdisk is a legacy (API 29) init. Do not add
  `encryption=Require` to the vendor fstab; that option does not exist there.
- The first-stage `/system`, `/vendor` and `/odm` mounts come from the boot DTB,
  so the SYSTEM/VENDOR/ODM lines in the fstab stay commented out.
- `crownlte` uses the larger ODM and smaller cache partition sizes from
  `target/crownlte/config.sh`; the module does not override them.
