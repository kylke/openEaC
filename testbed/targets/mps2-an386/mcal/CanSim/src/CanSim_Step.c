/* SPDX-License-Identifier: Apache-2.0 */
/* The ECU side of the step protocol as pure code (CanSim_Step.h). */
#include "CanSim_Step.h"

/* The frame record in a frame, behind the type and controller_id. */
#define CANSIM_FRAME_RECORD_AT (2u)
#define CANSIM_FRAME_RECORD    (0x01u)
#define CANSIM_FLAG_EXTENDED   (0x01u)
#define CANSIM_FLAG_REMOTE     (0x02u)

static void CanSim_PutLe(uint8* out, uint64 value, uint8 bytes)
{
    for (uint8 i = 0u; i < bytes; i++)
    {
        out[i] = (uint8)(value >> (8u * i));
    }
}

static uint64 CanSim_GetLe(const uint8* in, uint8 bytes)
{
    uint64 value = 0u;
    for (uint8 i = bytes; i > 0u; i--)
    {
        value = (value << 8u) | in[i - 1u];
    }
    return value;
}

uint8 CanSim_CobsEncode(const uint8* in, uint8 length, uint8* out)
{
    uint8 code_pos = 0u;
    uint8 code     = 1u;
    uint8 pos      = 1u;
    for (uint8 i = 0u; i < length; i++)
    {
        if (in[i] == 0u)
        {
            out[code_pos] = code;
            code_pos      = pos;
            pos++;
            code = 1u;
        }
        else
        {
            out[pos] = in[i];
            pos++;
            code++;
        }
    }
    out[code_pos] = code;
    out[pos]      = 0u;
    return (uint8)(pos + 1u);
}

/* Decodes a record received without its delimiter: E_NOT_OK if malformed. */
static Std_ReturnType CanSim_CobsDecode(const uint8* in, uint8 length, uint8* out, uint8* out_length)
{
    uint8 i = 0u;
    uint8 n = 0u;
    while (i < length)
    {
        uint8 code = in[i];
        /* The last group ends exactly at length (the delimiter is stripped). */
        if ((code == 0u) || ((uint16)i + code > (uint16)length))
        {
            return E_NOT_OK;
        }
        i++;
        for (uint8 k = 1u; k < code; k++)
        {
            out[n] = in[i];
            n++;
            i++;
        }
        if ((code != 0xFFu) && (i < length))
        {
            out[n] = 0u;
            n++;
        }
    }
    *out_length = n;
    return E_OK;
}

uint8 CanSim_StepHelloRecord(uint32 controllers, uint64 time_ns, uint32 token, uint8* out)
{
    out[0] = CANSIM_STEP_HELLO;
    out[1] = CANSIM_STEP_VERSION;
    CanSim_PutLe(&out[2], controllers, 4u);
    CanSim_PutLe(&out[6], time_ns, 8u);
    CanSim_PutLe(&out[14], token, 4u);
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
    out[2] = CANSIM_FRAME_RECORD;
    CanSim_PutLe(&out[3], can_id, 4u);
    out[7] = (extended == TRUE) ? CANSIM_FLAG_EXTENDED : 0u;
    out[8] = length;
    CanSim_StepSetRecordTime(out, 0u);
    for (uint8 i = 0u; i < length; i++)
    {
        out[CANSIM_STEP_FRAME_HEADER + i] = data[i];
    }
    return (uint8)(CANSIM_STEP_FRAME_HEADER + length);
}

void CanSim_StepSetRecordTime(uint8* record, uint32 time_us)
{
    CanSim_PutLe(&record[9], time_us, 4u);
}

void CanSim_RxInit(CanSim_RxType* rx)
{
    rx->length   = 0u;
    rx->overflow = FALSE;
}

/* One byte received. At a delimiter, the record it ends, decoded into record
 * (CANSIM_ENCODED_MAX bytes): returns its length, 0 when there is none. */
static uint8 CanSim_RxRecordByte(CanSim_RxType* rx, uint8 byte, uint8* record)
{
    uint8 length = 0u;
    if (byte == 0u)
    {
        if ((rx->overflow == TRUE) || (rx->length == 0u)
            || (CanSim_CobsDecode(rx->buffer, rx->length, record, &length) != E_OK))
        {
            length = 0u;
        }
        CanSim_RxInit(rx);
    }
    else if (rx->length < CANSIM_ENCODED_MAX)
    {
        rx->buffer[rx->length] = byte;
        rx->length++;
    }
    else
    {
        rx->overflow = TRUE;
    }
    return length;
}

/* The fields of a frame: E_NOT_OK if a receiver drops it (spec section 5). */
static Std_ReturnType CanSim_RxFrame(const uint8* record, uint8 length, CanSim_StepRxType* asked)
{
    Std_ReturnType result = E_NOT_OK;
    if ((length >= CANSIM_STEP_FRAME_HEADER) && (record[0] == CANSIM_STEP_FRAME)
        && (record[CANSIM_FRAME_RECORD_AT] == CANSIM_FRAME_RECORD) && (record[8] <= 8u)
        && (length == (CANSIM_STEP_FRAME_HEADER + record[8])) && ((record[7] & CANSIM_FLAG_REMOTE) == 0u))
    {
        CanSim_RxFrameType* frame = &asked->frame;
        asked->controller         = record[1];
        frame->can_id             = (uint32)CanSim_GetLe(&record[3], 4u);
        frame->extended           = ((record[7] & CANSIM_FLAG_EXTENDED) != 0u) ? TRUE : FALSE;
        frame->length             = record[8];
        for (uint8 i = 0u; i < record[8]; i++)
        {
            frame->data[i] = record[CANSIM_STEP_FRAME_HEADER + i];
        }
        result = E_OK;
    }
    return result;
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
    else if ((record[0] == CANSIM_STEP_HELLO_REQUEST) && (length == CANSIM_STEP_HELLO_REQUEST_LENGTH))
    {
        asked->token = (uint32)CanSim_GetLe(&record[1], 4u);
        kind         = CANSIM_STEP_RX_HELLO_REQUEST;
    }
    else if ((record[0] == CANSIM_STEP_RUN) && (length == CANSIM_STEP_TIME_LENGTH))
    {
        asked->until_ns = CanSim_GetLe(&record[1], 8u);
        kind            = CANSIM_STEP_RX_RUN;
    }
    else if (CanSim_RxFrame(record, length, asked) == E_OK)
    {
        kind = CANSIM_STEP_RX_FRAME;
    }
    else
    {
        /* dropped (spec section 5) */
    }
    return kind;
}
