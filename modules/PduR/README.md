# PduR Module

EasyXMen's PDU Router (`impl/BSWCode/PduR`, AUTOSAR 4.9) with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream PduR`; never edit them.

- Config Source built-ins: the `communication` Domain (no PduR-specific built-in). PduR routes the PDU of every Frame the Application's ECU sends (Com to CanIf) or receives (CanIf to Com).
- `depends`: Common, Arti, Det, IStdLib, Os. `uses`: Com and CanIf, which it calls through its Config (`modules/modules.cmake`). The project provides `PduR_MemMap.h` and `SchM_PduR.h` (exclusive areas through the OS) through `eac::integration`, and `ComStack_Cfg.h` (`PduIdType`, `PduLengthType`: 16 bits).
- `ecu_frames(objects)` in `generator/module.star` is the one place that decides which Frames the ECU sends and receives and their handle ids; the Com and CanIf Module Generators, and Com's Rules, `load("@PduR", "ECU_FRAMES_READS", "ecu_frames")` and declare `ECU_FRAMES_READS` in their `reads` (adr/0012).
- No EcuM yet: the Application calls `PduR_Init(&PduR_PBConfigData)` (`PduR_PBcfg.h`) itself (see `tests/routing`, or `testbed/apps/door`).

## AUTOSAR features (adr/0006)

Against AUTOSAR R25-11 `AUTOSAR_CP_SWS_PDURouter`, chapter 10.

| AUTOSAR container / parameter | Here | How |
|---|---|---|
| `PduRGeneral/PduRDevErrorDetect`, `PduRVersionInfoApi` | policy | `development(error_detection, version_info_apis)` |
| `PduRGeneral/PduRZeroCostOperation` | not supported yet | Routes always go through PduR's tables |
| `PduRGeneral/PduRMetaDataSupport` | not supported yet | CAN Frames have fixed ids; no metadata |
| `PduRBswModules` (`PduRBswModuleRef`, `PduRUpperModule`, `PduRLowerModule`, `PduRCommunicationInterface`, `PduRTransportProtocol`, the API flags `PduRTransmit`, `PduRTxConfirmation`, `PduRRxIndication`, `PduRTriggertransmit`, `PduRCancelTransmit`, `PduRCancelReceive`, `PduRCopyRxData`, `PduRCopyTxData`, `PduRStartOfReception`, `PduRTpRxIndication`, `PduRTpTransmit`, `PduRTpTxConfirmation`, `PduRRetransmission`, `PduRReleaseRxBuffer`) | derived | Com (upper, interface: `Com_RxIndication`, `Com_TxConfirmation`) and CanIf (lower, interface: `CanIf_Transmit`), both required: the Rule `PduR/modules-routed` refuses an Application without either (`modules()`); no transport protocol module yet |
| `PduRRoutingPaths/PduRConfigurationId` | derived | 0 |
| `PduRRoutingPaths/PduRMaxRoutingPathCnt` | derived | One routing path per Frame of the ECU |
| `PduRRoutingPath`, `PduRSrcPdu` (`PduRSrcPduRef`, `PduRSourcePduHandleId`, `PduRSrcPduUpTxConf`), `PduRDestPdu` (`PduRDestPduRef`, `PduRDestPduHandleId`, `PduRDestPduDataProvision`, `PduRTransmissionConfirmation`), `PduRSrcPduRRef`, `PduRDestPduRRef` | derived | One 1:1 interface route per Frame, from the Frame's sender: sent Frames from Com to CanIf with Tx confirmation passed to Com, received Frames from CanIf to Com; data provision `DIRECT`. Ids: `ecu_frames` order, sent Frames first |
| `PduRSrcPdu/PduRSourcePduBlockSize` | not supported yet | Transport protocol only |
| `PduRRoutingPathGroup` (`PduRRoutingPathGroupId`, `PduRIsEnabledAtInit`), `PduRMaxRoutingPathGroupCnt`, `PduRRoutingPath/PduRRoutingPathGroupRef` | not supported yet | Every route is always enabled |
| `PduRRoutingPath/PduRQueueDepth`, `PduRQueueingStrategy`, `PduRTpThreshold`, `PduRDestBufferRef`, `PduRBuffer/PduRPduMaxLength` | not supported yet | Gateway and transport protocol buffering |
| `PduRRoutingPath/PduRDefaultValue` (`PduRDefaultValueElement`, `PduRDefaultValueElementBytePosition`) | not supported yet | Gateway only |
| `PduRDemEventParameterRefs/PDUR_ROUTING_PATH_BUFFER_OVERFLOW` | not supported yet | No Dem Module, no buffers |

Upstream features beyond R25-11:

| Upstream feature | Here | How |
|---|---|---|
| Multicast transport protocol transmission (`PDUR_MULTICAST_TP_TRANSMIT_SUPPORT`) | not supported yet | No transport protocol module yet |
| Partitions (`PDUR_MULITIPARTITION_SUPPORT`), variants (`PDUR_MULITIVARIANT_SUPPORT`) | not supported yet | One partition, one variant |

## Config Contract notes

Learned from the PduR sources; Upstream ships no example Config. The Module Generator encodes them:

- The Config is six files: `PduR_Cfg.h` (switches, sizes, id names `PduRConf_PduRSrcPdu_<PDU>`, `PduRConf_PduRDestPdu_<PDU>`), `PduR_Cfg.c` (`PduR_BswModuleConfigData`: the functions of Com and CanIf), `PduR_PBcfg.h` / `PduR_PBcfg.c` (`PduR_PBConfigData`), and one header per connected Module: `PduR_Com.h` (`PduR_ComTransmit`) and `PduR_CanIf.h` (`PduR_CanIfRxIndication`, `PduR_CanIfTxConfirmation`), mapped to PduR's generic `PduR_Transmit`, `PduR_IfRxIndication`, `PduR_IfTxConfirmation`.
- Source Pdu `i` has routing path `i` (`PduRRoutingTableRef[0].PduRRoutingPathRef[i]`); upper layers transmit and lower layers indicate with source ids, lower layers confirm with destination ids.
- `PduRSrcModulePduIndex` / `PduRDestModulePduIndex` are the ids in the connected Module. Com numbers its I-PDUs in one range, received ones first: a sent Frame's Com id is the number of received Frames plus its Tx index.
- `PduR_ConfigStd` is defined by Upstream (`PduR.c`), not by the Config.

## Deviations of Upstream from AUTOSAR

Kept as they are (Upstream is never edited):

- Interface forwarding reads the `TriggertransmitApi` field of `PduR_BswModuleType`, which only exists with `PDUR_TRIGGER_TRANSMIT` on. The Config turns it on and leaves the functions `NULL_PTR`.

## Overrides

None.

## Module Tests

`tests/routing/` (`pdur-routing`, adr/0010): PduR alone, the test standing in for Com above it and CanIf below it. Each sent PDU reaches `CanIf_Transmit` with CanIf's id and the same bytes, and CanIf's refusal comes back; one confirmation per accepted PDU reaches `Com_TxConfirmation` with Com's id; each received PDU reaches `Com_RxIndication` with Com's id; `PDUR_E_UNINIT` before `PduR_Init` and `PDUR_E_PDU_ID_INVALID` for an unknown id are reported to Det.
