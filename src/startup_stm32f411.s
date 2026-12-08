/* ============================================================================
 * File:    src/startup_stm32f411.s
 * Target:  STM32F411CEUx (ARM Cortex-M4F, RM0383 Table 38 Vector Table)
 * Purpose: Complete 102-word vector table, Reset_Handler (.data copy, .bss
 *          zero-init, branch to main), and Default_Handler trap.
 * Active Vector Offsets:
 *   - 0x000: _estack (0x20020000)
 *   - 0x004: Reset_Handler
 *   - 0x0B0: TIM2_IRQHandler      (IRQ #28 - reserved, TIM2 free-running)
 *   - 0x0B4: TIM3_IRQHandler      (IRQ #29 - ACTIVE, 1 ms tick & debounce)
 *   - 0x0B8: TIM4_IRQHandler      (IRQ #30 - ACTIVE, passive buzzer toggle)
 *   - 0x0E0: EXTI15_10_IRQHandler (IRQ #40 - ACTIVE, SW1..SW4 falling edge)
 * ============================================================================ */

.syntax unified
.cpu cortex-m4
.fpu softvfp
.thumb

.extern _estack
.extern _sidata
.extern _sdata
.extern _edata
.extern _sbss
.extern _ebss
.extern main

.section .isr_vector, "a", %progbits
.align 2
.global g_pfnVectors
.type   g_pfnVectors, %object

g_pfnVectors:
    /* Core Cortex-M4 Exceptions (Offsets 0x000 .. 0x03C) */
    .word _estack                       /* 0x000: Initial MSP               */
    .word Reset_Handler                 /* 0x004: Reset                     */
    .word NMI_Handler                   /* 0x008: NMI                       */
    .word HardFault_Handler             /* 0x00C: HardFault                 */
    .word MemManage_Handler             /* 0x010: MemManage                 */
    .word BusFault_Handler              /* 0x014: BusFault                  */
    .word UsageFault_Handler            /* 0x018: UsageFault                */
    .word 0                             /* 0x01C: Reserved                  */
    .word 0                             /* 0x020: Reserved                  */
    .word 0                             /* 0x024: Reserved                  */
    .word 0                             /* 0x028: Reserved                  */
    .word SVC_Handler                   /* 0x02C: SVCall                    */
    .word DebugMon_Handler              /* 0x030: Debug Monitor             */
    .word 0                             /* 0x034: Reserved                  */
    .word PendSV_Handler                /* 0x038: PendSV                    */
    .word SysTick_Handler               /* 0x03C: SysTick                   */

    /* STM32F411 External Interrupts (IRQ #0 .. #85, Offsets 0x040 .. 0x194) */
    .word WWDG_IRQHandler               /* 0x040: IRQ  0 - WWDG             */
    .word PVD_IRQHandler                /* 0x044: IRQ  1 - EXTI16/PVD       */
    .word TAMP_STAMP_IRQHandler         /* 0x048: IRQ  2 - EXTI21/TAMP      */
    .word RTC_WKUP_IRQHandler           /* 0x04C: IRQ  3 - EXTI22/RTC_WKUP  */
    .word FLASH_IRQHandler              /* 0x050: IRQ  4 - FLASH            */
    .word RCC_IRQHandler                /* 0x054: IRQ  5 - RCC              */
    .word EXTI0_IRQHandler              /* 0x058: IRQ  6 - EXTI0            */
    .word EXTI1_IRQHandler              /* 0x05C: IRQ  7 - EXTI1            */
    .word EXTI2_IRQHandler              /* 0x060: IRQ  8 - EXTI2            */
    .word EXTI3_IRQHandler              /* 0x064: IRQ  9 - EXTI3            */
    .word EXTI4_IRQHandler              /* 0x068: IRQ 10 - EXTI4            */
    .word DMA1_Stream0_IRQHandler       /* 0x06C: IRQ 11 - DMA1_Stream0     */
    .word DMA1_Stream1_IRQHandler       /* 0x070: IRQ 12 - DMA1_Stream1     */
    .word DMA1_Stream2_IRQHandler       /* 0x074: IRQ 13 - DMA1_Stream2     */
    .word DMA1_Stream3_IRQHandler       /* 0x078: IRQ 14 - DMA1_Stream3     */
    .word DMA1_Stream4_IRQHandler       /* 0x07C: IRQ 15 - DMA1_Stream4     */
    .word DMA1_Stream5_IRQHandler       /* 0x080: IRQ 16 - DMA1_Stream5     */
    .word DMA1_Stream6_IRQHandler       /* 0x084: IRQ 17 - DMA1_Stream6     */
    .word ADC_IRQHandler                /* 0x088: IRQ 18 - ADC              */
    .word 0                             /* 0x08C: IRQ 19 - Reserved         */
    .word 0                             /* 0x090: IRQ 20 - Reserved         */
    .word 0                             /* 0x094: IRQ 21 - Reserved         */
    .word 0                             /* 0x098: IRQ 22 - Reserved         */
    .word EXTI9_5_IRQHandler            /* 0x09C: IRQ 23 - EXTI9_5          */
    .word TIM1_BRK_TIM9_IRQHandler      /* 0x0A0: IRQ 24 - TIM1_BRK_TIM9    */
    .word TIM1_UP_TIM10_IRQHandler      /* 0x0A4: IRQ 25 - TIM1_UP_TIM10    */
    .word TIM1_TRG_COM_TIM11_IRQHandler /* 0x0A8: IRQ 26 - TIM1_TRG_TIM11   */
    .word TIM1_CC_IRQHandler            /* 0x0AC: IRQ 27 - TIM1_CC          */
    .word TIM2_IRQHandler               /* 0x0B0: IRQ 28 - TIM2 (1us Free)  */
    .word TIM3_IRQHandler               /* 0x0B4: IRQ 29 - TIM3 (ACTIVE)    */
    .word TIM4_IRQHandler               /* 0x0B8: IRQ 30 - TIM4 (ACTIVE)    */
    .word I2C1_EV_IRQHandler            /* 0x0BC: IRQ 31 - I2C1_EV          */
    .word I2C1_ER_IRQHandler            /* 0x0C0: IRQ 32 - I2C1_ER          */
    .word I2C2_EV_IRQHandler            /* 0x0C4: IRQ 33 - I2C2_EV          */
    .word I2C2_ER_IRQHandler            /* 0x0C8: IRQ 34 - I2C2_ER          */
    .word SPI1_IRQHandler               /* 0x0CC: IRQ 35 - SPI1             */
    .word SPI2_IRQHandler               /* 0x0D0: IRQ 36 - SPI2             */
    .word USART1_IRQHandler             /* 0x0D4: IRQ 37 - USART1           */
    .word USART2_IRQHandler             /* 0x0D8: IRQ 38 - USART2           */
    .word 0                             /* 0x0DC: IRQ 39 - Reserved         */
    .word EXTI15_10_IRQHandler          /* 0x0E0: IRQ 40 - EXTI15_10 (ACT.) */
    .word RTC_Alarm_IRQHandler          /* 0x0E4: IRQ 41 - EXTI17/RTC_Alarm */
    .word OTG_FS_WKUP_IRQHandler        /* 0x0E8: IRQ 42 - EXTI18/OTG_WKUP  */
    .word 0                             /* 0x0EC: IRQ 43 - Reserved         */
    .word 0                             /* 0x0F0: IRQ 44 - Reserved         */
    .word 0                             /* 0x0F4: IRQ 45 - Reserved         */
    .word 0                             /* 0x0F8: IRQ 46 - Reserved         */
    .word DMA1_Stream7_IRQHandler       /* 0x0FC: IRQ 47 - DMA1_Stream7     */
    .word 0                             /* 0x100: IRQ 48 - Reserved         */
    .word SDIO_IRQHandler               /* 0x104: IRQ 49 - SDIO             */
    .word TIM5_IRQHandler               /* 0x108: IRQ 50 - TIM5             */
    .word SPI3_IRQHandler               /* 0x10C: IRQ 51 - SPI3             */
    .word 0                             /* 0x110: IRQ 52 - Reserved         */
    .word 0                             /* 0x114: IRQ 53 - Reserved         */
    .word 0                             /* 0x118: IRQ 54 - Reserved         */
    .word 0                             /* 0x11C: IRQ 55 - Reserved         */
    .word DMA2_Stream0_IRQHandler       /* 0x120: IRQ 56 - DMA2_Stream0     */
    .word DMA2_Stream1_IRQHandler       /* 0x124: IRQ 57 - DMA2_Stream1     */
    .word DMA2_Stream2_IRQHandler       /* 0x128: IRQ 58 - DMA2_Stream2     */
    .word DMA2_Stream3_IRQHandler       /* 0x12C: IRQ 59 - DMA2_Stream3     */
    .word DMA2_Stream4_IRQHandler       /* 0x130: IRQ 60 - DMA2_Stream4     */
    .word 0                             /* 0x134: IRQ 61 - Reserved         */
    .word 0                             /* 0x138: IRQ 62 - Reserved         */
    .word 0                             /* 0x13C: IRQ 63 - Reserved         */
    .word 0                             /* 0x140: IRQ 64 - Reserved         */
    .word 0                             /* 0x144: IRQ 65 - Reserved         */
    .word 0                             /* 0x148: IRQ 66 - Reserved         */
    .word OTG_FS_IRQHandler             /* 0x14C: IRQ 67 - OTG_FS           */
    .word DMA2_Stream5_IRQHandler       /* 0x150: IRQ 68 - DMA2_Stream5     */
    .word DMA2_Stream6_IRQHandler       /* 0x154: IRQ 69 - DMA2_Stream6     */
    .word DMA2_Stream7_IRQHandler       /* 0x158: IRQ 70 - DMA2_Stream7     */
    .word USART6_IRQHandler             /* 0x15C: IRQ 71 - USART6           */
    .word I2C3_EV_IRQHandler            /* 0x160: IRQ 72 - I2C3_EV          */
    .word I2C3_ER_IRQHandler            /* 0x164: IRQ 73 - I2C3_ER          */
    .word 0                             /* 0x168: IRQ 74 - Reserved         */
    .word 0                             /* 0x16C: IRQ 75 - Reserved         */
    .word 0                             /* 0x170: IRQ 76 - Reserved         */
    .word 0                             /* 0x174: IRQ 77 - Reserved         */
    .word 0                             /* 0x178: IRQ 78 - Reserved         */
    .word 0                             /* 0x17C: IRQ 79 - Reserved         */
    .word 0                             /* 0x180: IRQ 80 - Reserved         */
    .word FPU_IRQHandler                /* 0x184: IRQ 81 - FPU              */
    .word 0                             /* 0x188: IRQ 82 - Reserved         */
    .word 0                             /* 0x18C: IRQ 83 - Reserved         */
    .word SPI4_IRQHandler               /* 0x190: IRQ 84 - SPI4             */
    .word SPI5_IRQHandler               /* 0x194: IRQ 85 - SPI5             */

.size g_pfnVectors, .-g_pfnVectors

/* ============================================================================
 * Reset_Handler: Copy .data (Flash->SRAM), Zero .bss, Branch to main
 * ============================================================================ */
.section .text.Reset_Handler, "ax", %progbits
.align 2
.global Reset_Handler
.type   Reset_Handler, %function
.thumb_func
Reset_Handler:
    cpsid   i

    /* 1. Copy .data section from Flash (_sidata) to SRAM (_sdata .. _edata) */
    ldr     r0, =_sdata
    ldr     r1, =_edata
    ldr     r2, =_sidata
copy_data_loop:
    cmp     r0, r1
    bhs     copy_data_done
    ldr     r3, [r2], #4
    str     r3, [r0], #4
    b       copy_data_loop
copy_data_done:

    /* 2. Zero-fill .bss section in SRAM (_sbss .. _ebss) */
    ldr     r0, =_sbss
    ldr     r1, =_ebss
    movs    r2, #0
zero_bss_loop:
    cmp     r0, r1
    bhs     zero_bss_done
    str     r2, [r0], #4
    b       zero_bss_loop
zero_bss_done:

    dsb
    isb
    bl      main

reset_trap:
    b       reset_trap
.size Reset_Handler, .-Reset_Handler

/* ============================================================================
 * Default_Handler: Trap for unused exceptions/IRQs
 * ============================================================================ */
.section .text.Default_Handler, "ax", %progbits
.align 2
.global Default_Handler
.type   Default_Handler, %function
.thumb_func
Default_Handler:
    b       Default_Handler
.size Default_Handler, .-Default_Handler

/* Weak aliases overridden by src/timers_buzzer.s (TIM3/TIM4) & src/exti_nvic.s (EXTI15_10) */
.macro DEF_IRQ_HANDLER handler_name
    .weak      \handler_name
    .thumb_set \handler_name, Default_Handler
.endm

DEF_IRQ_HANDLER NMI_Handler
DEF_IRQ_HANDLER HardFault_Handler
DEF_IRQ_HANDLER MemManage_Handler
DEF_IRQ_HANDLER BusFault_Handler
DEF_IRQ_HANDLER UsageFault_Handler
DEF_IRQ_HANDLER SVC_Handler
DEF_IRQ_HANDLER DebugMon_Handler
DEF_IRQ_HANDLER PendSV_Handler
DEF_IRQ_HANDLER SysTick_Handler
DEF_IRQ_HANDLER WWDG_IRQHandler
DEF_IRQ_HANDLER PVD_IRQHandler
DEF_IRQ_HANDLER TAMP_STAMP_IRQHandler
DEF_IRQ_HANDLER RTC_WKUP_IRQHandler
DEF_IRQ_HANDLER FLASH_IRQHandler
DEF_IRQ_HANDLER RCC_IRQHandler
DEF_IRQ_HANDLER EXTI0_IRQHandler
DEF_IRQ_HANDLER EXTI1_IRQHandler
DEF_IRQ_HANDLER EXTI2_IRQHandler
DEF_IRQ_HANDLER EXTI3_IRQHandler
DEF_IRQ_HANDLER EXTI4_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream0_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream1_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream2_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream3_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream4_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream5_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream6_IRQHandler
DEF_IRQ_HANDLER ADC_IRQHandler
DEF_IRQ_HANDLER EXTI9_5_IRQHandler
DEF_IRQ_HANDLER TIM1_BRK_TIM9_IRQHandler
DEF_IRQ_HANDLER TIM1_UP_TIM10_IRQHandler
DEF_IRQ_HANDLER TIM1_TRG_COM_TIM11_IRQHandler
DEF_IRQ_HANDLER TIM1_CC_IRQHandler
DEF_IRQ_HANDLER TIM2_IRQHandler
DEF_IRQ_HANDLER TIM3_IRQHandler
DEF_IRQ_HANDLER TIM4_IRQHandler
DEF_IRQ_HANDLER I2C1_EV_IRQHandler
DEF_IRQ_HANDLER I2C1_ER_IRQHandler
DEF_IRQ_HANDLER I2C2_EV_IRQHandler
DEF_IRQ_HANDLER I2C2_ER_IRQHandler
DEF_IRQ_HANDLER SPI1_IRQHandler
DEF_IRQ_HANDLER SPI2_IRQHandler
DEF_IRQ_HANDLER USART1_IRQHandler
DEF_IRQ_HANDLER USART2_IRQHandler
DEF_IRQ_HANDLER EXTI15_10_IRQHandler
DEF_IRQ_HANDLER RTC_Alarm_IRQHandler
DEF_IRQ_HANDLER OTG_FS_WKUP_IRQHandler
DEF_IRQ_HANDLER DMA1_Stream7_IRQHandler
DEF_IRQ_HANDLER SDIO_IRQHandler
DEF_IRQ_HANDLER TIM5_IRQHandler
DEF_IRQ_HANDLER SPI3_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream0_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream1_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream2_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream3_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream4_IRQHandler
DEF_IRQ_HANDLER OTG_FS_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream5_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream6_IRQHandler
DEF_IRQ_HANDLER DMA2_Stream7_IRQHandler
DEF_IRQ_HANDLER USART6_IRQHandler
DEF_IRQ_HANDLER I2C3_EV_IRQHandler
DEF_IRQ_HANDLER I2C3_ER_IRQHandler
DEF_IRQ_HANDLER FPU_IRQHandler
DEF_IRQ_HANDLER SPI4_IRQHandler
DEF_IRQ_HANDLER SPI5_IRQHandler
