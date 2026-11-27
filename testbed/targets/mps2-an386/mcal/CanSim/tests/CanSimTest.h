/* SPDX-License-Identifier: Apache-2.0 */
/* The test vectors of spec/bus-channel.md, as CanSim_Vectors.h (generated) holds them. */
#ifndef CANSIMTEST_H
#define CANSIMTEST_H

#include "Std_Types.h"

#define CANSIMTEST_WIRE_MAX (32u)

typedef enum
{
    CANSIMTEST_HELLO,
    CANSIMTEST_HELLO_REQUEST,
    CANSIMTEST_FRAME
} CanSimTest_KindType;

/* A record, its fields and its bytes on the wire (with the delimiter). */
typedef struct
{
    const char*         name;
    CanSimTest_KindType kind;
    uint8               version; /* hello */
    uint8               controller;
    uint32              can_id; /* frame */
    boolean             extended;
    uint32              time_us;
    uint8               data[8];
    uint8               data_length;
    uint8               record[CANSIMTEST_WIRE_MAX];
    uint8               record_length;
    uint8               wire[CANSIMTEST_WIRE_MAX];
    uint8               wire_length;
} CanSimTest_ValidType;

/* Bytes on the wire a receiver drops. */
typedef struct
{
    const char* name;
    uint8       wire[CANSIMTEST_WIRE_MAX];
    uint8       wire_length;
} CanSimTest_DroppedType;

#endif /* CANSIMTEST_H */
