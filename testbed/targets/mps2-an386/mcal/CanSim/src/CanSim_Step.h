/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The ECU side of the step protocol (spec/step-protocol.md) as pure code: the
 * COBS framing, the records it sends, and the records it receives, byte by byte.
 * No hardware, no OS, no CanIf: CanSim.c puts it on the host's pipes, and the
 * cansim-step test checks it against the spec's test vectors.
 */
#ifndef CANSIM_STEP_H
#define CANSIM_STEP_H

#include "Std_Types.h"

#define CANSIM_STEP_VERSION       (1u)
#define CANSIM_STEP_HELLO         (0x00u)
#define CANSIM_STEP_FRAME         (0x01u)
#define CANSIM_STEP_HELLO_REQUEST (0x02u)
#define CANSIM_STEP_RUN           (0x03u)
#define CANSIM_STEP_DONE          (0x04u)

#define CANSIM_STEP_HELLO_LENGTH         (18u) /* type, version, controllers (4), time_ns (8), token (4) */
#define CANSIM_STEP_HELLO_REQUEST_LENGTH (5u)  /* type, token (4) */
#define CANSIM_STEP_TIME_LENGTH          (9u)  /* run, done: type, a time in ns (8) */
/* A frame: type, controller_id, then the frame record: type, can_id (4), flags,
 * length, time_us (4) and up to 8 data bytes. The longest record. */
#define CANSIM_STEP_FRAME_HEADER         (13u)
/* The longest record, encoded: COBS adds one byte per 254 (one here), then the
 * 0x00 delimiter. */
#define CANSIM_ENCODED_MAX               (CANSIM_STEP_FRAME_HEADER + 8u + 2u)

/* COBS: out gets the encoded record and its 0x00 delimiter; returns its length. */
uint8 CanSim_CobsEncode(const uint8* in, uint8 length, uint8* out);

/* A hello; bit N of controllers: the ECU has CAN controller N. token: of the
 * request it answers, or 0. Returns its length. */
uint8 CanSim_StepHelloRecord(uint32 controllers, uint64 time_ns, uint32 token, uint8* out);

/* A done; returns its length. */
uint8 CanSim_StepDoneRecord(uint64 time_ns, uint8* out);

/* A frame (length at most 8), time_us 0; returns its length. */
uint8 CanSim_StepFrameRecord(
    uint8        controller,
    uint32       can_id,
    boolean      extended,
    const uint8* data,
    uint8        length,
    uint8*       out);

/* Sets time_us of a frame. */
void CanSim_StepSetRecordTime(uint8* record, uint32 time_us);

/* The bytes of the record being received. */
typedef struct
{
    uint8   buffer[CANSIM_ENCODED_MAX];
    uint8   length;
    boolean overflow; /* longer than any record: dropped at its delimiter */
} CanSim_RxType;

void CanSim_RxInit(CanSim_RxType* rx);

typedef struct
{
    uint32  can_id;
    boolean extended;
    uint8   length;
    uint8   data[8];
} CanSim_RxFrameType;

/* What a received record asks of the ECU side. */
typedef enum
{
    CANSIM_STEP_RX_NONE,          /* nothing: no record ended, or it is dropped */
    CANSIM_STEP_RX_FRAME,         /* a data frame for controller */
    CANSIM_STEP_RX_HELLO_REQUEST, /* send a hello with token */
    CANSIM_STEP_RX_RUN            /* run until until_ns */
} CanSim_StepRxKindType;

typedef struct
{
    uint8              controller; /* CANSIM_STEP_RX_FRAME */
    CanSim_RxFrameType frame;
    uint32             token;    /* CANSIM_STEP_RX_HELLO_REQUEST */
    uint64             until_ns; /* CANSIM_STEP_RX_RUN */
} CanSim_StepRxType;

/* One byte from the clock side: what the record it ends asks. */
CanSim_StepRxKindType CanSim_StepRxByte(CanSim_RxType* rx, uint8 byte, CanSim_StepRxType* asked);

#endif /* CANSIM_STEP_H */
