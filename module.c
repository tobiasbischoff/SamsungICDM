#include <ICADevices/ICADevices.h>
#include <ICADevices/ICD_ScannerCalls.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>

typedef ScannerObjectInfo Device;
typedef struct { bool active; ICAScannerSessionID id; } State;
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
    *s = (State){true,p->sessionID};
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
// This fixture exercises raster generation only. PGM is not the ICA wire format.
static int page(FILE *f) {
    if (fprintf(f,"P5\n%d %d\n255\n",width,height)<0) return -1;
    for (int y=0;y<height;y++) {
        unsigned char row[width];
        for (int x=0;x<width;x++)
            row[x] = y<400 ? x*255/(width-1) : ((x/40+y/40)%2)*255;
        if (fwrite(row,1,width,f)!=width) return -1;
    }
    return 0;
}
static ICAError start(const Device *d, ICD_ScannerStartPB *p) {
    return valid(d,p->sessionID) ? kICADeviceUnsupportedErr : kICAInvalidSessionErr;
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
    FILE *f = fopen(path,"wb");
    if (!f || page(f) || fclose(f)) return 1;
    c.sessionID=7;
    assert(!cb->f_ICD_ScannerCloseSession(&d,&c));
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
        .f_ICD_ScannerStart=start
    };
    if (argc==3 && !strcmp(argv[1],"--test")) return test(argv[2]);
    return ICD_ScannerMain(argc,argv);
}
