/* SPDX-License-Identifier: Apache-2.0 */
/*
 * CAN driver of the simulated bus (AUTOSAR CAN Driver API, R4.4 and later),
 * called by CanIf through the Can_DriverApi table of its Config.
 *
 * One controller (id 0) with one transmit hardware object (CAN_SIM_HTH) and
 * one receive hardware object (CAN_SIM_HRH) that accepts every frame: CanIf
 * filters in software. Its bus is a Bus Channel (spec/bus-channel.md, adr/0008),
 * or in Simulation time the Step protocol's pipes (spec/step-protocol.md, adr/0013).
 */
#ifndef CAN_H
#define CAN_H

#include "Can_GeneralTypes.h"

/* The Target Description's can_controller CAN0 (target.star): id, transmit_object
 * and receive_object. Configuring fails when they differ (target.cmake). */
#define CAN_SIM_CONTROLLER 0u
#define CAN_SIM_HTH        ((Can_HwHandleType)0u)
#define CAN_SIM_HRH        ((Can_HwHandleType)1u)

/* The driver has nothing to configure. */
typedef struct
{
    uint8 Unused;
} Can_ConfigType;

extern const Can_ConfigType Can_Config;

void           Can_Init(const Can_ConfigType* Config);
Std_ReturnType Can_SetControllerMode(uint8 Controller, Can_ControllerStateType Transition);
Std_ReturnType Can_Write(Can_HwHandleType Hth, const Can_PduType* PduInfo);
Std_ReturnType Can_GetControllerErrorState(uint8 ControllerId, Can_ErrorStateType* ErrorStatePtr);
Std_ReturnType Can_GetControllerRxErrorCounter(uint8 ControllerId, uint8* RxErrorCounterPtr);
Std_ReturnType Can_GetControllerTxErrorCounter(uint8 ControllerId, uint8* TxErrorCounterPtr);

#endif /* CAN_H */
