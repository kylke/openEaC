/* SPDX-License-Identifier: Apache-2.0 */
/*
 * AUTOSAR Platform Types (SWS_Platform) for 32-bit little-endian Arm Cortex-M.
 * Normally delivered with the MCAL; owned by the Target here.
 */
#ifndef PLATFORM_TYPES_H
#define PLATFORM_TYPES_H

#define CPU_TYPE_8  8U
#define CPU_TYPE_16 16U
#define CPU_TYPE_32 32U
#define CPU_TYPE_64 64U

#define MSB_FIRST 0U
#define LSB_FIRST 1U

#define HIGH_BYTE_FIRST 0U
#define LOW_BYTE_FIRST  1U

#define CPU_TYPE       CPU_TYPE_32
#define CPU_BIT_ORDER  LSB_FIRST
#define CPU_BYTE_ORDER LOW_BYTE_FIRST

#ifndef TRUE
#define TRUE 1U
#endif
#ifndef FALSE
#define FALSE 0U
#endif

typedef unsigned char boolean;

typedef signed char        sint8;
typedef unsigned char      uint8;
typedef signed short       sint16;
typedef unsigned short     uint16;
typedef signed long        sint32;
typedef unsigned long      uint32;
typedef signed long long   sint64;
typedef unsigned long long uint64;

typedef signed long   sint8_least;
typedef unsigned long uint8_least;
typedef signed long   sint16_least;
typedef unsigned long uint16_least;
typedef signed long   sint32_least;
typedef unsigned long uint32_least;

typedef float  float32;
typedef double float64;

typedef void*       VoidPtr;
typedef const void* ConstVoidPtr;

#endif /* PLATFORM_TYPES_H */
