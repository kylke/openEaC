# Os Module

EasyXMen's OS kernel (`impl/RTOS/Kernel`, `impl/RTOS/Extend`) and the Ports the Targets use (`impl/RTOS/Portable/Processor/<Port>`), with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream Os`; never edit them.

- Config Source built-ins: the `os` Domain (`os`, `task`, `alarm`) and the `target` Domain.
- The Module Generator adds per core the idle task `Os_IdleTask_Core0`, the system counter `SystemTimer_Core0` and its ISR `Os_SysTimerIsr_Core0`. Single core for now.
- Category-2 ISRs are derived, not declared (adr/0008): for each CAN controller the Application's ECU is connected to (`implements(buses)`) whose Target Description gives interrupts (`can_controller(rx_irq, tx_irq, isr_priority)`), and when the Application has CanIf (`uses = ["CanIf"]`: the driver is compiled with it), the Config installs `Can_<controller>_Rx` and `Can_<controller>_Tx`, whose bodies call the driver's `Can_<controller>_RxInterrupt()` and `Can_<controller>_TxInterrupt()`. An `isr()` built-in for application interrupts is not supported yet.
- A Target provides `eac::target_os` with the `EAC_OS_PORT` and `EAC_OS_OWN_SOURCES` (MCU Layer) properties; the project provides `eac::integration` (`Os_MemMap.h`, `Os_Arti.h`, `Ioc.h`).

## Module Tests

In `tests/` (adr/0010), run on each Target since they exercise its Port and MCU Layer:

- `full/` (`os-full`): preemption, an alarm activating a task, an event, the startup, error, shutdown, pre-task and post-task hooks.
- `minimal/` (`os-minimal`): the smallest Config (one autostart task, nothing else) builds and starts.

## Config Contract notes

Learned by building against the kernel; none is documented upstream. The Module Generator encodes them; keep them in mind when changing templates:

- The Cortex-M Port requires `ENABLE_CLONE_TECH TRUE`, which makes `Os_SCB_FA_Inf` an array of `Os_SCBType`, while `Os_TCB`, `Os_CCB`, `Os_ACB`, `Os_ECB` stay arrays of pointers.
- `SYNC_POINTS_MAX` must be ≥ 4: StartOS uses sync points 0..3 and panics otherwise.
- Every core needs an idle task: lowest priority (0), autostart in all modes, never terminates; its id goes in `Os_TASK_IDLE_Inf`. Task ids order: extended tasks, then basic tasks, idle last (`Os_TaskIdRange`).
- Alarm actions are Config-generated callbacks (`Os_AlarmCfg[].AlarmCallback`), and ISR bodies are Config-generated wrappers using `OS_HAL_ISR2_PROLOGUE/EPILOGUE`, installed through `Os_IntInstall`. Interrupt sources are Port or MCU Layer symbols (`OS_ISR_SysTick_IRQn`, `OS_ISR_UART1_RX_ADDR`): `Os_Interrupt_Cfg.c` includes `Os_Hal_Define.h`, the MCU Layer's header that gathers both. The Port enables every installed source in `StartOS()`; a peripheral that does not enable its own interrupt never raises it.
- `Os_Core_CfgData.h` is for Port sources only; including it from `Os_CfgData.h` creates an include cycle through `Os_Arch_Irq.h`.
- Application modes are bit masks (`OSDEFAULTAPPMODE` = 0x1). Interrupt priorities are logical: 1 lowest, higher more urgent.
- Initialize Config tables with designated initializers (`.Field = ...`): Upstream structs have `#if`-dependent fields.

## Overrides

Shadowed Upstream headers go in `overrides/include/` (first on the include path). List each here with the reason, so it can be reported upstream and deleted once fixed. None so far.
