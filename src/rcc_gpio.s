/* ============================================================================
 * File:    src/rcc_gpio.s
 * Target:  STM32F411CEUx (ARM Cortex-M4F, Internal HSI 16 MHz)
 * Ref:     ST RM0383 Sections 6.3 (RCC) & 8.4 (GPIO)
 * Exports: RCC_Init, GPIO_Init, LED_SetColor, LED_SetMask, LED_AllOff
 * ============================================================================ */

.syntax unified
.cpu cortex-m4
.fpu softvfp
.thumb

.include "stm32f411_regs.inc"

.section .text.rcc_gpio, "ax", %progbits
.align 2

/* ============================================================================
 * void RCC_Init(void)
 *   - Configures internal HSI 16 MHz with AHB=/1, APB1=/1, APB2=/1
 *   - Enables clocks for GPIOA, GPIOB, TIM2, TIM3, TIM4, I2C1, SYSCFG
 *   - Performs mandatory dummy read-back + DSB after each ENR write
 * ============================================================================ */
.global RCC_Init
.type   RCC_Init, %function
.thumb_func
RCC_Init:
    ldr     r0, =RCC_BASE

    /* 1. Ensure HSI 16 MHz is ON and Ready (RM0383 §6.3.1 RCC_CR) */
    ldr     r1, [r0, #RCC_CR]
    orr     r1, r1, #RCC_CR_HSION
    str     r1, [r0, #RCC_CR]
rcc_wait_hsirdy:
    ldr     r1, [r0, #RCC_CR]
    tst     r1, #RCC_CR_HSIRDY
    beq     rcc_wait_hsirdy

    /* 2. Select HSI as SYSCLK; HPRE=/1, PPRE1=/1, PPRE2=/1 (RM0383 §6.3.3) */
    movs    r1, #0
    str     r1, [r0, #RCC_CFGR]
rcc_wait_sws_hsi:
    ldr     r1, [r0, #RCC_CFGR]
    tst     r1, #0x0000000C             /* Poll SWS[3:2] == 00 (HSI active) */
    bne     rcc_wait_sws_hsi

    /* 3. RCC_AHB1ENR (+0x30): Enable GPIOA & GPIOB (RM0383 §6.3.9) */
    ldr     r1, [r0, #RCC_AHB1ENR]
    orr     r1, r1, #(RCC_AHB1ENR_GPIOAEN | RCC_AHB1ENR_GPIOBEN)
    str     r1, [r0, #RCC_AHB1ENR]
    ldr     r1, [r0, #RCC_AHB1ENR]      /* Clock stabilization dummy read */

    /* 4. RCC_APB1ENR (+0x40): Enable TIM2, TIM3, TIM4, I2C1 (RM0383 §6.3.11) */
    ldr     r1, [r0, #RCC_APB1ENR]
    ldr     r2, =(RCC_APB1ENR_TIM2EN | RCC_APB1ENR_TIM3EN | RCC_APB1ENR_TIM4EN | RCC_APB1ENR_I2C1EN)
    orr     r1, r1, r2
    str     r1, [r0, #RCC_APB1ENR]
    ldr     r1, [r0, #RCC_APB1ENR]      /* Clock stabilization dummy read */

    /* 5. RCC_APB2ENR (+0x44): Enable SYSCFG for EXTICR4 (RM0383 §6.3.12) */
    ldr     r1, [r0, #RCC_APB2ENR]
    orr     r1, r1, #RCC_APB2ENR_SYSCFGEN
    str     r1, [r0, #RCC_APB2ENR]
    ldr     r1, [r0, #RCC_APB2ENR]      /* Clock stabilization dummy read */
    dsb
    bx      lr
.size RCC_Init, .-RCC_Init

/* ============================================================================
 * void GPIO_Init(void)
 *   - PA1..PA4 : Push-Pull Output, Active-High LEDs (D1..D4, 220 Ohm to GND)
 *   - PA5      : Push-Pull Output, Buzzer BZ1 (TIM4 toggle or Active DC)
 *   - PB6..PB7 : AF4 (I2C1_SCL/SDA), Open-Drain, Fast Speed, No Int Pull-Up
 *   - PB12..15 : Input, Internal Pull-Up (SW1..SW4 Active-Low to GND)
 *   - Strictly uses Read-Modify-Write to preserve PA13/PA14 SWD debug pins!
 * ============================================================================ */
.global GPIO_Init
.type   GPIO_Init, %function
.thumb_func
GPIO_Init:
    /* --- 1. Configure GPIOA: PA1..PA5 Push-Pull Outputs (RM0383 §8.4) --- */
    ldr     r0, =GPIOA_BASE

    /* GPIOA_MODER (+0x00): PA1..PA5 = 01 (GP Output) -> 0x00000554 */
    ldr     r1, [r0, #GPIO_MODER]
    ldr     r2, =0x00000FFC             /* Mask bits [11:2] ONLY (keep PA13/14) */
    bic     r1, r1, r2
    ldr     r2, =0x00000554
    orr     r1, r1, r2
    str     r1, [r0, #GPIO_MODER]

    /* GPIOA_OTYPER (+0x04): PA1..PA5 = 0 (Push-Pull) (RM0383 §8.4.2) */
    ldr     r1, [r0, #GPIO_OTYPER]
    bic     r1, r1, #0x0000003E
    str     r1, [r0, #GPIO_OTYPER]

    /* GPIOA_OSPEEDR (+0x08): PA1..PA5 = 01 (Medium Speed) (RM0383 §8.4.3) */
    ldr     r1, [r0, #GPIO_OSPEEDR]
    ldr     r2, =0x00000FFC
    bic     r1, r1, r2
    ldr     r2, =0x00000554
    orr     r1, r1, r2
    str     r1, [r0, #GPIO_OSPEEDR]

    /* GPIOA_PUPDR (+0x0C): PA1..PA5 = 00 (No Pull) (RM0383 §8.4.4) */
    ldr     r1, [r0, #GPIO_PUPDR]
    ldr     r2, =0x00000FFC
    bic     r1, r1, r2
    str     r1, [r0, #GPIO_PUPDR]

    /* Drive PA1..PA5 LOW initially (LEDs OFF, Buzzer OFF) via atomic BSRR */
    ldr     r1, =(LED_ALL_RESET_BSRR | BUZZER_PIN_RST)
    str     r1, [r0, #GPIO_BSRR]

    /* --- 2. Configure GPIOB: PB6..7 I2C1 + PB10 Start/Reset + PB12..15 Buttons --- */
    ldr     r0, =GPIOB_BASE

    /* GPIOB_MODER (+0x00): PB6..7 = 10 (AF), PB10 & PB12..15 = 00 (Input) */
    ldr     r1, [r0, #GPIO_MODER]
    ldr     r2, =0xFF30F000             /* Keep PB3/PB4 reset states untouched */
    bic     r1, r1, r2
    orr     r1, r1, #0x0000A000         /* PB6=10b, PB7=10b (AF) */
    str     r1, [r0, #GPIO_MODER]

    /* GPIOB_OTYPER (+0x04): PB6, PB7 = 1 (Open-Drain for I2C1) (RM0383 §8.4.2) */
    ldr     r1, [r0, #GPIO_OTYPER]
    orr     r1, r1, #0x000000C0
    str     r1, [r0, #GPIO_OTYPER]

    /* GPIOB_OSPEEDR (+0x08): PB6, PB7 = 10 (Fast Speed) (RM0383 §8.4.3) */
    ldr     r1, [r0, #GPIO_OSPEEDR]
    bic     r1, r1, #0x0000F000
    orr     r1, r1, #0x0000A000
    str     r1, [r0, #GPIO_OSPEEDR]

    /* GPIOB_PUPDR (+0x0C):
     *   PB6..PB7        = 00 (No int pull-up; ext 4.7k to +5V on FT pins)
     *   PB10, PB12..15  = 01 (Internal Pull-Up for active-low buttons) */
    ldr     r1, [r0, #GPIO_PUPDR]
    ldr     r2, =0xFF30F000
    bic     r1, r1, r2
    ldr     r2, =0x55100000             /* PB12..15 = 01b, PB10 = 01b */
    orr     r1, r1, r2
    str     r1, [r0, #GPIO_PUPDR]

    /* GPIOB_AFRL (+0x20): PB6 [27:24] = AF4, PB7 [31:28] = AF4 (RM0383 §8.4.9) */
    ldr     r1, [r0, #GPIO_AFRL]
    bic     r1, r1, #0xFF000000
    orr     r1, r1, #0x44000000         /* AF4 = I2C1_SCL (PB6) / I2C1_SDA (PB7) */
    str     r1, [r0, #GPIO_AFRL]

    dsb
    bx      lr
.size GPIO_Init, .-GPIO_Init

/* ============================================================================
 * void LED_SetColor(uint32_t color_idx)
 *   r0: 0=Biru(PA1), 1=Hijau(PA2), 2=Kuning(PA3), 3=Merah(PA4)
 *   Single atomic BSRR write (BSx has priority over BRx per RM0383 §8.4.7).
 * ============================================================================ */
.global LED_SetColor
.type   LED_SetColor, %function
.thumb_func
LED_SetColor:
    and     r0, r0, #3
    adds    r0, r0, #1                  /* Pin 1..4 */
    movs    r1, #1
    lsls    r1, r1, r0                  /* BSx bit */
    ldr     r2, =LED_ALL_RESET_BSRR     /* BR1..BR4 bits (17..20) */
    orr     r1, r1, r2
    ldr     r3, =GPIOA_BASE
    str     r1, [r3, #GPIO_BSRR]
    bx      lr
.size LED_SetColor, .-LED_SetColor

/* ============================================================================
 * void LED_SetMask(uint32_t mask4)
 *   r0: bit0=PA1(Biru), bit1=PA2(Hijau), bit2=PA3(Kuning), bit3=PA4(Merah)
 * ============================================================================ */
.global LED_SetMask
.type   LED_SetMask, %function
.thumb_func
LED_SetMask:
    and     r0, r0, #0x0F
    lsls    r0, r0, #1
    ldr     r1, =LED_ALL_RESET_BSRR
    orr     r0, r0, r1
    ldr     r2, =GPIOA_BASE
    str     r0, [r2, #GPIO_BSRR]
    bx      lr
.size LED_SetMask, .-LED_SetMask

/* ============================================================================
 * void LED_AllOff(void)
 *   Atomically clears PA1..PA4 via GPIOA_BSRR (never touches PA5 buzzer!).
 * ============================================================================ */
.global LED_AllOff
.type   LED_AllOff, %function
.thumb_func
LED_AllOff:
    ldr     r0, =GPIOA_BASE
    ldr     r1, =LED_ALL_RESET_BSRR
    str     r1, [r0, #GPIO_BSRR]
    bx      lr
.size LED_AllOff, .-LED_AllOff
