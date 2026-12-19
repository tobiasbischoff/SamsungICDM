#import <Foundation/Foundation.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
#include <dns_sd.h>
#include <arpa/inet.h>

@interface Probe : NSObject<ICDeviceBrowserDelegate, ICScannerDeviceDelegate>
@property BOOL found;
@property BOOL scan;
@property BOOL requested;
@property BOOL overview, file, invalid, closed, receivedFile;
@property NSUInteger rows, files;
@property BOOL feeder, selecting, crop, cancel, gray;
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
- (void)scannerDeviceDidBecomeAvailable:(ICScannerDevice *)s {
    if (s.hasOpenSession) [self deviceDidBecomeReady:s];
}
- (void)scannerDevice:(ICScannerDevice *)s didSelectFunctionalUnit:(ICScannerFunctionalUnit *)unit error:(NSError *)error {
    NSLog(@"selected error %@",error);
    if (!error) [self deviceDidBecomeReady:s];
}
- (void)deviceDidBecomeReady:(ICDevice *)device {
    ICScannerDevice *s = self.scanner;
    if (self.requested || !s.selectedFunctionalUnit) return;
    if (self.feeder && s.selectedFunctionalUnit.type!=ICScannerFunctionalUnitTypeDocumentFeeder) {
        if (!self.selecting) {
            self.selecting = YES;
            [s requestSelectFunctionalUnit:ICScannerFunctionalUnitTypeDocumentFeeder];
        }
        return;
    }
    self.requested = YES;
    NSLog(@"ready %@",s.selectedFunctionalUnit.supportedResolutions);
    s.selectedFunctionalUnit.measurementUnit = ICScannerMeasurementUnitInches;
    s.selectedFunctionalUnit.resolution = self.crop ? 300 : (self.gray ? 200 : 100);
    s.selectedFunctionalUnit.pixelDataType = self.gray ? ICScannerPixelDataTypeGray : ICScannerPixelDataTypeRGB;
    if (self.feeder)
        ((ICScannerFunctionalUnitDocumentFeeder *)s.selectedFunctionalUnit).documentType = ICScannerDocumentTypeA4;
    else
        s.selectedFunctionalUnit.scanArea = self.crop ? CGRectMake(1,1,2,3) : CGRectMake(0,0,6.4,8);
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
    NSUInteger width = self.crop ? 600 : (self.gray ? 1280 : 640);
    NSUInteger height = self.crop ? 900 : (self.gray ? 1600 : 800);
    if (band.fullImageWidth!=width || band.fullImageHeight!=height ||
        band.bitsPerPixel!=(self.gray ? 8 : 24) || band.dataStartRow!=self.rows ||
        band.dataNumRows==0 || band.dataBuffer.length!=band.bytesPerRow*band.dataNumRows)
        self.invalid = YES;
    self.rows += band.dataNumRows;
    if (self.cancel && self.rows==band.dataNumRows) [s cancelScan];
}
- (void)scannerDevice:(ICScannerDevice *)s didScanToURL:(NSURL *)url {
    self.receivedFile = url.isFileURL && [NSData dataWithContentsOfURL:url].length>0;
    if (self.receivedFile) self.files++;
    NSLog(@"received file %@",url.lastPathComponent);
}
- (void)scannerDevice:(ICScannerDevice *)s didCompleteOverviewScanWithError:(NSError *)error {
    [self scannerDevice:s didCompleteScanWithError:error];
}
- (void)scannerDevice:(ICScannerDevice *)s didCompleteScanWithError:(NSError *)error {
    NSLog(@"scan %@ rows %lu",error,self.rows);
    NSUInteger height = self.crop ? 900 : (self.gray ? 1600 : 800);
    self.completed = !error && (self.file ? (self.files==(self.feeder ? 2 : 1) && !self.rows)
                                          : (!self.invalid && self.rows==height));
    // A partial success callback can precede the cancellation callback.
    if (self.cancel && !error) return;
    if (self.cancel) self.completed = error.code==ICReturnScanOperationCanceled && self.rows>0 && self.rows<800;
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
        probe.feeder = argc==2 && !strcmp(argv[1],"--adf");
        probe.gray = argc==2 && !strcmp(argv[1],"--gray");
        probe.cancel = argc==2 && !strcmp(argv[1],"--cancel");
        probe.crop = argc==2 && !strcmp(argv[1],"--crop");
        probe.file = probe.feeder || (argc==2 && !strcmp(argv[1],"--file"));
        probe.scan = probe.gray || probe.cancel || probe.crop || probe.file || probe.overview || (argc==2 && !strcmp(argv[1],"--scan"));
        BOOL gui = argc==2 && !strcmp(argv[1],"--gui");
        if (argc>1 && !gui && !probe.scan) {
            DNSServiceRefDeallocate(service);
            return 2;
        }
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
