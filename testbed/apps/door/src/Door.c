/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Door ECU of the body network (testbed/networks/oem/body.star): an ECU Application, with
 * no test code. Its CAN bus is outside the emulator (adr/0008); Black-box Tests watch it
 * and the console.
 *
 *   - DoorStatus (every 100 ms): DoorOpen, DoorAngle and DoorTemp keep the values
 *     set at start; DoorLocked follows LockRequest: 1 locks, 2 unlocks, 0 keeps.
 *   - DoorWindow (on change): WindowPos changes once, 1 s after start.
 *   - Console: "LockRequest <v>" on each reception of BcmCommand, "LockRequest
 *     lost" on each timeout (200 ms without BcmCommand), and errors.
 *
 * TaskInit starts the stack as EcuM, CanSM and ComM would; TaskCom runs every
 * 10 ms.
 */
#include "Can.h"
#include "CanIf.h"
#include "Com.h"
#include "Det.h"
#include "Os.h"
#include "PduR.h"
#include "PduR_PBcfg.h"
#include "Target.h"

#define DOOR_ANGLE           0x123u
#define DOOR_TEMP            21
#define DOOR_WINDOW_CYCLE    100u /* 1 s */
#define DOOR_WINDOW_POS      512u
#define DOOR_LOCK_REQ_LOCK   1u
#define DOOR_LOCK_REQ_UNLOCK 2u

static uint32 Door_Cycle = 0u;

static void Door_Write(const char* text, uint32 value)
{
    char  digits[8];
    uint8 n = 0u;
    do
    {
        digits[n] = (char)('0' + (value % 10u));
        n++;
        value /= 10u;
    } while (value != 0u);
    char  line[48];
    uint8 pos = 0u;
    while ((*text != '\0') && (pos < (sizeof(line) - 13u)))
    {
        line[pos] = *text;
        pos++;
        text++;
    }
    while (n > 0u)
    {
        n--;
        line[pos] = digits[n];
        pos++;
    }
    line[pos]      = '\n';
    line[pos + 1u] = '\0';
    Target_ConsoleWrite(line);
}

void Door_LockRequestReceived(void)
{
    uint8 request = 0u;
    (void)Com_ReceiveSignal(ComConf_ComSignal_LockRequest, &request);
    Door_Write("LockRequest ", request);
    boolean locked = FALSE;
    switch (request)
    {
    case DOOR_LOCK_REQ_LOCK:
        locked = TRUE;
    case DOOR_LOCK_REQ_UNLOCK:
        locked = FALSE;
        (void)Com_SendSignal(ComConf_ComSignal_DoorLocked, &locked);
        break;
    default:
        break;
    }
}

void Door_LockRequestLost(void)
{
    Target_ConsoleWrite("LockRequest lost\n");
}

/* The Black-box Tests fail on any console line starting "Det error", "OS error"
 * or "OS shutdown" (testbed/blackbox/tests/common/mod.rs, Door): keep these prefixes. */
Std_ReturnType Door_DetError(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    Door_Write("Det error: module ", moduleId);
    Door_Write("  instance ", instanceId);
    Door_Write("  api ", apiId);
    Door_Write("  error ", errorId);
    return E_OK;
}

int main(void)
{
    Target_ConsoleWrite("door: starting OS\n");
    StartOS(OSDEFAULTAPPMODE);
    /* StartOS() does not return. */
    Target_Exit(1u);
}

void ErrorHook(StatusType Error)
{
    Door_Write("OS error: status ", (uint32)Error);
}

void ShutdownHook(StatusType Error)
{
    Door_Write("OS shutdown: status ", (uint32)Error);
    Target_Exit(1u);
}

/* What EcuM, CanSM and ComM would do: initialise, start the controller, start the I-PDU groups. */
TASK(TaskInit)
{
    Det_Init(&Det_Config);
    Det_Start();
    Can_Init(&Can_Config);
    CanIf_Init(&CanIf_InitCfgSet);
    PduR_Init(&PduR_PBConfigData);
    Com_Init(&Com_PBConfig);

    (void)CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED);
    (void)CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_ONLINE);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Rx, TRUE);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Tx, TRUE);
    Com_EnableReceptionDM(ComConf_ComIPduGroup_Rx);

    /* After the groups start: starting them sets every Signal to its initial value. */
    boolean open  = FALSE;
    uint16  angle = DOOR_ANGLE;
    sint8   temp  = DOOR_TEMP;
    (void)Com_SendSignal(ComConf_ComSignal_DoorOpen, &open);
    (void)Com_SendSignal(ComConf_ComSignal_DoorAngle, &angle);
    (void)Com_SendSignal(ComConf_ComSignal_DoorTemp, &temp);

    Target_ConsoleWrite("door: started\n");
    (void)SetRelAlarm(AlarmCom, 10u, 10u);
    (void)TerminateTask();
}

TASK(TaskCom)
{
    Door_Cycle++;
    if (Door_Cycle == DOOR_WINDOW_CYCLE)
    {
        uint16 position = DOOR_WINDOW_POS;
        (void)Com_SendSignal(ComConf_ComSignal_WindowPos, &position);
    }
    Com_MainFunctionRx(0u);
    Com_MainFunctionTx(0u);
    (void)TerminateTask();
}
