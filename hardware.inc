// Physical transfers share the ICA session and settings with the virtual module.
typedef struct {
    const Device *device;
    MFPRequest request;
    __unsafe_unretained NSMutableData *page;
    __unsafe_unretained NSDictionary *options;
    ICAError error;
} Output;

static ICAError notifyDevice(const Device *device,CFStringRef type,NSDictionary *fields) {
    NSMutableDictionary *event=[NSMutableDictionary dictionaryWithDictionary:fields];
    event[(__bridge NSString *)kICANotificationICAObjectKey]=@(device->icaObject);
    event[(__bridge NSString *)kICANotificationTypeKey]=(__bridge NSString *)type;
    ICASendNotificationPB pb={.notificationDictionary=(__bridge CFMutableDictionaryRef)event};
    ICAError e=deliver(&pb);
    return pb.replyCode==(UInt32)userCanceledErr ? userCanceledErr : e;
}

static MFPResult publish(void *context,const uint8_t *buffer,unsigned first,unsigned count) {
    @autoreleasepool {
        Output *out=context;
        MFPRequest q=out->request;
        unsigned components=q.color ? 3 : 1, stride=q.width*components;
        if (!buffer) {
            NSDictionary *fields=nil;
            if (out->options) {
                NSString *path=savePage(out->options,out->page,q.width,q.height,components,q.dpi);
                if (!path) return MFP_OUTPUT;
                fields=@{(__bridge NSString *)kICANotificationScannerDocumentNameKey:path};
                out->page.length=0;
            }
            out->error=notifyDevice(out->device,kICANotificationTypeScannerPageDone,fields);
        }
        while (count && !out->error) {
            unsigned n=MIN(count,32u);
            NSMutableDictionary *event=[NSMutableDictionary dictionary];
            CFMutableDictionaryRef dict=(__bridge CFMutableDictionaryRef)event;
            if (out->options) {
                [out->page appendBytes:buffer length:n*stride];
                out->error=ICDAddImageInfoToNotificationDictionary(dict,q.width,q.height,
                    stride,first,n,0,NULL);
            } else {
                out->error=ICDAddBandInfoToNotificationDictionary(dict,q.width,q.height,
                    8*components,8,components,0,q.color ? 2 : 1,stride,first,n,n*stride,(void *)buffer);
            }
            if (!out->error) out->error=notifyDevice(out->device,kICANotificationTypeScanProgressStatus,event);
            first+=n;
            count-=n;
            buffer+=n*stride;
        }
        if (out->error==userCanceledErr) return MFP_CANCEL;
        return out->error ? MFP_OUTPUT : MFP_OK;
    }
}

static ICAError scanHardware(const Device *d,State *s) {
    MFP m;
    MFPResult result=mfpOpen(&m,s->address,s->port);
    NSLog(@"M2070 open %d port %u",result,s->port);
    MFPRequest q={.dpi=s->dpi,.left=s->left,.top=s->top,
        .width=s->w ?: 850*s->dpi/100,.height=s->h ?: 1170*s->dpi/100,
        .feeder=s->unit==3,.color=s->pixel==2};
    __attribute__((objc_precise_lifetime)) NSMutableData *page=s->file ? [NSMutableData data] : nil;
    __attribute__((objc_precise_lifetime)) NSDictionary *options=(__bridge NSDictionary *)s->file;
    Output out={.device=d,.request=q,.page=page,.options=options};
    if (!result) result=mfpRead(&m,q,publish,&out);
    NSLog(@"M2070 transfer %d output %d dpi %u w %u h %u",result,out.error,q.dpi,q.width,q.height);
    mfpClose(&m);
    if (!result) return notifyDevice(d,kICANotificationTypeScannerScanDone,nil);
    if (result==MFP_CANCEL) return userCanceledErr;
    if (out.error) return out.error;
    NSString *reason=@"kICAErrStrScannerComErr";
    switch (result) {
        case MFP_EMPTY: reason=@"kICAErrStrDFEmptyErr"; break;
        case MFP_JAM: reason=@"kICAErrStrPaperJamErr"; break;
        case MFP_COVER: reason=@"kICAErrStrCoverOpenErr"; break;
        case MFP_BUSY: reason=@"kICAErrStrScannerBusyErr"; break;
        case MFP_OUTPUT: reason=@"kICAErrStrScanErr"; break;
        default: break;
    }
    notifyDevice(d,kICANotificationTypeDeviceStatusError,
        @{(__bridge NSString *)kICANotificationSubTypeKey:reason});
    return result==MFP_IO || result==MFP_TIMEOUT ? kICACommunicationErr : kICADeviceInternalErr;
}
