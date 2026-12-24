// Offline macOS compositor. Real Flutter interaction frames enter in time order.
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <unistd.h>
static const int W=1920,H=1080,FPS=30;
static NSColor* color(unsigned c,double a){
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:a];
}
static CGFloat clamp(CGFloat x,CGFloat l,CGFloat h){return MIN(h,MAX(x,l));}
static double ease(double x){x=clamp(x,0,1);return x*x*(3-2*x);}
static NSBezierPath* rect(CGRect r,double rad){
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:rad yRadius:rad];
}
static void box(CGRect r,double radius,NSColor* c){[c setFill];[rect(r,radius) fill];}
static void label(NSString* text,CGRect r,CGFloat size,NSFontWeight weight,unsigned c,NSTextAlignment align){
    NSMutableParagraphStyle *p=[NSMutableParagraphStyle new];p.alignment=align;
    p.baseWritingDirection=(align==NSTextAlignmentLeft)?NSWritingDirectionLeftToRight:NSWritingDirectionRightToLeft;
    NSDictionary *d;NSSize z;
    do {
        d=@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName:color(c,1), NSParagraphStyleAttributeName:p};
        z=[text sizeWithAttributes:d]; size--;
    }while(z.width>r.size.width-8 && size>20);
    r.origin.y+=round((r.size.height-z.height)/2);
    r.size.height=z.height+6;
    [text drawInRect:r withAttributes:d];
}
static void cursor(CGPoint p,double t,BOOL look) {
    double wave=clamp((t-.29)/.19,0,1);
    if(!look&&wave>0&&wave<1){
        double radius=14+wave*54;
        NSBezierPath* ring=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x-radius,p.y-radius,radius*2,radius*2)];
        ring.lineWidth=6;[color(0xb67712,1-wave) setStroke]; [ring stroke];
    }
    double s=1-.18*exp(-pow((t-.3)/.025,2));
    NSBezierPath *path=[NSBezierPath new];[path moveToPoint:p];
    for(NSValue *v in @[@(NSMakePoint(5,43)),@(NSMakePoint(15,33)),@(NSMakePoint(25,52)),@(NSMakePoint(34,47)),@(NSMakePoint(24,29)),@(NSMakePoint(40,27))]){
        CGPoint a=v.pointValue;[path lineToPoint:CGPointMake(p.x+s*a.x,p.y+s*a.y)];
    }
    [path closePath];path.lineJoinStyle=NSLineJoinStyleRound;path.lineWidth=5;
    [NSColor.whiteColor setStroke];[path stroke];[color(0x173829,1) setFill];[path fill];
}
int main(int argc,const char **argv){@autoreleasepool {
    if(argc!=3)return 2;
    NSString *base=@(argv[1]);
    NSDictionary *data=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[base stringByAppendingPathComponent:@"scene.json"]] options:0 error:nil];
    NSArray *steps=data[@"steps"];int count=(int)steps.count;
    if(count<4||count>18)return 3;
    NSError*error=nil;
    AVAssetWriter *writer=[[AVAssetWriter alloc] initWithURL:[NSURL fileURLWithPath:@(argv[2])] fileType:AVFileTypeMPEG4 error:&error];
    NSDictionary *config=@{AVVideoCodecKey:AVVideoCodecTypeH264,AVVideoWidthKey:@(W),AVVideoHeightKey:@(H),AVVideoCompressionPropertiesKey:@{AVVideoAverageBitRateKey:@5000000,AVVideoMaxKeyFrameIntervalKey:@60,AVVideoProfileLevelKey:AVVideoProfileLevelH264HighAutoLevel}};
    AVAssetWriterInput *track=[AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:config];
    track.expectsMediaDataInRealTime=NO;
    AVAssetWriterInputPixelBufferAdaptor *adapter=[AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:track sourcePixelBufferAttributes:@{(id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),(id)kCVPixelBufferWidthKey:@(W),(id)kCVPixelBufferHeightKey:@(H)}];
    [writer addInput:track];writer.shouldOptimizeForNetworkUse=YES;
    if(![writer startWriting]){NSLog(@"%@ %@",error,writer.error);return 4;}
    [writer startSessionAtSourceTime:kCMTimeZero];
    int per=round(FPS*clamp(4.8,31./count,56./count)),total=per*count;
    CGRect screen=CGRectMake(160,88,1600,871.45);
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGPoint prev=CGPointMake(276,820);
    NSString *last=nil; CGImageRef image=NULL;
    for(int i=0;i<total;i++)@autoreleasepool{
        int n=i/per;double t=(i%per)/(double)per;
        NSDictionary *step=steps[n];NSArray *r=step[@"rect"];
        BOOL look=[step[@"look"] boolValue];NSArray *frames=step[@"frames"];
        double time=(t-.30)/([step[@"typing"] boolValue]?.45:.14);
        NSString *file=(time<0)?step[@"before"]:(time>=1||!frames.count)?step[@"after"]:frames[(int)(time*frames.count)];
        if(![last isEqualToString:file]){
            if(image)CGImageRelease(image);
            CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:[base stringByAppendingPathComponent:file]],NULL);
            if(!src)return 5;
            image=CGImageSourceCreateImageAtIndex(src,0,(__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCacheImmediately:@YES});
            CFRelease(src);if(!image)return 6;last=file;
        }
        while(!track.readyForMoreMediaData){if(writer.status==AVAssetWriterStatusFailed){NSLog(@"%@",writer.error);return 7;}usleep(3000);}
        CVPixelBufferRef pixel;
        if(CVPixelBufferPoolCreatePixelBuffer(NULL,adapter.pixelBufferPool,&pixel)!=kCVReturnSuccess)return 8;
        CVPixelBufferLockBaseAddress(pixel,0);
        CGContextRef cg=CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pixel),W,H,8,CVPixelBufferGetBytesPerRow(pixel),cs,kCGImageAlphaPremultipliedFirst|kCGBitmapByteOrder32Little);
        CGContextTranslateCTM(cg,0,H); CGContextScaleCTM(cg,1,-1);
        [NSGraphicsContext saveGraphicsState];NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];
        box(CGRectMake(0,0,W,H),0,color(0xe9eee5,1));
        box(CGRectMake(0,0,W,76),0,color(0xfafbf8,1));
        label(@"AgroNova",CGRectMake(156,0,285,76),35,NSFontWeightHeavy,0x314b2c,NSTextAlignmentLeft);
        label(data[@"title"],CGRectMake(442,0,1318,76),35,NSFontWeightBold,0x192f24,NSTextAlignmentRight);
        box(CGRectInset(screen,-2,-2),13,color(0xc5d1bf,1));
        CGContextSaveGState(cg);[rect(screen,12) addClip];
        double s=screen.size.width/1366.;
        double zoom=1+([r[2] doubleValue]>650||[r[3] doubleValue]>350?0:.105)*ease(t/.24)*(1-ease((t-(look?.70:.46))/.29));
        double x=[r[0] doubleValue],y=[r[1] doubleValue],w=[r[2] doubleValue],h=[r[3] doubleValue];
        double cx=x+w/2,cy=y+h/2;
        CGRect dest=CGRectMake(screen.origin.x-(zoom-1)*s*cx,screen.origin.y-(zoom-1)*s*cy,screen.size.width*zoom,screen.size.height*zoom);
        CGContextSaveGState(cg);
        CGContextTranslateCTM(cg,0,CGRectGetMaxY(dest)+dest.origin.y);CGContextScaleCTM(cg,1,-1);
        CGContextSetInterpolationQuality(cg,kCGInterpolationHigh);CGContextDrawImage(cg,dest,image);CGContextRestoreGState(cg);
        CGRect target=CGRectInset(CGRectMake(dest.origin.x+x*s*zoom,dest.origin.y+y*s*zoom,w*s*zoom,h*s*zoom),-8,-7);
        double highlight=ease(t/.12)*(1-ease((t-(look?.74:.29))/.07));
        if(highlight>.01){
            NSBezierPath *hole=rect(target,13),*mask=rect(screen,0);
            [mask appendBezierPath:hole];mask.windingRule=NSWindingRuleEvenOdd;
            [color(0x122719,.28*highlight) setFill];[mask fill];
            [color(0xc79226,highlight) setStroke];hole.lineWidth=4;[hole stroke];
        }
        CGPoint goal=CGPointMake(screen.origin.x+s*cx,screen.origin.y+s*cy);
        double a=ease(t/.26);
        CGPoint point=CGPointMake(prev.x+(goal.x-prev.x)*a,prev.y+(goal.y-prev.y)*a-45*sin(M_PI*a));
        if(t>.33||look){CGFloat shift=ease((t-.34)/.17);point.x+=MIN(84,1740-point.x)*shift;point.y+=MIN(45,930-point.y)*shift;}
        cursor(point,t,look);
        if(i%per==per-1)prev=point;
        CGContextRestoreGState(cg);
        box(CGRectMake(0,974,W,106),0,color(0x193d30,1));
        box(CGRectMake(W*(1.-(i+1.)/total),974,W*(i+1.)/total,5),0,color(0xc2dc84,1));
        label([NSString stringWithFormat:@"%02d  /  %02d",n+1,count],CGRectMake(160,978,200,102),29,NSFontWeightSemibold,0xcde499,NSTextAlignmentLeft);
        label(step[@"text"],CGRectMake(360,978+9*(1-ease(t/.13)),1400,102),40,NSFontWeightBold,0xffffff,NSTextAlignmentRight);
        [NSGraphicsContext restoreGraphicsState];CGContextRelease(cg);CVPixelBufferUnlockBaseAddress(pixel,0);
        if(![adapter appendPixelBuffer:pixel withPresentationTime:CMTimeMake(i,FPS)]){NSLog(@"%@",writer.error);return 9;}
        CVPixelBufferRelease(pixel);
    }
    CGImageRelease(image);CGColorSpaceRelease(cs);
    [track markAsFinished];dispatch_semaphore_t done=dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{dispatch_semaphore_signal(done);}];
    dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);
    if(writer.status!=AVAssetWriterStatusCompleted){NSLog(@"%@",writer.error);return 10;}
    fprintf(stderr,"Rendered %s %.1fs\n",argv[2],(double)total/FPS);
}return 0;}
