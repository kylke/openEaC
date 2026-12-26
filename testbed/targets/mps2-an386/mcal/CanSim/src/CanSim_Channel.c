/* SPDX-License-Identifier: Apache-2.0 */
/* The ECU side of a Bus Channel as pure code (CanSim_Channel.h). */
#include "CanSim_Channel.h"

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

Std_ReturnType CanSim_CobsDecode(const uint8* in, uint8 length, uint8* out, uint8* out_length)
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

uint8 CanSim_HelloRecord(uint8 controller, uint8* out)
{
    out[0] = CANSIM_RECORD_HELLO;
    out[1] = CANSIM_PROTOCOL_VERSION;
    out[2] = controller;
    return CANSIM_HELLO_LENGTH;
}

uint8 CanSim_FrameRecord(uint32 can_id, boolean extended, const uint8* data, uint8 length, uint8* out)
{
    out[0] = CANSIM_RECORD_FRAME;
    out[1] = (uint8)can_id;
    out[2] = (uint8)(can_id >> 8u);
    out[3] = (uint8)(can_id >> 16u);
    out[4] = (uint8)(can_id >> 24u);
    out[5] = (extended == TRUE) ? CANSIM_FLAG_EXTENDED : 0u;
    out[6] = length;
    CanSim_SetRecordTime(out, 0u);
    for (uint8 i = 0u; i < length; i++)
    {
        out[CANSIM_FRAME_HEADER + i] = data[i];
    }
    return (uint8)(CANSIM_FRAME_HEADER + length);
}

void CanSim_SetRecordTime(uint8* record, uint32 time_us)
{
    record[7]  = (uint8)time_us;
    record[8]  = (uint8)(time_us >> 8u);
    record[9]  = (uint8)(time_us >> 16u);
    record[10] = (uint8)(time_us >> 24u);
}

void CanSim_RxInit(CanSim_RxType* rx)
{
    rx->length   = 0u;
    rx->overflow = FALSE;
}

uint8 CanSim_RxRecordByte(CanSim_RxType* rx, uint8 byte, uint8* record)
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

Std_ReturnType CanSim_RxFrameRecord(const uint8* record, uint8 length, CanSim_RxFrameType* frame)
{
    Std_ReturnType result = E_NOT_OK;
    if ((length >= CANSIM_FRAME_HEADER) && (record[0] == CANSIM_RECORD_FRAME) && (record[6] <= 8u)
        && (length == (CANSIM_FRAME_HEADER + record[6])) && ((record[5] & CANSIM_FLAG_REMOTE) == 0u))
    {
        frame->can_id =
            (uint32)record[1] | ((uint32)record[2] << 8u) | ((uint32)record[3] << 16u) | ((uint32)record[4] << 24u);
        frame->extended = ((record[5] & CANSIM_FLAG_EXTENDED) != 0u) ? TRUE : FALSE;
        frame->length   = record[6];
        for (uint8 i = 0u; i < record[6]; i++)
        {
            frame->data[i] = record[CANSIM_FRAME_HEADER + i];
        }
        result = E_OK;
    }
    return result;
}

CanSim_RxKindType CanSim_RxByte(CanSim_RxType* rx, uint8 byte, CanSim_RxFrameType* frame)
{
    CanSim_RxKindType kind = CANSIM_RX_NONE;
    uint8             record[CANSIM_ENCODED_MAX];
    uint8             length = CanSim_RxRecordByte(rx, byte, record);
    if ((length == 1u) && (record[0] == CANSIM_RECORD_HELLO_REQUEST))
    {
        kind = CANSIM_RX_HELLO_REQUEST;
    }
    else if ((length > 0u) && (CanSim_RxFrameRecord(record, length, frame) == E_OK))
    {
        kind = CANSIM_RX_FRAME;
    }
    else
    {
        /* no record ended, or it is dropped or ignored (hello, remote frames,
         * unknown types: spec section 5) */
    }
    return kind;
}
