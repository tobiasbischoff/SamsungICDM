#import <Foundation/Foundation.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
#include <dns_sd.h>
#include <arpa/inet.h>

@interface Probe : NSObject<ICDeviceBrowserDelegate, ICScannerDeviceDelegate>
@property BOOL found;
@property BOOL scan;
@property BOOL requested;
@property BOOL overview, file, invalid, closed, receivedFile;
@property NSUInteger rows;
@property BOOL completed;
@property(strong) ICScannerDevice *scanner;
@end
@implementation Probe
- (void)deviceBrowser:(ICDeviceBrowser *)browser didAddDevice:(ICDevice *)device
           moreComing:(BOOL)more {
    NSString *path = device.modulePath;
    BOOL ours = [path.pathComponents containsObject:@"SamsungICDM.app"];
    if (ours || [device.name containsString:@"Virtual M2070"]) {
        NSLog(@"Virtual M2070 modulePath = %@",path);
        self.found |= ours;
        if (ours && [device.name isEqual:@"Virtual M2070"] && self.scan && !self.scanner && [device isKindOfClass:ICScannerDevice.class]) {
            self.scanner = (ICScannerDevice *)device;
            device.delegate = self;
            [device requestOpenSession];
        }
    }
}
- (void)deviceBrowser:(ICDeviceBrowser *)browser didRemoveDevice:(ICDevice *)device
            moreGoing:(BOOL)more {}
- (void)didRemoveDevice:(ICDevice *)device { NSLog(@"removed"); }
- (void)device:(ICDevice *)d didOpenSessionWithError:(NSError *)error {
    NSLog(@"open %@ units %@",error,self.scanner.availableFunctionalUnitTypes);
}
- (void)scannerDeviceDidBecomeAvailable:(ICScannerDevice *)s { NSLog(@"available %@",s.availableFunctionalUnitTypes); [s requestSelectFunctionalUnit:ICScannerFunctionalUnitTypeFlatbed]; }
- (void)scannerDevice:(ICScannerDevice *)s didSelectFunctionalUnit:(ICScannerFunctionalUnit *)unit error:(NSError *)error {
    NSLog(@"selected error %@",error);
    if (!error) [self deviceDidBecomeReady:s];
}
- (void)deviceDidBecomeReady:(ICDevice *)device {
    ICScannerDevice *s = self.scanner;
    if (self.requested || !s.selectedFunctionalUnit) return;
    self.requested = YES;
    NSLog(@"ready %@",s.selectedFunctionalUnit.supportedResolutions);
    s.selectedFunctionalUnit.measurementUnit = ICScannerMeasurementUnitInches;
    s.selectedFunctionalUnit.resolution = 100;
    s.selectedFunctionalUnit.scanArea = CGRectMake(0,0,6.4,8);
    s.transferMode = self.file ? ICScannerTransferModeFileBased : ICScannerTransferModeMemoryBased;
    if (self.file) {
        s.downloadsDirectory = [NSURL fileURLWithPath:@"build" isDirectory:YES];
        s.documentName = @"Virtual M2070";
        s.documentUTI = @"public.tiff";
    }
    s.maxMemoryBandSize = 1024*1024;
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.overview) [s requestOverviewScan]; else [s requestScan]; });
}
- (void)scannerDevice:(ICScannerDevice *)s didScanToBandData:(ICScannerBandData *)band {
    if (band.fullImageWidth!=640 || band.fullImageHeight!=800 || band.dataStartRow!=self.rows ||
        band.dataNumRows==0 || band.dataBuffer.length!=band.bytesPerRow*band.dataNumRows)
        self.invalid = YES;
    self.rows += band.dataNumRows;
}
- (void)scannerDevice:(ICScannerDevice *)s didScanToURL:(NSURL *)url {
    self.receivedFile = url.isFileURL && [NSData dataWithContentsOfURL:url].length>0;
    NSLog(@"received file %@",url.lastPathComponent);
}
- (void)scannerDevice:(ICScannerDevice *)s didCompleteOverviewScanWithError:(NSError *)error {
    [self scannerDevice:s didCompleteScanWithError:error];
}
- (void)scannerDevice:(ICScannerDevice *)s didCompleteScanWithError:(NSError *)error {
    NSLog(@"scan %@ rows %lu",error,self.rows);
    self.completed = !error && (self.file ? self.receivedFile : (!self.invalid && self.rows==800));
    [s requestCloseSession];
}
- (void)device:(ICDevice *)d didCloseSessionWithError:(NSError *)error {
    NSLog(@"close %@",error);
    self.closed = !error;
    CFRunLoopStop(CFRunLoopGetMain());
}
@end

static DNSServiceErrorType registrationError;
static void registered(DNSServiceRef ref, DNSServiceFlags flags, DNSServiceErrorType error,
                       const char *name,const char *type,const char *domain,void *ctx) {
    registrationError = error;
    if (error) CFRunLoopStop(CFRunLoopGetMain());
    else NSLog(@"Registered %s on this Mac",name);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        TXTRecordRef txt;
        TXTRecordCreate(&txt,0,NULL);
        DNSServiceRef service = NULL;
        DNSServiceErrorType e = TXTRecordSetValue(&txt,"MFG",strlen("SamsungICDM Test"),"SamsungICDM Test");
        if (!e) e = TXTRecordSetValue(&txt,"MDL",strlen("Virtual M2070"),"Virtual M2070");
        if (!e) e = DNSServiceRegister(&service,kDNSServiceFlagsNoAutoRename,
            kDNSServiceInterfaceIndexLocalOnly,"Virtual M2070","_scanner._tcp","local.",
            NULL,htons(49152),TXTRecordGetLength(&txt),TXTRecordGetBytesPtr(&txt),registered,NULL);
        TXTRecordDeallocate(&txt);
        if (!e) e = DNSServiceSetDispatchQueue(service,dispatch_get_main_queue());
        if (e) {
            if (service) DNSServiceRefDeallocate(service);
            fprintf(stderr,"Bonjour error %d\n",e);
            return 2;
        }
        Probe *probe = [Probe new];
        ICDeviceBrowser *browser = [ICDeviceBrowser new];
        probe.overview = argc==2 && !strcmp(argv[1],"--overview");
        probe.file = argc==2 && !strcmp(argv[1],"--file");
        probe.scan = probe.file || probe.overview || (argc==2 && !strcmp(argv[1],"--scan"));
        BOOL gui = argc==2 && !strcmp(argv[1],"--gui");
        browser.delegate = probe;
        browser.browsedDeviceTypeMask = (ICDeviceTypeMask)((NSUInteger)ICDeviceTypeMaskScanner |
                                                           (NSUInteger)ICDeviceLocationTypeMaskRemote);
        [browser start];
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,gui ? 180 : 20,false);
        [browser stop];
        DNSServiceRefDeallocate(service);
        if (registrationError) {
            fprintf(stderr,"Registration error %d\n",registrationError);
            return 2;
        }
        if (!probe.found) fprintf(stderr,"No SamsungICDM module path observed\n");
        return probe.found && (!probe.scan || (probe.completed && probe.closed)) ? 0 : 1;
    }
}
