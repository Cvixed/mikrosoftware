/* ============================================================================
 * File:    src/timers_buzzer.s
 * Target:  STM32F411CEUx (TIMCLK = 16 MHz HSI)
 * Ref:     ST RM0383 Sections 12 & 13 (TIM2, TIM3, TIM4)
 * Purpose:
 *   - TIM2 (32-bit): PSC=15, ARR=0xFFFFFFFF -> pure 1 us free-running counter
 *   - TIM3 (16-bit): PSC=15, ARR=999 -> 1.000 ms IRQ #29 (Priority 1)
 *                    Drives ms_tick, state_timer_ms, timeout_ms, buzzer_timer_ms,
 *                    led_flash_ms, and 20 ms non-blocking software debounce
 *   - TIM4 (16-bit): PSC=15 -> Passive buzzer PA5 half-period toggle IRQ #30
 *                    (Priority 3, enabled only when BUZZER_PASSIVE == 1)
 * Exports: TIM2_Init, TIM3_Init, TIM4_Init, Buzzer_PlayTone, Buzzer_Stop,
 *          Delay_Us, Delay_Ms_Blocking, TIM3_IRQHandler, TIM4_IRQHandler
 * ============================================================================ */

.syntax unified
.cpu cortex-m4
.fpu softvfp
.thumb

.include "stm32f411_regs.inc"

/* Shared volatile state symbols defined in src/main.s (.bss) */
.extern ms_tick
.extern state_timer_ms
.extern timeout_ms
.extern buzzer_timer_ms
.extern led_flash_ms
.extern btn_cand_ts_us
.extern btn_timestamp_us
.extern debounce_timer
.extern debounce_state
.extern btn_event_flag
.extern btn_id

/* ============================================================================
 * TIM4 Half-Period ARR Lookup Table @ 1 MHz (ARR = round(500000 / f) - 1)
 *   [0] Biru    523 Hz -> 955    [3] Merah   988 Hz -> 505
 *   [1] Hijau   659 Hz -> 758    [4] Correct 1047Hz -> 477
 *   [2] Kuning  784 Hz -> 637    [5] Error   220 Hz -> 2272
 * ============================================================================ */
.section .rodata.buzzer_tones, "a", %progbits
.align 2
buzzer_arr_table:
    .hword TONE_BLUE_ARR                /* [0] 523 Hz */
    .hword TONE_GREEN_ARR               /* [1] 659 Hz */
    .hword TONE_YELLOW_ARR              /* [2] 784 Hz */
    .hword TONE_RED_ARR                 /* [3] 988 Hz */
    .hword TONE_CORRECT_ARR             /* [4] 1047 Hz */
    .hword TONE_ERROR_ARR               /* [5] 220 Hz */

.section .text.timers_buzzer, "ax", %progbits
.align 2

/* ============================================================================
 * void TIM2_Init(void) — 32-bit 1 us Free-Running Counter (RM0383 §12.4)
 *   PSC = 15 (16 MHz / 16 = 1 MHz), ARR = 0xFFFFFFFF, No Interrupt
 * ============================================================================ */
.global TIM2_Init
.type   TIM2_Init, %function
.thumb_func
TIM2_Init:
    ldr     r0, =TIM2_BASE
    movs    r1, #0
    str     r1, [r0, #TIM_CR1]          /* Stop TIM2 during configuration */
    str     r1, [r0, #TIM_DIER]         /* Ensure interrupts disabled */
    movs    r1, #TIM_PSC_1MHZ           /* PSC = 15 -> 1 MHz (1 us/tick) */
    str     r1, [r0, #TIM_PSC]
    mvn     r1, #0                      /* ARR = 0xFFFFFFFF (32-bit full range) */
    str     r1, [r0, #TIM_ARR]
    movs    r1, #0
    str     r1, [r0, #TIM_CNT]
    movs    r1, #TIM_EGR_UG
    str     r1, [r0, #TIM_EGR]          /* Latch PSC & ARR immediately */
    movs    r1, #0
    str     r1, [r0, #TIM_SR]           /* Clear UIF set by UG */
    movs    r1, #TIM_CR1_CEN
    str     r1, [r0, #TIM_CR1]          /* Start free-running 1 us counter */
    dsb
    bx      lr
.size TIM2_Init, .-TIM2_Init

/* ============================================================================
 * void TIM3_Init(void) — 16-bit 1.000 ms Periodic Update IRQ (RM0383 §13.4)
 *   PSC = 15 (1 MHz), ARR = 999 (1000 ticks = 1 ms), UIF cleared before UIE
 * ============================================================================ */
.global TIM3_Init
.type   TIM3_Init, %function
.thumb_func
TIM3_Init:
    ldr     r0, =TIM3_BASE
    movs    r1, #0
    str     r1, [r0, #TIM_CR1]          /* Stop TIM3 during config */
    movs    r1, #TIM_PSC_1MHZ           /* PSC = 15 -> 1 MHz */
    str     r1, [r0, #TIM_PSC]
    ldr     r1, =TIM3_ARR_1MS           /* ARR = 999 -> 1.000 ms period */
    str     r1, [r0, #TIM_ARR]
    movs    r1, #0
    str     r1, [r0, #TIM_CNT]
    movs    r1, #TIM_EGR_UG
    str     r1, [r0, #TIM_EGR]          /* Load shadow registers */
    movs    r1, #0
    str     r1, [r0, #TIM_SR]           /* Clear UIF BEFORE enabling UIE */
    movs    r1, #TIM_DIER_UIE
    str     r1, [r0, #TIM_DIER]         /* Enable Update Interrupt (IRQ #29) */
    movs    r1, #(TIM_CR1_URS | TIM_CR1_CEN)
    str     r1, [r0, #TIM_CR1]          /* Start TIM3 (overflow-only IRQ) */
    dsb
    bx      lr
.size TIM3_Init, .-TIM3_Init

/* ============================================================================
 * void TIM4_Init(void) — 16-bit Passive Buzzer Half-Period Toggle (RM0383 §13.4)
 *   PSC = 15 (1 MHz), UIE = 1, kept STOPPED (CEN = 0) until Buzzer_PlayTone
 * ============================================================================ */
.global TIM4_Init
.type   TIM4_Init, %function
.thumb_func
TIM4_Init:
.if BUZZER_PASSIVE
    ldr     r0, =TIM4_BASE
    movs    r1, #0
    str     r1, [r0, #TIM_CR1]          /* Disabled when silent */
    movs    r1, #TIM_PSC_1MHZ           /* PSC = 15 -> 1 MHz (1 us/tick) */
    str     r1, [r0, #TIM_PSC]
    ldr     r1, =TONE_CORRECT_ARR
    str     r1, [r0, #TIM_ARR]
    movs    r1, #0
    str     r1, [r0, #TIM_CNT]
    movs    r1, #TIM_EGR_UG
    str     r1, [r0, #TIM_EGR]
    movs    r1, #0
    str     r1, [r0, #TIM_SR]           /* Clear UIF */
    movs    r1, #TIM_DIER_UIE
    str     r1, [r0, #TIM_DIER]         /* Enable IRQ #30 (fires only when CEN=1) */
    dsb
.endif
    bx      lr
.size TIM4_Init, .-TIM4_Init

/* ============================================================================
 * void Buzzer_PlayTone(uint32_t tone_id, uint32_t duration_ms)
 *   r0: tone_id 0..5 (0..3=Colors, 4=Correct 1047Hz, 5=Error 220Hz)
 *   r1: duration in ms (0 = continuous until Buzzer_Stop)
 * ============================================================================ */
.global Buzzer_PlayTone
.type   Buzzer_PlayTone, %function
.thumb_func
Buzzer_PlayTone:
    /* Clear buzzer_timer_ms FIRST so Prio-1 TIM3 cannot mute new tone mid-setup */
    ldr     r2, =buzzer_timer_ms
    movs    r3, #0
    str     r3, [r2]

.if BUZZER_PASSIVE
    /* Clamp tone_id to 0..5 and load TIM4 half-period ARR */
    cmp     r0, #5
    bls     buz_id_ok
    movs    r0, #5
buz_id_ok:
    ldr     r2, =buzzer_arr_table
    ldrh    r3, [r2, r0, lsl #1]        /* r3 = half-period ARR */

    ldr     r0, =TIM4_BASE
    movs    r2, #TIM_CR1_URS            /* Keep CEN=0, URS=1 so EGR.UG won't trigger IRQ */
    str     r2, [r0, #TIM_CR1]
    str     r3, [r0, #TIM_ARR]
    movs    r2, #0
    str     r2, [r0, #TIM_CNT]
    movs    r2, #TIM_EGR_UG
    str     r2, [r0, #TIM_EGR]
    movs    r2, #0
    str     r2, [r0, #TIM_SR]
    movs    r2, #(TIM_CR1_URS | TIM_CR1_CEN)
    str     r2, [r0, #TIM_CR1]          /* Start square-wave toggle IRQ */
.else
    /* Active DC buzzer mode: drive PA5 HIGH atomically via GPIOA_BSRR */
    ldr     r2, =GPIOA_BASE
    movs    r3, #BUZZER_PIN_SET
    str     r3, [r2, #GPIO_BSRR]
.endif

    /* Arm auto-shutoff countdown serviced by TIM3_IRQHandler */
    ldr     r2, =buzzer_timer_ms
    str     r1, [r2]
    bx      lr
.size Buzzer_PlayTone, .-Buzzer_PlayTone

/* ============================================================================
 * void Buzzer_Stop(void) — Stops TIM4 (if passive) & drives PA5 LOW atomically
 * ============================================================================ */
.global Buzzer_Stop
.type   Buzzer_Stop, %function
.thumb_func
Buzzer_Stop:
    ldr     r0, =buzzer_timer_ms
    movs    r1, #0
    str     r1, [r0]
.if BUZZER_PASSIVE
    ldr     r0, =TIM4_BASE
    str     r1, [r0, #TIM_CR1]          /* Disable TIM4 counter */
    str     r1, [r0, #TIM_SR]           /* Clear any pending UIF */
.endif
    ldr     r0, =GPIOA_BASE
    ldr     r1, =BUZZER_PIN_RST
    str     r1, [r0, #GPIO_BSRR]        /* Force PA5 LOW atomically */
    bx      lr
.size Buzzer_Stop, .-Buzzer_Stop

/* ============================================================================
 * void Delay_Us(uint32_t us) — Wrap-safe TIM2->CNT (1 MHz) microsecond delay
 *   Used ONLY for HD44780 E-strobe (>1 us) & command settle (>40 us).
 * ============================================================================ */
.global Delay_Us
.type   Delay_Us, %function
.thumb_func
Delay_Us:
    ldr     r1, =TIM2_BASE
    ldr     r2, [r1, #TIM_CNT]
delay_us_loop:
    ldr     r3, [r1, #TIM_CNT]
    subs    r3, r3, r2                  /* Unsigned wrap-safe elapsed us */
    cmp     r3, r0
    blo     delay_us_loop
    bx      lr
.size Delay_Us, .-Delay_Us

/* ============================================================================
 * void Delay_Ms_Blocking(uint32_t ms) — One-time LCD_Init startup delay ONLY
 * ============================================================================ */
.global Delay_Ms_Blocking
.type   Delay_Ms_Blocking, %function
.thumb_func
Delay_Ms_Blocking:
    push    {r4, lr}
    movs    r4, r0
    cmp     r4, #0
    beq     delay_ms_done
delay_ms_loop:
    ldr     r0, =1000
    bl      Delay_Us
    subs    r4, r4, #1
    bne     delay_ms_loop
delay_ms_done:
    pop     {r4, pc}
.size Delay_Ms_Blocking, .-Delay_Ms_Blocking

/* ============================================================================
 * void TIM3_IRQHandler(void)  [IRQ #29, Vector 0xB4, Priority 1]
 *   Leaf ISR (uses hardware-stacked r0-r3, r12 only). Zero I2C, zero delays.
 *   1. Clears TIM3_SR.UIF immediately (RM0383 §13.4.5)
 *   2. Increments ms_tick; decrements state_timer_ms, timeout_ms,
 *      led_flash_ms (auto-off), buzzer_timer_ms (auto-stop)
 *   3. Runs 20 ms press + release software debounce FSM (t_stable = 20 ms)
 * ============================================================================ */
.global TIM3_IRQHandler
.type   TIM3_IRQHandler, %function
.thumb_func
TIM3_IRQHandler:
    /* 1. Verify & clear TIM3_SR.UIF immediately */
    ldr     r0, =TIM3_BASE
    ldr     r1, [r0, #TIM_SR]
    tst     r1, #TIM_SR_UIF
    beq     tim3_exit
    movs    r1, #0
    str     r1, [r0, #TIM_SR]

    /* 2. Monotonic 1 ms system tick */
    ldr     r0, =ms_tick
    ldr     r1, [r0]
    adds    r1, r1, #1
    str     r1, [r0]

    /* 3. Decrement state_timer_ms if > 0 */
    ldr     r0, =state_timer_ms
    ldr     r1, [r0]
    cmp     r1, #0
    beq     tim3_chk_timeout
    subs    r1, r1, #1
    str     r1, [r0]

    /* 4. Decrement timeout_ms if > 0 */
tim3_chk_timeout:
    ldr     r0, =timeout_ms
    ldr     r1, [r0]
    cmp     r1, #0
    beq     tim3_chk_led_flash
    subs    r1, r1, #1
    str     r1, [r0]

    /* 5. Decrement led_flash_ms if > 0; auto-clear PA1..PA4 on expiry */
tim3_chk_led_flash:
    ldr     r0, =led_flash_ms
    ldr     r1, [r0]
    cmp     r1, #0
    beq     tim3_chk_buzzer
    subs    r1, r1, #1
    str     r1, [r0]
    bne     tim3_chk_buzzer
    ldr     r0, =GPIOA_BASE
    ldr     r1, =LED_ALL_RESET_BSRR
    str     r1, [r0, #GPIO_BSRR]

    /* 6. Decrement buzzer_timer_ms if > 0; auto-stop TIM4 & PA5 on expiry */
tim3_chk_buzzer:
    ldr     r0, =buzzer_timer_ms
    ldr     r1, [r0]
    cmp     r1, #0
    beq     tim3_debounce_step
    subs    r1, r1, #1
    str     r1, [r0]
    bne     tim3_debounce_step
.if BUZZER_PASSIVE
    ldr     r0, =TIM4_BASE
    movs    r1, #0
    str     r1, [r0, #TIM_CR1]          /* Stop TIM4 tone generator */
    str     r1, [r0, #TIM_SR]
.endif
    ldr     r0, =GPIOA_BASE
    ldr     r1, =BUZZER_PIN_RST
    str     r1, [r0, #GPIO_BSRR]        /* Force PA5 LOW atomically */

    /* 7. Non-blocking 20 ms Software Debounce FSM (t_stable = 20 ms) */
tim3_debounce_step:
    ldr     r0, =debounce_state
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     tim3_exit                   /* State 0 (IDLE) -> fast exit */

    cmp     r1, #1
    bne     tim3_wait_release

    /* State 1: Press stability validation (20 ms) */
    ldr     r2, =debounce_timer
    ldrb    r3, [r2]
    subs    r3, r3, #1
    strb    r3, [r2]
    bne     tim3_exit

    /* 20 ms elapsed: read GPIOB->IDR (PB10 & PB12..15, active-low -> invert) */
    ldr     r3, =GPIOB_BASE
    ldr     r3, [r3, #GPIO_IDR]
    mvns    r3, r3
    ands    r3, r3, #BTN_ALL_MASK
    beq     tim3_glitch                 /* Released < 20 ms -> bounce glitch */

    /* Prioritize PB10 (Start/Reset = ID 4); else decode PB12..15 via RBIT+CLZ */
    tst     r3, #BTN_START_RST_MASK
    beq     tim3_decode_color
    movs    r12, #BTN_ID_START_RESET    /* 4 = PB10 Start / Reset */
    b       tim3_latch_btn

tim3_decode_color:
    ubfx    r3, r3, #12, #4
    rbit    r12, r3
    clz     r12, r12                    /* 0=Biru, 1=Hijau, 2=Kuning, 3=Merah */

tim3_latch_btn:
    ldr     r3, =btn_id
    strb    r12, [r3]

    /* Promote exact falling-edge TIM2->CNT timestamp to btn_timestamp_us */
    ldr     r3, =btn_cand_ts_us
    ldr     r12, [r3]
    ldr     r3, =btn_timestamp_us
    str     r12, [r3]

    /* Raise event flag for foreground FSM */
    ldr     r3, =btn_event_flag
    movs    r12, #1
    strb    r12, [r3]

    /* Transition to State 2 (Wait 20 ms stable release before next press) */
    movs    r3, #DEBOUNCE_MS
    strb    r3, [r2]
    movs    r3, #2
    strb    r3, [r0]
    b       tim3_exit

tim3_glitch:
    movs    r3, #0
    strb    r3, [r0]
    b       tim3_exit

    /* State 2: Require all 4 buttons HIGH for 20 consecutive ms */
tim3_wait_release:
    ldr     r2, =debounce_timer
    ldr     r3, =GPIOB_BASE
    ldr     r3, [r3, #GPIO_IDR]
    and     r3, r3, #BTN_ALL_MASK
    cmp     r3, #BTN_ALL_MASK
    beq     tim3_rel_tick
    movs    r3, #DEBOUNCE_MS            /* Still pressed -> reload 20 ms */
    strb    r3, [r2]
    b       tim3_exit

tim3_rel_tick:
    ldrb    r3, [r2]
    subs    r3, r3, #1
    strb    r3, [r2]
    bne     tim3_exit
    movs    r3, #0                      /* Stably released -> IDLE */
    strb    r3, [r0]

tim3_exit:
    dsb                                 /* Ensure UIF clear completes */
    bx      lr
.size TIM3_IRQHandler, .-TIM3_IRQHandler

/* ============================================================================
 * void TIM4_IRQHandler(void)  [IRQ #30, Vector 0xB8, Priority 3]
 *   Leaf ISR (< 1 us): clears TIM4_SR.UIF and toggles PA5 atomically via BSRR
 *   (NEVER uses non-atomic ODR RMW, so LEDs PA1..PA4 can never glitch!).
 * ============================================================================ */
.global TIM4_IRQHandler
.type   TIM4_IRQHandler, %function
.thumb_func
TIM4_IRQHandler:
.if BUZZER_PASSIVE
    ldr     r0, =TIM4_BASE
    ldr     r1, [r0, #TIM_SR]
    tst     r1, #TIM_SR_UIF
    beq     tim4_exit
    movs    r1, #0
    str     r1, [r0, #TIM_SR]           /* Clear UIF immediately (RM0383 §13.4.5) */

    /* Critical section prevents Prio-1 TIM3 preemption leaving PA5 stuck HIGH */
    cpsid   i
    ldr     r1, [r0, #TIM_CR1]
    tst     r1, #TIM_CR1_CEN
    beq     tim4_skip_toggle            /* TIM3 stopped buzzer just before toggle */

    /* Atomic PA5 toggle via GPIOA_BSRR */
    ldr     r0, =GPIOA_BASE
    ldr     r1, [r0, #GPIO_ODR]
    tst     r1, #BUZZER_BIT_MASK
    ite     ne
    movne   r2, #BUZZER_PIN_RST         /* Currently HIGH -> reset PA5 LOW */
    moveq   r2, #BUZZER_PIN_SET         /* Currently LOW  -> set PA5 HIGH */
    str     r2, [r0, #GPIO_BSRR]
tim4_skip_toggle:
    cpsie   i
tim4_exit:
    dsb
.endif
    bx      lr
.size TIM4_IRQHandler, .-TIM4_IRQHandler
