#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// On-device dictation controller backed by SpeechAnalyzer + AVAudioEngine.
/// All callbacks fire on the main queue and are guarded by a generation counter
/// so stale events from stopped or cancelled sessions are never delivered.
@interface OCDictationController : NSObject

@property(nonatomic, readonly, getter=isRecording) BOOL recording;

/// Called with the latest cumulative transcript for the current dictation press.
@property(nonatomic, copy, nullable) void (^onTranscript)(NSString *text);
/// Called periodically with a normalized audio level in [0, 1].
@property(nonatomic, copy, nullable) void (^onLevel)(CGFloat level);
/// Called after the analyzer has delivered the final transcript.
@property(nonatomic, copy, nullable) void (^onFinish)(void);
/// Recording or finalization was interrupted. Keep the draft without sending.
@property(nonatomic, copy, nullable) void (^onInterrupted)(void);
/// Called on authorization denial or runtime error; `needsSettings` is YES when denied.
@property(nonatomic, copy, nullable) void (^onError)(NSString *message, BOOL needsSettings);

- (void)prepare;
/// Requests microphone access if needed and starts listening.
- (void)start;
/// Stops microphone capture and finalizes any pending recognition output.
- (void)stopAndKeepWarm:(NSTimeInterval)seconds;
- (void)releaseAudioSession;
/// Immediately stops capture, cancels recognition, and suppresses further callbacks.
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
