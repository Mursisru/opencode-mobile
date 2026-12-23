#import "OCTimelineViews.h"
#import "OCGlass.h"
#import "OCStore.h"
#import "BloodApp.h"

static BOOL OCIsEditTool(NSString *n) {
    return [n isEqualToString:@"edit"] || [n isEqualToString:@"write"] || [n isEqualToString:@"patch"] || [n isEqualToString:@"apply_patch"] || [n isEqualToString:@"multiedit"];
}
static BOOL OCIsShellTool(NSString *n) {
    return [n isEqualToString:@"bash"] || [n isEqualToString:@"shell"];
}
static BOOL OCIsReadTool(NSString *n) {
    return [n isEqualToString:@"read"] || [n isEqualToString:@"read_file"];
}
static BOOL OCIsSearchTool(NSString *n) {
    return [n isEqualToString:@"grep"] || [n isEqualToString:@"glob"] || [n isEqualToString:@"search"] || [n isEqualToString:@"websearch"] || [n isEqualToString:@"list"];
}
static BOOL OCIsExecuteTool(NSString *n) {
    return [n isEqualToString:@"execute"];
}

static NSString *OCDisplayFile(OCToolPart *t) {
    NSString *p = t.filePath.length > 0 ? t.filePath : t.detail;
    return p.lastPathComponent.length > 0 ? p.lastPathComponent : p;
}

static NSString *OCDisplayDir(OCToolPart *t) {
    NSString *p = t.filePath;
    if (p.length == 0) return @"";
    NSString *dir = p.stringByDeletingLastPathComponent;
    if (dir.length == 0 || [dir isEqualToString:@"/"]) return @"";
    NSArray<NSString *> *parts = [dir pathComponents];
    if (parts.count > 2) {
        return [NSString stringWithFormat:@"…/%@/%@/", parts[parts.count - 2], parts[parts.count - 1]];
    }
    return [dir hasSuffix:@"/"] ? dir : [dir stringByAppendingString:@"/"];
}

static NSArray<NSDictionary *> *OCActivitySpans(NSArray<OCToolPart *> *tools) {
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:tools.count];
    for (OCToolPart *tool in tools) {
        [items addObject:@{
            @"name": tool.name, @"status": tool.status,
            @"file_path": tool.filePath, @"detail": tool.detail,
        }];
    }
    NSData *input = [NSJSONSerialization dataWithJSONObject:items options:0 error:NULL];
    if (!input.length) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:512];
    uint64_t size = blood_app_format_activity_summary(input.bytes, input.length, out.mutableBytes, out.length);
    if (size > out.length) {
        out.length = size;
        size = blood_app_format_activity_summary(input.bytes, input.length, out.mutableBytes, out.length);
    }
    if (!size || size > out.length) return nil;
    out.length = size;
    return [NSJSONSerialization JSONObjectWithData:out options:0 error:NULL];
}

NSAttributedString *OCFormatActivitySummary(NSArray<OCToolPart *> *tools) {
    UIFont *font = [UIFont monospacedDigitSystemFontOfSize:13.5 weight:UIFontWeightRegular];
    UIFont *med = [UIFont monospacedDigitSystemFontOfSize:13.5 weight:UIFontWeightMedium];
    NSDictionary *muted = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.secondaryLabelColor };
    NSDictionary *base = @{ NSFontAttributeName: med, NSForegroundColorAttributeName: UIColor.labelColor };
    NSDictionary *danger = @{ NSFontAttributeName: med, NSForegroundColorAttributeName: UIColor.systemRedColor };

    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    for (NSDictionary *span in OCActivitySpans(tools)) {
        NSString *tone = span[@"tone"];
        NSDictionary *attrs = [tone isEqualToString:@"base"] ? base :
            [tone isEqualToString:@"danger"] ? danger : muted;
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:span[@"text"] attributes:attrs]];
    }
    if (!out.length) return [[NSAttributedString alloc] initWithString:@"Activity" attributes:muted];
    return out;
}

@interface OCBlockTap : UITapGestureRecognizer
@property(nonatomic, copy) void (^handler)(void);
@end
@implementation OCBlockTap
- (instancetype)initWithHandler:(void (^)(void))handler {
    if (!(self = [super initWithTarget:self action:@selector(fire)])) return nil;
    _handler = [handler copy];
    return self;
}
- (void)fire { if (_handler) _handler(); }
@end

static UIView *OCMakeConsoleCard(NSString * _Nullable command, NSString * _Nullable output, BOOL isError) {
    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.systemBackgroundColor;
    card.layer.cornerRadius = 6.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.55].CGColor;
    card.clipsToBounds = YES;

    UIStackView *v = [[UIStackView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.axis = UILayoutConstraintAxisVertical;
    [card addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:card.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
    ]];

    if (command.length > 0) {
        UIView *top = [[UIView alloc] init];
        UILabel *lbl = [[UILabel alloc] init];
        lbl.translatesAutoresizingMaskIntoConstraints = NO;
        lbl.text = command;
        lbl.font = [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightRegular];
        lbl.textColor = UIColor.labelColor;
        lbl.numberOfLines = 0;
        [top addSubview:lbl];
        [NSLayoutConstraint activateConstraints:@[
            [lbl.topAnchor constraintEqualToAnchor:top.topAnchor constant:8],
            [lbl.bottomAnchor constraintEqualToAnchor:top.bottomAnchor constant:-8],
            [lbl.leadingAnchor constraintEqualToAnchor:top.leadingAnchor constant:10],
            [lbl.trailingAnchor constraintEqualToAnchor:top.trailingAnchor constant:-10],
        ]];
        [v addArrangedSubview:top];
    }

    if (output.length > 0) {
        if (command.length > 0) {
            UIView *hr = [[UIView alloc] init];
            hr.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.45];
            [hr.heightAnchor constraintEqualToConstant:0.5].active = YES;
            [v addArrangedSubview:hr];
        }
        NSString *clipped = output.length > 4000 ? [[output substringToIndex:4000] stringByAppendingString:@"\n… (truncated)"] : output;
        UIScrollView *sc = [[UIScrollView alloc] init];
        sc.backgroundColor = isError ? [UIColor.systemRedColor colorWithAlphaComponent:0.08] : UIColor.secondarySystemBackgroundColor;
        UILabel *lbl = [[UILabel alloc] init];
        lbl.translatesAutoresizingMaskIntoConstraints = NO;
        lbl.text = clipped;
        lbl.font = [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular];
        lbl.textColor = isError ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
        lbl.numberOfLines = 0;
        [sc addSubview:lbl];
        [NSLayoutConstraint activateConstraints:@[
            [lbl.topAnchor constraintEqualToAnchor:sc.contentLayoutGuide.topAnchor constant:8],
            [lbl.bottomAnchor constraintEqualToAnchor:sc.contentLayoutGuide.bottomAnchor constant:-8],
            [lbl.leadingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.leadingAnchor constant:10],
            [lbl.trailingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.trailingAnchor constant:-10],
            [lbl.widthAnchor constraintEqualToAnchor:sc.frameLayoutGuide.widthAnchor constant:-20],
            [sc.heightAnchor constraintLessThanOrEqualToConstant:220.0],
        ]];
        // Set intrinsic preferred height up to 220
        CGRect m = [clipped boundingRectWithSize:CGSizeMake(280, 2000) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{ NSFontAttributeName: lbl.font } context:nil];
        [sc.heightAnchor constraintEqualToConstant:MIN(220.0, MAX(34.0, ceil(m.size.height) + 18.0))].active = YES;
        [v addArrangedSubview:sc];
    }
    return card;
}

static UIView *OCMakeFileEditCard(OCToolPart *t, BOOL expanded, void (^onTap)(void)) {
    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.systemBackgroundColor;
    card.layer.cornerRadius = 8.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.55].CGColor;
    card.clipsToBounds = YES;

    UIStackView *v = [[UIStackView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.axis = UILayoutConstraintAxisVertical;
    [card addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:card.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
    ]];

    UIView *hdr = [[UIView alloc] init];
    hdr.userInteractionEnabled = YES;
    [hdr addGestureRecognizer:[[OCBlockTap alloc] initWithHandler:onTap]];

    UIImageView *ic = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"doc.text"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightRegular]]];
    ic.translatesAutoresizingMaskIntoConstraints = NO;
    ic.tintColor = UIColor.secondaryLabelColor;

    NSMutableAttributedString *pathAttr = [[NSMutableAttributedString alloc] init];
    NSString *dir = OCDisplayDir(t);
    if (dir.length > 0) {
        [pathAttr appendAttributedString:[[NSAttributedString alloc] initWithString:dir attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: UIColor.secondaryLabelColor,
        }]];
    }
    [pathAttr appendAttributedString:[[NSAttributedString alloc] initWithString:OCDisplayFile(t) attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: UIColor.labelColor,
    }]];
    UILabel *pathLbl = [[UILabel alloc] init];
    pathLbl.translatesAutoresizingMaskIntoConstraints = NO;
    pathLbl.attributedText = pathAttr;
    pathLbl.lineBreakMode = NSLineBreakByTruncatingHead;

    UILabel *statLbl = [[UILabel alloc] init];
    statLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [statLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [statLbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIColor *addCol = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.42 green:0.84 blue:0.53 alpha:1]
            : [UIColor colorWithRed:0.00 green:0.42 blue:0.18 alpha:1];
    }];
    UIColor *delCol = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.99 green:0.50 blue:0.48 alpha:1]
            : [UIColor colorWithRed:0.67 green:0.11 blue:0.16 alpha:1];
    }];
    if (t.isCreated && t.additions == 0 && t.deletions == 0) {
        statLbl.text = @"Created";
        statLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        statLbl.textColor = addCol;
    } else if (t.additions > 0 || t.deletions > 0) {
        NSMutableAttributedString *sa = [[NSMutableAttributedString alloc] init];
        UIFont *mf = [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightMedium];
        if (t.additions > 0) [sa appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"+%llu ", t.additions] attributes:@{ NSFontAttributeName: mf, NSForegroundColorAttributeName: addCol }]];
        if (t.deletions > 0) [sa appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"-%llu", t.deletions] attributes:@{ NSFontAttributeName: mf, NSForegroundColorAttributeName: delCol }]];
        statLbl.attributedText = sa;
    }

    [hdr addSubview:ic]; [hdr addSubview:pathLbl]; [hdr addSubview:statLbl];
    [NSLayoutConstraint activateConstraints:@[
        [hdr.heightAnchor constraintEqualToConstant:34.0],
        [ic.leadingAnchor constraintEqualToAnchor:hdr.leadingAnchor constant:10],
        [ic.centerYAnchor constraintEqualToAnchor:hdr.centerYAnchor],
        [ic.widthAnchor constraintEqualToConstant:16],
        [pathLbl.leadingAnchor constraintEqualToAnchor:ic.trailingAnchor constant:6],
        [pathLbl.centerYAnchor constraintEqualToAnchor:hdr.centerYAnchor],
        [pathLbl.trailingAnchor constraintLessThanOrEqualToAnchor:statLbl.leadingAnchor constant:-8],
        [statLbl.trailingAnchor constraintEqualToAnchor:hdr.trailingAnchor constant:-10],
        [statLbl.centerYAnchor constraintEqualToAnchor:hdr.centerYAnchor],
    ]];
    [v addArrangedSubview:hdr];

    if (expanded) {
        if (t.diff.length > 0) {
            NSString *clipped = t.diff.length > 6000 ? [[t.diff substringToIndex:6000] stringByAppendingString:@"\n… (truncated)"] : t.diff;
            NSArray<NSString *> *dlines = [clipped componentsSeparatedByString:@"\n"];
            NSMutableAttributedString *da = [[NSMutableAttributedString alloc] init];
            UIFont *mf = [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular];
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.lineSpacing = 3.0;
            UIColor *addBg = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
                return tc.userInterfaceStyle == UIUserInterfaceStyleDark
                    ? [UIColor colorWithRed:0.08 green:0.20 blue:0.11 alpha:1]
                    : [UIColor colorWithRed:0.82 green:0.93 blue:0.84 alpha:1];
            }];
            UIColor *delBg = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
                return tc.userInterfaceStyle == UIUserInterfaceStyleDark
                    ? [UIColor colorWithRed:0.24 green:0.10 blue:0.10 alpha:1]
                    : [UIColor colorWithRed:0.99 green:0.85 blue:0.84 alpha:1];
            }];
            for (NSUInteger li = 0; li < dlines.count; li++) {
                NSString *dl = dlines[li];
                NSString *withNL = (li + 1 < dlines.count) ? [dl stringByAppendingString:@"\n"] : dl;
                NSMutableDictionary *a = [@{ NSFontAttributeName: mf, NSForegroundColorAttributeName: UIColor.secondaryLabelColor, NSParagraphStyleAttributeName: ps } mutableCopy];
                if ([dl hasPrefix:@"+"] && ![dl hasPrefix:@"+++"]) {
                    a[NSForegroundColorAttributeName] = addCol;
                    a[NSBackgroundColorAttributeName] = addBg;
                } else if ([dl hasPrefix:@"-"] && ![dl hasPrefix:@"---"]) {
                    a[NSForegroundColorAttributeName] = delCol;
                    a[NSBackgroundColorAttributeName] = delBg;
                } else if ([dl hasPrefix:@"@@"]) {
                    a[NSForegroundColorAttributeName] = UIColor.tertiaryLabelColor;
                }
                [da appendAttributedString:[[NSAttributedString alloc] initWithString:withNL attributes:a]];
            }
            UIScrollView *sc = [[UIScrollView alloc] init];
            sc.backgroundColor = UIColor.secondarySystemBackgroundColor;
            UILabel *lbl = [[UILabel alloc] init];
            lbl.translatesAutoresizingMaskIntoConstraints = NO;
            lbl.numberOfLines = 0;
            lbl.attributedText = da;
            [sc addSubview:lbl];
            CGRect m = [da boundingRectWithSize:CGSizeMake(10000, 10000) options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading) context:nil];
            CGFloat ch = MIN(240.0, MAX(36.0, ceil(m.size.height) + 18.0));
            CGFloat cw = ceil(m.size.width) + 20.0;
            [NSLayoutConstraint activateConstraints:@[
                [sc.heightAnchor constraintEqualToConstant:ch],
                [lbl.topAnchor constraintEqualToAnchor:sc.contentLayoutGuide.topAnchor constant:8],
                [lbl.bottomAnchor constraintEqualToAnchor:sc.contentLayoutGuide.bottomAnchor constant:-8],
                [lbl.leadingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.leadingAnchor constant:10],
                [lbl.trailingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.trailingAnchor constant:-10],
                [lbl.widthAnchor constraintEqualToConstant:cw],
            ]];
            [v addArrangedSubview:sc];
        } else {
            NSString *body = t.error.length > 0 ? t.error : t.output;
            if (body.length > 0) [v addArrangedSubview:OCMakeConsoleCard(nil, body, t.error.length > 0)];
        }
    }
    return card;
}

static UIView *OCMakeSimpleStepRow(NSString *verb, NSString *subject, BOOL monoSubj, NSString * _Nullable tagText, BOOL tagDanger, void (^ _Nullable onTap)(void)) {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    if (onTap) {
        row.userInteractionEnabled = YES;
        [row addGestureRecognizer:[[OCBlockTap alloc] initWithHandler:onTap]];
    }
    UIStackView *h = [[UIStackView alloc] init];
    h.translatesAutoresizingMaskIntoConstraints = NO;
    h.axis = UILayoutConstraintAxisHorizontal;
    h.alignment = UIStackViewAlignmentFirstBaseline;
    h.spacing = 6.0;

    UILabel *vLbl = [[UILabel alloc] init];
    vLbl.text = verb;
    vLbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
    vLbl.textColor = UIColor.secondaryLabelColor;
    [vLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [vLbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UILabel *sLbl = [[UILabel alloc] init];
    sLbl.text = subject;
    sLbl.font = monoSubj ? [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightRegular] : [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    sLbl.textColor = UIColor.labelColor;
    sLbl.lineBreakMode = NSLineBreakByTruncatingTail;

    [h addArrangedSubview:vLbl];
    [h addArrangedSubview:sLbl];
    if (tagText.length > 0) {
        UILabel *tg = [[UILabel alloc] init];
        tg.text = tagText;
        tg.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
        tg.textColor = tagDanger ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
        [tg setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [tg setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [h addArrangedSubview:tg];
    }
    [row addSubview:h];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:26.0],
        [h.topAnchor constraintEqualToAnchor:row.topAnchor constant:4],
        [h.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-4],
        [h.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [h.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
    ]];
    return row;
}

UIView *OCMakeActivityGroupView(NSArray<OCToolPart *> *tools,
                                BOOL expanded,
                                NSSet<NSString *> *expandedToolIds,
                                void (^onToggleGroup)(void),
                                void (^onToggleTool)(NSString *toolId)) {
    UIStackView *outer = [[UIStackView alloc] init];
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    outer.axis = UILayoutConstraintAxisVertical;
    outer.spacing = 6.0;

    // 28pt trigger row matching desktop "Ran 1 command ▸"
    UIView *trig = [[UIView alloc] init];
    trig.userInteractionEnabled = YES;
    [trig addGestureRecognizer:[[OCBlockTap alloc] initWithHandler:onToggleGroup]];
    UILabel *sumLbl = [[UILabel alloc] init];
    sumLbl.translatesAutoresizingMaskIntoConstraints = NO;
    sumLbl.attributedText = OCFormatActivitySummary(tools);
    sumLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    trig.isAccessibilityElement = YES;
    trig.accessibilityTraits = UIAccessibilityTraitButton;
    trig.accessibilityIdentifier = @"tool-group-header";
    trig.accessibilityLabel = sumLbl.attributedText.string;
    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold];
    UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(expanded ? @"chevron.down" : @"chevron.right") withConfiguration:icCfg]];
    chev.translatesAutoresizingMaskIntoConstraints = NO;
    chev.tintColor = UIColor.tertiaryLabelColor;
    [trig addSubview:sumLbl]; [trig addSubview:chev];
    [NSLayoutConstraint activateConstraints:@[
        [trig.heightAnchor constraintEqualToConstant:28.0],
        [sumLbl.leadingAnchor constraintEqualToAnchor:trig.leadingAnchor],
        [sumLbl.centerYAnchor constraintEqualToAnchor:trig.centerYAnchor],
        [chev.leadingAnchor constraintEqualToAnchor:sumLbl.trailingAnchor constant:5],
        [chev.centerYAnchor constraintEqualToAnchor:trig.centerYAnchor],
        [chev.trailingAnchor constraintLessThanOrEqualToAnchor:trig.trailingAnchor],
    ]];
    [outer addArrangedSubview:trig];

    if (!expanded) return outer;

    // Expanded body with 1pt vertical rail (tap rail to collapse)
    UIView *body = [[UIView alloc] init];
    UIView *railHit = [[UIView alloc] init];
    railHit.translatesAutoresizingMaskIntoConstraints = NO;
    [railHit addGestureRecognizer:[[OCBlockTap alloc] initWithHandler:onToggleGroup]];
    UIView *rail = [[UIView alloc] init];
    rail.translatesAutoresizingMaskIntoConstraints = NO;
    rail.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.55];
    [railHit addSubview:rail];

    UIStackView *steps = [[UIStackView alloc] init];
    steps.translatesAutoresizingMaskIntoConstraints = NO;
    steps.axis = UILayoutConstraintAxisVertical;
    steps.spacing = 6.0;

    // Walk tools, merging consecutive plain reads into one compact row
    NSUInteger i = 0;
    while (i < tools.count) {
        OCToolPart *t = tools[i];
        if (OCIsReadTool(t.name) && ![t.status isEqualToString:@"error"]) {
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            while (i < tools.count && OCIsReadTool(tools[i].name) && ![tools[i].status isEqualToString:@"error"]) {
                [names addObject:OCDisplayFile(tools[i])];
                i++;
            }
            NSString *subj = names.count <= 3 ? [names componentsJoinedByString:@", "]
                : [NSString stringWithFormat:@"%@, +%lu more", [[names subarrayWithRange:NSMakeRange(0, 3)] componentsJoinedByString:@", "], (unsigned long)(names.count - 3)];
            [steps addArrangedSubview:OCMakeSimpleStepRow(@"Read", subj, NO, nil, NO, nil)];
            continue;
        }
        BOOL isOpen = [expandedToolIds containsObject:t.toolId];
        BOOL isErr = [t.status isEqualToString:@"error"];
        NSString *tid = [t.toolId copy];
        void (^tap)(void) = ^{ if (onToggleTool) onToggleTool(tid); };

        if (OCIsEditTool(t.name)) {
            [steps addArrangedSubview:OCMakeFileEditCard(t, isOpen, tap)];
        } else if (OCIsShellTool(t.name)) {
            NSString *tag = nil;
            BOOL tagDanger = NO;
            if (isErr || (t.hasExit && t.exitCode != 0)) {
                tag = t.hasExit ? [NSString stringWithFormat:@"Exit %lld", t.exitCode] : @"Failed";
                tagDanger = YES;
            }
            [steps addArrangedSubview:OCMakeSimpleStepRow(@"Shell", t.detail.length > 0 ? t.detail : @"(command)", YES, tag, tagDanger, tap)];
            if (isOpen || isErr) {
                NSString *outText = t.error.length > 0 ? t.error : t.output;
                if (outText.length > 0 || t.detail.length > 0) {
                    [steps addArrangedSubview:OCMakeConsoleCard(t.detail, outText, isErr)];
                }
            }
        } else if (OCIsExecuteTool(t.name)) {
            [steps addArrangedSubview:OCMakeSimpleStepRow(@"Execute", t.detail.length > 0 ? t.detail : @"script", YES, isErr ? @"Failed" : nil, isErr, tap)];
            if (isOpen || isErr) {
                NSString *outText = t.error.length > 0 ? t.error : (t.output.length > 0 ? t.output : t.inputJSON);
                if (outText.length > 0) [steps addArrangedSubview:OCMakeConsoleCard(nil, outText, isErr)];
            }
        } else {
            NSString *verb = OCIsSearchTool(t.name) ? @"Search" : t.name.capitalizedString;
            [steps addArrangedSubview:OCMakeSimpleStepRow(verb, t.detail.length > 0 ? t.detail : t.status, NO, isErr ? @"Failed" : nil, isErr, tap)];
            if (isOpen || isErr) {
                NSString *outText = t.error.length > 0 ? t.error : (t.output.length > 0 ? t.output : t.inputJSON);
                if (outText.length > 0) [steps addArrangedSubview:OCMakeConsoleCard(nil, outText, isErr)];
            }
        }
        i++;
    }

    [body addSubview:railHit];
    [body addSubview:steps];
    [NSLayoutConstraint activateConstraints:@[
        [railHit.leadingAnchor constraintEqualToAnchor:body.leadingAnchor],
        [railHit.topAnchor constraintEqualToAnchor:body.topAnchor],
        [railHit.bottomAnchor constraintEqualToAnchor:body.bottomAnchor],
        [railHit.widthAnchor constraintEqualToConstant:14.0],
        [rail.leadingAnchor constraintEqualToAnchor:railHit.leadingAnchor constant:2.0],
        [rail.topAnchor constraintEqualToAnchor:railHit.topAnchor constant:2.0],
        [rail.bottomAnchor constraintEqualToAnchor:railHit.bottomAnchor constant:-2.0],
        [rail.widthAnchor constraintEqualToConstant:1.0],
        [steps.leadingAnchor constraintEqualToAnchor:body.leadingAnchor constant:14.0],
        [steps.trailingAnchor constraintEqualToAnchor:body.trailingAnchor],
        [steps.topAnchor constraintEqualToAnchor:body.topAnchor constant:2.0],
        [steps.bottomAnchor constraintEqualToAnchor:body.bottomAnchor constant:-2.0],
    ]];
    [outer addArrangedSubview:body];
    return outer;
}

UIView *OCMakeCompactionDivider(NSString *label) {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *l = [[UIView alloc] init], *r = [[UIView alloc] init];
    l.translatesAutoresizingMaskIntoConstraints = NO; r.translatesAutoresizingMaskIntoConstraints = NO;
    l.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.5];
    r.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.5];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = label;
    lbl.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    lbl.textColor = UIColor.tertiaryLabelColor;
    [v addSubview:l]; [v addSubview:lbl]; [v addSubview:r];
    [NSLayoutConstraint activateConstraints:@[
        [v.heightAnchor constraintEqualToConstant:28.0],
        [lbl.centerXAnchor constraintEqualToAnchor:v.centerXAnchor],
        [lbl.centerYAnchor constraintEqualToAnchor:v.centerYAnchor],
        [l.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
        [l.trailingAnchor constraintEqualToAnchor:lbl.leadingAnchor constant:-12],
        [l.centerYAnchor constraintEqualToAnchor:v.centerYAnchor],
        [l.heightAnchor constraintEqualToConstant:0.5],
        [r.leadingAnchor constraintEqualToAnchor:lbl.trailingAnchor constant:12],
        [r.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [r.centerYAnchor constraintEqualToAnchor:v.centerYAnchor],
        [r.heightAnchor constraintEqualToConstant:0.5],
    ]];
    return v;
}

@implementation OCWorkingTailView {
    UILabel *_lbl;
    BOOL _anim;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _lbl = [[UILabel alloc] init];
    _lbl.translatesAutoresizingMaskIntoConstraints = NO;
    _lbl.text = @"Working";
    _lbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    _lbl.textColor = UIColor.secondaryLabelColor;
    [self addSubview:_lbl];
    [_lbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_lbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintEqualToConstant:24.0],
        [_lbl.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_lbl.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-4.0],
        [_lbl.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    return self;
}
- (void)startAnimating {
    if (_anim) return;
    _anim = YES;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"opacity"];
    a.fromValue = @0.45; a.toValue = @1.0;
    a.duration = 0.85; a.autoreverses = YES; a.repeatCount = HUGE_VALF;
    [_lbl.layer addAnimation:a forKey:@"pulse"];
}
- (void)stopAnimating {
    _anim = NO;
    [_lbl.layer removeAnimationForKey:@"pulse"];
    _lbl.alpha = 1.0;
}
@end