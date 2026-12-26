/* SPDX-License-Identifier: Apache-2.0 */
/* The test vectors of spec/step-protocol.md, as CanSim_StepVectors.h (generated) holds them. */
#ifndef CANSIMSTEPTEST_H
#define CANSIMSTEPTEST_H

#include "Std_Types.h"

#define CANSIMSTEPTEST_WIRE_MAX (32u)

typedef enum
{
    CANSIMSTEPTEST_HELLO,
    CANSIMSTEPTEST_HELLO_REQUEST,
    CANSIMSTEPTEST_RUN,
    CANSIMSTEPTEST_DONE,
    CANSIMSTEPTEST_FRAME
} CanSimStepTest_KindType;

/* A record, its fields and its bytes on the wire (with the delimiter). */
typedef struct
{
    const char*             name;
    CanSimStepTest_KindType kind;
    uint8                   version; /* hello */
    uint32                  controllers;
    uint32                  token;      /* hello, hello request */
    uint64                  time_ns;    /* hello, done; run: until_ns */
    uint8                   controller; /* frame */
    uint32                  can_id;
    boolean                 extended;
    uint32                  time_us;
    uint8                   data[8];
    uint8                   data_length;
    uint8                   record[CANSIMSTEPTEST_WIRE_MAX];
    uint8                   record_length;
    uint8                   wire[CANSIMSTEPTEST_WIRE_MAX];
    uint8                   wire_length;
} CanSimStepTest_ValidType;

/* Bytes on the wire a receiver drops. */
typedef struct
{
    const char* name;
    uint8       wire[CANSIMSTEPTEST_WIRE_MAX];
    uint8       wire_length;
} CanSimStepTest_DroppedType;

#endif /* CANSIMSTEPTEST_H */
