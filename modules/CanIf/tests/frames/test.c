/* SPDX-License-Identifier: Apache-2.0 */
/*
 * canif-frames Module Test: CanIf on its own (network.star). The test plays the
 * CAN driver below it (driver/Can.h: Can_Write records each frame) and stands in
 * for PduR above it (PduR_CanIfRxIndication, PduR_CanIfTxConfirmation), and calls
 * CanIf's callbacks itself, as the driver would.
 *
 *   1. CanIf_SetControllerMode(STARTED) reaches the driver; with
 *      CanIf_SetPduMode(ONLINE), both return E_OK.
 *   2. CanIf_Transmit of each sent PDU reaches Can_Write on the transmit object,
 *      with the Frame's CAN id and length and the same bytes; nothing else is
 *      written.
 *   3. CanIf_TxConfirmation of a written frame reaches PduR with PduR's id for it.
 *   4. CanIf_RxIndication of each received Frame's CAN id reaches PduR with
 *      PduR's id and the same bytes.
 *   5. A frame with an unknown CAN id is dropped; one shorter than its Frame is
 *      dropped and reported to Det (CANIF_E_INVALID_DATA_LENGTH).
 *   6. After CanIf_SetPduMode(OFFLINE), CanIf_Transmit is refused and reported to
 *      Det (CANIF_E_STOPPED).
 *   7. The controller stopped, asleep, and after a bus-off: CanIf_Transmit is
 *      refused (CANIF_E_STOPPED) and nothing reaches the driver, CanIf_SetPduMode
 *      is refused, a frame written but not confirmed is confirmed to PduR with
 *      E_NOT_OK, once. A frame the driver still receives reaches PduR when
 *      stopped or after a bus-off, not asleep. Started again, the PDU mode is not
 *      ONLINE by itself. Nobody above CanIf hears of a bus-off or a mode: CanIf
 *      has no such layer yet.
 *   8. In TX_OFFLINE, received Frames still reach PduR; in OFFLINE they do not.
 *   9. The driver refuses a mode or a frame: so does CanIf, and nothing changes.
 *  10. A longer frame than its Frame is received whole; a longer PDU is cut to its
 *      Frame's length, and one longer than 8 bytes is refused and reported.
 *  11. Wrong arguments, and calls before CanIf_Init, are reported to Det and do
 *      nothing.
 *
 * A Det report the test does not expect fails it, as does any OS error.
 */
#include "Can.h"
#include "CanIf.h"
#include "CanIf_Can.h"
#include "CanIf_DetError.h"
#include "Det.h"
#include "ModuleTest.h"
#include "Os.h"
#include "PduR_CanIf.h"

#define CANIF_FRAMES_HTH        ((Can_HwHandleType)0u) /* target.star: transmit_object */
#define CANIF_FRAMES_HRH        ((Can_HwHandleType)1u) /* target.star: receive_object */
#define CANIF_FRAMES_CONTROLLER 0u
#define CANIF_FRAMES_UNKNOWN_ID ((Can_IdType)0x300u)

/* The last call the test received, of each kind. */
typedef struct
{
    uint32           count;
    PduIdType        id;
    Can_IdType       canId;
    Can_HwHandleType hth;
    Std_ReturnType   result;
    uint8            length;
    uint8            data[8];
} CanIfFrames_CallType;

static CanIfFrames_CallType    CanIfFrames_Written;
static CanIfFrames_CallType    CanIfFrames_PduRRx;
static CanIfFrames_CallType    CanIfFrames_PduRTxConfirmation;
static uint32                  CanIfFrames_ModeCount = 0u;
static Can_ControllerStateType CanIfFrames_Mode      = CAN_CS_UNINIT;
/* What the driver answers. */
static Std_ReturnType CanIfFrames_DriverResult = E_OK;

static void CanIfFrames_Copy(CanIfFrames_CallType* call, const uint8* data, uint32 length)
{
    call->length = 0u;
    if ((data != NULL_PTR) && (length <= 8u))
    {
        call->length = (uint8)length;
        for (uint8 i = 0u; i < call->length; i++)
        {
            call->data[i] = data[i];
        }
    }
}

static boolean CanIfFrames_Same(const CanIfFrames_CallType* call, const uint8* data, uint8 length)
{
    boolean same = (call->length == length) ? TRUE : FALSE;
    for (uint8 i = 0u; (same == TRUE) && (i < length); i++)
    {
        same = (call->data[i] == data[i]) ? TRUE : FALSE;
    }
    return same;
}

/* ---- playing the CAN driver --------------------------------------------------- */

Std_ReturnType Can_SetControllerMode(uint8 Controller, Can_ControllerStateType Transition)
{
    if (CanIfFrames_DriverResult != E_OK)
    {
        return CanIfFrames_DriverResult;
    }
    CanIfFrames_ModeCount++;
    CanIfFrames_Mode = Transition;
    /* A real driver indicates the new mode once the controller is in it. */
    CanIf_ControllerModeIndication(Controller, Transition);
    return E_OK;
}

Std_ReturnType Can_Write(Can_HwHandleType Hth, const Can_PduType* PduInfo)
{
    if (CanIfFrames_DriverResult != E_OK)
    {
        return CanIfFrames_DriverResult;
    }
    CanIfFrames_Written.count++;
    CanIfFrames_Written.hth   = Hth;
    CanIfFrames_Written.canId = PduInfo->id;
    CanIfFrames_Written.id    = PduInfo->swPduHandle;
    CanIfFrames_Copy(&CanIfFrames_Written, PduInfo->sdu, PduInfo->length);
    return E_OK;
}

Std_ReturnType Can_GetControllerErrorState(uint8 ControllerId, Can_ErrorStateType* ErrorStatePtr)
{
    (void)ControllerId;
    *ErrorStatePtr = CAN_ERRORSTATE_ACTIVE;
    return E_OK;
}

Std_ReturnType Can_GetControllerRxErrorCounter(uint8 ControllerId, uint8* RxErrorCounterPtr)
{
    (void)ControllerId;
    *RxErrorCounterPtr = 0u;
    return E_OK;
}

Std_ReturnType Can_GetControllerTxErrorCounter(uint8 ControllerId, uint8* TxErrorCounterPtr)
{
    (void)ControllerId;
    *TxErrorCounterPtr = 0u;
    return E_OK;
}

void ErrorHook(StatusType Error)
{
    ModuleTest_LogValue("canif-frames: ErrorHook, status ", (uint32)Error);
    ModuleTest_Fail("OS reported an error");
}

/* ---- standing in for PduR ----------------------------------------------------- */

void PduR_IfRxIndication(PduIdType RxPduId, const PduInfoType* PduInfoPtr)
{
    CanIfFrames_PduRRx.count++;
    CanIfFrames_PduRRx.id = RxPduId;
    CanIfFrames_Copy(&CanIfFrames_PduRRx, PduInfoPtr->SduDataPtr, PduInfoPtr->SduLength);
}

void PduR_IfTxConfirmation(PduIdType TxPduId, Std_ReturnType result)
{
    CanIfFrames_PduRTxConfirmation.count++;
    CanIfFrames_PduRTxConfirmation.id     = TxPduId;
    CanIfFrames_PduRTxConfirmation.result = result;
}

/* ---- Det ------------------------------------------------------------------------ */

/* The next Det report must be CanIf's, from api, with error. */
static boolean CanIfFrames_DetExpected = FALSE;
static uint8   CanIfFrames_DetApi      = 0u;
static uint8   CanIfFrames_DetErrorId  = 0u;

static void CanIfFrames_ExpectDet(uint8 api, uint8 error)
{
    CanIfFrames_DetExpected = TRUE;
    CanIfFrames_DetApi      = api;
    CanIfFrames_DetErrorId  = error;
}

Std_ReturnType CanIfFrames_DetError(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    if ((CanIfFrames_DetExpected == FALSE) || (moduleId != CANIF_MODULE_ID) || (apiId != CanIfFrames_DetApi)
        || (errorId != CanIfFrames_DetErrorId))
    {
        ModuleTest_LogValue("canif-frames: unexpected Det report from module ", moduleId);
        ModuleTest_LogValue("  instance ", instanceId);
        ModuleTest_LogValue("  api ", apiId);
        ModuleTest_LogValue("  error ", errorId);
        ModuleTest_Fail("a module reported an unexpected error to Det");
        ModuleTest_Finish();
    }
    CanIfFrames_DetExpected = FALSE;
    /* E_NOT_OK: Det lets execution go on (E_OK would stop it). */
    return E_NOT_OK;
}

/* ---- the test -------------------------------------------------------------------- */

static void CanIfFrames_Transmit(PduIdType canIfId, Can_IdType canId, uint8 length, PduIdType pdurId)
{
    uint8 data[8]              = {0x11u, 0x22u, 0x33u, 0x44u, 0x55u, 0x66u, 0x77u, 0x88u};
    data[0]                    = (uint8)(0xA0u + canIfId);
    const PduInfoType info     = {.SduDataPtr = data, .MetaDataPtr = NULL_PTR, .SduLength = length};
    const uint32      written  = CanIfFrames_Written.count;
    const uint32      confirms = CanIfFrames_PduRTxConfirmation.count;

    MODULE_TEST_CHECK(CanIf_Transmit(canIfId, &info) == E_OK);
    MODULE_TEST_CHECK(CanIfFrames_Written.count == (written + 1u));
    MODULE_TEST_CHECK(CanIfFrames_Written.hth == CANIF_FRAMES_HTH);
    MODULE_TEST_CHECK(CanIfFrames_Written.canId == canId);
    MODULE_TEST_CHECK(CanIfFrames_Same(&CanIfFrames_Written, data, length));

    /* The driver confirms the frame with the handle CanIf gave it. */
    CanIf_TxConfirmation(CanIfFrames_Written.id);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.count == (confirms + 1u));
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.id == pdurId);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.result == E_OK);
}

static void CanIfFrames_Indicate(Can_IdType canId, const uint8* data, uint8 length)
{
    const Can_HwType  mailbox = {.CanId = canId, .Hoh = CANIF_FRAMES_HRH, .ControllerId = CANIF_FRAMES_CONTROLLER};
    const PduInfoType info    = {.SduDataPtr = (uint8*)data, .MetaDataPtr = NULL_PTR, .SduLength = length};
    CanIf_RxIndication(&mailbox, &info);
}

static void CanIfFrames_Receive(Can_IdType canId, uint8 length, PduIdType pdurId)
{
    uint8 data[8]      = {0x01u, 0x02u, 0x03u, 0x04u, 0x05u, 0x06u, 0x07u, 0x08u};
    data[0]            = (uint8)(0xB0u + pdurId);
    const uint32 count = CanIfFrames_PduRRx.count;

    CanIfFrames_Indicate(canId, data, length);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == (count + 1u));
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.id == pdurId);
    MODULE_TEST_CHECK(CanIfFrames_Same(&CanIfFrames_PduRRx, data, length));
}

/* call, which returns result, is reported to Det by api with error. */
#define CANIF_FRAMES_REPORTED(api, error, result, call)      \
    do                                                       \
    {                                                        \
        CanIfFrames_ExpectDet((api), (error));               \
        MODULE_TEST_CHECK((call) == (result));               \
        MODULE_TEST_CHECK(CanIfFrames_DetExpected == FALSE); \
    } while (0)

/* The same for a call that returns nothing. */
#define CANIF_FRAMES_REPORTED_VOID(api, error, call)         \
    do                                                       \
    {                                                        \
        CanIfFrames_ExpectDet((api), (error));               \
        call;                                                \
        MODULE_TEST_CHECK(CanIfFrames_DetExpected == FALSE); \
    } while (0)

static uint8             CanIfFrames_Bytes[8] = {0x10u, 0x20u, 0x30u, 0x40u, 0x50u, 0x60u, 0x70u, 0x80u};
static const PduInfoType CanIfFrames_TwoBytes = {
    .SduDataPtr  = CanIfFrames_Bytes,
    .MetaDataPtr = NULL_PTR,
    .SduLength   = 2u};

static void CanIfFrames_CheckModes(Can_ControllerStateType controller, CanIf_PduModeType pdu)
{
    Can_ControllerStateType controllerMode = CAN_CS_UNINIT;
    CanIf_PduModeType       pduMode        = CANIF_OFFLINE;
    MODULE_TEST_CHECK(CanIf_GetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, &controllerMode) == E_OK);
    MODULE_TEST_CHECK(controllerMode == controller);
    MODULE_TEST_CHECK(CanIf_GetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, &pduMode) == E_OK);
    MODULE_TEST_CHECK(pduMode == pdu);
}

static void CanIfFrames_Online(void)
{
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED) == E_OK);
    MODULE_TEST_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_ONLINE) == E_OK);
    CanIfFrames_CheckModes(CAN_CS_STARTED, CANIF_ONLINE);
}

static void CanIfFrames_CheckTransmitRefused(void)
{
    const uint32 written = CanIfFrames_Written.count;
    CANIF_FRAMES_REPORTED(
        CANIF_TRANSMIT_ID,
        CANIF_E_STOPPED,
        E_NOT_OK,
        CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &CanIfFrames_TwoBytes));
    MODULE_TEST_CHECK(CanIfFrames_Written.count == written);
}

typedef enum
{
    CANIF_FRAMES_STOP,
    CANIF_FRAMES_SLEEP,
    CANIF_FRAMES_BUS_OFF
} CanIfFrames_LeaveType;

/* From online: how the controller leaves STARTED, and what CanIf's modes are then. */
static void CanIfFrames_Leave(CanIfFrames_LeaveType how, Can_ControllerStateType controller, CanIf_PduModeType pdu)
{
    const uint32 confirms = CanIfFrames_PduRTxConfirmation.count;

    /* Written, and not confirmed when the controller stops. */
    MODULE_TEST_CHECK(CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &CanIfFrames_TwoBytes) == E_OK);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.count == confirms);

    if (how == CANIF_FRAMES_BUS_OFF)
    {
        CanIf_ControllerBusOff(CANIF_FRAMES_CONTROLLER);
    }
    else
    {
        MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, controller) == E_OK);
        MODULE_TEST_CHECK(CanIfFrames_Mode == controller);
    }
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.count == (confirms + 1u));
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.id == PduRConf_PduRDestPdu_TxShort);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.result == E_NOT_OK);
    CanIfFrames_CheckModes(controller, pdu);

    CanIfFrames_CheckTransmitRefused();
    MODULE_TEST_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_ONLINE) == E_NOT_OK);
    CanIfFrames_CheckModes(controller, pdu);

    /* A frame the driver still hands over: CanIf goes by its PDU mode, TX_OFFLINE
     * when stopped, OFFLINE when asleep. */
    const uint32 received = CanIfFrames_PduRRx.count;
    CanIfFrames_Indicate(0x201u, CanIfFrames_Bytes, 1u);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == (received + ((pdu == CANIF_OFFLINE) ? 0u : 1u)));

    /* A confirmation the driver still gives for that frame is not told twice. */
    CanIf_TxConfirmation(CanIfConf_CanIfTxPduCfg_TxShort);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.count == (confirms + 1u));
}

static void CanIfFrames_ControllerModes(void)
{
    ModuleTest_Log("canif-frames: stopped");
    CanIfFrames_Online();
    CanIfFrames_Leave(CANIF_FRAMES_STOP, CAN_CS_STOPPED, CANIF_TX_OFFLINE);

    /* Started again, sending waits for the PDU mode. */
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED) == E_OK);
    CanIfFrames_CheckModes(CAN_CS_STARTED, CANIF_TX_OFFLINE);
    CanIfFrames_CheckTransmitRefused();
    CanIfFrames_Receive(0x200u, 4u, PduRConf_PduRSrcPdu_RxLong);

    ModuleTest_Log("canif-frames: bus-off");
    CanIfFrames_Online();
    CanIfFrames_Leave(CANIF_FRAMES_BUS_OFF, CAN_CS_STOPPED, CANIF_TX_OFFLINE);
    CanIfFrames_Online();
    CanIfFrames_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, 0x101u, 2u, PduRConf_PduRDestPdu_TxShort);

    ModuleTest_Log("canif-frames: asleep");
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STOPPED) == E_OK);
    CanIfFrames_Online();
    /* A real driver only goes to sleep from STOPPED; CanIf leaves that check to it. */
    CanIfFrames_Leave(CANIF_FRAMES_SLEEP, CAN_CS_SLEEP, CANIF_OFFLINE);
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STOPPED) == E_OK);
    CanIfFrames_CheckModes(CAN_CS_STOPPED, CANIF_TX_OFFLINE);

    ModuleTest_Log("canif-frames: the driver refuses");
    CanIfFrames_Online();
    const uint32 confirms    = CanIfFrames_PduRTxConfirmation.count;
    CanIfFrames_DriverResult = E_NOT_OK;
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STOPPED) == E_NOT_OK);
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_SLEEP) == E_NOT_OK);
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED) == E_NOT_OK);
    CanIfFrames_CheckModes(CAN_CS_STARTED, CANIF_ONLINE);
    MODULE_TEST_CHECK(CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &CanIfFrames_TwoBytes) == E_NOT_OK);
    CanIfFrames_DriverResult = CAN_BUSY;
    MODULE_TEST_CHECK(CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &CanIfFrames_TwoBytes) == E_NOT_OK);
    CanIfFrames_DriverResult = E_OK;
    /* Neither frame was accepted: neither is confirmed. */
    CanIf_TxConfirmation(CanIfConf_CanIfTxPduCfg_TxShort);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.count == confirms);
}

static void CanIfFrames_PduModes(void)
{
    ModuleTest_Log("canif-frames: PDU modes");
    CanIfFrames_Online();
    MODULE_TEST_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_TX_OFFLINE) == E_OK);
    CanIfFrames_CheckTransmitRefused();
    CanIfFrames_Receive(0x201u, 1u, PduRConf_PduRSrcPdu_RxShort);

    MODULE_TEST_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_OFFLINE) == E_OK);
    CanIfFrames_CheckTransmitRefused();
    const uint32 received = CanIfFrames_PduRRx.count;
    CanIfFrames_Indicate(0x201u, CanIfFrames_Bytes, 1u);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == received);
}

static void CanIfFrames_Lengths(void)
{
    ModuleTest_Log("canif-frames: longer than the Frame");
    CanIfFrames_Online();
    CanIfFrames_Receive(0x201u, 8u, PduRConf_PduRSrcPdu_RxShort);

    const PduInfoType eight = {.SduDataPtr = CanIfFrames_Bytes, .MetaDataPtr = NULL_PTR, .SduLength = 8u};
    MODULE_TEST_CHECK(CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &eight) == E_OK);
    MODULE_TEST_CHECK(CanIfFrames_Same(&CanIfFrames_Written, CanIfFrames_Bytes, 2u));
    CanIf_TxConfirmation(CanIfFrames_Written.id);

    /* Longer than any CAN frame: refused. */
    const uint32      written = CanIfFrames_Written.count;
    const PduInfoType nine    = {.SduDataPtr = CanIfFrames_Bytes, .MetaDataPtr = NULL_PTR, .SduLength = 9u};
    CANIF_FRAMES_REPORTED(
        CANIF_TRANSMIT_ID,
        CANIF_E_DATA_LENGTH_MISMATCH,
        E_NOT_OK,
        CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &nine));
    MODULE_TEST_CHECK(CanIfFrames_Written.count == written);
}

/* A received frame described wrongly in one way each time. */
static void CanIfFrames_WrongReception(Can_IdType canId, Can_HwHandleType hoh, uint8 controller, uint8 error)
{
    const Can_HwType mailbox = {.CanId = canId, .Hoh = hoh, .ControllerId = controller};
    CANIF_FRAMES_REPORTED_VOID(CANIF_RXINDICATION_ID, error, CanIf_RxIndication(&mailbox, &CanIfFrames_TwoBytes));
}

static void CanIfFrames_WrongArguments(void)
{
    const uint8             can0           = CanIfConf_CanIfCtrlCfg_CAN0;
    const uint8             noController   = CANIF_CANCONTROLLER_NUMBER;
    const Can_HwType        mailbox        = {.CanId = 0x201u, .Hoh = CANIF_FRAMES_HRH, .ControllerId = can0};
    Can_ControllerStateType controllerMode = CAN_CS_UNINIT;
    CanIf_PduModeType       pduMode        = CANIF_OFFLINE;

    ModuleTest_Log("canif-frames: wrong arguments");
    CanIfFrames_Online();
    const uint32 modes    = CanIfFrames_ModeCount;
    const uint32 written  = CanIfFrames_Written.count;
    const uint32 received = CanIfFrames_PduRRx.count;
    const uint32 confirms = CanIfFrames_PduRTxConfirmation.count;

    CANIF_FRAMES_REPORTED(
        CANIF_SETCONTROLLER_MODE_ID,
        CANIF_E_PARAM_CONTROLLERID,
        E_NOT_OK,
        CanIf_SetControllerMode(noController, CAN_CS_STOPPED));
    CANIF_FRAMES_REPORTED(
        CANIF_SETCONTROLLER_MODE_ID,
        CANIF_E_PARAM_CTRLMODE,
        E_NOT_OK,
        CanIf_SetControllerMode(can0, CAN_CS_UNINIT));
    CANIF_FRAMES_REPORTED(
        CANIF_GETCONTROLLER_MODE_ID,
        CANIF_E_PARAM_CONTROLLERID,
        E_NOT_OK,
        CanIf_GetControllerMode(noController, &controllerMode));
    CANIF_FRAMES_REPORTED(
        CANIF_GETCONTROLLER_MODE_ID,
        CANIF_E_PARAM_POINTER,
        E_NOT_OK,
        CanIf_GetControllerMode(can0, NULL_PTR));
    CANIF_FRAMES_REPORTED(
        CANIF_SETPDUMODE_ID,
        CANIF_E_PARAM_CONTROLLERID,
        E_NOT_OK,
        CanIf_SetPduMode(noController, CANIF_OFFLINE));
    CANIF_FRAMES_REPORTED(
        CANIF_SETPDUMODE_ID,
        CANIF_E_PARAM_PDU_MODE,
        E_NOT_OK,
        CanIf_SetPduMode(can0, (CanIf_PduModeType)99u));
    CANIF_FRAMES_REPORTED(
        CANIF_GETPDUMODE_ID,
        CANIF_E_PARAM_CONTROLLERID,
        E_NOT_OK,
        CanIf_GetPduMode(noController, &pduMode));
    CANIF_FRAMES_REPORTED(CANIF_GETPDUMODE_ID, CANIF_E_PARAM_POINTER, E_NOT_OK, CanIf_GetPduMode(can0, NULL_PTR));

    CANIF_FRAMES_REPORTED(
        CANIF_TRANSMIT_ID,
        CANIF_E_INVALID_TXPDUID,
        E_NOT_OK,
        CanIf_Transmit(CANIF_TXPDU_NUMBER, &CanIfFrames_TwoBytes));
    CANIF_FRAMES_REPORTED(
        CANIF_TRANSMIT_ID,
        CANIF_E_PARAM_POINTER,
        E_NOT_OK,
        CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, NULL_PTR));

    CANIF_FRAMES_REPORTED_VOID(CANIF_TXCONFIRMATION_ID, CANIF_E_PARAM_LPDU, CanIf_TxConfirmation(CANIF_TXPDU_NUMBER));
    CANIF_FRAMES_REPORTED_VOID(
        CANIF_CONTROLLERBUSOFF_ID,
        CANIF_E_PARAM_CONTROLLERID,
        CanIf_ControllerBusOff(noController));
    CANIF_FRAMES_REPORTED_VOID(
        CANIF_CONTROLLERMODEINDICATION_ID,
        CANIF_E_PARAM_CONTROLLERID,
        CanIf_ControllerModeIndication(noController, CAN_CS_STOPPED));

    CANIF_FRAMES_REPORTED_VOID(
        CANIF_RXINDICATION_ID,
        CANIF_E_PARAM_POINTER,
        CanIf_RxIndication(NULL_PTR, &CanIfFrames_TwoBytes));
    CANIF_FRAMES_REPORTED_VOID(CANIF_RXINDICATION_ID, CANIF_E_PARAM_POINTER, CanIf_RxIndication(&mailbox, NULL_PTR));
    CanIfFrames_WrongReception(0x800u, CANIF_FRAMES_HRH, can0, CANIF_E_PARAM_CANID); /* standard ids have 11 bits */
    CanIfFrames_WrongReception(0x201u, CANIF_FRAMES_HTH, can0, CANIF_E_PARAM_HOH);
    CanIfFrames_WrongReception(0x201u, 99u, can0, CANIF_E_PARAM_HOH);
    CanIfFrames_WrongReception(0x201u, CANIF_FRAMES_HRH, noController, CANIF_E_PARAM_CONTROLLERID);

    /* None of them did anything. */
    MODULE_TEST_CHECK(CanIfFrames_ModeCount == modes);
    MODULE_TEST_CHECK(CanIfFrames_Written.count == written);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == received);
    MODULE_TEST_CHECK(CanIfFrames_PduRTxConfirmation.count == confirms);
    CanIfFrames_CheckModes(CAN_CS_STARTED, CANIF_ONLINE);
}

static void CanIfFrames_BeforeInit(void)
{
    ModuleTest_Log("canif-frames: before CanIf_Init");
    CANIF_FRAMES_REPORTED(
        CANIF_SETCONTROLLER_MODE_ID,
        CANIF_E_UNINIT,
        E_NOT_OK,
        CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED));
    CANIF_FRAMES_REPORTED(
        CANIF_TRANSMIT_ID,
        CANIF_E_UNINIT,
        E_NOT_OK,
        CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &CanIfFrames_TwoBytes));
    CanIfFrames_WrongReception(0x201u, CANIF_FRAMES_HRH, CANIF_FRAMES_CONTROLLER, CANIF_E_UNINIT);
    CANIF_FRAMES_REPORTED_VOID(CANIF_INIT_ID, CANIF_E_PARAM_POINTER, CanIf_Init(NULL_PTR));
    MODULE_TEST_CHECK(CanIfFrames_ModeCount == 0u);
    MODULE_TEST_CHECK(CanIfFrames_Written.count == 0u);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == 0u);
}

int main(void)
{
    ModuleTest_Log("canif-frames: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

TASK(TaskMain)
{
    const uint8 bytes[8] = {0u};

    Det_Init(&Det_Config);
    Det_Start();
    CanIfFrames_BeforeInit();
    CanIf_Init(&CanIf_InitCfgSet);

    ModuleTest_Log("canif-frames: starting the controller");
    MODULE_TEST_CHECK(CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_CAN0, CAN_CS_STARTED) == E_OK);
    MODULE_TEST_CHECK(CanIfFrames_ModeCount == 1u);
    MODULE_TEST_CHECK(CanIfFrames_Mode == CAN_CS_STARTED);
    MODULE_TEST_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_ONLINE) == E_OK);

    ModuleTest_Log("canif-frames: PDUs to frames");
    CanIfFrames_Transmit(CanIfConf_CanIfTxPduCfg_TxLong, 0x100u, 8u, PduRConf_PduRDestPdu_TxLong);
    CanIfFrames_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, 0x101u, 2u, PduRConf_PduRDestPdu_TxShort);

    ModuleTest_Log("canif-frames: frames to PDUs");
    CanIfFrames_Receive(0x200u, 4u, PduRConf_PduRSrcPdu_RxLong);
    CanIfFrames_Receive(0x201u, 1u, PduRConf_PduRSrcPdu_RxShort);

    ModuleTest_Log("canif-frames: dropped frames");
    const uint32 received = CanIfFrames_PduRRx.count;
    CanIfFrames_Indicate(CANIF_FRAMES_UNKNOWN_ID, bytes, 8u);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == received);
    CanIfFrames_ExpectDet(CANIF_RXINDICATION_ID, CANIF_E_INVALID_DATA_LENGTH);
    CanIfFrames_Indicate(0x200u, bytes, 3u);
    MODULE_TEST_CHECK(CanIfFrames_DetExpected == FALSE);
    MODULE_TEST_CHECK(CanIfFrames_PduRRx.count == received);

    ModuleTest_Log("canif-frames: offline");
    const uint8       one     = 0u;
    const PduInfoType info    = {.SduDataPtr = (uint8*)&one, .MetaDataPtr = NULL_PTR, .SduLength = 1u};
    const uint32      written = CanIfFrames_Written.count;
    MODULE_TEST_CHECK(CanIf_SetPduMode(CanIfConf_CanIfCtrlCfg_CAN0, CANIF_OFFLINE) == E_OK);
    CanIfFrames_ExpectDet(CANIF_TRANSMIT_ID, CANIF_E_STOPPED);
    MODULE_TEST_CHECK(CanIf_Transmit(CanIfConf_CanIfTxPduCfg_TxShort, &info) == E_NOT_OK);
    MODULE_TEST_CHECK(CanIfFrames_DetExpected == FALSE);
    MODULE_TEST_CHECK(CanIfFrames_Written.count == written);

    CanIfFrames_ControllerModes();
    CanIfFrames_PduModes();
    CanIfFrames_Lengths();
    CanIfFrames_WrongArguments();

    ModuleTest_Finish();
}
