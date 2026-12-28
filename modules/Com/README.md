# Com Module

EasyXMen's COM (`impl/BSWCode/Com`, AUTOSAR 4.9) with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream Com`; never edit them.

- Config Source built-ins: the `communication` Domain: `implements(network, ecu, buses)` with a network value (`domains/communication/network.star`: a Network Description from `network`, `bus`, `frame`, `pdu`, `signal`, `receiver`, possibly extended by Network Extensions with `extend`; adr/0008, adr/0009), `receive` and `communication`.
- `depends`: Common, Arti, Det, IStdLib, Os (`SchM_Com.h`), PduR (`PduR_Com.h`, and `ecu_frames`). The project provides `Com_MemMap.h` and `SchM_Com.h` (exclusive areas through the OS) through `eac::integration`.
- No EcuM, ComM or BswM yet: the Application calls `Com_Init(&Com_PBConfig)`, then `Com_IpduGroupStart(ComConf_ComIPduGroup_Rx, TRUE)`, `Com_IpduGroupStart(ComConf_ComIPduGroup_Tx, TRUE)` and `Com_EnableReceptionDM(ComConf_ComIPduGroup_Rx)`, and calls `Com_MainFunctionRx(0u)` and `Com_MainFunctionTx(0u)` every `communication(main_period_ms)` (see `tests/signals`, or `testbed/apps/door`).
- The Application reads and writes Signals with `Com_ReceiveSignal` / `Com_SendSignal` and the id names `ComConf_ComSignal_<Signal>`. A Signal's C type follows its size: `boolean` for 1 unsigned bit, else the smallest `uint8/16/32/64` or `sint8/16/32/64` that holds it.

## AUTOSAR features (adr/0006)

Against AUTOSAR R25-11 `AUTOSAR_CP_SWS_COM`, chapter 10. Times are converted to main function periods: one that is not a whole number of periods is refused (Rules `communication/periods-multiple-of-main` and `communication/timeouts-multiple-of-main`), and so is one above 65535 periods, which Com keeps in 16 bits (`Com/cycles-fit`).

| AUTOSAR container / parameter | Here | How |
|---|---|---|
| `ComGeneral/ComConfigurationUseDet` | policy | `development(error_detection)` (`COM_DEV_ERROR_DETECT`) |
| `ComGeneral/ComVersionInfoApi` | policy | `development(version_info_apis)` |
| `ComGeneral/ComSupportedIPduGroups`, `ComConfig/ComIPduGroup` (`ComIPduGroupHandleId`), `ComIPdu/ComIPduGroupRef` | derived | Two groups: every received I-PDU in `ComConf_ComIPduGroup_Rx`, every sent one in `ComConf_ComIPduGroup_Tx` |
| `ComIPduGroup/ComIPduGroupGroupRef` | not supported yet | |
| `ComGeneral/ComCancellationSupport`, `ComIPdu/ComIPduCancellationSupport` | not supported yet | |
| `ComGeneral/ComEnableMDTForCyclicTransmission`, `ComTxIPdu/ComMinimumDelayTime` | not supported yet | No minimum delay between transmissions |
| `ComGeneral/ComEnableSignalGroupArrayApi`, `ComConfig/ComSignalGroup` (all of it, with `ComGroupSignal`) | not supported yet | Signals only |
| `ComGeneral/ComLargeDataSupport`, `ComIPdu/ComIPduLargeData`, `ComIPdu/ComIPduType` | derived | Normal (not TP) I-PDUs only: Frames are at most 8 bytes |
| `ComGeneral/ComMetaDataSupport`, `ComIPdu/ComMetaDataDefaultItem` | not supported yet | |
| `ComGeneral/ComRetryFailedTransmitRequests` | not supported yet | |
| `ComGeneral/ComEnableSecurityEventReporting`, `ComSecurityEventRefs` | not supported yet | No IdsM |
| `ComGeneral/ComUserCbkHeaderFile` | derived | Notification prototypes are declared in `Com_Cfg.h` |
| `ComConfig/ComMaxIPduCnt`, `ComDataMemSize` | derived | From the Frames and Signals |
| `ComConfig/ComMainFunctionRx/ComMainRxTimeBase`, `ComMainFunctionTx/ComMainTxTimeBase` | declared | `communication(main_period_ms)`, default 10 ms; one Rx and one Tx main function |
| `ComMainFunctionRx/ComMainRxPartitionRef`, `ComMainFunctionTx/ComMainTxPartitionRef`, `ComMainFunctionTx/ComPreparationNotification` | not supported yet | One partition |
| `ComConfig/ComMainFunctionRouteSignals`, `ComIPdu/ComMainFunctionRouteSignalsRef`, `ComConfig/ComGwMapping` (all of it) | not supported yet | No signal gateway |
| `ComIPdu` (`ComIPduHandleId`, `ComIPduDirection`, `ComPduIdRef`, `ComIPduSignalRef`, `ComIPduMainFunctionRef`) | derived | One I-PDU per PDU of a Frame the ECU sends or receives (`ecu_frames`; a Frame carries one PDU); ids `ComConf_ComIPdu_<PDU>`, received ones first |
| `ComIPdu/ComIPduSignalProcessing` | derived | `DEFERRED`: received Signals are processed and notified in `Com_MainFunctionRx` |
| `ComIPdu/ComIPduCallout`, `ComIPduTriggerTransmitCallout`, `ComIPduSignalGroupRef` | not supported yet | |
| `ComTxIPdu/ComTxModeTrue/ComTxMode` (`ComTxModeMode`, `ComTxModeTimePeriod`) | declared | `pdu(send, period_ms)` (or `frame(send, period_ms)`, the one-PDU shortcut): `"periodic"` is `PERIODIC`, `"on_change"` is `DIRECT` without repetitions, `"mixed"` is `MIXED` without repetitions |
| `ComTxMode/ComTxModeTimeOffset` | derived | 0: the first periodic transmission is in the first `Com_MainFunctionTx` after the group starts |
| `ComTxMode/ComTxModeNumberOfRepetitions`, `ComTxModeRepetitionPeriod` | not supported yet | No repetitions |
| `ComTxIPdu/ComTxModeFalse` | not supported yet | No transmission mode selection (needs filters) |
| `ComTxIPdu/ComTxIPduUnusedAreasDefault` | derived | 0 |
| `ComTxIPdu/ComTxIPduClearUpdateBit`, `ComSignal/ComUpdateBitPosition` | not supported yet | No update bits |
| `ComSignal` (`ComHandleId`, `ComBitPosition`, `ComBitSize`, `ComSignalEndianness`, `ComSignalType`, `ComSignalInitValue`) | declared | `signal(start_bit, bits, byte_order, signed, init)`; `ComBitPosition` is the least significant bit for both byte orders, as AUTOSAR; the type follows the size; ids `ComConf_ComSignal_<Signal>`, numbered per direction |
| `ComSignal/ComTransferProperty` | derived | `PENDING` in periodic PDUs, `TRIGGERED_ON_CHANGE` in on-change and mixed ones |
| `ComSignal/ComSignalLength` (`UINT8_N`, `UINT8_DYN`) | not supported yet | Numbers and booleans only; `FLOAT32/64` neither |
| `ComSignal/ComTimeout`, `ComFirstTimeout` | declared | The `timeout_ms` of the ECU's receiver of the Signal in the network: `signal(receivers = {ecu: receiver(timeout_ms)})`, or set by a Network Extension (`extend(receivers = ...)`); the first timeout is the same; the I-PDU monitors the shortest timeout of its Signals |
| `ComSignal/ComRxDataTimeoutAction` | declared | `receive(on_timeout)`: `"keep"` (default, also without `receive`) is `NONE`, `"init"` is `REPLACE` |
| `ComSignal/ComTimeoutSubstitutionValue` (action `SUBSTITUTE`) | not supported yet | |
| `ComSignal/ComFilter` (all of it) | not supported yet | |
| `ComSignal/ComSignalDataInvalidValue`, `ComDataInvalidAction` | not supported yet | |
| `ComSignal/ComInitialValueOnly` | not supported yet | |
| `ComSignal/ComDemEventParameterRefs` | not supported yet | No Dem Module |
| `ComSignal/ComSystemTemplateSystemSignalRef` | not supported yet | No System Template: the network model (adr/0009) replaces it |
| `ComConfig/ComUserModule`, `ComUserModuleCnf/ComUserSignal`, `ComUserCallback` (`ComUserCallbackName`, `ComUserCallbackType` `COM_RX_ACK`) | declared | `receive(notify)`: `void f(void)` called when the Signal is received |
| `ComUserCallback` type `COM_RX_TOUT` | declared | `receive(timeout_notify)`, called on each timeout |
| `ComUserCallback` types `COM_RX_INV`, `COM_TX_ACK`, `COM_TX_ERR`, `COM_TX_TOUT`, `ComUserIPdu`, `ComUserSignalGroup` | not supported yet | |

Upstream features beyond R25-11:

| Upstream feature | Here | How |
|---|---|---|
| Notifications as fields of the Signal (`ComNotification`, as up to AUTOSAR 4.x) | derived | from `receive(notify, timeout_notify)` |
| Partitions, variants (`COM_MULTIPLE_PARTITION_USED`, `COM_MULITIVARIANT_SUPPORT`) | not supported yet | One partition, one variant |

## Config Contract notes

Learned from the Com sources; Upstream ships no example Config. The Module Generator encodes them:

- The Config is four files: `Com_Cfg.h` (switches, sizes, id names, notification prototypes), `Com_Cfg.c` (the runtime state Upstream leaves to the Config: I-PDU states and buffers per main function, Signal values per partition), `Com_PBcfg.h` / `Com_PBcfg.c` (`Com_PBConfig`).
- `Com_Types.h` includes `Com_PBcfg.h` before it defines `Com_ConfigType`: the header declares the set through its struct tag.
- Com numbers I-PDUs in one range, received ones first (`Com_TxConfirmation` rejects lower ids); Signals are numbered per direction, I-PDU by I-PDU.
- A Signal's position is its least significant bit: `SigLsbBytePos` (byte), `SignalPosInByte` (bit), `ComSignalByteLength` (bytes it spans: towards higher bytes for little endian, towards lower ones for big endian).
- Signal values live in one buffer per C type (`Com_Signal<Type>RuntimeBuff`), received Signals first; `SignalInitValueId` is the index in that buffer; `bufferSize` of the init value tables is in bytes (it is passed to `memcpy`).
- Each I-PDU buffer starts with the bytes of its Frame with every Signal at its initial value (`TxIpduInitValuePtr`, `RxIpduInitValuePtr`).
- A periodic or mixed I-PDU refers to its period through `TxModeTrueRefId` in `TxModeTruePeriod`; both modes share that table.
- Reception timeouts without update bits use the I-PDU's deadline monitoring (`RxIPduDMTimeout`); it starts with `Com_EnableReceptionDM` and restarts at each reception and after each timeout, so the timeout notification repeats while nothing is received.

## Deviations of Upstream from AUTOSAR

Kept as they are (Upstream is never edited):

- Com does not compile without at least one received and one sent I-PDU (code outside its `COM_MAX_RXIPDU_NUMBER` / `COM_MAX_TXIPDU_NUMBER` guards). The Rule `Com/sends-and-receives` refuses an ECU that only sends or only receives.

## Overrides

None.

## Module Tests

`tests/signals/` (`com-signals`, adr/0010): Com alone, the test standing in for PduR (`PduR_Transmit` records each PDU, the test calls `Com_TxConfirmation` and `Com_RxIndication`) and for CanIf, which nothing calls, on its own network (`tests/signals/network.star`). In main-function cycles: periodic transmission, initial values, packing of little-endian, big-endian and signed Signals, on-change transmission (and none for an unchanged value), reception with notification, Receiver timeout at the configured cycle and repeated, the timeout restarted by a reception, `on_timeout = "init"` and `"keep"`. Any Det report fails it.

`tests/widths/` (`com-widths`): packing and unpacking, on 18 layouts of one Signal per Frame, 7 to 64 bits, little- and big-endian, signed and unsigned, on and off byte boundaries; each with three values, sent (its bytes compared with ones worked out apart from this repository) and received, alone in its Frame and with every other bit set. Also that writing a Signal leaves its neighbours alone. Com's code for Signals that touch 9 bytes cannot run: a Frame has 8.
