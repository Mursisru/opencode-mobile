#import "OCSessionCells.h"
#import "OCMarkdown.h"
#import "OCStore.h"
#import "OCTheme.h"
#import "OCTimelineViews.h"

@implementation OCUserCell {
    UIStackView *_outer;
    UIStackView *_attachStack;
    UIView *_bubble;
    UITextView *_tv;
    NSString *_filesSig;
    uint64_t _loadGen;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _outer = [[UIStackView alloc] init];
    _outer.translatesAutoresizingMaskIntoConstraints = NO;
    _outer.axis = UILayoutConstraintAxisVertical;
    _outer.alignment = UIStackViewAlignmentTrailing;
    _outer.spacing = 6.0;
    [self.contentView addSubview:_outer];

    _attachStack = [[UIStackView alloc] init];
    _attachStack.translatesAutoresizingMaskIntoConstraints = NO;
    _attachStack.axis = UILayoutConstraintAxisVertical;
    _attachStack.alignment = UIStackViewAlignmentTrailing;
    _attachStack.spacing = 6.0;
    _attachStack.hidden = YES;
    [_outer addArrangedSubview:_attachStack];

    _bubble = [[UIView alloc] init];
    _bubble.translatesAutoresizingMaskIntoConstraints = NO;
    _bubble.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _bubble.layer.cornerCurve = kCACornerCurveContinuous;
    [_outer addArrangedSubview:_bubble];

    _tv = OCMakeMarkdownTextView();
    [_bubble addSubview:_tv];
    [NSLayoutConstraint activateConstraints:@[
        [_outer.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [_outer.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
        [_outer.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16.0],
        [_outer.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.leadingAnchor constant:16.0],
        [_outer.widthAnchor constraintLessThanOrEqualToAnchor:self.contentView.widthAnchor multiplier:0.80],
        [_tv.topAnchor constraintEqualToAnchor:_bubble.topAnchor constant:9.0],
        [_tv.bottomAnchor constraintEqualToAnchor:_bubble.bottomAnchor constant:-9.0],
        [_tv.leadingAnchor constraintEqualToAnchor:_bubble.leadingAnchor constant:14.0],
        [_tv.trailingAnchor constraintEqualToAnchor:_bubble.trailingAnchor constant:-14.0],
    ]];
    return self;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    _loadGen++;
}
- (void)configure:(OCTranscriptItem *)item store:(nullable OCStore *)store joinedTop:(BOOL)jt joinedBottom:(BOOL)jb {
    NSMutableString *sig = [NSMutableString stringWithFormat:@"%@|%lu|", item.itemId, (unsigned long)item.files.count];
    for (OCMessageAttachment *f in item.files) {
        [sig appendFormat:@"%@:%@:%d:%lu|", f.uri, f.name, f.isImage, (unsigned long)f.dataBase64.length];
    }
    if (![_filesSig isEqualToString:sig]) {
        _filesSig = [sig copy];
        uint64_t gen = ++_loadGen;
        for (UIView *v in [_attachStack.arrangedSubviews copy]) {
            [_attachStack removeArrangedSubview:v];
            [v removeFromSuperview];
        }
        BOOL hasFiles = item.files.count > 0;
        _attachStack.hidden = !hasFiles;
        for (OCMessageAttachment *att in item.files) {
            if (att.isImage) {
                UIImageView *iv = [[UIImageView alloc] init];
                iv.translatesAutoresizingMaskIntoConstraints = NO;
                iv.contentMode = UIViewContentModeScaleAspectFill;
                iv.clipsToBounds = YES;
                iv.layer.cornerRadius = 16.0;
                iv.layer.cornerCurve = kCACornerCurveContinuous;
                iv.layer.borderWidth = 0.5;
                iv.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.45].CGColor;
                iv.backgroundColor = UIColor.secondarySystemBackgroundColor;
                iv.tintColor = UIColor.tertiaryLabelColor;
                iv.accessibilityLabel = att.name.length > 0 ? att.name : @"Attached image";
                NSLayoutConstraint *wc = [iv.widthAnchor constraintEqualToConstant:196.0];
                NSLayoutConstraint *hc = [iv.heightAnchor constraintEqualToConstant:196.0];
                wc.priority = UILayoutPriorityDefaultHigh;
                hc.priority = UILayoutPriorityDefaultHigh;
                [NSLayoutConstraint activateConstraints:@[
                    wc, hc,
                    [iv.widthAnchor constraintLessThanOrEqualToConstant:240.0],
                    [iv.heightAnchor constraintLessThanOrEqualToConstant:240.0],
                    [iv.heightAnchor constraintGreaterThanOrEqualToConstant:64.0],
                ]];
                void (^applyImg)(UIImage *) = ^(UIImage *img) {
                    iv.contentMode = UIViewContentModeScaleAspectFill;
                    iv.image = img;
                    if (img.size.width > 0 && img.size.height > 0) {
                        CGFloat ratio = img.size.height / img.size.width;
                        CGFloat targetW = ratio > 1.25 ? 168.0 : 216.0;
                        wc.constant = targetW;
                        hc.constant = MIN(240.0, MAX(72.0, ceil(targetW * ratio)));
                    }
                };
                UIImage *cached = [store cachedImageForAttachment:att];
                if (cached) {
                    applyImg(cached);
                } else {
                    iv.contentMode = UIViewContentModeCenter;
                    iv.image = [UIImage systemImageNamed:@"photo" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightRegular]];
                    __weak typeof(self) ws = self;
                    [store loadImageForAttachment:att completion:^(UIImage * _Nullable img) {
                        OCUserCell *ss = ws;
                        if (!ss || ss->_loadGen != gen || !img) return;
                        applyImg(img);
                    }];
                }
                [_attachStack addArrangedSubview:iv];
            } else {
                UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
                chip.userInteractionEnabled = NO;
                UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
                cfg.title = att.name.length > 0 ? att.name : @"Attachment";
                cfg.image = [UIImage systemImageNamed:@"doc" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium]];
                cfg.imagePadding = 6.0;
                cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
                cfg.baseBackgroundColor = OCTheme.current.userBubble;
                cfg.baseForegroundColor = UIColor.labelColor;
                cfg.contentInsets = NSDirectionalEdgeInsetsMake(7, 12, 7, 12);
                cfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
                    NSMutableDictionary *d = [a mutableCopy];
                    d[NSFontAttributeName] = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
                    return d;
                };
                chip.configuration = cfg;
                [_attachStack addArrangedSubview:chip];
            }
        }
    }

    BOOL hasText = [item.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
    _bubble.hidden = !hasText;
    if (hasText) {
        _bubble.layer.cornerRadius = (jt || jb) ? 12.0 : 18.0;
        _bubble.backgroundColor = OCTheme.current.userBubble;
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 2.5;
        _tv.attributedText = [[NSAttributedString alloc] initWithString:item.text attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:16.0 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: UIColor.labelColor,
            NSParagraphStyleAttributeName: ps,
        }];
    }
}
@end

@implementation OCTimelineCell {
    UIStackView *_stack;
    NSString *_sig;
    NSString *_copyText;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _stack = [[UIStackView alloc] init];
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 12.0;
    [self.contentView addSubview:_stack];
    [NSLayoutConstraint activateConstraints:@[
        [_stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [_stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
        [_stack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [_stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
    ]];
    return self;
}

- (void)copyReply {
    if (_copyText.length == 0) return;
    UIPasteboard.generalPasteboard.string = _copyText;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
}

- (void)configure:(OCTranscriptItem *)item
      detailLevel:(NSString *)detailLevel
    groupExpanded:(BOOL)groupExpanded
  expandedToolIds:(NSSet<NSString *> *)expandedToolIds
       showFooter:(BOOL)showFooter {
    NSString *sig = [NSString stringWithFormat:@"%@|%lu|%lu|%@|%d|%lu|%d|%@",
        item.kind, (unsigned long)item.text.hash, (unsigned long)item.tools.count,
        detailLevel, groupExpanded, (unsigned long)expandedToolIds.count, showFooter, item.errorMessage];
    if ([_sig isEqualToString:sig] && !item.streaming) return;
    _sig = sig;
    _copyText = [item.text copy];

    for (UIView *v in [_stack.arrangedSubviews copy]) {
        [_stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    if ([item.kind isEqualToString:@"working"]) {
        OCWorkingTailView *wt = [[OCWorkingTailView alloc] init];
        [wt startAnimating];
        [_stack addArrangedSubview:wt];
        [self applyHorizontalMargins];
        return;
    }

    if ([item.kind isEqualToString:@"needs_input"]) {
        UIStackView *ni = [[UIStackView alloc] init];
        ni.axis = UILayoutConstraintAxisHorizontal;
        ni.alignment = UIStackViewAlignmentCenter;
        ni.spacing = 8.0;
        UIView *dot = [[UIView alloc] init];
        dot.translatesAutoresizingMaskIntoConstraints = NO;
        [dot.widthAnchor constraintEqualToConstant:11.0].active = YES;
        [dot.heightAnchor constraintEqualToConstant:11.0].active = YES;
        UIColor *amber = [UIColor colorWithRed:0.96 green:0.66 blue:0.20 alpha:1.0];
        for (int r = 0; r < 3; r++) {
            for (int c = 0; c < 3; c++) {
                UIView *px = [[UIView alloc] initWithFrame:CGRectMake(c * 4.0, r * 4.0, 2.5, 2.5)];
                px.backgroundColor = amber;
                px.layer.cornerRadius = 1.25;
                CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
                pulse.fromValue = @0.22; pulse.toValue = @0.98;
                pulse.duration = 0.72; pulse.autoreverses = YES; pulse.repeatCount = HUGE_VALF;
                pulse.beginTime = CACurrentMediaTime() + ((r * 3 + c) % 5) * 0.14;
                [px.layer addAnimation:pulse forKey:@"p"];
                [dot addSubview:px];
            }
        }
        UILabel *lbl = [[UILabel alloc] init];
        lbl.text = @"Needs your input";
        lbl.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
        lbl.textColor = UIColor.secondaryLabelColor;
        [ni addArrangedSubview:dot]; [ni addArrangedSubview:lbl]; [ni addArrangedSubview:[UIView new]];
        [_stack addArrangedSubview:ni];
        [self applyHorizontalMargins];
        return;
    }

    if ([item.kind isEqualToString:@"compaction"]) {
        [_stack addArrangedSubview:OCMakeCompactionDivider(item.text.length > 0 ? item.text : @"Context compacted")];
        [self applyHorizontalMargins];
        return;
    }

    if ([item.kind isEqualToString:@"shell"]) {
        UIView *hdr = [[UIView alloc] init];
        UILabel *l = [[UILabel alloc] init];
        l.translatesAutoresizingMaskIntoConstraints = NO;
        l.text = [NSString stringWithFormat:@"Shell  %@", item.shellCommand ?: @""];
        l.font = [UIFont monospacedSystemFontOfSize:13.0 weight:UIFontWeightRegular];
        l.textColor = UIColor.secondaryLabelColor;
        [hdr addSubview:l];
        [NSLayoutConstraint activateConstraints:@[
            [l.topAnchor constraintEqualToAnchor:hdr.topAnchor],
            [l.bottomAnchor constraintEqualToAnchor:hdr.bottomAnchor],
            [l.leadingAnchor constraintEqualToAnchor:hdr.leadingAnchor],
            [l.trailingAnchor constraintEqualToAnchor:hdr.trailingAnchor],
        ]];
        [_stack addArrangedSubview:hdr];
        if (item.text.length > 0) {
            [_stack addArrangedSubview:[[OCCodeBlockView alloc] initWithLanguage:@"text" code:item.text]];
        }
        return;
    }

    if ([item.kind isEqualToString:@"error"]) {
        UIStackView *h = [[UIStackView alloc] init];
        h.axis = UILayoutConstraintAxisHorizontal;
        h.spacing = 8.0;
        h.alignment = UIStackViewAlignmentFirstBaseline;
        BOOL stopped = [item.errorMessage isEqualToString:@"Stopped"] || [item.errorMessage localizedCaseInsensitiveContainsString:@"interrupted"];
        UIImageView *ic = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(stopped ? @"hand.raised.fill" : @"exclamationmark.triangle.fill")
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium]]];
        ic.tintColor = stopped ? UIColor.secondaryLabelColor : UIColor.systemRedColor;
        UILabel *lbl = [[UILabel alloc] init];
        lbl.text = item.errorMessage.length > 0 ? item.errorMessage : @"Run failed";
        lbl.font = [UIFont systemFontOfSize:15.0];
        lbl.textColor = stopped ? UIColor.secondaryLabelColor : UIColor.systemRedColor;
        lbl.numberOfLines = 0;
        [h addArrangedSubview:ic];
        [h addArrangedSubview:lbl];
        [_stack addArrangedSubview:h];
        [self applyHorizontalMargins];
        return;
    }

    // Assistant: desktop folded activity group (unless detailLevel == "messages" and no failed tools)
    BOOL hasFailed = NO;
    for (OCToolPart *t in item.tools) { if ([t.status isEqualToString:@"error"]) { hasFailed = YES; break; } }
    BOOL showTools = item.tools.count > 0 && (![detailLevel isEqualToString:@"messages"] || hasFailed);
    if (showTools) {
        BOOL autoOpen = [detailLevel isEqualToString:@"detailed"] || [detailLevel isEqualToString:@"everything"];
        BOOL isOpen = groupExpanded || autoOpen;
        NSSet<NSString *> *toolOpen = [detailLevel isEqualToString:@"everything"]
            ? [NSSet setWithArray:[item.tools valueForKey:@"toolId"]]
            : expandedToolIds;
        __weak typeof(self) ws = self;
        UIView *grp = OCMakeActivityGroupView(item.tools, isOpen, toolOpen, ^{
            OCTimelineCell *ss = ws;
            if (ss && ss.onToggleGroup) ss.onToggleGroup();
        }, ^(NSString *tid) {
            OCTimelineCell *ss = ws;
            if (ss && ss.onToggleTool) ss.onToggleTool(tid);
        });
        [_stack addArrangedSubview:grp];
    }

    // Assistant prose via recursive CommonMark renderer
    if (item.text.length > 0) {
        UIColor *bodyColor = OCTheme.current.bodyText;
        OCPopulateMarkdownStack(_stack, item.text, 16.5, bodyColor);
    }

    if (item.errorMessage.length > 0) {
        BOOL isInt = [item.errorMessage isEqualToString:@"Stopped"] || [item.errorMessage localizedCaseInsensitiveContainsString:@"interrupted"];
        UILabel *err = [[UILabel alloc] init];
        err.text = isInt ? @"Interrupted" : item.errorMessage;
        err.font = [UIFont systemFontOfSize:(isInt ? 13.0 : 14.5)];
        err.textColor = isInt ? UIColor.tertiaryLabelColor : UIColor.systemRedColor;
        err.numberOfLines = 0;
        [_stack addArrangedSubview:err];
    }

    // Quiet desktop reply footer (copy glyph + optional model meta)
    if (showFooter && item.text.length > 0 && !item.streaming) {
        UIStackView *f = [[UIStackView alloc] init];
        f.axis = UILayoutConstraintAxisHorizontal;
        f.alignment = UIStackViewAlignmentCenter;
        f.spacing = 10.0;
        UIButton *cp = [UIButton buttonWithType:UIButtonTypeSystem];
        [cp setImage:[UIImage systemImageNamed:@"doc.on.doc" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
        cp.tintColor = UIColor.tertiaryLabelColor;
        [cp addTarget:self action:@selector(copyReply) forControlEvents:UIControlEventTouchUpInside];
        [f addArrangedSubview:cp];
        if (item.modelId.length > 0) {
            UILabel *ml = [[UILabel alloc] init];
            ml.text = item.modelVariant.length > 0
                ? [NSString stringWithFormat:@"%@ · %@", item.modelId, item.modelVariant]
                : item.modelId;
            ml.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
            ml.textColor = UIColor.tertiaryLabelColor;
            [f addArrangedSubview:ml];
        }
        [f addArrangedSubview:[UIView new]];
        [_stack addArrangedSubview:f];
    }
    [self applyHorizontalMargins];
}

- (void)applyHorizontalMargins {
    // Inset every non-band row by 16pt while letting full-bleed code/table bands (tag 9001) span edge-to-edge.
    NSArray<UIView *> *subs = [_stack.arrangedSubviews copy];
    for (UIView *sub in subs) {
        if (sub.tag == 9001 || sub.tag == 9002) continue;
        NSUInteger idx = [_stack.arrangedSubviews indexOfObject:sub];
        [_stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
        UIView *wrap = [[UIView alloc] init];
        wrap.translatesAutoresizingMaskIntoConstraints = NO;
        wrap.tag = 9002;
        sub.translatesAutoresizingMaskIntoConstraints = NO;
        [wrap addSubview:sub];
        [NSLayoutConstraint activateConstraints:@[
            [sub.topAnchor constraintEqualToAnchor:wrap.topAnchor],
            [sub.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor],
            [sub.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:16.0],
            [sub.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-16.0],
        ]];
        [_stack insertArrangedSubview:wrap atIndex:idx];
    }
}
@end

@implementation OCStagedAttachment @end
