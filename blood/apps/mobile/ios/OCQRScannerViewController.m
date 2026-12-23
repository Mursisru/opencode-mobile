#import "OCQRScannerViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Vision/Vision.h>
#import "OCGlass.h"

static void OCScanLog(NSString *line) {
    NSLog(@"OCQRScanner: %@", line);
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *logURL = [docs URLByAppendingPathComponent:@"scanner.log"];
    NSString *entry = [NSString stringWithFormat:@"%.2f %@\n", NSDate.date.timeIntervalSince1970, line];
    NSData *data = [entry dataUsingEncoding:NSUTF8StringEncoding];
    if ([NSFileManager.defaultManager fileExistsAtPath:logURL.path]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingToURL:logURL error:nil];
        [fh seekToEndOfFile];
        [fh writeData:data];
        [fh closeFile];
    } else {
        [data writeToURL:logURL atomically:YES];
    }
}

@interface OCQRScannerViewController () <AVCaptureMetadataOutputObjectsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate>
@end

@implementation OCQRScannerViewController {
    dispatch_queue_t _captureQueue;
    dispatch_queue_t _visionQueue;
    AVCaptureSession *_session;
    AVCaptureMetadataOutput *_metadataOutput;
    AVCaptureVideoDataOutput *_videoOutput;
    AVCaptureVideoPreviewLayer *_preview;
    VNSequenceRequestHandler *_seqHandler;
    BOOL _configured;
    BOOL _delivered;
    BOOL _visionBusy;
    CFAbsoluteTime _lastVisionTime;
    NSInteger _frameCount;
    UIView *_viewfinder;
    UIView *_captionPill;
    UILabel *_captionTitle;
    UIStackView *_fallbackStack;
    UILabel *_fallbackTitle;
    UILabel *_fallbackMsg;
    UIButton *_settingsBtn;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _captureQueue = dispatch_queue_create("ai.opencode.blood-ios.scanner", DISPATCH_QUEUE_SERIAL);
    _visionQueue = dispatch_queue_create("ai.opencode.blood-ios.vision", DISPATCH_QUEUE_SERIAL);
    _seqHandler = [[VNSequenceRequestHandler alloc] init];
    self.view.backgroundColor = UIColor.blackColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

    OCScanLog(@"viewDidLoad");
    [self buildChrome];
    [self checkCameraAndStart];
}

- (void)buildChrome {
    _viewfinder = [[UIView alloc] init];
    _viewfinder.translatesAutoresizingMaskIntoConstraints = NO;
    _viewfinder.userInteractionEnabled = NO;
    _viewfinder.layer.cornerRadius = 28.0;
    _viewfinder.layer.cornerCurve = kCACornerCurveContinuous;
    _viewfinder.layer.borderWidth = 3.0;
    _viewfinder.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.9].CGColor;
    [self.view addSubview:_viewfinder];

    _captionPill = [[UIView alloc] init];
    _captionPill.translatesAutoresizingMaskIntoConstraints = NO;
    _captionPill.userInteractionEnabled = NO;
    _captionPill.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.62];
    _captionPill.layer.cornerRadius = 18.0;
    _captionPill.layer.cornerCurve = kCACornerCurveContinuous;
    _captionTitle = [[UILabel alloc] init];
    _captionTitle.text = @"Point your camera at the QR code";
    _captionTitle.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    _captionTitle.textColor = UIColor.whiteColor;
    _captionTitle.textAlignment = NSTextAlignmentCenter;
    UILabel *cs = [[UILabel alloc] init];
    cs.text = @"Run opencode pair --remote on your computer to show it.";
    cs.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
    cs.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.8];
    cs.textAlignment = NSTextAlignmentCenter;
    cs.numberOfLines = 0;
    UIStackView *cStack = [[UIStackView alloc] initWithArrangedSubviews:@[_captionTitle, cs]];
    cStack.translatesAutoresizingMaskIntoConstraints = NO;
    cStack.axis = UILayoutConstraintAxisVertical;
    cStack.spacing = 6.0;
    [_captionPill addSubview:cStack];
    [self.view addSubview:_captionPill];

    UIVisualEffectView *closeGlass = OCMakeGlassCircle(44.0, YES);
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    [closeBtn setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:icCfg] forState:UIControlStateNormal];
    closeBtn.tintColor = UIColor.whiteColor;
    [closeBtn addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [closeGlass.contentView addSubview:closeBtn];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    titleLbl.text = @"Scan Pairing Code";
    titleLbl.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    titleLbl.textColor = UIColor.whiteColor;

    UIVisualEffectView *pasteGlass = OCMakeGlassCapsule(0.0, YES);
    UIButton *pasteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    pasteBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIButtonConfiguration *pc = [UIButtonConfiguration plainButtonConfiguration];
    pc.title = @"Paste";
    pc.baseForegroundColor = UIColor.whiteColor;
    pc.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
    pc.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
        return d;
    };
    pasteBtn.configuration = pc;
    [pasteBtn addTarget:self action:@selector(pasteFromClipboard) forControlEvents:UIControlEventTouchUpInside];
    [pasteGlass.contentView addSubview:pasteBtn];

    [self.view addSubview:closeGlass];
    [self.view addSubview:titleLbl];
    [self.view addSubview:pasteGlass];

    _fallbackStack = [[UIStackView alloc] init];
    _fallbackStack.translatesAutoresizingMaskIntoConstraints = NO;
    _fallbackStack.axis = UILayoutConstraintAxisVertical;
    _fallbackStack.alignment = UIStackViewAlignmentCenter;
    _fallbackStack.spacing = 12.0;
    _fallbackStack.hidden = YES;
    UIImageView *camIc = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"camera.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:36 weight:UIImageSymbolWeightRegular]]];
    camIc.tintColor = [UIColor.whiteColor colorWithAlphaComponent:0.75];
    _fallbackTitle = [[UILabel alloc] init];
    _fallbackTitle.font = [UIFont systemFontOfSize:18.0 weight:UIFontWeightSemibold];
    _fallbackTitle.textColor = UIColor.whiteColor;
    _fallbackMsg = [[UILabel alloc] init];
    _fallbackMsg.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
    _fallbackMsg.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.75];
    _fallbackMsg.textAlignment = NSTextAlignmentCenter;
    _fallbackMsg.numberOfLines = 0;

    _settingsBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *sc = [UIButtonConfiguration filledButtonConfiguration];
    sc.title = @"Open Settings";
    sc.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    sc.baseBackgroundColor = UIColor.whiteColor;
    sc.baseForegroundColor = UIColor.blackColor;
    sc.contentInsets = NSDirectionalEdgeInsetsMake(12, 24, 12, 24);
    _settingsBtn.configuration = sc;
    [_settingsBtn addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];

    [_fallbackStack addArrangedSubview:camIc];
    [_fallbackStack addArrangedSubview:_fallbackTitle];
    [_fallbackStack addArrangedSubview:_fallbackMsg];
    [_fallbackStack setCustomSpacing:20.0 afterView:_fallbackMsg];
    [_fallbackStack addArrangedSubview:_settingsBtn];
    [self.view addSubview:_fallbackStack];

    [NSLayoutConstraint activateConstraints:@[
        [closeGlass.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12.0],
        [closeGlass.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16.0],
        [closeBtn.topAnchor constraintEqualToAnchor:closeGlass.contentView.topAnchor],
        [closeBtn.bottomAnchor constraintEqualToAnchor:closeGlass.contentView.bottomAnchor],
        [closeBtn.leadingAnchor constraintEqualToAnchor:closeGlass.contentView.leadingAnchor],
        [closeBtn.trailingAnchor constraintEqualToAnchor:closeGlass.contentView.trailingAnchor],

        [titleLbl.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [titleLbl.centerYAnchor constraintEqualToAnchor:closeGlass.centerYAnchor],

        [pasteGlass.centerYAnchor constraintEqualToAnchor:closeGlass.centerYAnchor],
        [pasteGlass.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16.0],
        [pasteGlass.heightAnchor constraintEqualToConstant:40.0],
        [pasteBtn.topAnchor constraintEqualToAnchor:pasteGlass.contentView.topAnchor],
        [pasteBtn.bottomAnchor constraintEqualToAnchor:pasteGlass.contentView.bottomAnchor],
        [pasteBtn.leadingAnchor constraintEqualToAnchor:pasteGlass.contentView.leadingAnchor],
        [pasteBtn.trailingAnchor constraintEqualToAnchor:pasteGlass.contentView.trailingAnchor],

        [_viewfinder.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_viewfinder.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-20.0],
        [_viewfinder.widthAnchor constraintEqualToConstant:250.0],
        [_viewfinder.heightAnchor constraintEqualToConstant:250.0],

        [_captionPill.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24.0],
        [_captionPill.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24.0],
        [_captionPill.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-28.0],
        [cStack.topAnchor constraintEqualToAnchor:_captionPill.topAnchor constant:14.0],
        [cStack.bottomAnchor constraintEqualToAnchor:_captionPill.bottomAnchor constant:-14.0],
        [cStack.leadingAnchor constraintEqualToAnchor:_captionPill.leadingAnchor constant:20.0],
        [cStack.trailingAnchor constraintEqualToAnchor:_captionPill.trailingAnchor constant:-20.0],

        [_fallbackStack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_fallbackStack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32.0],
        [_fallbackStack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32.0],
    ]];
}

- (void)showFallbackTitle:(NSString *)title message:(NSString *)msg showSettings:(BOOL)showSettings {
    _viewfinder.hidden = YES;
    _captionPill.hidden = YES;
    _fallbackStack.hidden = NO;
    _fallbackTitle.text = title;
    _fallbackMsg.text = msg;
    _settingsBtn.hidden = !showSettings;
}

- (AVCaptureDevice *)bestBackCamera {
    NSArray<AVCaptureDeviceType> *types = @[
        AVCaptureDeviceTypeBuiltInTripleCamera,
        AVCaptureDeviceTypeBuiltInDualWideCamera,
        AVCaptureDeviceTypeBuiltInDualCamera,
        AVCaptureDeviceTypeBuiltInWideAngleCamera,
    ];
    AVCaptureDeviceDiscoverySession *disc = [AVCaptureDeviceDiscoverySession
        discoverySessionWithDeviceTypes:types mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionBack];
    return disc.devices.firstObject ?: [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
}

- (void)checkCameraAndStart {
    if (![self bestBackCamera]) {
        [self showFallbackTitle:@"No Camera Available"
                        message:@"Copy the link that opencode pair --remote prints on your computer, then tap Paste."
                   showSettings:NO];
        return;
    }
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    OCScanLog([NSString stringWithFormat:@"authStatus=%ld", (long)status]);
    if (status == AVAuthorizationStatusAuthorized) {
        [self configureAndStartCamera];
    } else if (status == AVAuthorizationStatusNotDetermined) {
        __weak typeof(self) ws = self;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                OCQRScannerViewController *ss = ws;
                if (!ss) return;
                if (granted) [ss configureAndStartCamera];
                else [ss showFallbackTitle:@"Camera Access Is Off" message:@"Allow camera access in Settings to scan the QR code, or tap Paste." showSettings:YES];
            });
        }];
    } else {
        [self showFallbackTitle:@"Camera Access Is Off" message:@"Allow camera access in Settings to scan the QR code, or tap Paste." showSettings:(status == AVAuthorizationStatusDenied)];
    }
}

- (void)configureAndStartCamera {
    if (_configured) { [self startSessionAsync]; return; }
    _configured = YES;
    _viewfinder.hidden = NO;
    _captionPill.hidden = NO;
    _fallbackStack.hidden = YES;

    AVCaptureDevice *device = [self bestBackCamera];
    OCScanLog([NSString stringWithFormat:@"device=%@", device.localizedName]);

    // Configure synchronously on main thread (matching Apple & PairingScanner.swift),
    // then call startRunning on the serial capture queue.
    _session = [[AVCaptureSession alloc] init];
    if ([_session canSetSessionPreset:AVCaptureSessionPresetHigh]) {
        _session.sessionPreset = AVCaptureSessionPresetHigh;
    }
    NSError *err = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&err];
    if (!input || ![_session canAddInput:input]) {
        OCScanLog([NSString stringWithFormat:@"input_err=%@", err.localizedDescription]);
        [self showFallbackTitle:@"Camera Unavailable" message:(err.localizedDescription ?: @"Could not open camera.") showSettings:NO];
        return;
    }
    [_session addInput:input];

    if ([device lockForConfiguration:nil]) {
        if ([device isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]) {
            device.focusMode = AVCaptureFocusModeContinuousAutoFocus;
        }
        [device unlockForConfiguration];
    }

    // 1. Primary: Vision VNDetectBarcodesRequest over AVCaptureVideoDataOutput
    _videoOutput = [[AVCaptureVideoDataOutput alloc] init];
    _videoOutput.alwaysDiscardsLateVideoFrames = YES;
    _videoOutput.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) };
    if ([_session canAddOutput:_videoOutput]) {
        [_session addOutput:_videoOutput];
        [_videoOutput setSampleBufferDelegate:self queue:_visionQueue];
        OCScanLog(@"added videoOutput (Vision)");
    }

    // 2. Secondary: AVCaptureMetadataOutput (if supported alongside video output)
    _metadataOutput = [[AVCaptureMetadataOutput alloc] init];
    if ([_session canAddOutput:_metadataOutput]) {
        [_session addOutput:_metadataOutput];
        NSArray<AVMetadataObjectType> *avail = _metadataOutput.availableMetadataObjectTypes;
        OCScanLog([NSString stringWithFormat:@"added metadataOutput avail=%@", avail]);
        if ([avail containsObject:AVMetadataObjectTypeQRCode]) {
            [_metadataOutput setMetadataObjectsDelegate:self queue:dispatch_get_main_queue()];
            _metadataOutput.metadataObjectTypes = @[AVMetadataObjectTypeQRCode];
        }
    }

    _preview = [AVCaptureVideoPreviewLayer layerWithSession:_session];
    _preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _preview.frame = self.view.bounds;
    [self.view.layer insertSublayer:_preview atIndex:0];

    [self startSessionAsync];
}

- (void)startSessionAsync {
    AVCaptureSession *s = _session;
    if (!s) return;
    dispatch_async(_captureQueue, ^{
        if (!s.isRunning) {
            [s startRunning];
            OCScanLog([NSString stringWithFormat:@"session started running=%d", s.isRunning]);
        }
    });
}

- (void)stopSessionAsync {
    AVCaptureSession *s = _session;
    if (!s) return;
    dispatch_async(_captureQueue, ^{
        if (s.isRunning) [s stopRunning];
    });
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _preview.frame = self.view.bounds;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_configured) [self startSessionAsync];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopSessionAsync];
}

- (void)deliverCode:(NSString *)val source:(NSString *)src {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_delivered || val.length == 0) return;
        self->_delivered = YES;
        OCScanLog([NSString stringWithFormat:@"detected source=%@ len=%lu", src, (unsigned long)val.length]);
        self->_captionTitle.text = @"Pairing…";
        self->_viewfinder.layer.borderColor = UIColor.systemGreenColor.CGColor;
        [self stopSessionAsync];
        [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
        [self dismissViewControllerAnimated:YES completion:^{
            if (self.onScan) self.onScan(val);
        }];
    });
}

// Vision path (runs on _visionQueue)
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    (void)output; (void)connection;
    if (_delivered || _visionBusy) return;
    _frameCount += 1;
    if (_frameCount == 1) OCScanLog(@"first_video_frame");
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _lastVisionTime < 0.14) return;
    _lastVisionTime = now;

    CVPixelBufferRef pb = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pb) return;
    _visionBusy = YES;
    VNDetectBarcodesRequest *req = [[VNDetectBarcodesRequest alloc] init];
    req.symbologies = @[VNBarcodeSymbologyQR];
    NSError *err = nil;
    // Camera buffer on portrait iPhone is right-rotated; try kCGImagePropertyOrientationRight first.
    if ([_seqHandler performRequests:@[req] onCVPixelBuffer:pb orientation:kCGImagePropertyOrientationRight error:&err]) {
        for (VNBarcodeObservation *obs in req.results) {
            if (obs.payloadStringValue.length > 0) {
                [self deliverCode:obs.payloadStringValue source:@"vision"];
                _visionBusy = NO;
                return;
            }
        }
    }
    _visionBusy = NO;
}

// AVFoundation metadata path (main thread)
- (void)metadataOutput:(AVCaptureMetadataOutput *)output didOutputMetadataObjects:(NSArray<__kindof AVMetadataObject *> *)metadataObjects fromConnection:(AVCaptureConnection *)connection {
    (void)output; (void)connection;
    if (_delivered) return;
    for (AVMetadataObject *raw in metadataObjects) {
        if (![raw isKindOfClass:AVMetadataMachineReadableCodeObject.class]) continue;
        NSString *val = ((AVMetadataMachineReadableCodeObject *)raw).stringValue;
        if (val.length > 0) {
            [self deliverCode:val source:@"metadata"];
            return;
        }
    }
}

- (void)pasteFromClipboard {
    NSString *s = UIPasteboard.generalPasteboard.string;
    if (s.length == 0) return;
    [self deliverCode:s source:@"paste"];
}

- (void)openSettings {
    NSURL *u = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
}

- (void)close {
    [self stopSessionAsync];
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end