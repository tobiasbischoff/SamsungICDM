#import <Foundation/Foundation.h>
#include <ICADevices/ICADevices.h>
#include <ICADevices/ICD_ScannerCalls.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include "m2070.h"
#include <netdb.h>

extern NSString *savePage(NSDictionary *,NSData *,int,int,int,int);
typedef ScannerObjectInfo Device;
typedef struct {
    bool active;
    ICAScannerSessionID id;
    int dpi, pixel, left, top, w, h;
    CFDictionaryRef file;
    int unit, sheets;
    char address[NI_MAXHOST];
    unsigned port;
} State;
#ifdef PHYSICAL
static bool physical=true;
#else
static bool physical=false;
#endif
enum { width=640,height=800 };
static void clearSettings(State *s) {
    if (s->file) CFRelease(s->file);
    memset(s,0,offsetof(State,address));
}

static ICAError attach(CFDictionaryRef params, Device *d) {
    if (!params || !d) return kICADeviceInvalidParamErr;
    d->privateData = calloc(1, sizeof(State));
    if (!d->privateData) return kICADeviceMemoryAllocationErr;
    if (physical) {
        NSDictionary *values=(__bridge NSDictionary *)params;
        NSString *host=values[@"ipAddress"] ?: values[@"ipAddress_v6"];
        id port=values[@"ipPort"] ?: values[@"ipPort_v6"];
        State *s=(State *)d->privateData;
        if (![host isKindOfClass:NSString.class] || ![port respondsToSelector:@selector(intValue)] ||
            [port intValue]<=0 || [port intValue]>65535 ||
            ![host getCString:s->address maxLength:sizeof s->address encoding:NSUTF8StringEncoding]) {
            free(s);
            d->privateData=NULL;
            return kICADeviceInvalidParamErr;
        }
        s->port=[port intValue];
    }
    d->icaObjectInfo = (ICAObjectInfo){kICADevice,kICADeviceScanner};
    strlcpy((char *)d->name,physical ? "Samsung M2070 Series" : "Virtual M2070",sizeof d->name);
    return 0;
}
static ICAError detach(Device *d) {
    State *s = (State *)d->privateData;
    if (s && s->file) CFRelease(s->file);
    free(d->privateData);
    d->privateData = NULL;
    return 0;
}
static ICAError begin(const Device *d, ICD_ScannerOpenSessionPB *p) {
    State *s = (State *)d->privateData;
    if (!s) return kICADeviceNotOpenErr;
    if (s->active) return kICADeviceAlreadyOpenErr;
    clearSettings(s);
    s->active=true;
    s->id=p->sessionID;
    s->dpi=100;
    s->pixel=1;
    s->sheets=2;
    return 0;
}
static bool valid(const Device *d, ICAScannerSessionID id) {
    State *s = (State *)d->privateData;
    if (!s || !s->active) return false;
    // macOS assigns the session ID after the open callback returns.
    if (!s->id && id) s->id = id;
    return s->id == id;
}
static ICAError end(const Device *d, ICD_ScannerCloseSessionPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    State *s = (State *)d->privateData;
    clearSettings(s);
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
    return @{@"type":@"TWON_ENUMERATION", @"value":values,
             @"current":@([values indexOfObject:selected]), @"default":@0};
}
static NSDictionary *fixed(NSNumber *value) {
    return @{@"type":@"TWON_ONEVALUE", @"value":value};
}
static ICAError properties(Device *d, CFMutableDictionaryRef dict) {
    if (!dict) return kICADeviceInvalidParamErr;
    NSMutableDictionary *out = (__bridge NSMutableDictionary *)dict;
    out[@"supportsICARawFileFormat"] = @YES;
    out[@"functionalUnits"] = @{@"availableFunctionalUnitTypes":@[@0,@3],
                                @"selectedFunctionalUnitType":@0};
    return 0;
}
static ICAError getParams(const Device *d, ICD_ScannerGetParametersPB *p) {
    State initial = {.dpi=100,.pixel=1};
    State *s = (State *)d->privateData;
    if (!s || (p->sessionID && !valid(d,p->sessionID))) return kICAInvalidSessionErr;
    if (!p->sessionID) s = &initial;
    if (!p->theDict) return kICADeviceInvalidParamErr;
    NSMutableDictionary *out = (__bridge NSMutableDictionary *)p->theDict;
    NSDictionary *dpi = choice(@[@100,@200,@300],@(s->dpi));
    BOOL feeder = s->unit==3;
    NSMutableDictionary *settings = [@{@"functionalUnits":@{@"availableFunctionalUnitTypes":@[@0,@3],
                                               @"selectedFunctionalUnitType":@(s->unit)},
        @"CAP_FEEDERENABLED":fixed(@(feeder)), @"CAP_DUPLEX":fixed(@0), @"ICAP_LIGHTPATH":fixed(@0),
        @"ICAP_XRESOLUTION":dpi, @"ICAP_YRESOLUTION":dpi,
        @"ICAP_XNATIVERESOLUTION":fixed(@300), @"ICAP_YNATIVERESOLUTION":fixed(@300),
        @"ICAP_PIXELTYPE":choice(@[@1,@2],@(s->pixel)), @"ICAP_BITDEPTH":choice(@[@8],@8),
        @"ICAP_XSCALING":fixed(@1), @"ICAP_YSCALING":fixed(@1),
        @"ICAP_UNITS":choice(@[@0],@0), @"ICAP_PHYSICALWIDTH":fixed((physical || feeder) ? @8.5 : @6.4),
        @"ICAP_PHYSICALHEIGHT":fixed((physical || feeder) ? @11.7 : @8), @"ICAP_PLANARCHUNKY":fixed(@0)} mutableCopy];
    if (feeder) {
        settings[@"CAP_AUTOFEED"] = fixed(@1);
        if (!physical) settings[@"CAP_FEEDERLOADED"] = fixed(@(s->sheets>0));
        settings[@"ICAP_SUPPORTEDSIZES"] = choice(@[@1,@3],@1);
    }
    out[@"device"] = settings;
    return 0;
}
// Resolve client selections against the advertised list, never a caller's index unchecked.
static NSNumber *selection(id input, NSArray *allowed) {
    if ([input isKindOfClass:NSDictionary.class]) {
        id index = input[@"current"];
        if (index) {
            NSUInteger i = [allowed indexOfObjectPassingTest:
                ^BOOL(id v, NSUInteger n, BOOL *stop) { return [@(n) isEqual:index]; }];
            if (i == NSNotFound || (input[@"value"] && ![allowed isEqual:input[@"value"]]))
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
    id area = in[@"userScanArea"];
    if ([area isKindOfClass:NSArray.class]) {
        if ([area count]<2) return kICADeviceInvalidParamErr;
        area = area[1];
    }
    NSDictionary *dev = area ?: in[@"device"] ?: in;
    if (![dev isKindOfClass:NSDictionary.class]) return kICADeviceInvalidParamErr;
    State *s = (State *)d->privateData;
    if (dev[@"selectedFunctionalUnitType"]) {
        NSNumber *unit = selection(dev[@"selectedFunctionalUnitType"],@[@0,@3]);
        if (!unit) return kICADeviceInvalidParamErr;
        if (s->unit!=unit.intValue) {
            if (s->file) CFRelease(s->file);
            s->file=NULL;
            s->unit=unit.intValue;
            s->left=s->top=s->w=s->h=0;
            s->dpi=100;
            s->pixel=1;
        }
        return 0;
    }
    NSArray *rates = @[@100,@200,@300];
    id x = dev[@"ICAP_XRESOLUTION"], y = dev[@"ICAP_YRESOLUTION"];
    NSNumber *dpi = selection(x ?: y ?: @(s->dpi),rates);
    NSNumber *pixel = selection(dev[@"ICAP_PIXELTYPE"] ?: @(s->pixel),@[@1,@2]);
    if (!dpi || !pixel || (y && ![dpi isEqual:selection(y,rates)]) ||
        !selection(dev[@"ICAP_BITDEPTH"] ?: @8,@[@8])) return kICADeviceInvalidParamErr;
    int fullWidth=(physical || s->unit==3 ? 850 : width)*dpi.intValue/100;
    int fullHeight=(physical || s->unit==3 ? 1170 : height)*dpi.intValue/100;
    int bounds[] = {0,0,fullWidth,fullHeight};
    NSArray *keys = @[@"offsetX",@"offsetY",@"width",@"height"];
    for (int i=0;i<4;i++) {
        id n = dev[keys[i]];
        if (!n) continue;
        if (![n isKindOfClass:NSNumber.class]) return kICADeviceInvalidParamErr;
        double pixels = [n doubleValue]*dpi.intValue;
        if (!isfinite(pixels) || pixels<0 || pixels>fullHeight+1) return kICADeviceInvalidParamErr;
        bounds[i] = (int)round(pixels);
    }
    if (!bounds[2] || !bounds[3] || bounds[0]+bounds[2]>fullWidth ||
        bounds[1]+bounds[3]>fullHeight) return kICADeviceInvalidParamErr;
    id fileMode = dev[@"progressNotificationNoData"];
    if (fileMode && ![fileMode isKindOfClass:NSNumber.class]) return kICADeviceInvalidParamErr;
    if (s->file) CFRelease(s->file);
    BOOL raw = [dev[@"document format"] isEqual:(__bridge NSString *)kICUTTypeRaw];
    s->file = !raw && [fileMode boolValue] && dev[@"document folder"] ?
        CFBridgingRetain([dev copy]) : NULL;
    s->left=bounds[0]; s->top=bounds[1]; s->w=bounds[2]; s->h=bounds[3];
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

static ICAError renderPage(const Device *d, State s, bool last) {
    int fullWidth = (s.unit==3 ? 850 : width)*s.dpi/100;
    int fullHeight = (s.unit==3 ? 1170 : height)*s.dpi/100;
    int w = s.w ?: fullWidth, h = s.h ?: fullHeight;
    int channels = s.pixel == 2 ? 3 : 1, stride = w*channels;
    NSDictionary *options = (__bridge NSDictionary *)s.file;
    NSMutableData *page = options ? [NSMutableData dataWithCapacity:stride*h] : nil;
    enum { rows = 32 };
    NSMutableData *data = [NSMutableData dataWithLength:stride*rows];
    if (!data) return kICADeviceMemoryAllocationErr;
    for (int first=0; first<h+1+last; first = first<h ? MIN(h,first+rows) : first+1) @autoreleasepool {
        CFStringRef type = first<h ? kICANotificationTypeScanProgressStatus :
            first==h ? kICANotificationTypeScannerPageDone : kICANotificationTypeScannerScanDone;
        NSMutableDictionary *event = [NSMutableDictionary dictionary];
        event[(__bridge NSString *)kICANotificationTypeKey] = (__bridge NSString *)type;
        event[(__bridge NSString *)kICANotificationICAObjectKey] = @(d->icaObject);
        ICASendNotificationPB pb = {.notificationDictionary=(__bridge CFMutableDictionaryRef)event};
        if (first<h) {
            int count = MIN(rows,h-first);
            UInt8 *dst = data.mutableBytes;
            for (int y=s.top+first; y<s.top+first+count; y++) {
                for (int x=s.left; x<s.left+w; x++) {
                    int v = y<fullHeight/2 ? x*255/(fullWidth-1) : ((x*100/s.dpi/40+y*100/s.dpi/40)%2)*255;
                    if (s.unit==3 && s.sheets==1) v = 255-v;
                    *dst++ = v;
                    if (channels==3) {
                        *dst++ = y*255/(fullHeight-1);
                        *dst++ = 255-v;
                    }
                }
            }
            [page appendBytes:data.bytes length:stride*count];
            // For a file transfer ImageCaptureCore reads the file on PageDone.
            // Sending its pixels here as well would deliver a duplicate page.
            ICAError err = options ?
                ICDAddImageInfoToNotificationDictionary(pb.notificationDictionary,
                    w,h,stride,first,count,0,NULL) :
                ICDAddBandInfoToNotificationDictionary(pb.notificationDictionary,
                w,h,8*channels,8,channels,0,s.pixel,stride,first,count,stride*count,data.mutableBytes);
            if (err) return err;
        }
        if (first==h && options) {
            NSString *file = savePage(options,page,w,h,channels,s.dpi);
            if (!file) return kICADeviceInternalErr;
            event[(__bridge NSString *)kICANotificationScannerDocumentNameKey] = file;
        }
        ICAError err = deliver(&pb);
        // Pace the synthetic source so a client can cancel between bands.
        if (first<h && deliver==sendEvent) usleep(3000);
        if (err) return err;
        if (pb.replyCode == (UInt32)userCanceledErr) return userCanceledErr;
    }
    return 0;
}
#include "hardware.inc"
static ICAError start(const Device *d, ICD_ScannerStartPB *p) {
    if (!valid(d,p->sessionID)) return kICAInvalidSessionErr;
    State *s = (State *)d->privateData;
    if (physical) return scanHardware(d,s);
    if (s->unit!=3) return renderPage(d,*s,true);
    if (!s->sheets) {
        NSMutableDictionary *event = [NSMutableDictionary dictionary];
        event[(__bridge NSString *)kICANotificationICAObjectKey] = @(d->icaObject);
        event[(__bridge NSString *)kICANotificationTypeKey] =
            (__bridge NSString *)kICANotificationTypeDeviceStatusError;
        event[(__bridge NSString *)kICANotificationSubTypeKey] = @"kICAErrStrDFEmptyErr";
        ICASendNotificationPB pb = {.notificationDictionary=(__bridge CFMutableDictionaryRef)event};
        ICAError err = deliver(&pb);
        return err ?: kICADeviceInternalErr;
    }
    while (s->sheets) {
        ICAError err = renderPage(d,*s,s->sheets==1);
        if (err) return err;
        s->sheets--;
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
    if (check.cancel) pb->replyCode = (UInt32)userCanceledErr;
    return check.fail ? kICACommunicationErr : 0;
}
static int progress, files, scans;
static ICAError inspectFile(ICASendNotificationPB *pb) {
    NSDictionary *dict = (__bridge NSDictionary *)pb->notificationDictionary;
    id type = dict[(__bridge NSString *)kICANotificationTypeKey];
    assert(!dict[@"ICANotificationBandKey"]);
    if ([type isEqual:(__bridge NSString *)kICANotificationTypeScanProgressStatus]) {
        assert(!files);
        progress++;
    } else if ([type isEqual:(__bridge NSString *)kICANotificationTypeScannerPageDone]) {
        NSString *file = dict[(__bridge NSString *)kICANotificationScannerDocumentNameKey];
        assert(progress && !files && [NSData dataWithContentsOfFile:file].length);
        files++;
    } else {
        assert([type isEqual:(__bridge NSString *)kICANotificationTypeScannerScanDone]);
        assert(files==1);
        scans++;
    }
    return 0;
}

static int pages, ended, empty, rowsSeen;
static ICAError inspectFeeder(ICASendNotificationPB *pb) {
    NSDictionary *dict = (__bridge NSDictionary *)pb->notificationDictionary;
    id type = dict[(__bridge NSString *)kICANotificationTypeKey];
    NSDictionary *band = dict[@"ICANotificationBandKey"];
    if (band) {
        assert([band[@"ICANotificationImageStartRowKey"] intValue]==rowsSeen);
        assert([band[@"ICANotificationImageWidthKey"] intValue]==850);
        NSData *bytes = band[@"ICANotificationImageDataKey"];
        if (!rowsSeen) assert(*(const UInt8 *)bytes.bytes==(pages ? 255 : 0));
        rowsSeen += [band[@"ICANotificationImageNumberOfRowsKey"] intValue];
    } else if ([type isEqual:(__bridge NSString *)kICANotificationTypeScannerPageDone]) {
        assert(rowsSeen==1170 && !ended);
        pages++;
        rowsSeen=0;
    } else if ([type isEqual:(__bridge NSString *)kICANotificationTypeScannerScanDone]) {
        assert(pages==2);
        ended++;
    } else {
        assert([dict[(__bridge NSString *)kICANotificationSubTypeKey] isEqual:@"kICAErrStrDFEmptyErr"]);
        empty++;
    }
    return 0;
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
    NSMutableDictionary *initial = [NSMutableDictionary dictionary];
    ICD_ScannerGetParametersPB discovery = {.theDict=(__bridge CFMutableDictionaryRef)initial};
    assert(!getParams(&d,&discovery));
    assert(initial[@"device"][@"functionalUnits"]);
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
    dict[@"userScanArea"] = @[@0,@{@"ICAP_XRESOLUTION":fixed(@100)}];
    assert(!setParams(&d,&set));
    dict[@"userScanArea"] = @{@"offsetX":@1,@"width":@2,@"height":@3};
    assert(!setParams(&d,&set));
    assert(((State *)d.privateData)->w==200);
    dict[@"userScanArea"] = @{@"width":@7};
    assert(setParams(&d,&set)==kICADeviceInvalidParamErr);
    assert(((State *)d.privateData)->w==200);
    dict[@"userScanArea"] = @{};
    assert(!setParams(&d,&set));
    dict[@"userScanArea"] = @[];
    assert(setParams(&d,&set)==kICADeviceInvalidParamErr);
    [dict removeObjectForKey:@"userScanArea"];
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
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSFileManager *fm = NSFileManager.defaultManager;
    assert([fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:nil]);
    dict[@"userScanArea"] = @{@"document folder":dir, @"document name":@"Virtual",
                              @"progressNotificationNoData":@YES, @"width":@1, @"height":@1};
    assert(!setParams(&d,&set));
    deliver=inspectFile;
    assert(!start(&d,&scan));
    assert(progress==10 && files==1 && scans==1);
    dict[@"userScanArea"] = @{@"selectedFunctionalUnitType":@3};
    assert(!setParams(&d,&set));
    deliver=inspectFeeder;
    assert(!start(&d,&scan));
    assert(pages==2 && ended==1);
    assert(start(&d,&scan)==kICADeviceInternalErr && empty==1);
    assert(!getParams(&d,&get));
    assert(![dict[@"device"][@"CAP_FEEDERLOADED"][@"value"] boolValue]);
    c.sessionID=7;
    assert(!cb->f_ICD_ScannerCloseSession(&d,&c));
    assert(start(&d,&scan)==kICAInvalidSessionErr);
    assert(getParams(&d,&get)==kICAInvalidSessionErr);
    assert(setParams(&d,&set)==kICAInvalidSessionErr);
    assert(!begin(&d,&o));
    assert(!getParams(&d,&get));
    assert([dict[@"device"][@"ICAP_PIXELTYPE"][@"current"] intValue]==0);
    assert(!end(&d,&c));
    o.sessionID=0;
    assert(!begin(&d,&o));
    assert(!getParams(&d,&get));
    assert(!valid(&d,8));
    assert(!end(&d,&c));
    assert(!cb->f_ICD_ScannerCloseDevice(&d));
    assert(!cb->f_ICD_ScannerCleanup(&d));
    NSData *sample = [NSMutableData dataWithLength:300];
    for (NSString *format in @[@"public.tiff",@"public.png",@"public.jpeg",@"com.adobe.pdf",(__bridge NSString *)kICUTTypeRaw]) {
        NSDictionary *settings = @{@"document folder":dir,@"document name":@"page",@"document format":format};
        NSString *first = savePage(settings,sample,10,10,3,100);
        NSString *next = savePage(settings,sample,10,10,3,100);
        assert(first && next && ![first isEqual:next]);
        assert([NSData dataWithContentsOfFile:first].length);
    }
    assert(!savePage(@{@"document folder":dir,@"document name":@"../page"},sample,10,10,3,100));
    assert([fm removeItemAtPath:dir error:nil]);
    puts("Session, raster and file tests passed");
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
    if (argc==3 && !strcmp(argv[1],"--test")) @autoreleasepool { physical=false; return test(argv[2]); }
    return ICD_ScannerMain(argc,argv);
}
