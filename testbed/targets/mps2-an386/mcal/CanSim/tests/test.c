/* SPDX-License-Identifier: Apache-2.0 */
/*
 * cansim-channel: the ECU side of the Bus Channel (CanSim_Channel.c) against the
 * test vectors of spec/bus-channel.md, section 9, on the Target, compiled as the
 * driver is. Each valid vector: its record encodes to its wire bytes and back; the
 * ECU side builds the same record from its fields (hello, frame), and receives
 * from its wire bytes what it asks (a frame with its fields, a hello request; a
 * hello is ignored). Each dropped vector asks nothing, and leaves the receiver
 * ready for the next record; so do an overlong run and empty records (section 3).
 */
#include "CanSim_Channel.h"
#include "CanSim_Vectors.h"
#include "ModuleTest.h"

#define CANSIMTEST_COUNT(array) ((uint8)(sizeof(array) / sizeof((array)[0])))

static boolean CanSimTest_Equal(const uint8* a, const uint8* b, uint8 length)
{
    boolean equal = TRUE;
    for (uint8 i = 0u; i < length; i++)
    {
        if (a[i] != b[i])
        {
            equal = FALSE;
        }
    }
    return equal;
}

/* Feeds wire bytes to a receiver: what the last one asks; the others must ask nothing. */
static CanSim_RxKindType
    CanSimTest_Receive(CanSim_RxType* rx, const uint8* wire, uint8 length, CanSim_RxFrameType* frame)
{
    CanSim_RxKindType kind = CANSIM_RX_NONE;
    for (uint8 i = 0u; i < length; i++)
    {
        MODULE_TEST_CHECK(kind == CANSIM_RX_NONE);
        kind = CanSim_RxByte(rx, wire[i], frame);
    }
    return kind;
}

/* Fills the output buffer before an encoder writes to it, so that a byte the
 * encoder does not write cannot pass for one it wrote. */
static void CanSimTest_Fill(uint8* out)
{
    for (uint8 i = 0u; i < CANSIMTEST_WIRE_MAX; i++)
    {
        out[i] = 0xA5u;
    }
}

static void CanSimTest_CheckValid(const CanSimTest_ValidType* v)
{
    uint8              out[CANSIMTEST_WIRE_MAX];
    uint8              length = 0u;
    CanSim_RxType      rx;
    CanSim_RxFrameType frame;
    CanSim_RxKindType  kind;

    ModuleTest_Log(v->name);
    MODULE_TEST_CHECK(CanSim_CobsEncode(v->record, v->record_length, out) == v->wire_length);
    MODULE_TEST_CHECK(CanSimTest_Equal(out, v->wire, v->wire_length));
    MODULE_TEST_CHECK(CanSim_CobsDecode(v->wire, (uint8)(v->wire_length - 1u), out, &length) == E_OK);
    MODULE_TEST_CHECK(length == v->record_length);
    MODULE_TEST_CHECK(CanSimTest_Equal(out, v->record, v->record_length));

    CanSim_RxInit(&rx);
    kind = CanSimTest_Receive(&rx, v->wire, v->wire_length, &frame);
    if (v->kind == CANSIMTEST_HELLO)
    {
        MODULE_TEST_CHECK(v->version == CANSIM_PROTOCOL_VERSION);
        CanSimTest_Fill(out);
        MODULE_TEST_CHECK(CanSim_HelloRecord(v->controller, out) == v->record_length);
        MODULE_TEST_CHECK(CanSimTest_Equal(out, v->record, v->record_length));
        MODULE_TEST_CHECK(out[v->record_length] == 0xA5u);
        MODULE_TEST_CHECK(kind == CANSIM_RX_NONE); /* the ECU side ignores a hello */
    }
    else if (v->kind == CANSIMTEST_HELLO_REQUEST)
    {
        MODULE_TEST_CHECK(kind == CANSIM_RX_HELLO_REQUEST);
    }
    else
    {
        CanSimTest_Fill(out); /* the byte after the record stays as it is */
        length = CanSim_FrameRecord(v->can_id, v->extended, v->data, v->data_length, out);
        CanSim_SetRecordTime(out, v->time_us);
        MODULE_TEST_CHECK(length == v->record_length);
        MODULE_TEST_CHECK(CanSimTest_Equal(out, v->record, v->record_length));
        MODULE_TEST_CHECK(out[v->record_length] == 0xA5u);
        MODULE_TEST_CHECK(kind == CANSIM_RX_FRAME);
        MODULE_TEST_CHECK(frame.can_id == v->can_id);
        MODULE_TEST_CHECK(frame.extended == v->extended);
        MODULE_TEST_CHECK(frame.length == v->data_length);
        MODULE_TEST_CHECK(CanSimTest_Equal(frame.data, v->data, v->data_length));
    }
}

/* After bytes it must drop, a receiver still takes the next record: the
 * hello request vector. */
static void CanSimTest_CheckNextIsTaken(CanSim_RxType* rx)
{
    static const uint8 hello_request[] = {0x02u, 0x02u, 0x00u};
    CanSim_RxFrameType frame;
    MODULE_TEST_CHECK(
        CanSimTest_Receive(rx, hello_request, (uint8)sizeof(hello_request), &frame) == CANSIM_RX_HELLO_REQUEST);
}

static void CanSimTest_CheckDropped(const CanSimTest_DroppedType* v)
{
    CanSim_RxType      rx;
    CanSim_RxFrameType frame;
    ModuleTest_Log(v->name);
    CanSim_RxInit(&rx);
    MODULE_TEST_CHECK(CanSimTest_Receive(&rx, v->wire, v->wire_length, &frame) == CANSIM_RX_NONE);
    CanSimTest_CheckNextIsTaken(&rx);
}

/* Spec section 3: a run longer than any record (21 bytes on the wire) is dropped. */
static void CanSimTest_CheckOverlong(void)
{
    CanSim_RxType      rx;
    CanSim_RxFrameType frame;
    ModuleTest_Log("a run longer than any record");
    CanSim_RxInit(&rx);
    for (uint8 i = 0u; i < (CANSIM_ENCODED_MAX + 4u); i++)
    {
        MODULE_TEST_CHECK(CanSim_RxByte(&rx, 0x01u, &frame) == CANSIM_RX_NONE);
    }
    MODULE_TEST_CHECK(CanSim_RxByte(&rx, 0x00u, &frame) == CANSIM_RX_NONE);
    CanSimTest_CheckNextIsTaken(&rx);
}

/* Spec section 3: an empty record (two 0x00 in a row) is ignored, and a 0x00
 * alone, sent to start at a record boundary, does not break the next record. */
static void CanSimTest_CheckEmptyRecords(void)
{
    static const uint8 empty[] = {0x00u, 0x00u, 0x00u};
    CanSim_RxType      rx;
    CanSim_RxFrameType frame;
    ModuleTest_Log("empty records");
    CanSim_RxInit(&rx);
    for (uint8 i = 0u; i < (uint8)sizeof(empty); i++)
    {
        MODULE_TEST_CHECK(CanSim_RxByte(&rx, empty[i], &frame) == CANSIM_RX_NONE);
    }
    CanSimTest_CheckNextIsTaken(&rx);
    MODULE_TEST_CHECK(CanSim_RxByte(&rx, 0x00u, &frame) == CANSIM_RX_NONE);
    CanSimTest_CheckNextIsTaken(&rx);
}

int main(void)
{
    for (uint8 i = 0u; i < CANSIMTEST_COUNT(CanSimTest_Valid); i++)
    {
        CanSimTest_CheckValid(&CanSimTest_Valid[i]);
    }
    for (uint8 i = 0u; i < CANSIMTEST_COUNT(CanSimTest_Dropped); i++)
    {
        CanSimTest_CheckDropped(&CanSimTest_Dropped[i]);
    }
    CanSimTest_CheckOverlong();
    CanSimTest_CheckEmptyRecords();
    ModuleTest_LogValue(
        "cansim-channel: vectors ",
        (uint32)(CANSIMTEST_COUNT(CanSimTest_Valid) + CANSIMTEST_COUNT(CanSimTest_Dropped)));
    ModuleTest_Finish();
}
