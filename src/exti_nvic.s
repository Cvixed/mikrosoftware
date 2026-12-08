/* ============================================================================
 * File:    src/exti_nvic.s
 * Target:  STM32F411CEUx (SYSCFG, EXTI12..15, NVIC IRQ #29, #30, #40)
 * Ref:     ST RM0383 Sections 7.2 & 10.3; PM0214 Section 4.3 (NVIC)
 * Exports: EXTI_NVIC_Init, EXTI15_10_IRQHandler
 * ============================================================================ */

.syntax unified
.cpu cortex-m4
.fpu softvfp
.thumb

.include "stm32f411_regs.inc"

/* Shared volatile state defined in src/main.s (.bss) */
.extern btn_cand_ts_us
.extern debounce_timer
.extern debounce_state

.section .text.exti_nvic, "ax", %progbits
.align 2

/* ============================================================================
 * void EXTI_NVIC_Init(void)
 *   - Maps PB12..PB15 to EXTI12..15 (SYSCFG_EXTICR4 = 0x1111)
 *   - Configures Falling-Edge trigger only, W1C clears stale PR, unmasks IMR
 *   - Sets NVIC priorities: TIM3=Prio 1 (0x10), EXTI15_10=Prio 2 (0x20),
 *     TIM4=Prio 3 (0x30)
 *   - Enables IRQ #29 (TIM3), IRQ #30 (TIM4 if passive), IRQ #40 (EXTI15_10)
 *   - Issues DSB/ISB and unmasks global IRQs (CPSIE i)
 * ============================================================================ */
.global EXTI_NVIC_Init
.type   EXTI_NVIC_Init, %function
.thumb_func
EXTI_NVIC_Init:
    /* 1. SYSCFG_EXTICR3 (+0x10) & EXTICR4 (+0x14): PB10 & PB12..15 (RM0383 §7.2.5-6) */
    ldr     r0, =SYSCFG_BASE
    ldr     r1, [r0, #SYSCFG_EXTICR3]
    bic     r1, r1, #0x00000F00         /* Clear EXTI10 [11:8] */
    orr     r1, r1, #SYSCFG_EXTICR3_PB10 /* 0x00000100 -> PB10 */
    str     r1, [r0, #SYSCFG_EXTICR3]

    ldr     r1, [r0, #SYSCFG_EXTICR4]
    ldr     r2, =0x0000FFFF
    bic     r1, r1, r2
    ldr     r2, =SYSCFG_EXTICR4_PB12_15 /* 0x00001111 -> PB12..PB15 */
    orr     r1, r1, r2
    str     r1, [r0, #SYSCFG_EXTICR4]

    /* 2. EXTI10 & EXTI12..15 Falling-Edge Configuration (RM0383 §10.3) */
    ldr     r0, =EXTI_BASE

    /* Disable rising-edge trigger on lines 10, 12..15 */
    ldr     r1, [r0, #EXTI_RTSR]
    bic     r1, r1, #EXTI_LINES_10_12_15
    str     r1, [r0, #EXTI_RTSR]

    /* Enable falling-edge trigger on lines 10, 12..15 (active-low buttons) */
    ldr     r1, [r0, #EXTI_FTSR]
    orr     r1, r1, #EXTI_LINES_10_12_15
    str     r1, [r0, #EXTI_FTSR]

    /* Write-1-to-Clear (W1C) stale pending bits (RM0383 §10.3.6) */
    movs    r1, #EXTI_LINES_10_12_15
    str     r1, [r0, #EXTI_PR]

    /* Unmask EXTI lines 10, 12..15 in EXTI_IMR (RM0383 §10.3.1) */
    ldr     r1, [r0, #EXTI_IMR]
    orr     r1, r1, #EXTI_LINES_10_12_15
    str     r1, [r0, #EXTI_IMR]

    /* 3. NVIC Interrupt Priorities (PM0214 §4.3.7) */
    ldr     r0, =NVIC_IPR_BASE
    movs    r1, #PRIO_TIM3              /* Priority 1 (0x10) - TIM3 1 ms */
    strb    r1, [r0, #IRQ_TIM3]
    movs    r1, #PRIO_EXTI15_10         /* Priority 2 (0x20) - EXTI15_10 */
    strb    r1, [r0, #IRQ_EXTI15_10]
.if BUZZER_PASSIVE
    movs    r1, #PRIO_TIM4              /* Priority 3 (0x30) - TIM4 Buzzer */
    strb    r1, [r0, #IRQ_TIM4]
.endif

    /* Clear any stale NVIC pending bits before enabling */
    ldr     r0, =NVIC_ICPR0
.if BUZZER_PASSIVE
    movs    r1, #(NVIC_ISER0_TIM3 | NVIC_ISER0_TIM4)
.else
    movs    r1, #NVIC_ISER0_TIM3
.endif
    str     r1, [r0]
    ldr     r0, =NVIC_ICPR1
    movs    r1, #NVIC_ISER1_EXTI15_10
    str     r1, [r0]

    /* 4. NVIC Set-Enable Registers (PM0214 §4.3.2) */
    ldr     r0, =NVIC_ISER0
.if BUZZER_PASSIVE
    movs    r1, #(NVIC_ISER0_TIM3 | NVIC_ISER0_TIM4)
.else
    movs    r1, #NVIC_ISER0_TIM3
.endif
    str     r1, [r0]

    ldr     r0, =NVIC_ISER1
    movs    r1, #NVIC_ISER1_EXTI15_10
    str     r1, [r0]

    dsb
    isb
    cpsie   i                           /* Enable global interrupts */
    bx      lr
.size EXTI_NVIC_Init, .-EXTI_NVIC_Init

/* ============================================================================
 * void EXTI15_10_IRQHandler(void)  [IRQ #40, Vector 0xE0, Priority 2]
 *   Leaf ISR (< 1.5 us @ 16 MHz, strictly < 100 us spec!).
 *   - Reads EXTI_PR & 0xF000 and clears via strict W1C store (NEVER RMW ORR!)
 *   - Captures TIM2->CNT immediately for accurate <1% reaction time
 *   - Arms 20 ms software debounce window (timer written BEFORE state = 1!)
 *   - ZERO I2C calls, ZERO blocking delays.
 * ============================================================================ */
.global EXTI15_10_IRQHandler
.type   EXTI15_10_IRQHandler, %function
.thumb_func
EXTI15_10_IRQHandler:
    /* Capture TIM2->CNT timestamp FIRST for minimum reaction-time jitter */
    ldr     r3, =TIM2_BASE
    ldr     r3, [r3, #TIM_CNT]

    ldr     r0, =EXTI_BASE
    ldr     r1, [r0, #EXTI_PR]
    ands    r1, r1, #EXTI_LINES_10_12_15
    beq     exti_isr_exit

    /* Direct Write-1-to-Clear (W1C) on EXTI_PR — never ORR! (RM0383 §10.3.6) */
    str     r1, [r0, #EXTI_PR]

    /* Arm 20 ms debounce ONLY if debounce FSM is IDLE (0) */
    ldr     r2, =debounce_state
    ldrb    r1, [r2]
    cmp     r1, #0
    bne     exti_isr_exit

    /* Save candidate falling-edge timestamp & arm timer BEFORE state = 1 */
    ldr     r0, =btn_cand_ts_us
    str     r3, [r0]
    ldr     r0, =debounce_timer
    movs    r1, #DEBOUNCE_MS            /* 20 ms t_stable */
    strb    r1, [r0]
    movs    r1, #1                      /* State 1: press validation */
    strb    r1, [r2]

exti_isr_exit:
    dsb                                 /* Prevent buffered-write re-entry */
    bx      lr
.size EXTI15_10_IRQHandler, .-EXTI15_10_IRQHandler
