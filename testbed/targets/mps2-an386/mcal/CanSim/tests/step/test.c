/* SPDX-License-Identifier: Apache-2.0 */
/*
 * cansim-step: the ECU side of the step protocol (CanSim_Step.c) against the test
 * vectors of spec/step-protocol.md, section 8, on the Target, compiled as the
 * driver is. Each valid vector: the ECU side builds the records it sends from their
 * fields, byte for byte, and receives from the wire what the others ask (a hello
 * and a done, which only it sends, ask nothing). Each dropped vector asks nothing,
 * and leaves the receiver ready for the next record; so do an overlong run and empty
 * records (section 3). The pipes and the clock are
 * tested with the Door (door-step).
 */
#include "CanSim_Step.h"
#include "CanSim_StepVectors.h"
#include "ModuleTest.h"

#define CANSIMSTEPTEST_COUNT(array) ((uint8)(sizeof(array) / sizeof((array)[0])))
#define CANSIMSTEPTEST_UNTOUCHED    (0xA5u)

static void CanSimStepTest_CheckEqual(const uint8* a, const uint8* b, uint8 length)
{
    for (uint8 i = 0u; i < length; i++)
    {
        MODULE_TEST_CHECK(a[i] == b[i]);
    }
}

/* Feeds wire bytes to a receiver: what the last one asks; the others must ask nothing. */
static CanSim_StepRxKindType
    CanSimStepTest_Receive(CanSim_RxType* rx, const uint8* wire, uint8 length, CanSim_StepRxType* asked)
{
    CanSim_StepRxKindType kind = CANSIM_STEP_RX_NONE;
    for (uint8 i = 0u; i < length; i++)
    {
        MODULE_TEST_CHECK(kind == CANSIM_STEP_RX_NONE);
        kind = CanSim_StepRxByte(rx, wire[i], asked);
    }
    return kind;
}

/* The record the ECU side builds from the fields; 0 for one it never sends. */
static uint8 CanSimStepTest_Build(const CanSimStepTest_ValidType* v, uint8* out)
{
    uint8 length = 0u;
    if (v->kind == CANSIMSTEPTEST_HELLO)
    {
        MODULE_TEST_CHECK(v->version == CANSIM_STEP_VERSION);
        length = CanSim_StepHelloRecord(v->controllers, v->time_ns, v->token, out);
    }
    else if (v->kind == CANSIMSTEPTEST_DONE)
    {
        length = CanSim_StepDoneRecord(v->time_ns, out);
    }
    else if (v->kind == CANSIMSTEPTEST_FRAME)
    {
        length = CanSim_StepFrameRecord(v->controller, v->can_id, v->extended, v->data, v->data_length, out);
        CanSim_StepSetRecordTime(out, v->time_us);
    }
    else
    {
        /* only the clock side sends it */
    }
    return length;
}

static void CanSimStepTest_CheckValid(const CanSimStepTest_ValidType* v)
{
    uint8             out[CANSIMSTEPTEST_WIRE_MAX];
    uint8             wire[CANSIMSTEPTEST_WIRE_MAX];
    CanSim_RxType     rx;
    CanSim_StepRxType asked;

    ModuleTest_Log(v->name);
    for (uint8 i = 0u; i < CANSIMSTEPTEST_WIRE_MAX; i++)
    {
        out[i] = CANSIMSTEPTEST_UNTOUCHED;
    }
    uint8 length = CanSimStepTest_Build(v, out);
    if (length > 0u)
    {
        MODULE_TEST_CHECK(length == v->record_length);
        CanSimStepTest_CheckEqual(out, v->record, v->record_length);
        MODULE_TEST_CHECK(out[v->record_length] == CANSIMSTEPTEST_UNTOUCHED);
        MODULE_TEST_CHECK(CanSim_CobsEncode(out, length, wire) == v->wire_length);
        MODULE_TEST_CHECK(v->wire_length <= CANSIM_ENCODED_MAX);
        CanSimStepTest_CheckEqual(wire, v->wire, v->wire_length);
    }

    CanSim_RxInit(&rx);
    CanSim_StepRxKindType kind = CanSimStepTest_Receive(&rx, v->wire, v->wire_length, &asked);
    if (v->kind == CANSIMSTEPTEST_HELLO_REQUEST)
    {
        MODULE_TEST_CHECK(kind == CANSIM_STEP_RX_HELLO_REQUEST);
        MODULE_TEST_CHECK(asked.token == v->token);
    }
    else if (v->kind == CANSIMSTEPTEST_RUN)
    {
        MODULE_TEST_CHECK(kind == CANSIM_STEP_RX_RUN);
        MODULE_TEST_CHECK(asked.until_ns == v->time_ns);
    }
    else if (v->kind == CANSIMSTEPTEST_FRAME)
    {
        MODULE_TEST_CHECK(kind == CANSIM_STEP_RX_FRAME);
        MODULE_TEST_CHECK(asked.controller == v->controller);
        MODULE_TEST_CHECK(asked.frame.can_id == v->can_id);
        MODULE_TEST_CHECK(asked.frame.extended == v->extended);
        MODULE_TEST_CHECK(asked.frame.length == v->data_length);
        CanSimStepTest_CheckEqual(asked.frame.data, v->data, v->data_length);
    }
    else
    {
        MODULE_TEST_CHECK(kind == CANSIM_STEP_RX_NONE); /* hello, done */
    }
}

/* After bytes it must drop, a receiver still takes the next record. */
static void CanSimStepTest_CheckNextIsTaken(CanSim_RxType* rx)
{
    static const uint8 hello_request[] = {0x06u, 0x02u, 0x01u, 0x01u, 0x01u, 0x01u, 0x00u};
    CanSim_StepRxType  asked;
    MODULE_TEST_CHECK(
        CanSimStepTest_Receive(rx, hello_request, (uint8)sizeof(hello_request), &asked)
        == CANSIM_STEP_RX_HELLO_REQUEST);
}

static void CanSimStepTest_CheckDropped(const CanSimStepTest_DroppedType* v)
{
    CanSim_RxType     rx;
    CanSim_StepRxType asked;
    ModuleTest_Log(v->name);
    CanSim_RxInit(&rx);
    MODULE_TEST_CHECK(CanSimStepTest_Receive(&rx, v->wire, v->wire_length, &asked) == CANSIM_STEP_RX_NONE);
    CanSimStepTest_CheckNextIsTaken(&rx);
}

/* Spec section 3: a run longer than any record (23 bytes on the wire) is dropped,
 * and an empty record (two 0x00 in a row) is ignored. */
static void CanSimStepTest_CheckFraming(void)
{
    CanSim_RxType     rx;
    CanSim_StepRxType asked;
    ModuleTest_Log("a run longer than any record, and empty records");
    CanSim_RxInit(&rx);
    for (uint8 i = 0u; i < (CANSIM_ENCODED_MAX + 4u); i++)
    {
        MODULE_TEST_CHECK(CanSim_StepRxByte(&rx, 0x01u, &asked) == CANSIM_STEP_RX_NONE);
    }
    for (uint8 i = 0u; i < 3u; i++)
    {
        MODULE_TEST_CHECK(CanSim_StepRxByte(&rx, 0x00u, &asked) == CANSIM_STEP_RX_NONE);
    }
    CanSimStepTest_CheckNextIsTaken(&rx);
}

int main(void)
{
    for (uint8 i = 0u; i < CANSIMSTEPTEST_COUNT(CanSimStepTest_Valid); i++)
    {
        CanSimStepTest_CheckValid(&CanSimStepTest_Valid[i]);
    }
    for (uint8 i = 0u; i < CANSIMSTEPTEST_COUNT(CanSimStepTest_Dropped); i++)
    {
        CanSimStepTest_CheckDropped(&CanSimStepTest_Dropped[i]);
    }
    CanSimStepTest_CheckFraming();
    ModuleTest_LogValue(
        "cansim-step: vectors ",
        (uint32)(CANSIMSTEPTEST_COUNT(CanSimStepTest_Valid) + CANSIMSTEPTEST_COUNT(CanSimStepTest_Dropped)));
    ModuleTest_Finish();
}
