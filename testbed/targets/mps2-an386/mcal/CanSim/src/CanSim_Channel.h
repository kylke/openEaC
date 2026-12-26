/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The ECU side of a Bus Channel (spec/bus-channel.md) as pure code: COBS, the
 * records it sends, and the records it receives, byte by byte. No hardware, no
 * OS, no CanIf: CanSim.c puts it on the UART, and the cansim-channel test checks
 * it against the spec's test vectors.
 */
#ifndef CANSIM_CHANNEL_H
#define CANSIM_CHANNEL_H

#include "Std_Types.h"

#define CANSIM_PROTOCOL_VERSION     (2u)
#define CANSIM_RECORD_HELLO         (0x00u)
#define CANSIM_RECORD_FRAME         (0x01u)
#define CANSIM_RECORD_HELLO_REQUEST (0x02u)
#define CANSIM_FLAG_EXTENDED        (0x01u)
#define CANSIM_FLAG_REMOTE          (0x02u)

/* type, can_id (4), flags, length, time_us (4); then up to 8 data bytes. */
#define CANSIM_FRAME_HEADER (11u)
#define CANSIM_RECORD_MAX   (CANSIM_FRAME_HEADER + 8u)
#define CANSIM_HELLO_LENGTH (3u)
/* The longest record, encoded: a frame of the step protocol, 2 bytes longer than a
 * Bus Channel's (CanSim_Step.h). COBS adds one byte per 254 (one here), then the
 * 0x00 delimiter. */
#define CANSIM_ENCODED_MAX  (CANSIM_RECORD_MAX + 2u + 2u)

/* COBS: out gets the encoded record and its 0x00 delimiter; returns its length. */
uint8 CanSim_CobsEncode(const uint8* in, uint8 length, uint8* out);

/* Decodes a record received without its delimiter: E_NOT_OK if malformed. */
Std_ReturnType CanSim_CobsDecode(const uint8* in, uint8 length, uint8* out, uint8* out_length);

/* The hello of this controller; returns its length. */
uint8 CanSim_HelloRecord(uint8 controller, uint8* out);

/* A frame record (length at most 8), time_us 0; returns its length. */
uint8 CanSim_FrameRecord(uint32 can_id, boolean extended, const uint8* data, uint8 length, uint8* out);

/* Sets time_us of a frame record. */
void CanSim_SetRecordTime(uint8* record, uint32 time_us);

/* What a received record asks of the ECU side. */
typedef enum
{
    CANSIM_RX_NONE,         /* nothing: no record ended, or it is dropped or ignored */
    CANSIM_RX_FRAME,        /* a data frame for the controller */
    CANSIM_RX_HELLO_REQUEST /* send a hello */
} CanSim_RxKindType;

typedef struct
{
    uint32  can_id;
    boolean extended;
    uint8   length;
    uint8   data[8];
} CanSim_RxFrameType;

/* The bytes of the record being received. */
typedef struct
{
    uint8   buffer[CANSIM_ENCODED_MAX];
    uint8   length;
    boolean overflow; /* longer than any record: dropped at its delimiter */
} CanSim_RxType;

void CanSim_RxInit(CanSim_RxType* rx);

/* One byte received. At a delimiter, the record it ends, decoded into record
 * (CANSIM_ENCODED_MAX bytes): returns its length, 0 when there is none. */
uint8 CanSim_RxRecordByte(CanSim_RxType* rx, uint8 byte, uint8* record);

/* The fields of a frame record: E_NOT_OK if a receiver drops it (spec section 5). */
Std_ReturnType CanSim_RxFrameRecord(const uint8* record, uint8 length, CanSim_RxFrameType* frame);

/* One byte from the bus side. At a delimiter, the record it ends is decoded:
 * returns what it asks, frame filled for CANSIM_RX_FRAME. */
CanSim_RxKindType CanSim_RxByte(CanSim_RxType* rx, uint8 byte, CanSim_RxFrameType* frame);

#endif /* CANSIM_CHANNEL_H */
