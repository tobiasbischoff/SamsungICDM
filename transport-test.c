// Feed known replies through a local socket pair. No network or scanner access.
#include "m2070.c"
#include <assert.h>

static int pairForTest(MFP *m) {
    int pair[2];
    assert(!socketpair(AF_UNIX,SOCK_STREAM,0,pair));
    assert(!fcntl(pair[0],F_SETFL,O_NONBLOCK));
    *m=(MFP){.fd=pair[0],.loaded=true,.width=10208,.flatHeight=14040,.feedHeight=16800};
    return pair[1];
}
static void reply(int fd,bool inquiryReply,bool loaded) {
    uint8_t bytes[70]={168,0,inquiryReply ? 67 : 29};
    if (inquiryReply) {
        bytes[3]=16;
        memcpy(bytes+4,"Samsung M2070 Series",20);
        bytes[53]=loaded ? 2 : 1;
        bytes[40+2]=39; bytes[43]=224;
        bytes[58]=65; bytes[59]=160;
        bytes[62]=54; bytes[63]=216;
    }
    int length=bytes[2]+3;
    assert(write(fd,bytes,length)==length);
}
static unsigned pages;
static MFPResult check(void *ctx,const uint8_t *p,unsigned first,unsigned count) {
    if (!p) {
        assert(first==2 && !count);
        pages++;
    } else {
        assert(first==0 && count==2);
        assert(!memcmp(p,(uint8_t[]){5,6,9,10},4));
    }
    return MFP_OK;
}
int main(void) {
    MFP m;
    int fd=pairForTest(&m);
    assert(ready(m.fd,POLLIN,now()+10)==MFP_TIMEOUT);
    close(fd);
    assert(identify(&m)==MFP_IO);
    mfpClose(&m);
    fd=pairForTest(&m);
    reply(fd,true,true);
    assert(!identify(&m) && m.loaded);
    reply(fd,false,false);
    reply(fd,false,false);
    for (int i=0;i<2;i++) {
        reply(fd,false,false);
        uint8_t band[32]={168,0,29,129,0,0,0,28,0,3,0,4};
        assert(write(fd,band,32)==32);
        uint8_t data[28]={0,1,2,3,4,5,6,7,8,9,10,11};
        assert(write(fd,data,28)==28);
        reply(fd,true,!i);
    }
    reply(fd,false,false);
    MFPRequest q={.dpi=100,.width=2,.height=2,.top=1,.left=1,.feeder=true};
    assert(mfpRead(&m,q,check,NULL)==MFP_OK && pages==2 && !m.loaded);
    mfpClose(&m);
    uint8_t tx[128];
    ssize_t n=read(fd,tx,sizeof tx);
    assert(n==4+4+25+2*16+4 && tx[n-2]==releaseUnit);
    close(fd);

    fd=pairForTest(&m);
    m.loaded=false;
    assert(mfpRead(&m,q,check,NULL)==MFP_EMPTY);
    m.loaded=true;
    reply(fd,false,false);
    reply(fd,false,false);
    reply(fd,false,false);
    uint8_t bad[32]={168,0,29,128,255,255,255,255,0,1,0,1};
    assert(write(fd,bad,sizeof bad)==sizeof bad);
    reply(fd,false,false);
    reply(fd,false,false);
    assert(mfpRead(&m,q,check,NULL)==MFP_PROTOCOL);
    mfpClose(&m);
    n=read(fd,tx,sizeof tx);
    assert(n>6 && tx[n-6]==abortScan && tx[n-2]==releaseUnit);
    close(fd);
    puts("Transport, timeout, bounds and two-sheet feeder tests passed");
}
