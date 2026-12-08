/* ============================================================================
 * File:    inc/stm32f411_regs.inc
 * Target:  STM32F411CEUx (BlackPill: ARM Cortex-M4F, 512KB Flash, 128KB SRAM)
 * Ref:     ST RM0383 (STM32F411xC/xE Reference Manual) & PM0214 (Cortex-M4)
 * Project: Color Pattern Memorization (100% Bare-Metal GNU ARM Assembly)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * 0. Build-Time Hardware Configuration Flag
 *    BUZZER_PASSIVE = 1 : Passive buzzer on PA5 driven by TIM4 half-period IRQ
 *    BUZZER_PASSIVE = 0 : Active DC buzzer on PA5 driven by simple GPIO HIGH/LOW
 *    Can be overridden via assembler flag: --defsym BUZZER_PASSIVE=0
 * ---------------------------------------------------------------------------- */
.ifndef BUZZER_PASSIVE
.equ BUZZER_PASSIVE,        1
.endif

/* ----------------------------------------------------------------------------
 * 1. RCC - Reset and Clock Control (RM0383 Table 1 & Section 6.3)
 *    Clock Tree: Internal HSI 16 MHz, AHB=/1, APB1=/1, APB2=/1 -> 16 MHz
 * ---------------------------------------------------------------------------- */
.equ RCC_BASE,              0x40023800
.equ RCC_CR,                0x00        /* Clock control register */
.equ RCC_CFGR,              0x08        /* Clock configuration register */
.equ RCC_AHB1RSTR,          0x10        /* AHB1 peripheral reset register */
.equ RCC_APB1RSTR,          0x20        /* APB1 peripheral reset register */
.equ RCC_APB2RSTR,          0x24        /* APB2 peripheral reset register */
.equ RCC_AHB1ENR,           0x30        /* AHB1 peripheral clock enable */
.equ RCC_APB1ENR,           0x40        /* APB1 peripheral clock enable */
.equ RCC_APB2ENR,           0x44        /* APB2 peripheral clock enable */

/* RCC_CR bits (RM0383 6.3.1) */
.equ RCC_CR_HSION,          (1 << 0)    /* 0x00000001 */
.equ RCC_CR_HSIRDY,         (1 << 1)    /* 0x00000002 */

/* RCC_AHB1ENR bits (RM0383 6.3.9) */
.equ RCC_AHB1ENR_GPIOAEN,   (1 << 0)    /* 0x00000001 */
.equ RCC_AHB1ENR_GPIOBEN,   (1 << 1)    /* 0x00000002 */

/* RCC_APB1ENR bits (RM0383 6.3.11) */
.equ RCC_APB1ENR_TIM2EN,    (1 << 0)    /* 0x00000001 - 32-bit 1us timer */
.equ RCC_APB1ENR_TIM3EN,    (1 << 1)    /* 0x00000002 - 16-bit 1ms IRQ */
.equ RCC_APB1ENR_TIM4EN,    (1 << 2)    /* 0x00000004 - 16-bit buzzer tone */
.equ RCC_APB1ENR_I2C1EN,    (1 << 21)   /* 0x00200000 - I2C1 LCD */

/* RCC_APB2ENR bits (RM0383 6.3.12) */
.equ RCC_APB2ENR_SYSCFGEN,  (1 << 14)   /* 0x00004000 - SYSCFG EXTICR */

/* ----------------------------------------------------------------------------
 * 2. GPIO - General-Purpose I/Os (RM0383 Table 1 & Section 8.4)
 *    PA1..PA4: LEDs D1..D4 (Push-Pull, Active-High, 220 Ohm to GND)
 *    PA5:      BZ1 Buzzer  (Push-Pull Output; TIM4 toggle or Active DC)
 *    PB6..PB7: I2C1_SCL / I2C1_SDA (AF4, Open-Drain, Ext 4.7k to +5V)
 *    PB12..15: SW1..SW4 Push Buttons (Input, Internal Pull-Up, Active-Low)
 * ---------------------------------------------------------------------------- */
.equ GPIOA_BASE,            0x40020000
.equ GPIOB_BASE,            0x40020400

.equ GPIO_MODER,            0x00        /* Mode register (2 bits/pin) */
.equ GPIO_OTYPER,           0x04        /* Output type (0=PP, 1=OD) */
.equ GPIO_OSPEEDR,          0x08        /* Output speed (2 bits/pin) */
.equ GPIO_PUPDR,            0x0C        /* Pull-up/pull-down (2 bits/pin) */
.equ GPIO_IDR,              0x10        /* Input data register */
.equ GPIO_ODR,              0x14        /* Output data register */
.equ GPIO_BSRR,             0x18        /* Bit set/reset register (atomic) */
.equ GPIO_LCKR,             0x1C        /* Configuration lock register */
.equ GPIO_AFRL,             0x20        /* Alternate function low  (0..7) */
.equ GPIO_AFRH,             0x24        /* Alternate function high (8..15) */

/* LED & Buzzer atomic BSRR masks on GPIOA */
.equ LED_BLUE_PIN,          1           /* PA1 = D1 Biru */
.equ LED_GREEN_PIN,         2           /* PA2 = D2 Hijau */
.equ LED_YELLOW_PIN,        3           /* PA3 = D3 Kuning */
.equ LED_RED_PIN,           4           /* PA4 = D4 Merah */
.equ LED_ALL_MASK,          0x0000001E  /* PA1..PA4 bits */
.equ LED_ALL_RESET_BSRR,    0x001E0000  /* Atomic clear PA1..PA4 */
.equ BUZZER_BIT_MASK,       (1 << 5)    /* 0x00000020 (PA5) */
.equ BUZZER_PIN_SET,        (1 << 5)    /* BSRR set PA5 */
.equ BUZZER_PIN_RST,        (1 << 21)   /* BSRR reset PA5 */

/* Push Buttons masks on GPIOB (PB10=Start/Reset, PB12..PB15=SW1..SW4 Active-Low) */
.equ BTN_START_RST_MASK,    (1 << 10)   /* 0x00000400 (PB10 / EXTI10) */
.equ BTN_ALL_MASK,          0x0000F400  /* Bits 10, 12..15 (valid Thumb-2 imm) */
.equ BTN_ID_START_RESET,    4           /* Event ID for PB10 Start/Reset */

/* ----------------------------------------------------------------------------
 * 3. SYSCFG - System Configuration Controller (RM0383 Section 7.2)
 * ---------------------------------------------------------------------------- */
.equ SYSCFG_BASE,           0x40013800
.equ SYSCFG_MEMRMP,         0x00
.equ SYSCFG_PMC,            0x04
.equ SYSCFG_EXTICR1,        0x08
.equ SYSCFG_EXTICR2,        0x0C
.equ SYSCFG_EXTICR3,        0x10        /* EXTI8..EXTI11 port selection */
.equ SYSCFG_EXTICR4,        0x14        /* EXTI12..EXTI15 port selection */
.equ SYSCFG_EXTICR3_PB10,   0x00000100  /* Port B (0b0001) for EXTI10 [11:8] */
.equ SYSCFG_EXTICR4_PB12_15, 0x00001111 /* Port B (0b0001) for EXTI12..15 */

/* ----------------------------------------------------------------------------
 * 4. EXTI - External Interrupt/Event Controller (RM0383 Section 10.3)
 * ---------------------------------------------------------------------------- */
.equ EXTI_BASE,             0x40013C00
.equ EXTI_IMR,              0x00        /* Interrupt mask register */
.equ EXTI_EMR,              0x04        /* Event mask register */
.equ EXTI_RTSR,             0x08        /* Rising trigger selection */
.equ EXTI_FTSR,             0x0C        /* Falling trigger selection */
.equ EXTI_SWIER,            0x10        /* Software interrupt event */
.equ EXTI_PR,               0x14        /* Pending register (W1C ONLY!) */
.equ EXTI_LINES_10_12_15,   0x0000F400  /* EXTI10 (Start/Reset) + EXTI12..15 */

/* ----------------------------------------------------------------------------
 * 5. I2C1 - Inter-Integrated Circuit Interface 1 (RM0383 Section 18.6)
 *    Standard Mode 100 kHz @ PCLK1 = 16 MHz:
 *      CR2.FREQ = 16 (0x10), CCR = 80 (0x50), TRISE = 17 (0x11)
 * ---------------------------------------------------------------------------- */
.equ I2C1_BASE,             0x40005400
.equ I2C_CR1,               0x00
.equ I2C_CR2,               0x04
.equ I2C_OAR1,              0x08
.equ I2C_OAR2,              0x0C
.equ I2C_DR,                0x10
.equ I2C_SR1,               0x14
.equ I2C_SR2,               0x18
.equ I2C_CCR,               0x1C
.equ I2C_TRISE,             0x20

.equ I2C_CR1_PE,            (1 << 0)    /* Peripheral enable */
.equ I2C_CR1_START,         (1 << 8)    /* Start generation */
.equ I2C_CR1_STOP,          (1 << 9)    /* Stop generation */
.equ I2C_CR1_ACK,           (1 << 10)   /* Acknowledge enable */
.equ I2C_CR1_SWRST,         (1 << 15)   /* Software reset */

.equ I2C_SR1_SB,            (1 << 0)    /* Start bit */
.equ I2C_SR1_ADDR,          (1 << 1)    /* Address sent */
.equ I2C_SR1_BTF,           (1 << 2)    /* Byte transfer finished */
.equ I2C_SR1_TXE,           (1 << 7)    /* Data register empty (TX) */
.equ I2C_SR1_BERR,          (1 << 8)    /* Bus error */
.equ I2C_SR1_ARLO,          (1 << 9)    /* Arbitration lost */
.equ I2C_SR1_AF,            (1 << 10)   /* Acknowledge failure (NACK) */

.equ I2C_SR2_MSL,           (1 << 0)    /* Master/slave */
.equ I2C_SR2_BUSY,          (1 << 1)    /* Bus busy */
.equ I2C_SR2_TRA,           (1 << 2)    /* Transmitter/receiver */

.equ I2C1_CR2_FREQ_16MHZ,   0x0010      /* 16 MHz APB1 clock */
.equ I2C1_CCR_100KHZ,       0x0050      /* 80 -> 100 kHz Standard Mode */
.equ I2C1_TRISE_100KHZ,     0x0011      /* 17 -> (1000ns/62.5ns) + 1 */

/* PCF8574AP 16x2 LCD I2C Backpack Address & Pin Mapping:
 *   PCF8574AP (A2=A1=A0=+5V): 7-bit = 0x3F -> 8-bit Write = 0x7E
 *   To switch to a non-A PCF8574 module (7-bit = 0x27), change to 0x4E */
.equ LCD_I2C_ADDR,          0x7E
.equ LCD_BIT_RS,            0x01        /* P0 = RS (0=Cmd, 1=Data) */
.equ LCD_BIT_RW,            0x02        /* P1 = RW (0=Write) */
.equ LCD_BIT_EN,            0x04        /* P2 = E  (Enable strobe) */
.equ LCD_BIT_BL,            0x08        /* P3 = Backlight / NC */
.equ I2C_TIMEOUT_LOOPS,     50000       /* Bounded timeout guard (~12 ms) */

/* ----------------------------------------------------------------------------
 * 6. General-Purpose Timers TIM2, TIM3, TIM4 (RM0383 Sections 12 & 13)
 *    TIM2 (32-bit): PSC=15, ARR=0xFFFFFFFF -> 1 us free-running (no IRQ)
 *    TIM3 (16-bit): PSC=15, ARR=999 -> 1.000 ms periodic IRQ #29 (Priority 1)
 *    TIM4 (16-bit): PSC=15 -> Passive buzzer half-period IRQ #30 (Priority 3)
 * ---------------------------------------------------------------------------- */
.equ TIM2_BASE,             0x40000000
.equ TIM3_BASE,             0x40000400
.equ TIM4_BASE,             0x40000800

.equ TIM_CR1,               0x00
.equ TIM_CR2,               0x04
.equ TIM_SMCR,              0x08
.equ TIM_DIER,              0x0C
.equ TIM_SR,                0x10
.equ TIM_EGR,               0x14
.equ TIM_CCMR1,             0x18
.equ TIM_CCMR2,             0x1C
.equ TIM_CCER,              0x20
.equ TIM_CNT,               0x24
.equ TIM_PSC,               0x28
.equ TIM_ARR,               0x2C
.equ TIM_CCR1,              0x34

.equ TIM_CR1_CEN,           (1 << 0)    /* Counter enable */
.equ TIM_CR1_URS,           (1 << 2)    /* Update request source */
.equ TIM_CR1_ARPE,          (1 << 7)    /* Auto-reload preload enable */
.equ TIM_DIER_UIE,          (1 << 0)    /* Update interrupt enable */
.equ TIM_SR_UIF,            (1 << 0)    /* Update interrupt flag */
.equ TIM_EGR_UG,            (1 << 0)    /* Update generation */

.equ TIM_PSC_1MHZ,          15          /* 16 MHz / (15 + 1) = 1 MHz (1 us) */
.equ TIM3_ARR_1MS,          999         /* 1000 ticks @ 1 MHz = 1.000 ms */

/* TIM4 Half-Period ARR values @ 1 MHz (ARR = round(500000 / freq) - 1) */
.equ TONE_BLUE_ARR,         955         /* 523 Hz (C5) -> 523.01 Hz */
.equ TONE_GREEN_ARR,        758         /* 659 Hz (E5) -> 658.76 Hz */
.equ TONE_YELLOW_ARR,       637         /* 784 Hz (G5) -> 783.70 Hz */
.equ TONE_RED_ARR,          505         /* 988 Hz (B5) -> 988.14 Hz */
.equ TONE_CORRECT_ARR,      477         /* 1047 Hz (C6) -> 1046.03 Hz */
.equ TONE_ERROR_ARR,        2272        /* 220 Hz (A3) -> 219.97 Hz */

/* Tone ID indices for Buzzer_PlayTone */
.equ TONE_ID_BLUE,          0
.equ TONE_ID_GREEN,         1
.equ TONE_ID_YELLOW,        2
.equ TONE_ID_RED,           3
.equ TONE_ID_CORRECT,       4
.equ TONE_ID_ERROR,         5

/* ----------------------------------------------------------------------------
 * 7. Cortex-M4 NVIC & System Control Block (PM0214 Sections 4.3 & 4.4)
 * ---------------------------------------------------------------------------- */
.equ NVIC_ISER0,            0xE000E100  /* IRQ 0..31  Set-Enable */
.equ NVIC_ISER1,            0xE000E104  /* IRQ 32..63 Set-Enable */
.equ NVIC_ICER0,            0xE000E180  /* IRQ 0..31  Clear-Enable */
.equ NVIC_ICER1,            0xE000E184  /* IRQ 32..63 Clear-Enable */
.equ NVIC_ICPR0,            0xE000E280  /* IRQ 0..31  Clear-Pending */
.equ NVIC_ICPR1,            0xE000E284  /* IRQ 32..63 Clear-Pending */
.equ NVIC_IPR_BASE,         0xE000E400  /* Byte-accessible IRQ Priority */
.equ SCB_VTOR,              0xE000ED08  /* Vector Table Offset Register */

/* STM32F411 IRQ Numbers & Enable Masks (RM0383 Table 38) */
.equ IRQ_TIM2,              28          /* Vector offset 0xB0 (Free-running) */
.equ IRQ_TIM3,              29          /* Vector offset 0xB4 (1 ms tick) */
.equ IRQ_TIM4,              30          /* Vector offset 0xB8 (Buzzer tone) */
.equ IRQ_EXTI15_10,         40          /* Vector offset 0xE0 (SW1..SW4) */

.equ NVIC_ISER0_TIM3,       (1 << 29)   /* 0x20000000 */
.equ NVIC_ISER0_TIM4,       (1 << 30)   /* 0x40000000 */
.equ NVIC_ISER1_EXTI15_10,  (1 << 8)    /* 0x00000100 (40 - 32 = 8) */

/* NVIC Priority values (upper 4 bits implemented: 0x00 highest) */
.equ PRIO_TIM3,             0x10        /* Priority 1: 1 ms tick & debounce */
.equ PRIO_EXTI15_10,        0x20        /* Priority 2: Button EXTI (<100 us) */
.equ PRIO_TIM4,             0x30        /* Priority 3: Buzzer tone toggle */

/* ----------------------------------------------------------------------------
 * 8. 8-State FSM & Game Timing Constants (Bab I & Bab III)
 * ---------------------------------------------------------------------------- */
.equ STATE_IDLE,            0
.equ STATE_WAIT_RANDOM,     1
.equ STATE_GEN_PATTERN,     2
.equ STATE_SHOW_PATTERN,    3
.equ STATE_WAIT_INPUT,      4
.equ STATE_CHECK_INPUT,     5
.equ STATE_LEVEL_UP,        6
.equ STATE_GAME_OVER,       7

.equ MAX_PATTERN_LEN,       32          /* 32-byte SRAM pattern_buf */
.equ DEBOUNCE_MS,           20          /* t_stable = 20 ms software debounce */
.equ RAND_DELAY_MIN_MS,     1000        /* FR-01: min 1000 ms random delay */
.equ RAND_DELAY_RANGE_MS,   2001        /* 1000 + [0..2000] = 1000..3000 ms */
.equ PATTERN_ON_MS,         500         /* Bab 3.1: LED ON = 500 ms */
.equ PATTERN_OFF_MS,        250         /* Bab 3.1: LED OFF gap = 250 ms */
.equ INPUT_TIMEOUT_MS,      5000        /* Bab 3.1: Input timeout = 5000 ms */
.equ LEVEL_UP_HOLD_MS,      800         /* Level-up display hold = 800 ms */
.equ LEVEL_UP_DELAY_MS,     1000        /* Next-level pre-pattern delay */
.equ GAME_OVER_LOCK_MS,     500         /* Brief lockout before restart key */
.equ LFSR_POLY_MASK,        0x80200003  /* 32-bit maximal-length Galois LFSR */
