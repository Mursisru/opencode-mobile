#import "OCResonanceView.h"
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <math.h>
#import "BloodApp.h"

static const float kPitchPt = 6.0f; // MU / 3 = 18 / 3

@implementation OCResonanceView {
    uint64_t _sim;
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLComputePipelineState> _compute;
    id<MTLRenderPipelineState> _render;
    id<MTLBuffer> _cells;
    uint32_t _cols;
    uint32_t _rows;
    CADisplayLink *_link;
    CFTimeInterval _lastTime;
    BOOL _suspended;
    BOOL _touchDown;
    CGPoint _lastComb;
    CFTimeInterval _lastCombTime;
    CGFloat _dragDist;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.opaque = YES;
    self.backgroundColor = UIColor.systemBackgroundColor;

    _sim = blood_resonance_open();

    CAMetalLayer *ml = (CAMetalLayer *)self.layer;
    ml.opaque = YES;
    ml.pixelFormat = MTLPixelFormatBGRA8Unorm;
    ml.framebufferOnly = YES;

    _device = MTLCreateSystemDefaultDevice();
    if (_device) {
        ml.device = _device;
        _queue = [_device newCommandQueue];
        id<MTLLibrary> lib = [_device newDefaultLibrary];
        id<MTLFunction> kf = [lib newFunctionWithName:@"resonanceCells"];
        id<MTLFunction> vf = [lib newFunctionWithName:@"resonanceVertex"];
        id<MTLFunction> ff = [lib newFunctionWithName:@"resonanceFragment"];
        NSError *err = nil;
        if (kf) _compute = [_device newComputePipelineStateWithFunction:kf error:&err];
        if (err) NSLog(@"OCResonanceView compute err: %@", err);
        if (vf && ff) {
            MTLRenderPipelineDescriptor *desc = [[MTLRenderPipelineDescriptor alloc] init];
            desc.vertexFunction = vf;
            desc.fragmentFunction = ff;
            desc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
            _render = [_device newRenderPipelineStateWithDescriptor:desc error:&err];
            if (err) NSLog(@"OCResonanceView render err: %@", err);
        }
    }

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(willResign) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(didBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)dealloc {
    [_link invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_sim) blood_resonance_close(_sim);
}

- (void)setPhase:(uint32_t)phase {
    _phase = phase;
    if (_sim) blood_resonance_set_phase(_sim, phase);
}

- (void)handleTouchBeganAt:(CGPoint)pt {
    if (!_sim) return;
    _touchDown = YES;
    _lastComb = pt;
    _lastCombTime = CACurrentMediaTime();
    _dragDist = 0;
    blood_resonance_touch(_sim, 0, (float)pt.x, (float)pt.y, 0, 0, 0.5f);
}

- (void)handleTouchMovedTo:(CGPoint)pt {
    if (!_sim || !_touchDown) return;
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat dx = pt.x - _lastComb.x, dy = pt.y - _lastComb.y;
    CGFloat dist = hypot(dx, dy);
    if (dist < 11.0) {
        blood_resonance_touch(_sim, 1, (float)pt.x, (float)pt.y, 0, 0, 0);
        return;
    }
    _dragDist += dist;
    double elapsed = fmax(now - _lastCombTime, 1.0 / 240.0);
    float strength = (float)fmin(fmax((dist / elapsed) / 420.0, 0.5), 1.0);
    float ang = (float)atan2(dy, dx);
    float mx = (float)((pt.x + _lastComb.x) * 0.5);
    float my = (float)((pt.y + _lastComb.y) * 0.5);
    blood_resonance_touch(_sim, 1, mx, my, cosf(2.0f * ang), sinf(2.0f * ang), strength);
    _lastComb = pt;
    _lastCombTime = now;
}

- (void)handleTouchEndedAt:(CGPoint)pt {
    if (!_sim || !_touchDown) return;
    _touchDown = NO;
    blood_resonance_touch(_sim, 2, (float)pt.x, (float)pt.y, 0, 0, _dragDist > 20.0 ? 1.0f : 0.75f);
}

- (void)willResign {
    _suspended = YES;
    _link.paused = YES;
}

- (void)didBecomeActive {
    _suspended = NO;
    _lastTime = 0;
    if (self.window) _link.paused = NO;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_link invalidate];
    _link = nil;
    _lastTime = 0;
    if (!self.window || !_compute || !_render) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(render:)];
    _link.preferredFrameRateRange = CAFrameRateRangeMake(30, 120, 60);
    _link.paused = _suspended;
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CAMetalLayer *ml = (CAMetalLayer *)self.layer;
    CGFloat sc = self.window.screen.scale ?: 3.0;
    ml.contentsScale = sc;
    CGSize sz = CGSizeMake(floor(self.bounds.size.width * sc), floor(self.bounds.size.height * sc));
    if (sz.width >= 1 && sz.height >= 1 && !CGSizeEqualToSize(ml.drawableSize, sz)) {
        ml.drawableSize = sz;
    }
}

- (void)ensureCellsCols:(uint32_t)cols rows:(uint32_t)rows {
    if (_cells && _cols == cols && _rows == rows) return;
    NSUInteger bytes = (NSUInteger)cols * (NSUInteger)rows * 32u; // ResonanceCell = 2 x float4
    if (bytes == 0) return;
    _cells = [_device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    if (_cells) memset(_cells.contents, 0, bytes);
    _cols = cols;
    _rows = rows;
}

- (void)render:(CADisplayLink *)link {
    (void)link;
    if (_suspended || !_sim || !_compute || !_render) return;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w < 1 || h < 1) return;
    CGFloat sc = self.window.screen.scale ?: 3.0;
    uint32_t cols = (uint32_t)ceilf((float)w / kPitchPt) + 2;
    uint32_t rows = (uint32_t)ceilf((float)h / kPitchPt) + 2;
    [self ensureCellsCols:cols rows:rows];
    if (!_cells) return;

    CAMetalLayer *ml = (CAMetalLayer *)self.layer;
    id<CAMetalDrawable> drawable = [ml nextDrawable];
    if (!drawable) return;

    CFTimeInterval now = CACurrentMediaTime();
    float dt = _lastTime > 0 ? (float)fmin(0.05, now - _lastTime) : (1.0f / 60.0f);
    _lastTime = now;

    bool dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    bool hc = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    bool reduced = UIAccessibilityIsReduceMotionEnabled();
    float safeTop = (float)(self.window.safeAreaInsets.top ?: 54.0);
    float maskBot = _maskBottomPt > 120.0 ? (float)_maskBottomPt : (float)(h * 0.56);

    float uniforms[156] = { 0 };
    if (blood_resonance_step(_sim, dt, (float)w, (float)h, (float)sc, safeTop, maskBot, dark, hc, reduced, cols, rows, uniforms, 156) != 156) {
        return;
    }

    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    id<MTLComputeCommandEncoder> ce = [cb computeCommandEncoder];
    [ce setComputePipelineState:_compute];
    [ce setBytes:uniforms length:sizeof(uniforms) atIndex:0];
    [ce setBuffer:_cells offset:0 atIndex:1];
    NSUInteger tw = _compute.threadExecutionWidth;
    NSUInteger th = MIN(8u, MAX(1u, _compute.maxTotalThreadsPerThreadgroup / tw));
    [ce dispatchThreadgroups:MTLSizeMake((cols + tw - 1) / tw, (rows + th - 1) / th, 1)
       threadsPerThreadgroup:MTLSizeMake(tw, th, 1)];
    [ce endEncoding];

    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = drawable.texture;
    rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;

    id<MTLRenderCommandEncoder> re = [cb renderCommandEncoderWithDescriptor:rp];
    [re setRenderPipelineState:_render];
    [re setFragmentBytes:uniforms length:sizeof(uniforms) atIndex:0];
    [re setFragmentBuffer:_cells offset:0 atIndex:1];
    [re drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [re endEncoding];

    [cb presentDrawable:drawable];
    [cb commit];
}
@end