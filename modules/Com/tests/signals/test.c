/* SPDX-License-Identifier: Apache-2.0 */
/*
 * com-signals Module Test: Com on its own (network.star). The test stands in for
 * PduR: PduR_Transmit records what Com sends and the test confirms it
 * (Com_TxConfirmation), and the test gives Com the Command PDU itself
 * (Com_RxIndication), as PduR would. It also stands in for CanIf, which nothing
 * calls once PduR is stood in for.
 *
 * TaskInit starts Det and Com; then TaskCom runs every 10 ms: Com_MainFunctionRx,
 * Com_MainFunctionTx, then one step of the test, which counts these cycles.
 *
 *   1. Status (periodic, 100 ms) goes out every 10 cycles with the initial
 *      values; Window (on change) does not go out.
 *   2. Request has not been received 200 ms after start: its timeout
 *      notification runs, Request reads its initial value, and the notification
 *      runs again every 200 ms while nothing comes.
 *   3. After Com_SendSignal, Status carries the new values (little-endian,
 *      big-endian and signed Signals); Window goes out once when Position
 *      changes, not when it is written again with the same value.
 *   4. A Command reaches Com: notification, values.
 *   5. 200 ms after the Command without another one: timeout notification,
 *      Request back to its initial value (on_timeout = "init"). Tank, received
 *      with the Command, is lost too, but Level keeps its value ("keep").
 *
 * Any development or runtime error reported to Det fails the Module Test.
 */
#include "Com.h"
#include "Com_Cbk.h"
#include "Det.h"
#include "ModuleTest.h"
#include "Os.h"
#include "PduR.h"
#include "PduR_PBcfg.h"

#define COM_SIGNALS_PERIOD_CYCLES  10u /* Status: 100 ms */
#define COM_SIGNALS_TIMEOUT_CYCLES 20u /* Request: 200 ms */
#define COM_SIGNALS_SEND_CYCLE     35u
#define COM_SIGNALS_RECEIVE_CYCLE  50u
#define COM_SIGNALS_LAST_CYCLE     80u
#define COM_SIGNALS_SENT_DEPTH     8u

static uint32 ComSignals_Cycle = 0u;

/* What Com handed to PduR and the test has not looked at yet. */
typedef struct
{
    PduIdType id;
    uint8     length;
    uint8     data[8];
} ComSignals_SentType;

static ComSignals_SentType ComSignals_Sent[COM_SIGNALS_SENT_DEPTH];
static uint8               ComSignals_SentCount = 0u;

/* PDUs sent and Com notifications, with the cycle they happened in. */
static uint32 ComSignals_StatusCount     = 0u;
static uint32 ComSignals_LastStatusCycle = 0u;
static uint8  ComSignals_LastStatus[8]   = {0u};
static uint32 ComSignals_WindowCount     = 0u;
static uint8  ComSignals_LastWindow[2]   = {0u};
static uint32 ComSignals_ReceivedCount   = 0u;
static uint32 ComSignals_ReceivedCycle   = 0u;
static uint32 ComSignals_LostCount       = 0u;
static uint32 ComSignals_LostCycle       = 0u;
static uint32 ComSignals_LevelLostCount  = 0u;
static uint32 ComSignals_LevelLostCycle  = 0u;

/* ---- standing in for PduR -------------------------------------------------- */

Std_ReturnType PduR_Transmit(PduIdType TxPduId, const PduInfoType* PduInfoPtr)
{
    Std_ReturnType result = E_NOT_OK;
    if ((ComSignals_SentCount < COM_SIGNALS_SENT_DEPTH) && (PduInfoPtr->SduLength <= 8u))
    {
        ComSignals_SentType* sent = &ComSignals_Sent[ComSignals_SentCount];
        sent->id                  = TxPduId;
        sent->length              = (uint8)PduInfoPtr->SduLength;
        for (uint8 i = 0u; i < sent->length; i++)
        {
            sent->data[i] = PduInfoPtr->SduDataPtr[i];
        }
        ComSignals_SentCount++;
        result = E_OK;
    }
    else
    {
        ModuleTest_Fail("Com sent more PDUs in one cycle than the test holds");
    }
    return result;
}

/* ---- Com notifications, Det and OS hooks -------------------------------------- */

void ComSignals_RequestReceived(void)
{
    ComSignals_ReceivedCount++;
    ComSignals_ReceivedCycle = ComSignals_Cycle;
}

void ComSignals_RequestLost(void)
{
    ComSignals_LostCount++;
    ComSignals_LostCycle = ComSignals_Cycle;
}

void ComSignals_LevelLost(void)
{
    ComSignals_LevelLostCount++;
    ComSignals_LevelLostCycle = ComSignals_Cycle;
}

Std_ReturnType ComSignals_DetError(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    ModuleTest_LogValue("com-signals: Det report from module ", moduleId);
    ModuleTest_LogValue("  instance ", instanceId);
    ModuleTest_LogValue("  api ", apiId);
    ModuleTest_LogValue("  error ", errorId);
    ModuleTest_Fail("a module reported an error to Det");
    ModuleTest_Finish();
}

int main(void)
{
    ModuleTest_Log("com-signals: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

void ErrorHook(StatusType Error)
{
    ModuleTest_LogValue("com-signals: ErrorHook, status ", (uint32)Error);
    ModuleTest_Fail("OS reported an error");
}

void ShutdownHook(StatusType Error)
{
    (void)Error;
    ModuleTest_Fail("OS shut down");
    ModuleTest_Finish();
}

/* What EcuM and ComM would do: initialise, start the I-PDU groups. */
TASK(TaskInit)
{
    Det_Init(&Det_Config);
    Det_Start();
    Com_Init(&Com_PBConfig);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Rx, TRUE);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Tx, TRUE);
    Com_EnableReceptionDM(ComConf_ComIPduGroup_Rx);

    ModuleTest_Log("com-signals: Com started");
    MODULE_TEST_CHECK(SetRelAlarm(AlarmCom, 10u, 10u) == E_OK);
    (void)TerminateTask();
}

/* Takes what Com sent in this cycle and confirms it, as PduR would. */
static void ComSignals_TakeSent(void)
{
    for (uint8 n = 0u; n < ComSignals_SentCount; n++)
    {
        const ComSignals_SentType* sent = &ComSignals_Sent[n];
        if ((sent->id == PduRConf_PduRSrcPdu_Status) && (sent->length == 8u))
        {
            if (ComSignals_StatusCount > 0u)
            {
                MODULE_TEST_CHECK((ComSignals_Cycle - ComSignals_LastStatusCycle) == COM_SIGNALS_PERIOD_CYCLES);
            }
            ComSignals_StatusCount++;
            ComSignals_LastStatusCycle = ComSignals_Cycle;
            for (uint8 i = 0u; i < 8u; i++)
            {
                ComSignals_LastStatus[i] = sent->data[i];
            }
            Com_TxConfirmation(ComConf_ComIPdu_Status, E_OK);
        }
        else if ((sent->id == PduRConf_PduRSrcPdu_Window) && (sent->length == 2u))
        {
            ModuleTest_LogValue("com-signals: Window in cycle ", ComSignals_Cycle);
            ComSignals_WindowCount++;
            ComSignals_LastWindow[0] = sent->data[0];
            ComSignals_LastWindow[1] = sent->data[1];
            Com_TxConfirmation(ComConf_ComIPdu_Window, E_OK);
        }
        else
        {
            ModuleTest_LogValue("com-signals: unexpected PDU ", sent->id);
            ModuleTest_Fail("Com sent an unexpected PDU");
        }
    }
    ComSignals_SentCount = 0u;
}

static boolean ComSignals_StatusIs(uint8 b0, uint8 b1, uint8 b2, uint8 b3)
{
    const uint8* d = ComSignals_LastStatus;
    return ((d[0] == b0) && (d[1] == b1) && (d[2] == b2) && (d[3] == b3) && (d[4] == 0u) && (d[5] == 0u) && (d[6] == 0u)
            && (d[7] == 0u))
               ? TRUE
               : FALSE;
}

static uint8 ComSignals_Request(void)
{
    uint8 value = 0xFFu;
    MODULE_TEST_CHECK(Com_ReceiveSignal(ComConf_ComSignal_Request, &value) == E_OK);
    return value;
}

static uint8 ComSignals_Level(void)
{
    uint8 value = 0xFFu;
    MODULE_TEST_CHECK(Com_ReceiveSignal(ComConf_ComSignal_Level, &value) == E_OK);
    return value;
}

static void ComSignals_Step(void)
{
    ComSignals_TakeSent();

    switch (ComSignals_Cycle)
    {
    case COM_SIGNALS_TIMEOUT_CYCLES + 5u:
    {
        ModuleTest_Log("com-signals: initial values, first timeout");
        /* Open 0, Locked 1, Angle 0, Temp -40 */
        MODULE_TEST_CHECK(ComSignals_StatusCount >= 2u);
        MODULE_TEST_CHECK(ComSignals_StatusIs(0x02u, 0x00u, 0x00u, 0xD8u));
        MODULE_TEST_CHECK(ComSignals_WindowCount == 0u);
        ModuleTest_LogValue("com-signals: Request timeout in cycle ", ComSignals_LostCycle);
        MODULE_TEST_CHECK(ComSignals_LostCount == 1u);
        MODULE_TEST_CHECK(ComSignals_LostCycle == COM_SIGNALS_TIMEOUT_CYCLES);
        MODULE_TEST_CHECK(ComSignals_Request() == 0u);
        MODULE_TEST_CHECK(ComSignals_LevelLostCount == 1u);
        MODULE_TEST_CHECK(ComSignals_Level() == 7u);
        break;
    }
    case COM_SIGNALS_SEND_CYCLE:
    {
        ModuleTest_Log("com-signals: sending new values");
        const boolean open  = TRUE;
        const uint16  angle = 0xABCu;
        const sint8   temp  = -5;
        const uint16  pos   = 300u;
        MODULE_TEST_CHECK(Com_SendSignal(ComConf_ComSignal_Open, &open) == E_OK);
        MODULE_TEST_CHECK(Com_SendSignal(ComConf_ComSignal_Angle, &angle) == E_OK);
        MODULE_TEST_CHECK(Com_SendSignal(ComConf_ComSignal_Temp, &temp) == E_OK);
        MODULE_TEST_CHECK(Com_SendSignal(ComConf_ComSignal_Position, &pos) == E_OK);
        break;
    }
    case COM_SIGNALS_SEND_CYCLE + 2u:
    {
        const uint16 pos = 300u;
        MODULE_TEST_CHECK(ComSignals_WindowCount == 1u);
        /* 300: 0x2C in byte 0, 0x01 in byte 1 */
        MODULE_TEST_CHECK((ComSignals_LastWindow[0] == 0x2Cu) && (ComSignals_LastWindow[1] == 0x01u));
        /* The same value again: no transmission. */
        MODULE_TEST_CHECK(Com_SendSignal(ComConf_ComSignal_Position, &pos) == E_OK);
        break;
    }
    case COM_SIGNALS_SEND_CYCLE + COM_SIGNALS_PERIOD_CYCLES + 2u:
    {
        ModuleTest_Log("com-signals: new values sent");
        MODULE_TEST_CHECK(ComSignals_WindowCount == 1u);
        /* Open 1, Locked 1; Angle 0xABC: 0x0A in byte 1, 0xBC in byte 2; Temp -5 */
        MODULE_TEST_CHECK(ComSignals_StatusIs(0x03u, 0x0Au, 0xBCu, 0xFBu));
        break;
    }
    case COM_SIGNALS_RECEIVE_CYCLE:
    {
        /* Repeated timeout while nothing comes. */
        MODULE_TEST_CHECK(ComSignals_LostCount == 2u);
        MODULE_TEST_CHECK(ComSignals_LostCycle == (2u * COM_SIGNALS_TIMEOUT_CYCLES));
        ModuleTest_Log("com-signals: Command received");
        /* Request 2, Speed 0x1234 */
        uint8             data[4] = {0x02u, 0x34u, 0x12u, 0x00u};
        const PduInfoType pdu     = {.SduDataPtr = data, .MetaDataPtr = NULL_PTR, .SduLength = 4u};
        Com_RxIndication(ComConf_ComIPdu_Command, &pdu);

        uint8             level = 42u;
        const PduInfoType tank  = {.SduDataPtr = &level, .MetaDataPtr = NULL_PTR, .SduLength = 1u};
        Com_RxIndication(ComConf_ComIPdu_Tank, &tank);
        ComSignals_LevelLostCount = 0u;
        break;
    }
    case COM_SIGNALS_RECEIVE_CYCLE + 1u:
    {
        uint16 speed = 0u;
        ModuleTest_LogValue("com-signals: Request notified in cycle ", ComSignals_ReceivedCycle);
        MODULE_TEST_CHECK(ComSignals_ReceivedCount == 1u);
        MODULE_TEST_CHECK(ComSignals_Request() == 2u);
        MODULE_TEST_CHECK(Com_ReceiveSignal(ComConf_ComSignal_Speed, &speed) == E_OK);
        MODULE_TEST_CHECK(speed == 0x1234u);
        MODULE_TEST_CHECK(ComSignals_Level() == 42u);
        break;
    }
    case COM_SIGNALS_LAST_CYCLE:
    {
        ModuleTest_Log("com-signals: Command lost");
        ModuleTest_LogValue("com-signals: Request timeout in cycle ", ComSignals_LostCycle);
        /* The reception (end of cycle COM_SIGNALS_RECEIVE_CYCLE) restarted the timeout. */
        MODULE_TEST_CHECK(ComSignals_LostCount == 3u);
        MODULE_TEST_CHECK(ComSignals_LostCycle == (COM_SIGNALS_RECEIVE_CYCLE + COM_SIGNALS_TIMEOUT_CYCLES));
        MODULE_TEST_CHECK(ComSignals_Request() == 0u);
        /* Tank is lost too, in the same cycle, but Level keeps its last value. */
        MODULE_TEST_CHECK(ComSignals_LevelLostCount == 1u);
        MODULE_TEST_CHECK(ComSignals_LevelLostCycle == ComSignals_LostCycle);
        MODULE_TEST_CHECK(ComSignals_Level() == 42u);
        MODULE_TEST_CHECK(ComSignals_StatusCount >= 7u);
        ModuleTest_Finish();
    }
    default:
        break;
    }
}

TASK(TaskCom)
{
    ComSignals_Cycle++;
    Com_MainFunctionRx(0u);
    Com_MainFunctionTx(0u);
    ComSignals_Step();
    (void)TerminateTask();
}
