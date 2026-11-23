/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Simulated CAN controller: the AUTOSAR CAN Driver API (Can.h) on a Bus Channel
 * (adr/0008). Frames leave the emulator on CMSDK UART1 as COBS-framed records
 * (spec/bus-channel.md), in the UART's interrupts: Can_CAN0_TxInterrupt sends the
 * queued records byte by byte and confirms each frame once its last byte is handed
 * to the UART; Can_CAN0_RxInterrupt decodes received records and gives their
 * frames to CanIf.
 */
#include "Can.h"
#include "CanIf_Cbk.h"
#include "Os.h"

/* CMSDK APB UART1 (QEMU mps2-an386: -serial #2). */
#define CANSIM_UART_BASE    (0x40005000u)
#define CANSIM_UART_DATA    (*(volatile uint32*)(CANSIM_UART_BASE + 0x00u))
#define CANSIM_UART_STATE   (*(volatile uint32*)(CANSIM_UART_BASE + 0x04u))
#define CANSIM_UART_CTRL    (*(volatile uint32*)(CANSIM_UART_BASE + 0x08u))
#define CANSIM_UART_INT     (*(volatile uint32*)(CANSIM_UART_BASE + 0x0Cu)) /* read: status, write 1: clear */
#define CANSIM_UART_BAUDDIV (*(volatile uint32*)(CANSIM_UART_BASE + 0x10u))
#define CANSIM_UART_RXFULL  (0x2u)
#define CANSIM_UART_TX_EN   (0x1u)
#define CANSIM_UART_RX_EN   (0x2u)
#define CANSIM_UART_TX_INT  (0x4u) /* CTRL: TX interrupt enable */
#define CANSIM_UART_RX_INT  (0x8u) /* CTRL: RX interrupt enable */
#define CANSIM_INT_TX       (0x1u)
#define CANSIM_INT_RX       (0x2u)

/* CMSDK TIMER1: free-running down-counter at SYSCLK, started by the MCU Layer.
 * SYSCLK is target.star's system_timer_clock_hz (configuring checks it). */
#define CANSIM_TIMER_VALUE      (*(volatile uint32*)(0x40001004u))
#define CANSIM_TIMER_TICKS_P_US (25u)

/* CMSDK dual timer, timer 1: free-running 32-bit down-counter at SYSCLK / 256,
 * started by this driver. TIMER1 wraps every 171 s, this one every 12.2 h: it
 * tells how many times TIMER1 wrapped between two readings (CanSim_TimeUs). */
#define CANSIM_COARSE_BASE    (0x40002000u)
#define CANSIM_COARSE_LOAD    (*(volatile uint32*)(CANSIM_COARSE_BASE + 0x00u))
#define CANSIM_COARSE_VALUE   (*(volatile uint32*)(CANSIM_COARSE_BASE + 0x04u))
#define CANSIM_COARSE_CTRL    (*(volatile uint32*)(CANSIM_COARSE_BASE + 0x08u))
#define CANSIM_COARSE_ENABLE  (0x80u) /* CTRL: enable; free-running, no interrupt */
#define CANSIM_COARSE_DIV_256 (0x08u) /* CTRL: prescale 256 */
#define CANSIM_COARSE_32BIT   (0x02u) /* CTRL: 32-bit counter */
#define CANSIM_COARSE_DIVIDER (256u)

#define CANSIM_PROTOCOL_VERSION     (2u)
#define CANSIM_RECORD_HELLO         (0x00u)
#define CANSIM_RECORD_FRAME         (0x01u)
#define CANSIM_RECORD_HELLO_REQUEST (0x02u)
#define CANSIM_FLAG_EXTENDED        (0x01u)
#define CANSIM_FLAG_REMOTE          (0x02u)
#define CANSIM_CAN_ID_EXTENDED      (0x80000000u) /* Can_IdType: bit 31 marks an extended id */
#define CANSIM_CAN_ID_MASK          (0x1FFFFFFFu)

/* Frame record: type, can_id (4), flags, length, time_us (4), data (0..8). */
#define CANSIM_FRAME_HEADER (11u)
#define CANSIM_RECORD_MAX   (CANSIM_FRAME_HEADER + 8u)
/* COBS adds one byte per 254 (one here), then the 0x00 delimiter. */
#define CANSIM_ENCODED_MAX  (CANSIM_RECORD_MAX + 2u)
#define CANSIM_TX_DEPTH     (8u)

typedef struct
{
    uint8     bytes[CANSIM_ENCODED_MAX];
    uint8     length;
    boolean   confirm; /* a frame (CanIf waits for its confirmation), not a hello */
    PduIdType swPduHandle;
} CanSim_RecordType;

static CanSim_RecordType CanSim_TxQueue[CANSIM_TX_DEPTH];
static uint8             CanSim_TxHead   = 0u;
static uint8             CanSim_TxCount  = 0u;
static uint8             CanSim_TxPos    = 0u; /* bytes of the head record handed to the UART */
static boolean           CanSim_TxActive = FALSE;

static uint8   CanSim_RxBuffer[CANSIM_ENCODED_MAX];
static uint8   CanSim_RxLength   = 0u;
static boolean CanSim_RxOverflow = FALSE;

static volatile Can_ControllerStateType CanSim_State = CAN_CS_UNINIT;

static uint32 CanSim_TimeLast       = 0u;
static uint32 CanSim_TimeCoarseLast = 0u;
static uint64 CanSim_TimeTicks      = 0u;

/* ECU time in µs since Can_Init. TIMER1 gives the ticks since the last call modulo
 * 2^32 (171 s); the coarse timer, read alongside, how many times 2^32: the ticks
 * are the TIMER1 difference plus the multiple of 2^32 nearest to the coarse
 * estimate, which is off by less than two coarse ticks. Exact for frames sent up
 * to 12.2 h apart, the coarse timer's own wrap. */
static uint32 CanSim_TimeUs(void)
{
    SuspendAllInterrupts();
    uint32 now       = CANSIM_TIMER_VALUE;
    uint32 nowCoarse = CANSIM_COARSE_VALUE;
    uint64 elapsed   = (uint32)(CanSim_TimeLast - now); /* down-counters */
    uint64 estimate  = (uint64)(uint32)(CanSim_TimeCoarseLast - nowCoarse) * CANSIM_COARSE_DIVIDER;
    if (estimate > elapsed)
    {
        elapsed += ((estimate - elapsed + 0x80000000u) >> 32u) << 32u;
    }
    CanSim_TimeTicks += elapsed;
    CanSim_TimeLast       = now;
    CanSim_TimeCoarseLast = nowCoarse;
    uint64 ticks          = CanSim_TimeTicks;
    ResumeAllInterrupts();
    return (uint32)(ticks / CANSIM_TIMER_TICKS_P_US);
}

/* COBS: out gets the encoded record and its 0x00 delimiter; returns its length. */
static uint8 CanSim_CobsEncode(const uint8* in, uint8 length, uint8* out)
{
    uint8 code_pos = 0u;
    uint8 code     = 1u;
    uint8 pos      = 1u;
    for (uint8 i = 0u; i < length; i++)
    {
        if (in[i] == 0u)
        {
            out[code_pos] = code;
            code_pos      = pos;
            pos++;
            code = 1u;
        }
        else
        {
            out[pos] = in[i];
            pos++;
            code++;
        }
    }
    out[code_pos] = code;
    out[pos]      = 0u;
    return (uint8)(pos + 1u);
}

/* Decodes a record received without its delimiter: E_NOT_OK if malformed. */
static Std_ReturnType CanSim_CobsDecode(const uint8* in, uint8 length, uint8* out, uint8* out_length)
{
    uint8 i = 0u;
    uint8 n = 0u;
    while (i < length)
    {
        uint8 code = in[i];
        /* The last group ends exactly at length (the delimiter is stripped). */
        if ((code == 0u) || ((uint16)i + code > (uint16)length))
        {
            return E_NOT_OK;
        }
        i++;
        for (uint8 k = 1u; k < code; k++)
        {
            out[n] = in[i];
            n++;
            i++;
        }
        if ((code != 0xFFu) && (i < length))
        {
            out[n] = 0u;
            n++;
        }
    }
    *out_length = n;
    return E_OK;
}

/* Interrupts locked: hands the first byte of the head record to the UART; the Tx
 * interrupt sends the rest. */
static void CanSim_StartTx(void)
{
    if ((CanSim_TxActive == FALSE) && (CanSim_TxCount > 0u))
    {
        CanSim_TxActive  = TRUE;
        CanSim_TxPos     = 1u;
        CANSIM_UART_DATA = CanSim_TxQueue[CanSim_TxHead].bytes[0];
    }
}

/* A frame record (confirm) gets its time_us here, under the same lock as its place
 * in the queue, so frames leave in the order of their times (spec section 6). */
static Std_ReturnType CanSim_Queue(uint8* record, uint8 length, boolean confirm, PduIdType swPduHandle)
{
    Std_ReturnType result = CAN_BUSY;
    SuspendAllInterrupts();
    if (CanSim_TxCount < CANSIM_TX_DEPTH)
    {
        if (confirm == TRUE)
        {
            uint32 time = CanSim_TimeUs();
            record[7]   = (uint8)time;
            record[8]   = (uint8)(time >> 8u);
            record[9]   = (uint8)(time >> 16u);
            record[10]  = (uint8)(time >> 24u);
        }
        CanSim_RecordType* slot = &CanSim_TxQueue[(CanSim_TxHead + CanSim_TxCount) % CANSIM_TX_DEPTH];
        slot->length            = CanSim_CobsEncode(record, length, slot->bytes);
        slot->confirm           = confirm;
        slot->swPduHandle       = swPduHandle;
        CanSim_TxCount++;
        CanSim_StartTx();
        result = E_OK;
    }
    ResumeAllInterrupts();
    return result;
}

/* At Can_Init, and for each hello request (spec section 2): dropped when the
 * queue is full, the bus side asks again. */
static void CanSim_SendHello(void)
{
    uint8 hello[] = {CANSIM_RECORD_HELLO, CANSIM_PROTOCOL_VERSION, CAN_SIM_CONTROLLER};
    (void)CanSim_Queue(hello, (uint8)sizeof(hello), FALSE, 0u);
}

static void CanSim_ChannelInit(void)
{
    SuspendAllInterrupts();
    CanSim_TxHead         = 0u;
    CanSim_TxCount        = 0u;
    CanSim_TxActive       = FALSE;
    CanSim_RxLength       = 0u;
    CanSim_RxOverflow     = FALSE;
    CANSIM_COARSE_CTRL    = 0u;
    CANSIM_COARSE_LOAD    = 0xFFFFFFFFu;
    CANSIM_COARSE_CTRL    = CANSIM_COARSE_ENABLE | CANSIM_COARSE_DIV_256 | CANSIM_COARSE_32BIT;
    CanSim_TimeLast       = CANSIM_TIMER_VALUE;
    CanSim_TimeCoarseLast = CANSIM_COARSE_VALUE;
    CanSim_TimeTicks      = 0u;
    CANSIM_UART_BAUDDIV   = 16u;
    CANSIM_UART_INT       = CANSIM_INT_TX | CANSIM_INT_RX;
    CANSIM_UART_CTRL      = CANSIM_UART_TX_EN | CANSIM_UART_RX_EN | CANSIM_UART_TX_INT | CANSIM_UART_RX_INT;
    ResumeAllInterrupts();
    CanSim_SendHello();
}

/* The controller left STARTED: frames not yet sent are dropped, unconfirmed. */
static void CanSim_ChannelFlush(void)
{
    SuspendAllInterrupts();
    /* Keep the record on its way out (unconfirmed) and every hello. */
    uint8 kept = 0u;
    for (uint8 i = 0u; i < CanSim_TxCount; i++)
    {
        CanSim_RecordType* record = &CanSim_TxQueue[(CanSim_TxHead + i) % CANSIM_TX_DEPTH];
        if ((i == 0u) && (CanSim_TxActive == TRUE))
        {
            record->confirm = FALSE;
        }
        else if (record->confirm == TRUE)
        {
            continue;
        }
        else
        {
            /* a hello waiting */
        }
        CanSim_TxQueue[(CanSim_TxHead + kept) % CANSIM_TX_DEPTH] = *record;
        kept++;
    }
    CanSim_TxCount = kept;
    ResumeAllInterrupts();
}

/* E_OK, or CAN_BUSY when the queue is full. */
static Std_ReturnType CanSim_ChannelWrite(const Can_PduType* PduInfo)
{
    uint8  record[CANSIM_RECORD_MAX];
    uint32 id    = PduInfo->id & CANSIM_CAN_ID_MASK;
    uint8  flags = ((PduInfo->id & CANSIM_CAN_ID_EXTENDED) != 0u) ? CANSIM_FLAG_EXTENDED : 0u;
    record[0]    = CANSIM_RECORD_FRAME;
    record[1]    = (uint8)id;
    record[2]    = (uint8)(id >> 8u);
    record[3]    = (uint8)(id >> 16u);
    record[4]    = (uint8)(id >> 24u);
    record[5]    = flags;
    record[6]    = PduInfo->length; /* time_us: CanSim_Queue */
    for (uint8 i = 0u; i < PduInfo->length; i++)
    {
        record[CANSIM_FRAME_HEADER + i] = PduInfo->sdu[i];
    }
    return CanSim_Queue(record, (uint8)(CANSIM_FRAME_HEADER + PduInfo->length), TRUE, PduInfo->swPduHandle);
}

const Can_ConfigType Can_Config = {0u};

void Can_Init(const Can_ConfigType* Config)
{
    (void)Config;
    CanSim_State = CAN_CS_STOPPED;
    CanSim_ChannelInit();
}

Std_ReturnType Can_SetControllerMode(uint8 Controller, Can_ControllerStateType Transition)
{
    Std_ReturnType result = E_NOT_OK;
    if ((Controller == CAN_SIM_CONTROLLER) && (CanSim_State != CAN_CS_UNINIT) && (Transition != CAN_CS_UNINIT))
    {
        CanSim_State = Transition;
        if (Transition != CAN_CS_STARTED)
        {
            CanSim_ChannelFlush();
        }
        CanIf_ControllerModeIndication(Controller, Transition);
        result = E_OK;
    }
    return result;
}

Std_ReturnType Can_Write(Can_HwHandleType Hth, const Can_PduType* PduInfo)
{
    Std_ReturnType result = E_NOT_OK;
    if ((Hth == CAN_SIM_HTH) && (CanSim_State == CAN_CS_STARTED) && (PduInfo->length <= 8u))
    {
        result = CanSim_ChannelWrite(PduInfo);
    }
    return result;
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

/* A frame from the Bus Channel (CanIf_RxIndication): E_NOT_OK if the controller is
 * not started or the frame is longer than 8 bytes. */
static Std_ReturnType CanSim_Receive(Can_IdType id, const uint8* data, uint8 length)
{
    Std_ReturnType result = E_NOT_OK;
    if ((CanSim_State == CAN_CS_STARTED) && (length <= 8u))
    {
        uint8 sdu[8];
        for (uint8 i = 0u; i < length; i++)
        {
            sdu[i] = data[i];
        }
        const Can_HwType  mailbox = {.CanId = id, .Hoh = CAN_SIM_HRH, .ControllerId = CAN_SIM_CONTROLLER};
        const PduInfoType pdu     = {.SduDataPtr = sdu, .MetaDataPtr = NULL_PTR, .SduLength = length};
        CanIf_RxIndication(&mailbox, &pdu);
        result = E_OK;
    }
    return result;
}

static void CanSim_HandleRecord(void)
{
    uint8 record[CANSIM_ENCODED_MAX];
    uint8 length = 0u;
    if (CanSim_CobsDecode(CanSim_RxBuffer, CanSim_RxLength, record, &length) != E_OK)
    {
        /* Not a record: dropped. */
    }
    else if ((length == 1u) && (record[0] == CANSIM_RECORD_HELLO_REQUEST))
    {
        CanSim_SendHello();
    }
    else if (
        (length >= CANSIM_FRAME_HEADER) && (record[0] == CANSIM_RECORD_FRAME) && (record[6] <= 8u)
        && (length == (CANSIM_FRAME_HEADER + record[6])) && ((record[5] & CANSIM_FLAG_REMOTE) == 0u))
    {
        Can_IdType id = (Can_IdType)record[1] | ((Can_IdType)record[2] << 8u) | ((Can_IdType)record[3] << 16u)
                        | ((Can_IdType)record[4] << 24u);
        if ((record[5] & CANSIM_FLAG_EXTENDED) != 0u)
        {
            id |= CANSIM_CAN_ID_EXTENDED;
        }
        (void)CanSim_Receive(id, &record[CANSIM_FRAME_HEADER], record[6]);
    }
    else
    {
        /* Other records (hello, remote frames, unknown types) are ignored. */
    }
}

void Can_CAN0_RxInterrupt(void);
void Can_CAN0_TxInterrupt(void);

void Can_CAN0_RxInterrupt(void)
{
    CANSIM_UART_INT = CANSIM_INT_RX;
    while ((CANSIM_UART_STATE & CANSIM_UART_RXFULL) != 0u)
    {
        uint8 byte = (uint8)CANSIM_UART_DATA;
        if (byte == 0u)
        {
            if ((CanSim_RxOverflow == FALSE) && (CanSim_RxLength > 0u))
            {
                CanSim_HandleRecord();
            }
            CanSim_RxLength   = 0u;
            CanSim_RxOverflow = FALSE;
        }
        else if (CanSim_RxLength < CANSIM_ENCODED_MAX)
        {
            CanSim_RxBuffer[CanSim_RxLength] = byte;
            CanSim_RxLength++;
        }
        else
        {
            CanSim_RxOverflow = TRUE;
        }
    }
}

void Can_CAN0_TxInterrupt(void)
{
    CANSIM_UART_INT = CANSIM_INT_TX;
    if (CanSim_TxActive == TRUE)
    {
        const CanSim_RecordType* record = &CanSim_TxQueue[CanSim_TxHead];
        if (CanSim_TxPos < record->length)
        {
            CANSIM_UART_DATA = record->bytes[CanSim_TxPos];
            CanSim_TxPos++;
        }
        else
        {
            /* Its last byte is out: the record is on the bus. */
            boolean   confirm = record->confirm;
            PduIdType handle  = record->swPduHandle;
            CanSim_TxHead     = (uint8)((CanSim_TxHead + 1u) % CANSIM_TX_DEPTH);
            CanSim_TxCount--;
            CanSim_TxActive = FALSE;
            CanSim_StartTx();
            if (confirm == TRUE)
            {
                CanIf_TxConfirmation(handle);
            }
        }
    }
}
