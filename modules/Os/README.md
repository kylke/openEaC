# Os Module

EasyXMen's OS kernel (`impl/RTOS/Kernel`, `impl/RTOS/Extend`) and the Ports the Targets use (`impl/RTOS/Portable/Processor/<Port>`), with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream Os`; never edit them.

- Config Source built-ins: the `os` Domain (`os`, `task`, `alarm`) and the `target` Domain; the `communication` Domain's `implements(buses)` for the CAN ISRs (below).
- The Module's Rules (`generator/rules.star`) check the kernel's limits and the names the Module adds, with the values of `generator/kernel.star`, which the Module Generator reads too (adr/0012).
- The Module Generator adds per core the idle task `Os_IdleTask_Core0`, the system counter `SystemTimer_Core0` and its ISR `Os_SysTimerIsr_Core0`.
- Category-2 ISRs are derived, not declared (adr/0008). The CAN driver's are installed only in an ECU Application (a Module Test has no bus and never links the Target's driver: `module_test()`) that has CanIf (`uses = ["CanIf"]`: the driver is compiled with it):
  - for each CAN controller the ECU is connected to (`implements(buses)`), `Can_<controller>_Tx` when the Target Description gives `can_controller(tx_irq, isr_priority)`, and `Can_<controller>_Rx` when it also gives `rx_irq`. They call the driver's `Can_<controller>_TxInterrupt()` and `Can_<controller>_RxInterrupt()`;
  - with any of these, one `Can_Step` for all controllers when the Target Description names the timer that ends a Step of Simulation time (`target(step_timer_irq, step_timer_isr_priority)`, adr/0013). It calls `Can_StepInterrupt()`.

  An `isr()` built-in for application interrupts is not supported yet.
- A Target provides `eac::target_os` with the `EAC_OS_PORT` and `EAC_OS_OWN_SOURCES` (MCU Layer) properties; the project provides `eac::integration` (`Os_MemMap.h`, `Os_Arti.h`, `Ioc.h`).

## AUTOSAR features (adr/0006)

Against AUTOSAR R25-11 `AUTOSAR_CP_SWS_OS`, chapter 10: how each configuration container is reached from the Config Source. Single core, scalability class 1, no OS-Applications.

| AUTOSAR container / parameter | Here | How |
|---|---|---|
| `OsTask`: `OsTaskPriority`, `OsTaskAutostart`, `OsTaskEventRef` | declared | `task(name, priority, autostart, events)`; priority 1 to 254 (0 is the idle task's); a task with events is an extended task |
| `OsTask`: stack size (implementation-specific) | declared | `task(stack_size)`, a positive multiple of 8 bytes |
| `OsTask/OsTaskActivation` | derived | 1 for every task |
| `OsTask/OsTaskSchedule` | derived | `FULL` (preemptive) for every task |
| `OsTask/OsTaskAutostart/OsTaskAppModeRef`, `OsAppMode` | derived | one application mode, `OSDEFAULTAPPMODE` |
| `OsTask/OsTaskResourceRef`, `OsResource` | not supported yet | no `resource()` built-in; `GetResource`/`ReleaseResource` have no resources to take |
| `OsEvent/OsEventMask` | derived | one bit per event name, from the tasks' `events`; at most 32 |
| `OsAlarm`, `OsAlarmActivateTask`, `OsAlarmSetEvent` | declared | `alarm(name, activate)` or `alarm(name, set_event, task)` |
| `OsAlarm/OsAlarmCallback`, `OsAlarmIncrementCounter` | not supported yet | |
| `OsAlarm/OsAlarmAutostart` | not supported yet | alarms are started by the application (`SetRelAlarm`, `SetAbsAlarm`) |
| `OsCounter` | derived | the system counter `SystemTimer_Core0`; the only counter alarms can use |
| `OsCounter/OsSecondsPerTick`, `OsDriver` (hardware counter) | declared | `os(tick_us)`, on the Target's system timer (`target(system_timer_irq, system_timer_clock_hz)`): a whole number of timer cycles, at most `target(system_timer_cycles_max)` |
| `OsCounter`: software counters (`IncrementCounter`) | not supported yet | |
| `OsIsr` (category 2) | derived | the system timer ISR, the CAN controllers' ISRs and the step timer's (see above); priorities 1 to `target(isr_priority_max)` |
| `OsIsr` for application interrupts, category 1 | not supported yet | no `isr()` built-in |
| `OsOS/OsHooks`: `OsStartupHook`, `OsShutdownHook`, `OsErrorHook`, `OsPreTaskHook`, `OsPostTaskHook` | declared | `os(startup_hook, shutdown_hook, error_hook, pretask_hook, posttask_hook)` |
| `OsOS/OsHooks/OsProtectionHook` | not supported yet | needs scalability class 2 or more |
| `OsOS/OsStatus` | derived | `EXTENDED` (every service checks its arguments) |
| `OsOS/OsUseGetServiceId`, `OsUseParameterAccess` | derived | on. An error hook tells which service failed with Upstream's `Os_GetDetailedError()` (`Os_Adapt.h`); Upstream has neither `OSErrorGetServiceId()` nor the `OSError_<service>_<parameter>()` macros |
| `OsOS/OsUseResScheduler` | not supported yet | no resources |
| `OsOS/OsStackMonitoring` | not supported yet | off |
| `OsOS/OsNumberOfCores`, `OsSpinlock` | not supported yet | one core |
| `OsOS/OsScalabilityClass` | derived | SC1 |
| FPU context (implementation-specific) | declared | `target(fpu)`, default off: on, the Cortex-M Port enables the FPU (CPACR) and its lazy context stacking at startup (`OS_CFG_ASM_FPU_ENABLE`), for a Target whose C code uses floating-point instructions |
| `OsScheduleTable` | not supported yet | |
| `OsApplication`, `OsTimingProtection`, `OsPeripheralArea`, memory protection | not supported yet | scalability classes 2 to 4 |
| `OsIoc` | not supported yet | `Ioc.h` is empty Integration Glue |

## Module Tests

In `tests/` (adr/0010), run on each Target since they exercise its Port and MCU Layer:

- `full/` (`os-full`): preemption, an alarm activating a task, an event, an event named like a parameter of the kernel (`Tick`), the startup, error, shutdown, pre-task and post-task hooks.
- `minimal/` (`os-minimal`): the smallest Config (one autostart task, nothing else) builds and starts.
- `priorities/` (`os-priorities`): tasks at priorities 1, 40, 100 and 254 preempt each other in order (the ready queue's bit map has a word per 32 priorities), and an alarm sets an event.
- `errors/` (`os-errors`): the errors the services for tasks, events, alarms and counters return for wrong arguments or in the wrong state, with the status and service the error hook is given, and for services a hook must not call. Not tested: a service called from an ISR (applications have none yet), and `NULL_PTR` given to `GetElapsedValue()` or `GetCounterValue()`, which Upstream does not check in this Config.

## Config Contract notes

Learned by building against the kernel; none is documented upstream. The Module Generator encodes them; keep them in mind when changing templates:

- The Cortex-M Port requires `ENABLE_CLONE_TECH TRUE`, which makes `Os_SCB_FA_Inf` an array of `Os_SCBType`, while `Os_TCB`, `Os_CCB`, `Os_ACB`, `Os_ECB` stay arrays of pointers.
- `SYNC_POINTS_MAX` must be ≥ 4: StartOS uses sync points 0..3 and panics otherwise.
- Every core needs an idle task: lowest priority (0), autostart in all modes, never terminates; its id goes in `Os_TASK_IDLE_Inf`. Task ids order: extended tasks, then basic tasks, idle last (`Os_TaskIdRange`).
- Alarm actions are Config-generated callbacks (`Os_AlarmCfg[].AlarmCallback`), and ISR bodies are Config-generated wrappers using `OS_HAL_ISR2_PROLOGUE/EPILOGUE`, installed through `Os_IntInstall`. Interrupt sources are Port or MCU Layer symbols (`OS_ISR_SysTick_IRQn`, `OS_ISR_UART1_TX_ADDR`): `Os_Interrupt_Cfg.c` includes `Os_Hal_Define.h`, the MCU Layer's header that gathers both. The Port enables every installed source in `StartOS()`; a peripheral that does not enable its own interrupt never raises it.
- `Os_Core_CfgData.h` is for Port sources only; including it from `Os_CfgData.h` creates an include cycle through `Os_Arch_Irq.h`.
- Application modes are bit masks (`OSDEFAULTAPPMODE` = 0x1). Interrupt priorities are logical: 1 lowest, higher more urgent.
- Tasks, events and alarms are enum constants (`Os_Task_Cfg.h`, `Os_Event_Cfg.h`, `Os_Alarm_Cfg.h`), so that a name also used by a parameter or a local variable, such as `Tick` in the kernel's `GetAlarm()`, does not break the build, as it would as a macro. Names starting with `CFG_`, `E_OS_`, `IOC_`, `OS_` or `Os_` are refused (a Rule): the kernel defines macros so named after these files, and the compiler would not see the clash. A name must also not be a type, a function or a macro of the kernel, of another Module or of the Application (`TickType`, `Com_Init`, `COM_BUSY`). The compiler refuses a type or a function; a macro defined later it does not.
- Limits the Module's Rules (`generator/rules.star`, with the values of `generator/kernel.star`) check: task priorities up to 254, since `Os_ReadyQueueManageType.PriorityMax` (the highest priority plus one) is a `uint8` and the template's cast would truncate it silently. On Cortex-M, a logical ISR priority p is written to the NVIC as `((p - 1) ^ 0xFF) << (8 - OS_MCU_NVIC_PRIO_BITS)`, truncated to 8 bits: p above 2^bits wraps around to a low priority, and p = 2^bits is hardware priority 0, which `SuspendOSInterrupts` cannot mask (BASEPRI 0 masks nothing). So category-2 ISRs go up to 2^bits - 1, the Target's `isr_priority_max`. SysTick reloads with `Os_SysTimerValue - 1` in a 24-bit register: a tick lasts at most 2^24 cycles (`system_timer_cycles_max`).
- Built with `-O2`, `Os_Arch_Irq.c` warns that `Os_ArchMainSpNest`, one entry per ISR, is read one entry too far in `Os_Arch_GetTerminatedIntMainSP()`. Only the forced exit of an interrupt calls it (`Os_Arch_ForceInterruptExit`), for timing protection (scalability classes 2 and 4), which this Module does not support: the Config turns it off. Look at it again before supporting it.
- Initialize Config tables with designated initializers (`.Field = ...`): Upstream structs have `#if`-dependent fields.

## Overrides

Shadowed Upstream headers go in `overrides/include/` (first on the include path). List each here with the reason, so it can be reported upstream and deleted once fixed. None so far.
