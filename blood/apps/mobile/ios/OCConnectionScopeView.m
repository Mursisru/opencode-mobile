#import "OCConnectionScopeView.h"
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <math.h>
#import <simd/simd.h>

typedef struct {
    simd_float4 grid;
    simd_float4 origin;
    simd_float4 state;
    simd_float4 window;
    simd_float4 main;
    simd_float4 mainCore;
    simd_float4 alert;
    simd_float4 alertCore;
} OCConnScopeUniforms;

static const float kScopePitchPt = 5.5f;

static float ecgSample(float u) {
    // u in [0, 1): classic P-QRS-T heartbeat centered near 0.55
    float p = 0.14f * expf(-powf((u - 0.36f) / 0.032f, 2.0f));
    float q = -0.18f * expf(-powf((u - 0.49f) / 0.012f, 2.0f));
    float r = 0.88f * expf(-powf((u - 0.52f) / 0.014f, 2.0f));
    float s = -0.32f * expf(-powf((u - 0.555f) / 0.014f, 2.0f));
    float t = 0.24f * expf(-powf((u - 0.66f) / 0.038f, 2.0f));
    return p + q + r + s + t;
}

@implementation OCConnectionScopeView {
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipe;
    id<MTLBuffer> _field;
    uint32_t _cols;
    uint32_t _rows;
    CADisplayLink *_link;
    CFTimeInterval _startTime;
    BOOL _suspended;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.layer.cornerRadius = 14.0;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;

    CAMetalLayer *ml = (CAMetalLayer *)self.layer;
    ml.opaque = NO;
    ml.pixelFormat = MTLPixelFormatBGRA8Unorm;
    ml.framebufferOnly = YES;

    _device = MTLCreateSystemDefaultDevice();
    if (_device) {
        ml.device = _device;
        _queue = [_device newCommandQueue];
        id<MTLLibrary> lib = [_device newDefaultLibrary];
        id<MTLFunction> vf = [lib newFunctionWithName:@"resonanceVertex"];
        id<MTLFunction> ff = [lib newFunctionWithName:@"connectionScopeFragment"];
        if (vf && ff) {
            MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor alloc] init];
            d.vertexFunction = vf;
            d.fragmentFunction = ff;
            d.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
            d.colorAttachments[0].blendingEnabled = YES;
            d.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
            d.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
            d.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
            d.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
            _pipe = [_device newRenderPipelineStateWithDescriptor:d error:nil];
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
}

- (void)willResign {
    _suspended = YES;
    _link.paused = YES;
}

- (void)didBecomeActive {
    _suspended = NO;
    if (self.window) _link.paused = NO;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_link invalidate];
    _link = nil;
    if (!self.window || !_pipe) return;
    _startTime = CACurrentMediaTime();
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(render:)];
    _link.preferredFrameRateRange = CAFrameRateRangeMake(20, 60, 30);
    _link.paused = _suspended;
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CAMetalLayer *ml = (CAMetalLayer *)self.layer;
    CGFloat sc = self.window.screen.scale ?: 3.0;
    ml.contentsScale = sc;
    CGSize sz = CGSizeMake(floor(self.bounds.size.width * sc), floor(self.bounds.size.height * sc));
    if (sz.width >= 1 && sz.height >= 1 && !CGSizeEqualToSize(ml.drawableSize, sz)) ml.drawableSize = sz;
}

- (void)render:(CADisplayLink *)link {
    (void)link;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (_suspended || w < 8 || h < 8 || !_pipe) return;
    CGFloat sc = self.window.screen.scale ?: 3.0;
    float pitchPx = kScopePitchPt * (float)sc;
    uint32_t cols = MAX(4u, (uint32_t)floorf((float)w / kScopePitchPt));
    uint32_t rows = MAX(4u, (uint32_t)floorf((float)h / kScopePitchPt));
    if (!_field || _cols != cols || _rows != rows) {
        _field = [_device newBufferWithLength:(NSUInteger)cols * rows * sizeof(simd_float4) options:MTLResourceStorageModeShared];
        _cols = cols; _rows = rows;
    }
    if (!_field) return;
    id<CAMetalDrawable> drawable = [(CAMetalLayer *)self.layer nextDrawable];
    if (!drawable) return;

    float t = (float)(CACurrentMediaTime() - _startTime);
    float period = 2.6f;
    float head = fmodf(t * 0.42f + 0.25f, 1.0f);
    BOOL isAlert = (_mode == 2);
    BOOL isReconn = (_mode == 1);
    float midRow = (float)(rows - 1) * 0.56f;
    float amp = (float)rows * 0.44f;

    simd_float4 *cells = (simd_float4 *)_field.contents;
    memset(cells, 0, (NSUInteger)cols * rows * sizeof(simd_float4));
    for (uint32_t c = 0; c < cols; c++) {
        float x = (float)c / (float)MAX(1u, cols - 1);
        float age = head - x;
        if (age < 0.0f) age += 1.0f;
        // Blank sweep gap just ahead of the pen (age near 1.0)
        if (age > 0.90f) continue;
        float trail = expf(-age * 1.15f);
        float fresh = expf(-age * 10.0f);
        float yVal = 0.0f;
        if (_mode == 0) {
            float beatU = fmodf(x * 1.45f, 1.0f);
            yVal = ecgSample(beatU);
        } else if (isReconn) {
            yVal = 0.08f * sinf(x * 18.0f + t * 5.0f);
        }
        (void)period;
        float cy = midRow - yVal * amp;
        for (uint32_t r = 0; r < rows; r++) {
            float dy = fabsf((float)r - cy);
            if (dy > 1.65f) continue;
            float wDot = expf(-dy * dy * 2.1f) * (0.48f + 0.72f * trail);
            simd_float4 v = cells[r * cols + c];
            if (isAlert) v.x = fmaxf(v.x, wDot);
            else v.y = fmaxf(v.y, wDot);
            v.z = fmaxf(v.z, fresh * expf(-dy * dy * 1.8f));
            cells[r * cols + c] = v;
        }
    }

    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    float ox = ((float)w * (float)sc - (float)cols * pitchPx) * 0.5f;
    float oy = ((float)h * (float)sc - (float)rows * pitchPx) * 0.5f;
    OCConnScopeUniforms u = {0};
    u.grid = simd_make_float4(pitchPx, (float)cols, (float)rows, (float)sc);
    u.origin = simd_make_float4(ox, oy, (float)w, (float)h);
    u.state = simd_make_float4(dark ? 1.0f : 0.0f, 1.0f, 0.0f, 0.0f);
    u.window = simd_make_float4(6.0f, 18.0f, 6.0f, 14.0f);
    if (isReconn) {
        u.main = simd_make_float4(1.0f, 0.68f, 0.20f, 1.0f);
        u.mainCore = simd_make_float4(1.0f, 0.92f, 0.70f, 1.0f);
    } else {
        // Signature OpenCode green heartbeat
        u.main = simd_make_float4(0.24f, 0.86f, 0.46f, 1.0f);
        u.mainCore = simd_make_float4(0.84f, 1.0f, 0.88f, 1.0f);
    }
    u.alert = simd_make_float4(0.96f, 0.30f, 0.24f, 1.0f);
    u.alertCore = simd_make_float4(1.0f, 0.80f, 0.76f, 1.0f);

    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = drawable.texture;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].clearColor = dark ? MTLClearColorMake(0.055, 0.055, 0.06, 1.0) : MTLClearColorMake(0.93, 0.93, 0.94, 1.0);
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> re = [cb renderCommandEncoderWithDescriptor:rp];
    [re setRenderPipelineState:_pipe];
    [re setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [re setFragmentBuffer:_field offset:0 atIndex:1];
    [re drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [re endEncoding];
    [cb presentDrawable:drawable];
    [cb commit];
}
@end