/* SPDX-License-Identifier: Apache-2.0 */
/*
 * CAN types shared by the CAN driver, CanIf and the transceiver driver
 * (AUTOSAR SWS CAN Driver, R4.4 and later). Upstream ships no CAN driver, and
 * every CAN driver needs the same types (the Target's, or a Module Test's own).
 */
#ifndef CAN_GENERALTYPES_H
#define CAN_GENERALTYPES_H

#include "ComStack_Types.h"

/* Std_ReturnType value of Can_Write when no hardware object is free. */
#define CAN_BUSY ((Std_ReturnType)0x02u)

/* Bit 31 set: extended (29-bit) id; bit 30 set: CAN FD frame. */
typedef uint32 Can_IdType;

typedef uint16 Can_HwHandleType;

typedef struct
{
    PduIdType  swPduHandle;
    uint8      length;
    Can_IdType id;
    uint8*     sdu;
} Can_PduType;

typedef struct
{
    Can_IdType       CanId;
    Can_HwHandleType Hoh;
    uint8            ControllerId;
} Can_HwType;

typedef enum
{
    CAN_CS_UNINIT  = 0x00u,
    CAN_CS_STARTED = 0x01u,
    CAN_CS_STOPPED = 0x02u,
    CAN_CS_SLEEP   = 0x03u
} Can_ControllerStateType;

typedef enum
{
    CAN_ERRORSTATE_ACTIVE,
    CAN_ERRORSTATE_PASSIVE,
    CAN_ERRORSTATE_BUSOFF
} Can_ErrorStateType;

typedef struct
{
    uint32 nanoseconds;
    uint32 seconds;
} Can_TimeStampType;

typedef enum
{
    CANTRCV_TRCVMODE_SLEEP,
    CANTRCV_TRCVMODE_STANDBY,
    CANTRCV_TRCVMODE_NORMAL
} CanTrcv_TrcvModeType;

typedef enum
{
    CANTRCV_WUMODE_ENABLE,
    CANTRCV_WUMODE_DISABLE,
    CANTRCV_WUMODE_CLEAR
} CanTrcv_TrcvWakeupModeType;

typedef enum
{
    CANTRCV_WU_ERROR,
    CANTRCV_WU_NOT_SUPPORTED,
    CANTRCV_WU_BY_BUS,
    CANTRCV_WU_INTERNALLY,
    CANTRCV_WU_RESET,
    CANTRCV_WU_POWER_ON,
    CANTRCV_WU_BY_PIN,
    CANTRCV_WU_BY_SYSERR
} CanTrcv_TrcvWakeupReasonType;

#endif /* CAN_GENERALTYPES_H */
