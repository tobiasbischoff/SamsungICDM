#import <Foundation/Foundation.h>
#import <dns_sd.h>
#import <poll.h>

static int result = 1;
static void resolved(DNSServiceRef ref, DNSServiceFlags flags, uint32_t iface,
                     DNSServiceErrorType error, const char *name, const char *host,
                     uint16_t port, uint16_t len, const unsigned char *txt, void *ctx) {
    if (error) return;
    NSDictionary *fields = [NSNetService dictionaryFromTXTRecordData:
        [NSData dataWithBytes:txt length:len]];
    NSString *mfg = [[NSString alloc] initWithData:fields[@"MFG"] ?: [NSData data]
                                          encoding:NSUTF8StringEncoding];
    NSString *mdl = [[NSString alloc] initWithData:fields[@"MDL"] ?: [NSData data]
                                          encoding:NSUTF8StringEncoding];
    if ([mfg isEqual:@"Samsung"] && [mdl isEqual:@"M2070 Series"]) {
        printf("Samsung M2070 Series: %s:%u\n",host,ntohs(port));
        result = 0;
    }
}
static void found(DNSServiceRef ref, DNSServiceFlags flags, uint32_t iface,
                  DNSServiceErrorType error, const char *name, const char *type,
                  const char *domain, void *ctx) {
    if (error || !(flags & kDNSServiceFlagsAdd)) return;
    DNSServiceRef child = *(DNSServiceRef *)ctx;
    DNSServiceErrorType e = DNSServiceResolve(&child,kDNSServiceFlagsShareConnection,
        iface,name,type,domain,resolved,NULL);
    if (e) fprintf(stderr,"Resolve error %d\n",e);
}
int main(void) {
    @autoreleasepool {
        DNSServiceRef shared = NULL;
        DNSServiceErrorType e = DNSServiceCreateConnection(&shared);
        if (e) { fprintf(stderr,"Bonjour unavailable: %d\n",e); return 2; }
        DNSServiceRef browse = shared;
        e = DNSServiceBrowse(&browse,kDNSServiceFlagsShareConnection,0,
                             "_scanner._tcp","local.",found,&shared);
        struct pollfd fd = {DNSServiceRefSockFD(shared),POLLIN,0};
        for (int i=0; !e && i<50 && result; i++) {
            int n = poll(&fd,1,100);
            if (n<0) { perror("poll"); result=2; break; }
            if (n>0) e = DNSServiceProcessResult(shared);
        }
        DNSServiceRefDeallocate(shared);
        if (e) { fprintf(stderr,"Bonjour error %d\n",e); return 2; }
        if (result==1) fprintf(stderr,"No matching Bonjour record observed\n");
        return result;
    }
}
