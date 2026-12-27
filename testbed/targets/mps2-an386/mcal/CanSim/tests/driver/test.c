/* SPDX-License-Identifier: Apache-2.0 */
/*
 * cansim-driver: the CAN driver (CanSim.c) on the Target. The test plays the OS and
 * CanIf (Os.h, CanIf_Cbk.h here), the interrupts, which it calls itself, and the
 * clock side: its host functions (Target_Host.h; the linker's --wrap) give the
 * driver the records of a script and count those it writes. Checked: hellos and
 * the done of a time already reached, the states Can_SetControllerMode and
 * Can_Write accept, the queue of mcal/README.md (8 frames, CAN_BUSY when it is
 * full), confirmations in the order written, that stopping the controller drops the
 * frames waiting, unconfirmed, and frames received only for this controller, once
 * it is started.
 */
#include "Can.h"
#include "CanIf_Cbk.h"
#include "CanSim_Step.h"
#include "ModuleTest.h"
#include "Os.h"
#include "Target_Host.h"

#define CANSIMTEST_DEPTH (8u)
#define CANSIMTEST_IN    (5u) /* the handles of the pipes */
#define CANSIMTEST_OUT   (6u)
#define CANSIMTEST_TOKEN (0xC0DE0001u)

/* CMSDK TIMER1, which the MCU Layer starts in an ECU. */
#define CANSIMTEST_TIMER_CTRL   (*(volatile uint32*)(0x40001000u))
#define CANSIMTEST_TIMER_VALUE  (*(volatile uint32*)(0x40001004u))
#define CANSIMTEST_TIMER_RELOAD (*(volatile uint32*)(0x40001008u))

void Can_CAN0_TxInterrupt(void);
void Can_StepInterrupt(void);

/* What the clock side sends next, and how many records of each type came. */
static uint8  CanSimTest_Script[256];
static uint32 CanSimTest_ScriptLength = 0u;
static uint32 CanSimTest_Hellos       = 0u;
static uint32 CanSimTest_Frames       = 0u;
static uint32 CanSimTest_Dones        = 0u;
static uint32 CanSimTest_FramesAtDone = 0u; /* the frames that came before the last done */

static uint8      CanSimTest_ReceivedCount = 0u;
static Can_IdType CanSimTest_ReceivedId;
static uint8      CanSimTest_ReceivedByte;

static uint8                   CanSimTest_Locks = 0u;
static uint8                   CanSimTest_ConfirmCount;
static PduIdType               CanSimTest_Confirmed[2u * CANSIMTEST_DEPTH];
static Can_ControllerStateType CanSimTest_Mode = CAN_CS_UNINIT;

void SuspendAllInterrupts(void)
{
    CanSimTest_Locks++;
}

void ResumeAllInterrupts(void)
{
    MODULE_TEST_CHECK(CanSimTest_Locks > 0u);
    CanSimTest_Locks--;
}

void CanIf_TxConfirmation(PduIdType CanTxPduId)
{
    if (CanSimTest_ConfirmCount < (2u * CANSIMTEST_DEPTH))
    {
        CanSimTest_Confirmed[CanSimTest_ConfirmCount] = CanTxPduId;
    }
    CanSimTest_ConfirmCount++;
}

void CanIf_RxIndication(const Can_HwType* Mailbox, const PduInfoType* PduInfoPtr)
{
    CanSimTest_ReceivedCount++;
    CanSimTest_ReceivedId   = Mailbox->CanId;
    CanSimTest_ReceivedByte = PduInfoPtr->SduDataPtr[0];
}

void CanIf_ControllerModeIndication(uint8 ControllerId, Can_ControllerStateType ControllerMode)
{
    MODULE_TEST_CHECK(ControllerId == CAN_SIM_CONTROLLER);
    CanSimTest_Mode = ControllerMode;
}

Std_ReturnType __wrap_Target_HostCommandLine(char* out, uint32 size);
uint32         __wrap_Target_HostOpen(const char* path);
uint32         __wrap_Target_HostRead(uint32 file, uint8* out, uint32 size);
Std_ReturnType __wrap_Target_HostWrite(uint32 file, const uint8* data, uint32 size);

Std_ReturnType __wrap_Target_HostCommandLine(char* out, uint32 size)
{
    static const char line[] = "step=/p";
    MODULE_TEST_CHECK(size >= sizeof(line));
    for (uint8 i = 0u; i < (uint8)sizeof(line); i++)
    {
        out[i] = line[i];
    }
    return E_OK;
}

uint32 __wrap_Target_HostOpen(const char* path)
{
    /* "/p.in" or "/p.out" */
    MODULE_TEST_CHECK((path[0] == '/') && (path[1] == 'p') && (path[2] == '.'));
    return (path[3] == 'i') ? CANSIMTEST_IN : CANSIMTEST_OUT;
}

/* The whole script at once. The driver fails when it reads and there is none. */
uint32 __wrap_Target_HostRead(uint32 file, uint8* out, uint32 size)
{
    uint32 length = CanSimTest_ScriptLength;
    MODULE_TEST_CHECK((file == CANSIMTEST_IN) && (length > 0u) && (length <= size));
    for (uint32 i = 0u; i < length; i++)
    {
        out[i] = CanSimTest_Script[i];
    }
    CanSimTest_ScriptLength = 0u;
    return length;
}

/* The driver writes each record whole. On the wire a hello (type 0) starts with the
 * COBS code 1, the others with a code and their type. */
Std_ReturnType __wrap_Target_HostWrite(uint32 file, const uint8* data, uint32 size)
{
    MODULE_TEST_CHECK((file == CANSIMTEST_OUT) && (data[size - 1u] == 0u));
    if (size == 1u)
    {
        /* the 0x00 before a hello */
    }
    else if (data[0] == 1u)
    {
        CanSimTest_Hellos++;
    }
    else if (data[1] == CANSIM_STEP_FRAME)
    {
        CanSimTest_Frames++;
    }
    else
    {
        MODULE_TEST_CHECK(data[1] == CANSIM_STEP_DONE);
        CanSimTest_Dones++;
        CanSimTest_FramesAtDone = CanSimTest_Frames;
    }
    return E_OK;
}

static void CanSimTest_Say(const uint8* record, uint8 length)
{
    CanSimTest_ScriptLength += CanSim_CobsEncode(record, length, &CanSimTest_Script[CanSimTest_ScriptLength]);
}

static void CanSimTest_SayRun(uint32 until_ns)
{
    const uint8 run[CANSIM_STEP_TIME_LENGTH] =
        {CANSIM_STEP_RUN, (uint8)until_ns, (uint8)(until_ns >> 8u), (uint8)(until_ns >> 16u), (uint8)(until_ns >> 24u)};
    CanSimTest_Say(run, (uint8)sizeof(run));
}

static void CanSimTest_SayFrame(uint8 controller, uint32 can_id, boolean extended, uint8 byte)
{
    uint8 record[CANSIM_ENCODED_MAX];
    CanSimTest_Say(record, CanSim_StepFrameRecord(controller, can_id, extended, &byte, 1u, record));
}

/* The step timer's interrupt, until the Step has ended. */
static void CanSimTest_EndStep(void)
{
    uint32 dones = CanSimTest_Dones;
    for (uint32 i = 0u; (i < 1000000u) && (CanSimTest_Dones == dones); i++)
    {
        Can_StepInterrupt();
    }
    MODULE_TEST_CHECK(CanSimTest_Dones == (dones + 1u));
}

static Std_ReturnType CanSimTest_Write(Can_HwHandleType hth, PduIdType handle, uint8 length)
{
    uint8       data[9] = {0x11u, 0x22u, 0x33u, 0x44u, 0x55u, 0x66u, 0x77u, 0x88u, 0x99u};
    Can_PduType pdu     = {.swPduHandle = handle, .length = length, .id = 0x123u, .sdu = data};
    return Can_Write(hth, &pdu);
}

/* Writes frames handle, handle + 1, ... until the queue is full: how many it took. */
static uint8 CanSimTest_Fill(PduIdType handle)
{
    uint8 written = 0u;
    while ((written <= CANSIMTEST_DEPTH) && (CanSimTest_Write(CAN_SIM_HTH, handle + written, 8u) == E_OK))
    {
        written++;
    }
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, handle + written, 8u) == CAN_BUSY);
    return written;
}

/* Sends everything waiting: the confirmations it gives. */
static uint8 CanSimTest_Drain(void)
{
    CanSimTest_ConfirmCount = 0u;
    CanSimTest_Frames       = 0u;
    Can_CAN0_TxInterrupt();
    MODULE_TEST_CHECK(CanSimTest_Frames == CanSimTest_ConfirmCount);
    MODULE_TEST_CHECK(CanSimTest_Locks == 0u);
    return CanSimTest_ConfirmCount;
}

/* Each of count frames from handle confirmed once, in the order written. */
static void CanSimTest_CheckConfirmed(PduIdType handle, uint8 count)
{
    MODULE_TEST_CHECK(CanSimTest_Drain() == count);
    for (uint8 i = 0u; (i < count) && (i < (2u * CANSIMTEST_DEPTH)); i++)
    {
        MODULE_TEST_CHECK(CanSimTest_Confirmed[i] == (PduIdType)(handle + i));
    }
}

static void CanSimTest_CheckUninit(void)
{
    ModuleTest_Log("before Can_Init");
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STARTED) == E_NOT_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 1u, 1u) == E_NOT_OK);
    MODULE_TEST_CHECK(CanSimTest_Mode == CAN_CS_UNINIT);
}

static void CanSimTest_CheckStates(void)
{
    ModuleTest_Log("controller states");
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 1u, 1u) == E_NOT_OK); /* stopped */
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER + 1u, CAN_CS_STARTED) == E_NOT_OK);
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_UNINIT) == E_NOT_OK);
    MODULE_TEST_CHECK(CanSimTest_Mode == CAN_CS_UNINIT);
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STARTED) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Mode == CAN_CS_STARTED);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HRH, 1u, 1u) == E_NOT_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 1u, 9u) == E_NOT_OK);
}

static void CanSimTest_CheckInit(void)
{
    ModuleTest_Log("Can_Init: hello, an answer to a hello request, a time already reached");
    const uint8 hello_request[CANSIM_STEP_HELLO_REQUEST_LENGTH] = {
        CANSIM_STEP_HELLO_REQUEST,
        (uint8)CANSIMTEST_TOKEN,
        (uint8)(CANSIMTEST_TOKEN >> 8u),
        (uint8)(CANSIMTEST_TOKEN >> 16u),
        (uint8)(CANSIMTEST_TOKEN >> 24u)};
    CanSimTest_Say(hello_request, (uint8)sizeof(hello_request));
    CanSimTest_SayFrame(CAN_SIM_CONTROLLER, 0x200u, FALSE, 1u); /* not started: dropped */
    CanSimTest_SayRun(0u);
    CanSimTest_SayRun(1000000u);
    Can_Init(&Can_Config);
    MODULE_TEST_CHECK(CanSimTest_Locks == 0u);
    MODULE_TEST_CHECK(CanSimTest_Hellos == 2u);
    MODULE_TEST_CHECK(CanSimTest_Dones == 1u);
    MODULE_TEST_CHECK(CanSimTest_ReceivedCount == 0u);
}

static void CanSimTest_CheckQueue(void)
{
    ModuleTest_Log("queue: 8 frames");
    MODULE_TEST_CHECK(CanSimTest_Fill(200u) == CANSIMTEST_DEPTH);
    CanSimTest_CheckConfirmed(200u, CANSIMTEST_DEPTH);
}

static void CanSimTest_CheckStop(void)
{
    ModuleTest_Log("stopping drops the frames not sent, unconfirmed");
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 300u, 8u) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 301u, 8u) == E_OK);
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STOPPED) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Mode == CAN_CS_STOPPED);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 303u, 8u) == E_NOT_OK);
    MODULE_TEST_CHECK(CanSimTest_Drain() == 0u);
    ModuleTest_Log("started again: the queue is empty");
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STARTED) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Fill(400u) == CANSIMTEST_DEPTH);
    CanSimTest_CheckConfirmed(400u, CANSIMTEST_DEPTH);
}

/* A frame still waiting when the Step ends belongs to it. */
static void CanSimTest_CheckStep(void)
{
    ModuleTest_Log("the end of a Step, and the frames of the next");
    CanSimTest_ConfirmCount = 0u;
    CanSimTest_Frames       = 0u;
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 500u, 8u) == E_OK);
    CanSimTest_SayFrame(CAN_SIM_CONTROLLER + 1u, 0x201u, FALSE, 2u); /* another controller's */
    CanSimTest_SayFrame(CAN_SIM_CONTROLLER, 0x200u, TRUE, 1u);       /* the last: its id is checked */
    CanSimTest_SayRun(4000000000u);
    CanSimTest_EndStep();
    MODULE_TEST_CHECK(CanSimTest_FramesAtDone == 1u); /* sent before the done */
    MODULE_TEST_CHECK(CanSimTest_ConfirmCount == 1u);
    MODULE_TEST_CHECK(CanSimTest_ReceivedCount == 1u);
    MODULE_TEST_CHECK(CanSimTest_ReceivedId == 0x80000200u /* bit 31: extended */);
    MODULE_TEST_CHECK(CanSimTest_ReceivedByte == 1u);
}

int main(void)
{
    CanSimTest_CheckUninit();
    CANSIMTEST_TIMER_RELOAD = 0xFFFFFFFFu;
    CANSIMTEST_TIMER_VALUE  = 0xFFFFFFFFu;
    CANSIMTEST_TIMER_CTRL   = 1u;
    CanSimTest_CheckInit();
    CanSimTest_CheckStates();
    CanSimTest_CheckQueue();
    CanSimTest_CheckStop();
    CanSimTest_CheckStep();
    ModuleTest_Finish();
}
