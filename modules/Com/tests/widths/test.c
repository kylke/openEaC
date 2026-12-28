/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Module Test of Com (adr/0010): packing and unpacking Signals of many widths,
 * positions, byte orders and signs (network.star). The test stands in for PduR.
 *
 * Each line of ComWidths_Layouts() is one value of one Signal and the 8 bytes of
 * its Frame, byte 0 first (in 0x0102030405060708, byte 0 is 0x01). The bytes were
 * worked out apart from this repository's code: bit k of the raw value goes to bit
 * start_bit + k of a little-endian Frame; in a big-endian one, from bit 7 of a
 * byte on to bit 0 of the byte before. Values: the smallest, -2 and the largest of
 * a signed Signal; 1, a pattern and the largest of an unsigned one.
 */
#include "Com.h"
#include "Com_Cbk.h"
#include "Det.h"
#include "ModuleTest.h"
#include "Os.h"
#include "PduR.h"

#define COM_WIDTHS_LENGTH 8u

/* The last PDU Com handed to PduR, and how many it handed over since the last check. */
static uint8  ComWidths_Sent[COM_WIDTHS_LENGTH];
static uint32 ComWidths_SentCount = 0u;

/* Values checked: a test that checks nothing must not pass. */
static uint32 ComWidths_Checked = 0u;

/* ---- standing in for PduR -------------------------------------------------- */

Std_ReturnType PduR_Transmit(PduIdType TxPduId, const PduInfoType* PduInfoPtr)
{
    (void)TxPduId;
    MODULE_TEST_CHECK(PduInfoPtr->SduLength == COM_WIDTHS_LENGTH);
    for (uint8 i = 0u; i < COM_WIDTHS_LENGTH; i++)
    {
        ComWidths_Sent[i] = PduInfoPtr->SduDataPtr[i];
    }
    ComWidths_SentCount++;
    return E_OK;
}

/* ---- Det and OS hooks -------------------------------------------------------- */

Std_ReturnType ComWidths_DetError(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    ModuleTest_LogValue("com-widths: Det report from module ", moduleId);
    ModuleTest_LogValue("  instance ", instanceId);
    ModuleTest_LogValue("  api ", apiId);
    ModuleTest_LogValue("  error ", errorId);
    ModuleTest_Fail("a module reported an error to Det");
    ModuleTest_Finish();
}

int main(void)
{
    ModuleTest_Log("com-widths: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

void ErrorHook(StatusType Error)
{
    ModuleTest_LogValue("com-widths: ErrorHook, status ", (uint32)Error);
    ModuleTest_Fail("OS reported an error");
}

/* ---- the checks ---------------------------------------------------------------- */

static void ComWidths_Bytes(uint64 frame, uint8* bytes)
{
    for (uint8 i = 0u; i < COM_WIDTHS_LENGTH; i++)
    {
        bytes[i] = (uint8)(frame >> (8u * (COM_WIDTHS_LENGTH - 1u - i)));
    }
}

/* Com sent one PDU, with these bytes. */
static void ComWidths_CheckSent(const uint8* expected, const char* what)
{
    boolean same = (ComWidths_SentCount == 1u) ? TRUE : FALSE;
    for (uint8 i = 0u; i < COM_WIDTHS_LENGTH; i++)
    {
        if (ComWidths_Sent[i] != expected[i])
        {
            same = FALSE;
        }
    }
    if (same != TRUE)
    {
        ModuleTest_LogValue("com-widths: PDUs sent ", ComWidths_SentCount);
        ModuleTest_Fail(what);
    }
    ComWidths_SentCount = 0u;
}

static void ComWidths_Send(Com_SignalIdType signal, PduIdType pdu, const void* value)
{
    MODULE_TEST_CHECK(Com_SendSignal(signal, value) == E_OK);
    Com_MainFunctionTx(0u);
    Com_TxConfirmation(pdu, E_OK);
}

static void ComWidths_Receive(PduIdType pdu, uint8* bytes)
{
    const PduInfoType info = {.SduDataPtr = bytes, .MetaDataPtr = NULL_PTR, .SduLength = COM_WIDTHS_LENGTH};
    Com_RxIndication(pdu, &info);
    Com_MainFunctionRx(0u);
}

/* The bits of each layout's Signal in its Frame, worked out like the frames below. */
#define COM_WIDTHS_BITS_Little7At1   0xFE00000000000000ull
#define COM_WIDTHS_BITS_Little12At6  0xC0FF030000000000ull
#define COM_WIDTHS_BITS_Little16At8  0x00FFFF0000000000ull
#define COM_WIDTHS_BITS_Little24At4  0xF0FFFF0F00000000ull
#define COM_WIDTHS_BITS_Little32At0  0xFFFFFFFF00000000ull
#define COM_WIDTHS_BITS_Little33At31 0x00000080FFFFFFFFull
#define COM_WIDTHS_BITS_Little57At3  0xF8FFFFFFFFFFFF0Full
#define COM_WIDTHS_BITS_Little64At0  0xFFFFFFFFFFFFFFFFull
#define COM_WIDTHS_BITS_Little63At0  0xFFFFFFFFFFFFFF7Full
#define COM_WIDTHS_BITS_Big7At1      0xFE00000000000000ull
#define COM_WIDTHS_BITS_Big12At20    0x00FFF00000000000ull
#define COM_WIDTHS_BITS_Big16At8     0xFFFF000000000000ull
#define COM_WIDTHS_BITS_Big24At28    0x0FFFFFF000000000ull
#define COM_WIDTHS_BITS_Big32At24    0xFFFFFFFF00000000ull
#define COM_WIDTHS_BITS_Big33At39    0xFFFFFFFF80000000ull
#define COM_WIDTHS_BITS_Big57At58    0x07FFFFFFFFFFFFFCull
#define COM_WIDTHS_BITS_Big64At56    0xFFFFFFFFFFFFFFFFull
#define COM_WIDTHS_BITS_Big63At56    0x7FFFFFFFFFFFFFFFull

/* The Signal Tx<layout> with this value makes these bytes, and Rx<layout> reads it back
 * from them, whatever the other bits of the Frame are. */
#define COM_WIDTHS_CHECK(layout, type, raw, frame)                                             \
    do                                                                                         \
    {                                                                                          \
        const type value    = (type)(raw);                                                     \
        type       received = 0;                                                               \
        uint8      bytes[COM_WIDTHS_LENGTH];                                                   \
        ComWidths_Bytes(frame, bytes);                                                         \
        ComWidths_Send(ComConf_ComSignal_Tx##layout, ComConf_ComIPdu_Tx##layout, &value);      \
        ComWidths_CheckSent(bytes, "sent wrong: " #layout " " #raw);                           \
        ComWidths_Receive(ComConf_ComIPdu_Rx##layout, bytes);                                  \
        MODULE_TEST_CHECK(Com_ReceiveSignal(ComConf_ComSignal_Rx##layout, &received) == E_OK); \
        if (received != value)                                                                 \
        {                                                                                      \
            ModuleTest_Fail("received wrong: " #layout " " #raw);                              \
        }                                                                                      \
        received = 0;                                                                          \
        ComWidths_Bytes((frame) | ~COM_WIDTHS_BITS_##layout, bytes);                           \
        ComWidths_Receive(ComConf_ComIPdu_Rx##layout, bytes);                                  \
        MODULE_TEST_CHECK(Com_ReceiveSignal(ComConf_ComSignal_Rx##layout, &received) == E_OK); \
        if (received != value)                                                                 \
        {                                                                                      \
            ModuleTest_Fail("received wrong among set bits: " #layout " " #raw);               \
        }                                                                                      \
        ComWidths_Checked++;                                                                   \
    } while (0)

static void ComWidths_Layouts(void)
{
    COM_WIDTHS_CHECK(Little7At1, sint8, -0x3F - 1, 0x8000000000000000ull);
    COM_WIDTHS_CHECK(Little7At1, sint8, -2, 0xFC00000000000000ull);
    COM_WIDTHS_CHECK(Little7At1, sint8, 0x3F, 0x7E00000000000000ull);
    COM_WIDTHS_CHECK(Little12At6, sint16, -0x7FF - 1, 0x0000020000000000ull);
    COM_WIDTHS_CHECK(Little12At6, sint16, -2, 0x80FF030000000000ull);
    COM_WIDTHS_CHECK(Little12At6, sint16, 0x7FF, 0xC0FF010000000000ull);
    COM_WIDTHS_CHECK(Little16At8, uint16, 0x1u, 0x0001000000000000ull);
    COM_WIDTHS_CHECK(Little16At8, uint16, 0x3C69u, 0x00693C0000000000ull);
    COM_WIDTHS_CHECK(Little16At8, uint16, 0xFFFFu, 0x00FFFF0000000000ull);
    COM_WIDTHS_CHECK(Little24At4, sint32, -0x7FFFFF - 1, 0x0000000800000000ull);
    COM_WIDTHS_CHECK(Little24At4, sint32, -2, 0xE0FFFF0F00000000ull);
    COM_WIDTHS_CHECK(Little24At4, sint32, 0x7FFFFF, 0xF0FFFF0700000000ull);
    COM_WIDTHS_CHECK(Little32At0, sint32, -0x7FFFFFFF - 1, 0x0000008000000000ull);
    COM_WIDTHS_CHECK(Little32At0, sint32, -2, 0xFEFFFFFF00000000ull);
    COM_WIDTHS_CHECK(Little32At0, sint32, 0x7FFFFFFF, 0xFFFFFF7F00000000ull);
    COM_WIDTHS_CHECK(Little33At31, uint64, 0x1ull, 0x0000008000000000ull);
    COM_WIDTHS_CHECK(Little33At31, uint64, 0xF5A3C69ull, 0x00000080341EAD07ull);
    COM_WIDTHS_CHECK(Little33At31, uint64, 0x1FFFFFFFFull, 0x00000080FFFFFFFFull);
    COM_WIDTHS_CHECK(Little57At3, sint64, -0xFFFFFFFFFFFFFFll - 1, 0x0000000000000008ull);
    COM_WIDTHS_CHECK(Little57At3, sint64, -2, 0xF0FFFFFFFFFFFF0Full);
    COM_WIDTHS_CHECK(Little57At3, sint64, 0xFFFFFFFFFFFFFFll, 0xF8FFFFFFFFFFFF07ull);
    COM_WIDTHS_CHECK(Little64At0, uint64, 0x1ull, 0x0100000000000000ull);
    COM_WIDTHS_CHECK(Little64At0, uint64, 0xA5C396F00F5A3C69ull, 0x693C5A0FF096C3A5ull);
    COM_WIDTHS_CHECK(Little64At0, uint64, 0xFFFFFFFFFFFFFFFFull, 0xFFFFFFFFFFFFFFFFull);
    COM_WIDTHS_CHECK(Little63At0, sint64, -0x3FFFFFFFFFFFFFFFll - 1, 0x0000000000000040ull);
    COM_WIDTHS_CHECK(Little63At0, sint64, -2, 0xFEFFFFFFFFFFFF7Full);
    COM_WIDTHS_CHECK(Little63At0, sint64, 0x3FFFFFFFFFFFFFFFll, 0xFFFFFFFFFFFFFF3Full);
    COM_WIDTHS_CHECK(Big7At1, sint8, -0x3F - 1, 0x8000000000000000ull);
    COM_WIDTHS_CHECK(Big7At1, sint8, -2, 0xFC00000000000000ull);
    COM_WIDTHS_CHECK(Big7At1, sint8, 0x3F, 0x7E00000000000000ull);
    COM_WIDTHS_CHECK(Big12At20, sint16, -0x7FF - 1, 0x0080000000000000ull);
    COM_WIDTHS_CHECK(Big12At20, sint16, -2, 0x00FFE00000000000ull);
    COM_WIDTHS_CHECK(Big12At20, sint16, 0x7FF, 0x007FF00000000000ull);
    COM_WIDTHS_CHECK(Big16At8, uint16, 0x1u, 0x0001000000000000ull);
    COM_WIDTHS_CHECK(Big16At8, uint16, 0x3C69u, 0x3C69000000000000ull);
    COM_WIDTHS_CHECK(Big16At8, uint16, 0xFFFFu, 0xFFFF000000000000ull);
    COM_WIDTHS_CHECK(Big24At28, sint32, -0x7FFFFF - 1, 0x0800000000000000ull);
    COM_WIDTHS_CHECK(Big24At28, sint32, -2, 0x0FFFFFE000000000ull);
    COM_WIDTHS_CHECK(Big24At28, sint32, 0x7FFFFF, 0x07FFFFF000000000ull);
    COM_WIDTHS_CHECK(Big32At24, sint32, -0x7FFFFFFF - 1, 0x8000000000000000ull);
    COM_WIDTHS_CHECK(Big32At24, sint32, -2, 0xFFFFFFFE00000000ull);
    COM_WIDTHS_CHECK(Big32At24, sint32, 0x7FFFFFFF, 0x7FFFFFFF00000000ull);
    COM_WIDTHS_CHECK(Big33At39, uint64, 0x1ull, 0x0000000080000000ull);
    COM_WIDTHS_CHECK(Big33At39, uint64, 0xF5A3C69ull, 0x07AD1E3480000000ull);
    COM_WIDTHS_CHECK(Big33At39, uint64, 0x1FFFFFFFFull, 0xFFFFFFFF80000000ull);
    COM_WIDTHS_CHECK(Big57At58, sint64, -0xFFFFFFFFFFFFFFll - 1, 0x0400000000000000ull);
    COM_WIDTHS_CHECK(Big57At58, sint64, -2, 0x07FFFFFFFFFFFFF8ull);
    COM_WIDTHS_CHECK(Big57At58, sint64, 0xFFFFFFFFFFFFFFll, 0x03FFFFFFFFFFFFFCull);
    COM_WIDTHS_CHECK(Big64At56, uint64, 0x1ull, 0x0000000000000001ull);
    COM_WIDTHS_CHECK(Big64At56, uint64, 0xA5C396F00F5A3C69ull, 0xA5C396F00F5A3C69ull);
    COM_WIDTHS_CHECK(Big64At56, uint64, 0xFFFFFFFFFFFFFFFFull, 0xFFFFFFFFFFFFFFFFull);
    COM_WIDTHS_CHECK(Big63At56, sint64, -0x3FFFFFFFFFFFFFFFll - 1, 0x4000000000000000ull);
    COM_WIDTHS_CHECK(Big63At56, sint64, -2, 0x7FFFFFFFFFFFFFFEull);
    COM_WIDTHS_CHECK(Big63At56, sint64, 0x3FFFFFFFFFFFFFFFll, 0x3FFFFFFFFFFFFFFFull);
    MODULE_TEST_CHECK(ComWidths_Checked == 54u);
}

/* Writing a Signal leaves the bits of the Signals next to it alone. */
static void ComWidths_Neighbours(void)
{
    static const uint8 full[]  = {0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu};
    static const uint8 empty[] = {0x07u, 0xE0u, 0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu};
    const uint8        before  = 0x7u;
    const uint64       after   = 0x7FFFFFFFFFFFFull;
    uint16             middle  = 0x3FFu;

    ComWidths_Send(ComConf_ComSignal_Before, ComConf_ComIPdu_Neighbours, &before);
    ComWidths_Send(ComConf_ComSignal_After, ComConf_ComIPdu_Neighbours, &after);
    ComWidths_SentCount = 0u;
    ComWidths_Send(ComConf_ComSignal_Middle, ComConf_ComIPdu_Neighbours, &middle);
    ComWidths_CheckSent(full, "Middle 0x3FF between full neighbours");
    middle = 0u;
    ComWidths_Send(ComConf_ComSignal_Middle, ComConf_ComIPdu_Neighbours, &middle);
    ComWidths_CheckSent(empty, "Middle 0 between full neighbours");
}

TASK(TaskMain)
{
    Det_Init(&Det_Config);
    Det_Start();
    Com_Init(&Com_PBConfig);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Rx, TRUE);
    Com_IpduGroupStart(ComConf_ComIPduGroup_Tx, TRUE);

    ComWidths_Layouts();
    ComWidths_Neighbours();
    ModuleTest_LogValue("com-widths: values checked ", ComWidths_Checked);
    ModuleTest_Finish();
}
