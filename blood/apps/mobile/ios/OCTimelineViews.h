#import <UIKit/UIKit.h>
@class OCToolPart;

NS_ASSUME_NONNULL_BEGIN

/// Smart desktop activity summary: "Edited a.blood, b.blood · Ran 2 commands · Read 3 files"
/// Verbs in secondaryLabelColor, touched names/counts in labelColor.
NSAttributedString *OCFormatActivitySummary(NSArray<OCToolPart *> *tools);

/// Builds the desktop-style activity group view: 28pt trigger + optional 1pt vertical rail
/// with 14pt indented steps (shell consoles, bordered file edit cards, execute, merged reads, errors).
UIView *OCMakeActivityGroupView(NSArray<OCToolPart *> *tools,
                                BOOL expanded,
                                NSSet<NSString *> *expandedToolIds,
                                void (^onToggleGroup)(void),
                                void (^onToggleTool)(NSString *toolId));

/// Compaction divider: flanking 0.5pt hairlines around quiet "Compacted" label.
UIView *OCMakeCompactionDivider(NSString *label);

/// Pulsing "Working" tail lane shown under an active running turn.
@interface OCWorkingTailView : UIView
- (void)startAnimating;
- (void)stopAnimating;
@end

NS_ASSUME_NONNULL_END