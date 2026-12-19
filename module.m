#import <Foundation/Foundation.h>
#include <ICADevices/ICADevices.h>
#include <ICADevices/ICD_ScannerCalls.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>

typedef ScannerObjectInfo Device;
typedef struct { bool active; ICAScannerSessionID id; int dpi, pixel; } State;
enum { width = 640, height = 800 };

static ICAError attach(CFDictionaryRef params, Device *d) {
    if (!params || !d) return kICADeviceInvalidParamErr;
    d->privateData = calloc(1, sizeof(State));
    if (!d->privateData) return kICADeviceMemoryAllocationErr;
    d->icaObjectInfo = (ICAObjectInfo){kICADevice,kICADeviceScanner};
    strlcpy((char *)d->name,"Virtual M2070",sizeof d->name);
    return 0;
}
static ICAError detach(Device *d) {
    free(d->privateData);
    d->privateData = NULL;
    return 0;
}
static ICAError begin(const Device *d, ICD_ScannerOpenSessionPB *p) {
    State *s = (State *)d->privateData;
    if (!s) return kICADeviceNotOpenErr;
    if (s->active) return kICADeviceAlreadyOpenErr;
    *s = (State){true,p->sessionID,100,1};
    return 0;
}
static bool valid(const Device *d, ICAScannerSessionID id) {
    State *s = (State *)d->privateData;
    return s && s->active && s->id == id;
}
static ICAError end(const Device *d, ICD_ScannerCloseSessionPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    ((State *)d->privateData)->active = false;
    return 0;
}
static ICAError child(const Device *d, UInt32 i, Device *out) {
    return kICAIndexOutOfRangeErr;
}
static ICAError init(const Device *d, ICD_ScannerInitializePB *p) {
    return valid(d,p->sessionID) ? 0 : kICAInvalidSessionErr;
}
static ICAError status(const Device *d, ICD_ScannerStatusPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    p->status = 0;
    return 0;
}
static NSDictionary *choice(NSArray *values, NSNumber *selected) {
    return @{@"type":@"TWON_ENUMERATION", @"values":values,
             @"current":@([values indexOfObject:selected]), @"default":@0};
}
static NSDictionary *fixed(NSNumber *value) {
    return @{@"type":@"TWON_ONEVALUE", @"value":value};
}
static ICAError properties(Device *d, CFMutableDictionaryRef dict) {
    if (!dict) return kICADeviceInvalidParamErr;
    NSMutableDictionary *out = (__bridge NSMutableDictionary *)dict;
    out[@"functionalUnits"] = @{@"availableFunctionalUnitTypes":@[@0],
                                @"selectedFunctionalUnitType":@0};
    return 0;
}
static ICAError getParams(const Device *d, ICD_ScannerGetParametersPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    if (!p->theDict) return kICADeviceInvalidParamErr;
    State *s = (State *)d->privateData;
    NSMutableDictionary *out = (__bridge NSMutableDictionary *)p->theDict;
    NSDictionary *dpi = choice(@[@100,@200,@300],@(s->dpi));
    out[@"device"] = @{@"ICAP_XRESOLUTION":dpi, @"ICAP_YRESOLUTION":dpi,
        @"ICAP_XNATIVERESOLUTION":fixed(@300), @"ICAP_YNATIVERESOLUTION":fixed(@300),
        @"ICAP_PIXELTYPE":choice(@[@1,@2],@(s->pixel)), @"ICAP_BITDEPTH":fixed(@8),
        @"ICAP_UNITS":fixed(@0), @"ICAP_PHYSICALWIDTH":fixed(@6.4),
        @"ICAP_PHYSICALHEIGHT":fixed(@8), @"ICAP_PLANARCHUNKY":fixed(@0)};
    return 0;
}
// Resolve client selections against the advertised list, never a caller's index unchecked.
static NSNumber *selection(id input, NSArray *allowed) {
    if ([input isKindOfClass:NSDictionary.class]) {
        id index = input[@"current"];
        if (index) {
            NSUInteger i = [allowed indexOfObjectPassingTest:
                ^BOOL(id v, NSUInteger n, BOOL *stop) { return [@(n) isEqual:index]; }];
            if (i == NSNotFound || (input[@"values"] && ![allowed isEqual:input[@"values"]]))
                return nil;
            return allowed[i];
        }
        input = input[@"value"];
    }
    return input && [allowed containsObject:input] ? input : nil;
}
static ICAError setParams(const Device *d, ICD_ScannerSetParametersPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    NSDictionary *in = (__bridge NSDictionary *)p->theDict;
    NSDictionary *dev = in[@"device"] ?: in;
    if (![dev isKindOfClass:NSDictionary.class]) return kICADeviceInvalidParamErr;
    State *s = (State *)d->privateData;
    NSArray *rates = @[@100,@200,@300];
    id x = dev[@"ICAP_XRESOLUTION"], y = dev[@"ICAP_YRESOLUTION"];
    NSNumber *dpi = selection(x ?: y ?: @(s->dpi),rates);
    NSNumber *pixel = selection(dev[@"ICAP_PIXELTYPE"] ?: @(s->pixel),@[@1,@2]);
    if (!dpi || !pixel || (y && ![dpi isEqual:selection(y,rates)]) ||
        !selection(dev[@"ICAP_BITDEPTH"] ?: @8,@[@8])) return kICADeviceInvalidParamErr;
    s->dpi = dpi.intValue;
    s->pixel = pixel.intValue;
    return 0;
}

typedef ICAError (*Sender)(ICASendNotificationPB *);
static ICAError sendEvent(ICASendNotificationPB *pb) {
    CFTypeRef type = CFDictionaryGetValue(pb->notificationDictionary,kICANotificationTypeKey);
    return CFEqual(type,kICANotificationTypeScanProgressStatus)
        ? ICDSendNotificationAndWaitForReply(pb) : ICDSendNotification(pb);
}
static Sender deliver = sendEvent;

static ICAError start(const Device *d, ICD_ScannerStartPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    State s = *(State *)d->privateData;
    int w = width*s.dpi/100, h = height*s.dpi/100;
    int channels = s.pixel == 2 ? 3 : 1, stride = w*channels;
    enum { rows = 32 };
    NSMutableData *data = [NSMutableData dataWithLength:stride*rows];
    if (!data) return kICADeviceMemoryAllocationErr;
    for (int first=0; first<h+2; first = first<h ? MIN(h,first+rows) : first+1) @autoreleasepool {
        CFStringRef type = first<h ? kICANotificationTypeScanProgressStatus :
            first==h ? kICANotificationTypeScannerPageDone : kICANotificationTypeScannerScanDone;
        NSMutableDictionary *event = [NSMutableDictionary dictionary];
        event[(__bridge NSString *)kICANotificationTypeKey] = (__bridge NSString *)type;
        event[(__bridge NSString *)kICANotificationDeviceICAObjectKey] = @(d->icaObject);
        ICASendNotificationPB pb = {.notificationDictionary=(__bridge CFMutableDictionaryRef)event};
        if (first<h) {
            int count = MIN(rows,h-first);
            UInt8 *dst = data.mutableBytes;
            for (int y=first; y<first+count; y++) {
                for (int x=0; x<w; x++) {
                    int v = y<h/2 ? x*255/(w-1) : ((x*100/s.dpi/40+y*100/s.dpi/40)%2)*255;
                    *dst++ = v;
                    if (channels==3) {
                        *dst++ = y*255/(h-1);
                        *dst++ = 255-v;
                    }
                }
            }
            ICAError err = ICDAddBandInfoToNotificationDictionary(pb.notificationDictionary,
                w,h,8*channels,8,channels,0,s.pixel,stride,first,count,stride*count,data.mutableBytes);
            if (err) return err;
        }
        ICAError err = deliver(&pb);
        if (err) return err;
        if (pb.replyCode) return userCanceledErr;
    }
    return 0;
}
static struct {
    FILE *file;
    int row, scale, channels, done;
    bool cancel, fail;
} check;

static ICAError inspect(ICASendNotificationPB *pb) {
    NSDictionary *dict = (__bridge NSDictionary *)pb->notificationDictionary;
    id type = dict[(__bridge NSString *)kICANotificationTypeKey];
    NSDictionary *band = dict[@"ICANotificationBandKey"];
    int w = width*check.scale, h = height*check.scale;
    if (!band) {
        assert(check.row==h && check.done<2);
        CFStringRef expected = check.done ? kICANotificationTypeScannerScanDone :
                                            kICANotificationTypeScannerPageDone;
        assert([type isEqual:(__bridge NSString *)expected]);
        check.done++;
        return 0;
    }
    assert([type isEqual:(__bridge NSString *)kICANotificationTypeScanProgressStatus]);
    assert([band[@"ICANotificationImageStartRowKey"] intValue]==check.row);
    assert([band[@"ICANotificationImageWidthKey"] intValue]==w);
    assert([band[@"ICANotificationImageHeightKey"] intValue]==h);
    assert([band[@"ICANotificationBitsPerPixelKey"] intValue]==check.channels*8);
    int count = [band[@"ICANotificationImageNumberOfRowsKey"] intValue];
    NSData *bytes = band[@"ICANotificationImageDataKey"];
    assert(count>0 && bytes.length==w*count*check.channels);
    const UInt8 *pixels = bytes.bytes;
    if (!check.row) {
        assert(pixels[0]==0 && pixels[(w-1)*check.channels]==255);
        if (check.channels==3) assert(pixels[2]==255);
    }
    if (check.file) assert(fwrite(pixels,1,bytes.length,check.file)==bytes.length);
    check.row += count;
    if (check.cancel) pb->replyCode = 1;
    return check.fail ? kICACommunicationErr : 0;
}
static int test(const char *path) {
    Device d = {0};
    ICD_ScannerOpenSessionPB o = {.sessionID=7};
    ICD_ScannerCloseSessionPB c = {.sessionID=8};
    ICD_ScannerInitializePB i = {.sessionID=7};
    CFDictionaryRef params = CFDictionaryCreate(NULL,NULL,NULL,0,NULL,NULL);
    ICD_scanner_callback_functions *cb = &gICDScannerCallbackFunctions;
    assert(!cb->f_ICD_ScannerOpenTCPIPDevice(params,&d));
    CFRelease(params);
    assert(init(&d,&i)==kICAInvalidSessionErr);
    assert(!cb->f_ICD_ScannerOpenSession(&d,&o));
    assert(!init(&d,&i));
    assert(begin(&d,&o)==kICADeviceAlreadyOpenErr);
    assert(end(&d,&c)==kICAInvalidSessionErr);
    deliver=inspect;
    ICD_ScannerStartPB scan = {.sessionID=7};
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    ICD_ScannerGetParametersPB get = {.sessionID=7,.theDict=(__bridge CFMutableDictionaryRef)dict};
    ICD_ScannerSetParametersPB set = {.sessionID=7,.theDict=get.theDict};
    assert(!cb->f_ICD_ScannerGetParameters(&d,&get));
    assert(!cb->f_ICD_ScannerSetParameters(&d,&set));
    dict[@"device"] = @{@"ICAP_XRESOLUTION":@300,@"ICAP_PIXELTYPE":@9};
    assert(setParams(&d,&set)==kICADeviceInvalidParamErr);
    dict[@"device"] = @{@"ICAP_XRESOLUTION":@100,@"ICAP_YRESOLUTION":@200};
    assert(setParams(&d,&set)==kICADeviceInvalidParamErr);
    check.scale=check.channels=1;
    check.cancel=true;
    assert(start(&d,&scan)==userCanceledErr && check.row==32 && !check.done);
    check.cancel=false;
    check.row=0;
    check.fail=true;
    assert(start(&d,&scan)==kICACommunicationErr && check.row==32 && !check.done);
    check.fail=false;
    check.row=0;
    check.file=fopen(path,"wb");
    if (!check.file) return 1;
    assert(fprintf(check.file,"P5\n%d %d\n255\n",width,height)>0);
    assert(!cb->f_ICD_ScannerStart(&d,&scan) && check.done==2);
    if (fclose(check.file)) return 1;
    check.file=NULL;
    for (int scale=2;scale<=3;scale++) {
        dict[@"device"] = @{@"ICAP_XRESOLUTION":@(100*scale),@"ICAP_PIXELTYPE":@2};
        assert(!setParams(&d,&set));
        check.row=check.done=0;
        check.scale=scale;
        check.channels=3;
        assert(!start(&d,&scan) && check.done==2);
    }
    c.sessionID=7;
    assert(!cb->f_ICD_ScannerCloseSession(&d,&c));
    assert(start(&d,&scan)==kICAInvalidSessionErr);
    assert(getParams(&d,&get)==kICAInvalidSessionErr);
    assert(setParams(&d,&set)==kICAInvalidSessionErr);
    assert(!begin(&d,&o));
    assert(!getParams(&d,&get));
    assert([dict[@"device"][@"ICAP_PIXELTYPE"][@"current"] intValue]==0);
    assert(!end(&d,&c));
    assert(!cb->f_ICD_ScannerCloseDevice(&d));
    assert(!cb->f_ICD_ScannerCleanup(&d));
    puts("Session and raster tests passed");
    return 0;
}
int main(int argc, const char **argv) {
    gICDScannerCallbackFunctions = (ICD_scanner_callback_functions){
        .f_ICD_ScannerOpenTCPIPDevice=attach,
        .f_ICD_ScannerCloseDevice=detach,
        .f_ICD_ScannerCleanup=detach,
        .f_ICD_ScannerGetObjectInfo=child,
        .f_ICD_ScannerOpenSession=begin,
        .f_ICD_ScannerCloseSession=end,
        .f_ICD_ScannerInitialize=init,
        .f_ICD_ScannerStatus=status,
        .f_ICD_ScannerAddPropertiesToCFDictionary=properties,
        .f_ICD_ScannerGetParameters=getParams,
        .f_ICD_ScannerSetParameters=setParams,
        .f_ICD_ScannerStart=start
    };
    if (argc==3 && !strcmp(argv[1],"--test")) @autoreleasepool { return test(argv[2]); }
    return ICD_ScannerMain(argc,argv);
}
