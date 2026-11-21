/* SPDX-License-Identifier: Apache-2.0 */
/*
 * com-smoke Scenario: the Door ECU of the body network (testbed/networks/oem/body.star)
 * through Com, PduR and CanIf, on the simulated CAN bus. The Scenario plays the
 * Bcm at the other end of the bus (CanSim.h).
 *
 * TaskInit starts the stack as EcuM, CanSM and ComM would; then TaskCom runs
 * every 10 ms: Com_MainFunctionRx, Com_MainFunctionTx, then one step of the
 * Scenario, which counts these cycles.
 *
 *   1. DoorStatus (periodic, 100 ms) goes out every 10 cycles with the initial
 *      values; DoorWindow (on change) does not go out.
 *   2. LockRequest has not been received 200 ms after start: its timeout
 *      notification runs, and again every 200 ms while nothing comes.
 *   3. After Com_SendSignal, DoorStatus carries the new values (little-endian,
 *      big-endian and signed Signals); DoorWindow goes out once when WindowPos
 *      changes, not when it is written again with the same value.
 *   4. A BcmCommand from the Bcm reaches Com: notification, values.
 *   5. 200 ms after the BcmCommand without another one: timeout notification,
 *      LockRequest back to its initial value.
 *
 * Any development or runtime error reported to Det fails the Scenario.
 */
#include "CanIf.h"
#include "CanSim.h"
#include "Com.h"
#include "Det.h"
#include "Os.h"
#include "PduR.h"
#include "PduR_PBcfg.h"
#include "Scenario.h"

#define COM_SMOKE_DOOR_STATUS_ID 0x120u
#define COM_SMOKE_DOOR_WINDOW_ID 0x121u
#define COM_SMOKE_BCM_COMMAND_ID 0x200u
#define COM_SMOKE_PERIOD_CYCLES  10u /* DoorStatus: 100 ms */
#define COM_SMOKE_TIMEOUT_CYCLES 20u /* LockRequest: 200 ms */
#define COM_SMOKE_SEND_CYCLE     35u
#define COM_SMOKE_RECEIVE_CYCLE  50u
#define COM_SMOKE_LAST_CYCLE     80u

static uint32 ComSmoke_Cycle = 0u;

/* Received Frames and Com notifications, with the cycle they happened in. */
static uint32 ComSmoke_StatusCount     = 0u;
static uint32 ComSmoke_LastStatusCycle = 0u;
static uint8  ComSmoke_LastStatus[8]   = {0u};
static uint32 ComSmoke_WindowCount     = 0u;
static uint8  ComSmoke_LastWindow[2]   = {0u};
static uint32 ComSmoke_ReceivedCount   = 0u;
static uint32 ComSmoke_ReceivedCycle   = 0u;
static uint32 ComSmoke_LostCount       = 0u;
static uint32 ComSmoke_LostCycle       = 0u;

void ComSmoke_LockRequestReceived(void)
{
    ComSmoke_ReceivedCount++;
    ComSmoke_ReceivedCycle = ComSmoke_Cycle;
}

void ComSmoke_LockRequestLost(void)
{
    ComSmoke_LostCount++;
    ComSmoke_LostCycle = ComSmoke_Cycle;
}

Std_ReturnType ComSmoke_DetError(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    Scenario_LogValue("com-smoke: Det report from module ", moduleId);
    Scenario_LogValue("  instance ", instanceId);
    Scenario_LogValue("  api ", apiId);
    Scenario_LogValue("  error ", errorId);
    Scenario_Fail("a module reported an error to Det");
    Scenario_Finish();
}

int main(void)
{
    Scenario_Log("com-smoke: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    Scenario_Fail("StartOS returned");
    Scenario_Finish();
}

void ErrorHook(StatusType Error)
{
    Scenario_LogValue("com-smoke: ErrorHook, status ", (uint32)Error);
    Scenario_Fail("OS reported an error");
}

void ShutdownHook(StatusType Error)
{
    (void)Error;
    Scenario_Fail("OS shut down");
    Scenario_Finish();
}

/* What EcuM, CanSM and ComM will do: initialise, start the controller, start the I-PDU groups. */
TASK(TaskInit)
{
    Det_Init(&Det_Config);
    Det_Start();
    Can_Init(&Can_Config);
    CanIf_Init(&CanIf_InitCfgSet);
    PduR_Init(&PduR_PBConfigData);
    Com_Init(&Com_PBConfig);

    SCENARIO_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED) == E_OK);
    SCENARIO_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_ONLINE) == E_OK);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Rx, TRUE);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Tx, TRUE);
    Com_EnableReceptionDM(ComConf_ComIPduGroup_Rx);

    Scenario_Log("com-smoke: stack started");
    SCENARIO_CHECK(SetRelAlarm(AlarmCom, 10u, 10u) == E_OK);
    (void)TerminateTask();
}

/* Takes what the ECU sent in this cycle, as the Bcm would. */
static void ComSmoke_ReadBus(void)
{
    CanSim_FrameType frame;
    while (CanSim_TakeTx(&frame) == E_OK)
    {
        if ((frame.id == COM_SMOKE_DOOR_STATUS_ID) && (frame.length == 8u))
        {
            if (ComSmoke_StatusCount > 0u)
            {
                SCENARIO_CHECK((ComSmoke_Cycle - ComSmoke_LastStatusCycle) == COM_SMOKE_PERIOD_CYCLES);
            }
            ComSmoke_StatusCount++;
            ComSmoke_LastStatusCycle = ComSmoke_Cycle;
            for (uint8 i = 0u; i < 8u; i++)
            {
                ComSmoke_LastStatus[i] = frame.data[i];
            }
        }
        else if ((frame.id == COM_SMOKE_DOOR_WINDOW_ID) && (frame.length == 2u))
        {
            Scenario_LogValue("com-smoke: DoorWindow in cycle ", ComSmoke_Cycle);
            ComSmoke_WindowCount++;
            ComSmoke_LastWindow[0] = frame.data[0];
            ComSmoke_LastWindow[1] = frame.data[1];
        }
        else
        {
            Scenario_LogValue("com-smoke: unexpected frame id ", frame.id);
            Scenario_Fail("the ECU sent an unexpected frame");
        }
    }
}

static boolean ComSmoke_StatusIs(uint8 b0, uint8 b1, uint8 b2, uint8 b3)
{
    const uint8* d = ComSmoke_LastStatus;
    return ((d[0] == b0) && (d[1] == b1) && (d[2] == b2) && (d[3] == b3) && (d[4] == 0u) && (d[5] == 0u) && (d[6] == 0u)
            && (d[7] == 0u))
               ? TRUE
               : FALSE;
}

static uint8 ComSmoke_LockRequest(void)
{
    uint8 value = 0xFFu;
    SCENARIO_CHECK(Com_ReceiveSignal(ComConf_ComSignal_LockRequest, &value) == E_OK);
    return value;
}

static void ComSmoke_Step(void)
{
    ComSmoke_ReadBus();

    switch (ComSmoke_Cycle)
    {
    case COM_SMOKE_TIMEOUT_CYCLES + 5u:
    {
        Scenario_Log("com-smoke: initial values, first timeout");
        /* DoorOpen 0, DoorLocked 1, DoorAngle 0, DoorTemp -40 */
        SCENARIO_CHECK(ComSmoke_StatusCount >= 2u);
        SCENARIO_CHECK(ComSmoke_StatusIs(0x02u, 0x00u, 0x00u, 0xD8u));
        SCENARIO_CHECK(ComSmoke_WindowCount == 0u);
        Scenario_LogValue("com-smoke: LockRequest timeout in cycle ", ComSmoke_LostCycle);
        SCENARIO_CHECK(ComSmoke_LostCount == 1u);
        SCENARIO_CHECK(ComSmoke_LostCycle == COM_SMOKE_TIMEOUT_CYCLES);
        SCENARIO_CHECK(ComSmoke_LockRequest() == 0u);
        break;
    }
    case COM_SMOKE_SEND_CYCLE:
    {
        Scenario_Log("com-smoke: sending new values");
        const boolean open  = TRUE;
        const uint16  angle = 0xABCu;
        const sint8   temp  = -5;
        const uint16  pos   = 300u;
        SCENARIO_CHECK(Com_SendSignal(ComConf_ComSignal_DoorOpen, &open) == E_OK);
        SCENARIO_CHECK(Com_SendSignal(ComConf_ComSignal_DoorAngle, &angle) == E_OK);
        SCENARIO_CHECK(Com_SendSignal(ComConf_ComSignal_DoorTemp, &temp) == E_OK);
        SCENARIO_CHECK(Com_SendSignal(ComConf_ComSignal_WindowPos, &pos) == E_OK);
        break;
    }
    case COM_SMOKE_SEND_CYCLE + 2u:
    {
        const uint16 pos = 300u;
        SCENARIO_CHECK(ComSmoke_WindowCount == 1u);
        SCENARIO_CHECK((ComSmoke_LastWindow[0] == 0x2Cu) && (ComSmoke_LastWindow[1] == 0x01u));
        /* The same value again: no transmission. */
        SCENARIO_CHECK(Com_SendSignal(ComConf_ComSignal_WindowPos, &pos) == E_OK);
        break;
    }
    case COM_SMOKE_SEND_CYCLE + COM_SMOKE_PERIOD_CYCLES + 2u:
    {
        Scenario_Log("com-smoke: new values sent");
        SCENARIO_CHECK(ComSmoke_WindowCount == 1u);
        /* DoorOpen 1, DoorLocked 1; DoorAngle 0xABC: 0x0A in byte 1, 0xBC in byte 2; DoorTemp -5 */
        SCENARIO_CHECK(ComSmoke_StatusIs(0x03u, 0x0Au, 0xBCu, 0xFBu));
        break;
    }
    case COM_SMOKE_RECEIVE_CYCLE:
    {
        /* Repeated timeout while nothing comes. */
        SCENARIO_CHECK(ComSmoke_LostCount == 2u);
        SCENARIO_CHECK(ComSmoke_LostCycle == (2u * COM_SMOKE_TIMEOUT_CYCLES));
        Scenario_Log("com-smoke: Bcm sends BcmCommand");
        /* LockRequest 2, VehicleSpeed 0x1234 */
        const uint8 data[4] = {0x02u, 0x34u, 0x12u, 0x00u};
        SCENARIO_CHECK(CanSim_Inject(COM_SMOKE_BCM_COMMAND_ID, data, 4u) == E_OK);
        break;
    }
    case COM_SMOKE_RECEIVE_CYCLE + 1u:
    {
        uint16 speed = 0u;
        Scenario_LogValue("com-smoke: LockRequest notified in cycle ", ComSmoke_ReceivedCycle);
        SCENARIO_CHECK(ComSmoke_ReceivedCount == 1u);
        SCENARIO_CHECK(ComSmoke_LockRequest() == 2u);
        SCENARIO_CHECK(Com_ReceiveSignal(ComConf_ComSignal_VehicleSpeed, &speed) == E_OK);
        SCENARIO_CHECK(speed == 0x1234u);
        break;
    }
    case COM_SMOKE_LAST_CYCLE:
    {
        Scenario_Log("com-smoke: BcmCommand lost");
        Scenario_LogValue("com-smoke: LockRequest timeout in cycle ", ComSmoke_LostCycle);
        /* The reception (end of cycle COM_SMOKE_RECEIVE_CYCLE) restarted the timeout. */
        SCENARIO_CHECK(ComSmoke_LostCount == 3u);
        SCENARIO_CHECK(ComSmoke_LostCycle == (COM_SMOKE_RECEIVE_CYCLE + COM_SMOKE_TIMEOUT_CYCLES));
        SCENARIO_CHECK(ComSmoke_LockRequest() == 0u);
        SCENARIO_CHECK(ComSmoke_StatusCount >= 7u);
        Scenario_Finish();
    }
    default:
        break;
    }
}

TASK(TaskCom)
{
    ComSmoke_Cycle++;
    Com_MainFunctionRx(0u);
    Com_MainFunctionTx(0u);
    ComSmoke_Step();
    (void)TerminateTask();
}
