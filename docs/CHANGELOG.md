# ZLMod — Lịch sử cập nhật (Changelog)

Toàn bộ quá trình phát triển và các mốc phát hành của dự án ZLMod cho Zalo iOS.

---

## [Build 14] — 2026-11-28
### Thiết kế lại toàn diện Liquid Glass Tab Bar chuẩn iOS 26 Native (UIGlassEffect + Chạm lướt đàn hồi + Xóa hoàn toàn thanh đáy Footer)
- ** Tích hợp trực tiếp GPU `UIGlassEffect` & `UICornerConfiguration` của iOS 26 (`ZLModGlass.m`):**
  - Tự động kích hoạt lớp kính khúc xạ `UIGlassEffect` (`interactive = YES`) gốc của Apple trên iOS 26+ (cùng lớp dự phòng `SystemChromeMaterial` trên iOS 15–18), khớp chuẩn với thiết kế `UITabBar` native của iOS 26.
- **Sửa triệt để lỗi lệch tâm biểu tượng/viên thuốc & độ cứng khi chạm:**
  - Thay thế các `UITabBarButton` bị ép `Fill` lệch lề của Zalo bằng hệ thống ô `ZLModGlassTabItemView` chia khe đồng tâm chính xác 100% (`4.0pt` inset, 0.0pt sai lệch ở cả 5 tab) đồng bộ trực tiếp icon, tiêu đề và chấm/số tin chưa đọc (`refreshAllBadgeAllTabbar`).
  - Bổ sung vật lý chạm & lướt mượt mà (`handleLiquidTouch:`): nhấn chạm phồng giọt nước, kéo ngón tay trượt liên tục qua các tab có biến dạng đàn hồi theo vận tốc kèm rung phản hồi xúc giác (`UISelectionFeedbackGenerator`), và nảy icon khi thả tay.
- **Xóa bỏ hoàn toàn dải nền đặc (Footer 83pt) dưới đáy màn hình:**
  - Mở khóa `UIRectEdgeBottom` trên toàn bộ ViewController gốc của các tab (ghi đè `setEdgesForExtendedLayout:0` của `UXViewController`), kéo tràn danh sách nội dung xuống tận mép dưới màn hình ngay dưới viên thuốc kính mờ và cho phép chạm/cuộn xuyên qua vùng ngoài viên thuốc.

---

## [Build 13] — 2026-11-28
### Bổ sung mục "Zalo Mod" trong Cài đặt Zalo, Việt hóa & Tinh gọn toàn diện UI, ghi danh tác giả Duwn
- **Sửa triệt để lỗi thiếu lối vào giao diện trong Cài đặt Zalo (`ZLModSettings.m`):**
  - Xác định kiến trúc thực tế của `SettingUI40TableViewController` trên Zalo 26.10.02 kế thừa `UXViewController` (không phải `UITableViewController`), sử dụng `UXTableViewDataSource` và `BasicSettingTableViewAction` thông qua `-getArrangedTableContent` + `-attachToObject:navigationBlock:`.
  - Tích hợp trực tiếp hàng **`Zalo Mod`** chuẩn `BasicSettingCellV2Object` ngay đầu mục **Cài đặt** (phía trên *Tài khoản và bảo mật*) kèm hook dự phòng trên `BasicSettingTableViewAction -tableView:didSelectRowAtIndexPath:`.
- **Việt hóa tự nhiên, tinh gọn giao diện & ghi danh tác giả `Duwn` (`ZLModUI.m`, `ZLModTheme.m`, `ZLModGlass.m`):**
  - Đổi tên màn hình chính thành **Zalo Mod**, bổ sung biểu tượng SF Symbols trực quan cho từng mục, Việt hóa toàn bộ tiêu đề, mô tả, chủ đề giao diện và các màn hình con.
  - Sắp xếp lại thành 6 nhóm mạch lạc (*Giao diện*, *Tin nhắn & Chống thu hồi*, *Quyền riêng tư*, *Tiện ích & Chặn quảng cáo*, *Khôi phục tính năng ẩn*, *Thông tin Zalo Mod*), hiển thị đầy đủ các tính năng thiết yếu và gộp gọn thông tin kỹ thuật/log vào mục *Trạng thái & Nhật ký hệ thống*.
  - Thêm mục **Tác giả: Duwn** trong phần **Thông tin Zalo Mod**.

---

## [Build 12] — 2026-11-28
### Sửa triệt để Deadlock `0x8BADF00D` khi thu hồi ảnh & Thiết kế lại Tab Bar chuẩn Apple iOS 26 Native
- **Sửa lỗi treo/văng app (`0x8BADF00D`) khi thu hồi hình ảnh:**
  - Phân tích crash log `Zalo-2026-11-28-131730.ips` xác định chính xác `ZLModExtractPhotoBytesFromChat` gọi `-[ZLImageCache diskImageDataForURL:]` gây kẹt khóa `OS_dispatch_semaphore` (`_cacheLock`) trên Main Thread.
  - Gỡ bỏ hoàn toàn mọi lời gọi vào `ZLImageCache`; chuyển sang đọc file trực tiếp không khóa qua kiểm tra magic header (`ZLModLooksLikeEncodedImageData`), đẩy toàn bộ mã hóa AES-256-CBC + ghi đĩa sang hàng đợi nền riêng `_ioQueue` và bổ sung `NSCache` ảnh giải mã mượt 120Hz.
- **Thiết kế lại Tab Bar khớp 1:1 với Apple iOS 26 Native:**
  - Đo đạc trực tiếp tỷ lệ và bảng màu chuẩn Apple iOS 26: lề ngang `20pt`, viên thuốc `60pt` (`cornerRadius = 30pt` tròn đồng tâm), gom đều 5 nút tab vào lòng viên thuốc qua `UITabBarItemPositioningCentered`.
  - Vật liệu kính trung tính thuần khiết (`SystemChromeMaterial`, hoàn toàn không pha màu xanh lòe loẹt), viền phản quang mảnh `1pt`, cùng viên thuốc chọn tab dạng khay lõm trung tính đồng tâm (`4.5pt` inset, `#0A0A0A` trên nền tối / `rgba(0,0,0,0.075)` trên nền sáng, không viền thừa).

---

## [Build 11] — 2026-11-28
### Tab Bar chuẩn iOS 26 Liquid Glass (Sliding Lens) & Tối ưu toàn diện Ảnh bị thu hồi
- **Thiết kế lại Tab Bar chuẩn iOS 26 Liquid Glass (`ZLModGlass.m`):**
  - Mở khóa hiển thị xuyên thấu (`translucent` + ẩn `_UIBarBackground` + mở rộng vùng nội dung dưới Tab Bar) để danh sách tin nhắn/bảng tin trôi mượt dưới lớp kính mờ.
  - Cấu trúc quang học đa lớp: lõi `UIBlurEffectStyleSystemUltraThinMaterial`, lớp ánh xạ kính băng (`bodySheenGradient`), viền phản quang chéo 3D (`specularRimGradient` + `CAShapeLayer`) sắc nét ngay cả trên nền trắng tinh.
  - Bổ sung **viên thuốc chọn tab động (`selectionLensView`)** tự trượt mượt theo chuyển động lò xo iOS (`spring damping 0.75`) khi chuyển giữa các tab `Tin nhắn`, `Danh bạ`, `Khám phá`, `Tường nhà`, `Cá nhân`.
- **Bắt, mã hóa lưu HD (15 MB) và hiển thị trực tiếp Ảnh bị thu hồi ngay trong ô chat (`ZLModAntiRecall.m`):**
  - Khai thác đúng hệ thống lưu ảnh của Zalo (`ChatResourcePath` → `absolutePathIfExisted`/`absolutePath`/`thumbAbsolutePath`, `ZLImageCache` → `diskImageDataForURL:`/`imageFromCacheForURL:prefix:`, `getSrcUrl`/`getThumbUrl`, `getPreview64String`) và chặn trước `-[ChatEntity cleanResourceForDeletedChatEntity]` ngay trước khi Zalo xóa file ảnh gốc.
  - Tự động tải dự phòng bất đồng bộ ảnh chất lượng cao vào kho mã hóa riêng `ZLModAntiRecallMedia/*.enc` (AES-256-CBC + HMAC-SHA256 trong Keychain, tối đa `15 MB`/ảnh).
  - Khi bấm **"Hiện"** trên ảnh thu hồi: hiển thị trực tiếp khung ảnh bo góc ngay bên trong bong bóng chat (`ZLModInlinePhotoOverlayView`), chạm vào để phóng to 1x–4x, **Lưu Ảnh** vào Camera Roll (qua `PHPhotoLibrary` + tự động bổ sung `NSPhotoLibraryAddUsageDescription`), **Sao chép** hoặc **Chia sẻ**; giữ lì có thêm nút **"Lưu ảnh"** nhanh và **"Ẩn"**.
  - Màn hình `Ghost Preview History` hiển thị ảnh thu nhỏ trực tiếp và mở trình xem ảnh toàn màn hình khi chạm vào.

---

## [Build 10] — 2026-11-28
### Sửa triệt để Anti-Recall (Crash đệ quy + Bắt thu hồi Undo), Liquid Glass Tab Bar & UISwitch iOS 26
- **Sửa lỗi văng app ngay lập tức khi bật Anti-Recall và nhấn giữ tin nhắn trong đoạn chat:**
  - Nguyên nhân gốc: Hook `-[ChatEntity message]` gọi `ZLModExtractChatEntityFields(selfObj, ..., NULL, ...)`, hàm này luôn đọc lại selector `message` ngay cả khi `outMessage == NULL`, gây **đệ quy vô hạn tràn ngăn xếp (stack overflow)** ngay trước khi menu ngữ cảnh kịp hiển thị nút **"Hiện"**.
  - Khắc phục: Lưu `gOrigChatEntityMessageIMP` + biến chống tái nhập `__thread BOOL gInChatEntityMessageHook`, chỉ đọc nội dung qua IMP gốc khi `outMessage != NULL`.
- **Bắt tin nhắn thu hồi chính xác 100% qua pipeline `UndoChatProcessor`:**
  - Đối chiếu ARM64 binary cho thấy Zalo xử lý thu hồi qua `+[UndoChatProcessor updateUndoMessageContent:]` (ghi đè `chat.message` thành *"Tin nhắn đã được thu hồi"* trước khi gọi `updateDBWhenRecalledChats:completion:`), và các selector thực trên `ChatEntity` là `isMessageUndoOrDelete`, `_originTextRecallMsg`, `_isRecallDelByMySelf`.
  - Bổ sung hook tại `UndoChatProcessor` (`updateUndoMessageContent:`, `updateDBUndoWithChatEntity:undoGlobalId:undoClientId:fromSrc:completion:`, `updateDBUndoWithChatEntities:completion:`), `ChatUIManager +processUndoWithSocketChatEntity:`, `ConversationModel -insertIncomingMsg:completion:` / `-processInsertOfflineMsgs:`, giữ snapshot RAM qua lần chuyển app ngắn và lưu mã hóa cả ảnh thu hồi (≤ 512 KB).
  - Nút **"Hiện" / "Ẩn"** cập nhật đồng bộ `MessageTableItem +displayMessageForChatEntity:` và `TalkTableItem -createParserForMessageItemWithText:allowParseAll:` (khôi phục màu chữ chính `AZColor.CSCPrimaryText` và tính lại chiều cao ô chat tự nhiên).
- **Làm lại Liquid Glass Tab Bar nổi mượt mà & tương thích `ZTabbarProcessor`:**
  - Tự động dò `ZaloTabBarViewController` qua `[[ZTabbarProcessor sharedInstance] tabbar]` và cây `UIWindowScene` (hoạt động ngay lập tức khi bật công tắc mà không cần chờ mở lại app).
  - Xóa nền đặc `backgroundImage` của Zalo, gắn lớp kính mờ viên thuốc nổi (`ZLModGlassBackdropView` dùng `UIBlurEffectStyleSystemChromeMaterial`), đồng bộ kích thước tại `viewDidLayoutSubviews` mà không chạm `standardAppearance` để triệt tiêu vòng lặp layout đơ UI, và tự áp lại sau `ZTabbarProcessor -updateThemeTabbar`.
- **Sửa lỗi crash `UICellAccessoryManager` / `UITraitCollection` trên iOS 26 trong Cài đặt:**
  - Cấp riêng `UISwitch` cho từng `UITableViewCell` thay vì dùng chung dictionary `self.switches` giữa các cell tái sử dụng.
- **Đóng gói IPA sạch chữ ký cũ (`clean_for_resign`) & Kiểm tra Installability Gate:**
  - Gỡ bỏ `LC_CODE_SIGNATURE`, `_CodeSignature` và `embedded.mobileprovision` cũ của Zalo trong `package_ipa.py` để Sideloadly/xtool ký lại sạch hoàn toàn.

---

## [Build 9] — 2026-11-10
### Đột phá tính năng & Sửa lỗi toàn diện
- **Sửa triệt để lỗi crash khi nhấn giữ hội thoại ở màn hình chính:**
  - Phân tích dịch ngược ARM64 binary cho thấy `InboxContextMenuManager -getActionsWithItem:` và `InboxContextMenuProvider contextMenuSectionsForItem:info:` trả về mảng lồng nhau dạng Section: `NSArray<NSArray<ZAContextMenuAction *> *>`.
  - Đóng gói 4 action tùy chỉnh của ZLMod vào một Section độc lập, loại bỏ hoàn toàn lỗi crash `unrecognized selector` do UIKit duyệt qua action phẳng.
- **Tính năng Hiện / Ẩn tin nhắn thu hồi trực tiếp tại ô chat (In-Place Toggle):**
  - Nhấn giữ ô *"Tin nhắn đã được thu hồi"* xuất hiện nút **"Hiện"** (icon con mắt 👁).
  - Bấm **"Hiện"**: Khôi phục trực tiếp nội dung tin nhắn gốc ngay bên trong bong bóng chat, kích hoạt layout engine Zalo tính lại kích thước bong bóng (`[chat reloadCellIfNeed]`).
  - Đối với **Ảnh thu hồi**: Mở modal xem trước ảnh chất lượng cao kèm tính năng phóng to, lưu vào album ảnh hoặc sao chép.
  - Sau khi tin nhắn đã được hiện, nhấn giữ lại sẽ chuyển nút thành **"Ẩn"** (icon con mắt gạch 👁‍🗨), bấm vào sẽ hoàn nguyên về ô thu hồi ban đầu.
  - Hook động `-[ChatEntity message]` và `-[ChatEntity _getRecalledMsgPreviewFromSource:]` bảo đảm không can thiệp SQLite database gốc của Zalo.
- **Phân phối & Tối ưu cài đặt:**
  - Tải trực tiếp file IPA hoàn chỉnh `Zalo-26.10.02-ZLMod-build9-noappex-unsigned.ipa` (130 MB) lên mục GitHub Releases.
  - Kiểm thử forensics và chữ ký Mach-O toàn vẹn.

---

## [Build 8] — 2026-11-10
### Khắc phục treo Tab Bar & Thêm nút Hiện thu hồi
- **Khắc phục lỗi đơ Zalo khi bật Liquid Glass Tab Bar:**
  - Loại bỏ hoàn toàn deadlock trên Main Thread và hiện tượng bị ngắt tiến trình do Watchdog timeout `0x8BADF00D` (FrontBoard 5.0s timeout).
  - Tối ưu hóa chu kỳ render của `UIVisualEffectView`.
- **Thêm nút "Hiện" vào menu ngữ cảnh bong bóng chat:**
  - Tích hợp vào `MenuButton -showContextMenuViewWithMenuItemArray:hasReaction:` và `MSContextMenuItemCreator`.
  - Hiển thị pop-up thông báo nội dung tin nhắn đã thu hồi kèm nút Sao chép.

---

## [Build 7] — 2026-11-10
### Ổn định hóa Anti-Recall & Giao diện Native
- **Chụp snapshot tin nhắn ngay khi đến:** Tự động bắt tin nhắn tại `ConversationModel -didLoadChats:config:` trước khi sự kiện thu hồi xảy ra.
- **Chuẩn hóa giao diện menu:** Loại bỏ việc khởi tạo nil `ZDSColor`, sử dụng native-styled menu rows.
- **Fallback an toàn cho Glass Effect:** Sử dụng `systemUltraThinMaterial` trên các phiên bản iOS chưa hỗ trợ `UIGlassEffect`.

---

## [Build 6] — 2026-11-09
### Tối ưu hóa khởi tạo & Cô lập Module
- Đảm bảo an toàn tuyệt đối khi khởi tạo dylib trong tiến trình Zalo, kiểm tra context đăng nhập trước khi kích hoạt các hook nhạy cảm.
- Bảo vệ ring-buffer log và luồng xoay vòng file log `ZLMod.log`.

---

## [Build 5] — 2026-11-09
### Hoàn thiện bộ tính năng Phase 2 & Phase 3
- **Tùy chỉnh từng cuộc trò chuyện (Per-Chat Policies):** Quản lý Seen, Typing, Unread và Private Note riêng biệt cho từng người thông qua `ZLModPolicyStore`.
- **Đánh dấu chưa đọc cục bộ:** Chấm xanh `#0068FF` trên cả `UXInboxMessageCell` và `ChatListItemCell`.
- **Delay Send Undo FSM (1–10s):** Máy trạng thái 5 bước cho phép đếm ngược và hủy gửi tin nhắn trước khi truyền lên socket.
- **Quick Reply Templates:** Quản lý và chèn mẫu câu trả lời nhanh vào thanh soạn thảo.
- **Mã hóa Keychain AES-256-CBC + HMAC-SHA256:** Cơ chế Encrypt-then-MAC bảo vệ toàn bộ dữ liệu nhạy cảm theo `accountScope`.
- **Chặn quảng cáo toàn diện:** Vô hiệu hóa `ZInstantFeedAdsView`, `LocationOAAdsCell` và chặn network requests quảng cáo.

---

## [Build 1 - 4] — 2026-11-08
### Nền tảng & Clean-Room Architecture
- Thiết lập kiến trúc Clean-room độc lập (không Theos, không Substrate/ElleKit).
- Xây dựng `ZLModHookEngine` với kiểm chứng ABI và chữ ký phương thức nghiêm ngặt.
- Xác lập bộ 84 anchors đối chiếu trực tiếp với binary Zalo `26.10.02` / `26.11.01`.
- Triển khai `Packaging/package_ipa.py` tiêm dylib và đóng gói IPA no-jailbreak.
