#import "OCSessionViewController+Internal.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "OCGlass.h"
#import "OCSessionCells.h"
#import "OCStore.h"

@implementation OCSessionViewController (Attachments)

- (void)buildFormAndAttachmentViews {
    _attachScroll = [[UIScrollView alloc] init];
    _attachScroll.translatesAutoresizingMaskIntoConstraints = NO;
    _attachScroll.showsHorizontalScrollIndicator = NO;
    _attachScroll.hidden = YES;
    _attachStack = [[UIStackView alloc] init];
    _attachStack.translatesAutoresizingMaskIntoConstraints = NO;
    _attachStack.axis = UILayoutConstraintAxisHorizontal;
    _attachStack.spacing = 6.0;
    [_attachScroll addSubview:_attachStack];
    [self.view addSubview:_attachScroll];
    [NSLayoutConstraint activateConstraints:@[
        [_attachScroll.leadingAnchor constraintEqualToAnchor:_composerGlass.leadingAnchor],
        [_attachScroll.trailingAnchor constraintEqualToAnchor:_composerGlass.trailingAnchor],
        [_attachScroll.bottomAnchor constraintEqualToAnchor:_composerGlass.topAnchor constant:-6.0],
        [_attachScroll.heightAnchor constraintEqualToConstant:30.0],
        [_attachStack.topAnchor constraintEqualToAnchor:_attachScroll.contentLayoutGuide.topAnchor],
        [_attachStack.bottomAnchor constraintEqualToAnchor:_attachScroll.contentLayoutGuide.bottomAnchor],
        [_attachStack.leadingAnchor constraintEqualToAnchor:_attachScroll.contentLayoutGuide.leadingAnchor],
        [_attachStack.trailingAnchor constraintEqualToAnchor:_attachScroll.contentLayoutGuide.trailingAnchor],
        [_attachStack.heightAnchor constraintEqualToAnchor:_attachScroll.frameLayoutGuide.heightAnchor],
    ]];

    _formDock = OCMakeGlassRect(28.0, NO);
    _formDock.hidden = YES;
    _formDock.accessibilityIdentifier = @"form-dock";
    [self.view addSubview:_formDock];
    _formStack = [[UIStackView alloc] init];
    _formStack.translatesAutoresizingMaskIntoConstraints = NO;
    _formStack.axis = UILayoutConstraintAxisVertical;
    _formStack.spacing = 0.0;
    [_formDock.contentView addSubview:_formStack];
    [NSLayoutConstraint activateConstraints:@[
        [_formDock.leadingAnchor constraintEqualToAnchor:_composerGlass.leadingAnchor],
        [_formDock.trailingAnchor constraintEqualToAnchor:_composerGlass.trailingAnchor],
        (_formBottom = [_formDock.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:10.0]),
        [_formStack.topAnchor constraintEqualToAnchor:_formDock.contentView.topAnchor constant:18.0],
        [_formStack.bottomAnchor constraintEqualToAnchor:_formDock.contentView.bottomAnchor constant:-14.0],
        [_formStack.leadingAnchor constraintEqualToAnchor:_formDock.contentView.leadingAnchor constant:16.0],
        [_formStack.trailingAnchor constraintEqualToAnchor:_formDock.contentView.trailingAnchor constant:-16.0],
    ]];
}

- (void)refreshAttachmentChips {
    for (UIView *v in [_attachStack.arrangedSubviews copy]) {
        [_attachStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    if (_uploadingCount > 0) {
        UILabel *ul = [[UILabel alloc] init];
        ul.text = [NSString stringWithFormat:@"  Uploading %ld…  ", (long)_uploadingCount];
        ul.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        ul.textColor = UIColor.secondaryLabelColor;
        ul.backgroundColor = UIColor.secondarySystemBackgroundColor;
        ul.layer.cornerRadius = 12.0;
        ul.clipsToBounds = YES;
        [_attachStack addArrangedSubview:ul];
    }
    for (NSUInteger i = 0; i < _attachments.count; i++) {
        OCStagedAttachment *att = _attachments[i];
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.tag = (NSInteger)i;
        UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
        c.title = att.name;
        c.baseBackgroundColor = UIColor.secondarySystemBackgroundColor;
        c.baseForegroundColor = UIColor.labelColor;
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.image = [UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]];
        c.imagePlacement = NSDirectionalRectEdgeTrailing;
        c.imagePadding = 5.0;
        c.contentInsets = NSDirectionalEdgeInsetsMake(4, 10, 4, 8);
        c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
            NSMutableDictionary *d = [a mutableCopy];
            d[NSFontAttributeName] = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
            return d;
        };
        chip.configuration = c;
        [chip addTarget:self action:@selector(removeAttachment:) forControlEvents:UIControlEventTouchUpInside];
        [_attachStack addArrangedSubview:chip];
    }
    _attachScroll.hidden = (_attachments.count == 0 && _uploadingCount == 0);
    [self updateComposerState];
}

- (void)removeAttachment:(UIButton *)btn {
    if (btn.tag >= 0 && btn.tag < (NSInteger)_attachments.count) {
        [_attachments removeObjectAtIndex:(NSUInteger)btn.tag];
        [self refreshAttachmentChips];
    }
}

- (void)stageUploadData:(NSData *)data fileName:(NSString *)name {
    if (data.length == 0) return;
    _uploadingCount += 1;
    [self refreshAttachmentChips];
    NSString *dir = [_store activeSession].directory;
    if (!dir.length) dir = [_store activeServer].defaultDirectory ?: @"";
    __weak typeof(self) ws = self;
    [_store uploadFileData:data fileName:name directory:dir completion:^(NSString * _Nullable uri) {
        OCSessionViewController *ss = ws;
        if (!ss) return;
        ss->_uploadingCount = MAX(0, ss->_uploadingCount - 1);
        if (uri.length > 0) {
            OCStagedAttachment *att = [[OCStagedAttachment alloc] init];
            att.name = name;
            att.uri = uri;
            [ss->_attachments addObject:att];
        } else {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Upload Failed"
                                                                        message:ss->_store.lastUploadError ?: [NSString stringWithFormat:@"Could not attach %@.", name ?: @"file"]
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            [ss presentViewController:ac animated:YES completion:nil];
        }
        [ss refreshAttachmentChips];
    }];
}

- (void)openPhotoPicker {
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.selectionLimit = 4;
    cfg.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *vc = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    vc.delegate = self;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    for (PHPickerResult *r in results) {
        if ([r.itemProvider canLoadObjectOfClass:UIImage.class]) {
            __weak typeof(self) ws = self;
            [r.itemProvider loadObjectOfClass:UIImage.class completionHandler:^(__kindof id<NSItemProviderReading> obj, NSError *err) {
                (void)err;
                UIImage *img = (UIImage *)obj;
                if (!img) return;
                NSData *jpeg = UIImageJPEGRepresentation(img, 0.85);
                NSString *nm = [NSString stringWithFormat:@"photo-%u.jpg", arc4random_uniform(9999)];
                dispatch_async(dispatch_get_main_queue(), ^{ [ws stageUploadData:jpeg fileName:nm]; });
            }];
        }
    }
}

- (void)openCameraPicker {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) return;
    UIImagePickerController *vc = [[UIImagePickerController alloc] init];
    vc.sourceType = UIImagePickerControllerSourceTypeCamera;
    vc.delegate = self;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    if (img) {
        NSData *jpeg = UIImageJPEGRepresentation(img, 0.85);
        [self stageUploadData:jpeg fileName:@"camera.jpg"];
    }
}

- (void)openFilePicker {
    UIDocumentPickerViewController *vc = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    vc.delegate = self;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    for (NSURL *u in urls) {
        NSData *d = [NSData dataWithContentsOfURL:u];
        if (d) [self stageUploadData:d fileName:(u.lastPathComponent ?: @"file")];
    }
}

@end
