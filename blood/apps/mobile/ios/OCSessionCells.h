#import <UIKit/UIKit.h>
@class OCMessageAttachment, OCStore, OCTranscriptItem;

NS_ASSUME_NONNULL_BEGIN

@interface OCUserCell : UICollectionViewCell
- (void)configure:(OCTranscriptItem *)item store:(nullable OCStore *)store joinedTop:(BOOL)jt joinedBottom:(BOOL)jb;
@end

@interface OCTimelineCell : UICollectionViewCell
@property(nonatomic, copy, nullable) void (^onToggleGroup)(void);
@property(nonatomic, copy, nullable) void (^onToggleTool)(NSString *toolId);
- (void)configure:(OCTranscriptItem *)item
      detailLevel:(NSString *)detailLevel
    groupExpanded:(BOOL)groupExpanded
  expandedToolIds:(NSSet<NSString *> *)expandedToolIds
       showFooter:(BOOL)showFooter;
@end

@interface OCStagedAttachment : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *uri;
@end

NS_ASSUME_NONNULL_END
