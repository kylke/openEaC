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
    CanIfFrames_ModeCount++;
    CanIfFrames_Mode = Transition;
    /* A real driver indicates the new mode once the controller is in it. */
    CanIf_ControllerModeIndication(Controller, Transition);
    return E_OK;
}

Std_ReturnType Can_Write(Can_HwHandleType Hth, const Can_PduType* PduInfo)
{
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

/* The Os Config installs the CAN controller's interrupts of the Target
 * (target.star) whenever the Application has CanIf; nothing enables them here. */
void Can_CAN0_RxInterrupt(void);
void Can_CAN0_TxInterrupt(void);

void Can_CAN0_RxInterrupt(void)
{
}

void Can_CAN0_TxInterrupt(void)
{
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

    ModuleTest_Finish();
}
