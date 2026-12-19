#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef enum {
    MFP_OK, MFP_IO, MFP_TIMEOUT, MFP_PROTOCOL, MFP_BUSY, MFP_EMPTY,
    MFP_JAM, MFP_COVER, MFP_CANCEL, MFP_OUTPUT, MFP_MEMORY
} MFPResult;

typedef struct {
    int fd;
    bool planar, loaded, reserved, synced;
    unsigned width, flatHeight, feedHeight;
} MFP;

typedef struct {
    unsigned dpi, left, top, width, height;
    bool color, feeder;
} MFPRequest;

// Callback data is borrowed until the next call. A NULL buffer ends a page.
typedef MFPResult (*MFPOutput)(void *,const uint8_t *,unsigned,unsigned);
MFPResult mfpOpen(MFP *,const char *,unsigned);
MFPResult mfpRead(MFP *,MFPRequest,MFPOutput,void *);
void mfpClose(MFP *);
const char *mfpDescription(MFPResult);
