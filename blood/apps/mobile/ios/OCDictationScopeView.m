#import "OCDictationScopeView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <Metal/Metal.h>
#import <simd/simd.h>

// Keep the field layout in lockstep with DotScopeShaders.metal.
typedef struct {
    simd_float4 grid, origin, state, window, glow;
    simd_float4 you, youCore, agent, agentCore, bar, shape;
} DotScopeUniforms;

typedef struct {
    uint32_t columns, rows, samples, subsamples, offset, reset;
    float headKeep, tailKeep, tailBrightness;
} DotScopeBeamUniforms;

enum { kHistory = 512, kSubsamples = 3 };
static const float tau = 2 * M_PI;
static const float tick = 1.0f / 240;

typedef struct {
    float level, reservoir, energy, kick, kickVelocity, bands[16];
    float envelope, amplitude, velocity, follower, spring, springVelocity, body, glow;
    simd_float4 phases;
    float history[kHistory][5];
    int head;
} Trace;

static float smooth(float start, float end, float x) {
    float t = fminf(1, fmaxf(0, (x - start) / (end - start)));
    return t * t * (3 - 2 * t);
}

static float follow(float value, float target, float attack, float release) {
    return value + (target - value) * (1 - expf(-tick / (target > value ? attack : release)));
}

static void spring(float *value, float *speed, float target, float hz, float damping, float force) {
    float w = tau * hz;
    *speed += (w * w * (target - *value) - 2 * damping * w * *speed + force) * tick;
    *value += *speed * tick;
}

// DotScopeSimulation's dictation path. Store four moving harmonics alongside
// the speech envelope so the two traces propagate from opposite ends.
static void advance(Trace *t, float raw, float time, float live) {
    float previous = t->level;
    t->level = follow(previous, raw, 0.035, 0.095);
    float rise = fmaxf(0, (t->level - previous) / tick);
    t->reservoir += (1.75 * t->level * t->level - t->reservoir / 1.8) * tick;
    t->energy = 1 - expf(-t->reservoir * 1.45);
    spring(&t->kick, &t->kickVelocity, 0, 1.3, 0.22, 15 * rise + 2.2 * t->level);
    t->envelope = follow(t->envelope, t->level, 0.022, 0.15);
    spring(&t->amplitude, &t->velocity, t->envelope, 6.5, 0.52, 0);
    t->follower = follow(t->follower, t->level, 0.045, 0.13);
    spring(&t->spring, &t->springVelocity, t->follower, 3.6, 0.5, 0);
    t->body = follow(t->body, t->level, 0.15, 0.7);
    float swell = 0.8 * fmaxf(0, t->spring - 0.25) + 0.04 * fmaxf(-0.5, t->kick);
    t->glow = fminf(1.15, fmaxf(0, swell) + 0.42 * t->body + 0.2 * t->energy) * live;

    simd_float4 groups = {0};
    for (int j = 0; j < 16; j++) {
        float band = raw * (0.55 + 0.45 * sinf(j * 0.9 + time * 7 + sinf(time * 3.1 + j)));
        t->bands[j] = follow(t->bands[j], band, 0.025, 0.14);
        groups[j / 4] += t->bands[j] / 4;
    }
    const simd_float4 speeds = {0.8, 1.25, 1.85, 2.6}, base = {0.55, 0.42, 0.3, 0.2};
    float mean = simd_reduce_add(groups) / 4, go = 0.6 + 1.1 * fminf(1, t->envelope * 1.6);
    float *frame = t->history[t->head];
    frame[0] = fmaxf(0, t->amplitude) * live;
    for (int c = 0; c < 4; c++) {
        t->phases[c] = fmodf(t->phases[c] + tick * tau * speeds[c] * go, tau);
        frame[c + 1] = frame[0] * base[c] * (0.35 + 0.65 * fminf(2, groups[c] / (mean + 0.06)));
    }
    t->head = (t->head + 1) % kHistory;
}

static void buildTrace(const Trace *t, int side, DotScopeUniforms u, float carrier,
                       int count, float *ys, float *brightness, float *previous, float *speeds, BOOL reset) {
    const simd_float4 spatial = {3.3, 5.7, 9.1, 13.7};
    float mid = (u.grid.z - 1) / 2, half = mid - 0.55, width = u.origin.z;
    float rest = (0.55 + 0.35 * u.glow.z) * (0.4 + 0.6 * u.state.x);
    for (int s = 0; s < count; s++) {
        float x = (u.origin.x + (s / (float)kSubsamples + 0.5) * u.grid.x) / u.grid.w;
        float own = side ? width - x : x;
        float ends = fminf(smooth(0, 46, x - u.window.x), smooth(0, 46, width - x - u.window.z));
        float reach = 1 - 0.8 * smooth(100, width - 16, own);
        float delay = fminf(kHistory - 2, fmaxf(0, own - 50) / (430 * tick));
        int i = (t->head + kHistory - 1 - (int)delay) % kHistory;
        float mix = delay - floorf(delay), spread = 0;
        const float *a = t->history[i], *b = t->history[(i + kHistory - 1) % kHistory];
        float amp = a[0] + (b[0] - a[0]) * mix;
        for (int c = 0; c < 4; c++) {
            float band = a[c + 1] + (b[c + 1] - a[c + 1]) * mix;
            spread += band * sinf(tau * spatial[c] * own / width - t->phases[c]);
        }
        float helix = (rest + half * 0.55 * amp * reach) * sinf(tau * 2.2 * x / width - carrier);
        ys[s] = mid + (side ? half : -half) * tanhf(helix / half + 0.7 * spread * reach) * ends;
        brightness[s] = (0.3 + 0.7 * fminf(1, amp * 1.8)) * (1 - 0.7 * smooth(110, width - 6, own)) * (0.45 + 0.55 * ends);
        if (!reset) speeds[s] += (fabsf(ys[s] - previous[s]) / (2 * tick) - speeds[s]) * (1 - expf(-2 * tick / 0.05));
        previous[s] = ys[s];
    }
    for (int s = 0; s < count; s++) {
        float slope = (ys[MIN(count - 1, s + 1)] - ys[MAX(0, s - 1)]) * (float)kSubsamples / 2;
        brightness[s] *= 0.45 + 0.55 / sqrtf((1 + speeds[s] / 22) * (1 + 0.22 * slope * slope));
    }
}

enum { kScopeHistory = 96, kScopeRows = 7 }; // odd rows so center baseline sits on a single dot row

@implementation OCDictationScopeView {
    CADisplayLink *_link;
    CAMetalLayer *_metal;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipeline;
    id<MTLComputePipelineState> _beam;
    id<MTLBuffer> _heads, _tails, _field;
    NSMutableData *_motion;
    NSMutableArray<id<MTLBuffer>> *_availableTraces;
    CFTimeInterval _lastHeard;
    Trace _voices[2];
    float _carrier, _live, _level, _remainder;
    float _history[kScopeHistory];
    float _phosphor[160 * kScopeRows];
    int _head;
    float _smoothed;
    float _phase;
    BOOL _active;
    BOOL _backgrounded;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(appWillResign) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(appDidBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [nc addObserver:self selector:@selector(syncLink) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class, UITraitDisplayScale.class]
                     withHandler:^(__kindof OCDictationScopeView *view, UITraitCollection *previous) {
        [view setNeedsLayout];
        [view setNeedsDisplay];
    }];
    return self;
}

- (void)prepareMetal {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) return;
    id<MTLLibrary> library = [device newDefaultLibrary];
    MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
    descriptor.vertexFunction = [library newFunctionWithName:@"dotScopeVertex"];
    descriptor.fragmentFunction = [library newFunctionWithName:@"dotScopeFragment"];
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    _pipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:nil];
    _beam = [device newComputePipelineStateWithFunction:[library newFunctionWithName:@"dotScopeBeam"] error:nil];
    _queue = [device newCommandQueue];
    _availableTraces = [NSMutableArray array];
    // Keep the backing layer available for drawRect on devices without Metal.
    _metal = [CAMetalLayer layer];
    _metal.opaque = NO;
    _metal.device = device;
    _metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    _metal.framebufferOnly = YES;
    [self.layer addSublayer:_metal];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_metal || CGRectIsEmpty(self.bounds)) return;
    CGFloat scale = self.traitCollection.displayScale;
    _metal.frame = self.bounds;
    if (_metal.contentsScale != scale) _field = nil;
    _metal.contentsScale = scale;
    CGSize pixels = CGSizeMake(round(self.bounds.size.width * scale), round(self.bounds.size.height * scale));
    if (!CGSizeEqualToSize(_metal.drawableSize, pixels)) {
        _metal.drawableSize = pixels;
        _field = nil;
    }
    if (!_link) [self render:0];
}

- (void)render:(float)dt {
    if (!_active || _backgrounded || !self.window || !_pipeline || !_beam || _metal.frame.size.width < 12) return;
    CGSize pixels = _metal.drawableSize;
    float scale = _metal.contentsScale, pitch = fmaxf(3, roundf(3.5 * scale));
    uint32_t cols = MAX(1, (int)floor(pixels.width / pitch));
    uint32_t rows = MAX(5, (int)floor(pixels.height / pitch) - 1);
    if (rows % 2 == 0) rows--;
    uint32_t samples = (cols - 1) * kSubsamples + 1;
    BOOL reset = !_field;
    if (reset) {
        id<MTLDevice> device = _metal.device;
        _heads = [device newBufferWithLength:cols * rows * sizeof(simd_float2) options:MTLResourceStorageModePrivate];
        _tails = [device newBufferWithLength:cols * rows * sizeof(simd_float2) options:MTLResourceStorageModePrivate];
        _field = [device newBufferWithLength:cols * rows * sizeof(simd_float4) options:MTLResourceStorageModePrivate];
        _motion = [NSMutableData dataWithLength:4 * samples * sizeof(float)];
    }
    if (!_heads || !_tails || !_field) return;
    id<CAMetalDrawable> drawable = [_metal nextDrawable];
    if (!drawable) return;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    float w = pixels.width / scale, h = pixels.height / scale;
    simd_float4 pearl = dark ? simd_make_float4(0.86, 0.83, 0.77, 1) : simd_make_float4(0.62, 0.53, 0.40, 1);
    simd_float4 core = dark ? simd_make_float4(0.98, 0.96, 0.92, 1) : simd_make_float4(0.47, 0.38, 0.26, 1);
    DotScopeUniforms u = {
        .grid = {pitch, cols, rows, scale},
        .origin = {floorf((pixels.width - cols * pitch) / 2), floorf((pixels.height - rows * pitch) / 2), w, h},
        .window = {_holding ? 84 : 52, 24, _holding ? 108 : 100, 0},
        .you = pearl, .youCore = core, .agent = pearl, .agentCore = core,
        .bar = {0, w, 0, 0}, .shape = {h / 2, 0, 0, 0},
    };

    // Advance at 240 Hz and light every other step, independent of display rate.
    // Recycle each trace only after the GPU has finished reading it.
    _remainder += dt;
    int steps = (int)floorf(_remainder / (2 * tick));
    _remainder -= steps * 2 * tick;
    int count = MAX(1, steps);
    NSUInteger length = count * 4 * samples * sizeof(float);
    NSMutableArray *pool = _availableTraces;
    id<MTLBuffer> traces = pool.lastObject;
    [pool removeLastObject];
    if (traces.length < length) {
        traces = [_metal.device newBufferWithLength:length options:MTLResourceStorageModeShared];
    }
    if (!traces) return;
    id<MTLCommandBuffer> commands = [_queue commandBuffer];
    [commands addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (pool.count < 3) [pool addObject:traces]; });
    }];
    id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
    [compute setComputePipelineState:_beam];
    [compute setBuffer:_heads offset:0 atIndex:0];
    [compute setBuffer:_tails offset:0 atIndex:1];
    [compute setBuffer:_field offset:0 atIndex:2];
    [compute setBuffer:traces offset:0 atIndex:3];
    float *previous = _motion.mutableBytes;
    for (int n = 0; n < count; n++) {
        for (int j = 0; j < 2 && steps && !still; j++) {
            _live = follow(_live, 1, 0.55, 0.55);
            advance(&_voices[0], _level, _phase, _live);
            advance(&_voices[1], _level * 0.85, _phase, _live);
            float energy = fmaxf(_voices[0].energy, _voices[1].energy);
            _carrier = fmodf(_carrier + tick * tau * (0.14 + 0.22 * energy), tau);
            _phase += tick;
        }
        float live = still ? 1 : _live;
        u.state = simd_make_float4(live, dark, 1, 1);
        u.glow = simd_make_float4(_voices[0].glow, _voices[1].glow, still ? 0 : 0.5 + 0.5 * sinf(_phase * tau / 5.5), live);
        uint32_t offset = n * 4 * samples;
        float *frame = (float *)traces.contents + offset;
        for (int k = 0; k < 2; k++) {
            buildTrace(&_voices[k], k, u, _carrier, samples, frame + k * samples, frame + (2 + k) * samples,
                       previous + k * samples, previous + (2 + k) * samples, reset && n == 0);
        }
        DotScopeBeamUniforms beam = {cols, rows, samples, kSubsamples, offset, reset && n == 0,
                                     expf(-2 * tick / 0.15), expf(-2 * tick / 0.6), 0.55};
        [compute setBytes:&beam length:sizeof(beam) atIndex:4];
        [compute dispatchThreads:MTLSizeMake(cols * rows, 1, 1)
           threadsPerThreadgroup:MTLSizeMake(_beam.threadExecutionWidth, 1, 1)];
    }
    [compute endEncoding];

    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
    [encoder setRenderPipelineState:_pipeline];
    [encoder setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [encoder setFragmentBuffer:_field offset:0 atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [commands presentDrawable:drawable];
    [commands commit];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_link invalidate];
    _link = nil;
}

- (void)appWillResign { _backgrounded = YES; [self syncLink]; }
- (void)appDidBecomeActive { _backgrounded = NO; [self syncLink]; }

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self syncLink];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    if (!hidden && !_active && !_metal) [self prepareMetal];
    _active = !hidden;
    [self syncLink];
    if (!hidden) [self setNeedsLayout];
}

- (void)reset {
    memset(_history, 0, sizeof(_history));
    memset(_phosphor, 0, sizeof(_phosphor));
    _head = 0;
    _smoothed = 0.0f;
    _phase = _live = _level = _carrier = _remainder = 0;
    _field = nil;
    _voices[0] = (Trace){.phases = {0.1, 1.7, 3.3, 4.6}};
    _voices[1] = (Trace){.phases = {2.4, 0.6, 5.1, 1.9}};
    [self setNeedsDisplay];
}

- (void)pushLevel:(CGFloat)level {
    float clamped = (float)fmin(1.0, fmax(0.0, level));
    _level = clamped;
    if (_level > 0.02) _lastHeard = CACurrentMediaTime();
    // Fast attack, gentle release matching natural speech syllabic envelope.
    float alpha = clamped > _smoothed ? 0.45f : 0.16f;
    _smoothed += (clamped - _smoothed) * alpha;
}

- (void)syncLink {
    BOOL shouldRun = _active && !_backgrounded && self.window != nil && !UIAccessibilityIsReduceMotionEnabled();
    if (!shouldRun && _active && !_backgrounded && self.window) {
        [self reset];
        [self setNeedsLayout];
    }
    if (shouldRun && !_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        _link.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (!shouldRun && _link) {
        [_link invalidate];
        _link = nil;
    }
}

- (void)step:(CADisplayLink *)link {
    float dt = (float)(link.targetTimestamp - link.timestamp);
    if (dt <= 0.0f || dt > 0.1f) dt = 1.0f / 60.0f;
    if (_metal) {
        float rate = link.timestamp - _lastHeard > 1.5 ? 30 : 60;
        if (link.preferredFrameRateRange.preferred != rate) link.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, rate);
        [self render:dt];
        return;
    }
    _phase += dt;
    // Slight decay between audio tap callbacks so silence settles smoothly.
    _smoothed *= powf(0.25f, dt);
    _head = (_head + 1) % kScopeHistory;
    _history[_head] = _smoothed;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    if (_metal) return;
    (void)rect;
    CGRect window = UIEdgeInsetsInsetRect(self.bounds, UIEdgeInsetsMake(11, _holding ? 84 : 52, 11, 100));
    CGSize sz = window.size;
    if (sz.width < 12.0 || sz.height < 8.0) return;

    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGContextTranslateCTM(ctx, window.origin.x, window.origin.y);

    BOOL dark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    // Exact DotScopeView.pearlPalette "you" warm pearl colors.
    CGFloat br = dark ? 0.86 : 0.62, bg = dark ? 0.83 : 0.53, bb = dark ? 0.77 : 0.40;
    CGFloat cr = dark ? 0.98 : 0.47, cg = dark ? 0.96 : 0.38, cb = dark ? 0.92 : 0.26;
    CGFloat restAlpha = dark ? 0.08 : 0.10;

    CGFloat pitch = 4.0;
    CGFloat dotD = 2.0;
    int cols = (int)floor(sz.width / pitch);
    if (cols > 160) cols = 160;
    if (cols < 1) return;
    int rows = kScopeRows;
    CGFloat ox = floor((sz.width - cols * pitch) * 0.5);
    CGFloat oy = floor((sz.height - rows * pitch) * 0.5);
    float mid = (rows - 1) * 0.5f;
    BOOL still = UIAccessibilityIsReduceMotionEnabled();

    for (int c = 0; c < cols; c++) {
        // Horizontal feather at both ends so the scope breathes softly into × and ■.
        float u = cols > 1 ? (float)c / (float)(cols - 1) : 0.5f;
        float edge = fminf(1.0f, fminf(u, 1.0f - u) / 0.12f);
        edge = edge * edge * (3.0f - 2.0f * edge);

        // Syllables roll from the right (mic side) toward the left.
        int age = (int)lrintf((1.0f - u) * (kScopeHistory - 1));
        int idx = (_head - age + kScopeHistory) % kScopeHistory;
        float amp = still ? 0.0f : _history[idx];

        // Quiet breathing carrier + two softly braided traces (matching DotScopeView).
        float carrier = still ? 0.0f : (0.14f * sinf(u * 9.0f - _phase * 2.2f));
        float wave1 = carrier + amp * mid * 0.95f * sinf(u * 20.0f - _phase * 8.5f);
        float wave2 = -carrier * 0.7f + amp * mid * 0.72f * sinf(u * 13.0f - _phase * 5.8f + 1.4f);
        float y1 = mid + wave1;
        float y2 = mid + wave2;

        for (int r = 0; r < rows; r++) {
            float d1 = fabsf((float)r - y1);
            float d2 = fabsf((float)r - y2);
            float hit = fmaxf(fmaxf(0.0f, 1.0f - d1 * 0.95f), fmaxf(0.0f, 1.0f - d2 * 1.15f) * 0.75f);
            float quietBase = still ? (r == (int)mid ? 0.35f : 0.0f) : 0.0f;
            float energy = fmaxf(hit * (0.28f + 0.72f * fminf(1.0f, amp * 1.4f)), quietBase);

            int pi = c * kScopeRows + r;
            float prev = _phosphor[pi] * (still ? 0.0f : 0.84f);
            float lit = fmaxf(energy, prev);
            _phosphor[pi] = lit;

            CGFloat a = (restAlpha + (1.0 - restAlpha) * lit) * edge;
            CGFloat t = fminf(1.0f, lit * lit);
            CGFloat rr = br + (cr - br) * t;
            CGFloat gg = bg + (cg - bg) * t;
            CGFloat bl = bb + (cb - bb) * t;
            CGContextSetRGBFillColor(ctx, rr, gg, bl, a);
            CGFloat x = ox + c * pitch + (pitch - dotD) * 0.5;
            CGFloat y = oy + r * pitch + (pitch - dotD) * 0.5;
            CGContextFillEllipseInRect(ctx, CGRectMake(x, y, dotD, dotD));
        }
    }
}

@end
