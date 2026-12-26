/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Simulated CAN controller: the AUTOSAR CAN Driver API (Can.h) on a Bus Channel
 * (adr/0008). Frames leave the emulator on CMSDK UART1 as COBS-framed records
 * (spec/bus-channel.md), in the UART's interrupts: Can_CAN0_TxInterrupt sends the
 * queued records byte by byte and confirms each frame once its last byte is handed
 * to the UART; Can_CAN0_RxInterrupt decodes received records and gives their
 * frames to CanIf.
 *
 * Started with "step=<pipes>" on the emulator's command line, the driver runs the
 * ECU in Simulation time instead (adr/0013, spec/step-protocol.md) and leaves the
 * UART alone. Can_StepInterrupt, of CMSDK TIMER0, ends each Step: it reads the next
 * messages from a pipe of the host, the ECU's clock standing still meanwhile.
 */
#include "Can.h"
#include "CanIf_Cbk.h"
#include "CanSim_Channel.h"
#include "CanSim_Step.h"
#include "Os.h"
#include "Target.h"
#include "Target_Host.h"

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

/* CMSDK TIMER0: counts down at SYSCLK to the end of the Step (target.star:
 * step_timer_irq), once: its reload value is 0. */
#define CANSIM_STEP_TIMER_CTRL   (*(volatile uint32*)(0x40000000u))
#define CANSIM_STEP_TIMER_VALUE  (*(volatile uint32*)(0x40000004u))
#define CANSIM_STEP_TIMER_RELOAD (*(volatile uint32*)(0x40000008u))
#define CANSIM_STEP_TIMER_INT    (*(volatile uint32*)(0x4000000Cu)) /* write 1: clear */
#define CANSIM_STEP_TIMER_ENABLE (0x1u)
#define CANSIM_STEP_TIMER_IRQ_EN (0x8u)
#define CANSIM_STEP_PAUSE        (250u) /* 10 us: the interrupts that wait have started */
#define CANSIM_NS_P_TICK         (1000u / CANSIM_TIMER_TICKS_P_US)

/* NVIC interrupt set-pending, interrupts 0 to 31; UART1's Tx interrupt
 * (target.star: tx_irq) is 3 (Os_Mcu_Irq.h). */
#define CANSIM_NVIC_ISPR0       (*(volatile uint32*)(0xE000E200u))
/* The number of the exception that waits, 0 if none does. */
#define CANSIM_ICSR             (*(volatile uint32*)(0xE000ED04u))
#define CANSIM_ICSR_VECTPENDING (0x001FF000u)
#define CANSIM_TX_PENDING       (1u << 3u)

#define CANSIM_COMMAND_LINE_MAX (1024u)

#define CANSIM_CAN_ID_EXTENDED (0x80000000u) /* Can_IdType: bit 31 marks an extended id */
#define CANSIM_CAN_ID_MASK     (0x1FFFFFFFu)
#define CANSIM_TX_DEPTH        (8u)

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

static CanSim_RxType CanSim_Rx;

static volatile Can_ControllerStateType CanSim_State = CAN_CS_UNINIT;

static uint32 CanSim_TimeLast       = 0u;
static uint32 CanSim_TimeCoarseLast = 0u;
static uint64 CanSim_TimeTicks      = 0u;

/* Simulation time (step protocol). */
static boolean       CanSim_Stepped   = FALSE; /* how the ECU was started */
static uint32        CanSim_StepIn    = TARGET_HOST_NO_FILE;
static uint32        CanSim_StepOut   = TARGET_HOST_NO_FILE;
static uint64        CanSim_StepUntil = 0u; /* ticks since Can_Init */
static CanSim_RxType CanSim_StepRx;
static uint8         CanSim_StepBuffer[256]; /* bytes read from the pipe, not decoded yet */
static uint32        CanSim_StepBufferLength = 0u;
static uint32        CanSim_StepBufferPos    = 0u;
static boolean       CanSim_StepReceiving    = FALSE; /* a Step has started, its frames are not all received */

/* ECU time in ticks of TIMER1 since Can_Init. TIMER1 gives the ticks since the last call modulo
 * 2^32 (171 s); the coarse timer, read alongside, how many times 2^32: the ticks
 * are the TIMER1 difference plus the multiple of 2^32 nearest to the coarse
 * estimate, which is off by less than two coarse ticks. Exact for frames sent up
 * to 12.2 h apart, the coarse timer's own wrap. */
static uint64 CanSim_Ticks(void)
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
    return ticks;
}

static uint32 CanSim_TimeUs(void)
{
    return (uint32)(CanSim_Ticks() / CANSIM_TIMER_TICKS_P_US);
}

/* Interrupts locked: hands the first byte of the head record to the UART; the Tx
 * interrupt sends the rest. In Simulation time the Tx interrupt sends it all. */
static void CanSim_StartTx(void)
{
    if (CanSim_Stepped == TRUE)
    {
        if (CanSim_TxCount > 0u)
        {
            CANSIM_NVIC_ISPR0 = CANSIM_TX_PENDING;
        }
    }
    else if ((CanSim_TxActive == FALSE) && (CanSim_TxCount > 0u))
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
        if (CanSim_Stepped == TRUE)
        {
            CanSim_StepSetRecordTime(record, CanSim_TimeUs());
        }
        else if (confirm == TRUE)
        {
            CanSim_SetRecordTime(record, CanSim_TimeUs());
        }
        else
        {
            /* a hello has no time */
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
    uint8 hello[CANSIM_HELLO_LENGTH];
    (void)CanSim_Queue(hello, CanSim_HelloRecord(CAN_SIM_CONTROLLER, hello), FALSE, 0u);
}

/* The pipes are the only way on: the ECU cannot run without them. */
static void CanSim_StepFail(const char* why)
{
    Target_ConsoleWrite("CanSim: Simulation time: ");
    Target_ConsoleWrite(why);
    Target_ConsoleWrite("\n");
    Target_Exit(1u);
}

static void CanSim_StepWrite(const uint8* data, uint32 length)
{
    if (Target_HostWrite(CanSim_StepOut, data, length) != E_OK)
    {
        CanSim_StepFail("cannot write to the .out pipe");
    }
}

static void CanSim_StepWriteRecord(const uint8* record, uint8 length)
{
    uint8 bytes[CANSIM_ENCODED_MAX];
    CanSim_StepWrite(bytes, CanSim_CobsEncode(record, length, bytes));
}

/* Can_Init and each hello request: after a 0x00 alone (spec section 4). */
static void CanSim_StepSendHello(uint32 token)
{
    static const uint8 boundary = 0u;
    uint8              hello[CANSIM_STEP_HELLO_LENGTH];
    uint8 length = CanSim_StepHelloRecord(1u << CAN_SIM_CONTROLLER, CanSim_Ticks() * CANSIM_NS_P_TICK, token, hello);
    CanSim_StepWrite(&boundary, 1u);
    CanSim_StepWriteRecord(hello, length);
}

/* Sends the frames waiting and confirms them. */
static void CanSim_StepSendFrames(void)
{
    boolean waiting = TRUE;
    while (waiting == TRUE)
    {
        PduIdType handle = 0u;
        SuspendAllInterrupts();
        waiting = (CanSim_TxCount > 0u) ? TRUE : FALSE;
        if (waiting == TRUE)
        {
            const CanSim_RecordType* record = &CanSim_TxQueue[CanSim_TxHead];
            CanSim_StepWrite(record->bytes, record->length);
            handle        = record->swPduHandle;
            CanSim_TxHead = (uint8)((CanSim_TxHead + 1u) % CANSIM_TX_DEPTH);
            CanSim_TxCount--;
        }
        ResumeAllInterrupts();
        if (waiting == TRUE)
        {
            CanIf_TxConfirmation(handle);
        }
    }
}

/* The Step has ended: the frames still waiting belong to it. */
static void CanSim_StepSendDone(void)
{
    uint8 done[CANSIM_STEP_TIME_LENGTH];
    CanSim_StepSendFrames();
    CanSim_StepWriteRecord(done, CanSim_StepDoneRecord(CanSim_Ticks() * CANSIM_NS_P_TICK, done));
}

/* What the next record asks. The read is where the ECU stands still. */
static CanSim_StepRxKindType CanSim_StepReceive(CanSim_StepRxType* asked)
{
    CanSim_StepRxKindType kind = CANSIM_STEP_RX_NONE;
    while (kind == CANSIM_STEP_RX_NONE)
    {
        if (CanSim_StepBufferPos == CanSim_StepBufferLength)
        {
            CanSim_StepBufferPos    = 0u;
            CanSim_StepBufferLength = Target_HostRead(CanSim_StepIn, CanSim_StepBuffer, sizeof(CanSim_StepBuffer));
            if (CanSim_StepBufferLength == 0u)
            {
                CanSim_StepFail("cannot read from the .in pipe");
            }
        }
        kind = CanSim_StepRxByte(&CanSim_StepRx, CanSim_StepBuffer[CanSim_StepBufferPos], asked);
        CanSim_StepBufferPos++;
    }
    return kind;
}

static void CanSim_StepStartTimer(uint32 ticks)
{
    CANSIM_STEP_TIMER_CTRL   = 0u;
    CANSIM_STEP_TIMER_INT    = 1u;
    CANSIM_STEP_TIMER_RELOAD = 0u;
    CANSIM_STEP_TIMER_VALUE  = ticks;
    CANSIM_STEP_TIMER_CTRL   = CANSIM_STEP_TIMER_ENABLE | CANSIM_STEP_TIMER_IRQ_EN;
}

/* Lets the ECU run until CanSim_StepUntil: FALSE if that time has come. A Step
 * longer than the timer's range takes several turns of it. */
static boolean CanSim_StepRun(void)
{
    boolean runs = FALSE;
    uint64  now  = CanSim_Ticks();
    if (CanSim_StepUntil > now)
    {
        uint64 left = CanSim_StepUntil - now;
        CanSim_StepStartTimer((left > 0xFFFFFFFFu) ? 0xFFFFFFFFu : (uint32)left);
        runs = TRUE;
    }
    return runs;
}

static Std_ReturnType CanSim_Receive(Can_IdType id, const uint8* data, uint8 length);

static void CanSim_ReceiveFrame(const CanSim_RxFrameType* frame)
{
    Can_IdType id = (frame->extended == TRUE) ? (frame->can_id | CANSIM_CAN_ID_EXTENDED) : frame->can_id;
    (void)CanSim_Receive(id, frame->data, frame->length);
}

/* Between two Steps: does what the clock side asks, until it says to run.
 * Receiving many frames takes longer than an OS tick, and the OS's timer keeps
 * only one tick waiting: with canPause (in the step timer's interrupt), other
 * interrupts that wait run between two frames, or the OS would lose time. */
static void CanSim_StepWait(boolean canPause)
{
    boolean runs = FALSE;
    while (runs == FALSE)
    {
        CanSim_StepRxType     asked;
        CanSim_StepRxKindType kind = CanSim_StepReceive(&asked);
        if (kind == CANSIM_STEP_RX_HELLO_REQUEST)
        {
            CanSim_StepSendHello(asked.token);
        }
        else if (kind == CANSIM_STEP_RX_FRAME)
        {
            if (asked.controller == CAN_SIM_CONTROLLER)
            {
                CanSim_ReceiveFrame(&asked.frame);
            }
            if ((canPause == TRUE) && ((CANSIM_ICSR & CANSIM_ICSR_VECTPENDING) != 0u))
            {
                CanSim_StepReceiving = TRUE;
                CanSim_StepStartTimer(CANSIM_STEP_PAUSE);
                break;
            }
        }
        else
        {
            /* Rounded up: the Step never ends before its time. */
            CanSim_StepReceiving = FALSE;
            CanSim_StepUntil     = asked.until_ns / CANSIM_NS_P_TICK;
            CanSim_StepUntil += ((asked.until_ns % CANSIM_NS_P_TICK) != 0u) ? 1u : 0u;
            runs = CanSim_StepRun();
            if (runs == FALSE)
            {
                CanSim_StepSendDone();
            }
        }
    }
}

/* <pipes><suffix>, opened. */
static uint32 CanSim_StepOpen(char* pipes, uint32 length, const char* suffix)
{
    uint32 i = 0u;
    do
    {
        pipes[length + i] = suffix[i];
        i++;
    } while (suffix[i - 1u] != '\0');
    uint32 file = Target_HostOpen(pipes);
    if (file == TARGET_HOST_NO_FILE)
    {
        Target_ConsoleWrite(pipes);
        Target_ConsoleWrite("\n");
        CanSim_StepFail("cannot open this pipe");
    }
    return file;
}

/* Simulation time, when the emulator's command line says "step=<pipes>": opens the
 * pipes <pipes>.in and <pipes>.out. */
static void CanSim_StepDetect(void)
{
    static const char prefix[] = "step=";
    static char       line[CANSIM_COMMAND_LINE_MAX + 8u]; /* and a suffix */
    uint32            length = 0u;
    if (Target_HostCommandLine(line, CANSIM_COMMAND_LINE_MAX) != E_OK)
    {
        CanSim_StepFail("the emulator's command line is too long");
    }
    while ((prefix[length] != '\0') && (line[length] == prefix[length]))
    {
        length++;
    }
    CanSim_Stepped = (prefix[length] == '\0') ? TRUE : FALSE;
    if ((CanSim_Stepped == TRUE) && (CanSim_StepIn == TARGET_HOST_NO_FILE))
    {
        while (line[length] != '\0')
        {
            length++;
        }
        const uint32 start = sizeof(prefix) - 1u;
        CanSim_StepOut     = CanSim_StepOpen(&line[start], length - start, ".out");
        CanSim_StepIn      = CanSim_StepOpen(&line[start], length - start, ".in");
        CanSim_RxInit(&CanSim_StepRx);
    }
}

static void CanSim_ChannelInit(void)
{
    CanSim_StepDetect();
    SuspendAllInterrupts();
    CanSim_TxHead   = 0u;
    CanSim_TxCount  = 0u;
    CanSim_TxActive = FALSE;
    CanSim_RxInit(&CanSim_Rx);
    CANSIM_COARSE_CTRL    = 0u;
    CANSIM_COARSE_LOAD    = 0xFFFFFFFFu;
    CANSIM_COARSE_CTRL    = CANSIM_COARSE_ENABLE | CANSIM_COARSE_DIV_256 | CANSIM_COARSE_32BIT;
    CanSim_TimeLast       = CANSIM_TIMER_VALUE;
    CanSim_TimeCoarseLast = CANSIM_COARSE_VALUE;
    CanSim_TimeTicks      = 0u;
    if (CanSim_Stepped == FALSE)
    {
        CANSIM_UART_BAUDDIV = 16u;
        CANSIM_UART_INT     = CANSIM_INT_TX | CANSIM_INT_RX;
        CANSIM_UART_CTRL    = CANSIM_UART_TX_EN | CANSIM_UART_RX_EN | CANSIM_UART_TX_INT | CANSIM_UART_RX_INT;
    }
    ResumeAllInterrupts();
    if (CanSim_Stepped == TRUE)
    {
        CanSim_StepSendHello(0u);
        CanSim_StepReceiving = FALSE;
        CanSim_StepWait(FALSE);
    }
    else
    {
        CanSim_SendHello();
    }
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
    uint8   record[CANSIM_ENCODED_MAX]; /* time_us: CanSim_Queue */
    uint8   length;
    uint32  id       = PduInfo->id & CANSIM_CAN_ID_MASK;
    boolean extended = ((PduInfo->id & CANSIM_CAN_ID_EXTENDED) != 0u) ? TRUE : FALSE;
    if (CanSim_Stepped == TRUE)
    {
        length = CanSim_StepFrameRecord(CAN_SIM_CONTROLLER, id, extended, PduInfo->sdu, PduInfo->length, record);
    }
    else
    {
        length = CanSim_FrameRecord(id, extended, PduInfo->sdu, PduInfo->length, record);
    }
    return CanSim_Queue(record, length, TRUE, PduInfo->swPduHandle);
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

void Can_CAN0_RxInterrupt(void);
void Can_CAN0_TxInterrupt(void);
void Can_StepInterrupt(void);

void Can_CAN0_RxInterrupt(void)
{
    CANSIM_UART_INT = CANSIM_INT_RX;
    while ((CANSIM_UART_STATE & CANSIM_UART_RXFULL) != 0u)
    {
        CanSim_RxFrameType frame;
        CanSim_RxKindType  kind = CanSim_RxByte(&CanSim_Rx, (uint8)CANSIM_UART_DATA, &frame);
        if (kind == CANSIM_RX_HELLO_REQUEST)
        {
            CanSim_SendHello();
        }
        else if (kind == CANSIM_RX_FRAME)
        {
            CanSim_ReceiveFrame(&frame);
        }
        else
        {
            /* no record ended, or it asks nothing */
        }
    }
}

void Can_CAN0_TxInterrupt(void)
{
    CANSIM_UART_INT = CANSIM_INT_TX;
    if (CanSim_Stepped == TRUE)
    {
        CanSim_StepSendFrames();
    }
    else if (CanSim_TxActive == TRUE)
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

void Can_StepInterrupt(void)
{
    CANSIM_STEP_TIMER_INT = 1u;
    if (CanSim_Stepped == TRUE)
    {
        if (CanSim_StepReceiving == TRUE)
        {
            CanSim_StepWait(TRUE);
        }
        else if (CanSim_StepRun() == FALSE)
        {
            CanSim_StepSendDone();
            CanSim_StepWait(TRUE);
        }
        else
        {
            /* a Step longer than the timer's range goes on */
        }
    }
}
