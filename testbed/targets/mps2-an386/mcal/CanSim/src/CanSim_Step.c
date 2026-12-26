/* SPDX-License-Identifier: Apache-2.0 */
/* The ECU side of the step protocol as pure code (CanSim_Step.h). */
#include "CanSim_Step.h"

/* A frame is a Bus Channel's frame record behind the type and controller_id. */
#define CANSIM_STEP_FRAME_AT (2u)

static void CanSim_PutLe(uint8* out, uint64 value, uint8 bytes)
{
    for (uint8 i = 0u; i < bytes; i++)
    {
        out[i] = (uint8)(value >> (8u * i));
    }
}

uint8 CanSim_StepHelloRecord(uint32 controllers, uint64 time_ns, uint8* out)
{
    out[0] = CANSIM_STEP_HELLO;
    out[1] = CANSIM_STEP_VERSION;
    CanSim_PutLe(&out[2], controllers, 4u);
    CanSim_PutLe(&out[6], time_ns, 8u);
    return CANSIM_STEP_HELLO_LENGTH;
}

uint8 CanSim_StepDoneRecord(uint64 time_ns, uint8* out)
{
    out[0] = CANSIM_STEP_DONE;
    CanSim_PutLe(&out[1], time_ns, 8u);
    return CANSIM_STEP_TIME_LENGTH;
}

uint8 CanSim_StepFrameRecord(
    uint8        controller,
    uint32       can_id,
    boolean      extended,
    const uint8* data,
    uint8        length,
    uint8*       out)
{
    out[0] = CANSIM_STEP_FRAME;
    out[1] = controller;
    return (uint8)(CANSIM_STEP_FRAME_AT
                   + CanSim_FrameRecord(can_id, extended, data, length, &out[CANSIM_STEP_FRAME_AT]));
}

void CanSim_StepSetRecordTime(uint8* record, uint32 time_us)
{
    CanSim_SetRecordTime(&record[CANSIM_STEP_FRAME_AT], time_us);
}

CanSim_StepRxKindType CanSim_StepRxByte(CanSim_RxType* rx, uint8 byte, CanSim_StepRxType* asked)
{
    CanSim_StepRxKindType kind = CANSIM_STEP_RX_NONE;
    uint8                 record[CANSIM_ENCODED_MAX];
    uint8                 length = CanSim_RxRecordByte(rx, byte, record);
    if (length == 0u)
    {
        /* no record ended, or it does not decode */
    }
    else if ((record[0] == CANSIM_STEP_HELLO_REQUEST) && (length == 1u))
    {
        kind = CANSIM_STEP_RX_HELLO_REQUEST;
    }
    else if ((record[0] == CANSIM_STEP_RUN) && (length == CANSIM_STEP_TIME_LENGTH))
    {
        asked->until_ns = 0u;
        for (uint8 i = 8u; i > 0u; i--)
        {
            asked->until_ns = (asked->until_ns << 8u) | record[i];
        }
        kind = CANSIM_STEP_RX_RUN;
    }
    else if (
        (record[0] == CANSIM_STEP_FRAME) && (length > CANSIM_STEP_FRAME_AT)
        && (CanSim_RxFrameRecord(&record[CANSIM_STEP_FRAME_AT], (uint8)(length - CANSIM_STEP_FRAME_AT), &asked->frame)
            == E_OK))
    {
        asked->controller = record[1];
        kind              = CANSIM_STEP_RX_FRAME;
    }
    else
    {
        /* dropped (spec section 5) */
    }
    return kind;
}
