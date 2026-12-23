#import "OCDictationController.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "OpenCodeBlood-Swift.h"

// Engine and session mutations (including delayed deactivation) are serialized
// off main. A warm session has no tap and no running engine.
@interface OCDictationAudio : NSObject
@property(nonatomic, readonly) dispatch_queue_t queue;
- (NSString *)startWithTap:(AVAudioNodeTapBlock)tap interruption:(dispatch_block_t)interruption;
- (void)stopKeepingWarm:(NSTimeInterval)seconds;
@end

@implementation OCDictationAudio {
    AVAudioEngine *_engine;
    id _configurationObserver;
    dispatch_block_t _release;
    BOOL _active;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0);
    _queue = dispatch_queue_create("ai.opencode.dictation-audio", attr);
    return self;
}

- (NSString *)startWithTap:(AVAudioNodeTapBlock)tap interruption:(dispatch_block_t)interruption {
    [self cancelRelease];
    AVAudioSession *session = AVAudioSession.sharedInstance;
    AVAudioSessionCategoryOptions options = AVAudioSessionCategoryOptionMixWithOthers |
        AVAudioSessionCategoryOptionAllowBluetoothA2DP | AVAudioSessionCategoryOptionDefaultToSpeaker;
    if (![session.category isEqual:AVAudioSessionCategoryPlayAndRecord] ||
        ![session.mode isEqual:AVAudioSessionModeDefault] || session.categoryOptions != options) {
        if (![session setCategory:AVAudioSessionCategoryPlayAndRecord mode:AVAudioSessionModeDefault
                          options:options error:nil]) return @"Could not configure audio recording.";
    }
    // Keep an existing media route at its current rate and buffer duration.
    if (!_active && session.otherAudioPlaying) {
        [session setPreferredSampleRate:session.sampleRate error:nil];
        [session setPreferredIOBufferDuration:session.IOBufferDuration error:nil];
    }
    if (!_active && ![session setActive:YES error:nil]) {
        [self resetPreferences];
        return @"Could not activate the microphone.";
    }
    _active = YES;
    [session setAllowHapticsAndSystemSoundsDuringRecording:YES error:nil];
    [session setPrefersNoInterruptionsFromSystemAlerts:YES error:nil];
    for (AVAudioSessionPort type in @[AVAudioSessionPortHeadsetMic, AVAudioSessionPortUSBAudio, AVAudioSessionPortBuiltInMic]) {
        AVAudioSessionPortDescription *mic = nil;
        for (AVAudioSessionPortDescription *port in session.availableInputs) {
            if ([port.portType isEqual:type]) { mic = port; break; }
        }
        if (!mic) continue;
        if (![session.preferredInput.UID isEqual:mic.UID]) [session setPreferredInput:mic error:nil];
        break;
    }

    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioInputNode *input = engine.inputNode;
    AVAudioFormat *format = [input outputFormatForBus:0];
    if (!format.channelCount || format.sampleRate <= 0) return @"No microphone is available.";
    [input installTapOnBus:0 bufferSize:1024 format:format block:tap];
    _engine = engine;
    [engine prepare];
    if (![engine startAndReturnError:nil]) return @"Could not start audio capture.";
    _configurationObserver = [NSNotificationCenter.defaultCenter
        addObserverForName:AVAudioEngineConfigurationChangeNotification object:engine queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) { interruption(); }];
    return nil;
}

- (void)cancelRelease {
    if (_release) dispatch_block_cancel(_release);
    _release = nil;
}

- (void)deactivate {
    _release = nil;
    if (!_active) return;
    _active = NO;
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (![session.category isEqual:AVAudioSessionCategoryPlayAndRecord]) return;
    if (![session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil]) return;
    [self resetPreferences];
}

- (void)resetPreferences {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    [session setPreferredSampleRate:0 error:nil];
    [session setPreferredIOBufferDuration:0 error:nil];
    [session setAllowHapticsAndSystemSoundsDuringRecording:NO error:nil];
}

- (void)stopKeepingWarm:(NSTimeInterval)seconds {
    [self cancelRelease];
    if (_configurationObserver) [NSNotificationCenter.defaultCenter removeObserver:_configurationObserver];
    _configurationObserver = nil;
    if (_engine) {
        [_engine.inputNode removeTapOnBus:0];
        [_engine stop];
        _engine = nil;
    }
    if (_active) [AVAudioSession.sharedInstance setPrefersNoInterruptionsFromSystemAlerts:NO error:nil];
    if (!_active || seconds <= 0) {
        [self deactivate];
        return;
    }
    __weak typeof(self) weakSelf = self;
    _release = dispatch_block_create(0, ^{ [weakSelf deactivate]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), _queue, _release);
}
@end

@implementation OCDictationController {
    OCDictationAudio *_audio;
    OCSpeechAnalyzerBridge *_bridge;
    uint64_t _gen;
    BOOL _finishing;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _audio = [OCDictationAudio new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationDidEnterBackgroundNotification, AVAudioSessionInterruptionNotification,
                              AVAudioSessionMediaServicesWereResetNotification]) {
        [center addObserver:self selector:@selector(handleInterruption:) name:name object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_bridge cancel];
    OCDictationAudio *audio = _audio;
    dispatch_async(audio.queue, ^{ [audio stopKeepingWarm:0]; });
}

- (void)handleInterruption:(NSNotification *)note {
    if ([note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeEnded) return;
    if (NSThread.isMainThread) [self interrupt];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self interrupt]; });
}

- (void)interrupt {
    BOOL interrupted = _recording || _finishing;
    [self discardKeepingWarm:0];
    if (interrupted && self.onInterrupted) self.onInterrupted();
}

- (void)prepare {
    [[OCSpeechAnalyzerBridge new] prepare];
}

- (void)start {
    if (_recording || _finishing) return;
    uint64_t gen = ++_gen;
    _recording = YES;
    if (AVAudioApplication.sharedInstance.recordPermission == AVAudioApplicationRecordPermissionGranted) {
        [self beginCapture:gen];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [AVAudioApplication requestRecordPermissionWithCompletionHandler:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            OCDictationController *self = weakSelf;
            if (!self || self->_gen != gen) return;
            if (granted) [self beginCapture:gen];
            else [self fail:@"Microphone access is off. Enable it in Settings to dictate messages." settings:YES];
        });
    }];
}

- (void)beginCapture:(uint64_t)gen {
    // Each tap retains only its own bridge, even across a rapid cancel/retry.
    OCSpeechAnalyzerBridge *bridge = [OCSpeechAnalyzerBridge new];
    _bridge = bridge;
    __weak typeof(self) weakSelf = self;
    [bridge startOnTranscript:^(NSString *text) {
        OCDictationController *self = weakSelf;
        if (self && self->_gen == gen && self.onTranscript) self.onTranscript(text);
    } onFinish:^{
        OCDictationController *self = weakSelf;
        if (!self || self->_gen != gen) return;
        self->_bridge = nil;
        self->_finishing = NO;
        if (self.onFinish) self.onFinish();
    } onError:^(NSString *message) {
        OCDictationController *self = weakSelf;
        if (self && self->_gen == gen) [self fail:message settings:NO];
    }];

    OCDictationAudio *audio = _audio;
    dispatch_async(audio.queue, ^{
        NSString *error = [audio startWithTap:^(AVAudioPCMBuffer *buffer, AVAudioTime *time) {
            [bridge appendBuffer:buffer];
            const float *samples = buffer.floatChannelData ? buffer.floatChannelData[0] : NULL;
            if (!samples || !buffer.frameLength) return;
            float sum = 0;
            for (AVAudioFrameCount i = 0; i < buffer.frameLength; i++) sum += samples[i] * samples[i];
            CGFloat level = fminf(1, sqrtf(sum / buffer.frameLength) * 10);
            dispatch_async(dispatch_get_main_queue(), ^{
                OCDictationController *self = weakSelf;
                if (self && self->_gen == gen && self->_recording && self.onLevel) self.onLevel(level);
            });
        } interruption:^{
            OCDictationController *self = weakSelf;
            if (self && self->_gen == gen) [self interrupt];
        }];
        if (error) dispatch_async(dispatch_get_main_queue(), ^{
            OCDictationController *self = weakSelf;
            if (self && self->_gen == gen) [self fail:error settings:NO];
        });
    });
}

- (void)stopAndKeepWarm:(NSTimeInterval)seconds {
    if (!_recording) return;
    // A release while the permission sheet is up has no audio to send.
    if (!_bridge) { [self interrupt]; return; }
    _recording = NO;
    _finishing = YES;
    OCSpeechAnalyzerBridge *bridge = _bridge;
    OCDictationAudio *audio = _audio;
    dispatch_async(audio.queue, ^{
        [audio stopKeepingWarm:seconds];
        [bridge finish];
    });
}

- (void)cancel { [self discardKeepingWarm:10]; }
- (void)releaseAudioSession { [self discardKeepingWarm:0]; }

- (void)discardKeepingWarm:(NSTimeInterval)seconds {
    ++_gen;
    _recording = _finishing = NO;
    [_bridge cancel];
    _bridge = nil;
    OCDictationAudio *audio = _audio;
    dispatch_async(audio.queue, ^{ [audio stopKeepingWarm:seconds]; });
}

- (void)fail:(NSString *)message settings:(BOOL)needsSettings {
    [self discardKeepingWarm:0];
    if (self.onError) self.onError(message, needsSettings);
}
@end
