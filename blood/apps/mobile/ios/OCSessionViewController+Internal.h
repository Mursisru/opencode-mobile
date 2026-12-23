#import "OCSessionViewController.h"
#import <PhotosUI/PhotosUI.h>

@class OCFormReq, OCStagedAttachment;

@interface OCSessionViewController () <UICollectionViewDataSource, UICollectionViewDelegate, UITextViewDelegate> {
@package
    OCStore *_store;
    UIVisualEffectView *_composerGlass;

    UIVisualEffectView *_permDock;
    NSLayoutConstraint *_permBottom;
    UILabel *_permTitle;
    UILabel *_permDetail;
    UIImageView *_permChevron;
    UIButton *_alwaysAllowBtn;
    UITextField *_permReasonField;
    BOOL _permExpanded;

    UIVisualEffectView *_formDock;
    NSLayoutConstraint *_formBottom;
    UIStackView *_formStack;
    UITextField *_formCustomField;

    UIScrollView *_attachScroll;
    UIStackView *_attachStack;
    NSMutableArray<OCStagedAttachment *> *_attachments;
    NSInteger _uploadingCount;
}
- (void)updateComposerState;
@end

@interface OCSessionViewController (Docks)
- (void)buildPermissionDock;
- (void)refreshFormDock:(nullable OCFormReq *)form;
@end

@interface OCSessionViewController (Attachments) <PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
- (void)buildFormAndAttachmentViews;
- (void)refreshAttachmentChips;
- (void)openPhotoPicker;
- (void)openCameraPicker;
- (void)openFilePicker;
@end
