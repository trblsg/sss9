# Phân tích port UN1CA `fourteen` cho Exynos9810

> Tài liệu phân tích kỹ thuật và ghi chú triển khai.
>
> - Ngày: 28/11/2026 (cập nhật 29/11/2026)
> - Nhánh làm việc: `fourteen` (base `upstream/fourteen`, UN1CA 2.5.6)
> - Nhánh tham chiếu: `Android-16` (UN1CA 3.2.1, One UI 8.0, giữ nguyên)
> - Thiết bị: `starlte`, `star2lte`, `crownlte` (Exynos9810)

---

## 1. Kết luận điều hành

Nên tạo nhánh `fourteen` **mới, xuất phát trực tiếp từ upstream**
`salvogiangri/UN1CA` nhánh `fourteen`, sau đó đưa lớp Exynos9810 của repo hiện
tại sang. Không nên hạ cấp cây `Android-16` hiện có: hai cây khác cả major
UN1CA (3.x so với 2.5.x), schema cấu hình, bộ patch và nền framework. Hạ cấp
sẽ phải gỡ bỏ nhiều hơn là thêm vào, đồng thời mất khả năng đối chiếu với
upstream.

ProjectScarlet là **mẫu kiến trúc gần nhất** cho bài toán non-dynamic trên nền
UN1CA 2.5.x, nhưng không phải bản sao dùng được trực tiếp:

- ProjectScarlet dựa trên `fifteen` / One UI 7 / S24+, không phải `fourteen`.
- Chỉ có target `starlte` và `crownlte`; thiếu `star2lte`.
- Các patch framework, camera và vendor mang đặc thù One UI 7.

Repo hiện tại là nguồn tốt nhất cho **các fix thiết bị thực chiến**: repartition,
DS-ACK kernel, EROFS, VNDK33 vendor, face/iris, S Pen, camera matrix, CSC/overlay.
Các phần này nên được **tách theo lớp**, không copy nguyên khối.

Khối lượng lớn nhất của port không nằm ở framework One UI 6.1.1 (upstream đã
lo), mà nằm ở bốn điểm:

1. Chuyển build system 2.5.x sang chế độ non-dynamic + ESSI.
2. Giữ nguyên quy trình repartition và cài đặt hiện tại.
3. Ghép vendor VNDK33 Note10 Lite với framework API 34.
4. Phân loại 210 MB device stack Android 16 thành phần dùng lại được và phần
   phải viết lại cho API 34.

---

## 2. Hiện trạng repo `Android-16`

### 2.1. Nền tảng

| Hạng mục | Giá trị |
| --- | --- |
| UN1CA | 3.2.1 |
| Android / One UI | 16 / 8.0 |
| Firmware nguồn | Galaxy S22 `SM-S901B/EUX` |
| Platform layer | `platform/exynos9810` |
| Targets | `starlte`, `star2lte`, `crownlte` |
| Partition | Non-dynamic |
| Single system image | `essi` |
| Filesystem | EROFS mặc định, ext4 tùy chọn |
| Vendor | Note10 Lite, VNDK 33 |
| Kernel | DS-ACK V1.14, KernelSU-Next v3.4.0, SuSFS v1.5.5 |

### 2.2. Phân vùng hiện tại

Các giá trị trong `platform/exynos9810/config.sh`:

| Phân vùng | Kích thước |
| --- | ---: |
| boot | 57,671,680 B |
| dtbo | 8,388,608 B |
| cache | 629,145,600 B |
| system | 9,961,472,000 B (~9.5 GiB) |
| vendor | 1,363,148,800 B (~1.3 GiB) |
| odm | 734,003,200 B (~700 MiB) |

`crownlte` có override riêng cho `odm` và `cache`. Đây là baseline đã được
repartition bằng `sgdisk` trong installer, không dựa vào super partition.

### 2.3. Những thành phần đáng tái sử dụng

- `platform/exynos9810/installer/repartition/`: payload GPT + `sgdisk` đã pin
  SHA-256.
- `platform/exynos9810/installer/customize.sh`: chọn kernel theo FS, xác minh
  ramdisk, đóng gói repartition.
- `platform/exynos9810/prebuilt/`: DS-ACK kernel ZIP cho erofs/ext4.
- `unica/patches/exynos9810_device_stack/`: audio6, keymaster4, nfc, panel,
  sensors2, remotedisplay.
- `target/*/`: overlay, CSC, camera matrix, floating features.
- `scripts/internal/`: đóng gói non-dynamic, tạo OTA, verify camera matrix.
- `docs/`: kinh nghiệm vận hành và các quyết định kỹ thuật.

### 2.4. Những thành phần không nên tái sử dụng nguyên khối

- Patch framework/Settings/SystemUI đặc thù Android 16.
- Các mod One UI 8 (Galaxy AI, Dynamic Island bản 3.x, v.v.).
- Vendor blob S22 One UI 8.
- Script build 3.x nếu upstream fourteen dùng schema khác.
- Device stack binary mang ABI/framework của API 36.

---

## 3. Upstream UN1CA `fourteen`

Theo khảo sát nhánh `https://github.com/salvogiangri/UN1CA/tree/fourteen`:

| Hạng mục | Giá trị |
| --- | --- |
| UN1CA | 2.5.6 |
| Android / One UI | 14 / 6.1.1 |
| Firmware nguồn | Galaxy S23 `SM-S911B/EUX` |
| API level | 34 |
| VNDK | 33 |
| Partition | Dynamic super |
| Single system image | `qssi` |
| Platform layer | Không có |
| Cấu hình | `unica/config.sh` + `target/<codename>/config.sh` |
| Patch thiết bị | `target/<codename>/patches` |

Điểm thuận lợi lớn: **VNDK 33 của vendor Note10 Lite khớp đúng VNDK 33 của
Android 14**. Đây là nền ghép vendor tự nhiên hơn nhiều so với Android 16.

> Ghi chú triển khai: upstream chỉ có `qssi`, nhưng Exynos9810 cần `essi`.
> Nhánh `fourteen` đã bổ sung case `essi` với nguồn Galaxy S24 (Exynos)
> `SM-S921B/EUX` (One UI 6.1.1, API 34). Case `qssi` của upstream được giữ
> nguyên để không phá vỡ các target khác.

Điểm bất lợi: upstream chỉ xây dựng `qssi` + super partition. Mọi logic
non-dynamic, ESSI, repartition, EROFS và installer của repo hiện tại đều phải
được port sang schema 2.5.x.

---

## 4. ProjectScarlet

Theo khảo sát `https://github.com/mrcxlinux/ProjectScarlet`:

| Hạng mục | Giá trị |
| --- | --- |
| UN1CA | 2.5.x |
| Android / One UI | 15 / 7.0 |
| Firmware nguồn | Galaxy S24+ |
| Partition | Non-dynamic (`TARGET_SUPER_PARTITION_SIZE=0`) |
| Boot device path | `/dev/block/by-name` |
| Platform patches | `platform/exynos9810/patches` |
| Targets | `starlte`, `crownlte` (thiếu `star2lte`) |
| Installer | ZIP recovery, không dùng super |

Giá trị tham khảo:

- Cách đặt `TARGET_USE_DYNAMIC_PARTITIONS=false` và `TARGET_SUPER_PARTITION_SIZE=0`
  trong schema 2.5.x.
- Cách tổ chức `platform/exynos9810/patches` thay cho `unica/patches`.
- Cách installer xử lý ảnh non-dynamic.
- Cách xử lý boot device path và fstab.

Giới hạn:

- Không có `star2lte`, dù README dự án ghi là có.
- One UI 7 có nhiều thay đổi framework so với One UI 6.1.1.
- Không thể dùng làm base trực tiếp cho `fourteen`.

---

## 5. So sánh kiến trúc

| Thành phần | Repo hiện tại (16) | Upstream `fourteen` | ProjectScarlet (15) | Hướng port |
| --- | --- | --- | --- | --- |
| UN1CA | 3.2.1 | 2.5.6 | 2.5.x | Lấy upstream 2.5.6 |
| Android | 16 | 14 | 15 | 14 |
| One UI | 8.0 | 6.1.1 | 7.0 | 6.1.1 |
| Firmware | S22 S901B | S23 S911B | S24+ | Giữ S23 |
| Partition | Non-dynamic | Dynamic super | Non-dynamic | Port non-dynamic |
| System image | `essi` | `qssi` | `essi`? | Port `essi` |
| product/system_ext | Gộp (`false`) | Tùy config | Gộp | Đặt `false` |
| VNDK | 33 | 33 | 33/34 | Khớp tự nhiên |
| FS | EROFS | ext4 mặc định | EROFS? | Port EROFS |
| Installer | Repartition + kernel | Chuẩn upstream | ZIP non-dynamic | Port bản 16 |
| Platform layer | Có | Không | Có | Tạo cho 14 |
| Patch thiết bị | `unica/patches` | `target/*/patches` | `platform/patches` | Chọn lọc |

---

## 6. Khoảng trống và rủi ro

### R1 — Non-dynamic partition (cao)

Upstream fourteen giả định super partition. Cần port:

- `TARGET_USE_DYNAMIC_PARTITIONS=false`
- `TARGET_SUPER_PARTITION_SIZE=0`
- Đóng gói `system.img`, `vendor.img`, `odm.img` riêng.
- `TARGET_BOOT_DEVICE_PATH="/dev/block/by-name"`.
- Logic `create_target_files_zip.sh` và `build_full_ota_zip.sh` tương ứng.

**Giảm thiểu:** port từ chính cây 16 và đối chiếu ProjectScarlet; giữ nguyên
payload GPT/repartition đã kiểm chứng.

### R2 — ESSI và qssi (cao)

Upstream chỉ build `qssi`. Exynos9810 cần `essi`:

- `TARGET_OS_SINGLE_SYSTEM_IMAGE="essi"`.
- fstab, first-stage init, metadata, keymaster, slot/IMEI.
- Đảm bảo không sinh `system_ext`/`product` tách rời.

**Giảm thiểu:** dùng cây 16 làm nguồn cho các file boot/fstab; kiểm tra bằng
`mount`/`df` trong recovery trước khi cài bản đầy đủ.

### R3 — Kích thước phân vùng (trung bình)

One UI 6.1.1 nhỏ hơn One UI 8, nhưng firmware S23 vẫn lớn. Baseline hiện tại
9.5 GiB system / 1.3 GiB vendor / 700 MiB odm có thể dư hoặc thiếu tùy debloat.

**Giảm thiểu:** đo dung lượng ảnh build thực tế trước khi chốt GPT; giữ
repartition co giãn được; test trên cả ba model.

### R4 — Vendor VNDK33 (trung bình)

VNDK khớp API 34 là thuận lợi, nhưng HAL Note10 Lite vẫn là blob đời cũ:

- Audio HAL 6, keymaster 4, sensors 2, NFC, panel.
- VINTF manifest và init rc phải khớp API 34.
- SELinux policy có thể thiếu domain mới.

**Giảm thiểu:** port từng HAL một, boot đến UI rồi mới bật enforcing; dùng
`dmesg`/`logcat`/`avc` để xử lý theo thứ tự.

### R5 — Device stack 210 MB (cao)

`unica/patches/exynos9810_device_stack` chứa binary và framework patch đặc thù
Android 16. Không thể copy nguyên khối.

**Giảm thiểu:** phân loại thành ba nhóm:

1. **Giữ nguyên:** firmware NFC, panel rule, sensor HAL, audio HAL binary.
2. **Cần build lại:** framework/service patch, overlay, camera matrix.
3. **Bỏ:** mod One UI 8, patch Android 16, PIF/TrickyStore bản 3.x.

### R6 — Camera (trung bình)

Camera matrix hiện tại được viết cho S22/One UI 8. Trên nền S23/One UI 6.1.1,
tên package, feature và API có thể khác.

**Giảm thiểu:** bắt đầu từ camera matrix của upstream fourteen, sau đó thêm
các fix S9/S9+/Note9 theo từng feature (portrait, pro, motion photo).

### R7 — Kernel và ramdisk (trung bình)

DS-ACK kernel là tài sản lớn, nhưng ramdisk/fstab/first-stage init phải khớp
API 34. Kernel image có thể dùng lại nếu defconfig và DTB không đổi.

**Giảm thiểu:** test kernel hiện tại với ramdisk fourteen trước; nếu bootloop,
tách lỗi ở boot header, fstab, metadata, keymaster.

### R8 — Patch framework (cao)

Các patch One UI 8 không áp dụng được cho One UI 6.1.1. Cần thay bằng patch
tương đương của upstream fourteen, hoặc viết lại.

**Giảm thiểu:** lập bảng đối chiếu từng feature trong README hiện tại với
patch upstream; chỉ giữ feature có patch 14 tương ứng.

### R9 — Công cụ build (trung bình)

Script 3.x có thể dùng API/schema khác 2.5.x. Không nên copy toàn bộ
`scripts/internal`.

**Giảm thiểu:** port từng script theo chức năng, giữ nguyên interface dòng lệnh
(`unica make_rom`, `unica build_ota`, v.v.).

### R10 — Thiếu `star2lte` trong ProjectScarlet (thấp)

Không có mẫu trực tiếp cho S9+. Phải tự cấu hình từ `starlte` và dữ liệu
`crownlte`.

**Giảm thiểu:** dùng target `star2lte` hiện tại làm nguồn; kiểm tra camera
matrix và overlay riêng.

### R11 — Git LFS và dữ liệu nhị phân (thấp)

Installer tham chiếu kernel ZIP và payload lớn. Nếu chưa `git lfs pull`, build
sẽ fail ở bước đóng gói.

**Giảm thiểu:** kiểm tra `git lfs ls-files` trước khi build; thêm bước
preflight vào script.

### R12 — Khác biệt Git history (thấp)

Repo hiện tại chỉ có remote `origin`, không có upstream. Cần thêm remote và
fetch nhánh `fourteen` trước khi tạo branch.

**Giảm thiểu:** dùng đúng chuỗi lệnh ở mục 8; không tạo branch từ `Android-16`.

---

## 7. Kế hoạch port theo giai đoạn

### Giai đoạn 0 — Chuẩn bị (0.5–1 ngày)

- Thêm remote upstream, fetch `fourteen`.
- Tạo branch `fourteen` từ `upstream/fourteen`.
- Chạy `git lfs pull`, `git submodule update --init --recursive`.
- Build thử upstream fourteen cho `SM-S911B` để xác nhận môi trường.

**Điều kiện ra:** build upstream thành công, branch sạch, LFS đầy đủ.

### Giai đoạn 1 — Khung build Exynos9810 (2–4 ngày)

- Tạo `platform/exynos9810` theo schema 2.5.x.
- Thêm ba target `starlte`, `star2lte`, `crownlte`.
- Port non-dynamic: super size 0, boot device path, đóng gói ảnh riêng.
- Đặt `essi`, tắt `product`/`system_ext` tách rời.
- Sinh config và build ảnh "khung" chưa có patch thiết bị.

**Điều kiện ra:** `unica make_rom` chạy hết, ảnh có đủ system/vendor/odm,
không phụ thuộc super.

### Giai đoạn 2 — Boot và installer (3–7 ngày)

- Port fstab, first-stage init, metadata, keymaster, slot/IMEI.
- Tích hợp repartition payload và `sgdisk`.
- Port installer: chọn kernel theo FS, xác minh ramdisk, large ZIP.
- Boot test với kernel permissive trước.

**Điều kiện ra:** máy boot đến bootanimation hoặc UI, recovery cài được ZIP
trên cả ba model.

### Giai đoạn 3 — Vendor và HAL (1–2 tuần)

- Ghép vendor VNDK33 Note10 Lite.
- Port audio6, keymaster4, sensors2, NFC, panel, remotedisplay.
- VINTF manifest, init rc, SELinux policy.
- Boot đến UI ổn định, không crash system_server.

**Điều kiện ra:** UI hoạt động, audio/cảm biến/NFC cơ bản nhận.

### Giai đoạn 4 — Tính năng thiết bị (1–2 tuần)

- Camera matrix cho S9, S9+, Note9.
- Face unlock, iris, S Pen/Air Actions, LED View Cover.
- HDMI/DeX, double tap to wake, aperture controller.
- Overlay, CSC, floating features, DVFS/SSRM.

**Điều kiện ra:** các feature chính trong README cũ hoạt động hoặc có
quyết định loại bỏ rõ ràng.

### Giai đoạn 5 — Ổn định (1 tuần)

- SELinux enforcing, VINTF, Bluetooth, radio/IMEI.
- Pin, hiệu năng, nhiệt, multi-user.
- Regression matrix theo từng model.

**Điều kiện ra:** không bootloop, không mất IMEI, các log sạch lỗi nghiêm trọng.

### Giai đoạn 6 — Phát hành

- README, CHANGELOG, hướng dẫn cài.
- Build script, CI, OTA ZIP.
- Ghi chú provenance cho kernel và blob.

---

## 8. Lệnh Git đề xuất

Git đã có tại `C:\Program Files\Git\cmd\git.exe` nhưng chưa nằm trong `PATH`.
Có thể dùng đường dẫn đầy đủ hoặc thêm vào `PATH`.

```powershell
& "C:\Program Files\Git\cmd\git.exe" remote add upstream https://github.com/salvogiangri/UN1CA.git
& "C:\Program Files\Git\cmd\git.exe" fetch upstream fourteen
& "C:\Program Files\Git\cmd\git.exe" switch -c fourteen upstream/fourteen
& "C:\Program Files\Git\cmd\git.exe" submodule update --init --recursive
& "C:\Program Files\Git\cmd\git.exe" lfs pull
```

Sau đó tạo nhánh làm việc nếu muốn tách:

```powershell
& "C:\Program Files\Git\cmd\git.exe" switch -c fourteen-9810
```

Lưu ý:

- `fourteen` phải trỏ tới `upstream/fourteen`, không phải `Android-16`.
- Việc chuyển branch sẽ đổi `.gitmodules`; phải chạy lại submodule update.
- Không force-push `Android-16`; giữ nguyên lịch sử cũ.

---

## 9. Quyết định cần chốt

1. **Firmware nguồn:** S23 `SM-S911B/EUX` là `qssi` (Snapdragon), không dùng
   trực tiếp được cho Exynos9810. Đã chốt dùng S24 Exynos `SM-S921B/EUX`
   (One UI 6.1.1, API 34, ESSI) làm nguồn.
   - Case `qssi` của upstream vẫn được giữ để tham chiếu.
2. **Đường build:** non-dynamic + repartition (bắt buộc trên Exynos9810) hay
   thử dynamic super?
   - Đề xuất: non-dynamic, tái sử dụng payload hiện tại.
3. **Mục tiêu milestone đầu:** boot-only bring-up hay full feature parity?
   - Đề xuất: boot-only trước, feature sau.
4. **Phạm vi patch thiết bị:** port toàn bộ device stack rồi tắt dần, hay port
   tối thiểu để boot rồi bật từng feature?
   - Đề xuất: tối thiểu để boot, sau đó bật từng nhóm.

---

## 10. Nguồn tham chiếu

- Repo hiện tại: `https://github.com/trblsg/sss9` (nhánh `Android-16`)
- Upstream: `https://github.com/salvogiangri/UN1CA/tree/fourteen`
- ProjectScarlet: `https://github.com/mrcxlinux/ProjectScarlet`
- Tài liệu nội bộ: `README.md`, `platform/exynos9810/config.sh`,
  `platform/exynos9810/installer/customize.sh`,
  `unica/patches/exynos9810_device_stack/README.md`,
  `scripts/internal/gen_config_file.sh`,
  `scripts/make_rom.sh`.

---

## 11. Trạng thái triển khai Phase 0–3

Đã thực hiện trên nhánh `fourteen` (base `upstream/fourteen`, UN1CA 2.5.6):

- Commit `4b9bc666` — scaffolding:
  - Thêm case `essi` trong `unica/config.sh` với nguồn S24 Exynos
    `SM-S921B/EUX`, API 34, VNDK 33.
  - Tạo `platform/exynos9810/config.sh` cho non-dynamic, ESSI, EROFS và các
    kích thước phân vùng đã kiểm chứng.
  - Tạo `target/starlte`, `target/star2lte`, `target/crownlte`.
  - Mở rộng `scripts/internal/gen_config_file.sh` để source platform config
    và phát ra `TARGET_PLATFORM`, `TARGET_USE_DYNAMIC_PARTITIONS`, kích thước
    phân vùng, `TARGET_BOOT_DEVICE_PATH`, `TARGET_OS_BUILD_PRODUCT_PARTITION`.
  - Mở rộng `scripts/internal/create_work_dir.sh` để gộp `/product` vào
    `/system/product` khi không build phân vùng product riêng.
  - Mở rộng `scripts/internal/build_flashable_zip.sh` để bỏ qua super/lpmake
    và sinh updater-script ghi trực tiếp vào by-name khi
    `TARGET_USE_DYNAMIC_PARTITIONS=false`.
  - Thêm hook áp dụng platform patches trong `scripts/make_rom.sh`.
  - Thêm hỗ trợ product gộp trong `scripts/utils/module_utils.sh`
    (`GET_PROP`, `SET_PROP`, `ADD_TO_WORK_DIR`, `DELETE_FROM_WORK_DIR`,
    `SET_METADATA`) và `scripts/apktool.sh`.
  - Cập nhật `unica/patches/debloat/customize.sh` và
    `unica/patches/uwb/customize.sh` để dùng đường dẫn/helper product gộp.
  - Đặt `SOURCE_HAS_SYSTEM_EXT=true` cho ESSI; target vẫn
    `TARGET_HAS_SYSTEM_EXT=false` nên system_ext nguồn được gộp vào
    `/system/system_ext`.

- Commit `3b4a7fd8` — installer integration:
  - Thêm payload `platform/exynos9810/installer/` gồm `ramdisk.img` đã kiểm
    thử, `recovery.fstab`, `sgdisk` arm64 và các script preflight/repartition/
    format/verify.
  - `customize.sh` sinh `partition_sizes.prop` từ `config.sh`, kiểm tra
    SHA-256 của ramdisk/sgdisk, chọn gói DS-ACK theo `erofs`/`ext4`, kiểm tra
    đủ `floyd/<model>-kernel|dtb` và từ chối `boot.img` cũ.
  - Thêm hook `install-start.edify`/`install-end.edify`/`customize.sh` cho cả
    ba target: kiểm tra pin/zip, repartition, ghi ramdisk vào BOOT, cài kernel
    zip, format cache/OMR/preload sau khi ghi ảnh.
  - `build_flashable_zip.sh` hỗ trợ đường dẫn by-name chữ hoa, updater-binary
    override của target, hook `installer/root`, và bỏ `boot.img` khi
    `TARGET_KERNEL_PAYLOAD_HANDLES_BOOT=true`.
  - `.gitattributes` đánh dấu `*.img`/`*.zip`/`sgdisk` là binary để
    `core.autocrlf` không làm hỏng payload.

- Commit `f54d3faa` — boot restore:
  - Thêm `platform/exynos9810/metadata/` gồm metadata vendor/ODM đã kiểm
    chứng từ `Android-16` (`fs_config`, `file_context`) và manifest symlink
    SYSTEM.
  - Thêm hook `patches-final` trong `scripts/make_rom.sh`, chạy sau
    `unica/mods` và trước bước rebuild APK/JAR.
  - Thêm module `10-boot-restore`: ghép vendor/ODM Note10 Lite
    `SM-N770F_PHN`, lấy KM3 và thư viện VNDK-29 từ firmware stock của target,
    pin `ro.build.version.security_patch` theo
    `ro.vendor.keymaster.os_patchlvl`, tắt CASS/VaultKeeper và loại bỏ KM4.
  - Chuẩn hóa quyền/owner/SELinux label theo metadata, gồm group 2000 cho
    `vendor/bin`; kiểm tra ABI VNDK-29, Trustonic TL bin, fstab và patch level
    trước khi đóng gói.
  - Keymaster4 và graphics compatibility của `Android-16` được giữ dưới dạng
    asset tùy chọn, mặc định tắt cho boot-only.
  - Đánh dấu binary Keymaster service trong `.gitattributes`.

Đã kiểm tra:

- `bash -n`/`sh -n` cho toàn bộ file đã sửa: pass.
- `git diff --check` và kiểm tra CRLF: pass.
- Sinh `out/config.sh` cho cả ba target: đúng codename, API, ESSI, đường dẫn
  by-name chữ hoa, cờ kernel-owned BOOT, kích thước phân vùng và override của
  `crownlte`.
- Test tổng hợp helper: product gộp (`ADD_TO_WORK_DIR`, `GET_PROP`,
  `SET_PROP`, `DELETE_FROM_WORK_DIR`), product tách rời và system_ext gộp đều
  pass trên Git Bash.
- Test tổng hợp `customize.sh` với kernel zip giả: stage đúng ramdisk/sgdisk/
  kernel, `partition_sizes.prop` đúng cho starlte và crownlte, chọn biến thể
  erofs/ext4 đúng, từ chối `boot.img` cũ.
- Test tổng hợp Phase 3: `SET/DELETE/ENSURE` metadata (gồm đường dẫn có dấu
  chấm đã escape), tắt CASS/VaultKeeper (idempotent), identity
  product/vendor/ODM, chuẩn hóa `system/etc/permissions`, `SANITIZE` khi thiếu
  file đều pass trên Git Bash.
- Chạy toàn bộ luồng boot-restore trên cây firmware tổng hợp (vendor/ODM
  N770F, stock S9, KM3/VNDK-29, Trustonic, sensors, fstab, manifest): pass,
  không còn cảnh báo awk.
- Git: `customize.sh` và Keymaster service ở mode `100755`; service được đánh
  dấu binary; kích thước blob trong index khớp file nguồn.

Chưa làm (Phase 4+):

- Build và boot-test thực tế trên Linux với nguồn S24 `SM-S921B/EUX`, firmware
  stock S9 làm nguồn KM3/VNDK-29 và donor `SM-N770F_PHN`.
- Xác minh trên máy thật việc tắt CASS/VaultKeeper, xóa KM4 và biên dịch
  SELinux CIL; boot permissive trước.
- Chỉ bật Keymaster4 phần mềm hoặc graphics compatibility nếu boot thực tế
  yêu cầu.
- Overlay phần cứng vendor riêng cho `starlte`/`crownlte` (camera, audio, NFC)
  từ cây A16; hiện cả ba dùng chung baseline N770F.
- Camera, face/iris, S Pen, DeX, CSC/overlay.
- Pin phiên bản firmware nguồn (hiện `download_fw.sh` luôn tải bản latest;
  cần cung cấp firmware One UI 6.1.1 và N770F HXA3 thủ công nếu Samsung đã đẩy
  bản mới).
