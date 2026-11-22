/* SPDX-License-Identifier: Apache-2.0 */
/*
 * pdur-routing Module Test: PduR on its own (network.star). The test stands in for
 * Com above it (Com_RxIndication, Com_TxConfirmation) and CanIf below it
 * (CanIf_Transmit), and records each call.
 *
 *   1. Before PduR_Init, PduR_ComTransmit is refused and reported to Det
 *      (PDUR_E_UNINIT).
 *   2. PduR_ComTransmit of each sent PDU reaches CanIf_Transmit with CanIf's id
 *      for it and the same bytes; CanIf's result comes back to Com.
 *   3. PduR_CanIfTxConfirmation of an accepted PDU (with PduR's destination id,
 *      as CanIf calls it) reaches Com_TxConfirmation with Com's id and the
 *      result, once: a second confirmation is dropped.
 *   4. PduR_CanIfRxIndication of each received PDU (with PduR's source id)
 *      reaches Com_RxIndication with Com's id and the same bytes.
 *   5. An unknown PDU id is refused and reported to Det (PDUR_E_PDU_ID_INVALID).
 *
 * Any other Det report or OS error fails the Module Test.
 */
#include "CanIf.h"
#include "Com_Cbk.h"
#include "Com_Cfg.h"
#include "Det.h"
#include "ModuleTest.h"
#include "Os.h"
#include "PduR_CanIf.h"
#include "PduR_Com.h"

#define PDUR_ROUTING_UNKNOWN_PDU ((PduIdType)99u)

/* The last call the test received, of each kind. */
typedef struct
{
    uint32         count;
    PduIdType      id;
    Std_ReturnType result;
    uint8          length;
    uint8          data[8];
} PdurRouting_CallType;

static PdurRouting_CallType PdurRouting_CanIfTransmit;
static PdurRouting_CallType PdurRouting_ComRx;
static PdurRouting_CallType PdurRouting_ComTxConfirmation;
static Std_ReturnType       PdurRouting_CanIfResult = E_OK;

/* The Det report the test expects next, and how many came. */
static boolean PdurRouting_DetExpected = FALSE;
static uint8   PdurRouting_DetApi      = 0u;
static uint8   PdurRouting_DetErrorId  = 0u;

static void PdurRouting_Record(PdurRouting_CallType* call, PduIdType id, const PduInfoType* info)
{
    call->count++;
    call->id     = id;
    call->length = 0u;
    if ((info != NULL_PTR) && (info->SduLength <= 8u))
    {
        call->length = (uint8)info->SduLength;
        for (uint8 i = 0u; i < call->length; i++)
        {
            call->data[i] = info->SduDataPtr[i];
        }
    }
}

static boolean PdurRouting_Same(const PdurRouting_CallType* call, const uint8* data, uint8 length)
{
    boolean same = (call->length == length) ? TRUE : FALSE;
    for (uint8 i = 0u; (same == TRUE) && (i < length); i++)
    {
        same = (call->data[i] == data[i]) ? TRUE : FALSE;
    }
    return same;
}

/* ---- standing in for Com and CanIf ------------------------------------------ */

Std_ReturnType CanIf_Transmit(PduIdType TxPduId, const PduInfoType* PduInfoPtr)
{
    PdurRouting_Record(&PdurRouting_CanIfTransmit, TxPduId, PduInfoPtr);
    return PdurRouting_CanIfResult;
}

void Com_RxIndication(PduIdType RxPduId, const PduInfoType* PduInfoPtr)
{
    PdurRouting_Record(&PdurRouting_ComRx, RxPduId, PduInfoPtr);
}

void Com_TxConfirmation(PduIdType TxPduId, Std_ReturnType result)
{
    PdurRouting_Record(&PdurRouting_ComTxConfirmation, TxPduId, NULL_PTR);
    PdurRouting_ComTxConfirmation.result = result;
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
    ModuleTest_LogValue("pdur-routing: ErrorHook, status ", (uint32)Error);
    ModuleTest_Fail("OS reported an error");
}

/* ---- Det ---------------------------------------------------------------------- */

Std_ReturnType PdurRouting_DetError(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    if ((PdurRouting_DetExpected == FALSE) || (moduleId != PDUR_MODULE_ID) || (apiId != PdurRouting_DetApi)
        || (errorId != PdurRouting_DetErrorId))
    {
        ModuleTest_LogValue("pdur-routing: unexpected Det report from module ", moduleId);
        ModuleTest_LogValue("  instance ", instanceId);
        ModuleTest_LogValue("  api ", apiId);
        ModuleTest_LogValue("  error ", errorId);
        ModuleTest_Fail("a module reported an unexpected error to Det");
        ModuleTest_Finish();
    }
    PdurRouting_DetExpected = FALSE;
    /* E_NOT_OK: Det lets execution go on (E_OK would stop it). */
    return E_NOT_OK;
}

/* ---- the test ------------------------------------------------------------------ */

/* The next Det report must be PduR's, from api, with error. */
static void PdurRouting_ExpectDet(uint8 api, uint8 error)
{
    PdurRouting_DetExpected = TRUE;
    PdurRouting_DetApi      = api;
    PdurRouting_DetErrorId  = error;
}

/* pdurId: the PduR id Com sends with (its source PDU); confirmId: the PduR id CanIf
 * confirms with (its destination PDU). */
static void PdurRouting_Send(PduIdType pdurId, PduIdType canIfId, PduIdType confirmId, PduIdType comId, uint8 length)
{
    uint8 data[8]               = {0x11u, 0x22u, 0x33u, 0x44u, 0x55u, 0x66u, 0x77u, 0x88u};
    data[0]                     = (uint8)(0xA0u + pdurId);
    const PduInfoType info      = {.SduDataPtr = data, .MetaDataPtr = NULL_PTR, .SduLength = length};
    const uint32      transmits = PdurRouting_CanIfTransmit.count;
    const uint32      confirms  = PdurRouting_ComTxConfirmation.count;

    /* CanIf refuses: so does PduR. */
    PdurRouting_CanIfResult = E_NOT_OK;
    MODULE_TEST_CHECK(PduR_ComTransmit(pdurId, &info) == E_NOT_OK);
    MODULE_TEST_CHECK(PdurRouting_CanIfTransmit.count == (transmits + 1u));

    /* CanIf accepts: CanIf's id, the same bytes. */
    PdurRouting_CanIfResult = E_OK;
    MODULE_TEST_CHECK(PduR_ComTransmit(pdurId, &info) == E_OK);
    MODULE_TEST_CHECK(PdurRouting_CanIfTransmit.count == (transmits + 2u));
    MODULE_TEST_CHECK(PdurRouting_CanIfTransmit.id == canIfId);
    MODULE_TEST_CHECK(PdurRouting_Same(&PdurRouting_CanIfTransmit, data, length));

    /* Its confirmation reaches Com, with Com's id; only the first one. */
    PduR_CanIfTxConfirmation(confirmId, E_OK);
    MODULE_TEST_CHECK(PdurRouting_ComTxConfirmation.count == (confirms + 1u));
    MODULE_TEST_CHECK(PdurRouting_ComTxConfirmation.id == comId);
    MODULE_TEST_CHECK(PdurRouting_ComTxConfirmation.result == E_OK);
    PduR_CanIfTxConfirmation(confirmId, E_OK);
    MODULE_TEST_CHECK(PdurRouting_ComTxConfirmation.count == (confirms + 1u));
}

/* pdurId: the PduR id CanIf indicates with (its source PDU). */
static void PdurRouting_Receive(PduIdType pdurId, PduIdType comId, uint8 length)
{
    uint8 data[8]           = {0x01u, 0x02u, 0x03u, 0x04u, 0x05u, 0x06u, 0x07u, 0x08u};
    data[0]                 = (uint8)(0xB0u + pdurId);
    const PduInfoType info  = {.SduDataPtr = data, .MetaDataPtr = NULL_PTR, .SduLength = length};
    const uint32      count = PdurRouting_ComRx.count;

    PduR_CanIfRxIndication(pdurId, &info);
    MODULE_TEST_CHECK(PdurRouting_ComRx.count == (count + 1u));
    MODULE_TEST_CHECK(PdurRouting_ComRx.id == comId);
    MODULE_TEST_CHECK(PdurRouting_Same(&PdurRouting_ComRx, data, length));
}

int main(void)
{
    ModuleTest_Log("pdur-routing: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

TASK(TaskMain)
{
    uint8             byte = 0u;
    const PduInfoType one  = {.SduDataPtr = &byte, .MetaDataPtr = NULL_PTR, .SduLength = 1u};

    Det_Init(&Det_Config);
    Det_Start();

    ModuleTest_Log("pdur-routing: before PduR_Init");
    PdurRouting_ExpectDet(PDUR_TRANSMIT_ID, PDUR_E_UNINIT);
    MODULE_TEST_CHECK(PduR_ComTransmit(PduRConf_PduRSrcPdu_TxLong, &one) == E_NOT_OK);
    MODULE_TEST_CHECK(PdurRouting_DetExpected == FALSE);
    MODULE_TEST_CHECK(PdurRouting_CanIfTransmit.count == 0u);

    PduR_Init(&PduR_PBConfigData);

    ModuleTest_Log("pdur-routing: Com to CanIf, and confirmations back");
    PdurRouting_Send(
        PduRConf_PduRSrcPdu_TxLong,
        CanIfConf_CanIfTxPduCfg_TxLong,
        PduRConf_PduRDestPdu_TxLong,
        ComConf_ComIPdu_TxLong,
        8u);
    PdurRouting_Send(
        PduRConf_PduRSrcPdu_TxShort,
        CanIfConf_CanIfTxPduCfg_TxShort,
        PduRConf_PduRDestPdu_TxShort,
        ComConf_ComIPdu_TxShort,
        2u);

    ModuleTest_Log("pdur-routing: CanIf to Com");
    PdurRouting_Receive(PduRConf_PduRSrcPdu_RxLong, ComConf_ComIPdu_RxLong, 4u);
    PdurRouting_Receive(PduRConf_PduRSrcPdu_RxShort, ComConf_ComIPdu_RxShort, 1u);

    ModuleTest_Log("pdur-routing: unknown PDU");
    const uint32 transmits = PdurRouting_CanIfTransmit.count;
    PdurRouting_ExpectDet(PDUR_TRANSMIT_ID, PDUR_E_PDU_ID_INVALID);
    MODULE_TEST_CHECK(PduR_ComTransmit(PDUR_ROUTING_UNKNOWN_PDU, &one) == E_NOT_OK);
    MODULE_TEST_CHECK(PdurRouting_DetExpected == FALSE);
    MODULE_TEST_CHECK(PdurRouting_CanIfTransmit.count == transmits);

    ModuleTest_Finish();
}
