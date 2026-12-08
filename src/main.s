/* ============================================================================
 * File:    src/main.s
 * Target:  STM32F411CEUx (ARM Cortex-M4F, 16 MHz HSI, 100% Bare-Metal ASM)
 * Project: COLOR PATTERN MEMORIZATION DENGAN STM32F411
 * Purpose:
 *   - 8-State Non-Blocking FSM aligned with Bab I (FR-01..FR-06) & Bab III:
 *       0: STATE_IDLE           (Wait Start key, display HI-SCR)
 *       1: STATE_WAIT_RANDOM    (1000..3000 ms random pre-pattern delay)
 *       2: STATE_GEN_PATTERN    (LFSR append to 32-byte SRAM pattern_buf)
 *       3: STATE_SHOW_PATTERN   (500 ms ON + tone / 250 ms OFF non-blocking)
 *       4: STATE_WAIT_INPUT     (5000 ms timeout + TIM2 1 us reaction time)
 *       5: STATE_CHECK_INPUT    (Validate vs pattern_buf, show T:XXXms)
 *       6: STATE_LEVEL_UP       (800 ms hold, level++, -> WAIT_RANDOM)
 *       7: STATE_GAME_OVER      (220 Hz error, Red LED, wait acknowledge)
 *   - 32-bit Galois LFSR PRNG seeded by TIM2->CNT (1 us free-running)
 *   - Critical-section (CPSID i / CPSIE i) handshakes with TIM3/EXTI ISRs
 * ============================================================================ */

.syntax unified
.cpu cortex-m4
.fpu softvfp
.thumb

.include "stm32f411_regs.inc"

/* External bare-metal driver symbols */
.extern RCC_Init
.extern GPIO_Init
.extern LED_SetColor
.extern LED_SetMask
.extern LED_AllOff
.extern I2C1_Init
.extern LCD_Init
.extern LCD_Clear
.extern LCD_SetCursor
.extern LCD_PrintStr
.extern LCD_PrintUint
.extern LCD_PrintUint2
.extern TIM2_Init
.extern TIM3_Init
.extern TIM4_Init
.extern Buzzer_PlayTone
.extern Buzzer_Stop
.extern EXTI_NVIC_Init

/* ============================================================================
 * Shared Volatile & Application SRAM State (.bss — zeroed by Reset_Handler)
 * ============================================================================ */
.section .bss.game_state, "aw", %nobits
.align 2

/* --- ISR-Shared Volatile Counters & Event Flags --- */
.global ms_tick
ms_tick:            .word 0             /* Monotonic 1 ms uptime tick */
.global state_timer_ms
state_timer_ms:     .word 0             /* Non-blocking state countdown (ms) */
.global timeout_ms
timeout_ms:         .word 0             /* 5000 ms per-input timeout (ms) */
.global buzzer_timer_ms
buzzer_timer_ms:    .word 0             /* Buzzer auto-stop countdown (ms) */
.global led_flash_ms
led_flash_ms:       .word 0             /* Brief LED press flash auto-off */
.global btn_cand_ts_us
btn_cand_ts_us:     .word 0             /* Candidate TIM2->CNT at EXTI edge */
.global btn_timestamp_us
btn_timestamp_us:   .word 0             /* Validated falling-edge TIM2->CNT */

.global debounce_timer
debounce_timer:     .byte 0             /* 20 ms t_stable countdown */
.global debounce_state
debounce_state:     .byte 0             /* 0=IDLE, 1=PRESS_WAIT, 2=REL_WAIT */
.global btn_event_flag
btn_event_flag:     .byte 0             /* 1 = debounced press ready */
.global btn_id
btn_id:             .byte 0             /* 0=Biru, 1=Hijau, 2=Kuning, 3=Merah */

/* --- Foreground 8-State FSM & PRNG Variables --- */
.align 2
.global react_start_us
react_start_us:     .word 0             /* TIM2->CNT snapshot at turn start */
.global reaction_us
reaction_us:        .word 0             /* Measured reaction time (us) */
.global lfsr_state
lfsr_state:         .word 0             /* 32-bit Galois LFSR PRNG state */

.global fsm_state
fsm_state:          .byte 0             /* Active FSM state (0..7) */
.global fsm_entry_flag
fsm_entry_flag:     .byte 0             /* 1 = execute state entry once */
.global fsm_sub_phase
fsm_sub_phase:      .byte 0             /* Sub-step in SHOW / GAME_OVER */
.global level
level:              .byte 0             /* Current level (1..32) */
.global score
score:              .byte 0             /* Current session score (0..32) */
.global high_score
high_score:         .byte 0             /* Volatile RAM high score (Bab 1.4) */
.global pattern_len
pattern_len:        .byte 0             /* Valid elements in pattern_buf */
.global play_idx
play_idx:           .byte 0             /* Playback index (0..pattern_len-1) */
.global input_idx
input_idx:          .byte 0             /* Player verification index */
.global last_btn_id
last_btn_id:        .byte 0             /* Consumed button ID (0..3) */

/* 32-byte SRAM Color Pattern Buffer (each byte holds 0..3) */
.align 2
.global pattern_buf
pattern_buf:        .space MAX_PATTERN_LEN

/* ============================================================================
 * Read-Only 16x2 LCD Strings (.rodata — every row strictly <= 16 chars)
 * ============================================================================ */
.section .rodata.lcd_strings, "a", %progbits
.align 2
str_idle_r0:        .asciz "COLOR MEMORY    "   /* 16 */
str_idle_r1_pre:    .asciz "PB10:STRT HI:"      /* 13 + 2 digits + 1 spc = 16 */
str_ready_r0:       .asciz "GET READY...    "   /* 16 */
str_watch_r1:       .asciz "WATCH PATTERN!  "   /* 16 */
str_timeout_r0:     .asciz "TIME OUT!       "   /* 16 */
str_gameover_r0:    .asciz "GAME OVER!      "   /* 16 */
str_levelup_r0:     .asciz "CORRECT! LVL UP "   /* 16 */
str_lvl_pre:        .asciz "LVL:"               /* 4 */
str_scr_mid:        .asciz "   SCR:"            /* 7 -> 4+2+7+2+1 = 16 */
str_scr_pre:        .asciz "SCR:"               /* 4 */
str_hi_mid:         .asciz "    HI:"            /* 7 -> 4+2+7+2+1 = 16 */
str_space1:         .asciz " "                  /* 1 */
str_in_pre:         .asciz "IN:"                /* 3 */
str_slash:          .asciz "/"                  /* 1 */
str_yourturn_9:     .asciz " YOUR TURN"         /* 10 -> 3+1+1+1+10 = 16 */
str_yourturn_10:    .asciz " YOUR TRN"          /* 9  -> 3+1+1+2+9  = 16 */
str_t_pre:          .asciz " T:"                /* 3 */
str_ms_unit:        .asciz "ms"                 /* 2 */

/* ============================================================================
 * Main Application Entry & 8-State Non-Blocking FSM (.text)
 * ============================================================================ */
.section .text.main, "ax", %progbits
.align 2

.global main
.type   main, %function
.thumb_func
main:
    /* 1. Bare-metal RM0383 hardware initialization sequence */
    bl      RCC_Init                    /* HSI 16 MHz + peripheral clocks */
    bl      GPIO_Init                   /* PA1-5, PB6-7 AF4 OD, PB12-15 PU */
    bl      TIM2_Init                   /* 32-bit 1 us free-running counter */
    bl      TIM3_Init                   /* 16-bit 1 ms periodic IRQ #29 */
    bl      TIM4_Init                   /* 16-bit passive buzzer IRQ #30 */
    bl      I2C1_Init                   /* I2C1 100 kHz Standard Mode */
    bl      LCD_Init                    /* HD44780 4-bit via PCF8574AP */
    bl      EXTI_NVIC_Init              /* EXTI12..15 + NVIC + CPSIE i */

    /* 2. Enter initial state = STATE_IDLE */
    movs    r0, #STATE_IDLE
    bl      fsm_transition

    /* 3. Infinite Non-Blocking Foreground Super-Loop */
main_fsm_loop:
    ldr     r0, =fsm_state
    ldrb    r0, [r0]

    cmp     r0, #STATE_IDLE
    beq     do_state_idle
    cmp     r0, #STATE_WAIT_RANDOM
    beq     do_state_wait_random
    cmp     r0, #STATE_GEN_PATTERN
    beq     do_state_gen_pattern
    cmp     r0, #STATE_SHOW_PATTERN
    beq     do_state_show_pattern
    cmp     r0, #STATE_WAIT_INPUT
    beq     do_state_wait_input
    cmp     r0, #STATE_CHECK_INPUT
    beq     do_state_check_input
    cmp     r0, #STATE_LEVEL_UP
    beq     do_state_level_up
    cmp     r0, #STATE_GAME_OVER
    beq     do_state_game_over

    /* Defensive fallback */
    movs    r0, #STATE_IDLE
    bl      fsm_transition
    b       main_fsm_loop

/* ----------------------------------------------------------------------------
 * STATE 0: STATE_IDLE
 *   - Displays "COLOR MEMORY" / "ANY KEY HI-SC:XX"
 *   - On valid EXTI button press: seed LFSR from TIM2->CNT, reset game vars,
 *     load random 1000..3000 ms delay into state_timer_ms, -> STATE_WAIT_RANDOM
 * ---------------------------------------------------------------------------- */
do_state_idle:
    ldr     r0, =fsm_entry_flag
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     idle_poll
    movs    r1, #0
    strb    r1, [r0]

    bl      LED_AllOff
    bl      Buzzer_Stop
    bl      btn_flush_events

    /* Row 0: "COLOR MEMORY    " */
    movs    r0, #0
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_idle_r0
    bl      LCD_PrintStr

    /* Row 1: "PB10:STRT HI:XX " */
    movs    r0, #1
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_idle_r1_pre
    bl      LCD_PrintStr
    ldr     r0, =high_score
    ldrb    r0, [r0]
    bl      LCD_PrintUint2
    ldr     r0, =str_space1
    bl      LCD_PrintStr
    b       main_fsm_loop

idle_poll:
    bl      btn_consume_event
    cmp     r0, #BTN_ID_START_RESET     /* Start game strictly via PB10 */
    bne     main_fsm_loop

    /* Start game: seed LFSR from TIM2->CNT, reset level=1, score=0, len=0 */
    bl      lfsr_seed_from_tim2

    ldr     r0, =level
    movs    r1, #1
    strb    r1, [r0]
    ldr     r0, =score
    movs    r1, #0
    strb    r1, [r0]
    ldr     r0, =pattern_len
    strb    r1, [r0]

    /* FR-01: Generate random pre-pattern delay 1000..3000 ms */
    bl      lfsr_random_delay_ms
    bl      set_state_timer_ms

    /* LCD: "GET READY..." / "LVL:01   SCR:00 " */
    movs    r0, #0
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_ready_r0
    bl      LCD_PrintStr
    movs    r0, #1
    bl      lcd_print_lvl_scr_row

    movs    r0, #STATE_WAIT_RANDOM
    bl      fsm_transition
    b       main_fsm_loop

/* ----------------------------------------------------------------------------
 * STATE 1: STATE_WAIT_RANDOM (FR-01: 1000..3000 ms random delay)
 *   - Non-blocking wait until state_timer_ms == 0 (decremented by TIM3)
 *   - Discards accidental button presses during countdown
 * ---------------------------------------------------------------------------- */
do_state_wait_random:
    /* Allow PB10 immediate Reset during countdown; ignore color keys */
    bl      btn_consume_event
    cmp     r0, #BTN_ID_START_RESET
    beq     do_pb10_soft_reset
    ldr     r0, =state_timer_ms
    ldr     r0, [r0]
    cmp     r0, #0
    bne     main_fsm_loop

    movs    r0, #STATE_GEN_PATTERN
    bl      fsm_transition
    b       main_fsm_loop

/* ----------------------------------------------------------------------------
 * STATE 2: STATE_GEN_PATTERN
 *   - Steps LFSR to append 1 new color (0..3) into pattern_buf[pattern_len++]
 *   - Resets play_idx = 0, updates LCD ("LVL:XX   SCR:YY " / "WATCH PATTERN!  ")
 * ---------------------------------------------------------------------------- */
do_state_gen_pattern:
    bl      lfsr_next_color             /* r0 = 0..3 */
    ldr     r1, =pattern_len
    ldrb    r2, [r1]
    cmp     r2, #MAX_PATTERN_LEN
    bhs     gen_len_capped
    ldr     r3, =pattern_buf
    strb    r0, [r3, r2]
    adds    r2, r2, #1
    strb    r2, [r1]
gen_len_capped:
    ldr     r0, =play_idx
    movs    r1, #0
    strb    r1, [r0]

    /* Row 0: "LVL:XX   SCR:YY ", Row 1: "WATCH PATTERN!  " */
    movs    r0, #0
    bl      lcd_print_lvl_scr_row
    movs    r0, #1
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_watch_r1
    bl      LCD_PrintStr

    movs    r0, #STATE_SHOW_PATTERN
    bl      fsm_transition
    b       main_fsm_loop
    .ltorg

/* ----------------------------------------------------------------------------
 * STATE 3: STATE_SHOW_PATTERN (Bab 3.1: 500 ms ON, 250 ms OFF non-blocking)
 *   sub_phase 0: Start LED + color tone for 500 ms
 *   sub_phase 1: Wait 500 ms -> LED OFF + Buzzer stop -> wait 250 ms
 *   sub_phase 2: Wait 250 ms -> play_idx++ -> next color or STATE_WAIT_INPUT
 * ---------------------------------------------------------------------------- */
do_state_show_pattern:
    /* Allow PB10 immediate Reset during pattern playback */
    bl      btn_consume_event
    cmp     r0, #BTN_ID_START_RESET
    beq     do_pb10_soft_reset

    ldr     r4, =fsm_sub_phase
    ldrb    r0, [r4]
    cmp     r0, #0
    beq     show_emit_color
    cmp     r0, #1
    beq     show_wait_on

    /* sub_phase == 2: Wait 250 ms OFF gap */
    ldr     r0, =state_timer_ms
    ldr     r0, [r0]
    cmp     r0, #0
    bne     main_fsm_loop

    ldr     r0, =play_idx
    ldrb    r1, [r0]
    adds    r1, r1, #1
    strb    r1, [r0]

    ldr     r2, =pattern_len
    ldrb    r2, [r2]
    cmp     r1, r2
    blo     show_emit_color

    /* All items played -> prepare STATE_WAIT_INPUT */
    ldr     r0, =input_idx
    movs    r1, #0
    strb    r1, [r0]
    bl      btn_flush_events

    /* LCD Row 0: "LVL:XX   SCR:YY ", Row 1: "IN:0/X YOUR TURN" */
    movs    r0, #0
    bl      lcd_print_lvl_scr_row
    bl      lcd_print_your_turn_row

    /* Arm 5000 ms timeout & capture TIM2->CNT reaction start timestamp */
    ldr     r0, =INPUT_TIMEOUT_MS
    bl      set_timeout_ms
    ldr     r0, =TIM2_BASE
    ldr     r1, [r0, #TIM_CNT]
    ldr     r0, =react_start_us
    str     r1, [r0]

    movs    r0, #STATE_WAIT_INPUT
    bl      fsm_transition
    b       main_fsm_loop

show_emit_color:
    ldr     r0, =play_idx
    ldrb    r0, [r0]
    ldr     r1, =pattern_buf
    ldrb    r5, [r1, r0]                /* r5 = color 0..3 */

    mov     r0, r5
    bl      LED_SetColor
    mov     r0, r5
    ldr     r1, =PATTERN_ON_MS          /* 500 ms tone */
    bl      Buzzer_PlayTone
    ldr     r0, =PATTERN_ON_MS          /* 500 ms ON */
    bl      set_state_timer_ms

    movs    r1, #1
    strb    r1, [r4]                    /* sub_phase = 1 */
    b       main_fsm_loop

show_wait_on:
    ldr     r0, =state_timer_ms
    ldr     r0, [r0]
    cmp     r0, #0
    bne     main_fsm_loop

    bl      LED_AllOff
    bl      Buzzer_Stop
    ldr     r0, =PATTERN_OFF_MS         /* 250 ms OFF gap */
    bl      set_state_timer_ms
    movs    r1, #2
    strb    r1, [r4]                    /* sub_phase = 2 */
    b       main_fsm_loop

/* ----------------------------------------------------------------------------
 * STATE 4: STATE_WAIT_INPUT (5000 ms timeout + TIM2 1 us reaction measurement)
 * ---------------------------------------------------------------------------- */
do_state_wait_input:
    /* 1. Check 5000 ms input timeout */
    ldr     r0, =timeout_ms
    ldr     r0, [r0]
    cmp     r0, #0
    bne     wait_poll_btn

    /* Timeout expired -> Red LED ON, 220 Hz error tone, LCD "TIME OUT!" */
    movs    r0, #0
    bl      set_led_flash_ms
    movs    r0, #3                      /* PA4 = Red LED */
    bl      LED_SetColor
    movs    r0, #TONE_ID_ERROR
    ldr     r1, =600
    bl      Buzzer_PlayTone

    movs    r0, #0
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_timeout_r0
    bl      LCD_PrintStr
    movs    r0, #1
    bl      lcd_print_lvl_scr_row

    ldr     r0, =GAME_OVER_LOCK_MS
    bl      set_state_timer_ms
    movs    r0, #STATE_GAME_OVER
    bl      fsm_transition
    b       main_fsm_loop

wait_poll_btn:
    /* 2. Check EXTI/TIM3 debounced button event (atomic critical section) */
    bl      btn_consume_event           /* r0 = btn_id (0..4) or -1, r1 = ts_us */
    cmp     r0, #0
    blt     main_fsm_loop
    cmp     r0, #BTN_ID_START_RESET     /* PB10 immediate Reset */
    beq     do_pb10_soft_reset

    ldr     r2, =last_btn_id
    strb    r0, [r2]

    /* Compute unsigned wrap-safe reaction_us = btn_timestamp_us - react_start_us */
    ldr     r2, =react_start_us
    ldr     r2, [r2]
    subs    r1, r1, r2
    ldr     r2, =reaction_us
    str     r1, [r2]

    /* Brief 120 ms visual flash on pressed LED */
    bl      LED_SetColor
    movs    r0, #120
    bl      set_led_flash_ms

    movs    r0, #STATE_CHECK_INPUT
    bl      fsm_transition
    b       main_fsm_loop
    .ltorg

/* ----------------------------------------------------------------------------
 * STATE 5: STATE_CHECK_INPUT (FR-03 & FR-05)
 *   - Compare last_btn_id vs pattern_buf[input_idx]
 *   - Mismatch -> 220 Hz error, Red LED, LCD "GAME OVER!", -> STATE_GAME_OVER
 *   - Match    -> 1047 Hz correct beep (120 ms), input_idx++
 *       * < pattern_len: update LCD "IN:X/Y T:XXXms", reload 5000 ms, -> WAIT_INPUT
 *       * == pattern_len: score=level, update RAM HI, 800 ms, -> STATE_LEVEL_UP
 * ---------------------------------------------------------------------------- */
do_state_check_input:
    ldr     r0, =input_idx
    ldrb    r1, [r0]
    ldr     r2, =pattern_buf
    ldrb    r2, [r2, r1]                /* Expected color */
    ldr     r3, =last_btn_id
    ldrb    r3, [r3]                    /* Player pressed color */

    cmp     r3, r2
    beq     check_input_match

    /* Mismatch -> GAME OVER */
    movs    r0, #0
    bl      set_led_flash_ms            /* Keep Red LED lit continuously */
    movs    r0, #3                      /* PA4 = Red LED */
    bl      LED_SetColor
    movs    r0, #TONE_ID_ERROR
    ldr     r1, =600
    bl      Buzzer_PlayTone

    movs    r0, #0
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_gameover_r0
    bl      LCD_PrintStr
    movs    r0, #1
    bl      lcd_print_scr_hi_row

    ldr     r0, =GAME_OVER_LOCK_MS
    bl      set_state_timer_ms
    movs    r0, #STATE_GAME_OVER
    bl      fsm_transition
    b       main_fsm_loop

check_input_match:
    /* Correct input -> short 1047 Hz beep (120 ms) */
    movs    r0, #TONE_ID_CORRECT
    movs    r1, #120
    bl      Buzzer_PlayTone

    ldr     r0, =input_idx
    ldrb    r1, [r0]
    adds    r1, r1, #1
    strb    r1, [r0]

    ldr     r2, =pattern_len
    ldrb    r2, [r2]
    cmp     r1, r2
    bhs     check_level_complete

    /* Partial sequence match -> show "IN:X/Y T:XXXms", reload 5000 ms timeout */
    bl      lcd_print_progress_rt_row

    ldr     r0, =INPUT_TIMEOUT_MS
    bl      set_timeout_ms
    ldr     r0, =TIM2_BASE
    ldr     r1, [r0, #TIM_CNT]
    ldr     r0, =react_start_us
    str     r1, [r0]

    movs    r0, #STATE_WAIT_INPUT
    bl      fsm_transition
    b       main_fsm_loop

check_level_complete:
    /* Full pattern matched! Update score = level & volatile RAM high_score */
    ldr     r0, =level
    ldrb    r1, [r0]
    ldr     r2, =score
    strb    r1, [r2]
    ldr     r2, =high_score
    ldrb    r3, [r2]
    cmp     r1, r3
    bls     check_hi_ok
    strb    r1, [r2]
check_hi_ok:
    movs    r0, #0
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_levelup_r0
    bl      LCD_PrintStr
    movs    r0, #1
    bl      lcd_print_scr_hi_row

    ldr     r0, =LEVEL_UP_HOLD_MS       /* 800 ms display hold */
    bl      set_state_timer_ms
    movs    r0, #STATE_LEVEL_UP
    bl      fsm_transition
    b       main_fsm_loop

/* ----------------------------------------------------------------------------
 * STATE 6: STATE_LEVEL_UP
 *   - Waits 800 ms (state_timer_ms == 0), increments level (guard at 32)
 *   - Loads next pre-pattern delay (1000 ms default) -> STATE_WAIT_RANDOM
 * ---------------------------------------------------------------------------- */
do_state_level_up:
    bl      btn_consume_event
    cmp     r0, #BTN_ID_START_RESET
    beq     do_pb10_soft_reset

    ldr     r0, =state_timer_ms
    ldr     r0, [r0]
    cmp     r0, #0
    bne     main_fsm_loop

    bl      LED_AllOff
    ldr     r0, =level
    ldrb    r1, [r0]
    adds    r1, r1, #1
    cmp     r1, #MAX_PATTERN_LEN
    bls     lvlup_store
    /* Completed max 32-step pattern -> wrap cleanly to Level 1 */
    movs    r1, #1
    ldr     r2, =pattern_len
    movs    r3, #0
    strb    r3, [r2]
lvlup_store:
    strb    r1, [r0]

    ldr     r0, =LEVEL_UP_DELAY_MS      /* Default 1000 ms pre-pattern delay */
    bl      set_state_timer_ms

    movs    r0, #0
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_ready_r0
    bl      LCD_PrintStr
    movs    r0, #1
    bl      lcd_print_lvl_scr_row

    movs    r0, #STATE_WAIT_RANDOM
    bl      fsm_transition
    b       main_fsm_loop

/* ----------------------------------------------------------------------------
 * STATE 7: STATE_GAME_OVER
 *   - Waits 500 ms lockout, flushes stale presses, then waits any valid button
 *     to clear LEDs/buzzer and return to STATE_IDLE
 * ---------------------------------------------------------------------------- */
do_state_game_over:
    ldr     r4, =fsm_sub_phase
    ldrb    r0, [r4]
    cmp     r0, #0
    bne     gover_wait_ack

    ldr     r0, =state_timer_ms
    ldr     r0, [r0]
    cmp     r0, #0
    bne     main_fsm_loop

    bl      btn_flush_events
    movs    r1, #1
    strb    r1, [r4]
    b       main_fsm_loop

gover_wait_ack:
    bl      btn_consume_event
    cmp     r0, #BTN_ID_START_RESET     /* PB10 resets to STATE_IDLE */
    bne     main_fsm_loop

do_pb10_soft_reset:
    movs    r0, #0
    bl      set_state_timer_ms
    movs    r0, #0
    bl      set_timeout_ms
    movs    r0, #0
    bl      set_led_flash_ms
    bl      LED_AllOff
    bl      Buzzer_Stop
    ldr     r0, =level
    movs    r1, #1
    strb    r1, [r0]
    ldr     r0, =score
    movs    r1, #0
    strb    r1, [r0]
    ldr     r0, =pattern_len
    strb    r1, [r0]
    ldr     r0, =play_idx
    strb    r1, [r0]
    ldr     r0, =input_idx
    strb    r1, [r0]
    movs    r0, #STATE_IDLE
    bl      fsm_transition
    b       main_fsm_loop
.size main, .-main

/* ============================================================================
 * FSM, Critical-Section Timer/Button & PRNG Subroutines (AAPCS Compliant)
 * ============================================================================ */

/* void fsm_transition(uint32_t next_state) */
.type   fsm_transition, %function
.thumb_func
fsm_transition:
    ldr     r1, =fsm_state
    strb    r0, [r1]
    ldr     r1, =fsm_entry_flag
    movs    r2, #1
    strb    r2, [r1]
    ldr     r1, =fsm_sub_phase
    movs    r2, #0
    strb    r2, [r1]
    bx      lr
.size fsm_transition, .-fsm_transition

/* Atomic writers for TIM3-decremented countdowns (prevent read-modify race) */
.type   set_state_timer_ms, %function
.thumb_func
set_state_timer_ms:
    cpsid   i
    ldr     r1, =state_timer_ms
    str     r0, [r1]
    cpsie   i
    bx      lr
.size set_state_timer_ms, .-set_state_timer_ms

.type   set_timeout_ms, %function
.thumb_func
set_timeout_ms:
    cpsid   i
    ldr     r1, =timeout_ms
    str     r0, [r1]
    cpsie   i
    bx      lr
.size set_timeout_ms, .-set_timeout_ms

.type   set_led_flash_ms, %function
.thumb_func
set_led_flash_ms:
    cpsid   i
    ldr     r1, =led_flash_ms
    str     r0, [r1]
    cpsie   i
    bx      lr
.size set_led_flash_ms, .-set_led_flash_ms

/* (r0 = btn_id or -1, r1 = btn_timestamp_us) btn_consume_event(void) */
.type   btn_consume_event, %function
.thumb_func
btn_consume_event:
    cpsid   i                           /* Atomic 8-cycle ISR handshake */
    ldr     r2, =btn_event_flag
    ldrb    r3, [r2]
    cmp     r3, #0
    beq     btn_none
    movs    r3, #0
    strb    r3, [r2]
    ldr     r2, =btn_id
    ldrb    r0, [r2]
    ldr     r2, =btn_timestamp_us
    ldr     r1, [r2]
    cpsie   i
    bx      lr
btn_none:
    cpsie   i
    mvn     r0, #0                      /* Return -1 */
    bx      lr
.size btn_consume_event, .-btn_consume_event

/* void btn_flush_events(void) */
.type   btn_flush_events, %function
.thumb_func
btn_flush_events:
    cpsid   i
    ldr     r0, =btn_event_flag
    movs    r1, #0
    strb    r1, [r0]
    cpsie   i
    bx      lr
.size btn_flush_events, .-btn_flush_events

/* void lfsr_seed_from_tim2(void) — Entropy seed from TIM2->CNT ^ (ms_tick<<7) */
.type   lfsr_seed_from_tim2, %function
.thumb_func
lfsr_seed_from_tim2:
    ldr     r0, =TIM2_BASE
    ldr     r1, [r0, #TIM_CNT]
    ldr     r0, =ms_tick
    ldr     r2, [r0]
    eor     r1, r1, r2, lsl #7
    cmp     r1, #0
    bne     lfsr_seed_ok
    ldr     r1, =0xA5C35A3C             /* Non-zero lockup guard */
lfsr_seed_ok:
    ldr     r0, =lfsr_state
    str     r1, [r0]
    bx      lr
.size lfsr_seed_from_tim2, .-lfsr_seed_from_tim2

/* uint32_t lfsr_step_u32(void) — Advances 32-bit Galois LFSR 2 bits */
.type   lfsr_step_u32, %function
.thumb_func
lfsr_step_u32:
    ldr     r0, =lfsr_state
    ldr     r1, [r0]
    cmp     r1, #0
    bne     lfsr_s1
    ldr     r1, =0xA5C35A3C
lfsr_s1:
    ldr     r2, =LFSR_POLY_MASK
    lsrs    r1, r1, #1
    bcc     lfsr_s2
    eor     r1, r1, r2
lfsr_s2:
    lsrs    r1, r1, #1
    bcc     lfsr_sdone
    eor     r1, r1, r2
lfsr_sdone:
    str     r1, [r0]
    mov     r0, r1
    bx      lr
.size lfsr_step_u32, .-lfsr_step_u32

/* uint32_t lfsr_next_color(void) -> returns 0..3 */
.type   lfsr_next_color, %function
.thumb_func
lfsr_next_color:
    push    {r4, lr}
    bl      lfsr_step_u32
    and     r0, r0, #3
    pop     {r4, pc}
.size lfsr_next_color, .-lfsr_next_color

/* uint32_t lfsr_random_delay_ms(void) -> returns 1000..3000 ms (FR-01) */
.type   lfsr_random_delay_ms, %function
.thumb_func
lfsr_random_delay_ms:
    push    {r4, lr}
    bl      lfsr_step_u32
    uxth    r0, r0                      /* 16-bit unsigned random */
    ldr     r1, =RAND_DELAY_RANGE_MS    /* 2001 */
    udiv    r2, r0, r1
    mls     r0, r2, r1, r0              /* r0 = r0 % 2001 -> [0..2000] */
    ldr     r1, =RAND_DELAY_MIN_MS      /* + 1000 -> [1000..3000] ms */
    adds    r0, r0, r1
    pop     {r4, pc}
.size lfsr_random_delay_ms, .-lfsr_random_delay_ms

/* ============================================================================
 * LCD 16x2 Formatting Helpers (Guaranteed <= 16 Columns per Row)
 * ============================================================================ */

/* void lcd_print_lvl_scr_row(uint32_t row) -> "LVL:XX   SCR:YY " (16 chars) */
.type   lcd_print_lvl_scr_row, %function
.thumb_func
lcd_print_lvl_scr_row:
    push    {r4, lr}
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_lvl_pre
    bl      LCD_PrintStr
    ldr     r0, =level
    ldrb    r0, [r0]
    bl      LCD_PrintUint2
    ldr     r0, =str_scr_mid
    bl      LCD_PrintStr
    ldr     r0, =score
    ldrb    r0, [r0]
    bl      LCD_PrintUint2
    ldr     r0, =str_space1
    bl      LCD_PrintStr
    pop     {r4, pc}
.size lcd_print_lvl_scr_row, .-lcd_print_lvl_scr_row

/* void lcd_print_scr_hi_row(uint32_t row) -> "SCR:XX    HI:YY " (16 chars) */
.type   lcd_print_scr_hi_row, %function
.thumb_func
lcd_print_scr_hi_row:
    push    {r4, lr}
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_scr_pre
    bl      LCD_PrintStr
    ldr     r0, =score
    ldrb    r0, [r0]
    bl      LCD_PrintUint2
    ldr     r0, =str_hi_mid
    bl      LCD_PrintStr
    ldr     r0, =high_score
    ldrb    r0, [r0]
    bl      LCD_PrintUint2
    ldr     r0, =str_space1
    bl      LCD_PrintStr
    pop     {r4, pc}
.size lcd_print_scr_hi_row, .-lcd_print_scr_hi_row

/* void lcd_print_your_turn_row(void) -> Row 1: "IN:0/X YOUR TURN" (16 chars) */
.type   lcd_print_your_turn_row, %function
.thumb_func
lcd_print_your_turn_row:
    push    {r4, lr}
    movs    r0, #1
    movs    r1, #0
    bl      LCD_SetCursor
    ldr     r0, =str_in_pre
    bl      LCD_PrintStr
    movs    r0, #0
    bl      LCD_PrintUint
    ldr     r0, =str_slash
    bl      LCD_PrintStr
    ldr     r0, =pattern_len
    ldrb    r4, [r0]
    mov     r0, r4
    bl      LCD_PrintUint
    cmp     r4, #10
    bhs     yt_two_digits
    ldr     r0, =str_yourturn_9
    b       yt_print_tail
yt_two_digits:
    ldr     r0, =str_yourturn_10
yt_print_tail:
    bl      LCD_PrintStr
    pop     {r4, pc}
.size lcd_print_your_turn_row, .-lcd_print_your_turn_row

/* void lcd_print_progress_rt_row(void)
 *   Formats exact 16-char Row 1 into stack buffer (ZERO DDRAM overflow!):
 *     pattern_len <  10 -> "IN:X/Y T:ZZZZms "  (max 15 + space pad = 16)
 *     pattern_len >= 10 -> "IN:XX/YY ZZZZms "  (max 15 + space pad = 16) */
.type   lcd_print_progress_rt_row, %function
.thumb_func
lcd_print_progress_rt_row:
    push    {r4-r7, r8, lr}             /* 6 regs = 8-byte aligned */
    sub     sp, sp, #24                 /* 17-byte NUL-terminated buffer + align */
    mov     r4, sp                      /* r4 = buf base */
    movs    r5, #0                      /* r5 = write cursor (0..15) */

    /* Write "IN:" */
    movs    r0, #'I'
    strb    r0, [r4, r5]
    adds    r5, r5, #1
    movs    r0, #'N'
    strb    r0, [r4, r5]
    adds    r5, r5, #1
    movs    r0, #':'
    strb    r0, [r4, r5]
    adds    r5, r5, #1

    /* Append input_idx (1..32) */
    ldr     r0, =input_idx
    ldrb    r0, [r0]
    add     r1, r4, r5
    bl      buf_append_uint
    adds    r5, r5, r0

    /* Write '/' */
    movs    r0, #'/'
    strb    r0, [r4, r5]
    adds    r5, r5, #1

    /* Append pattern_len (1..32) */
    ldr     r0, =pattern_len
    ldrb    r6, [r0]
    mov     r0, r6
    add     r1, r4, r5
    bl      buf_append_uint
    adds    r5, r5, r0

    /* Write " T:" if pattern_len < 10, else " " so total <= 15 chars */
    movs    r0, #' '
    strb    r0, [r4, r5]
    adds    r5, r5, #1
    cmp     r6, #10
    bhs     rt_skip_t_label
    movs    r0, #'T'
    strb    r0, [r4, r5]
    adds    r5, r5, #1
    movs    r0, #':'
    strb    r0, [r4, r5]
    adds    r5, r5, #1
rt_skip_t_label:

    /* Append reaction_ms = min(reaction_us / 1000, 5000) */
    ldr     r0, =reaction_us
    ldr     r0, [r0]
    ldr     r1, =1000
    udiv    r0, r0, r1
    ldr     r1, =INPUT_TIMEOUT_MS
    cmp     r0, r1
    bls     rt_ms_ok
    mov     r0, r1
rt_ms_ok:
    add     r1, r4, r5
    bl      buf_append_uint
    adds    r5, r5, r0

    /* Append "ms" if room remains */
    cmp     r5, #14
    bhi     rt_pad_loop
    movs    r0, #'m'
    strb    r0, [r4, r5]
    adds    r5, r5, #1
    movs    r0, #'s'
    strb    r0, [r4, r5]
    adds    r5, r5, #1

    /* Pad with spaces to exact column 16, then NUL-terminate */
rt_pad_loop:
    cmp     r5, #16
    bhs     rt_emit_buf
    movs    r0, #' '
    strb    r0, [r4, r5]
    adds    r5, r5, #1
    b       rt_pad_loop

rt_emit_buf:
    movs    r0, #0
    strb    r0, [r4, #16]
    movs    r0, #1
    movs    r1, #0
    bl      LCD_SetCursor
    mov     r0, r4
    bl      LCD_PrintStr

    add     sp, sp, #24
    pop     {r4-r7, r8, pc}
.size lcd_print_progress_rt_row, .-lcd_print_progress_rt_row

/* uint32_t buf_append_uint(uint32_t val, char *dst) -> returns chars written */
.type   buf_append_uint, %function
.thumb_func
buf_append_uint:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10

    cmp     r0, #0
    bne     bau_div
    movs    r2, #'0'
    strb    r2, [r1]
    movs    r0, #1
    b       bau_done

bau_div:
    udiv    r2, r0, r6
    mls     r3, r2, r6, r0
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r2
    cmp     r0, #0
    bne     bau_div

    mov     r0, r5                      /* Save total digit count for return */
    movs    r2, #0
bau_copy:
    subs    r5, r5, #1
    ldrb    r3, [r4, r5]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r5, #0
    bne     bau_copy

bau_done:
    add     sp, sp, #16
    pop     {r4-r6, pc}
.size buf_append_uint, .-buf_append_uint
