// SPDX-License-Identifier: Apache-2.0
// Another program on SIL Kit's clock, for adapter.rs:
//
//     tool <registry> <name> <bus> <steps> <id> <period>
//
// In every <period>th of its steps of 1 ms it sends the Frame <id>, with the
// number of the step in its bytes 1 and 2. It prints "<ms> <id> <data>" for
// each Frame it receives, <ms> being the step it was sent in, and "late" when
// that step is not the one before its own. After <steps> steps (0: never) it
// stops the run.
#include <stdio.h>
#include <stdlib.h>

#include "silkit/capi/SilKit.h"

static uint64_t step_ns = 1000000;
static uint64_t steps, last_step, period, begun_ns;
static uint32_t own_id;
static SilKit_CanController* can;
static SilKit_LifecycleService* lifecycle;

static void check(const char* what, SilKit_ReturnCode code)
{
    if (code != SilKit_ReturnCode_SUCCESS)
    {
        fprintf(stderr, "%s: %s\n", what, SilKit_GetLastErrorString());
        exit(1);
    }
}

// Runs in the same thread as `step`.
static void received(void* context, SilKit_CanController* controller, SilKit_CanFrameEvent* event)
{
    (void)context;
    (void)controller;
    if (steps > 0 && event->timestamp < begun_ns)
        puts("late");
    printf("%llu %x ", (unsigned long long)(event->timestamp / step_ns), (unsigned)event->frame->id);
    for (size_t i = 0; i < event->frame->data.size; i++)
        printf("%02x", event->frame->data.data[i]);
    puts("");
}

static void ready(void* context, SilKit_LifecycleService* service)
{
    (void)context;
    (void)service;
    check("start", SilKit_CanController_Start(can));
}

static void step(void* context, SilKit_TimeSyncService* time_sync, SilKit_NanosecondsTime now, SilKit_NanosecondsTime duration)
{
    (void)context;
    (void)time_sync;
    (void)duration;
    begun_ns = now;
    fflush(stdout);
    if (steps % period == 0)
    {
        uint8_t data[4] = {2, (uint8_t)steps, (uint8_t)(steps >> 8), 0};
        SilKit_CanFrame frame;
        SilKit_Struct_Init(SilKit_CanFrame, frame);
        frame.id = own_id;
        frame.dlc = sizeof data;
        frame.data.data = data;
        frame.data.size = sizeof data;
        check("send", SilKit_CanController_SendFrame(can, &frame, NULL));
    }
    if (++steps == last_step)
        check("stop", SilKit_LifecycleService_Stop(lifecycle, "done"));
}

int main(int argc, char** argv)
{
    SilKit_ParticipantConfiguration* config = NULL;
    SilKit_Participant* participant = NULL;
    SilKit_LifecycleConfiguration together;
    SilKit_TimeSyncService* time_sync = NULL;
    SilKit_ParticipantState state;
    SilKit_HandlerId id;

    if (argc != 7)
        return 2;
    last_step = strtoull(argv[4], NULL, 10);
    own_id = (uint32_t)strtoul(argv[5], NULL, 16);
    period = strtoull(argv[6], NULL, 10);
    check("configuration", SilKit_ParticipantConfiguration_FromString(&config, "{\"Logging\": {\"Sinks\": []}}"));
    check("participant", SilKit_Participant_Create(&participant, config, argv[2], argv[1]));
    check("controller", SilKit_CanController_Create(&can, participant, "CAN", argv[3]));
    check("handler", SilKit_CanController_AddFrameHandler(can, NULL, received, SilKit_Direction_Receive, &id));
    SilKit_Struct_Init(SilKit_LifecycleConfiguration, together);
    together.operationMode = SilKit_OperationMode_Coordinated;
    check("lifecycle", SilKit_LifecycleService_Create(&lifecycle, participant, &together));
    check("ready", SilKit_LifecycleService_SetCommunicationReadyHandler(lifecycle, NULL, ready));
    check("time", SilKit_TimeSyncService_Create(&time_sync, lifecycle));
    check("step", SilKit_TimeSyncService_SetSimulationStepHandler(time_sync, NULL, step, step_ns));
    check("run", SilKit_LifecycleService_StartLifecycle(lifecycle));
    check("wait", SilKit_LifecycleService_WaitForLifecycleToComplete(lifecycle, &state));
    check("destroy", SilKit_Participant_Destroy(participant));
    puts("ended");
    return 0;
}
