/* ============================================================================
 * File:    src/i2c1_lcd.s
 * Target:  STM32F411CEUx (I2C1 on PB6=SCL, PB7=SDA @ 100 kHz, PCLK1=16 MHz)
 * Ref:     ST RM0383 Section 18.6 (I2C) & HD44780 / PCF8574AP Datasheet
 * Exports: I2C1_Init, I2C1_WriteByte, LCD_SendCmd, LCD_SendData,
 *          LCD_Init, LCD_Clear, LCD_SetCursor, LCD_PrintStr,
 *          LCD_PrintUint, LCD_PrintUint2
 * ============================================================================ */

.syntax unified
.cpu cortex-m4
.fpu softvfp
.thumb

.include "stm32f411_regs.inc"

.extern Delay_Us
.extern Delay_Ms_Blocking

.section .text.i2c1_lcd, "ax", %progbits
.align 2

/* ============================================================================
 * void I2C1_Init(void)
 *   Standard Mode 100 kHz @ PCLK1 = 16 MHz (RM0383 §18.6):
 *     CR2.FREQ = 16 (0x10), CCR = 80 (0x50), TRISE = 17 (0x11)
 * ============================================================================ */
.global I2C1_Init
.type   I2C1_Init, %function
.thumb_func
I2C1_Init:
    ldr     r0, =I2C1_BASE

    /* Assert & release SWRST (bit 15) to recover any stuck BUSY (RM0383 §18.6.1) */
    movs    r1, #I2C_CR1_SWRST
    str     r1, [r0, #I2C_CR1]
    nop
    nop
    nop
    nop
    movs    r1, #0
    str     r1, [r0, #I2C_CR1]          /* Release SWRST, keep PE = 0 */

    /* I2C1_CR2 (+0x04): FREQ[5:0] = 16 MHz (RM0383 §18.6.2) */
    movs    r1, #I2C1_CR2_FREQ_16MHZ
    str     r1, [r0, #I2C_CR2]

    /* I2C1_OAR1 (+0x08): Bit 14 kept at 1 per RM0383 §18.6.3 */
    movs    r1, #(1 << 14)
    str     r1, [r0, #I2C_OAR1]

    /* I2C1_CCR (+0x1C): Standard Mode (F/S=0), CCR = 80 (0x50) (RM0383 §18.6.8) */
    movs    r1, #I2C1_CCR_100KHZ
    str     r1, [r0, #I2C_CCR]

    /* I2C1_TRISE (+0x20): TRISE = 17 (0x11) -> 1000ns/62.5ns + 1 (RM0383 §18.6.9) */
    movs    r1, #I2C1_TRISE_100KHZ
    str     r1, [r0, #I2C_TRISE]

    /* I2C1_CR1 (+0x00): PE = 1 (Enable I2C1 peripheral) */
    movs    r1, #I2C_CR1_PE
    str     r1, [r0, #I2C_CR1]
    dsb
    bx      lr
.size I2C1_Init, .-I2C1_Init

/* ============================================================================
 * uint32_t I2C1_WriteByte(uint8_t data)
 *   r0: payload byte for PCF8574AP @ LCD_I2C_ADDR (0x7E)
 *   Returns r0 = 0 (ACK OK), 1 (Timeout / NACK, recovered without hanging CPU)
 * ============================================================================ */
.global I2C1_WriteByte
.type   I2C1_WriteByte, %function
.thumb_func
I2C1_WriteByte:
    push    {r4-r6, lr}                 /* 8-byte stack alignment */
    ldr     r4, =I2C1_BASE
    uxtb    r5, r0

    /* 1. Wait SR2.BUSY == 0 (bounded timeout guard) */
    ldr     r6, =I2C_TIMEOUT_LOOPS
i2c_wait_busy:
    ldr     r1, [r4, #I2C_SR2]
    tst     r1, #I2C_SR2_BUSY
    beq     i2c_gen_start
    subs    r6, r6, #1
    bne     i2c_wait_busy
    b       i2c_err_reset

    /* 2. Generate START & wait SR1.SB == 1 (RM0383 §18.6.1, §18.6.6) */
i2c_gen_start:
    ldr     r1, [r4, #I2C_CR1]
    orr     r1, r1, #I2C_CR1_START
    str     r1, [r4, #I2C_CR1]

    ldr     r6, =I2C_TIMEOUT_LOOPS
i2c_wait_sb:
    ldr     r1, [r4, #I2C_SR1]
    tst     r1, #I2C_SR1_SB
    bne     i2c_send_addr
    subs    r6, r6, #1
    bne     i2c_wait_sb
    b       i2c_err_reset

    /* 3. Write slave address (0x7E) to DR; wait SR1.ADDR or SR1.AF (NACK) */
i2c_send_addr:
    movs    r1, #LCD_I2C_ADDR
    str     r1, [r4, #I2C_DR]

    ldr     r6, =I2C_TIMEOUT_LOOPS
i2c_wait_addr:
    ldr     r1, [r4, #I2C_SR1]
    tst     r1, #I2C_SR1_ADDR
    bne     i2c_clear_addr
    tst     r1, #I2C_SR1_AF             /* Check NACK */
    bne     i2c_err_nack
    subs    r6, r6, #1
    bne     i2c_wait_addr
    b       i2c_err_stop_reset

    /* 4. Mandatory RM0383 §18.6.6 ADDR clear: read SR1 then SR2 */
i2c_clear_addr:
    ldr     r1, [r4, #I2C_SR1]
    ldr     r1, [r4, #I2C_SR2]

    /* 5. Wait SR1.TXE == 1, then write payload byte to DR */
    ldr     r6, =I2C_TIMEOUT_LOOPS
i2c_wait_txe:
    ldr     r1, [r4, #I2C_SR1]
    tst     r1, #I2C_SR1_TXE
    bne     i2c_put_data
    tst     r1, #I2C_SR1_AF
    bne     i2c_err_nack
    subs    r6, r6, #1
    bne     i2c_wait_txe
    b       i2c_err_stop_reset

i2c_put_data:
    str     r5, [r4, #I2C_DR]

    /* 6. Wait SR1.BTF == 1, then generate STOP */
    ldr     r6, =I2C_TIMEOUT_LOOPS
i2c_wait_btf:
    ldr     r1, [r4, #I2C_SR1]
    tst     r1, #I2C_SR1_BTF
    bne     i2c_gen_stop
    tst     r1, #I2C_SR1_AF
    bne     i2c_err_nack
    subs    r6, r6, #1
    bne     i2c_wait_btf
    b       i2c_err_stop_reset

i2c_gen_stop:
    ldr     r1, [r4, #I2C_CR1]
    orr     r1, r1, #I2C_CR1_STOP
    str     r1, [r4, #I2C_CR1]
    movs    r0, #0                      /* Return 0 = OK */
    pop     {r4-r6, pc}

    /* NACK Recovery: clear SR1.AF, issue STOP, return 1 */
i2c_err_nack:
    ldr     r1, [r4, #I2C_SR1]
    bic     r1, r1, #I2C_SR1_AF
    str     r1, [r4, #I2C_SR1]
    ldr     r1, [r4, #I2C_CR1]
    orr     r1, r1, #I2C_CR1_STOP
    str     r1, [r4, #I2C_CR1]
    movs    r0, #1
    pop     {r4-r6, pc}

    /* Timeout Recovery: issue STOP + SWRST re-init, return 1 */
i2c_err_stop_reset:
    ldr     r1, [r4, #I2C_CR1]
    orr     r1, r1, #I2C_CR1_STOP
    str     r1, [r4, #I2C_CR1]
i2c_err_reset:
    bl      I2C1_Init
    movs    r0, #1
    pop     {r4-r6, pc}
.size I2C1_WriteByte, .-I2C1_WriteByte

/* ============================================================================
 * Internal: void lcd_write_nibble(uint8_t hi_nib, uint8_t rs_bit)
 *   PCF8574AP mapping: P0=RS, P1=RW(0), P2=E, P3=BL(1), P4..P7=D4..D7
 *   Uses 3-byte strobe (EN=0 -> EN=1 -> EN=0) for strict HD44780 t_AS >= 40ns.
 * ============================================================================ */
.type   lcd_write_nibble, %function
.thumb_func
lcd_write_nibble:
    push    {r4, lr}
    and     r4, r0, #0xF0
    orr     r4, r4, r1
    orr     r4, r4, #LCD_BIT_BL         /* P3 = 1 (Backlight ON) */

    /* Setup RS & D4..D7 with E = 0 */
    mov     r0, r4
    bl      I2C1_WriteByte

    /* Pulse E = 1 (> 450 ns) */
    orr     r0, r4, #LCD_BIT_EN
    bl      I2C1_WriteByte
    movs    r0, #2
    bl      Delay_Us

    /* Latch on E falling edge (E = 0) & settle > 37 us */
    mov     r0, r4
    bl      I2C1_WriteByte
    movs    r0, #50
    bl      Delay_Us
    pop     {r4, pc}
.size lcd_write_nibble, .-lcd_write_nibble

/* ============================================================================
 * Internal: void lcd_send_byte(uint8_t val, uint8_t rs_bit)
 * ============================================================================ */
.type   lcd_send_byte, %function
.thumb_func
lcd_send_byte:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1

    and     r0, r4, #0xF0               /* High nibble [7:4] */
    mov     r1, r5
    bl      lcd_write_nibble

    lsls    r0, r4, #4                  /* Low nibble [3:0] -> [7:4] */
    and     r0, r0, #0xF0
    mov     r1, r5
    bl      lcd_write_nibble
    pop     {r4-r6, pc}
.size lcd_send_byte, .-lcd_send_byte

.global LCD_SendCmd
.type   LCD_SendCmd, %function
.thumb_func
LCD_SendCmd:
    movs    r1, #0
    b       lcd_send_byte
.size LCD_SendCmd, .-LCD_SendCmd

.global LCD_SendData
.type   LCD_SendData, %function
.thumb_func
LCD_SendData:
    movs    r1, #LCD_BIT_RS
    b       lcd_send_byte
.size LCD_SendData, .-LCD_SendData

/* ============================================================================
 * void LCD_Init(void) — HD44780 4-bit Power-On Sequence over PCF8574AP
 * ============================================================================ */
.global LCD_Init
.type   LCD_Init, %function
.thumb_func
LCD_Init:
    push    {r4, lr}

    movs    r0, #50                     /* Wait > 40 ms after Vcc */
    bl      Delay_Ms_Blocking

    movs    r0, #0x30                   /* Sync #1 + > 4.1 ms */
    movs    r1, #0
    bl      lcd_write_nibble
    movs    r0, #5
    bl      Delay_Ms_Blocking

    movs    r0, #0x30                   /* Sync #2 + > 100 us */
    movs    r1, #0
    bl      lcd_write_nibble
    movs    r0, #150
    bl      Delay_Us

    movs    r0, #0x30                   /* Sync #3 */
    movs    r1, #0
    bl      lcd_write_nibble
    movs    r0, #150
    bl      Delay_Us

    movs    r0, #0x20                   /* Enter 4-bit interface mode */
    movs    r1, #0
    bl      lcd_write_nibble

    movs    r0, #0x28                   /* 4-bit, 2 lines, 5x8 font */
    bl      LCD_SendCmd
    movs    r0, #0x08                   /* Display OFF */
    bl      LCD_SendCmd
    bl      LCD_Clear                   /* Clear DDRAM + 2 ms settle */
    movs    r0, #0x06                   /* Entry mode: inc, no shift */
    bl      LCD_SendCmd
    movs    r0, #0x0C                   /* Display ON, cursor OFF */
    bl      LCD_SendCmd

    pop     {r4, pc}
.size LCD_Init, .-LCD_Init

/* ============================================================================
 * void LCD_Clear(void)
 * ============================================================================ */
.global LCD_Clear
.type   LCD_Clear, %function
.thumb_func
LCD_Clear:
    push    {r4, lr}
    movs    r0, #0x01
    bl      LCD_SendCmd
    ldr     r0, =2000                   /* Clear command needs > 1.52 ms */
    bl      Delay_Us
    pop     {r4, pc}
.size LCD_Clear, .-LCD_Clear

/* ============================================================================
 * void LCD_SetCursor(uint32_t row, uint32_t col)
 *   r0: row (0 or 1), r1: col (0..15)
 * ============================================================================ */
.global LCD_SetCursor
.type   LCD_SetCursor, %function
.thumb_func
LCD_SetCursor:
    and     r1, r1, #0x0F
    cmp     r0, #0
    beq     lcd_cur_r0
    adds    r1, r1, #0x40               /* Row 1 DDRAM base = 0x40 */
lcd_cur_r0:
    orr     r0, r1, #0x80
    b       LCD_SendCmd
.size LCD_SetCursor, .-LCD_SetCursor

/* ============================================================================
 * void LCD_PrintStr(const char *str)
 * ============================================================================ */
.global LCD_PrintStr
.type   LCD_PrintStr, %function
.thumb_func
LCD_PrintStr:
    push    {r4, lr}
    mov     r4, r0
lcd_str_loop:
    ldrb    r0, [r4], #1
    cmp     r0, #0
    beq     lcd_str_done
    bl      LCD_SendData
    b       lcd_str_loop
lcd_str_done:
    pop     {r4, pc}
.size LCD_PrintStr, .-LCD_PrintStr

/* ============================================================================
 * void LCD_PrintUint(uint32_t val)
 *   Prints variable-width unsigned integer (0..99999) via hardware UDIV/MLS.
 * ============================================================================ */
.global LCD_PrintUint
.type   LCD_PrintUint, %function
.thumb_func
LCD_PrintUint:
    push    {r4-r6, lr}
    sub     sp, sp, #16                 /* 16-byte aligned buffer */
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10

    cmp     r0, #0
    bne     lcd_u_div
    movs    r0, #'0'
    bl      LCD_SendData
    b       lcd_u_done

lcd_u_div:
    udiv    r1, r0, r6                  /* r1 = val / 10 */
    mls     r2, r1, r6, r0              /* r2 = val % 10 */
    adds    r2, r2, #'0'
    strb    r2, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r1
    cmp     r0, #0
    bne     lcd_u_div

lcd_u_emit:
    subs    r5, r5, #1
    ldrb    r0, [r4, r5]
    bl      LCD_SendData
    cmp     r5, #0
    bne     lcd_u_emit

lcd_u_done:
    add     sp, sp, #16
    pop     {r4-r6, pc}
.size LCD_PrintUint, .-LCD_PrintUint

/* ============================================================================
 * void LCD_PrintUint2(uint32_t val)
 *   Prints fixed 2-digit zero-padded decimal (00..99) for clean HUD columns.
 * ============================================================================ */
.global LCD_PrintUint2
.type   LCD_PrintUint2, %function
.thumb_func
LCD_PrintUint2:
    push    {r4-r6, lr}
    cmp     r0, #99
    bls     lcd_u2_ok
    movs    r0, #99
lcd_u2_ok:
    movs    r4, #10
    udiv    r5, r0, r4
    mls     r6, r5, r4, r0
    adds    r0, r5, #'0'
    bl      LCD_SendData
    adds    r0, r6, #'0'
    bl      LCD_SendData
    pop     {r4-r6, pc}
.size LCD_PrintUint2, .-LCD_PrintUint2
