#pragma once
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>

id blood_paint_device(void);

@interface BloodPaintLayer : CALayer
@property (nonatomic, strong) id device;
@property (nonatomic) MTLPixelFormat pixelFormat;
@property (nonatomic) BOOL framebufferOnly, presentsWithTransaction;
@property (nonatomic) NSUInteger maximumDrawableCount;
@property (nonatomic) CGColorSpaceRef colorspace;
@property (nonatomic) CGSize drawableSize;
- (id)nextDrawable;
@end
