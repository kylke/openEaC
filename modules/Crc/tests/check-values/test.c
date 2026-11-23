/* SPDX-License-Identifier: Apache-2.0 */
/*
 * crc-check-values Module Test: the CRC library on its own, without an OS.
 *
 * Every CRC routine of the Config, against the check values of AUTOSAR's SWS
 * CRC Library (chapter 7: the "123456789" check value and the example data of
 * each routine's table), then:
 *   1. data split over several calls gives the CRC of the whole, each call
 *      passing the previous result as start value (Crc_IsFirstCall FALSE);
 *   2. Crc_GetVersionInfo reports the Crc module.
 */
#include "Crc.h"
#include "ModuleTest.h"

#define CRC_CHECK_VALUES_DATA_COUNT 8U

typedef struct
{
    const uint8* data;
    uint32       length;
} CrcCheckValues_DataType;

static const uint8 CrcCheckValues_Digits[] = {0x31U, 0x32U, 0x33U, 0x34U, 0x35U, 0x36U, 0x37U, 0x38U, 0x39U};
static const uint8 CrcCheckValues_Zeros[]  = {0x00U, 0x00U, 0x00U, 0x00U};
static const uint8 CrcCheckValues_F20183[] = {0xF2U, 0x01U, 0x83U};
static const uint8 CrcCheckValues_0FAA[]   = {0x0FU, 0xAAU, 0x00U, 0x55U};
static const uint8 CrcCheckValues_00FF[]   = {0x00U, 0xFFU, 0x55U, 0x11U};
static const uint8 CrcCheckValues_3322[]   = {0x33U, 0x22U, 0x55U, 0xAAU, 0xBBU, 0xCCU, 0xDDU, 0xEEU, 0xFFU};
static const uint8 CrcCheckValues_926B55[] = {0x92U, 0x6BU, 0x55U};
static const uint8 CrcCheckValues_Ones[]   = {0xFFU, 0xFFU, 0xFFU, 0xFFU};

/* The data of every check, in the order of the expected values below. */
static const CrcCheckValues_DataType CrcCheckValues_Data[CRC_CHECK_VALUES_DATA_COUNT] = {
    {CrcCheckValues_Digits, sizeof(CrcCheckValues_Digits)},
    {CrcCheckValues_Zeros, sizeof(CrcCheckValues_Zeros)},
    {CrcCheckValues_F20183, sizeof(CrcCheckValues_F20183)},
    {CrcCheckValues_0FAA, sizeof(CrcCheckValues_0FAA)},
    {CrcCheckValues_00FF, sizeof(CrcCheckValues_00FF)},
    {CrcCheckValues_3322, sizeof(CrcCheckValues_3322)},
    {CrcCheckValues_926B55, sizeof(CrcCheckValues_926B55)},
    {CrcCheckValues_Ones, sizeof(CrcCheckValues_Ones)},
};

static const uint8 CrcCheckValues_Crc8[CRC_CHECK_VALUES_DATA_COUNT] =
    {0x4BU, 0x59U, 0x37U, 0x79U, 0xB8U, 0xCBU, 0x8CU, 0x74U};
static const uint8 CrcCheckValues_Crc8H2F[CRC_CHECK_VALUES_DATA_COUNT] =
    {0xDFU, 0x12U, 0xC2U, 0xC6U, 0x77U, 0x11U, 0x33U, 0x6CU};
static const uint16 CrcCheckValues_Crc16[CRC_CHECK_VALUES_DATA_COUNT] =
    {0x29B1U, 0x84C0U, 0xD374U, 0x2023U, 0xB8F9U, 0xF53FU, 0x0745U, 0x1D0FU};
static const uint16 CrcCheckValues_Crc16Arc[CRC_CHECK_VALUES_DATA_COUNT] =
    {0xBB3DU, 0x0000U, 0xC2E1U, 0x0BE3U, 0x6CCFU, 0xAE98U, 0xE24EU, 0x9401U};
static const uint32 CrcCheckValues_Crc32[CRC_CHECK_VALUES_DATA_COUNT] =
    {0xCBF43926UL, 0x2144DF1CUL, 0x24AB9D77UL, 0xB6C9B287UL, 0x32A06212UL, 0xB0AE863DUL, 0x9CDEA29BUL, 0xFFFFFFFFUL};
static const uint32 CrcCheckValues_Crc32P4[CRC_CHECK_VALUES_DATA_COUNT] =
    {0x1697D06AUL, 0x6FB32240UL, 0x4F721A25UL, 0x20662DF8UL, 0x9BD7996EUL, 0xA65A343DUL, 0xEE688A78UL, 0xFFFFFFFFUL};
static const uint64 CrcCheckValues_Crc64[CRC_CHECK_VALUES_DATA_COUNT] = {
    0x995DC9BBDF1939FAULL,
    0xF4A586351E1B9F4BULL,
    0x319C27668164F1C6ULL,
    0x54C5D0F7667C1575ULL,
    0xA63822BE7E0704E6ULL,
    0x701ECEB219A8E5D5ULL,
    0x5FAA96A9B59F3E4EULL,
    0xFFFFFFFF00000000ULL,
};

/* Logs the routine and data index of a failed check. */
static void CrcCheckValues_Expect(boolean ok, const char* routine, uint32 index)
{
    if (ok == FALSE)
    {
        ModuleTest_Log(routine);
        ModuleTest_LogValue("  data index ", index);
    }
    MODULE_TEST_CHECK(ok == TRUE);
}

static void CrcCheckValues_Single(void)
{
    uint32 i;

    for (i = 0U; i < CRC_CHECK_VALUES_DATA_COUNT; i++)
    {
        const uint8* data   = CrcCheckValues_Data[i].data;
        uint32       length = CrcCheckValues_Data[i].length;

        CrcCheckValues_Expect(
            (Crc_CalculateCRC8(data, length, 0U, TRUE) == CrcCheckValues_Crc8[i]) ? TRUE : FALSE,
            "CRC8",
            i);
        CrcCheckValues_Expect(
            (Crc_CalculateCRC8H2F(data, length, 0U, TRUE) == CrcCheckValues_Crc8H2F[i]) ? TRUE : FALSE,
            "CRC8H2F",
            i);
        CrcCheckValues_Expect(
            (Crc_CalculateCRC16(data, length, 0U, TRUE) == CrcCheckValues_Crc16[i]) ? TRUE : FALSE,
            "CRC16",
            i);
        CrcCheckValues_Expect(
            (Crc_CalculateCRC16ARC(data, length, 0U, TRUE) == CrcCheckValues_Crc16Arc[i]) ? TRUE : FALSE,
            "CRC16ARC",
            i);
        CrcCheckValues_Expect(
            (Crc_CalculateCRC32(data, length, 0U, TRUE) == CrcCheckValues_Crc32[i]) ? TRUE : FALSE,
            "CRC32",
            i);
        CrcCheckValues_Expect(
            (Crc_CalculateCRC32P4(data, length, 0U, TRUE) == CrcCheckValues_Crc32P4[i]) ? TRUE : FALSE,
            "CRC32P4",
            i);
        CrcCheckValues_Expect(
            (Crc_CalculateCRC64(data, length, 0U, TRUE) == CrcCheckValues_Crc64[i]) ? TRUE : FALSE,
            "CRC64",
            i);
    }
}

/* "123456789" as "1234", "5", "6789": each call starts from the previous result. */
static void CrcCheckValues_Sequence(void)
{
    const uint8* d = CrcCheckValues_Digits;
    uint8        crc8;
    uint8        crc8h2f;
    uint16       crc16;
    uint16       crc16arc;
    uint32       crc32;
    uint32       crc32p4;
    uint64       crc64;

    crc8 = Crc_CalculateCRC8(d, 4U, 0U, TRUE);
    crc8 = Crc_CalculateCRC8(&d[4], 1U, crc8, FALSE);
    crc8 = Crc_CalculateCRC8(&d[5], 4U, crc8, FALSE);
    MODULE_TEST_CHECK(crc8 == CrcCheckValues_Crc8[0]);

    crc8h2f = Crc_CalculateCRC8H2F(d, 4U, 0U, TRUE);
    crc8h2f = Crc_CalculateCRC8H2F(&d[4], 1U, crc8h2f, FALSE);
    crc8h2f = Crc_CalculateCRC8H2F(&d[5], 4U, crc8h2f, FALSE);
    MODULE_TEST_CHECK(crc8h2f == CrcCheckValues_Crc8H2F[0]);

    crc16 = Crc_CalculateCRC16(d, 4U, 0U, TRUE);
    crc16 = Crc_CalculateCRC16(&d[4], 1U, crc16, FALSE);
    crc16 = Crc_CalculateCRC16(&d[5], 4U, crc16, FALSE);
    MODULE_TEST_CHECK(crc16 == CrcCheckValues_Crc16[0]);

    crc16arc = Crc_CalculateCRC16ARC(d, 4U, 0U, TRUE);
    crc16arc = Crc_CalculateCRC16ARC(&d[4], 1U, crc16arc, FALSE);
    crc16arc = Crc_CalculateCRC16ARC(&d[5], 4U, crc16arc, FALSE);
    MODULE_TEST_CHECK(crc16arc == CrcCheckValues_Crc16Arc[0]);

    crc32 = Crc_CalculateCRC32(d, 4U, 0U, TRUE);
    crc32 = Crc_CalculateCRC32(&d[4], 1U, crc32, FALSE);
    crc32 = Crc_CalculateCRC32(&d[5], 4U, crc32, FALSE);
    MODULE_TEST_CHECK(crc32 == CrcCheckValues_Crc32[0]);

    crc32p4 = Crc_CalculateCRC32P4(d, 4U, 0U, TRUE);
    crc32p4 = Crc_CalculateCRC32P4(&d[4], 1U, crc32p4, FALSE);
    crc32p4 = Crc_CalculateCRC32P4(&d[5], 4U, crc32p4, FALSE);
    MODULE_TEST_CHECK(crc32p4 == CrcCheckValues_Crc32P4[0]);

    crc64 = Crc_CalculateCRC64(d, 4U, 0U, TRUE);
    crc64 = Crc_CalculateCRC64(&d[4], 1U, crc64, FALSE);
    crc64 = Crc_CalculateCRC64(&d[5], 4U, crc64, FALSE);
    MODULE_TEST_CHECK(crc64 == CrcCheckValues_Crc64[0]);
}

int main(void)
{
    Std_VersionInfoType version = {0};

    ModuleTest_Log("crc-check-values: AUTOSAR check values of every routine");
    CrcCheckValues_Single();

    ModuleTest_Log("crc-check-values: data split over several calls");
    CrcCheckValues_Sequence();

    ModuleTest_Log("crc-check-values: version info");
    Crc_GetVersionInfo(&version);
    MODULE_TEST_CHECK(version.vendorID == CRC_VENDOR_ID);
    MODULE_TEST_CHECK(version.moduleID == CRC_MODULE_ID);
    MODULE_TEST_CHECK(version.sw_major_version == CRC_SW_MAJOR_VERSION);

    ModuleTest_Finish();
}
