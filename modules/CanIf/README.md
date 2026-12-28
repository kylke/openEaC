# CanIf Module

EasyXMen's CAN Interface (`impl/BSWCode/CanIf`, AUTOSAR 4.9) with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream CanIf`; never edit them.

- Config Source built-ins: the `communication` Domain (no CanIf-specific built-in), and the Target Description's `can_controller` (Target Domain).
- `depends`: Common, Arti, Det, IStdLib, Os (`CanIf_Types.h` includes `Os.h`), PduR (its upper layer, and `ecu_frames`). The project provides `CanIf_MemMap.h` and `SchM_CanIf.h` (exclusive area through the OS) through `eac::integration`.
- The CAN driver comes from the Target: `eac::target_can` provides `Can.h` (Upstream has no CAN driver; `Can_GeneralTypes.h` is Integration Glue, shared by every driver), and its sources (`EAC_CAN_SOURCES`) are compiled into the CanIf library of each ECU Application, since they include CanIf's callback headers (`CanIf.cmake`). On `mps2-an386` it is the simulated controller `mcal/CanSim`, whose frames leave the emulator through the step protocol (adr/0013, `spec/step-protocol.md`). A Module Test has no bus (adr/0010): `eac_module_CanIf_setup(lib app)` refuses the Target's driver for it; it stands in for CanIf, or brings its own driver (`eac_add_application(CAN_DRIVER)`).
- No EcuM or CanSM yet: the Application calls `Can_Init(&Can_Config)`, `CanIf_Init(&CanIf_InitCfgSet)`, then `CanIf_SetControllerMode(CanIfConf_CanIfCtrlCfg_<controller>, CAN_CS_STARTED)` and `CanIf_SetPduMode(..., CANIF_ONLINE)` itself (see `tests/frames`, or `testbed/apps/door`).

## AUTOSAR features (adr/0006)

Against AUTOSAR R25-11 `AUTOSAR_CP_SWS_CANInterface`, chapter 10.

| AUTOSAR container / parameter | Here | How |
|---|---|---|
| `CanIfPublicCfg/CanIfDevErrorDetect`, `CanIfVersionInfoApi` | policy | `development(error_detection, version_info_apis)` |
| `CanIfPrivateCfg/CanIfPrivateDataLengthCheck`, `CanIfRxPduCfg/CanIfRxPduDataLengthCheck`, `CanIfRxPduDataLength` | derived | On: a received Frame shorter than its `frame(length)` is dropped (runtime error to Det) |
| `CanIfPrivateCfg/CanIfPrivateSoftwareFilterType` | derived | Linear search per HRH |
| `CanIfPrivateCfg/CanIfFixedBuffer` | not supported yet | No Tx buffering |
| `CanIfPublicCfg/CanIfPublicMultipleDrvSupport`, `CanIfCtrlDrvCfg` (`CanIfCtrlDrvNameRef`, `CanIfCtrlDrvInitHohConfigRef`) | derived | One CAN driver, the Target's, called through `Can_DriverApi` |
| `CanIfPublicCfg/CanIfPublicHandleTypeEnum` | derived | `Can_HwHandleType` is 16 bits (`Can_GeneralTypes.h`) |
| `CanIfPublicCfg/CanIfPublicTxBuffering`, `CanIfInitCfg/CanIfMaxBufferSize`, `CanIfBufferCfg` (`CanIfBufferSize`, `CanIfBufferHthRef`), `CanIfTxPduCfg/CanIfTxPduBufferRef` | not supported yet | A Frame the driver cannot take (`CAN_BUSY`) is not sent |
| `CanIfPublicCfg/CanIfPublicReadRxPduDataApi`, `CanIfRxPduCfg/CanIfRxPduReadData` | not supported yet | Received Frames go to PduR only |
| `CanIfPublicCfg/CanIfPublicReadRxPduNotifyStatusApi`, `CanIfPublicReadTxPduNotifyStatusApi`, `CanIfRxPduCfg/CanIfRxPduReadNotifyStatus`, `CanIfTxPduCfg/CanIfTxPduReadNotifyStatus` | not supported yet | |
| `CanIfPublicCfg/CanIfPublicSetDynamicTxIdApi` | not supported yet | CAN ids are fixed by the Network Description |
| `CanIfPublicCfg/CanIfPublicTxConfirmPollingSupport` | not supported yet | Needs CanSM |
| `CanIfPublicCfg/CanIfPublicPnSupport`, `CanIfPublicCtrlPnEnable`, `CanIfPublicTrcvPnEnable`, `CanIfTxPduCfg/CanIfTxPduPnFilterPdu` | not supported yet | Partial networking needs CanNm and a transceiver |
| `CanIfPublicCfg/CanIfWakeupSupport`, `CanIfPublicWakeupCheckValidSupport`, `CanIfPublicWakeupCheckValidByNM`, `CanIfCtrlCfg/CanIfCtrlWakeupSupport`, `CanIfTrcvCfg/CanIfTrcvWakeupSupport` | not supported yet | Wakeup needs EcuM |
| `CanIfPublicCfg/CanIfTriggerTransmitSupport`, `CanIfTxPduCfg/CanIfTxPduTriggerTransmit` | not supported yet | |
| `CanIfPublicCfg/CanIfTxOfflineActiveSupport` | not supported yet | |
| `CanIfPublicCfg/CanIfSetBaudrateApi` | not supported yet | `bus(bitrate)` is recorded, the simulated bus has no bit rate |
| `CanIfPublicCfg/CanIfBusMirroringSupport` | not supported yet | No Mirror Module |
| `CanIfPublicCfg/CanIfGlobalTimeSupport` | not supported yet | No StbM |
| `CanIfPublicCfg/CanIfMetaDataSupport` | not supported yet | |
| `CanIfPublicCfg/CanIfPublicCddHeaderFile` | not supported yet | No CDD upper layer |
| `CanIfPublicCfg/CanIfEnableSecurityEventReporting`, `CanIfSecurityEventRefs/*` | not supported yet | No IdsM |
| `CanIfInitCfg/CanIfInitCfgSet` | derived | `CanIf_InitCfgSet` |
| `CanIfInitCfg/CanIfMaxTxPduCfg`, `CanIfMaxRxPduCfg` | derived | The ECU's sent and received Frames |
| `CanIfTxPduCfg` (`CanIfTxPduId`, `CanIfTxPduRef`, `CanIfTxPduCanId`, `CanIfTxPduCanIdMask`, `CanIfTxPduType`, `CanIfTxPduTruncation`) | derived | One Tx Pdu per Frame the ECU sends: `frame(id, length)`, static, 11-bit classic CAN, truncation on |
| `CanIfRxPduCfg` (`CanIfRxPduId`, `CanIfRxPduRef`, `CanIfRxPduCanId`, `CanIfRxPduCanIdMask`, `CanIfRxPduHrhIdRef`) | derived | One Rx Pdu per Frame with a Signal the ECU receives; mask `0x7FF`, 11-bit classic CAN only |
| `CanIfRxPduCfg/CanIfRxPduCanIdRange` | not supported yet | One id per Frame |
| `CanIfTxPduCfg/CanIfTxPduXLParams`, `CanIfRxPduCfg/CanIfRxPduXLParams` | not supported yet | Classic CAN only (no FD, no XL) |
| `CanIfInitHohCfg/CanIfHthCfg` (`CanIfHthCanCtrlIdRef`, `CanIfHthIdSymRef`), `CanIfHrhCfg` (`CanIfHrhCanCtrlIdRef`, `CanIfHrhIdSymRef`, `CanIfHrhSoftwareFilter`) | derived | One BASIC-CAN HTH and HRH per controller, from `can_controller(transmit_object, receive_object)`; software filtering on |
| `CanIfHrhCfg/CanIfHrhRangeCfg` | not supported yet | |
| `CanIfCtrlCfg` (`CanIfCtrlId`, `CanIfCtrlCanCtrlRef`) | derived | The controllers in `implements(buses)`, from `can_controller(id)`; id names `CanIfConf_CanIfCtrlCfg_<controller>` |
| `CanIfTrcvDrvCfg`, `CanIfTrcvCfg` (`CanIfTrcvId`, `CanIfTrcvCanTrcvRef`) | not supported yet | No transceiver driver |
| `CanIfDispatchCfg` (`CanIfDispatchUser*Name`, `CanIfDispatchUser*UL`) | not supported yet | Controller and transceiver events go nowhere until CanSM, CanNm and EcuM exist |

Upstream features beyond R25-11:

| Upstream feature | Here | How |
|---|---|---|
| CAN driver API generation (`CANIF_CAN_AUTOSAR_VERSION`) | derived | AUTOSAR R4.4 driver API |
| Partitions, variants (`CANIF_PARTITION_USED`, `CANIF_VARIANT_NUMBER`) | not supported yet | One partition, one variant |

## Config Contract notes

Learned from the CanIf sources; Upstream ships no example Config. The Module Generator encodes them:

- The Config is five files: `CanIf_Cfg.h` (switches, sizes, id names), `CanIf_CfgTypes.h` (types Upstream leaves to the Config: `Can_DriverApiType`, `CanIf_CtrlConfigType`, `CanIf_TrcvConfigType`, `CanIf_DispatchConfigType`, `CanIf_RuntimeType`, and the tables' declarations), `CanIf_Cfg.c` (`Can_DriverApi`, `CanIf_CtrlCfgData`, `CanIf_CanCtrlId2Index`, `CanIf_DispatchConfigData`, the upper layer arrays `CanIf_UpTxConfirmationArray` and `CanIf_UpRxIndicationArray`, `CanIf_Runtime`), `CanIf_PBcfg.h` / `CanIf_PBcfg.c` (`CanIf_InitCfgSet`).
- `CanIf_Types.h` includes `CanIf_PBcfg.h` before it defines `CanIf_ConfigType`: the header declares the set through its struct tag.
- `CanIf.h` names `EcuM_WakeupSourceType` even without wakeup support: without an EcuM Module, `CanIf_CfgTypes.h` defines it (`uint32`, as AUTOSAR).
- A Tx Pdu's confirmation reaches the upper layer only if it has an `UpConfirmTxPduPtr` status: the Config gives each Tx Pdu its own (`CanIf_UpConfirmTxPdu`, bit 0).
- The driver's hardware object numbers map to HRH indexes through `CanHoh2HrhRef` (`CANIF_HOHID_INVALID` for transmit objects); the HRH and HTH of controller `i` are `i`.
- Each controller's Tx and Rx Pdus must be contiguous (`TxPduIndexMin..MaxExcluded`): `ecu_frames` orders Frames by controller.
- `CanIfUpPduId` is the PduR destination id for a Tx Pdu (its confirmation) and the PduR source id for an Rx Pdu (its indication).

## Deviations of Upstream from AUTOSAR

None found so far.

## Overrides

None.

## Module Tests

`tests/frames/` (`canif-frames`, adr/0010): CanIf alone, the test standing in for PduR above it and playing the CAN driver below it (`tests/frames/driver/Can.h`; `Can_Write` records each frame, the test calls `CanIf_TxConfirmation` and `CanIf_RxIndication`). Starting the controller and going online; each sent PDU written on the transmit object with its Frame's CAN id and length; confirmations and receptions reaching PduR with PduR's ids; a frame with an unknown id dropped, one shorter than its Frame dropped and reported (`CANIF_E_INVALID_DATA_LENGTH`); offline, `CanIf_Transmit` refused (`CANIF_E_STOPPED`). The controller stopped, asleep and after a bus-off: nothing sent, a frame not yet confirmed confirmed with `E_NOT_OK`, the PDU mode to set again after a restart; a frame the driver still receives reaches PduR when stopped or after a bus-off, not when asleep. A driver that refuses, frames of the wrong length, wrong arguments and calls before `CanIf_Init`. The bus-off and mode notifications are not tested: no Module above CanIf takes them yet.
