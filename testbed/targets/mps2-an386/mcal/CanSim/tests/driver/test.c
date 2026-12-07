/* SPDX-License-Identifier: Apache-2.0 */
/*
 * cansim-driver: the CAN driver (CanSim.c) on the Target, with no bus side: UART1
 * has no chardev, so QEMU drops what it sends. The test plays the OS and CanIf
 * (Os.h, CanIf_Cbk.h here) and the UART's Tx interrupt, which it calls itself.
 * Checked: the states Can_SetControllerMode and Can_Write accept, the queue of
 * mcal/README.md (8 records waiting, CAN_BUSY when they all are; the hello of
 * Can_Init takes one), confirmations in the order written, and that stopping the
 * controller drops the frames waiting, unconfirmed, while the one on its way out
 * finishes, unconfirmed too (spec/bus-channel.md, section 7).
 */
#include "Can.h"
#include "CanIf_Cbk.h"
#include "ModuleTest.h"
#include "Os.h"

#define CANSIMTEST_DEPTH         (8u)
/* Enough Tx interrupts to send a full queue: 8 records of at most 21 bytes. */
#define CANSIMTEST_TX_INTERRUPTS (CANSIMTEST_DEPTH * 21u + 16u)

void Can_CAN0_TxInterrupt(void);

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
    (void)Mailbox;
    (void)PduInfoPtr;
    ModuleTest_Fail("CanIf_RxIndication: no bus side sends frames");
}

void CanIf_ControllerModeIndication(uint8 ControllerId, Can_ControllerStateType ControllerMode)
{
    MODULE_TEST_CHECK(ControllerId == CAN_SIM_CONTROLLER);
    CanSimTest_Mode = ControllerMode;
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
    for (uint16 i = 0u; i < CANSIMTEST_TX_INTERRUPTS; i++)
    {
        Can_CAN0_TxInterrupt();
    }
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

static void CanSimTest_CheckQueue(void)
{
    ModuleTest_Log("queue: the hello of Can_Init and 7 frames");
    MODULE_TEST_CHECK(CanSimTest_Fill(100u) == (CANSIMTEST_DEPTH - 1u));
    CanSimTest_CheckConfirmed(100u, CANSIMTEST_DEPTH - 1u);
    ModuleTest_Log("queue: 8 frames");
    MODULE_TEST_CHECK(CanSimTest_Fill(200u) == CANSIMTEST_DEPTH);
    CanSimTest_CheckConfirmed(200u, CANSIMTEST_DEPTH);
}

static void CanSimTest_CheckStop(void)
{
    ModuleTest_Log("stopping drops the frames not sent, unconfirmed");
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 300u, 8u) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 301u, 8u) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 302u, 8u) == E_OK);
    Can_CAN0_TxInterrupt(); /* 300 is on its way out */
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STOPPED) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Mode == CAN_CS_STOPPED);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 303u, 8u) == E_NOT_OK);
    MODULE_TEST_CHECK(CanSimTest_Drain() == 0u);
    ModuleTest_Log("started again: the queue is empty");
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STARTED) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Fill(400u) == CANSIMTEST_DEPTH);
    CanSimTest_CheckConfirmed(400u, CANSIMTEST_DEPTH);
}

/* Started again at once, before the frame on its way out has finished: it alone
 * still takes a place in the queue; the frames that waited behind it are gone. */
static void CanSimTest_CheckStopKeepsOnlyTheFrameOnItsWay(void)
{
    ModuleTest_Log("stopping keeps only the frame on its way out");
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 500u, 8u) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 501u, 8u) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Write(CAN_SIM_HTH, 502u, 8u) == E_OK);
    Can_CAN0_TxInterrupt(); /* 500 is on its way out */
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STOPPED) == E_OK);
    MODULE_TEST_CHECK(Can_SetControllerMode(CAN_SIM_CONTROLLER, CAN_CS_STARTED) == E_OK);
    MODULE_TEST_CHECK(CanSimTest_Fill(600u) == (CANSIMTEST_DEPTH - 1u));
    CanSimTest_CheckConfirmed(600u, CANSIMTEST_DEPTH - 1u); /* 500 finishes, unconfirmed */
}

int main(void)
{
    CanSimTest_CheckUninit();
    Can_Init(&Can_Config);
    MODULE_TEST_CHECK(CanSimTest_Locks == 0u);
    CanSimTest_CheckStates();
    CanSimTest_CheckQueue();
    CanSimTest_CheckStop();
    CanSimTest_CheckStopKeepsOnlyTheFrameOnItsWay();
    ModuleTest_Finish();
}
