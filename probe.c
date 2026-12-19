#include "m2070.h"
#include <netdb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { unsigned lines,pages; bool cancel; } Stats;
static MFPResult countRows(void *context,const uint8_t *bytes,unsigned first,unsigned count) {
    Stats *s=context;
    if (first!=s->lines) return MFP_OUTPUT;
    if (!bytes) {
        printf("Seite %u: %u Zeilen\n",++s->pages,s->lines);
        s->lines=0;
    } else {
        s->lines+=count;
        if (s->cancel) return MFP_CANCEL;
    }
    return MFP_OK;
}
int main(int argc,char **argv) {
    if (argc!=4) return 2;
    struct addrinfo *addresses=NULL,hints={.ai_socktype=SOCK_STREAM,.ai_family=AF_INET};
    if (getaddrinfo(argv[1],NULL,&hints,&addresses)) return 2;
    char address[NI_MAXHOST];
    int rc=getnameinfo(addresses->ai_addr,addresses->ai_addrlen,address,sizeof address,
                       NULL,0,NI_NUMERICHOST);
    freeaddrinfo(addresses);
    if (rc) return 2;
    MFP m;
    MFPResult e=mfpOpen(&m,address,atoi(argv[2]));
    const char *mode=argv[3];
    if (!e) {
        printf("M2070, ADF %s\n",m.loaded ? "belegt" : "leer");
        if (strcmp(mode,"info")) {
            Stats stats={.cancel=!strcmp(mode,"cancel")};
            bool feeder=!strcmp(mode,"adf"),color=!strcmp(mode,"rgb");
            if (!feeder && !color && !stats.cancel && strcmp(mode,"gray")) {
                mfpClose(&m);
                return 2;
            }
            MFPRequest q={.dpi=100,.width=850,.height=1170,.color=color,.feeder=feeder};
            e=mfpRead(&m,q,countRows,&stats);
            printf("Unvollständige Zeilenfolge: %u\n",stats.lines);
        }
    }
    mfpClose(&m);
    printf("%s\n",mfpDescription(e));
    return e;
}
