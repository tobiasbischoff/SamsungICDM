#include "m2070.h"
#include <CoreGraphics/CoreGraphics.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static int64_t now(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1000000;
}
static MFPResult ready(int fd,short events,int64_t end) {
    struct pollfd p = {fd,events,0};
    for (;;) {
        int64_t left=end-now();
        if (left<=0) return MFP_TIMEOUT;
        int n=poll(&p,1,(int)left);
        if (n<0 && errno==EINTR) continue;
        if (!n) return MFP_TIMEOUT;
        return n>0 && (p.revents&events) ? MFP_OK : MFP_IO;
    }
}
static MFPResult transfer(int fd,bool writing,uint8_t *p,size_t n,int64_t end) {
    while (n) {
        MFPResult e=ready(fd,writing ? POLLOUT : POLLIN,end);
        if (e) return e;
        ssize_t used=writing ? send(fd,p,n,0) : recv(fd,p,n,0);
        if (used<0 && (errno==EINTR || errno==EAGAIN)) continue;
        if (used<=0) return MFP_IO;
        p+=used;
        n-=used;
    }
    return MFP_OK;
}
static unsigned word(const uint8_t *p) { return p[0]*256u+p[1]; }
static unsigned number(const uint8_t *p) { return word(p)*65536u+word(p+2); }

enum { inquiry=0x12, reserve=0x16, releaseUnit=0x17, window=0x24,
       position=0x31, block=0x28, pixels=0x29, abortScan=6 };
typedef struct { uint8_t b[70]; } Reply;

static MFPResult command(MFP *m,int op,const MFPRequest *q,Reply *r,int64_t end) {
    uint8_t packet[25]={27,168,op,0};
    if (op==window) {
        // The window request has 25 bytes on the wire despite the length field.
        packet[3]=19;
        packet[4]=48;
        uint32_t dimensions[]={htonl(m->width),htonl(q->feeder ? m->feedHeight : m->flatHeight)};
        memcpy(packet+5,dimensions,sizeof dimensions);
        packet[13]=packet[14]=q->dpi==300 ? 5 : q->dpi==200 ? 9 : 10;
        packet[19]=q->color ? 5 : 3;
        packet[20]=q->color ? 6 : 0;
        packet[22]=2;
        packet[23]=q->feeder ? 32 : 64;
    }
    m->synced=false;
    MFPResult e=transfer(m->fd,true,packet,op==window ? sizeof packet : 4,end);
    if (e || op==pixels) return e;
    uint8_t *b=r->b;
    if ((e=transfer(m->fd,false,b,3,end))) return e;
    if (b[0]!=168 || b[2]!=(op==inquiry ? 67 : 29)) return MFP_PROTOCOL;
    if ((e=transfer(m->fd,false,b+3,b[2],end))) return e;
    m->synced=true;
    if (!b[1]) return MFP_OK;
    if (b[1]==8) return MFP_BUSY;
    if (b[1]==4) return MFP_CANCEL;
    if (b[1]!=2) return MFP_PROTOCOL;
    unsigned state=word(b+(op==block ? 12 : 4));
    if (state&32) return MFP_JAM;
    if (state&64) return MFP_COVER;
    if (state&16) return MFP_EMPTY;
    if (state&(128|256|1024)) return MFP_BUSY;
    return MFP_PROTOCOL;
}
static MFPResult waitCommand(MFP *m,int op,Reply *r,int64_t end) {
    for (;;) {
        MFPResult e=command(m,op,NULL,r,end);
        if (e!=MFP_BUSY || now()+150>=end) return e;
        usleep(150000);
    }
}
void mfpClose(MFP *m) {
    if (m->fd<0) return;
    if (m->reserved && m->synced) {
        Reply r;
        command(m,releaseUnit,NULL,&r,now()+1500);
    }
    close(m->fd);
    m->fd=-1;
    m->reserved=false;
}
static MFPResult identify(MFP *m) {
    Reply r;
    MFPResult e=command(m,inquiry,NULL,&r,now()+5000);
    if (e) return e;
    const uint8_t *b=r.b;
    if (b[3]!=16 || memcmp(b+4,"Samsung M2070 Series",20)) return MFP_PROTOCOL;
    m->planar=b[49]!=0;
    m->loaded=b[53]==2;
    m->width=number(b+40);
    m->flatHeight=number(b+60);
    m->feedHeight=number(b+56);
    if (m->width!=10208 || m->flatHeight!=14040 || m->feedHeight!=16800)
        return MFP_PROTOCOL;
    return MFP_OK;
}
MFPResult mfpOpen(MFP *m,const char *address,unsigned port) {
    *m=(MFP){.fd=-1};
    if (!address || !port || port>65535) return MFP_IO;
    struct addrinfo hints={.ai_flags=AI_NUMERICHOST|AI_NUMERICSERV,.ai_socktype=SOCK_STREAM};
    char service[6];
    snprintf(service,sizeof service,"%u",port);
    struct addrinfo *a=NULL;
    if (getaddrinfo(address,service,&hints,&a)) return MFP_IO;
    int fd=socket(a->ai_family,SOCK_STREAM,0);
    m->fd=fd;
    MFPResult e=MFP_IO;
    int one=1;
    if (fd>=0 && !fcntl(fd,F_SETFL,O_NONBLOCK) &&
        !setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof one)) {
        if (!connect(fd,a->ai_addr,a->ai_addrlen)) e=MFP_OK;
        else if (errno==EINPROGRESS) {
            e=ready(fd,POLLOUT,now()+4000);
            int err=0;
            socklen_t len=sizeof err;
            if (!e && (getsockopt(fd,SOL_SOCKET,SO_ERROR,&err,&len) || err)) e=MFP_IO;
        }
    }
    freeaddrinfo(a);
    if (!e) e=identify(m);
    if (e) mfpClose(m);
    return e;
}

// The M2070 transmits each colour block as a complete JPEG with a trailer.
static uint8_t *decodeRGB(const uint8_t *data,unsigned n,unsigned w,unsigned h) {
    if (n<4 || data[0]!=255 || data[1]!=216 || h>512) return NULL;
    unsigned end=n;
    while (end>2 && n-end<64 && !(data[end-2]==255 && data[end-1]==217)) end--;
    if (end<=2 || n-end==64) return NULL;
    CGDataProviderRef provider=CGDataProviderCreateWithData(NULL,data,end,NULL);
    if (!provider) return NULL;
    CGImageRef image=CGImageCreateWithJPEGDataProvider(provider,NULL,false,kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    if (!image) return NULL;
    uint8_t *rgb=NULL;
    if (CGImageGetWidth(image)==w && CGImageGetHeight(image)==h) {
        CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef context=CGBitmapContextCreate(NULL,w,h,8,w*4,space,
            kCGBitmapByteOrder32Big | kCGImageAlphaNoneSkipLast);
        CGColorSpaceRelease(space);
        if (context) {
            CGContextDrawImage(context,CGRectMake(0,0,w,h),image);
            const uint8_t *rgba=CGBitmapContextGetData(context);
            rgb=malloc(w*h*3);
            if (rgb) for (unsigned i=0;i<w*h;i++) memcpy(rgb+3*i,rgba+4*i,3);
            CGContextRelease(context);
        }
    }
    CGImageRelease(image);
    return rgb;
}

static MFPResult page(MFP *m,MFPRequest q,MFPOutput output,void *ctx) {
    Reply r;
    int64_t end=now()+120000;
    MFPResult e=waitCommand(m,position,&r,now()+15000);
    if (e) return e;
    unsigned channels=q.color ? 3 : 1;
    unsigned stride=q.width*channels, seen=0, sent=0;
    for (;;) {
        int64_t deadline=now()+20000;
        if (deadline>end) deadline=end;
        e=waitCommand(m,block,&r,deadline);
        if (e) return e;
        bool last=r.b[3]==129;
        if (!last && r.b[3]!=128) return MFP_PROTOCOL;
        unsigned n=number(r.b+4), rows=word(r.b+8), cols=word(r.b+10);
        if (!rows || !cols || cols>q.dpi*9 || seen+rows>q.dpi*15 ||
            !n || n>16*1024*1024 || (!q.color && (n<rows*cols || n-rows*cols>4096)))
            return MFP_PROTOCOL;
        uint8_t *bytes=malloc(n);
        if (!bytes) return MFP_MEMORY;
        e=command(m,pixels,NULL,&r,deadline);
        if (!e) e=transfer(m->fd,false,bytes,n,deadline);
        if (e) { free(bytes); return e; }
        m->synced=true;
        if (q.color) {
            uint8_t *rgb=decodeRGB(bytes,n,cols,rows);
            free(bytes);
            if (!rgb) return MFP_PROTOCOL;
            bytes=rgb;
        }
        unsigned skip=seen<q.top ? q.top-seen : 0;
        unsigned count=rows>skip ? rows-skip : 0;
        if (count>q.height-sent) count=q.height-sent;
        if (count) {
            uint8_t *out=malloc((size_t)stride*count);
            if (!out) { free(bytes); return MFP_MEMORY; }
            memset(out,255,(size_t)stride*count);
            unsigned copy=cols>q.left ? cols-q.left : 0;
            if (copy>q.width) copy=q.width;
            for (unsigned y=0;y<count && copy;y++) {
                const uint8_t *src=bytes+(skip+y)*cols*channels;
                uint8_t *dst=out+stride*y;
                memcpy(dst,src+q.left*channels,copy*channels);
            }
            e=output(ctx,out,sent,count);
            free(out);
            sent+=count;
        }
        free(bytes);
        if (e) return e;
        seen+=rows;
        if (last) break;
    }
    if (!sent || (!q.feeder && q.height-sent>32)) return MFP_PROTOCOL;
    if (sent<q.height) {
        uint8_t *white=malloc(stride*32);
        if (!white) return MFP_MEMORY;
        memset(white,255,stride*32);
        while (!e && sent<q.height) {
            unsigned count=q.height-sent>32 ? 32 : q.height-sent;
            e=output(ctx,white,sent,count);
            sent+=count;
        }
        free(white);
        if (e) return e;
    }
    return output(ctx,NULL,sent,0);
}

MFPResult mfpRead(MFP *m,MFPRequest q,MFPOutput output,void *ctx) {
    if (m->fd<0 || !output || m->reserved ||
        (q.dpi!=100 && q.dpi!=200 && q.dpi!=300) || !q.width || !q.height ||
        (uint64_t)q.left+q.width>m->width*q.dpi/1200 ||
        (uint64_t)q.top+q.height>(q.feeder ? m->feedHeight : m->flatHeight)*q.dpi/1200)
        return MFP_PROTOCOL;
    if (q.feeder && !m->loaded) return MFP_EMPTY;
    Reply r;
    MFPResult e=waitCommand(m,reserve,&r,now()+5000);
    if (e) return e;
    m->reserved=true;
    e=command(m,window,&q,&r,now()+5000);
    if (e==MFP_BUSY && r.b[1]==8) e=MFP_OK;
    while (!e) {
        e=page(m,q,output,ctx);
        if (e || !q.feeder) break;
        e=identify(m);
        if (e || !m->loaded) break;
    }
    if (e && m->synced) command(m,abortScan,NULL,&r,now()+2000);
    return e;
}
const char *mfpDescription(MFPResult e) {
    static const char *names[]={"OK","Verbindungsfehler","Zeitüberschreitung",
        "Ungültige Geräteantwort","Belegt","Einzug leer","Papierstau",
        "Abdeckung offen","Abgebrochen","Ausgabefehler","Speicherfehler"};
    return (unsigned)e<sizeof names/sizeof *names ? names[e] : "Fehler";
}
