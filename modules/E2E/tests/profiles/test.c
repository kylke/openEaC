/* SPDX-License-Identifier: Apache-2.0 */
/*
 * e2e-profiles Module Test: every profile of the E2E Library, alone, without an OS.
 * For each profile (E2EProfiles_Profiles, below):
 *
 *   1. The sender's first two messages are the known ones, byte for byte.
 *   2. The receiver accepts them, and says so of a repeated message.
 *   3. A message with any single bit changed is refused, and one with another Data ID.
 *   4. One lost message is accepted and reported (OKSOMELOST), several are not
 *      (WRONGSEQUENCE).
 *   5. 300 messages in a row are accepted: 4 and 8 bit counters start over.
 *   6. No message is reported as such.
 *
 * With SyncCounterInit = 0, P02 keeps its last status when too many messages are
 * lost (README, Deviations): E2EProfiles_P02Deviation, to remove when Upstream
 * mends it.
 *
 * Then, of the profiles for methods (P04m, P07m, P08m, P44m), that the Source ID,
 * the message type and the result are checked, and the state machine of
 * E2E_SMCheck.
 *
 * The known messages: P01, P02, P04, P05, P06, P07 and P11 from autosar-e2e 1.0.0
 * (PyPI), another implementation; it has no P08, P22, P44 or method profile: their
 * headers were laid out by hand from AUTOSAR's PRS_E2EProtocol, with its CRCs.
 */
#include "E2E.h"
#include "E2E_P01.h"
#include "E2E_P02.h"
#include "E2E_P04.h"
#include "E2E_P04m.h"
#include "E2E_P05.h"
#include "E2E_P06.h"
#include "E2E_P07.h"
#include "E2E_P07m.h"
#include "E2E_P08.h"
#include "E2E_P08m.h"
#include "E2E_P11.h"
#include "E2E_P22.h"
#include "E2E_P44.h"
#include "E2E_P44m.h"
#include "ModuleTest.h"

#define E2E_PROFILES_LENGTH_MAX 32u
#define E2E_PROFILES_OFFSET     64u /* bits: the header of the profiles with an Offset starts at byte 8 */
#define E2E_PROFILES_ID         0x1234ABCDu
#define E2E_PROFILES_ID_SHORT   0xABCDu
#define E2E_PROFILES_ID_NIBBLE  0x0BCDu /* 12 bits, for the nibble modes */
#define E2E_PROFILES_ID_OTHER   0x0BCCu
#define E2E_PROFILES_SOURCE     0x0A5C3E7u

/* A profile's status, or this when the profile refused to look at the message. */
#define E2E_PROFILES_INPUT_ERROR 0xFFu

/* The values are the same in every profile (P01 and P02 say WRONGCRC, the others ERROR). */
#define E2E_PROFILES_OK            0u
#define E2E_PROFILES_NONEWDATA     1u
#define E2E_PROFILES_WRONGCRC      2u
#define E2E_PROFILES_ERROR         7u
#define E2E_PROFILES_REPEATED      8u
#define E2E_PROFILES_OKSOMELOST    32u
#define E2E_PROFILES_WRONGSEQUENCE 64u

typedef struct
{
    const char* name;
    /* Sets the Config: right, or with another Data ID; mode: P01's and P11's Data ID mode. */
    void (*configure)(uint8 mode, boolean otherId);
    uint8 mode;
    void (*reset)(void); /* the sender's and the receiver's state */
    boolean (*protect)(uint8* data);
    uint8 (*check)(const uint8* data); /* NULL_PTR: no message */
    uint8       length;                /* of a message, in bytes */
    uint8       first;                 /* status of the first message received */
    const char* message[2];
} E2EProfiles_ProfileType;

static uint8 E2EProfiles_Result(Std_ReturnType ret, uint32 status)
{
    return (ret == E2E_E_OK) ? (uint8)status : E2E_PROFILES_INPUT_ERROR;
}

/* ---- the profiles behind one interface ------------------------------------------- */

/* P01 and P02: no length, and "no message" is a flag in the receiver's state. */
#define E2E_PROFILES_SHORT(P, ...)                                                                                  \
    static E2E_##P##ConfigType       E2EProfiles_##P##Config = {__VA_ARGS__};                                       \
    static E2E_##P##ProtectStateType E2EProfiles_##P##Sender;                                                       \
    static E2E_##P##CheckStateType   E2EProfiles_##P##Receiver;                                                     \
    static void                      E2EProfiles_##P##Reset(void)                                                   \
    {                                                                                                               \
        MODULE_TEST_CHECK(E2E_##P##ProtectInit(&E2EProfiles_##P##Sender) == E2E_E_OK);                              \
        MODULE_TEST_CHECK(E2E_##P##CheckInit(&E2EProfiles_##P##Receiver) == E2E_E_OK);                              \
    }                                                                                                               \
    static boolean E2EProfiles_##P##Protect(uint8* data)                                                            \
    {                                                                                                               \
        return E2E_##P##Protect(&E2EProfiles_##P##Config, &E2EProfiles_##P##Sender, data) == E2E_E_OK;              \
    }                                                                                                               \
    static uint8 E2EProfiles_##P##Check(const uint8* data)                                                          \
    {                                                                                                               \
        static const uint8 none[E2E_PROFILES_LENGTH_MAX] = {0u};                                                    \
        E2EProfiles_##P##Receiver.NewDataAvailable       = (data != NULL_PTR) ? TRUE : FALSE;                       \
        const Std_ReturnType ret =                                                                                  \
            E2E_##P##Check(&E2EProfiles_##P##Config, &E2EProfiles_##P##Receiver, (data != NULL_PTR) ? data : none); \
        return E2EProfiles_Result(ret, (uint32)E2EProfiles_##P##Receiver.Status);                                   \
    }

/* The other profiles. */
#define E2E_PROFILES_STATES(P, ...)                                                    \
    static E2E_##P##ConfigType       E2EProfiles_##P##Config = {__VA_ARGS__};          \
    static E2E_##P##ProtectStateType E2EProfiles_##P##Sender;                          \
    static E2E_##P##CheckStateType   E2EProfiles_##P##Receiver;                        \
    static void                      E2EProfiles_##P##Reset(void)                      \
    {                                                                                  \
        MODULE_TEST_CHECK(E2E_##P##ProtectInit(&E2EProfiles_##P##Sender) == E2E_E_OK); \
        MODULE_TEST_CHECK(E2E_##P##CheckInit(&E2EProfiles_##P##Receiver) == E2E_E_OK); \
    }

#define E2E_PROFILES_LONG(P, LENGTH, ...)                                                                        \
    E2E_PROFILES_STATES(P, __VA_ARGS__)                                                                          \
    static boolean E2EProfiles_##P##Protect(uint8* data)                                                         \
    {                                                                                                            \
        return E2E_##P##Protect(&E2EProfiles_##P##Config, &E2EProfiles_##P##Sender, data, (LENGTH)) == E2E_E_OK; \
    }                                                                                                            \
    static uint8 E2EProfiles_##P##Check(const uint8* data)                                                       \
    {                                                                                                            \
        const Std_ReturnType ret = E2E_##P##Check(                                                               \
            &E2EProfiles_##P##Config,                                                                            \
            &E2EProfiles_##P##Receiver,                                                                          \
            data,                                                                                                \
            (data != NULL_PTR) ? (LENGTH) : 0u);                                                                 \
        return E2EProfiles_Result(ret, (uint32)E2EProfiles_##P##Receiver.Status);                                \
    }

/* What a method's message says beside its data; the known messages are this response. */
typedef struct
{
    uint32                source;
    Std_MessageTypeType   type;
    Std_MessageResultType result;
} E2EProfiles_MethodType;

static const E2EProfiles_MethodType E2EProfiles_Response = {
    E2E_PROFILES_SOURCE,
    STD_MESSAGETYPE_RESPONSE,
    STD_MESSAGERESULT_OK};

/* For methods: the client checks a response (source), the server a request (sink). */
#define E2E_PROFILES_METHOD(P)                                                                        \
    E2E_PROFILES_STATES(                                                                              \
        P,                                                                                            \
        .Offset          = E2E_PROFILES_OFFSET,                                                       \
        .MinDataLength   = 256u,                                                                      \
        .MaxDataLength   = 256u,                                                                      \
        .MaxDeltaCounter = 2u)                                                                        \
    static void E2EProfiles_##P##Configure(uint8 mode, boolean otherId)                               \
    {                                                                                                 \
        (void)mode;                                                                                   \
        E2EProfiles_##P##Config.DataID = (otherId == TRUE) ? E2E_PROFILES_ID_OTHER : E2E_PROFILES_ID; \
    }                                                                                                 \
    static boolean E2EProfiles_##P##Send(uint8* data, const E2EProfiles_MethodType* m)                \
    {                                                                                                 \
        return E2E_##P##Protect(                                                                      \
                   &E2EProfiles_##P##Config,                                                          \
                   &E2EProfiles_##P##Sender,                                                          \
                   m->source,                                                                         \
                   m->type,                                                                           \
                   m->result,                                                                         \
                   data,                                                                              \
                   32u)                                                                               \
               == E2E_E_OK;                                                                           \
    }                                                                                                 \
    static uint8 E2EProfiles_##P##Client(const uint8* data, const E2EProfiles_MethodType* m)          \
    {                                                                                                 \
        const Std_ReturnType ret = E2E_##P##SourceCheck(                                              \
            &E2EProfiles_##P##Config,                                                                 \
            &E2EProfiles_##P##Receiver,                                                               \
            m->source,                                                                                \
            m->type,                                                                                  \
            m->result,                                                                                \
            data,                                                                                     \
            (data != NULL_PTR) ? 32u : 0u);                                                           \
        return E2EProfiles_Result(ret, (uint32)E2EProfiles_##P##Receiver.Status);                     \
    }                                                                                                 \
    static uint8 E2EProfiles_##P##Server(const uint8* data, E2EProfiles_MethodType* m)                \
    {                                                                                                 \
        const Std_ReturnType ret = E2E_##P##SinkCheck(                                                \
            &E2EProfiles_##P##Config,                                                                 \
            &E2EProfiles_##P##Receiver,                                                               \
            &m->source,                                                                               \
            m->type,                                                                                  \
            m->result,                                                                                \
            data,                                                                                     \
            32u);                                                                                     \
        return E2EProfiles_Result(ret, (uint32)E2EProfiles_##P##Receiver.Status);                     \
    }                                                                                                 \
    static boolean E2EProfiles_##P##Protect(uint8* data)                                              \
    {                                                                                                 \
        return E2EProfiles_##P##Send(data, &E2EProfiles_Response);                                    \
    }                                                                                                 \
    static uint8 E2EProfiles_##P##Check(const uint8* data)                                            \
    {                                                                                                 \
        return E2EProfiles_##P##Client(data, &E2EProfiles_Response);                                  \
    }

#define E2E_PROFILES_DATA_ID(P, ID)                                                        \
    static void E2EProfiles_##P##Configure(uint8 mode, boolean otherId)                    \
    {                                                                                      \
        (void)mode;                                                                        \
        E2EProfiles_##P##Config.DataID = (otherId == TRUE) ? E2E_PROFILES_ID_OTHER : (ID); \
    }

/* The Data ID list has an id for each counter value. */
#define E2E_PROFILES_DATA_ID_LIST(P)                                                                  \
    static void E2EProfiles_##P##Configure(uint8 mode, boolean otherId)                               \
    {                                                                                                 \
        (void)mode;                                                                                   \
        for (uint8 i = 0u; i < 16u; i++)                                                              \
        {                                                                                             \
            E2EProfiles_##P##Config.DataIDList[i] = (uint8)(((otherId == TRUE) ? 0x51u : 0x31u) + i); \
        }                                                                                             \
    }

E2E_PROFILES_SHORT(
    P01,
    .CRCOffset              = 0u,
    .CounterOffset          = 8u,
    .DataIDNibbleOffset     = 12u,
    .DataLength             = 64u,
    .MaxDeltaCounterInit    = 1u,
    .MaxNoNewOrRepeatedData = 14u,
    .SyncCounterInit        = 0u)
E2E_PROFILES_SHORT(
    P02,
    .DataLength             = 64u,
    .MaxDeltaCounterInit    = 1u,
    .MaxNoNewOrRepeatedData = 15u,
    .SyncCounterInit        = 1u,
    .Offset                 = 0u)
E2E_PROFILES_LONG(
    P04,
    32u,
    .Offset          = E2E_PROFILES_OFFSET,
    .MinDataLength   = 256u,
    .MaxDataLength   = 256u,
    .MaxDeltaCounter = 2u)
E2E_PROFILES_LONG(P05, 32u, .Offset = E2E_PROFILES_OFFSET, .DataLength = 256u, .MaxDeltaCounter = 2u)
E2E_PROFILES_LONG(
    P06,
    32u,
    .Offset          = E2E_PROFILES_OFFSET,
    .MinDataLength   = 256u,
    .MaxDataLength   = 256u,
    .MaxDeltaCounter = 2u)
E2E_PROFILES_LONG(
    P07,
    32u,
    .Offset          = E2E_PROFILES_OFFSET,
    .MinDataLength   = 256u,
    .MaxDataLength   = 256u,
    .MaxDeltaCounter = 2u)
E2E_PROFILES_LONG(
    P08,
    32u,
    .Offset          = E2E_PROFILES_OFFSET,
    .MinDataLength   = 256u,
    .MaxDataLength   = 256u,
    .MaxDeltaCounter = 2u)
E2E_PROFILES_LONG(
    P11,
    8u,
    .DataLength         = 64u,
    .MaxDeltaCounter    = 2u,
    .CRCOffset          = 0u,
    .CounterOffset      = 8u,
    .DataIDNibbleOffset = 12u)
E2E_PROFILES_LONG(P22, 8u, .DataLength = 64u, .MaxDeltaCounter = 2u, .Offset = 0u)
E2E_PROFILES_LONG(
    P44,
    32u,
    .Offset          = E2E_PROFILES_OFFSET,
    .MinDataLength   = 256u,
    .MaxDataLength   = 256u,
    .MaxDeltaCounter = 2u)
E2E_PROFILES_METHOD(P04m)
E2E_PROFILES_METHOD(P07m)
E2E_PROFILES_METHOD(P08m)
E2E_PROFILES_METHOD(P44m)

E2E_PROFILES_DATA_ID_LIST(P02)
E2E_PROFILES_DATA_ID(P04, E2E_PROFILES_ID)
E2E_PROFILES_DATA_ID(P05, E2E_PROFILES_ID_SHORT)
E2E_PROFILES_DATA_ID(P06, E2E_PROFILES_ID_SHORT)
E2E_PROFILES_DATA_ID(P07, E2E_PROFILES_ID)
E2E_PROFILES_DATA_ID(P08, E2E_PROFILES_ID)
E2E_PROFILES_DATA_ID_LIST(P22)
E2E_PROFILES_DATA_ID(P44, E2E_PROFILES_ID)

static void E2EProfiles_P01Configure(uint8 mode, boolean otherId)
{
    const uint16 id = (mode == (uint8)E2E_P01_DATAID_NIBBLE) ? E2E_PROFILES_ID_NIBBLE : E2E_PROFILES_ID_SHORT;
    E2EProfiles_P01Config.DataIDMode = (E2E_P01DataIDMode)mode;
    /* Both bytes differ: E2E_P01_DATAID_ALT uses one at a time. */
    E2EProfiles_P01Config.DataID = (otherId == TRUE) ? 0x0CCCu : id;
}

static void E2EProfiles_P11Configure(uint8 mode, boolean otherId)
{
    const uint16 id = (mode == (uint8)E2E_P11_DATAID_NIBBLE) ? E2E_PROFILES_ID_NIBBLE : E2E_PROFILES_ID_SHORT;
    E2EProfiles_P11Config.DataIDMode = (E2E_P11DataIDMode)mode;
    E2EProfiles_P11Config.DataID     = (otherId == TRUE) ? E2E_PROFILES_ID_OTHER : id;
}

/*
 * The messages: the data before protection is 0xD0, 0xD1, ... (E2EProfiles_Send), the
 * header is written over it. The first status: P01 and P02 say INITIAL; P22 numbers
 * its messages from 1, though the receiver starts as if it had seen 15: one is missing.
 */
static const E2EProfiles_ProfileType E2EProfiles_Profiles[] = {
    {.name      = "P01Both",
     .reset     = E2EProfiles_P01Reset,
     .configure = E2EProfiles_P01Configure,
     .mode      = E2E_P01_DATAID_BOTH,
     .protect   = E2EProfiles_P01Protect,
     .check     = E2EProfiles_P01Check,
     .length    = 8u,
     .first     = (uint8)E2E_P01STATUS_INITIAL,
     .message   = {"ebd0d2d3d4d5d6d7", "b6d1d2d3d4d5d6d7"}},
    {.name      = "P01Alt",
     .reset     = E2EProfiles_P01Reset,
     .configure = E2EProfiles_P01Configure,
     .mode      = E2E_P01_DATAID_ALT,
     .protect   = E2EProfiles_P01Protect,
     .check     = E2EProfiles_P01Check,
     .length    = 8u,
     .first     = (uint8)E2E_P01STATUS_INITIAL,
     .message   = {"2ed0d2d3d4d5d6d7", "ddd1d2d3d4d5d6d7"}},
    {.name      = "P01Low",
     .reset     = E2EProfiles_P01Reset,
     .configure = E2EProfiles_P01Configure,
     .mode      = E2E_P01_DATAID_LOW,
     .protect   = E2EProfiles_P01Protect,
     .check     = E2EProfiles_P01Check,
     .length    = 8u,
     .first     = (uint8)E2E_P01STATUS_INITIAL,
     .message   = {"2ed0d2d3d4d5d6d7", "73d1d2d3d4d5d6d7"}},
    {.name      = "P01Nibble",
     .reset     = E2EProfiles_P01Reset,
     .configure = E2EProfiles_P01Configure,
     .mode      = E2E_P01_DATAID_NIBBLE,
     .protect   = E2EProfiles_P01Protect,
     .check     = E2EProfiles_P01Check,
     .length    = 8u,
     .first     = (uint8)E2E_P01STATUS_INITIAL,
     .message   = {"eab0d2d3d4d5d6d7", "b7b1d2d3d4d5d6d7"}},
    {.name      = "P02",
     .reset     = E2EProfiles_P02Reset,
     .configure = E2EProfiles_P02Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P02Protect,
     .check     = E2EProfiles_P02Check,
     .length    = 8u,
     .first     = (uint8)E2E_P02STATUS_INITIAL,
     .message   = {"93d1d2d3d4d5d6d7", "10d2d2d3d4d5d6d7"}},
    {.name      = "P04",
     .reset     = E2EProfiles_P04Reset,
     .configure = E2EProfiles_P04Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P04Protect,
     .check     = E2EProfiles_P04Check,
     .length    = 32u,
     .first     = (uint8)E2E_P04STATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7002000001234abcd528258ace4e5e6e7e8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d7002000011234abcd66a32ec4e4e5e6e7e8e9eaebecedeeef"}},
    {.name      = "P05",
     .reset     = E2EProfiles_P05Reset,
     .configure = E2EProfiles_P05Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P05Protect,
     .check     = E2EProfiles_P05Check,
     .length    = 32u,
     .first     = (uint8)E2E_P05STATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7fb3700dbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d7f80001dbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeef"}},
    {.name      = "P06",
     .reset     = E2EProfiles_P06Reset,
     .configure = E2EProfiles_P06Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P06Protect,
     .check     = E2EProfiles_P06Check,
     .length    = 32u,
     .first     = (uint8)E2E_P06STATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d70489002000dddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d76951002001dddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeef"}},
    {.name      = "P07",
     .reset     = E2EProfiles_P07Reset,
     .configure = E2EProfiles_P07Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P07Protect,
     .check     = E2EProfiles_P07Check,
     .length    = 32u,
     .first     = (uint8)E2E_P07STATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d70a8208bd0fdbfe4400000020000000001234abcdecedeeef",
          "d0d1d2d3d4d5d6d76eee9de24bdffeba00000020000000011234abcdecedeeef"}},
    {.name      = "P08",
     .reset     = E2EProfiles_P08Reset,
     .configure = E2EProfiles_P08Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P08Protect,
     .check     = E2EProfiles_P08Check,
     .length    = 32u,
     .first     = (uint8)E2E_P08STATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7f57af14e00000020000000001234abcde8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d7588af61f00000020000000011234abcde8e9eaebecedeeef"}},
    {.name      = "P11Both",
     .reset     = E2EProfiles_P11Reset,
     .configure = E2EProfiles_P11Configure,
     .mode      = E2E_P11_DATAID_BOTH,
     .protect   = E2EProfiles_P11Protect,
     .check     = E2EProfiles_P11Check,
     .length    = 8u,
     .first     = (uint8)E2E_P11STATUS_OK,
     .message   = {"ebd0d2d3d4d5d6d7", "b6d1d2d3d4d5d6d7"}},
    {.name      = "P11Nibble",
     .reset     = E2EProfiles_P11Reset,
     .configure = E2EProfiles_P11Configure,
     .mode      = E2E_P11_DATAID_NIBBLE,
     .protect   = E2EProfiles_P11Protect,
     .check     = E2EProfiles_P11Check,
     .length    = 8u,
     .first     = (uint8)E2E_P11STATUS_OK,
     .message   = {"eab0d2d3d4d5d6d7", "b7b1d2d3d4d5d6d7"}},
    {.name      = "P22",
     .reset     = E2EProfiles_P22Reset,
     .configure = E2EProfiles_P22Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P22Protect,
     .check     = E2EProfiles_P22Check,
     .length    = 8u,
     .first     = (uint8)E2E_P22STATUS_OKSOMELOST,
     .message   = {"93d1d2d3d4d5d6d7", "10d2d2d3d4d5d6d7"}},
    {.name      = "P44",
     .reset     = E2EProfiles_P44Reset,
     .configure = E2EProfiles_P44Configure,
     .mode      = 0u,
     .protect   = E2EProfiles_P44Protect,
     .check     = E2EProfiles_P44Check,
     .length    = 32u,
     .first     = (uint8)E2E_P44STATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7002000001234abcd528258ace4e5e6e7e8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d7002000011234abcd66a32ec4e4e5e6e7e8e9eaebecedeeef"}},
    {.name      = "P04m",
     .reset     = E2EProfiles_P04mReset,
     .configure = E2EProfiles_P04mConfigure,
     .mode      = 0u,
     .protect   = E2EProfiles_P04mProtect,
     .check     = E2EProfiles_P04mCheck,
     .length    = 32u,
     .first     = (uint8)E2E_P04MSTATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7002000001234abcd28ebb78540a5c3e7e8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d7002000011234abcd1ccac1ed40a5c3e7e8e9eaebecedeeef"}},
    {.name      = "P07m",
     .reset     = E2EProfiles_P07mReset,
     .configure = E2EProfiles_P07mConfigure,
     .mode      = 0u,
     .protect   = E2EProfiles_P07mProtect,
     .check     = E2EProfiles_P07mCheck,
     .length    = 32u,
     .first     = (uint8)E2E_P07MSTATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7f5516ce97c5c106700000020000000001234abcd40a5c3e7",
          "d0d1d2d3d4d5d6d7913df9b63858109900000020000000011234abcd40a5c3e7"}},
    {.name      = "P08m",
     .reset     = E2EProfiles_P08mReset,
     .configure = E2EProfiles_P08mConfigure,
     .mode      = 0u,
     .protect   = E2EProfiles_P08mProtect,
     .check     = E2EProfiles_P08mCheck,
     .length    = 32u,
     .first     = (uint8)E2E_P08MSTATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7eeb8787000000020000000001234abcd40a5c3e7ecedeeef",
          "d0d1d2d3d4d5d6d743487f2100000020000000011234abcd40a5c3e7ecedeeef"}},
    {.name      = "P44m",
     .reset     = E2EProfiles_P44mReset,
     .configure = E2EProfiles_P44mConfigure,
     .mode      = 0u,
     .protect   = E2EProfiles_P44mProtect,
     .check     = E2EProfiles_P44mCheck,
     .length    = 32u,
     .first     = (uint8)E2E_P44MSTATUS_OK,
     .message =
         {"d0d1d2d3d4d5d6d7002000001234abcd28ebb78540a5c3e7e8e9eaebecedeeef",
          "d0d1d2d3d4d5d6d7002000011234abcd1ccac1ed40a5c3e7e8e9eaebecedeeef"}},
};

/* ---- the test ----------------------------------------------------------------------- */

static void E2EProfiles_Expect(const E2EProfiles_ProfileType* profile, uint8 status, uint8 expected, const char* what)
{
    if (status != expected)
    {
        ModuleTest_LogValue("e2e-profiles: status ", status);
        ModuleTest_LogValue("  expected ", expected);
        ModuleTest_Fail(profile->name);
        ModuleTest_Log(what);
    }
}

static void E2EProfiles_Send(const E2EProfiles_ProfileType* profile, uint8* data)
{
    for (uint8 i = 0u; i < profile->length; i++)
    {
        data[i] = (uint8)(0xD0u + i);
    }
    MODULE_TEST_CHECK(profile->protect(data) == TRUE);
}

static void E2EProfiles_CheckKnown(const E2EProfiles_ProfileType* profile, const uint8* data, const char* known)
{
    static const char digits[] = "0123456789abcdef";
    char              text[(2u * E2E_PROFILES_LENGTH_MAX) + 1u];
    boolean           same = TRUE;

    for (uint8 i = 0u; i < profile->length; i++)
    {
        text[2u * i]        = digits[data[i] >> 4u];
        text[(2u * i) + 1u] = digits[data[i] & 0x0Fu];
    }
    text[2u * profile->length] = '\0';
    for (uint8 i = 0u; i <= (2u * profile->length); i++)
    {
        same = (text[i] == known[i]) ? same : FALSE;
    }
    if (same == FALSE)
    {
        ModuleTest_Fail(profile->name);
        ModuleTest_Log(text);
        ModuleTest_Log(known);
    }
}

static boolean E2EProfiles_Refused(uint8 status)
{
    return ((status == E2E_PROFILES_ERROR) || (status == E2E_PROFILES_WRONGCRC) || (status == E2E_PROFILES_INPUT_ERROR))
               ? TRUE
               : FALSE;
}

static void E2EProfiles_Test(const E2EProfiles_ProfileType* profile)
{
    uint8 first[E2E_PROFILES_LENGTH_MAX];
    uint8 data[E2E_PROFILES_LENGTH_MAX];

    ModuleTest_Log(profile->name);
    profile->configure(profile->mode, FALSE);

    /* Known messages, a repeated one, none. */
    profile->reset();
    E2EProfiles_Send(profile, first);
    E2EProfiles_CheckKnown(profile, first, profile->message[0]);
    E2EProfiles_Send(profile, data);
    E2EProfiles_CheckKnown(profile, data, profile->message[1]);
    E2EProfiles_Expect(profile, profile->check(first), profile->first, "  the first message");
    E2EProfiles_Expect(profile, profile->check(data), E2E_PROFILES_OK, "  the second message");
    E2EProfiles_Expect(profile, profile->check(data), E2E_PROFILES_REPEATED, "  a repeated message");
    E2EProfiles_Expect(profile, profile->check(NULL_PTR), E2E_PROFILES_NONEWDATA, "  no message");

    /* The second message, with each of its bits changed. */
    uint32 accepted = 0u;
    for (uint16 bit = 0u; bit < (profile->length * 8u); bit++)
    {
        profile->reset();
        (void)profile->check(first);
        data[bit / 8u] ^= (uint8)(1u << (bit % 8u));
        accepted += (E2EProfiles_Refused(profile->check(data)) == TRUE) ? 0u : 1u;
        data[bit / 8u] ^= (uint8)(1u << (bit % 8u));
    }
    E2EProfiles_Expect(profile, (uint8)accepted, 0u, "  messages accepted with a bit changed");

    /* From a sender with another Data ID. */
    profile->configure(profile->mode, TRUE);
    MODULE_TEST_CHECK(E2EProfiles_Refused(profile->check(data)) == TRUE);
    profile->configure(profile->mode, FALSE);

    /* Lost messages. */
    profile->reset();
    E2EProfiles_Send(profile, data);
    (void)profile->check(data);
    E2EProfiles_Send(profile, data);
    E2EProfiles_Expect(profile, profile->check(data), E2E_PROFILES_OK, "  before a lost message");
    E2EProfiles_Send(profile, data);
    E2EProfiles_Send(profile, data);
    E2EProfiles_Expect(profile, profile->check(data), E2E_PROFILES_OKSOMELOST, "  after a lost message");
    for (uint8 i = 0u; i < 5u; i++)
    {
        E2EProfiles_Send(profile, data);
    }
    E2EProfiles_Expect(profile, profile->check(data), E2E_PROFILES_WRONGSEQUENCE, "  after four lost messages");

    /* Many, none lost. */
    uint32 ok = 0u;
    profile->reset();
    for (uint16 i = 0u; i < 300u; i++)
    {
        E2EProfiles_Send(profile, data);
        ok += (profile->check(data) == E2E_PROFILES_OK) ? 1u : 0u;
    }
    /* All but the first, when its status is another. */
    MODULE_TEST_CHECK(ok == ((profile->first == E2E_PROFILES_OK) ? 300u : 299u));
}

/* The server learns who asks; what the message says must be what the receiver expects. */
#define E2E_PROFILES_TEST_METHOD(P)                                                                             \
    do                                                                                                          \
    {                                                                                                           \
        uint8                  data[32] = {0u};                                                                 \
        E2EProfiles_MethodType request  = {E2E_PROFILES_SOURCE, STD_MESSAGETYPE_REQUEST, STD_MESSAGERESULT_OK}; \
        E2EProfiles_MethodType other    = request;                                                              \
        ModuleTest_Log(#P " for methods");                                                                      \
        E2EProfiles_##P##Configure(0u, FALSE);                                                                  \
        E2EProfiles_##P##Reset();                                                                               \
        MODULE_TEST_CHECK(E2EProfiles_##P##Send(data, &request) == TRUE);                                       \
        other.source = 0u;                                                                                      \
        MODULE_TEST_CHECK(E2EProfiles_##P##Server(data, &other) == E2E_PROFILES_OK);                            \
        MODULE_TEST_CHECK(other.source == E2E_PROFILES_SOURCE);                                                 \
                                                                                                                \
        E2EProfiles_##P##Reset();                                                                               \
        other.type = STD_MESSAGETYPE_RESPONSE;                                                                  \
        MODULE_TEST_CHECK(E2EProfiles_##P##Server(data, &other) == E2E_PROFILES_ERROR);                         \
        MODULE_TEST_CHECK(E2EProfiles_##P##Client(data, &other) == E2E_PROFILES_ERROR);                         \
        other        = request;                                                                                 \
        other.result = STD_MESSAGERESULT_ERROR;                                                                 \
        MODULE_TEST_CHECK(E2EProfiles_##P##Server(data, &other) == E2E_PROFILES_ERROR);                         \
        MODULE_TEST_CHECK(E2EProfiles_##P##Client(data, &other) == E2E_PROFILES_ERROR);                         \
        other = request;                                                                                        \
        other.source++;                                                                                         \
        MODULE_TEST_CHECK(E2EProfiles_##P##Client(data, &other) == E2E_PROFILES_ERROR);                         \
        MODULE_TEST_CHECK(E2EProfiles_##P##Client(data, &request) == E2E_PROFILES_OK);                          \
        request.source = E2E_SOURCEID_MAX + 1u;                                                                 \
        MODULE_TEST_CHECK(E2EProfiles_##P##Send(data, &request) == FALSE);                                      \
    } while (0)

/* Not as AUTOSAR has it (WRONGSEQUENCE, as P01 says), and not to rely on. */
static void E2EProfiles_P02Deviation(void)
{
    uint8 data[8] = {0u};

    ModuleTest_Log("P02, SyncCounterInit 0: a deviation of Upstream");
    E2EProfiles_P02Configure(0u, FALSE);
    E2EProfiles_P02Config.SyncCounterInit = 0u;
    E2EProfiles_P02Reset();
    MODULE_TEST_CHECK(E2EProfiles_P02Protect(data) == TRUE);
    MODULE_TEST_CHECK(E2EProfiles_P02Check(data) == (uint8)E2E_P02STATUS_INITIAL);
    for (uint8 i = 0u; i < 5u; i++)
    {
        MODULE_TEST_CHECK(E2EProfiles_P02Protect(data) == TRUE);
    }
    MODULE_TEST_CHECK(E2EProfiles_P02Check(data) == (uint8)E2E_P02STATUS_INITIAL);
}

/* Valid after two good messages of the last three, invalid after two bad ones, and
 * valid again after three good ones. */
static void E2EProfiles_StateMachine(void)
{
    static const E2E_SMConfigType config = {
        .WindowSizeInit       = 3u,
        .MinOkStateInit       = 2u,
        .MaxErrorStateInit    = 1u,
        .WindowSizeValid      = 3u,
        .MinOkStateValid      = 1u,
        .MaxErrorStateValid   = 1u,
        .WindowSizeInvalid    = 3u,
        .MinOkStateInvalid    = 3u,
        .MaxErrorStateInvalid = 0u,
        .ClearToInvalid       = FALSE,
    };
    static const struct
    {
        E2E_PCheckStatusType status;
        E2E_SMStateType      state;
    } steps[] = {
        {E2E_P_NONEWDATA, E2E_SM_NODATA},
        {E2E_P_ERROR, E2E_SM_NODATA},
        {E2E_P_OK, E2E_SM_INIT},
        {E2E_P_OK, E2E_SM_INIT},
        {E2E_P_OK, E2E_SM_VALID},
        {E2E_P_ERROR, E2E_SM_VALID},
        {E2E_P_OK, E2E_SM_VALID},
        {E2E_P_ERROR, E2E_SM_INVALID},
        {E2E_P_OK, E2E_SM_INVALID},
        {E2E_P_OK, E2E_SM_INVALID},
        {E2E_P_OK, E2E_SM_VALID},
    };
    E2E_SMCheckStateType state = {.SMState = E2E_SM_DEINIT};

    ModuleTest_Log("E2E_SMCheck");
    MODULE_TEST_CHECK(E2E_SMCheck(E2E_P_OK, &config, &state) == E2E_E_WRONGSTATE);
    MODULE_TEST_CHECK(E2E_SMCheckInit(&state, &config) == E2E_E_OK);
    for (uint8 i = 0u; i < (sizeof(steps) / sizeof(steps[0])); i++)
    {
        MODULE_TEST_CHECK(E2E_SMCheck(steps[i].status, &config, &state) == E2E_E_OK);
        if (state.SMState != steps[i].state)
        {
            ModuleTest_LogValue("e2e-profiles: E2E_SMCheck, step ", i);
            ModuleTest_LogValue("  state ", state.SMState);
            ModuleTest_Fail("wrong state");
        }
    }
}

int main(void)
{
    for (uint8 i = 0u; i < (sizeof(E2EProfiles_Profiles) / sizeof(E2EProfiles_Profiles[0])); i++)
    {
        E2EProfiles_Test(&E2EProfiles_Profiles[i]);
    }
    E2E_PROFILES_TEST_METHOD(P04m);
    E2E_PROFILES_TEST_METHOD(P07m);
    E2E_PROFILES_TEST_METHOD(P08m);
    E2E_PROFILES_TEST_METHOD(P44m);
    E2EProfiles_P02Deviation();
    E2EProfiles_StateMachine();
    ModuleTest_Finish();
}
