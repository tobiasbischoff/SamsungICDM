#import <Foundation/Foundation.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
#include <dns_sd.h>
#include <arpa/inet.h>

@interface Probe : NSObject<ICDeviceBrowserDelegate>
@property BOOL found;
@end
@implementation Probe
- (void)deviceBrowser:(ICDeviceBrowser *)browser didAddDevice:(ICDevice *)device
           moreComing:(BOOL)more {
    NSString *path = device.modulePath;
    BOOL ours = [path.pathComponents containsObject:@"SamsungICDM.app"];
    if (ours || [device.name containsString:@"Virtual M2070"]) {
        NSLog(@"Virtual M2070 modulePath = %@",path);
        self.found |= ours;
    }
}
- (void)deviceBrowser:(ICDeviceBrowser *)browser didRemoveDevice:(ICDevice *)device
            moreGoing:(BOOL)more {}
@end

static DNSServiceErrorType registrationError;
static void registered(DNSServiceRef ref, DNSServiceFlags flags, DNSServiceErrorType error,
                       const char *name,const char *type,const char *domain,void *ctx) {
    registrationError = error;
    if (error) CFRunLoopStop(CFRunLoopGetMain());
    else NSLog(@"Registered %s on this Mac",name);
}

int main(void) {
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
        browser.delegate = probe;
        browser.browsedDeviceTypeMask = (ICDeviceTypeMask)((NSUInteger)ICDeviceTypeMaskScanner |
                                                           (NSUInteger)ICDeviceLocationTypeMaskRemote);
        [browser start];
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,20,false);
        [browser stop];
        DNSServiceRefDeallocate(service);
        if (registrationError) {
            fprintf(stderr,"Registration error %d\n",registrationError);
            return 2;
        }
        if (!probe.found) fprintf(stderr,"No SamsungICDM module path observed\n");
        return probe.found ? 0 : 1;
    }
}
