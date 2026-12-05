// language: Objective-C, file: ZLModUI.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Zalo Mod Vietnamese settings dashboard and child management screens:
//   - ZLModConversationPoliciesViewController (tùy chỉnh từng hội thoại)
//   - ZLModAntiRecallHistoryViewController (lịch sử tin nhắn & ảnh đã thu hồi)
//   - ZLModQuickRepliesViewController (mẫu trả lời nhanh)
//   - ZLModPrivateNotesViewController (ghi chú riêng tư mã hóa)
//   - ZLModDiagnosticsViewController (trạng thái mô-đun & nhật ký hệ thống)

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

extern NSString *ZLModGlassMaterialDescription(void);

static UIImage *ZLModSettingsSymbolIcon(NSString *symbolName) {
    if (symbolName.length == 0) return nil;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17.0
                                                                                      weight:UIImageSymbolWeightMedium];
    UIImage *img = [UIImage systemImageNamed:symbolName withConfiguration:cfg];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

#pragma mark - 1. Tùy chỉnh từng hội thoại

@interface ZLModConversationPoliciesViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, id> *> *entries;
@end

@implementation ZLModConversationPoliciesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Tùy chỉnh từng hội thoại";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Xóa tất cả"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(clearAllTapped:)];
    [self reloadEntries];
}

- (void)reloadEntries {
    self.entries = [[ZLModConversationPolicyStore shared] summaryEntriesForCurrentAccount];
    self.navigationItem.rightBarButtonItem.enabled = (self.entries.count > 0);
    [self.tableView reloadData];
}

- (void)clearAllTapped:(__unused id)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Đặt lại tùy chỉnh hội thoại?"
                                                                   message:@"Xóa toàn bộ thiết lập Ẩn đã xem, Ẩn đang nhập và Chấm xanh chưa đọc của tài khoản hiện tại."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đặt lại"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [[ZLModConversationPolicyStore shared] resetPoliciesForCurrentAccount];
        [self reloadEntries];
        ZLModShowToast(@"Đã đặt lại tùy chỉnh hội thoại");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(__unused NSInteger)section {
    return (NSInteger)MAX(self.entries.count, (NSUInteger)1);
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(__unused NSInteger)section {
    return @"Mẹo: Nhấn giữ vào một cuộc trò chuyện bất kỳ ở danh sách tin nhắn Zalo để bật/tắt nhanh Ẩn đã xem, Ẩn đang nhập, Đánh dấu chưa đọc hoặc Ghi chú riêng tư.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.entries.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.textLabel.text = @"Chưa có hội thoại nào được tùy chỉnh riêng";
        empty.textLabel.textColor = [UIColor secondaryLabelColor];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
        return empty;
    }

    static NSString *cellId = @"ZLModPolicyCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
    }

    NSDictionary *entry = self.entries[(NSUInteger)indexPath.row];
    NSString *convType = [entry[@"convType"] isEqualToString:@"group"] ? @"Nhóm" : @"Cá nhân";
    cell.textLabel.text = [NSString stringWithFormat:@"%@ • %@", convType, entry[@"threadHash"] ?: @"id"];

    NSMutableArray<NSString *> *flags = [NSMutableArray array];
    if ([entry[@"hideSeen"] boolValue]) [flags addObject:@"Ẩn đã xem"];
    if ([entry[@"hideTyping"] boolValue]) [flags addObject:@"Ẩn đang nhập"];
    if ([entry[@"localUnread"] boolValue]) [flags addObject:@"Chấm xanh chưa đọc"];
    cell.detailTextLabel.text = [flags componentsJoinedByString:@" • "];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.entries.count == 0 || (NSUInteger)indexPath.row >= self.entries.count) return;

    NSDictionary *entry = self.entries[(NSUInteger)indexPath.row];
    NSString *compoundKey = entry[@"key"];
    if (![compoundKey isKindOfClass:[NSString class]]) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:entry[@"threadHash"] ?: @"Hội thoại"
                                                                   message:@"Đặt lại cuộc trò chuyện này về mặc định?"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Khôi phục mặc định"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [[ZLModConversationPolicyStore shared] resetPolicyAtCompoundKey:compoundKey];
        [self reloadEntries];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        UITableViewCell *c = [tableView cellForRowAtIndexPath:indexPath];
        sheet.popoverPresentationController.sourceView = c ?: self.view;
        sheet.popoverPresentationController.sourceRect = c ? c.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

@end

#pragma mark - 2. Lịch sử tin nhắn thu hồi

@interface ZLModAntiRecallHistoryViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, id> *> *entries;
@end

@implementation ZLModAntiRecallHistoryViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Lịch sử tin nhắn thu hồi";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Xóa lịch sử"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(clearTapped:)];
    [self reloadEntries];
}

- (void)reloadEntries {
    self.entries = [[ZLModAntiRecallStore shared] entriesForCurrentAccount];
    self.navigationItem.rightBarButtonItem.enabled = (self.entries.count > 0);
    [self.tableView reloadData];
}

- (void)clearTapped:(__unused id)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xóa bản sao tin nhắn thu hồi?"
                                                                   message:@"Xóa toàn bộ lịch sử văn bản và hình ảnh đã thu hồi của tài khoản hiện tại."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xóa sạch"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [[ZLModAntiRecallStore shared] clearCurrentAccountHistory];
        [self reloadEntries];
        ZLModShowToast(@"Đã xóa lịch sử chống thu hồi");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(__unused NSInteger)section {
    return (NSInteger)MAX(self.entries.count, (NSUInteger)1);
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(__unused NSInteger)section {
    return @"Văn bản và ảnh thu hồi được mã hóa cục bộ trên máy (tự xóa sau 14 ngày). Chạm vào một mục để xem nội dung hoặc lưu ảnh.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.entries.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.textLabel.text = @"Chưa có tin nhắn thu hồi nào được lưu";
        empty.textLabel.textColor = [UIColor secondaryLabelColor];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
        return empty;
    }

    static NSString *cellId = @"ZLModRecallCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
    }

    NSDictionary *rec = self.entries[(NSUInteger)indexPath.row];
    NSDate *savedDate = [NSDate dateWithTimeIntervalSince1970:[rec[@"savedAt"] doubleValue]];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"HH:mm dd/MM/yyyy";

    BOOL hasPhoto = [rec[@"hasPhoto"] boolValue];
    UIImage *thumb = hasPhoto ? [[ZLModAntiRecallStore shared] revealImageForEntryKey:rec[@"key"]] : nil;
    cell.imageView.image = thumb;
    cell.imageView.layer.cornerRadius = 6.0;
    cell.imageView.clipsToBounds = YES;

    cell.textLabel.text = [NSString stringWithFormat:@"%@Hội thoại %@ • Người gửi %@",
                           hasPhoto ? @"🖼 " : @"",
                           rec[@"threadHash"] ?: @"ẩn",
                           rec[@"senderHash"] ?: @"ẩn"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"Lưu lúc %@ • %@",
                                 [fmt stringFromDate:savedDate],
                                 hasPhoto ? @"Chạm để xem / lưu ảnh" : @"Chạm để xem nội dung"];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.entries.count == 0 || (NSUInteger)indexPath.row >= self.entries.count) return;

    NSDictionary *rec = self.entries[(NSUInteger)indexPath.row];
    NSString *key = rec[@"key"];
    UIImage *photo = [[ZLModAntiRecallStore shared] revealImageForEntryKey:key];
    NSString *revealed = [[ZLModAntiRecallStore shared] revealTextForEntryKey:key];

    if (photo) {
        ZLModPresentPhotoViewer(photo, rec[@"senderHash"], revealed, self);
        return;
    }

    if (!revealed) {
        revealed = @"Không thể giải mã bản ghi này (khóa hoặc tài khoản không khớp).";
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Nội dung đã thu hồi"
                                                                   message:revealed
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sao chép"
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        [UIPasteboard generalPasteboard].string = revealed;
        ZLModShowToast(@"Đã sao chép vào bộ nhớ tạm");
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - 3. Mẫu trả lời nhanh

@interface ZLModQuickRepliesViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSString *> *templates;
@end

@implementation ZLModQuickRepliesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Mẫu trả lời nhanh";
    UIBarButtonItem *addBtn = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                                            target:self
                                                                            action:@selector(addTapped:)];
    self.navigationItem.rightBarButtonItems = @[addBtn, self.editButtonItem];
    [self reloadTemplates];
}

- (void)reloadTemplates {
    self.templates = [[ZLModQuickReplyStore shared] quickReplies];
    [self.tableView reloadData];
}

- (void)addTapped:(__unused id)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Thêm mẫu trả lời nhanh"
                                                                   message:@"Nội dung chỉ được điền vào ô nhập tin nhắn, không tự động gửi."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Nhập nội dung mẫu...";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Thêm"
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        NSString *text = alert.textFields.firstObject.text ?: @"";
        if ([[ZLModQuickReplyStore shared] addQuickReply:text]) {
            [self reloadTemplates];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return (NSInteger)MAX(self.templates.count, (NSUInteger)1);
    return 1;
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return (section == 0) ? @"Danh sách mẫu câu (Chạm để chèn hoặc sửa)" : @"Khôi phục";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1) {
        UITableViewCell *resetCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        resetCell.textLabel.text = @"Khôi phục mẫu câu mặc định";
        resetCell.textLabel.textColor = [UIColor systemRedColor];
        return resetCell;
    }

    if (self.templates.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.textLabel.text = @"Chưa có mẫu câu nào (Nhấn + để thêm)";
        empty.textLabel.textColor = [UIColor secondaryLabelColor];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
        return empty;
    }

    static NSString *cellId = @"ZLModQuickReplyCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellId];
        cell.textLabel.numberOfLines = 2;
    }
    cell.textLabel.text = self.templates[(NSUInteger)indexPath.row];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (BOOL)tableView:(__unused UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return (indexPath.section == 0 && self.templates.count > 0);
}

- (BOOL)tableView:(__unused UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    return (indexPath.section == 0 && self.templates.count > 1);
}

- (void)tableView:(__unused UITableView *)tableView
commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete && indexPath.section == 0) {
        [[ZLModQuickReplyStore shared] removeQuickReplyAtIndex:(NSUInteger)indexPath.row];
        [self reloadTemplates];
    }
}

- (void)tableView:(__unused UITableView *)tableView
moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath
      toIndexPath:(NSIndexPath *)destinationIndexPath {
    if (sourceIndexPath.section != 0 || destinationIndexPath.section != 0) {
        [self reloadTemplates];
        return;
    }
    [[ZLModQuickReplyStore shared] moveQuickReplyFromIndex:(NSUInteger)sourceIndexPath.row
                                                   toIndex:(NSUInteger)destinationIndexPath.row];
    [self reloadTemplates];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) {
        [[ZLModQuickReplyStore shared] resetDefaults];
        [self reloadTemplates];
        ZLModShowToast(@"Đã khôi phục mẫu câu mặc định");
        return;
    }
    if (self.templates.count == 0 || (NSUInteger)indexPath.row >= self.templates.count) return;

    NSUInteger rowIdx = (NSUInteger)indexPath.row;
    NSString *templateText = self.templates[rowIdx];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Mẫu trả lời nhanh"
                                                                   message:templateText
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chèn vào khung chat đang mở"
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        if ([[ZLModQuickReplyStore shared] insertTemplateIntoComposer:templateText]) {
            ZLModShowToast(@"Đã điền vào khung nhập tin nhắn");
        } else {
            [UIPasteboard generalPasteboard].string = templateText;
            ZLModShowToast(@"Đã sao chép mẫu câu vào bộ nhớ tạm");
        }
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chỉnh sửa mẫu câu..."
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        UIAlertController *edit = [UIAlertController alertControllerWithTitle:@"Chỉnh sửa mẫu câu"
                                                                      message:nil
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [edit addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.text = templateText;
        }];
        [edit addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
        [edit addAction:[UIAlertAction actionWithTitle:@"Lưu"
                                                 style:UIAlertActionStyleDefault
                                               handler:^(__unused UIAlertAction *a) {
            NSString *updated = edit.textFields.firstObject.text ?: @"";
            if ([[ZLModQuickReplyStore shared] updateQuickReplyAtIndex:rowIdx withText:updated]) {
                [self reloadTemplates];
            }
        }]];
        [self presentViewController:edit animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Xóa mẫu này"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [[ZLModQuickReplyStore shared] removeQuickReplyAtIndex:rowIdx];
        [self reloadTemplates];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        UITableViewCell *c = [tableView cellForRowAtIndexPath:indexPath];
        sheet.popoverPresentationController.sourceView = c ?: self.view;
        sheet.popoverPresentationController.sourceRect = c ? c.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

@end

#pragma mark - 4. Ghi chú riêng tư

@interface ZLModPrivateNotesViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, NSString *> *> *entries;
@end

@implementation ZLModPrivateNotesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Ghi chú riêng tư";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Xóa tất cả"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(clearAllTapped:)];
    [self reloadNotes];
}

- (void)reloadNotes {
    self.entries = [[ZLModPrivateNotesStore shared] allEntriesForCurrentAccount];
    self.navigationItem.rightBarButtonItem.enabled = (self.entries.count > 0);
    [self.tableView reloadData];
}

- (void)clearAllTapped:(__unused id)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xóa toàn bộ ghi chú?"
                                                                   message:@"Xóa toàn bộ ghi chú riêng tư đã mã hóa của tài khoản hiện tại."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xóa"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [[ZLModPrivateNotesStore shared] clearCurrentAccountNotes];
        [self reloadNotes];
        ZLModShowToast(@"Đã xóa tất cả ghi chú riêng tư");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(__unused NSInteger)section {
    return (NSInteger)MAX(self.entries.count, (NSUInteger)1);
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(__unused NSInteger)section {
    return @"Mẹo: Nhấn giữ vào một cuộc trò chuyện ở danh sách tin nhắn Zalo rồi chọn \"Ghi chú riêng tư\" để thêm hoặc sửa ghi chú mã hóa.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.entries.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.textLabel.text = @"Chưa có ghi chú riêng tư nào";
        empty.textLabel.textColor = [UIColor secondaryLabelColor];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
        return empty;
    }

    static NSString *cellId = @"ZLModNoteCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
    }
    NSDictionary *entry = self.entries[(NSUInteger)indexPath.row];
    cell.textLabel.text = entry[@"note"] ?: @"";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"Hội thoại: %@", entry[@"threadHash"] ?: @"ẩn"];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.entries.count == 0 || (NSUInteger)indexPath.row >= self.entries.count) return;
    NSDictionary *entry = self.entries[(NSUInteger)indexPath.row];
    NSString *tid = entry[@"threadId"];
    if (tid.length == 0) return;

    ZLModPresentPrivateNoteEditor(self, tid, entry[@"threadHash"], ^(__unused BOOL saved) {
        [self reloadNotes];
    });
}

@end

#pragma mark - 5. Trạng thái & Nhật ký hệ thống (Gộp gọn gàng)

@interface ZLModDiagnosticsViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSString *> *moduleNames;
@property (nonatomic, strong) NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *statuses;
@property (nonatomic, strong) NSArray<NSString *> *lines;
@end

@implementation ZLModDiagnosticsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Trạng thái & Nhật ký";
    UIBarButtonItem *copyBtn = [[UIBarButtonItem alloc] initWithTitle:@"Sao chép"
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(copyLogs:)];
    UIBarButtonItem *clearBtn = [[UIBarButtonItem alloc] initWithTitle:@"Xóa nhật ký"
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(clearLogs:)];
    self.navigationItem.rightBarButtonItems = @[clearBtn, copyBtn];
    [self reloadDiagnostics];
}

- (void)reloadDiagnostics {
    self.statuses = ZLModAllModuleStatuses();
    self.moduleNames = [[self.statuses allKeys] sortedArrayUsingSelector:@selector(compare:)];
    self.lines = ZLModReadRecentLogs(150);
    [self.tableView reloadData];
}

- (void)copyLogs:(__unused id)sender {
    NSString *joined = [self.lines componentsJoinedByString:@"\n"];
    [UIPasteboard generalPasteboard].string = joined ?: @"";
    ZLModShowToast(@"Đã sao chép nhật ký vào bộ nhớ tạm");
}

- (void)clearLogs:(__unused id)sender {
    ZLModClearLogs();
    [self reloadDiagnostics];
    ZLModShowToast(@"Đã xóa nhật ký");
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return (NSInteger)self.moduleNames.count;
    return (NSInteger)MAX(self.lines.count, (NSUInteger)1);
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"Mô-đun hệ thống";
    return @"Nhật ký hoạt động gần đây";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        static NSString *statusCellId = @"ZLModStatusCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:statusCellId];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:statusCellId];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        NSString *name = self.moduleNames[(NSUInteger)indexPath.row];
        NSDictionary *info = self.statuses[name];
        BOOL active = [info[@"status"] isEqualToString:ZLModModuleStatusHookInstalled];
        cell.textLabel.text = [NSString stringWithFormat:@"%@ • %@", name, active ? @"Đang hoạt động" : @"Chưa kích hoạt"];
        cell.detailTextLabel.text = info[@"detail"] ?: @"";
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        return cell;
    }

    static NSString *logCellId = @"ZLModLogLineCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:logCellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:logCellId];
        cell.textLabel.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
        cell.textLabel.numberOfLines = 0;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (self.lines.count == 0) {
        cell.textLabel.text = @"Nhật ký trống";
        cell.textLabel.textColor = [UIColor secondaryLabelColor];
    } else {
        cell.textLabel.text = self.lines[(NSUInteger)indexPath.row];
        cell.textLabel.textColor = [UIColor labelColor];
    }
    return cell;
}

@end

#pragma mark - 6. Màn hình chính Zalo Mod

@interface ZLModSettingsViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) NSArray<NSDictionary *> *model;
@end

@implementation ZLModSettingsViewController

+ (instancetype)make {
    ZLModSettingsViewController *vc = [[ZLModSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    vc.title = @"Zalo Mod";
    return vc;
}

+ (void)pushFrom:(UIViewController *)host {
    ZLModSettingsViewController *dash = [ZLModSettingsViewController make];
    UINavigationController *nav = host.navigationController;
    if (!nav && [host isKindOfClass:[UINavigationController class]]) {
        nav = (UINavigationController *)host;
    }
    if (nav) {
        [nav pushViewController:dash animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:dash];
    dash.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Đóng"
                                         style:UIBarButtonItemStyleDone
                                        target:dash
                                        action:@selector(dismissSelf:)];
    wrapper.modalPresentationStyle = UIModalPresentationFormSheet;
    [host presentViewController:wrapper animated:YES completion:nil];
}

- (void)dismissSelf:(__unused id)sender {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self buildModel];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 54.0;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(externalStateDidChange:) name:ZLModConversationPolicyDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(externalStateDidChange:) name:ZLModAccountDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(externalStateDidChange:) name:ZLModThemeDidChangeNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)externalStateDidChange:(__unused NSNotification *)note {
    if (!self.isViewLoaded || !self.view.window) return;
    [self buildModel];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self buildModel];
    [self.tableView reloadData];
}

- (void)buildModel {
    ZLModThemeManager *themeMgr = [ZLModThemeManager shared];
    ZLModChatWallpaperManager *wpMgr = [ZLModChatWallpaperManager shared];
    NSString *presetLabel = [themeMgr displayNameForPreset:[themeMgr activePresetId]];
    NSString *tintLabel = ([themeMgr customTintHex].length > 0) ? [themeMgr customTintHex] : @"Mặc định";
    NSString *wpLabel = [wpMgr hasCustomWallpaper]
        ? [NSString stringWithFormat:@"Đang bật (Mờ %.0f%%)", [wpMgr dimAlpha] * 100.0]
        : @"Mặc định Zalo";

    NSArray *appearance = @[
        @{ @"title": @"Thanh điều hướng Liquid Glass",
           @"subtitle": ZLModGlassMaterialDescription(),
           @"icon": @"dock.rectangle",
           @"key": kZLModGlassTabBar, @"switch": @YES },
        @{ @"title": @"Hình nền khung chat",
           @"value": wpLabel,
           @"icon": @"photo.on.rectangle",
           @"action": @"chat_wallpaper" },
        @{ @"title": @"Chủ đề giao diện",
           @"value": presetLabel,
           @"icon": @"paintbrush",
           @"action": @"theme_preset" },
        @{ @"title": @"Màu nhấn tùy chỉnh (#HEX)",
           @"value": tintLabel,
           @"icon": @"paintpalette",
           @"action": @"theme_tint" },
    ];

    NSUInteger recallCount = [[ZLModAntiRecallStore shared] preservedCountForCurrentAccount];
    NSTimeInterval delaySec = [[ZLModDelaySendManager shared] delayDuration];
    NSArray *messaging = @[
        @{ @"title": @"Chống thu hồi tin nhắn & ảnh",
           @"subtitle": @"Giữ lại văn bản và ảnh gốc khi đối phương thu hồi",
           @"icon": @"arrow.uturn.backward.circle",
           @"key": kZLModAntiRecall, @"switch": @YES },
        @{ @"title": @"Nhãn thu hồi thu gọn",
           @"subtitle": @"Hiển thị gọn \"↩ Đã thu hồi\" thay cho thông báo dài",
           @"icon": @"tag",
           @"key": kZLModAntiRecallCompactBadge, @"switch": @YES },
        @{ @"title": @"Bỏ qua tin do chính mình thu hồi",
           @"subtitle": @"Cho phép thu hồi bình thường với tin nhắn bạn tự thu hồi",
           @"icon": @"person.badge.minus",
           @"key": kZLModAntiRecallIgnoreSelf, @"switch": @YES },
        @{ @"title": @"Lịch sử tin nhắn thu hồi",
           @"value": [NSString stringWithFormat:@"%lu mục", (unsigned long)recallCount],
           @"icon": @"clock.arrow.circlepath",
           @"action": @"antirecall_history" },
        @{ @"title": @"Gửi ảnh Original mặc định",
           @"subtitle": @"Mở khóa và tự chọn sẵn chế độ Original (ảnh gốc không nén) khi gửi ảnh",
           @"icon": @"camera.aperture",
           @"key": kZLModAutoOriginalPhoto, @"switch": @YES },
        @{ @"title": @"Tự động bật gửi ảnh HD",
           @"subtitle": @"Tự chọn sẵn chế độ HD mỗi khi mở trình chọn ảnh chat",
           @"icon": @"sparkles.rectangle.stack",
           @"key": kZLModAutoHDPhoto, @"switch": @YES },
        @{ @"title": @"Gửi video chất lượng cao (HD)",
           @"subtitle": @"Giữ nguyên độ nét cao khi gửi video qua khung trò chuyện",
           @"icon": @"film",
           @"key": kZLModAutoHDVideo, @"switch": @YES },
        @{ @"title": @"Nâng giới hạn dung lượng & thời lượng gửi",
           @"subtitle": @"Tăng giới hạn kích thước ảnh gốc (1 GB) và thời lượng gửi video",
           @"icon": @"arrow.up.doc",
           @"key": kZLModRaiseUploadLimit, @"switch": @YES },
        @{ @"title": @"Hoãn gửi tin nhắn",
           @"subtitle": @"Hiện thanh Hủy gửi trước khi tin nhắn được phát đi",
           @"icon": @"timer",
           @"key": kZLModDelaySend, @"switch": @YES },
        @{ @"title": @"Thời gian hoãn gửi",
           @"value": [NSString stringWithFormat:@"%.0f giây", delaySec],
           @"icon": @"hourglass",
           @"action": @"delay_duration" },
    ];

    NSUInteger policyCount = [[ZLModConversationPolicyStore shared] customizedCountForCurrentAccount];
    NSArray *privacy = @[
        @{ @"title": @"Ẩn trạng thái đã xem",
           @"subtitle": @"Không báo \"Đã xem\" khi đọc tin nhắn",
           @"icon": @"eye.slash",
           @"key": kZLModHideSeen, @"switch": @YES },
        @{ @"title": @"Ẩn trạng thái đang nhập",
           @"subtitle": @"Không hiện \"Đang soạn tin...\" với người khác",
           @"icon": @"keyboard.chevron.compact.down",
           @"key": kZLModHideTyping, @"switch": @YES },
        @{ @"title": @"Chặn biên nhận đã đọc",
           @"subtitle": @"Không gửi xác nhận đã đọc lên máy chủ",
           @"icon": @"checkmark.circle.badge.xmark",
           @"key": kZLModHideReadReceipts, @"switch": @YES },
        @{ @"title": @"Mở khóa mã hóa đầu-cuối (E2EE)",
           @"subtitle": @"Bật tùy chọn nâng cấp mã hóa đầu-cuối cho trò chuyện đơn và nhóm",
           @"icon": @"lock.shield",
           @"key": kZLModUnlockE2EE, @"switch": @YES },
        @{ @"title": @"Tùy chỉnh từng hội thoại",
           @"value": [NSString stringWithFormat:@"%lu hội thoại", (unsigned long)policyCount],
           @"icon": @"person.2",
           @"action": @"conv_policies" },
    ];

    NSUInteger quickCount = [[ZLModQuickReplyStore shared] quickReplies].count;
    NSUInteger notesCount = [[ZLModPrivateNotesStore shared] allEntriesForCurrentAccount].count;
    NSArray *utilitiesAndAds = @[
        @{ @"title": @"Mẫu trả lời nhanh",
           @"value": [NSString stringWithFormat:@"%lu mẫu", (unsigned long)quickCount],
           @"icon": @"text.bubble",
           @"action": @"quick_replies" },
        @{ @"title": @"Ghi chú riêng tư",
           @"value": [NSString stringWithFormat:@"%lu ghi chú", (unsigned long)notesCount],
           @"icon": @"lock.doc",
           @"action": @"private_notes" },
        @{ @"title": @"Ẩn quảng cáo trong ứng dụng",
           @"subtitle": @"Ẩn các thẻ quảng cáo trên bảng tin và danh sách",
           @"icon": @"nosign",
           @"key": kZLModHideAds, @"switch": @YES },
        @{ @"title": @"Chặn tải quảng cáo mạng",
           @"subtitle": @"Chặn kết nối tới máy chủ phân phối quảng cáo",
           @"icon": @"shield.lefthalf.filled",
           @"key": kZLModBlockAdRequests, @"switch": @YES },
        @{ @"title": @"Chặn theo dõi & phân tích",
           @"subtitle": @"Tắt thu thập dữ liệu sử dụng và Firebase nền",
           @"icon": @"hand.raised",
           @"key": kZLModBlockTracking, @"switch": @YES },
        @{ @"title": @"Chặn log QoS nền",
           @"subtitle": @"Chặn gửi nhật ký QoS nền để tiết kiệm pin và dung lượng",
           @"icon": @"antenna.radiowaves.left.and.right.slash",
           @"key": kZLModBlockQoS, @"switch": @YES },
    ];

    NSArray *features = @[
        @{ @"title": @"Nhạc trang cá nhân",
           @"subtitle": @"Khôi phục mục cài nhạc nền trên trang cá nhân",
           @"icon": @"music.note",
           @"key": kZLModRestoreProfileMusic, @"switch": @YES },
        @{ @"title": @"Sao lưu Google Drive",
           @"subtitle": @"Hiện lại tùy chọn sao lưu dữ liệu qua Google Drive",
           @"icon": @"externaldrive.badge.icloud",
           @"key": kZLModRestoreGDrive, @"switch": @YES },
        @{ @"title": @"Tab Mở rộng",
           @"subtitle": @"Bật lại tab mở rộng ẩn trên thanh điều hướng",
           @"icon": @"square.grid.2x2",
           @"key": kZLModRestoreMoreTab, @"switch": @YES },
    ];

    NSDictionary *statuses = ZLModAllModuleStatuses();
    NSUInteger installedModules = 0;
    for (NSString *m in statuses) {
        if ([statuses[m][@"status"] isEqualToString:ZLModModuleStatusHookInstalled]) {
            installedModules++;
        }
    }
    NSString *hostVer = [ZLModCompatibility hostVersion];
    NSString *reason = [ZLModCompatibility supportReason];
    NSString *zaloStatus = [ZLModCompatibility hostSupported]
        ? [NSString stringWithFormat:@"%@ (Tương thích)", hostVer]
        : [NSString stringWithFormat:@"%@ (%@)", hostVer, reason];

    NSArray *about = @[
        @{ @"title": @"Tác giả",
           @"value": ZLMOD_AUTHOR,
           @"icon": @"person.crop.circle.badge.checkmark" },
        @{ @"title": @"Phiên bản Mod",
           @"value": [NSString stringWithFormat:@"%@ (%@)", ZLMOD_VERSION, ZLMOD_BUILD],
           @"icon": @"sparkles" },
        @{ @"title": @"Phiên bản Zalo",
           @"value": zaloStatus,
           @"icon": @"checkmark.seal" },
        @{ @"title": @"Xem & Sao chép User ID",
           @"value": @"Chạm để chép",
           @"icon": @"person.text.rectangle",
           @"action": @"copy_uid" },
        @{ @"title": @"Dọn bộ nhớ đệm Zalo Mod",
           @"value": @"Nhật ký & tệp tạm",
           @"icon": @"sparkles.tv",
           @"action": @"clean_mod_cache" },
        @{ @"title": @"Trạng thái & Nhật ký hệ thống",
           @"value": [NSString stringWithFormat:@"%lu/%lu hoạt động", (unsigned long)installedModules, (unsigned long)statuses.count],
           @"icon": @"waveform.path.ecg",
           @"action": @"diagnostics" },
        @{ @"title": @"Đặt lại mặc định Zalo Mod",
           @"value": @"",
           @"icon": @"arrow.counterclockwise",
           @"action": @"reset_all" },
    ];

    self.model = @[
        @{ @"header": @"Giao diện", @"rows": appearance },
        @{ @"header": @"Tin nhắn & Chống thu hồi", @"rows": messaging },
        @{ @"header": @"Quyền riêng tư", @"rows": privacy },
        @{ @"header": @"Tiện ích & Chặn quảng cáo", @"rows": utilitiesAndAds },
        @{ @"header": @"Khôi phục tính năng ẩn", @"rows": features },
        @{ @"header": @"Thông tin Zalo Mod", @"rows": about },
    ];
}

#pragma mark - Table Data Source & Delegate

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return (NSInteger)self.model.count;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self.model[(NSUInteger)section][@"rows"] count];
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.model[(NSUInteger)section][@"header"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = self.model[(NSUInteger)indexPath.section][@"rows"][(NSUInteger)indexPath.row];
    NSString *key = row[@"key"];
    NSString *action = row[@"action"];
    UIImage *icon = ZLModSettingsSymbolIcon(row[@"icon"]);

    if (key) {
        static NSString *cellId = @"ZLModSwitchCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
        cell.imageView.image = icon;
        cell.imageView.tintColor = [UIColor systemBlueColor];
        cell.textLabel.text = row[@"title"];
        cell.detailTextLabel.text = row[@"subtitle"];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.numberOfLines = 2;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;

        UISwitch *sw = [cell.accessoryView isKindOfClass:[UISwitch class]]
            ? (UISwitch *)cell.accessoryView
            : nil;
        if (!sw) {
            sw = [[UISwitch alloc] init];
            [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        }
        objc_setAssociatedObject(sw, "zlmod.pref.key", key, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [sw setOn:[[ZLModPreferences shared] boolForKey:key] animated:NO];
        return cell;
    }

    if (action) {
        static NSString *actionId = @"ZLModActionCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:actionId];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:actionId];
        cell.imageView.image = icon;
        cell.textLabel.text = row[@"title"];
        cell.detailTextLabel.text = row[@"value"];
        if ([action isEqualToString:@"reset_all"]) {
            cell.imageView.tintColor = [UIColor systemRedColor];
            cell.textLabel.textColor = [UIColor systemRedColor];
            cell.accessoryType = UITableViewCellAccessoryNone;
        } else {
            cell.imageView.tintColor = [UIColor systemBlueColor];
            cell.textLabel.textColor = [UIColor labelColor];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    static NSString *infoId = @"ZLModInfoCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:infoId];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:infoId];
    cell.imageView.image = icon;
    cell.imageView.tintColor = [UIColor systemBlueColor];
    cell.textLabel.text = row[@"title"];
    cell.textLabel.textColor = [UIColor labelColor];
    cell.detailTextLabel.text = row[@"value"];
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.model[(NSUInteger)indexPath.section][@"rows"][(NSUInteger)indexPath.row];
    NSString *action = row[@"action"];
    if (!action) return;

    if ([action isEqualToString:@"chat_wallpaper"]) {
        [self presentChatWallpaperMenuFromIndexPath:indexPath];
    } else if ([action isEqualToString:@"theme_preset"]) {
        [self presentThemePresetPickerFromIndexPath:indexPath];
    } else if ([action isEqualToString:@"theme_tint"]) {
        [self presentThemeTintEditor];
    } else if ([action isEqualToString:@"conv_policies"]) {
        ZLModConversationPoliciesViewController *vc = [[ZLModConversationPoliciesViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([action isEqualToString:@"antirecall_history"]) {
        ZLModAntiRecallHistoryViewController *vc = [[ZLModAntiRecallHistoryViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([action isEqualToString:@"delay_duration"]) {
        [self presentDelayDurationPickerFromIndexPath:indexPath];
    } else if ([action isEqualToString:@"quick_replies"]) {
        ZLModQuickRepliesViewController *vc = [[ZLModQuickRepliesViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([action isEqualToString:@"private_notes"]) {
        ZLModPrivateNotesViewController *vc = [[ZLModPrivateNotesViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([action isEqualToString:@"copy_uid"]) {
        [self handleCopyCurrentUserId];
    } else if ([action isEqualToString:@"clean_mod_cache"]) {
        [self handleCleanModCache];
    } else if ([action isEqualToString:@"diagnostics"]) {
        ZLModDiagnosticsViewController *vc = [[ZLModDiagnosticsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([action isEqualToString:@"reset_all"]) {
        [self presentResetAllConfirmation];
    }
}

#pragma mark - Hình nền khung chat & Công cụ tiện ích

- (void)presentChatWallpaperMenuFromIndexPath:(NSIndexPath *)indexPath {
    ZLModChatWallpaperManager *wpMgr = [ZLModChatWallpaperManager shared];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Hình nền khung chat"
                                                                   message:@"Chọn ảnh bất kỳ từ Thư viện Ảnh để đặt làm nền chung cho các cuộc trò chuyện."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chọn ảnh từ Thư viện..."
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *a) {
        if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
            ZLModShowToast(@"Thiết bị không hỗ trợ mở Thư viện Ảnh");
            return;
        }
        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];

    for (NSNumber *pct in @[@0, @15, @30, @45]) {
        NSString *label = [NSString stringWithFormat:@"Độ tối phủ nền: %ld%%", (long)pct.integerValue];
        [sheet addAction:[UIAlertAction actionWithTitle:label
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *a) {
            [wpMgr setDimAlpha:pct.doubleValue / 100.0];
            [self buildModel];
            [self.tableView reloadData];
            ZLModShowToast([NSString stringWithFormat:@"Đã đặt độ tối phủ nền %ld%%", (long)pct.integerValue]);
        }]];
    }

    if ([wpMgr hasCustomWallpaper]) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Khôi phục nền mặc định Zalo"
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(__unused UIAlertAction *a) {
            [wpMgr clearWallpaper];
            [self buildModel];
            [self.tableView reloadData];
            ZLModShowToast(@"Đã khôi phục nền chat mặc định");
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        UITableViewCell *c = [self.tableView cellForRowAtIndexPath:indexPath];
        sheet.popoverPresentationController.sourceView = c ?: self.view;
        sheet.popoverPresentationController.sourceRect = c ? c.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker
didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    UIImage *chosen = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{
        if ([chosen isKindOfClass:[UIImage class]]) {
            if ([[ZLModChatWallpaperManager shared] saveWallpaperImage:chosen]) {
                [self buildModel];
                [self.tableView reloadData];
                ZLModShowToast(@"Đã cập nhật hình nền khung chat");
            }
        }
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)handleCopyCurrentUserId {
    NSString *uid = nil;
    Class ctxCls = NSClassFromString(@"ZAApplicationContext");
    SEL sharedSel = sel_registerName("sharedContext");
    if (ctxCls && [ctxCls respondsToSelector:sharedSel]) {
        @try {
            id ctx = ((id (*)(id, SEL))objc_msgSend)(ctxCls, sharedSel);
            uid = ctx ? ZLModSafeStringProperty(ctx, sel_registerName("currentUserId")) : nil;
        } @catch (__unused NSException *e) { uid = nil; }
    }
    if (uid.length == 0) {
        ZLModShowToast(@"Chưa phát hiện User ID đang đăng nhập");
        return;
    }
    [UIPasteboard generalPasteboard].string = uid;
    ZLModShowToast([NSString stringWithFormat:@"Đã sao chép User ID: %@", uid]);
}

- (void)handleCleanModCache {
    [[ZLModAntiRecallStore shared] pruneExpiredEntries];
    ZLModClearLogs();
    [self buildModel];
    [self.tableView reloadData];
    ZLModShowToast(@"Đã dọn sạch bộ nhớ đệm & nhật ký tạm của Zalo Mod");
}

#pragma mark - Hộp thoại chọn & xác nhận

- (void)presentThemePresetPickerFromIndexPath:(NSIndexPath *)indexPath {
    ZLModThemeManager *mgr = [ZLModThemeManager shared];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Chọn chủ đề giao diện"
                                                                   message:@"Chọn \"Mặc định hệ thống\" để giữ nguyên hoàn toàn giao diện gốc của Zalo."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *presetId in [mgr availablePresetIds]) {
        NSString *title = [mgr displayNameForPreset:presetId];
        [sheet addAction:[UIAlertAction actionWithTitle:title
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *action) {
            [mgr applyPresetNamed:presetId];
            [self buildModel];
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        UITableViewCell *c = [self.tableView cellForRowAtIndexPath:indexPath];
        sheet.popoverPresentationController.sourceView = c ?: self.view;
        sheet.popoverPresentationController.sourceRect = c ? c.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentThemeTintEditor {
    ZLModThemeManager *mgr = [ZLModThemeManager shared];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Màu nhấn tùy chỉnh (#RRGGBB)"
                                                                   message:@"Để trống để dùng màu mặc định của chủ đề hoặc Zalo."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Ví dụ: #0068FF";
        tf.text = [mgr customTintHex];
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Áp dụng"
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        NSString *hex = alert.textFields.firstObject.text ?: @"";
        [mgr applyCustomTintHex:hex];
        [self buildModel];
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentDelayDurationPickerFromIndexPath:(NSIndexPath *)indexPath {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Thời gian hoãn gửi"
                                                                   message:@"Chọn khoảng thời gian hiển thị nút Hủy gửi trước khi tin nhắn được gửi đi."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSNumber *sec in @[@1, @3, @5, @8, @10]) {
        NSString *label = [NSString stringWithFormat:@"%ld giây", (long)sec.integerValue];
        [sheet addAction:[UIAlertAction actionWithTitle:label
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *action) {
            [[ZLModDelaySendManager shared] setDelayDuration:sec.doubleValue];
            [self buildModel];
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        UITableViewCell *c = [self.tableView cellForRowAtIndexPath:indexPath];
        sheet.popoverPresentationController.sourceView = c ?: self.view;
        sheet.popoverPresentationController.sourceRect = c ? c.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentResetAllConfirmation {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Đặt lại mặc định Zalo Mod?"
                                                                   message:@"Tắt mọi công tắc tính năng, khôi phục giao diện gốc của Zalo và xóa tùy chỉnh riêng từng hội thoại."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đặt lại tất cả"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
        [[ZLModDelaySendManager shared] cancelAllPendingSends];
        [[ZLModPreferences shared] resetAllPreferences];
        [[ZLModThemeManager shared] resetTheme];
        [[ZLModConversationPolicyStore shared] resetAllPolicies];
        [self buildModel];
        [self.tableView reloadData];
        ZLModShowToast(@"Đã đặt lại toàn bộ cài đặt Zalo Mod");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)switchChanged:(UISwitch *)sw {
    NSString *key = objc_getAssociatedObject(sw, "zlmod.pref.key");
    if (!key) return;
    [[ZLModPreferences shared] setBool:sw.on forKey:key];
    if ([key isEqualToString:kZLModBlockTracking]) {
        [[ZLModPreferences shared] setBool:sw.on forKey:kZLModBlockFirebase];
    }
}

@end
