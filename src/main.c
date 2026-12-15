#include "stm32f4xx.h"
#include <stdint.h>

#ifndef BUZZER_PASSIVE
#define BUZZER_PASSIVE      1U          /* 1 = TIM4 toggle, 0 = Active DC */
#endif

/* 1 = PA2<->PB14 & PA3<->PB13 (per Tabel 3.3: PA2=Kuning, PA3=Hijau vs PB13=Hijau, PB14=Kuning) */
#ifndef LED_SWAP_PA2_PA3
#define LED_SWAP_PA2_PA3    1U
#endif

#define I2C_TIMEOUT         1500U       /* <0.4 ms fail-fast guard @ 16 MHz */
#define LED_ALL_SET_BSRR    0x0000001EUL /* PA1..PA4 HIGH */
#define LED_ALL_RST_BSRR    0x001E0000UL /* PA1..PA4 LOW  */
#define BUZ_SET             (1UL << 5)
#define BUZ_RST             (1UL << 21)
#define BTN_ALL_MASK        0x0000F400UL /* PB10, PB12..PB15 */
#define BTN_START_ID        4U
#define MAX_PAT             32U
#define DEBOUNCE_MS         8U          /* Per-pin 8 ms non-blocking debounce */
#define TIMEOUT_MS          5000U
#define LFSR_POLY           0x80200003UL

enum {
    TONE_C0 = 0, TONE_C1, TONE_C2, TONE_C3,
    TONE_OK, TONE_HI, TONE_ERR, TONE_ERR_HI
};

typedef enum {
    ST_IDLE, ST_WAIT_RAND, ST_GEN, ST_SHOW,
    ST_WAIT_IN, ST_CHECK, ST_LVL_UP, ST_GAME_OVER
} State_t;

#if BUZZER_PASSIVE
/* TIM4 half-period ARR @ 1 MHz (piezo-bright 1..3.1 kHz):
 * 1047, 1319, 1568, 1976, 2093, 2637, 2703, 3106 Hz */
static const uint16_t tone_arr[8] = {
    477U, 378U, 318U, 252U, 238U, 189U, 184U, 160U
};
#endif

#if LED_SWAP_PA2_PA3
static const uint32_t led_pin_map[4] = {
    (1UL << 1), (1UL << 3), (1UL << 2), (1UL << 4)
};
#else
static const uint32_t led_pin_map[4] = {
    (1UL << 1), (1UL << 2), (1UL << 3), (1UL << 4)
};
#endif

/* Channels 0..3 = PB12..PB15, Channel 4 = PB10 (Start/Reset) */
static const uint16_t btn_pin_mask[5] = {
    (1U << 12), (1U << 13), (1U << 14), (1U << 15), (1U << 10)
};

static volatile uint32_t ms_tick, st_timer, in_timeout, buz_timer, led_timer;
static volatile uint32_t cand_ts[5], btn_ts_us;
static volatile uint8_t  btn_cnt[5], btn_stable, btn_flag, btn_id;

static uint8_t  lcd_addr = 0x4EU, lcd_ok;
static uint32_t rt_start_us, rt_us, lfsr = 0xA5C35A3CUL;
static State_t  state = ST_IDLE;
static uint8_t  st_entry = 1U, sub_step, level = 1U, score, hi_score;
static uint8_t  pat_len, play_i, in_i, last_btn, pat_buf[MAX_PAT];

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
    RCC->APB2ENR |= RCC_APB2ENR_SYSCFGEN;                      (void)RCC->APB2ENR;
    __DSB();

    /* TIM2: 32-bit 1 us free-running */
    TIM2->CR1 = 0U; TIM2->PSC = 15U; TIM2->ARR = 0xFFFFFFFFUL;
    TIM2->EGR = TIM_EGR_UG; TIM2->SR = 0U; TIM2->CR1 = TIM_CR1_CEN;

    /* GPIOA: PA1..PA5 Push-Pull Output (RMW preserves PA13/PA14 SWD) */
    GPIOA->MODER   = (GPIOA->MODER   & ~0x00000FFCUL) | 0x00000554UL;
    GPIOA->OTYPER &= ~0x0000003EUL;
    GPIOA->OSPEEDR = (GPIOA->OSPEEDR & ~0x00000FFCUL) | 0x00000554UL;
    GPIOA->PUPDR  &= ~0x00000FFCUL;
    GPIOA->BSRR    = LED_ALL_RST_BSRR | BUZ_RST;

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

/* --- LED & Buzzer Helpers --- */
static inline void led_set(uint8_t c) { GPIOA->BSRR = LED_ALL_RST_BSRR | led_pin_map[c & 3U]; }
static inline void led_all(void)      { GPIOA->BSRR = LED_ALL_SET_BSRR; }
static inline void led_red(void)      { GPIOA->BSRR = LED_ALL_RST_BSRR | (1UL << 4); }
static inline void led_off(void)      { GPIOA->BSRR = LED_ALL_RST_BSRR; }

static void buzzer_play(uint8_t id, uint32_t ms) {
    buz_timer = 0U;
#if BUZZER_PASSIVE
    if (id > TONE_ERR_HI) id = TONE_ERR_HI;
    TIM4->CR1 = TIM_CR1_URS;
    TIM4->ARR = tone_arr[id];
    TIM4->CNT = 0U;
    TIM4->EGR = TIM_EGR_UG;
    TIM4->SR  = 0U;
    TIM4->CR1 = TIM_CR1_URS | TIM_CR1_CEN;
#else
    (void)id; GPIOA->BSRR = BUZ_SET;
#endif
    buz_timer = ms;
}

static void buzzer_stop(void) {
    buz_timer = 0U;
#if BUZZER_PASSIVE
    TIM4->CR1 = 0U; TIM4->SR = 0U;
#endif
    GPIOA->BSRR = BUZ_RST;
}

/* --- I2C1 (100 kHz, Fail-Fast Timeout-Guarded) & HD44780 4-Bit LCD --- */
static void i2c1_init(void) {
    I2C1->CR1 = I2C_CR1_SWRST; delay_us(5U); I2C1->CR1 = 0U;
    I2C1->CR2 = 16U; I2C1->OAR1 = (1U << 14);
    I2C1->CCR = 0x50U; I2C1->TRISE = 0x11U;     /* 100 kHz @ 16 MHz */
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
    lcd_ok = 0U;                                /* Disable slow retries on dead bus */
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

static uint8_t i2c1_probe(uint8_t addr8) {
    lcd_addr = addr8;
    return (i2c1_write(0x08U) == 0U) ? 1U : 0U;
}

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
    if (i2c1_probe(0x4EU)) { lcd_addr = 0x4EU; lcd_ok = 1U; return; } /* 0x27 */
    if (i2c1_probe(0x7EU)) { lcd_addr = 0x7EU; lcd_ok = 1U; return; } /* 0x3F */
    for (uint8_t a = 0x20U; a <= 0x27U; a++) {
        if (i2c1_probe((uint8_t)(a << 1))) { lcd_addr = (uint8_t)(a << 1); lcd_ok = 1U; return; }
    }
    for (uint8_t a = 0x38U; a <= 0x3FU; a++) {
        if (i2c1_probe((uint8_t)(a << 1))) { lcd_addr = (uint8_t)(a << 1); lcd_ok = 1U; return; }
    }
    lcd_ok = 0U;
}

static void lcd_init(void) {
    delay_us(45000U);                           /* >40 ms HD44780 power settle */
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

/* --- Compact Integer Formatter (Zero stdio bloat, guaranteed <= 16 cols) --- */
static uint8_t put_u32(char *dst, uint32_t v, uint8_t pad2) {
    char t[10]; uint8_t n = 0U;
    if (pad2) { if (v > 99U) v = 99U; dst[0] = (char)('0' + v/10U); dst[1] = (char)('0' + v%10U); return 2U; }
    do { t[n++] = (char)('0' + (v % 10U)); v /= 10U; } while (v > 0U);
    for (uint8_t i = 0U; i < n; i++) dst[i] = t[n - 1U - i];
    return n;
}

static void lcd_pair(uint8_t r, const char *a, uint8_t va, const char *b, uint8_t vb) {
    char buf[17]; uint8_t p = 0U;
    while (*a) buf[p++] = *a++;
    p = (uint8_t)(p + put_u32(&buf[p], va, 1U));
    while (*b) buf[p++] = *b++;
    p = (uint8_t)(p + put_u32(&buf[p], vb, 1U));
    buf[p] = '\0';
    lcd_row(r, buf);
}

static void lcd_progress(uint8_t show_rt) {
    char buf[17]; uint8_t p = 0U;
    buf[p++] = 'I'; buf[p++] = 'N'; buf[p++] = ':';
    p = (uint8_t)(p + put_u32(&buf[p], show_rt ? in_i : 0U, 0U));
    buf[p++] = '/';
    p = (uint8_t)(p + put_u32(&buf[p], pat_len, 0U));
    if (!show_rt) {
        const char *t = (pat_len < 10U) ? " YOUR TURN" : " YOUR TRN";
        while (*t) buf[p++] = *t++;
    } else {
        uint32_t ms = rt_us / 1000U;
        if (ms > TIMEOUT_MS) ms = TIMEOUT_MS;
        buf[p++] = ' ';
        if (pat_len < 10U) { buf[p++] = 'T'; buf[p++] = ':'; }
        p = (uint8_t)(p + put_u32(&buf[p], ms, 0U));
        if (p <= 14U) { buf[p++] = 'm'; buf[p++] = 's'; }
    }
    buf[p] = '\0';
    lcd_row(1U, buf);
}

/* --- Interrupt Service Routines (Independent Per-Pin Debounce, < 3 us) --- */
void EXTI15_10_IRQHandler(void) {
    uint32_t ts = TIM2->CNT, pr = EXTI->PR & BTN_ALL_MASK;
    if (pr != 0U) {
        EXTI->PR = pr;                          /* Strict W1C */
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
    if (led_timer > 0U && --led_timer == 0U) GPIOA->BSRR = LED_ALL_RST_BSRR;
    if (buz_timer > 0U && --buz_timer == 0U) {
#if BUZZER_PASSIVE
        TIM4->CR1 = 0U; TIM4->SR = 0U;
#endif
        GPIOA->BSRR = BUZ_RST;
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

/* --- FSM Support: Atomic Helpers & 32-Bit Galois LFSR --- */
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
    return ok;
}

static uint32_t lfsr_next(void) {
    /* 32-bit Xorshift + LFSR mix with live TIM2 jitter for strong randomness */
    uint32_t x = lfsr ^ (TIM2->CNT * 0x9E3779B1UL);
    if (x == 0U) x = 0xA5C35A3CUL;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    x = (x >> 1) ^ ((x & 1U) ? LFSR_POLY : 0U);
    return (lfsr = x ? x : 0xA5C35A3CUL);
}

static void reset_to_idle(void) {
    set_u32(&st_timer, 0U); set_u32(&in_timeout, 0U); set_u32(&led_timer, 0U);
    led_off(); buzzer_stop();
    level = 1U; score = 0U; pat_len = 0U; play_i = 0U; in_i = 0U;
    go_state(ST_IDLE);
}

static void fail_game(const char *msg) {
    set_u32(&led_timer, 0U); led_red();         /* Red LED stays ON until PB10 reset */
    buzzer_play(TONE_ERR_HI, 160U);
    lcd_row(0U, msg);
    lcd_pair(1U, "SCR:", score, "    HI:", hi_score);
    set_u32(&st_timer, 160U);
    go_state(ST_GAME_OVER);
}

/* --- Main 8-State Non-Blocking FSM --- */
int main(void) {
    hw_init(); i2c1_init(); lcd_init();
    go_state(ST_IDLE);

    for (;;) {
        uint8_t ev = 0U; uint32_t ts = 0U;
        switch (state) {
        case ST_IDLE:
            if (st_entry) {
                st_entry = 0U; led_off(); buzzer_stop();
                __disable_irq(); btn_flag = 0U; __enable_irq();
                lcd_row(0U, "COLOR MEMORY");
                char row1[17] = "PRESS STRT HI:00 ";
                put_u32(&row1[13], hi_score, 1U);
                lcd_row(1U, row1);
            } else if (pop_btn(&ev, &ts) && ev == BTN_START_ID) {
                lfsr ^= ts ^ (TIM2->CNT << 11) ^ (ms_tick * 0x45D9F3BUL);
                for (uint8_t w = 0U; w < 4U; w++) (void)lfsr_next();
                level = 1U; score = 0U; pat_len = 0U;
                /* 1. Start winding: ALL LEDs ON + Start chime (~900 ms total) */
                set_u32(&led_timer, 0U); led_all();
                buzzer_play(TONE_C1, 160U);
                lcd_row(0U, "GAME START!");
                lcd_pair(1U, "LVL:", level, "   SCR:", score);
                set_u32(&st_timer, 200U);
                go_state(ST_WAIT_RAND);
            }
            break;

        case ST_WAIT_RAND:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (sub_step == 0U && st_timer == 0U) {
                buzzer_play(TONE_OK, 280U);
                set_u32(&st_timer, 350U); sub_step = 1U;
            } else if (sub_step == 1U && st_timer == 0U) {
                led_off(); buzzer_stop();
                lcd_row(0U, "GET READY...");
                set_u32(&st_timer, 350U); sub_step = 2U;
            } else if (sub_step == 2U && st_timer == 0U) {
                (void)lfsr_next();
                go_state(ST_GEN);
            }
            break;

        case ST_GEN: {
            /* Regenerate full pattern every level (start 3 colors @ L1, +1/level) */
            uint16_t target_len = (uint16_t)level + 2U;
            pat_len = (target_len > MAX_PAT) ? MAX_PAT : (uint8_t)target_len;
            for (uint8_t i = 0U; i < pat_len; i++) {
                uint8_t c = (uint8_t)((lfsr_next() >> 16) & 3U);
                if (i >= 2U && c == pat_buf[i - 1U] && c == pat_buf[i - 2U]) {
                    c = (uint8_t)((c + 1U + (uint8_t)(lfsr_next() & 1U)) & 3U);
                }
                pat_buf[i] = c;
            }
            play_i = 0U;
            lcd_pair(0U, "LVL:", level, "   SCR:", score);
            lcd_row(1U, "WATCH PATTERN!");
            go_state(ST_SHOW);
            break;
        }

        case ST_SHOW:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (sub_step == 0U) {
                uint8_t c = pat_buf[play_i];
                /* Linear speed ramp: L1=500ms (-30ms/level), floor 170ms at L12+ */
                uint16_t dec_on = (uint16_t)(level - 1U) * 30U;
                uint16_t on_ms  = (dec_on < 330U) ? (uint16_t)(500U - dec_on) : 170U;
                led_set(c); buzzer_play(c, on_ms); set_u32(&st_timer, on_ms); sub_step = 1U;
            } else if (sub_step == 1U && st_timer == 0U) {
                /* Linear gap ramp: L1=180ms (-10ms/level), floor 70ms at L12+ */
                uint16_t dec_off = (uint16_t)(level - 1U) * 10U;
                uint16_t off_ms  = (dec_off < 110U) ? (uint16_t)(180U - dec_off) : 70U;
                led_off(); buzzer_stop(); set_u32(&st_timer, off_ms); sub_step = 2U;
            } else if (sub_step == 2U && st_timer == 0U) {
                if (++play_i < pat_len) { sub_step = 0U; break; }
                in_i = 0U; __disable_irq(); btn_flag = 0U; __enable_irq();
                lcd_pair(0U, "LVL:", level, "   SCR:", score); lcd_progress(0U);
                set_u32(&in_timeout, TIMEOUT_MS); rt_start_us = TIM2->CNT;
                go_state(ST_WAIT_IN);
            }
            break;

        case ST_WAIT_IN:
            if (in_timeout == 0U) { fail_game("TIME OUT! FAIL!"); break; }
            if (pop_btn(&ev, &ts)) {
                if (ev == BTN_START_ID) { reset_to_idle(); break; }
                lfsr ^= ts;                     /* Mix human timing entropy into PRNG */
                last_btn = ev; rt_us = (uint32_t)(ts - rt_start_us);
                led_set(last_btn); set_u32(&led_timer, 90U); go_state(ST_CHECK);
            }
            break;

        case ST_CHECK:
            if (last_btn != pat_buf[in_i]) { fail_game("WRONG! GAME OVER"); break; }
            if (++in_i < pat_len) {
                buzzer_play(last_btn, 70U);
                lcd_progress(1U); set_u32(&in_timeout, TIMEOUT_MS);
                rt_start_us = TIM2->CNT; go_state(ST_WAIT_IN);
            } else {
                /* 3. Round complete: Happy Wheels victory chant ("DA-DA! ... DA-DA-DA!") */
                score = level; if (score > hi_score) hi_score = score;
                led_all(); set_u32(&led_timer, 110U);
                buzzer_play(TONE_C0, 110U);
                lcd_row(0U, "VICTORY!");
                lcd_pair(1U, "SCR:", score, "    HI:", hi_score);
                set_u32(&st_timer, 140U); go_state(ST_LVL_UP);
            }
            break;

        case ST_LVL_UP:
            if (pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (st_timer != 0U) break;
            if (sub_step == 0U) {
                led_all(); set_u32(&led_timer, 220U); buzzer_play(TONE_C2, 220U);
                set_u32(&st_timer, 320U); sub_step = 1U;
            } else if (sub_step == 1U) {
                led_all(); set_u32(&led_timer, 90U);  buzzer_play(TONE_C1, 90U);
                set_u32(&st_timer, 115U); sub_step = 2U;
            } else if (sub_step == 2U) {
                led_all(); set_u32(&led_timer, 90U);  buzzer_play(TONE_C2, 90U);
                set_u32(&st_timer, 115U); sub_step = 3U;
            } else if (sub_step == 3U) {
                led_all(); set_u32(&led_timer, 380U); buzzer_play(TONE_OK, 380U);
                set_u32(&st_timer, 420U); sub_step = 4U;
            } else {
                set_u32(&led_timer, 0U); led_off(); buzzer_stop();
                if (++level > MAX_PAT) { level = 1U; pat_len = 0U; }
                go_state(ST_WAIT_RAND);
                set_u32(&st_timer, 160U); sub_step = 2U;
            }
            break;

        case ST_GAME_OVER:
            if (sub_step >= 1U && pop_btn(&ev, &ts) && ev == BTN_START_ID) { reset_to_idle(); break; }
            if (st_timer != 0U) break;
            /* 2 & 4. Piercing multi-pulse alarm while Red LED stays ON */
            if (sub_step < 3U) {
#if BUZZER_PASSIVE
                buzzer_play((sub_step & 1U) ? TONE_ERR : TONE_ERR_HI,
                            (sub_step == 2U) ? 320U : 160U);
#else
                buzzer_play(0U, (sub_step == 2U) ? 320U : 160U);
#endif
                set_u32(&st_timer, (sub_step == 2U) ? 320U : 160U);
                sub_step++;
            } else if (sub_step == 3U) {
                buzzer_stop();
                set_u32(&st_timer, 1200U); sub_step = 4U;
            } else {
                if (sub_step == 4U) {
                    lcd_row(1U, "PB10:TRY AGAIN"); sub_step = 5U;
                } else {
                    lcd_pair(1U, "SCR:", score, "    HI:", hi_score); sub_step = 4U;
                }
                set_u32(&st_timer, 1200U);
            }
            break;
        }
    }
}
