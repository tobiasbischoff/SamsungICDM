#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <ImageCaptureCore/ImageCaptureCore.h>

// Hardware smoke test. Never open an Intel module or save scanned pixels.
@interface Client : NSObject<ICDeviceBrowserDelegate,ICScannerDeviceDelegate>
@property(strong) ICScannerDevice *scanner;
@property BOOL found,requested,finished,closed,bad,gray,cancel,overview,scan;
@property NSUInteger row,width,height,dpi;
@property(strong) NSURL *folder;
@property BOOL gotFile;
@end
@implementation Client
- (void)deviceBrowser:(ICDeviceBrowser *)browser didAddDevice:(ICDevice *)device moreComing:(BOOL)more {
    if (![device.name containsString:@"M2070"] || ![device isKindOfClass:ICScannerDevice.class]) return;
    NSLog(@"M2070 modulePath = %@",device.modulePath);
    if (![device.modulePath.pathComponents containsObject:@"M2070Network.app"] || self.found) return;
    self.found=YES;
    if (!self.scan) { CFRunLoopStop(CFRunLoopGetMain()); return; }
    self.scanner=(ICScannerDevice *)device;
    device.delegate=self;
    [device requestOpenSession];
}
- (void)deviceBrowser:(ICDeviceBrowser *)browser didRemoveDevice:(ICDevice *)device moreGoing:(BOOL)more {}
- (void)didRemoveDevice:(ICDevice *)device { if (!self.closed) self.bad=YES; }
- (void)device:(ICDevice *)device didOpenSessionWithError:(NSError *)error {
    if (error) { NSLog(@"open %@",error); CFRunLoopStop(CFRunLoopGetMain()); }
}
- (void)deviceDidBecomeReady:(ICDevice *)d {
    ICScannerDevice *s=self.scanner;
    ICScannerFunctionalUnit *u=s.selectedFunctionalUnit;
    if (!u || self.requested || u.type!=ICScannerFunctionalUnitTypeFlatbed) return;
    self.requested=YES;
    u.measurementUnit=ICScannerMeasurementUnitInches;
    u.resolution=self.dpi;
    u.pixelDataType=self.gray ? ICScannerPixelDataTypeGray : ICScannerPixelDataTypeRGB;
    u.scanArea=self.dpi==100 ? CGRectMake(0,0,8.5,11.7) : CGRectMake(1,1,2,3);
    s.transferMode=ICScannerTransferModeMemoryBased;
    if (self.folder) {
        s.transferMode=ICScannerTransferModeFileBased;
        s.downloadsDirectory=self.folder;
        s.documentName=@"Test";
        s.documentUTI=@"public.tiff";
    }
    s.maxMemoryBandSize=1024*1024;
    dispatch_async(dispatch_get_main_queue(),^{
        if (self.overview) [s requestOverviewScan]; else [s requestScan];
    });
}
- (void)scannerDevice:(ICScannerDevice *)s didScanToBandData:(ICScannerBandData *)b {
    if (b.dataStartRow!=self.row || b.fullImageWidth!=self.width || b.fullImageHeight!=self.height ||
        b.bitsPerPixel!=(self.gray ? 8 : 24) || !b.dataNumRows ||
        b.dataBuffer.length!=b.dataNumRows*b.bytesPerRow) self.bad=YES;
    self.row+=b.dataNumRows;
    if (self.cancel && self.row==b.dataNumRows) [s cancelScan];
}
- (void)scannerDevice:(ICScannerDevice *)s didScanToURL:(NSURL *)url {
    if (!self.folder || ![url.lastPathComponent hasPrefix:@"Test"]) return;
    CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);
    if (!src) return;
    CGImageRef image=CGImageSourceCreateImageAtIndex(src,0,NULL);
    if (image) {
        self.gotFile=CGImageGetWidth(image)==self.width && CGImageGetHeight(image)==self.height;
        CGImageRelease(image);
    }
    CFRelease(src);
}
- (void)scannerDevice:(ICScannerDevice *)s didCompleteScanWithError:(NSError *)error {
    if (self.cancel && !error) return;
    NSLog(@"rows %lu error %ld",self.row,(long)error.code);
    self.finished=self.cancel ? (self.row>0 && self.row<1170 && error.code==ICReturnScanOperationCanceled)
                              : (!error && (self.folder ? self.gotFile && !self.row : self.row==self.height));
    [s requestCloseSession];
}
- (void)scannerDevice:(ICScannerDevice *)s didCompleteOverviewScanWithError:(NSError *)error {
    [self scannerDevice:s didCompleteScanWithError:error];
}
- (void)device:(ICDevice *)device didCloseSessionWithError:(NSError *)error {
    self.closed=!error;
    CFRunLoopStop(CFRunLoopGetMain());
}
@end
int main(int argc,char **argv) {
    @autoreleasepool {
        Client *c=[Client new];
        if (argc>2) return 2;
        if (argc==2) {
            c.dpi=!strcmp(argv[1],"--gray200") ? 200 : !strcmp(argv[1],"--rgb300") ? 300 : 100;
            c.width=c.dpi==100 ? 850 : 2*c.dpi;
            c.height=c.dpi==100 ? 1170 : 3*c.dpi;
            c.gray=!strcmp(argv[1],"--gray") || c.dpi==200;
            if (!strcmp(argv[1],"--file")) {
                NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
                if (![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:NO
                    attributes:@{NSFilePosixPermissions:@0700} error:nil]) return 2;
                c.folder=[NSURL fileURLWithPath:dir isDirectory:YES];
            }
            c.cancel=!strcmp(argv[1],"--cancel");
            c.overview=!strcmp(argv[1],"--overview");
            c.scan=c.folder || c.dpi==300 || c.gray || c.cancel || c.overview || !strcmp(argv[1],"--rgb");
            if (!c.scan) return 2;
        }
        ICDeviceBrowser *b=[ICDeviceBrowser new];
        b.delegate=c;
        b.browsedDeviceTypeMask=(ICDeviceTypeMask)((NSUInteger)ICDeviceTypeMaskScanner |
                                                   (NSUInteger)ICDeviceLocationTypeMaskRemote);
        [b start];
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,c.scan ? 90 : 8,false);
        [b stop];
        if (c.folder && ![NSFileManager.defaultManager removeItemAtURL:c.folder error:nil]) return 2;
        return c.found && (!c.scan || (c.finished && c.closed && !c.bad)) ? 0 : 1;
    }
}
