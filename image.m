#import <Foundation/Foundation.h>
#import <ICADevices/ICADevices.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>

// Encode before publishing so that cancellation never leaves a partial page.
NSString *savePage(NSDictionary *options, NSData *pixels, int width, int height,
                   int channels, int dpi) {
    NSString *folder = options[@"document folder"];
    NSString *name = options[@"document name"];
    NSString *format = options[@"document format"] ?: @"public.tiff";
    if (![folder isKindOfClass:NSString.class] || !folder.isAbsolutePath ||
        ![name isKindOfClass:NSString.class] || !name.length ||
        ![name.lastPathComponent isEqual:name] || [name hasPrefix:@"."] ||
        ![format isKindOfClass:NSString.class]) return nil;
    NSString *extension = @{@"public.tiff":@"tiff", @"public.jpeg":@"jpg",
                            @"public.png":@"png", @"com.adobe.pdf":@"pdf"}[format];
    BOOL raw = [format isEqual:(__bridge NSString *)kICUTTypeRaw];
    if (raw) extension=@"raw";
    if (!extension || width<=0 || height<=0 || dpi<=0 || (channels!=1 && channels!=3) ||
        pixels.length!=(size_t)width*height*channels) return nil;
    CGColorSpaceRef space = channels==1 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
    CGImageRef image = CGImageCreate(width,height,8,8*channels,(size_t)width*channels,
        space,(CGBitmapInfo)kCGImageAlphaNone,provider,NULL,false,kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    if (!image) return nil;
    NSMutableData *encoded = [NSMutableData data];
    BOOL ok = NO;
    if (raw) {
        ICARawFileHeader header = {
            .version=1, .imageDataOffset=sizeof(header),
            .imageWidth=width, .imageHeight=height, .bytesPerRow=width*channels,
            .bitsPerComponent=8, .bitsPerPixel=8*channels, .numberOfComponents=channels,
            .cgColorSpaceModel=CGColorSpaceGetModel(CGImageGetColorSpace(image)),
            .bitmapInfo=kCGImageAlphaNone, .dpi=dpi, .orientation=1
        };
        NSString *mode=options[@"ColorSyncMode"];
        if ([mode isKindOfClass:NSString.class])
            strlcpy(header.colorSyncModeStr,mode.UTF8String,sizeof(header.colorSyncModeStr));
        [encoded appendBytes:&header length:sizeof(header)];
        [encoded appendData:pixels];
        ok = YES;
    } else if ([extension isEqual:@"pdf"]) {
        CGRect page = CGRectMake(0,0,width*72.0/dpi,height*72.0/dpi);
        CGDataConsumerRef sink = CGDataConsumerCreateWithCFData((__bridge CFMutableDataRef)encoded);
        CGContextRef pdf = CGPDFContextCreate(sink,&page,NULL);
        CGDataConsumerRelease(sink);
        if (pdf) {
            CGPDFContextBeginPage(pdf,NULL);
            CGContextDrawImage(pdf,page,image);
            CGPDFContextEndPage(pdf);
            CGPDFContextClose(pdf);
            CGContextRelease(pdf);
            ok = encoded.length>0;
        }
    } else {
        CGImageDestinationRef dest = CGImageDestinationCreateWithData(
            (__bridge CFMutableDataRef)encoded,(__bridge CFStringRef)format,1,NULL);
        if (dest) {
            NSDictionary *props = @{(__bridge NSString *)kCGImagePropertyDPIWidth:@(dpi),
                                    (__bridge NSString *)kCGImagePropertyDPIHeight:@(dpi)};
            CGImageDestinationAddImage(dest,image,(__bridge CFDictionaryRef)props);
            ok = CGImageDestinationFinalize(dest);
            CFRelease(dest);
        }
    }
    CGImageRelease(image);
    if (!ok) return nil;
    if ([name.pathExtension.lowercaseString isEqual:extension]) name=name.stringByDeletingPathExtension;
    for (int i=1;i<=1000;i++) {
        NSString *base = i==1 ? name : [name stringByAppendingFormat:@" %d",i];
        NSString *file = [folder stringByAppendingPathComponent:[base stringByAppendingPathExtension:extension]];
        NSError *error = nil;
        if ([encoded writeToFile:file options:NSDataWritingWithoutOverwriting error:&error]) return file;
        if (![error.domain isEqual:NSCocoaErrorDomain] || error.code!=NSFileWriteFileExistsError) break;
    }
    return nil;
}
