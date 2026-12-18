#include "stm32f4xx.h"
#include <stdint.h>

#ifndef BUZZER_PASSIVE
#define BUZZER_PASSIVE      1U          /* 1 = TIM4 toggle, 0 = Active DC */
#endif

/* 1 = PA2<->PB14 & PA3<->PB13 (PA1=Biru, PA3=Hijau, PA2=Kuning, PA4=Merah) */
#ifndef LED_SWAP_PA2_PA3
#define LED_SWAP_PA2_PA3    1U
#endif

#define I2C_TIMEOUT         1500U
#define UART_BAUD_BRR_115K  0x008BU     /* 16 MHz / (16 * 8.6875) = 115108 bps */
#define LED_ALL_SET_BSRR    0x0000001EUL
#define LED_ALL_RST_BSRR    0x001E0000UL
#define BUZ_SET             (1UL << 5)
#define BUZ_RST             (1UL << 21)
#define BTN_ALL_MASK        0x0000F400UL /* PB10, PB12..PB15 */
#define BTN_START_ID        4U
#define MAX_LEVELS          5U
#define MAX_PAT             6U
#define DEBOUNCE_MS         8U
#define TIMEOUT_MS          5000U
#define LEVEL_PAUSE_MS      2500U       /* Jeda lihat statistik tiap level selesai */
#define LFSR_POLY           0x80200003UL

typedef enum { DIFF_EASY = 0, DIFF_NORMAL, DIFF_HARD, DIFF_IMPOSSIBLE } Diff_t;

typedef enum {
    ST_IDLE = 0, ST_WAIT_RAND, ST_GEN, ST_SHOW,
    ST_WAIT_IN, ST_CHECK, ST_LVL_UP, ST_VICTORY, ST_GAME_OVER
} State_t;

typedef struct { uint16_t arr; uint16_t ms; } SfxStep_t;

/* TIM4 half-period ARR @ 1 MHz: ARR = (500000 / freq_Hz) - 1; 0 = rest */
static const uint16_t color_arr[4] = { 477U, 378U, 318U, 252U }; /* 1047, 1319, 1568, 1976 Hz */

/* Mario Coin: B5 (988 Hz) -> E6 (1319 Hz) */
static const SfxStep_t sfx_coin[] = {
    { 505U, 65U }, { 378U, 190U }
};

/* Happy Wheels Victory: "DA-DA! ... DA-DA-DA!" (synced LED flash) */
static const SfxStep_t sfx_victory[] = {
    { 477U, 110U }, { 0U, 30U },
    { 318U, 230U }, { 0U, 110U },
    { 378U, 95U },  { 0U, 25U },
    { 318U, 95U },  { 0U, 25U },
    { 238U, 420U }
};

/* Lego Yoda Death Scream: sweeping shrill drop 2637 Hz -> 370 Hz */
static const SfxStep_t sfx_yoda[] = {
    { 189U, 70U }, { 225U, 70U }, { 200U, 65U }, { 284U, 85U },
    { 425U, 100U }, { 637U, 120U }, { 955U, 150U }, { 1350U, 230U }
};

static const SfxStep_t sfx_lvl_ok[] = {
    { 477U, 80U }, { 378U, 80U }, { 318U, 170U }
};

static const SfxStep_t sfx_start[] = {
    { 378U, 100U }, { 238U, 180U }
};

#if LED_SWAP_PA2_PA3
static const uint32_t led_pin_map[4] = { (1UL << 1), (1UL << 3), (1UL << 2), (1UL << 4) };
#else
static const uint32_t led_pin_map[4] = { (1UL << 1), (1UL << 2), (1UL << 3), (1UL << 4) };
#endif

static const uint16_t btn_pin_mask[5] = {
    (1U << 12), (1U << 13), (1U << 14), (1U << 15), (1U << 10)
};

/* Difficulty tables: Easy(<=3), Normal(<=4), Hard(<=6), Impossible(<=6 super fast) */
static const uint8_t  diff_len[4][MAX_LEVELS] = {
    { 1U, 2U, 2U, 3U, 3U },             /* Easy: maks 3 kombinasi */
    { 2U, 2U, 3U, 4U, 4U },             /* Normal: maks 4 kombinasi */
    { 2U, 3U, 4U, 5U, 6U },             /* Hard: maks 6 kombinasi */
    { 2U, 3U, 4U, 5U, 6U }              /* Impossible: maks 6 kombinasi sangat cepat */
};
static const uint16_t diff_on_ms[4]  = { 480U, 420U, 360U, 110U };
static const uint16_t diff_off_ms[4] = { 160U, 140U, 120U, 55U  };
static const char *const diff_names[4] = { "EASY", "NORMAL", "HARD", "IMPOSSIBLE" };

static volatile uint32_t ms_tick, st_timer, in_timeout, buz_timer, led_timer, ui_tick;
static volatile uint32_t cand_ts[5], btn_ts_us;
static volatile uint8_t  btn_cnt[5], btn_stable, btn_flag, btn_id;

static const SfxStep_t * volatile sfx_ptr;
static volatile uint8_t  sfx_idx, sfx_len, sfx_sync_led;

static uint8_t  lcd_addr = 0x4EU, lcd_ok;
static uint32_t rt_start_us, rt_us, lfsr = 0xA5C35A3CUL;
static uint32_t game_start_ms, game_total_ms, sum_rt_ms;
static uint16_t guess_cnt;
static State_t  state = ST_IDLE;
static Diff_t   diff = DIFF_EASY;
static uint8_t  st_entry = 1U, sub_step, level = 1U, score, hi_score;
static uint8_t  pat_len, play_i, in_i, last_btn, pat_buf[MAX_PAT];
static int8_t   last_ok = -1, last_col = -1;

/* --- Low-Level Timing & I2C Bus Recovery (RM0383) --- */
static void delay_us(uint32_t us) {
    uint32_t t0 = TIM2->CNT;
    while ((uint32_t)(TIM2->CNT - t0) < us) { }
}

static void i2c_bus_recover(void) {
    GPIOB->OTYPER |= 0x000000C0UL;
    GPIOB->PUPDR  &= ~0x0000F000UL;
    GPIOB->BSRR    = (1UL << 6) | (1UL << 7);
    GPIOB->MODER   = (GPIOB->MODER & ~0x0000F000UL) | 0x00005000UL;
    delay_us(10U);
    for (uint8_t i = 0U; i < 16U; i++) {
        if ((GPIOB->IDR & (1UL << 7)) != 0U) break;
        GPIOB->BSRR = (1UL << 22); delay_us(5U);
        GPIOB->BSRR = (1UL << 6);  delay_us(5U);
    }
    GPIOB->BSRR = (1UL << 23); delay_us(5U);
    GPIOB->BSRR = (1UL << 6);  delay_us(5U);
    GPIOB->BSRR = (1UL << 7);  delay_us(5U);
}

static void hw_init(void) {
    /* Clock: HSI 16 MHz, AHB/APB1/APB2 = /1 (RM0383 6.3) */
    RCC->CR |= RCC_CR_HSION;
    while ((RCC->CR & RCC_CR_HSIRDY) == 0U) { }
    RCC->CFGR = 0U;
    while ((RCC->CFGR & RCC_CFGR_SWS) != 0U) { }
    SystemCoreClock = 16000000UL;

    RCC->AHB1ENR |= RCC_AHB1ENR_GPIOAEN | RCC_AHB1ENR_GPIOBEN; (void)RCC->AHB1ENR;
    RCC->APB1ENR |= RCC_APB1ENR_TIM2EN | RCC_APB1ENR_TIM3EN |
                    RCC_APB1ENR_TIM4EN | RCC_APB1ENR_I2C1EN;   (void)RCC->APB1ENR;
    RCC->APB2ENR |= RCC_APB2ENR_SYSCFGEN | RCC_APB2ENR_USART1EN; (void)RCC->APB2ENR;
    __DSB();

    /* TIM2: 32-bit 1 us free-running */
    TIM2->CR1 = 0U; TIM2->PSC = 15U; TIM2->ARR = 0xFFFFFFFFUL;
    TIM2->EGR = TIM_EGR_UG; TIM2->SR = 0U; TIM2->CR1 = TIM_CR1_CEN;

    /* GPIOA: PA1..PA5 Push-Pull Output | PA9(TX)/PA10(RX) USART1 AF7 (preserves PA13/PA14 SWD) */
    GPIOA->MODER   = (GPIOA->MODER   & ~0x003C0FFCUL) | 0x00280554UL;
    GPIOA->OTYPER &= ~0x0000003EUL;
    GPIOA->OSPEEDR = (GPIOA->OSPEEDR & ~0x003C0FFCUL) | 0x00280554UL;
    GPIOA->PUPDR   = (GPIOA->PUPDR   & ~0x003C0FFCUL) | 0x00100000UL; /* Pull-up on PA10 RX */
    GPIOA->AFR[1]  = (GPIOA->AFR[1]  & ~0x00000FF0UL) | 0x00000770UL; /* PA9/PA10 = AF7 */
    GPIOA->BSRR    = LED_ALL_RST_BSRR | BUZ_RST;

    /* USART1: 115200 bps 8N1 @ PCLK2 = 16 MHz (PA9=TX->USB-TTL RX, PA10=RX<-USB-TTL TX) */
    USART1->CR1 = 0U;
    USART1->BRR = UART_BAUD_BRR_115K;
    USART1->CR1 = USART_CR1_UE | USART_CR1_TE | USART_CR1_RE;

    i2c_bus_recover();

    /* GPIOB: PB6/PB7 AF4 Open-Drain (I2C1), PB10 & PB12..15 Input Pull-Up */
    GPIOB->MODER   = (GPIOB->MODER   & ~0xFF30F000UL) | 0x0000A000UL;
    GPIOB->OTYPER |=  0x000000C0UL;
    GPIOB->OSPEEDR = (GPIOB->OSPEEDR & ~0x0000F000UL) | 0x0000A000UL;
    GPIOB->PUPDR   = (GPIOB->PUPDR   & ~0xFF30F000UL) | 0x55100000UL;
    GPIOB->AFR[0]  = (GPIOB->AFR[0]  & ~0xFF000000UL) | 0x44000000UL;

    /* TIM3: 16-bit 1 ms IRQ | TIM4: Buzzer */
    TIM3->CR1 = 0U; TIM3->PSC = 15U; TIM3->ARR = 999U;
    TIM3->EGR = TIM_EGR_UG; TIM3->SR = 0U;
    TIM3->DIER = TIM_DIER_UIE; TIM3->CR1 = TIM_CR1_URS | TIM_CR1_CEN;

#if BUZZER_PASSIVE
    TIM4->CR1 = 0U; TIM4->PSC = 15U; TIM4->ARR = 477U;
    TIM4->EGR = TIM_EGR_UG; TIM4->SR = 0U; TIM4->DIER = TIM_DIER_UIE;
#endif

    /* SYSCFG & EXTI10 (PB10) + EXTI12..15 (PB12..15) Falling-Edge */
    SYSCFG->EXTICR[2] = (SYSCFG->EXTICR[2] & ~0x00000F00UL) | 0x00000100UL;
    SYSCFG->EXTICR[3] = (SYSCFG->EXTICR[3] & ~0x0000FFFFUL) | 0x00001111UL;
    EXTI->RTSR &= ~BTN_ALL_MASK;
    EXTI->FTSR |=  BTN_ALL_MASK;
    EXTI->PR    =  BTN_ALL_MASK;
    EXTI->IMR  |=  BTN_ALL_MASK;

    NVIC_SetPriority(TIM3_IRQn, 1U);      NVIC_EnableIRQ(TIM3_IRQn);
    NVIC_SetPriority(EXTI15_10_IRQn, 2U); NVIC_EnableIRQ(EXTI15_10_IRQn);
#if BUZZER_PASSIVE
    NVIC_SetPriority(TIM4_IRQn, 3U);      NVIC_EnableIRQ(TIM4_IRQn);
#endif
    __DSB(); __ISB(); __enable_irq();
}

/* --- LED & Non-Blocking Buzzer Sequencer --- */
static inline void led_set(uint8_t c) { GPIOA->BSRR = LED_ALL_RST_BSRR | led_pin_map[c & 3U]; }
static inline void led_all(void)      { GPIOA->BSRR = LED_ALL_SET_BSRR; }
static inline void led_red(void)      { GPIOA->BSRR = LED_ALL_RST_BSRR | (1UL << 4); }
static inline void led_off(void)      { GPIOA->BSRR = LED_ALL_RST_BSRR; }

static void buzzer_tone(uint16_t arr, uint16_t ms) {
    buz_timer = 0U;
    if (arr == 0U) {
#if BUZZER_PASSIVE
        TIM4->CR1 = 0U; TIM4->SR = 0U;
#endif
        GPIOA->BSRR = BUZ_RST;
    } else {
#if BUZZER_PASSIVE
        TIM4->CR1 = TIM_CR1_URS;
        TIM4->ARR = arr;
        TIM4->CNT = 0U;
        TIM4->EGR = TIM_EGR_UG;
        TIM4->SR  = 0U;
        TIM4->CR1 = TIM_CR1_URS | TIM_CR1_CEN;
#else
        GPIOA->BSRR = BUZ_SET;
#endif
    }
    buz_timer = ms;
}

static void sfx_stop(void) {
    __disable_irq();
    sfx_ptr = 0; sfx_len = 0U; sfx_idx = 0U; sfx_sync_led = 0U; buz_timer = 0U;
    __enable_irq();
#if BUZZER_PASSIVE
    TIM4->CR1 = 0U; TIM4->SR = 0U;
#endif
    GPIOA->BSRR = BUZ_RST;
}

static void sfx_play(const SfxStep_t *seq, uint8_t len, uint8_t sync_led) {
    __disable_irq();
    sfx_ptr = seq; sfx_len = len; sfx_idx = 1U; sfx_sync_led = sync_led;
    if (sync_led) { GPIOA->BSRR = (seq[0].arr != 0U) ? LED_ALL_SET_BSRR : LED_ALL_RST_BSRR; }
    buzzer_tone(seq[0].arr, seq[0].ms);
    __enable_irq();
}

static void buzzer_color(uint8_t c, uint16_t ms) {
    __disable_irq();
    sfx_ptr = 0; sfx_len = 0U; sfx_sync_led = 0U;
    buzzer_tone(color_arr[c & 3U], ms);
    __enable_irq();
}

/* --- Compact Formatting & USART1 Telemetry --- */
static uint8_t put_u32(char *dst, uint32_t v, uint8_t pad2) {
    char t[10]; uint8_t n = 0U;
    if (pad2) { if (v > 99U) v = 99U; dst[0] = (char)('0' + v/10U); dst[1] = (char)('0' + v%10U); return 2U; }
    do { t[n++] = (char)('0' + (v % 10U)); v /= 10U; } while (v > 0U);
    for (uint8_t i = 0U; i < n; i++) dst[i] = t[n - 1U - i];
    return n;
}

static void uart_putc(char c) {
    for (uint32_t g = 5000U; (USART1->SR & USART_SR_TXE) == 0U && g > 0U; g--) { }
    USART1->DR = (uint8_t)c;
}

static void uart_puts(const char *s) { while (*s) uart_putc(*s++); }

static void uart_put_u32(uint32_t v) {
    char b[12]; uint8_t n = put_u32(b, v, 0U); b[n] = '\0'; uart_puts(b);
}

static void uart_put_i32(int32_t v) {
    if (v < 0) { uart_putc('-'); uart_put_u32((uint32_t)(-v)); }
    else       { uart_put_u32((uint32_t)v); }
}

static uint32_t get_total_ms(void) {
    if (state == ST_IDLE) return 0U;
    if (state == ST_VICTORY || state == ST_GAME_OVER) return game_total_ms;
    return (uint32_t)(ms_tick - game_start_ms);
}

static void uart_emit(const char *ev_tag, uint32_t rem_ms) {
    static const char *const st_names[9] = {
        "SELECT", "START", "GEN", "SHOW", "WAIT", "CHECK", "LVL_OK", "VICTORY", "GAMEOVER"
    };
    uint32_t avg = (guess_cnt > 0U) ? (sum_rt_ms / guess_cnt) : 0U;
    uint32_t last_ms = rt_us / 1000U;
    if (last_ms > TIMEOUT_MS) last_ms = TIMEOUT_MS;

    uart_puts("{\"ev\":\"");     uart_puts(ev_tag);
    uart_puts("\",\"st\":\"");   uart_puts(st_names[(uint8_t)state]);
    uart_puts("\",\"diff\":");   uart_put_u32((uint32_t)diff);
    uart_puts(",\"dname\":\"");  uart_puts(diff_names[(uint8_t)diff]);
    uart_puts("\",\"lvl\":");    uart_put_u32(level);
    uart_puts(",\"maxl\":");     uart_put_u32(MAX_LEVELS);
    uart_puts(",\"step\":");     uart_put_u32(in_i);
    uart_puts(",\"pat\":");      uart_put_u32(pat_len);
    uart_puts(",\"col\":");      uart_put_i32((int32_t)last_col);
    uart_puts(",\"ok\":");       uart_put_i32((int32_t)last_ok);
    uart_puts(",\"rt\":");       uart_put_u32(last_ms);
    uart_puts(",\"avg\":");      uart_put_u32(avg);
    uart_puts(",\"tot\":");      uart_put_u32(get_total_ms());
    uart_puts(",\"rem\":");      uart_put_u32(rem_ms);
    uart_puts(",\"scr\":");      uart_put_u32(score);
    uart_puts(",\"hi\":");       uart_put_u32(hi_score);
    uart_puts("}\n");
}

/* --- I2C1 (100 kHz, Fail-Fast Timeout-Guarded) & HD44780 4-Bit LCD --- */
static void i2c1_init(void) {
    I2C1->CR1 = I2C_CR1_SWRST; delay_us(5U); I2C1->CR1 = 0U;
    I2C1->CR2 = 16U; I2C1->OAR1 = (1U << 14);
    I2C1->CCR = 0x50U; I2C1->TRISE = 0x11U;
    I2C1->CR1 = I2C_CR1_PE;
}

static void i2c_wait_stop(void) {
    for (uint32_t g = 800U; (I2C1->CR1 & I2C_CR1_STOP) != 0U && g > 0U; g--) { }
}

static uint8_t i2c_wait_sr1(uint32_t flag) {
    for (uint32_t g = I2C_TIMEOUT; g > 0U; g--) {
        uint32_t sr = I2C1->SR1;
        if ((sr & flag) != 0U) return 0U;
        if ((sr & I2C_SR1_AF) != 0U) {
            I2C1->SR1 &= ~I2C_SR1_AF; I2C1->CR1 |= I2C_CR1_STOP; i2c_wait_stop();
            return 1U;
        }
    }
    I2C1->CR1 |= I2C_CR1_STOP; i2c1_init();
    lcd_ok = 0U;
    return 1U;
}

static uint8_t i2c1_write(uint8_t data) {
    for (uint32_t g = I2C_TIMEOUT; (I2C1->SR2 & I2C_SR2_BUSY) != 0U; g--) {
        if (g == 1U) { i2c1_init(); lcd_ok = 0U; return 1U; }
    }
    I2C1->CR1 |= I2C_CR1_START;
    if (i2c_wait_sr1(I2C_SR1_SB)) return 1U;
    I2C1->DR = lcd_addr;
    if (i2c_wait_sr1(I2C_SR1_ADDR)) return 1U;
    (void)I2C1->SR1; (void)I2C1->SR2;
    if (i2c_wait_sr1(I2C_SR1_TXE)) return 1U;
    I2C1->DR = data;
    if (i2c_wait_sr1(I2C_SR1_BTF)) return 1U;
    I2C1->CR1 |= I2C_CR1_STOP; i2c_wait_stop();
    return 0U;
}

static uint8_t i2c1_probe(uint8_t addr8) { lcd_addr = addr8; return (i2c1_write(0x08U) == 0U) ? 1U : 0U; }

static uint8_t lcd_nib(uint8_t nib, uint8_t rs) {
    uint8_t v = (uint8_t)((nib & 0xF0U) | rs | 0x08U);
    if (i2c1_write(v)) return 1U;
    if (i2c1_write((uint8_t)(v | 0x04U))) return 1U;
    delay_us(1U);
    if (i2c1_write(v)) return 1U;
    return 0U;
}

static uint8_t lcd_byte(uint8_t b, uint8_t rs) {
    if (lcd_nib(b & 0xF0U, rs)) return 1U;
    return lcd_nib((uint8_t)(b << 4), rs);
}

static void lcd_detect_addr(void) {
    if (i2c1_probe(0x4EU)) { lcd_addr = 0x4EU; lcd_ok = 1U; return; }
    if (i2c1_probe(0x7EU)) { lcd_addr = 0x7EU; lcd_ok = 1U; return; }
    for (uint8_t a = 0x20U; a <= 0x27U; a++) {
        if (i2c1_probe((uint8_t)(a << 1))) { lcd_addr = (uint8_t)(a << 1); lcd_ok = 1U; return; }
    }
    for (uint8_t a = 0x38U; a <= 0x3FU; a++) {
        if (i2c1_probe((uint8_t)(a << 1))) { lcd_addr = (uint8_t)(a << 1); lcd_ok = 1U; return; }
    }
    lcd_ok = 0U;
}

static void lcd_init(void) {
    delay_us(45000U);
    lcd_detect_addr();
    if (!lcd_ok) return;
    (void)i2c1_write(0x08U); delay_us(15000U);
    (void)lcd_nib(0x30U, 0U); delay_us(5000U);
    (void)lcd_nib(0x30U, 0U); delay_us(200U);
    (void)lcd_nib(0x30U, 0U); delay_us(200U);
    (void)lcd_nib(0x20U, 0U);
    (void)lcd_byte(0x28U, 0U);
    (void)lcd_byte(0x08U, 0U);
    (void)lcd_byte(0x01U, 0U); delay_us(4000U);
    (void)lcd_byte(0x06U, 0U);
    (void)lcd_byte(0x0CU, 0U);
}

static void lcd_row(uint8_t r, const char *s) {
    if (!lcd_ok) return;
    if (lcd_byte((uint8_t)(0x80U | (r ? 0x40U : 0x00U)), 0U)) { lcd_ok = 0U; return; }
    for (uint8_t i = 0U; i < 16U; i++) {
        if (lcd_byte((uint8_t)(*s ? *s++ : ' '), 1U)) { lcd_ok = 0U; return; }
    }
}

static void lcd_show_hdr(const char *tag) {
    static const char *const short_d[4] = { "ESY", "NRM", "HRD", "IMP" };
    char buf[17]; uint8_t p = 0U;
    const char *d = short_d[(uint8_t)diff];
    while (*d) buf[p++] = *d++;
    buf[p++] = ' '; buf[p++] = 'L';
    buf[p++] = (char)('0' + level); buf[p++] = '/'; buf[p++] = (char)('0' + MAX_LEVELS);
    buf[p++] = ' ';
    while (*tag && p < 16U) buf[p++] = *tag++;
    buf[p] = '\0';
    lcd_row(0U, buf);
}

static void lcd_show_bar(uint8_t ok_flag, uint32_t ms) {
    char buf[17]; uint8_t p = 0U;
    buf[p++] = '[';
    for (uint8_t i = 0U; i < 6U; i++) {
        buf[p++] = (i < pat_len) ? ((i < in_i) ? '#' : '-') : ' ';
    }
    buf[p++] = ']'; buf[p++] = ' ';
    if (ok_flag == 1U) {
        buf[p++] = 'O'; buf[p++] = 'K'; buf[p++] = ' ';
        if (ms > 9999U) ms = 9999U;
        p = (uint8_t)(p + put_u32(&buf[p], ms, 0U));
        if (p <= 15U) buf[p++] = 'm';
    } else {
        const char *t = "GO!";
        while (*t) buf[p++] = *t++;
    }
    buf[p] = '\0';
    lcd_row(1U, buf);
}

static void lcd_show_total(const char *title, uint32_t tot_ms) {
    char buf[17]; uint8_t p = 0U;
    uint32_t s = tot_ms / 1000U, d = (tot_ms % 1000U) / 100U;
    lcd_row(0U, title);
    const char *pre = "TOT:";
    while (*pre) buf[p++] = *pre++;
    p = (uint8_t)(p + put_u32(&buf[p], s, 0U));
    buf[p++] = '.'; buf[p++] = (char)('0' + d); buf[p++] = 's';
    buf[p++] = ' '; buf[p++] = 'L';
    buf[p++] = (char)('0' + level); buf[p++] = '/'; buf[p++] = (char)('0' + MAX_LEVELS);
    buf[p] = '\0';
    lcd_row(1U, buf);
}

/* --- Interrupt Service Routines (< 3 us) --- */
void EXTI15_10_IRQHandler(void) {
    uint32_t ts = TIM2->CNT, pr = EXTI->PR & BTN_ALL_MASK;
    if (pr != 0U) {
        EXTI->PR = pr;
        for (uint8_t k = 0U; k < 5U; k++) {
            if ((pr & btn_pin_mask[k]) != 0U) cand_ts[k] = ts;
        }
    }
    __DSB();
}

void TIM3_IRQHandler(void) {
    if ((TIM3->SR & TIM_SR_UIF) == 0U) return;
    TIM3->SR = 0U;
    ms_tick++;
    if (st_timer > 0U) st_timer--;
    if (in_timeout > 0U) in_timeout--;
    if (ui_tick > 0U) ui_tick--;
    if (led_timer > 0U && --led_timer == 0U) GPIOA->BSRR = LED_ALL_RST_BSRR;

    if (buz_timer > 0U && --buz_timer == 0U) {
        if (sfx_ptr != 0 && sfx_idx < sfx_len) {
            SfxStep_t nxt = sfx_ptr[sfx_idx++];
            if (sfx_sync_led) {
                GPIOA->BSRR = (nxt.arr != 0U) ? LED_ALL_SET_BSRR : LED_ALL_RST_BSRR;
            }
            buzzer_tone(nxt.arr, nxt.ms);
        } else {
            sfx_ptr = 0; sfx_len = 0U;
            if (sfx_sync_led) { GPIOA->BSRR = LED_ALL_RST_BSRR; sfx_sync_led = 0U; }
#if BUZZER_PASSIVE
            TIM4->CR1 = 0U; TIM4->SR = 0U;
#endif
            GPIOA->BSRR = BUZ_RST;
        }
    }

    uint32_t idr = GPIOB->IDR;
    for (uint8_t k = 0U; k < 5U; k++) {
        uint8_t pressed = ((idr & btn_pin_mask[k]) == 0U) ? 1U : 0U;
        uint8_t was     = (uint8_t)((btn_stable >> k) & 1U);
        if (pressed != was) {
            if (++btn_cnt[k] >= DEBOUNCE_MS) {
                btn_cnt[k] = 0U;
                if (pressed) {
                    btn_stable |= (uint8_t)(1U << k);
                    btn_id    = k;
                    btn_ts_us = cand_ts[k] ? cand_ts[k] : TIM2->CNT;
                    cand_ts[k] = 0U;
                    btn_flag  = 1U;
                } else {
                    btn_stable &= (uint8_t)~(1U << k);
                }
            }
        } else {
            btn_cnt[k] = 0U;
        }
    }
    __DSB();
}

#if BUZZER_PASSIVE
void TIM4_IRQHandler(void) {
    if ((TIM4->SR & TIM_SR_UIF) != 0U) {
        TIM4->SR = 0U;
        __disable_irq();
        if ((TIM4->CR1 & TIM_CR1_CEN) != 0U) {
            GPIOA->BSRR = (GPIOA->ODR & BUZ_SET) ? BUZ_RST : BUZ_SET;
        }
        __enable_irq();
    }
    __DSB();
}
#endif

/* --- FSM Support & PRNG --- */
static void go_state(State_t next) { state = next; st_entry = 1U; sub_step = 0U; }

static void set_u32(volatile uint32_t *p, uint32_t v) {
    __disable_irq(); *p = v; __enable_irq();
}

static uint8_t pop_btn(uint8_t *id, uint32_t *ts) {
    uint8_t ok;
    __disable_irq();
    ok = btn_flag;
    if (ok) { btn_flag = 0U; *id = btn_id; *ts = btn_ts_us; }
    __enable_irq();
    if (!ok && (USART1->SR & USART_SR_RXNE) != 0U) {
        char ch = (char)USART1->DR;
        if (ch >= '1' && ch <= '4') { *id = (uint8_t)(ch - '1'); *ts = TIM2->CNT; return 1U; }
        if (ch == 'r' || ch == 'R' || ch == 's' || ch == 'S') { *id = BTN_START_ID; *ts = TIM2->CNT; return 1U; }
    }
    return ok;
}

static uint32_t lfsr_next(void) {
    uint32_t x = lfsr ^ (TIM2->CNT * 0x9E3779B1UL);
    if (x == 0U) x = 0xA5C35A3CUL;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    x = (x >> 1) ^ ((x & 1U) ? LFSR_POLY : 0U);
    return (lfsr = x ? x : 0xA5C35A3CUL);
}

static void start_game_with_diff(Diff_t d, uint32_t ts) {
    diff = d;
    lfsr ^= ts ^ (TIM2->CNT << 11) ^ (ms_tick * 0x45D9F3BUL);
    for (uint8_t w = 0U; w < 4U; w++) (void)lfsr_next();
    level = 1U; score = 0U; pat_len = 0U; in_i = 0U;
    sum_rt_ms = 0U; guess_cnt = 0U; rt_us = 0U; last_ok = -1; last_col = -1;
    game_start_ms = ms_tick; game_total_ms = 0U;
    set_u32(&led_timer, 0U); led_all();
    sfx_play(sfx_start, 2U, 0U);
    lcd_show_hdr("START!");
    lcd_row(1U, diff_names[(uint8_t)diff]);
    set_u32(&st_timer, 550U);
    go_state(ST_WAIT_RAND);
    uart_emit("START", 0U);
}

static void reset_to_idle(void) {
    set_u32(&st_timer, 0U); set_u32(&in_timeout, 0U); set_u32(&led_timer, 0U);
    led_off(); sfx_stop();
    level = 1U; score = 0U; pat_len = 0U; play_i = 0U; in_i = 0U;
    last_ok = -1; last_col = -1;
    go_state(ST_IDLE);
}

static void fail_game(const char *lcd_title, const char *ev_tag) {
    game_total_ms = (uint32_t)(ms_tick - game_start_ms);
    last_ok = 0;
    set_u32(&led_timer, 0U); led_red();
    sfx_play(sfx_yoda, (uint8_t)(sizeof(sfx_yoda) / sizeof(sfx_yoda[0])), 0U);
    lcd_show_total(lcd_title, game_total_ms);
    go_state(ST_GAME_OVER);
    uart_emit(ev_tag, 0U);
}

/* --- Main 9-State Non-Blocking FSM --- */
int main(void) {
    hw_init(); i2c1_init(); lcd_init();
    go_state(ST_IDLE);

    for (;;) {
        uint8_t ev = 0U; uint32_t ts = 0U;
        switch (state) {
        case ST_IDLE:
            if (st_entry) {
                st_entry = 0U; sub_step = 0U; sfx_stop();
                __disable_irq(); btn_flag = 0U; __enable_irq();
                lcd_row(0U, "DIFF: B=E G=N");
                lcd_row(1U, "Y=HRD R=IMP PB10");
                set_u32(&st_timer, 0U);
                uart_emit("MENU", 0U);
            } else if (pop_btn(&ev, &ts)) {
                if (ev < 4U) start_game_with_diff((Diff_t)ev, ts);
                else         start_game_with_diff(diff, ts);
            } else if (st_timer == 0U) {
                /* Attract LED scan: cycle Biru -> Hijau -> Kuning -> Merah */
                led_set(sub_step & 3U);
                sub_step = (uint8_t)((sub_step + 1U) & 3U);
                set_u32(&st_timer, 260U);
            }
            break;

        case ST_WAIT_RAND:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (sub_step == 0U && st_timer == 0U) {
                led_off();
                lcd_show_hdr("READY!");
                set_u32(&st_timer, 350U); sub_step = 1U;
            } else if (sub_step == 1U && st_timer == 0U) {
                (void)lfsr_next();
                go_state(ST_GEN);
            }
            break;

        case ST_GEN: {
            pat_len = diff_len[(uint8_t)diff][level - 1U];
            for (uint8_t i = 0U; i < pat_len; i++) {
                uint8_t c = (uint8_t)((lfsr_next() >> 16) & 3U);
                if (i >= 2U && c == pat_buf[i - 1U] && c == pat_buf[i - 2U]) {
                    c = (uint8_t)((c + 1U + (uint8_t)(lfsr_next() & 1U)) & 3U);
                }
                pat_buf[i] = c;
            }
            play_i = 0U; in_i = 0U; last_ok = -1; last_col = -1;
            lcd_show_hdr("WATCH");
            lcd_show_bar(0U, 0U);
            go_state(ST_SHOW);
            uart_emit("GEN", 0U);
            break;
        }

        case ST_SHOW:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (sub_step == 0U) {
                uint8_t c = pat_buf[play_i];
                uint16_t on_ms = diff_on_ms[(uint8_t)diff];
                led_set(c); buzzer_color(c, on_ms);
                last_col = (int8_t)c;
                uart_emit("SHOW", 0U);
                set_u32(&st_timer, on_ms); sub_step = 1U;
            } else if (sub_step == 1U && st_timer == 0U) {
                led_off();
                last_col = -1;
                set_u32(&st_timer, diff_off_ms[(uint8_t)diff]); sub_step = 2U;
            } else if (sub_step == 2U && st_timer == 0U) {
                if (++play_i < pat_len) { sub_step = 0U; break; }
                in_i = 0U; __disable_irq(); btn_flag = 0U; __enable_irq();
                lcd_show_hdr("TURN");
                lcd_show_bar(0U, 0U);
                set_u32(&in_timeout, TIMEOUT_MS);
                set_u32(&ui_tick, 120U);
                rt_start_us = TIM2->CNT;
                go_state(ST_WAIT_IN);
                uart_emit("TURN", TIMEOUT_MS);
            }
            break;

        case ST_WAIT_IN:
            if (in_timeout == 0U) {
                last_col = -1; rt_us = TIMEOUT_MS * 1000U;
                fail_game("TIME OUT! KALAH", "TIMEOUT");
                break;
            }
            if (pop_btn(&ev, &ts)) {
                if (ev == BTN_START_ID) { reset_to_idle(); break; }
                lfsr ^= ts;
                last_btn = ev;
                last_col = (int8_t)ev;
                rt_us = (uint32_t)(ts - rt_start_us);
                led_set(last_btn); set_u32(&led_timer, 90U);
                go_state(ST_CHECK);
            } else if (ui_tick == 0U) {
                set_u32(&ui_tick, 150U);
                uart_emit("TICK", in_timeout);
            }
            break;

        case ST_CHECK: {
            uint32_t rt_ms = rt_us / 1000U;
            if (rt_ms > TIMEOUT_MS) rt_ms = TIMEOUT_MS;
            if (last_btn != pat_buf[in_i]) {
                fail_game("SALAH! KALAH", "WRONG");
                break;
            }
            /* Iterasi benar: Suara Coin Mario + catat kecepatan */
            last_ok = 1;
            sum_rt_ms += rt_ms;
            guess_cnt++;
            in_i++;
            sfx_play(sfx_coin, (uint8_t)(sizeof(sfx_coin) / sizeof(sfx_coin[0])), 0U);

            if (in_i < pat_len) {
                lcd_show_hdr("BENAR!");
                lcd_show_bar(1U, rt_ms);
                set_u32(&in_timeout, TIMEOUT_MS);
                set_u32(&ui_tick, 150U);
                rt_start_us = TIM2->CNT;
                go_state(ST_WAIT_IN);
                uart_emit("HIT_OK", TIMEOUT_MS);
            } else if (level < MAX_LEVELS) {
                /* Selesai 1 level (belum level 5): jeda lihat stat 2.5 detik */
                score = level; if (score > hi_score) hi_score = score;
                led_all(); set_u32(&led_timer, 280U);
                sfx_play(sfx_lvl_ok, (uint8_t)(sizeof(sfx_lvl_ok) / sizeof(sfx_lvl_ok[0])), 0U);
                lcd_show_hdr("CLEAR!");
                lcd_show_bar(1U, rt_ms);
                set_u32(&st_timer, LEVEL_PAUSE_MS);
                go_state(ST_LVL_UP);
                uart_emit("LVL_CLEAR", 0U);
            } else {
                /* 5 level berturut-turut berhasil: MENANG + Happy Wheels Victory! */
                game_total_ms = (uint32_t)(ms_tick - game_start_ms);
                score = MAX_LEVELS; if (score > hi_score) hi_score = score;
                sfx_play(sfx_victory, (uint8_t)(sizeof(sfx_victory) / sizeof(sfx_victory[0])), 1U);
                lcd_show_total("MENANG! VICTORY", game_total_ms);
                go_state(ST_VICTORY);
                uart_emit("VICTORY", 0U);
            }
            break;
        }

        case ST_LVL_UP:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (st_timer == 0U) {
                led_off();
                level++;
                go_state(ST_GEN);
            } else if (ui_tick == 0U) {
                set_u32(&ui_tick, 200U);
                uart_emit("LVL_WAIT", st_timer);
            }
            break;

        case ST_VICTORY:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            break;

        case ST_GAME_OVER:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            break;
        }
    }
}
