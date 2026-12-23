#import "OCMarkdown.h"
#import "OCGlass.h"
#import "OCStore.h"

static BOOL OCIsWordChar(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}

static UIColor *OCInlineCodeBg(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor.whiteColor colorWithAlphaComponent:0.11]
            : [UIColor.blackColor colorWithAlphaComponent:0.06];
    }];
}

static UIColor *OCLinkColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.46 green:0.68 blue:1.0 alpha:1.0]
            : [UIColor colorWithRed:0.10 green:0.30 blue:0.80 alpha:1.0];
    }];
}

static UIFont *OCStyledFont(CGFloat size, UIFontWeight baseWeight, BOOL bold, BOOL italic, BOOL mono) {
    UIFontWeight w = bold ? (baseWeight >= UIFontWeightSemibold ? UIFontWeightBold : UIFontWeightSemibold) : baseWeight;
    if (mono) {
        UIFont *f = [UIFont monospacedSystemFontOfSize:MAX(12.5, size - 2.0) weight:w];
        return f;
    }
    UIFont *base = [UIFont systemFontOfSize:size weight:w];
    if (!italic) return base;
    UIFontDescriptorSymbolicTraits traits = UIFontDescriptorTraitItalic;
    if (bold) traits |= UIFontDescriptorTraitBold;
    UIFontDescriptor *desc = [base.fontDescriptor fontDescriptorWithSymbolicTraits:traits];
    return desc ? [UIFont fontWithDescriptor:desc size:size] : [UIFont italicSystemFontOfSize:size];
}

static void OCAppendInline(NSMutableAttributedString *out, NSString *s, NSUInteger start, NSUInteger end,
                           CGFloat size, UIFontWeight baseWeight, UIColor *baseColor,
                           NSParagraphStyle *ps, BOOL bold, BOOL italic, BOOL strike, NSString * _Nullable linkURL) {
    NSUInteger i = start;
    while (i < end) {
        unichar c = [s characterAtIndex:i];

        // 1. Backslash escape
        if (c == '\\' && i + 1 < end) {
            unichar nx = [s characterAtIndex:i + 1];
            if (nx < 128 && !OCIsWordChar(nx)) {
                NSMutableDictionary *a = [@{
                    NSFontAttributeName: OCStyledFont(size, baseWeight, bold, italic, NO),
                    NSForegroundColorAttributeName: linkURL ? OCLinkColor() : baseColor,
                    NSParagraphStyleAttributeName: ps,
                } mutableCopy];
                if (strike) a[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
                if (linkURL) a[NSLinkAttributeName] = linkURL;
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithCharacters:&nx length:1] attributes:a]];
                i += 2;
                continue;
            }
        }

        // 2. Backtick code span (single or multi-backtick, never recursed)
        if (c == '`') {
            NSUInteger ticks = 0;
            while (i + ticks < end && [s characterAtIndex:i + ticks] == '`') ticks++;
            NSString *delim = [@"" stringByPaddingToLength:ticks withString:@"`" startingAtIndex:0];
            NSUInteger search = i + ticks;
            NSRange found = NSMakeRange(NSNotFound, 0);
            while (search < end) {
                NSRange r = [s rangeOfString:delim options:0 range:NSMakeRange(search, end - search)];
                if (r.location == NSNotFound) break;
                BOOL prevTick = (r.location > i + ticks && [s characterAtIndex:r.location - 1] == '`');
                BOOL nextTick = (NSMaxRange(r) < end && [s characterAtIndex:NSMaxRange(r)] == '`');
                if (!prevTick && !nextTick) { found = r; break; }
                search = NSMaxRange(r);
            }
            if (found.location != NSNotFound) {
                NSString *inner = [s substringWithRange:NSMakeRange(i + ticks, found.location - (i + ticks))];
                if (inner.length >= 2 && [inner hasPrefix:@" "] && [inner hasSuffix:@" "]) {
                    inner = [inner substringWithRange:NSMakeRange(1, inner.length - 2)];
                }
                NSString *padded = inner;
                NSMutableDictionary *a = [@{
                    NSFontAttributeName: OCStyledFont(size, baseWeight, bold, italic, YES),
                    NSForegroundColorAttributeName: linkURL ? OCLinkColor() : UIColor.labelColor,
                    NSBackgroundColorAttributeName: OCInlineCodeBg(),
                    NSParagraphStyleAttributeName: ps,
                } mutableCopy];
                if (strike) a[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
                if (linkURL) a[NSLinkAttributeName] = linkURL;
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:padded attributes:a]];
                i = NSMaxRange(found);
                continue;
            }
        }

        // 3. Inline link [label](url) — recursively renders label (handles [`#7949`](url))
        if (c == '[' && !linkURL) {
            NSInteger depth = 1;
            NSUInteger j = i + 1;
            BOOL inCode = NO;
            while (j < end && depth > 0) {
                unichar cj = [s characterAtIndex:j];
                if (cj == '`') inCode = !inCode;
                else if (!inCode && cj == '[') depth++;
                else if (!inCode && cj == ']') depth--;
                if (depth > 0) j++;
            }
            if (depth == 0 && j + 1 < end && [s characterAtIndex:j + 1] == '(') {
                NSInteger pDepth = 1;
                NSUInteger k = j + 2;
                while (k < end && pDepth > 0) {
                    unichar ck = [s characterAtIndex:k];
                    if (ck == '(') pDepth++;
                    else if (ck == ')') pDepth--;
                    if (pDepth > 0) k++;
                }
                if (pDepth == 0) {
                    NSString *urlStr = [[s substringWithRange:NSMakeRange(j + 2, k - (j + 2))]
                                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (urlStr.length > 0) {
                        OCAppendInline(out, s, i + 1, j, size, baseWeight, baseColor, ps, bold, italic, strike, urlStr);
                        i = k + 1;
                        continue;
                    }
                }
            }
        }

        // 4. Bold **...** or __...__ (recursive)
        if ((c == '*' || c == '_') && i + 1 < end && [s characterAtIndex:i + 1] == c) {
            BOOL okOpen = (c == '*') || (i == start || !OCIsWordChar([s characterAtIndex:i - 1]));
            if (okOpen && i + 2 < end && !isspace([s characterAtIndex:i + 2])) {
                NSString *delim = (c == '*') ? @"**" : @"__";
                NSUInteger search = i + 2;
                BOOL inCode = NO;
                NSUInteger closeAt = NSNotFound;
                while (search + 1 < end) {
                    unichar cs = [s characterAtIndex:search];
                    if (cs == '`') inCode = !inCode;
                    else if (!inCode && cs == c && [s characterAtIndex:search + 1] == c) {
                        BOOL okClose = (c == '*') || (search + 2 == end || !OCIsWordChar([s characterAtIndex:search + 2]));
                        if (okClose && search > i + 2 && !isspace([s characterAtIndex:search - 1])) {
                            closeAt = search;
                            break;
                        }
                    }
                    search++;
                }
                (void)delim;
                if (closeAt != NSNotFound) {
                    OCAppendInline(out, s, i + 2, closeAt, size, baseWeight, linkURL ? baseColor : UIColor.labelColor, ps, YES, italic, strike, linkURL);
                    i = closeAt + 2;
                    continue;
                }
            }
        }

        // 5. Strikethrough ~~...~~ (recursive)
        if (c == '~' && i + 1 < end && [s characterAtIndex:i + 1] == '~') {
            NSRange close = [s rangeOfString:@"~~" options:0 range:NSMakeRange(i + 2, end - (i + 2))];
            if (close.location != NSNotFound && close.location > i + 2) {
                OCAppendInline(out, s, i + 2, close.location, size, baseWeight, baseColor, ps, bold, italic, YES, linkURL);
                i = NSMaxRange(close);
                continue;
            }
        }

        // 6. Italic *...* or _..._ (word-boundary-aware for '_')
        if (c == '*' || c == '_') {
            BOOL okOpen = (c == '*') || (i == start || !OCIsWordChar([s characterAtIndex:i - 1]));
            if (okOpen && i + 1 < end && [s characterAtIndex:i + 1] != c && !isspace([s characterAtIndex:i + 1])) {
                NSUInteger search = i + 1;
                BOOL inCode = NO;
                NSUInteger closeAt = NSNotFound;
                while (search < end) {
                    unichar cs = [s characterAtIndex:search];
                    if (cs == '`') inCode = !inCode;
                    else if (!inCode && cs == c && (search + 1 == end || [s characterAtIndex:search + 1] != c)) {
                        BOOL okClose = (c == '*') || (search + 1 == end || !OCIsWordChar([s characterAtIndex:search + 1]));
                        if (okClose && search > i + 1 && !isspace([s characterAtIndex:search - 1])) {
                            closeAt = search;
                            break;
                        }
                    }
                    search++;
                }
                if (closeAt != NSNotFound) {
                    OCAppendInline(out, s, i + 1, closeAt, size, baseWeight, baseColor, ps, bold, YES, strike, linkURL);
                    i = closeAt + 1;
                    continue;
                }
            }
        }

        // 7. Bare https:// or http:// autolink (trimming trailing punctuation)
        if (!linkURL && c == 'h' && i + 8 < end) {
            NSString *rem = [s substringWithRange:NSMakeRange(i, end - i)];
            if ([rem hasPrefix:@"https://"] || [rem hasPrefix:@"http://"]) {
                NSUInteger j = i;
                while (j < end) {
                    unichar cj = [s characterAtIndex:j];
                    if (isspace(cj) || cj == '<' || cj == '>' || cj == '"' || cj == '\'') break;
                    j++;
                }
                while (j > i + 8) {
                    unichar last = [s characterAtIndex:j - 1];
                    if (last == ')' || last == ']' || last == '.' || last == ',' || last == ';' || last == ':' || last == '!' || last == '?') j--;
                    else break;
                }
                NSString *urlStr = [s substringWithRange:NSMakeRange(i, j - i)];
                NSMutableDictionary *a = [@{
                    NSFontAttributeName: OCStyledFont(size, baseWeight, bold, italic, NO),
                    NSForegroundColorAttributeName: OCLinkColor(),
                    NSLinkAttributeName: urlStr,
                    NSParagraphStyleAttributeName: ps,
                } mutableCopy];
                if (strike) a[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:urlStr attributes:a]];
                i = j;
                continue;
            }
        }

        // 8. Plain run
        NSUInteger runStart = i++;
        while (i < end) {
            unichar nc = [s characterAtIndex:i];
            if (nc == '\\' || nc == '`' || nc == '*' || nc == '_' || nc == '~' || (!linkURL && (nc == '[' || nc == 'h'))) break;
            i++;
        }
        NSMutableDictionary *a = [@{
            NSFontAttributeName: OCStyledFont(size, baseWeight, bold, italic, NO),
            NSForegroundColorAttributeName: linkURL ? OCLinkColor() : baseColor,
            NSParagraphStyleAttributeName: ps,
        } mutableCopy];
        if (strike) a[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
        if (linkURL) a[NSLinkAttributeName] = linkURL;
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:[s substringWithRange:NSMakeRange(runStart, i - runStart)] attributes:a]];
    }
}

NSAttributedString *OCRenderMarkdownInline(NSString *text, CGFloat fontSize, UIFontWeight weight, UIColor *color, BOOL isBullet, NSString * _Nullable prefix) {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = (fontSize >= 15.5) ? 4.5 : 3.0;
    if (isBullet) {
        ps.headIndent = 18.0;
        ps.firstLineHeadIndent = 0.0;
    }
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    if (prefix.length > 0) {
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:prefix attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:fontSize weight:weight],
            NSForegroundColorAttributeName: UIColor.secondaryLabelColor,
            NSParagraphStyleAttributeName: ps,
        }]];
    }
    OCAppendInline(out, text ?: @"", 0, text.length, fontSize, weight, color, ps, NO, NO, NO, nil);
    return out;
}

UITextView *OCMakeMarkdownTextView(void) {
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectZero];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.selectable = YES;
    tv.scrollEnabled = NO;
    tv.backgroundColor = UIColor.clearColor;
    tv.textContainerInset = UIEdgeInsetsZero;
    tv.textContainer.lineFragmentPadding = 0.0;
    // Our parser assigns exact NSLinkAttributeName; disable UIDataDetectorTypeLink so trailing ')' aren't swallowed.
    tv.dataDetectorTypes = UIDataDetectorTypeNone;
    tv.linkTextAttributes = @{ NSForegroundColorAttributeName: OCLinkColor() };
    return tv;
}

// ---------------------------------------------------------------------------
// Lightweight syntax highlighter matching OpenCode ThemePalette tokens
// ---------------------------------------------------------------------------
NSAttributedString *OCSyntaxHighlightCode(NSString *code, NSString *lang) {
    UIFont *font = [UIFont monospacedSystemFontOfSize:14.0 weight:UIFontWeightRegular];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 4.0;
    UIColor *base = [UIColor.labelColor colorWithAlphaComponent:0.92];
    UIColor *kwCol = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.968 green:0.600 blue:0.776 alpha:1]
            : [UIColor colorWithRed:0.766 green:0.221 blue:0.530 alpha:1];
    }];
    UIColor *strCol = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.588 green:0.890 blue:0.651 alpha:1]
            : [UIColor colorWithRed:0.012 green:0.510 blue:0.229 alpha:1];
    }];
    UIColor *cmtCol = UIColor.secondaryLabelColor;
    UIColor *typeCol = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.620 green:0.600 blue:0.969 alpha:1]
            : [UIColor colorWithRed:0.322 green:0.188 blue:0.761 alpha:1];
    }];

    NSString *src = code.length > 0 ? code : @" ";
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] initWithString:src attributes:@{
        NSFontAttributeName: font, NSForegroundColorAttributeName: base, NSParagraphStyleAttributeName: ps,
    }];
    if ([lang.lowercaseString isEqualToString:@"text"] || [lang.lowercaseString isEqualToString:@"plain"] || src.length > 24000) {
        return out;
    }

    static NSSet<NSString *> *kws;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kws = [NSSet setWithArray:@[
            @"fn", @"pub", @"priv", @"let", @"mut", @"move", @"const", @"struct", @"enum", @"trait", @"impl",
            @"service", @"layer", @"provide", @"needs", @"fails", @"namespace", @"return", @"if", @"else",
            @"match", @"for", @"in", @"while", @"loop", @"break", @"continue", @"defer", @"errdefer", @"try",
            @"catch", @"fail", @"is", @"as", @"true", @"false", @"nil", @"null", @"self", @"Self", @"linear",
            @"func", @"var", @"class", @"import", @"export", @"from", @"async", @"await", @"type", @"interface",
            @"static", @"void", @"int", @"bool", @"BOOL", @"YES", @"NO", @"def", @"case", @"switch", @"default",
            @"throw", @"throws", @"new", @"delete", @"public", @"private", @"protocol", @"extension", @"guard",
            @"where", @"in", @"of", @"yield", @"echo", @"set", @"fi", @"then", @"do", @"done", @"local"
        ]];
    });

    NSUInteger i = 0, n = src.length;
    while (i < n) {
        unichar c = [src characterAtIndex:i];
        // Line comments // or #
        if ((c == '/' && i + 1 < n && [src characterAtIndex:i + 1] == '/') ||
            (c == '#' && ([lang isEqualToString:@"sh"] || [lang isEqualToString:@"bash"] || [lang isEqualToString:@"zsh"] || [lang isEqualToString:@"py"] || [lang isEqualToString:@"python"] || [lang isEqualToString:@"yaml"] || [lang isEqualToString:@"toml"]))) {
            NSUInteger j = i;
            while (j < n && [src characterAtIndex:j] != '\n') j++;
            [out addAttribute:NSForegroundColorAttributeName value:cmtCol range:NSMakeRange(i, j - i)];
            i = j;
            continue;
        }
        // Strings "..." or '...'
        if (c == '"' || c == '\'') {
            NSUInteger j = i + 1;
            while (j < n) {
                unichar cj = [src characterAtIndex:j];
                if (cj == '\\' && j + 1 < n) { j += 2; continue; }
                if (cj == c || cj == '\n') { if (cj == c) j++; break; }
                j++;
            }
            [out addAttribute:NSForegroundColorAttributeName value:strCol range:NSMakeRange(i, j - i)];
            i = j;
            continue;
        }
        // Numbers
        if ((c >= '0' && c <= '9') && (i == 0 || !OCIsWordChar([src characterAtIndex:i - 1]))) {
            NSUInteger j = i + 1;
            while (j < n) {
                unichar cj = [src characterAtIndex:j];
                if ((cj >= '0' && cj <= '9') || (cj >= 'a' && cj <= 'f') || (cj >= 'A' && cj <= 'F') || cj == 'x' || cj == '_' || cj == '.') j++;
                else break;
            }
            [out addAttribute:NSForegroundColorAttributeName value:kwCol range:NSMakeRange(i, j - i)];
            i = j;
            continue;
        }
        // Identifiers / keywords / PascalCase types
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '@') {
            NSUInteger j = i + 1;
            while (j < n && OCIsWordChar([src characterAtIndex:j])) j++;
            NSString *tok = [src substringWithRange:NSMakeRange(i, j - i)];
            if (c == '@' || [kws containsObject:tok]) {
                [out addAttribute:NSForegroundColorAttributeName value:kwCol range:NSMakeRange(i, j - i)];
            } else if (c >= 'A' && c <= 'Z' && j - i > 1) {
                [out addAttribute:NSForegroundColorAttributeName value:typeCol range:NSMakeRange(i, j - i)];
            }
            i = j;
            continue;
        }
        i++;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Desktop-style Reply Code Block (rounded 6pt, 0.5pt border, no language header)
// ---------------------------------------------------------------------------
@implementation OCCodeBlockView {
    NSString *_code;
    UIScrollView *_scroll;
    UILabel *_label;
    UIView *_toolbarFade;
    CAGradientLayer *_toolbarGrad;
    UIButton *_copyBtn;
    UIButton *_wrapBtn;
    CALayer *_topRule;
    CALayer *_botRule;
    NSLayoutConstraint *_labelWidth;
    NSLayoutConstraint *_scrollHeight;
    NSAttributedString *_attr;
    BOOL _wrapped;
    CGFloat _naturalW;
    CGFloat _naturalH;
}

- (instancetype)initWithLanguage:(NSString *)lang code:(NSString *)code {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _code = [code copy];
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.accessibilityLabel = lang.length > 0 ? [NSString stringWithFormat:@"%@ code", lang] : @"Code";
    self.tag = 9001; // Full-bleed horizontal band (no rounded card perimeter)
    self.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor.whiteColor colorWithAlphaComponent:0.032]
            : [UIColor.blackColor colorWithAlphaComponent:0.028];
    }];
    self.clipsToBounds = YES;
    _topRule = [CALayer layer];
    _botRule = [CALayer layer];
    [self.layer addSublayer:_topRule];
    [self.layer addSublayer:_botRule];

    _attr = OCSyntaxHighlightCode(code ?: @"", lang ?: @"");
    CGRect m = [_attr boundingRectWithSize:CGSizeMake(20000, 20000)
                                   options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                                   context:nil];
    _naturalW = ceil(m.size.width) + 6.0;
    _naturalH = MAX(20.0, ceil(m.size.height) + 4.0);

    _scroll = [[UIScrollView alloc] init];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.contentInset = UIEdgeInsetsMake(0, 0, 0, 48.0);
    [self addSubview:_scroll];

    _label = [[UILabel alloc] init];
    _label.translatesAutoresizingMaskIntoConstraints = NO;
    _label.numberOfLines = 0;
    _label.attributedText = _attr;
    [_scroll addSubview:_label];

    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightMedium];
    _copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _copyBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_copyBtn setImage:[UIImage systemImageNamed:@"doc.on.doc" withConfiguration:icCfg] forState:UIControlStateNormal];
    _copyBtn.tintColor = [UIColor.secondaryLabelColor colorWithAlphaComponent:0.65];
    _copyBtn.backgroundColor = UIColor.clearColor;
    [_copyBtn addTarget:self action:@selector(copyCode) forControlEvents:UIControlEventTouchUpInside];

    _wrapBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _wrapBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_wrapBtn setImage:[UIImage systemImageNamed:@"arrow.turn.down.left" withConfiguration:icCfg] forState:UIControlStateNormal];
    _wrapBtn.tintColor = [UIColor.secondaryLabelColor colorWithAlphaComponent:0.65];
    _wrapBtn.backgroundColor = UIColor.clearColor;
    [_wrapBtn addTarget:self action:@selector(toggleWrap) forControlEvents:UIControlEventTouchUpInside];

    _toolbarFade = [[UIView alloc] init];
    _toolbarFade.translatesAutoresizingMaskIntoConstraints = NO;
    _toolbarFade.userInteractionEnabled = NO;
    _toolbarGrad = [CAGradientLayer layer];
    _toolbarGrad.startPoint = CGPointMake(0.0, 0.5);
    _toolbarGrad.endPoint = CGPointMake(1.0, 0.5);
    _toolbarGrad.locations = @[@0.0, @0.45, @1.0];
    [_toolbarFade.layer addSublayer:_toolbarGrad];
    [self addSubview:_toolbarFade];
    [self addSubview:_wrapBtn];
    [self addSubview:_copyBtn];
    [NSLayoutConstraint activateConstraints:@[
        [_toolbarFade.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_toolbarFade.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_toolbarFade.heightAnchor constraintEqualToConstant:38.0],
        [_toolbarFade.widthAnchor constraintEqualToConstant:84.0],
    ]];

    _labelWidth = [_label.widthAnchor constraintEqualToConstant:_naturalW];
    _scrollHeight = [_scroll.heightAnchor constraintEqualToConstant:_naturalH];
    [NSLayoutConstraint activateConstraints:@[
        [_scroll.topAnchor constraintEqualToAnchor:self.topAnchor constant:14.0],
        [_scroll.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14.0],
        [_scroll.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
        [_scroll.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
        _scrollHeight,

        [_label.topAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.topAnchor],
        [_label.bottomAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.bottomAnchor],
        [_label.leadingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.leadingAnchor],
        [_label.trailingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.trailingAnchor],
        _labelWidth,

        [_copyBtn.topAnchor constraintEqualToAnchor:self.topAnchor constant:8.0],
        [_copyBtn.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-10.0],
        [_copyBtn.widthAnchor constraintEqualToConstant:26.0],
        [_copyBtn.heightAnchor constraintEqualToConstant:26.0],

        [_wrapBtn.topAnchor constraintEqualToAnchor:self.topAnchor constant:6.0],
        [_wrapBtn.trailingAnchor constraintEqualToAnchor:_copyBtn.leadingAnchor constant:-4.0],
        [_wrapBtn.widthAnchor constraintEqualToConstant:26.0],
        [_wrapBtn.heightAnchor constraintEqualToConstant:26.0],
    ]];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGColorRef ruleColor = [[UIColor.separatorColor resolvedColorWithTraitCollection:self.traitCollection] colorWithAlphaComponent:0.30].CGColor;
    _topRule.backgroundColor = ruleColor;
    _botRule.backgroundColor = ruleColor;
    _topRule.frame = CGRectMake(0, 0, self.bounds.size.width, 0.5);
    _botRule.frame = CGRectMake(0, MAX(0, self.bounds.size.height - 0.5), self.bounds.size.width, 0.5);
    _toolbarGrad.frame = _toolbarFade.bounds;
    UIColor *bg = [UIColor.systemBackgroundColor resolvedColorWithTraitCollection:self.traitCollection];
    UIColor *tint = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark
        ? [UIColor colorWithRed:0.045 green:0.045 blue:0.05 alpha:1.0]
        : [UIColor colorWithRed:0.965 green:0.965 blue:0.968 alpha:1.0];
    (void)bg;
    _toolbarGrad.colors = @[
        (id)[tint colorWithAlphaComponent:0.0].CGColor,
        (id)[tint colorWithAlphaComponent:0.92].CGColor,
        (id)tint.CGColor,
    ];
    CGFloat avail = self.bounds.size.width - 24.0;
    if (avail > 40.0) {
        _wrapBtn.hidden = (_naturalW <= avail + 8.0) && !_wrapped;
        if (_wrapped) {
            _labelWidth.constant = avail;
            CGRect m = [_attr boundingRectWithSize:CGSizeMake(avail, 20000)
                                           options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                                           context:nil];
            _scrollHeight.constant = MAX(20.0, ceil(m.size.height) + 4.0);
        } else {
            _labelWidth.constant = MAX(_naturalW, avail);
            _scrollHeight.constant = _naturalH;
        }
    }
}

- (void)copyCode {
    UIPasteboard.generalPasteboard.string = _code ?: @"";
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightSemibold];
    [_copyBtn setImage:[UIImage systemImageNamed:@"checkmark" withConfiguration:icCfg] forState:UIControlStateNormal];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self->_copyBtn setImage:[UIImage systemImageNamed:@"doc.on.doc" withConfiguration:icCfg] forState:UIControlStateNormal];
    });
}

- (void)toggleWrap {
    _wrapped = !_wrapped;
    _wrapBtn.tintColor = _wrapped ? UIColor.labelColor : UIColor.secondaryLabelColor;
    [self setNeedsLayout];
}
@end

static NSArray<NSString *> *OCSplitTableRow(NSString *line) {
    NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([t hasPrefix:@"|"]) t = [t substringFromIndex:1];
    if ([t hasSuffix:@"|"]) t = [t substringToIndex:t.length - 1];
    NSArray<NSString *> *raw = [t componentsSeparatedByString:@"|"];
    NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:raw.count];
    for (NSString *c in raw) [out addObject:[c stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
    return out;
}

static BOOL OCIsTableSeparator(NSString *line) {
    NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (![t containsString:@"-"] || ![t containsString:@"|"]) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"|-: "];
    return [t rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}

static UIView *OCMakeMarkdownTable(NSArray<NSArray<NSString *> *> *rows, UIColor *bodyColor) {
    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.tag = 9001; // Full-bleed table band
    card.clipsToBounds = YES;

    UIScrollView *sc = [[UIScrollView alloc] init];
    sc.translatesAutoresizingMaskIntoConstraints = NO;
    sc.showsHorizontalScrollIndicator = NO;
    sc.contentInset = UIEdgeInsetsMake(0, 12.0, 0, 12.0);
    [card addSubview:sc];

    UIStackView *v = [[UIStackView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.axis = UILayoutConstraintAxisVertical;
    [sc addSubview:v];

    NSUInteger cols = 0;
    for (NSArray *r in rows) if (r.count > cols) cols = r.count;
    NSMutableArray<NSNumber *> *colW = [NSMutableArray arrayWithCapacity:cols];
    for (NSUInteger c = 0; c < cols; c++) {
        CGFloat maxW = 56.0;
        for (NSUInteger ri = 0; ri < rows.count; ri++) {
            NSString *txt = c < rows[ri].count ? rows[ri][c] : @"";
            UIFont *f = [UIFont systemFontOfSize:14.5 weight:(ri == 0 ? UIFontWeightMedium : UIFontWeightRegular)];
            CGFloat w = ceil([txt sizeWithAttributes:@{ NSFontAttributeName: f }].width) + 26.0;
            if (w > maxW) maxW = MIN(w, 220.0);
        }
        [colW addObject:@(maxW)];
    }

    for (NSUInteger ri = 0; ri < rows.count; ri++) {
        if (ri > 0) {
            UIView *hr = [[UIView alloc] init];
            hr.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.4];
            [hr.heightAnchor constraintEqualToConstant:0.5].active = YES;
            [v addArrangedSubview:hr];
        }
        UIView *rowBg = [[UIView alloc] init];
        rowBg.backgroundColor = UIColor.clearColor;
        UIStackView *h = [[UIStackView alloc] init];
        h.translatesAutoresizingMaskIntoConstraints = NO;
        h.axis = UILayoutConstraintAxisHorizontal;
        h.alignment = UIStackViewAlignmentTop;
        for (NSUInteger c = 0; c < cols; c++) {
            NSString *txt = c < rows[ri].count ? rows[ri][c] : @"";
            UITextView *tv = OCMakeMarkdownTextView();
            tv.attributedText = OCRenderMarkdownInline(txt, 14.5, (ri == 0 ? UIFontWeightMedium : UIFontWeightRegular),
                                                       (ri == 0 ? UIColor.secondaryLabelColor : bodyColor), NO, nil);
            UIView *cell = [[UIView alloc] init];
            [cell addSubview:tv];
            [NSLayoutConstraint activateConstraints:@[
                [cell.widthAnchor constraintEqualToConstant:colW[c].doubleValue],
                [tv.topAnchor constraintEqualToAnchor:cell.topAnchor constant:7.0],
                [tv.bottomAnchor constraintEqualToAnchor:cell.bottomAnchor constant:-7.0],
                [tv.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:10.0],
                [tv.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-10.0],
            ]];
            [h addArrangedSubview:cell];
        }
        [rowBg addSubview:h];
        [NSLayoutConstraint activateConstraints:@[
            [h.topAnchor constraintEqualToAnchor:rowBg.topAnchor],
            [h.bottomAnchor constraintEqualToAnchor:rowBg.bottomAnchor],
            [h.leadingAnchor constraintEqualToAnchor:rowBg.leadingAnchor],
            [h.trailingAnchor constraintEqualToAnchor:rowBg.trailingAnchor],
        ]];
        [v addArrangedSubview:rowBg];
    }

    [NSLayoutConstraint activateConstraints:@[
        [sc.topAnchor constraintEqualToAnchor:card.topAnchor],
        [sc.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [sc.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [sc.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [v.topAnchor constraintEqualToAnchor:sc.contentLayoutGuide.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor:sc.contentLayoutGuide.bottomAnchor],
        [v.leadingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.leadingAnchor],
        [v.trailingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.trailingAnchor],
        [v.heightAnchor constraintEqualToAnchor:sc.frameLayoutGuide.heightAnchor],
        [v.widthAnchor constraintGreaterThanOrEqualToAnchor:sc.frameLayoutGuide.widthAnchor],
    ]];
    return card;
}

void OCPopulateMarkdownStack(UIStackView *stack, NSString *markdown, CGFloat bodySize, UIColor *bodyColor) {
    NSArray<NSString *> *lines = [markdown componentsSeparatedByString:@"\n"];
    BOOL inCode = NO;
    NSString *lang = @"";
    NSMutableArray<NSString *> *codeLines = [NSMutableArray array];
    NSMutableArray<NSString *> *para = [NSMutableArray array];

    void (^flush)(void) = ^{
        if (para.count == 0) return;
        NSMutableArray<NSString *> *buf = [NSMutableArray array];
        void (^flushBuf)(void) = ^{
            if (buf.count == 0) return;
            UITextView *tv = OCMakeMarkdownTextView();
            tv.attributedText = OCRenderMarkdownInline([buf componentsJoinedByString:@"\n"], bodySize, UIFontWeightRegular, bodyColor, NO, nil);
            [stack addArrangedSubview:tv];
            [buf removeAllObjects];
        };
        for (NSUInteger pi = 0; pi < para.count; pi++) {
            NSString *l = para[pi];
            NSString *tl = [l stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            // Standalone Markdown image: ![alt](url)
            if ([tl hasPrefix:@"!["] && [tl hasSuffix:@")"]) {
                NSRange mid = [tl rangeOfString:@"]("];
                if (mid.location != NSNotFound) {
                    NSString *alt = [tl substringWithRange:NSMakeRange(2, mid.location - 2)];
                    NSString *urlStr = [tl substringWithRange:NSMakeRange(NSMaxRange(mid), tl.length - NSMaxRange(mid) - 1)];
                    flushBuf();
                    UIImageView *iv = [[UIImageView alloc] init];
                    iv.translatesAutoresizingMaskIntoConstraints = NO;
                    iv.contentMode = UIViewContentModeScaleAspectFit;
                    iv.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.05];
                    iv.layer.cornerRadius = 14.0;
                    iv.layer.cornerCurve = kCACornerCurveContinuous;
                    iv.clipsToBounds = YES;
                    iv.accessibilityLabel = alt.length > 0 ? alt : @"Image";
                    NSLayoutConstraint *hc = [iv.heightAnchor constraintEqualToConstant:180.0];
                    hc.priority = UILayoutPriorityDefaultHigh;
                    hc.active = YES;
                    __weak UIImageView *weakImageView = iv;
                    [OCStore.current loadImageForSource:urlStr completion:^(UIImage *image) {
                        UIImageView *view = weakImageView;
                        if (!view || image.size.width <= 0 || image.size.height <= 0) return;
                        view.image = image;
                        hc.active = NO;
                        CGFloat ratio = image.size.height / image.size.width;
                        NSLayoutConstraint *ar = [view.heightAnchor constraintEqualToAnchor:view.widthAnchor multiplier:ratio];
                        ar.priority = UILayoutPriorityDefaultHigh;
                        ar.active = YES;
                        [view.heightAnchor constraintGreaterThanOrEqualToConstant:60.0].active = YES;
                        [view.heightAnchor constraintLessThanOrEqualToConstant:260.0].active = YES;
                    }];
                    [stack addArrangedSubview:iv];
                    continue;
                }
            }
            // GFM pipe table: header line containing '|' followed by separator line
            if ([l containsString:@"|"] && pi + 1 < para.count && OCIsTableSeparator(para[pi + 1])) {
                flushBuf();
                NSMutableArray<NSArray<NSString *> *> *trows = [NSMutableArray array];
                [trows addObject:OCSplitTableRow(l)];
                pi += 2;
                while (pi < para.count && [para[pi] containsString:@"|"]) {
                    [trows addObject:OCSplitTableRow(para[pi])];
                    pi++;
                }
                pi -= 1;
                [stack addArrangedSubview:OCMakeMarkdownTable(trows, bodyColor)];
                continue;
            }
            if ([l isEqualToString:@"---"] || [l isEqualToString:@"***"] || [l isEqualToString:@"___"]) {
                flushBuf();
                UIView *hr = [[UIView alloc] init];
                hr.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.5];
                [hr.heightAnchor constraintEqualToConstant:0.5].active = YES;
                [stack addArrangedSubview:hr];
            } else if ([l hasPrefix:@"### "]) {
                flushBuf();
                UITextView *tv = OCMakeMarkdownTextView();
                tv.attributedText = OCRenderMarkdownInline([l substringFromIndex:4], bodySize + 0.5, UIFontWeightSemibold, UIColor.labelColor, NO, nil);
                [stack addArrangedSubview:tv];
            } else if ([l hasPrefix:@"## "]) {
                flushBuf();
                UITextView *tv = OCMakeMarkdownTextView();
                tv.attributedText = OCRenderMarkdownInline([l substringFromIndex:3], bodySize + 2.0, UIFontWeightSemibold, UIColor.labelColor, NO, nil);
                [stack addArrangedSubview:tv];
            } else if ([l hasPrefix:@"# "]) {
                flushBuf();
                UITextView *tv = OCMakeMarkdownTextView();
                tv.attributedText = OCRenderMarkdownInline([l substringFromIndex:2], bodySize + 4.0, UIFontWeightBold, UIColor.labelColor, NO, nil);
                [stack addArrangedSubview:tv];
            } else if ([l hasPrefix:@"> "]) {
                flushBuf();
                UIView *q = [[UIView alloc] init];
                UIView *bar = [[UIView alloc] init];
                bar.translatesAutoresizingMaskIntoConstraints = NO;
                bar.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.8];
                bar.layer.cornerRadius = 1.0;
                UITextView *tv = OCMakeMarkdownTextView();
                tv.attributedText = OCRenderMarkdownInline([l substringFromIndex:2], bodySize, UIFontWeightRegular, UIColor.secondaryLabelColor, NO, nil);
                [q addSubview:bar]; [q addSubview:tv];
                [NSLayoutConstraint activateConstraints:@[
                    [bar.leadingAnchor constraintEqualToAnchor:q.leadingAnchor constant:4],
                    [bar.topAnchor constraintEqualToAnchor:q.topAnchor constant:2],
                    [bar.bottomAnchor constraintEqualToAnchor:q.bottomAnchor constant:-2],
                    [bar.widthAnchor constraintEqualToConstant:1.5],
                    [tv.leadingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:10],
                    [tv.trailingAnchor constraintEqualToAnchor:q.trailingAnchor],
                    [tv.topAnchor constraintEqualToAnchor:q.topAnchor constant:1],
                    [tv.bottomAnchor constraintEqualToAnchor:q.bottomAnchor constant:-1],
                ]];
                [stack addArrangedSubview:q];
            } else if ([l hasPrefix:@"- [ ] "] || [l hasPrefix:@"- [x] "] || [l hasPrefix:@"- [X] "]) {
                flushBuf();
                BOOL done = [l hasPrefix:@"- [x] "] || [l hasPrefix:@"- [X] "];
                UITextView *tv = OCMakeMarkdownTextView();
                tv.attributedText = OCRenderMarkdownInline([l substringFromIndex:6], bodySize, UIFontWeightRegular,
                    done ? UIColor.secondaryLabelColor : bodyColor, YES, done ? @"☑  " : @"☐  ");
                [stack addArrangedSubview:tv];
            } else if ([l hasPrefix:@"- "] || [l hasPrefix:@"* "] || [l hasPrefix:@"  - "] || [l hasPrefix:@"  * "]) {
                flushBuf();
                NSString *trimmed = [l stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                UITextView *tv = OCMakeMarkdownTextView();
                tv.attributedText = OCRenderMarkdownInline([trimmed substringFromIndex:2], bodySize, UIFontWeightRegular, bodyColor, YES, @"•  ");
                [stack addArrangedSubview:tv];
            } else {
                // Ordered list "1. "
                NSUInteger d = 0;
                while (d < l.length && d < 3 && isdigit([l characterAtIndex:d])) d++;
                if (d > 0 && d + 1 < l.length && [l characterAtIndex:d] == '.' && [l characterAtIndex:d + 1] == ' ') {
                    flushBuf();
                    NSString *num = [NSString stringWithFormat:@"%@. ", [l substringToIndex:d]];
                    UITextView *tv = OCMakeMarkdownTextView();
                    tv.attributedText = OCRenderMarkdownInline([l substringFromIndex:d + 2], bodySize, UIFontWeightRegular, bodyColor, YES, num);
                    [stack addArrangedSubview:tv];
                } else {
                    [buf addObject:l];
                }
            }
        }
        flushBuf();
        [para removeAllObjects];
    };

    for (NSString *line in lines) {
        if ([line hasPrefix:@"```"]) {
            if (!inCode) {
                flush();
                inCode = YES;
                lang = [[line substringFromIndex:3] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                [codeLines removeAllObjects];
            } else {
                [stack addArrangedSubview:[[OCCodeBlockView alloc] initWithLanguage:lang code:[codeLines componentsJoinedByString:@"\n"]]];
                inCode = NO; lang = @""; [codeLines removeAllObjects];
            }
            continue;
        }
        if (inCode) [codeLines addObject:line];
        else if ([line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length == 0) flush();
        else [para addObject:line];
    }
    if (inCode && codeLines.count > 0) {
        [stack addArrangedSubview:[[OCCodeBlockView alloc] initWithLanguage:lang code:[codeLines componentsJoinedByString:@"\n"]]];
    }
    flush();
}