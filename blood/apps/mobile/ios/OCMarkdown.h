#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

NSAttributedString *OCRenderMarkdownInline(NSString *text, CGFloat fontSize, UIFontWeight weight, UIColor *color, BOOL isBullet, NSString * _Nullable prefix);
UITextView *OCMakeMarkdownTextView(void);
NSAttributedString *OCSyntaxHighlightCode(NSString *code, NSString *lang);

/// Desktop-style reply code block: rounded 6pt, 0.5pt border, no language header,
/// syntax-highlighted, floating top-right Copy + Wrap buttons.
@interface OCCodeBlockView : UIView
- (instancetype)initWithLanguage:(NSString *)lang code:(NSString *)code;
@end

/// Renders a full Markdown document (headings, lists, task lists, blockquotes,
/// horizontal rules, fenced code blocks, paragraphs) into an array of arranged UIViews.
void OCPopulateMarkdownStack(UIStackView *stack, NSString *markdown, CGFloat bodySize, UIColor *bodyColor);

NS_ASSUME_NONNULL_END