# Technical Specification: Color Pattern Memorization on STM32F411CEUx

## 1. ABI & Bare-Metal Assembly Discipline
- Every `.s` file opens with `.syntax unified`, `.cpu cortex-m4`, `.fpu softvfp`, `.thumb`.
- Every callable function and every ISR MUST carry `.thumb_func` so vector table and branch addresses have bit 0 = `1`.
- Preserve AAPCS callee-saved registers (`r4–r11`, `lr`) with **8-byte stack alignment** (even number of pushed registers).
- Never use Read-Modify-Write (`ORR`) on `EXTI_PR` — write the exact pending bitmask directly (Write-1-to-Clear) followed by `DSB`.
- Clear `TIM3_SR.UIF` and `TIM4_SR.UIF` at ISR entry and execute `DSB` before `BX lr` to prevent tail-chaining infinite loops.

---

## 2. Shared SRAM State Variables (`.bss` in `src/main.s`)

| Symbol | Type / Size | Owner | Description |
|---|---|---|---|
| `ms_tick` | `uint32` (4 B) | `TIM3_IRQHandler` (W) / Main (R) | Monotonic 1 ms system tick |
| `state_timer_ms` | `uint32` (4 B) | Main (W) / `TIM3_IRQHandler` (Dec) | Non-blocking state countdown (1000–3000 ms delay, 500/250 ms pacing, 800 ms level-up) |
| `timeout_ms` | `uint32` (4 B) | Main (W) / `TIM3_IRQHandler` (Dec) | 5000 ms per-input countdown active in `STATE_WAIT_INPUT` |
| `buzzer_timer_ms` | `uint32` (4 B) | Main (W) / `TIM3_IRQHandler` (Dec) | Non-blocking buzzer auto-shutoff timer (stops `TIM4` & drives `PA5` LOW at 0) |
| `led_flash_ms` | `uint32` (4 B) | Main (W) / `TIM3_IRQHandler` (Dec) | Optional brief LED feedback auto-off timer |
| `btn_timestamp_us` | `uint32` (4 B) | `EXTI15_10` (W) / Main (R) | Exact `TIM2->CNT` captured immediately on falling edge (< 100 µs latency) |
| `btn_cand_ts_us` | `uint32` (4 B) | `EXTI15_10` (W) / `TIM3` (R) | Candidate timestamp latched at edge, promoted to `btn_timestamp_us` after 20 ms stability |
| `react_start_us` | `uint32` (4 B) | Main FSM | `TIM2->CNT` snapshot when player turn begins |
| `reaction_us` | `uint32` (4 B) | Main FSM | Unsigned wrap-safe `btn_timestamp_us - react_start_us` (µs) |
| `lfsr_state` | `uint32` (4 B) | Main FSM | 32-bit Galois LFSR (`poly = 0x80200003`, seeded from `TIM2->CNT`) |
| `debounce_timer` | `uint8` (1 B) | `EXTI15_10` & `TIM3` ISRs | 20 ms `t_stable` countdown |
| `debounce_state` | `uint8` (1 B) | `EXTI15_10` & `TIM3` ISRs | `0`=IDLE, `1`=PRESS_STABLE (20 ms), `2`=RELEASE_STABLE (20 ms) |
| `btn_event_flag` | `uint8` (1 B) | `TIM3` (W) / Main (R/W) | `1` when a single debounced button press is ready |
| `btn_id` | `uint8` (1 B) | `TIM3` (W) / Main (R) | `0`=Biru (`PB12`), `1`=Hijau (`PB13`), `2`=Kuning (`PB14`), `3`=Merah (`PB15`) |
| `fsm_state` | `uint8` (1 B) | Main FSM | Current FSM state (`0..7`) |
| `fsm_sub_phase` | `uint8` (1 B) | Main FSM | Sub-step inside `SHOW_PATTERN` / `GAME_OVER` |
| `level` | `uint8` (1 B) | Main FSM | Active level (`1..32`) |
| `score` | `uint8` (1 B) | Main FSM | Current session score (`0..32`) |
| `high_score` | `uint8` (1 B) | Main FSM | Volatile RAM high score (resets on power cycle per Bab 1.4) |
| `pattern_len` | `uint8` (1 B) | Main FSM | Number of valid entries in `pattern_buf` (`0..32`) |
| `play_idx` | `uint8` (1 B) | Main FSM | Current playback index in `STATE_SHOW_PATTERN` |
| `input_idx` | `uint8` (1 B) | Main FSM | Current player verification index in `STATE_WAIT_INPUT` / `CHECK_INPUT` |
| `pattern_buf` | `uint8[32]` | Main FSM | 32-byte SRAM color sequence buffer (`0..3` per byte) |

---

## 3. Driver Public Interfaces

### `src/rcc_gpio.s`
- `RCC_Init()`: Confirms HSI 16 MHz (`RCC_CFGR = 0`, wait `SWS == 0`), enables `GPIOAEN | GPIOBEN` (`AHB1ENR`), `TIM2EN | TIM3EN | TIM4EN | I2C1EN` (`APB1ENR`), `SYSCFGEN` (`APB2ENR`), with read-back + `DSB`.
- `GPIO_Init()`: Configures `PA1..PA5` Push-Pull Output (LEDs + Buzzer, Active-High, initially LOW), `PB6..PB7` AF4 Open-Drain No-Pull (`I2C1_SCL/SDA`), `PB12..PB15` Input Pull-Up (`SW1..SW4`). Preserves `PA13/PA14` SWD via RMW.
- `LED_SetColor(r0 = 0..3)`: Atomic `GPIOA_BSRR` sets `PA(1+r0)` HIGH and clears the other 3 LEDs.
- `LED_SetMask(r0 = 4-bit mask)`: Atomic `GPIOA_BSRR` drives `PA1..PA4`.
- `LED_AllOff()`: Atomic `GPIOA_BSRR` resets `PA1..PA4` LOW.

### `src/i2c1_lcd.s`
- `I2C1_Init()`: `SWRST` toggle, `CR2 = 16`, `OAR1 = (1<<14)`, `CCR = 0x50` (100 kHz), `TRISE = 0x11`, `CR1.PE = 1`.
- `I2C1_WriteByte(r0 = byte) -> r0 = 0 (OK) / 1 (ERR)`: Bounded 50,000-loop timeout on `BUSY`, `SB`, `ADDR`/`AF`, `TXE`, `BTF`, mandatory `SR1`+`SR2` clear, `SWRST` recovery on stall.
- `LCD_Init()`, `LCD_Clear()`, `LCD_SetCursor(r0 = row, r1 = col)`, `LCD_PrintStr(r0 = ptr)`, `LCD_PrintUint(r0 = val)` (prints 1–5 digits via `UDIV`/`MLS`), `LCD_PrintUint2(r0 = val)` (fixed 2-digit `00..99`), `LCD_PrintUint3(r0 = val)` (fixed 3-digit or variable ms).

### `src/timers_buzzer.s`
- `TIM2_Init()`: 32-bit free-running 1 µs counter (`PSC=15`, `ARR=0xFFFFFFFF`, `UG=1`, `SR=0`, `CEN=1`, no IRQ).
- `TIM3_Init()`: 16-bit 1.000 ms periodic IRQ (`PSC=15`, `ARR=999`, `UG=1`, `SR=0`, `UIE=1`, `URS|CEN=1`).
- `TIM4_Init()`: 16-bit passive buzzer tone timer (`PSC=15`, `UIE=1`, initially stopped `CEN=0`).
- `Buzzer_PlayTone(r0 = tone_id 0..5, r1 = duration_ms)`:
  - When `BUZZER_PASSIVE == 1`: loads half-period `ARR` from lookup table, starts `TIM4` (`CEN=1`), sets `buzzer_timer_ms = r1`.
  - When `BUZZER_PASSIVE == 0`: drives `PA5` HIGH via `GPIOA_BSRR`, sets `buzzer_timer_ms = r1`.
- `Buzzer_Stop()`: Stops `TIM4`, drives `PA5` LOW via `GPIOA_BSRR`, clears `buzzer_timer_ms = 0`.
- `Delay_Us(r0 = us)` / `Delay_Ms_Blocking(r0 = ms)`: Wrap-safe `TIM2->CNT` timing used **only** for one-time `LCD_Init` & HD44780 strobe (>1 µs / >40 µs).
- `TIM3_IRQHandler`: Clears `TIM3_SR.UIF`, increments `ms_tick`, decrements `state_timer_ms`, `timeout_ms`, `buzzer_timer_ms` (auto-stops buzzer on 0), `led_flash_ms` (optional auto-off), and steps 20 ms press+release debounce FSM.
- `TIM4_IRQHandler`: Clears `TIM4_SR.UIF` and toggles `PA5` via `GPIOA_ODR` / `GPIOA_BSRR` (leaf ISR, < 1 µs).

### `src/exti_nvic.s`
- `EXTI_NVIC_Init()`: `SYSCFG_EXTICR4 = 0x1111`, `EXTI_RTSR &= ~0xF000`, `EXTI_FTSR |= 0xF000`, W1C `EXTI_PR = 0xF000`, `EXTI_IMR |= 0xF000`, NVIC priorities (`TIM3=0x10`, `EXTI15_10=0x20`, `TIM4=0x30`), enable `NVIC_ISER0` bits 29 & 30 and `NVIC_ISER1` bit 8, `DSB`/`ISB`/`CPSIE i`.
- `EXTI15_10_IRQHandler`: Reads `EXTI_PR & 0xF000`, W1C `EXTI_PR`, captures `TIM2->CNT` into `btn_cand_ts_us`, sets `debounce_timer = 20` then `debounce_state = 1` (race-safe), `DSB`, `BX lr`.

---

## 4. 8-State Non-Blocking FSM Contract (`src/main.s`)

| State | ID | LCD Display (16x2 Exact) | Behavior & Transitions |
|---|---|---|---|
| `STATE_IDLE` | `0` | R0: `"COLOR MEMORY    "`<br>R1: `"KEY=START  HI:XX"` | Wait valid `btn_event_flag`; on press -> seed LFSR (`TIM2->CNT`), `level=1`, `score=0`, `pattern_len=0`, load random `1000..3000 ms` into `state_timer_ms`, LCD `"GET READY..."`, -> `STATE_WAIT_RANDOM`. |
| `STATE_WAIT_RANDOM` | `1` | R0: `"GET READY...    "`<br>R1: `"LVL:XX    SCR:YY"` | Wait `state_timer_ms == 0`, discard stale `btn_event_flag` -> `STATE_GEN_PATTERN`. |
| `STATE_GEN_PATTERN` | `2` | R0: `"LVL:XX    SCR:YY"`<br>R1: `"WATCH PATTERN!  "` | Step LFSR -> append `pattern_buf[pattern_len++]` (max 32), `play_idx = 0`, `fsm_sub_phase = 0` -> `STATE_SHOW_PATTERN`. |
| `STATE_SHOW_PATTERN` | `3` | *(Unchanged)* | Non-blocking loop: for `play_idx = 0..pattern_len-1`: LED ON + color tone **500 ms**, then LED OFF **250 ms**. After last item -> `input_idx = 0`, `timeout_ms = 5000`, `react_start_us = TIM2->CNT`, LCD R1: `"IN:0/XX YOURTURN"` (16 chars), flush `btn_event_flag` -> `STATE_WAIT_INPUT`. |
| `STATE_WAIT_INPUT` | `4` | *(Updated per step)* | If `timeout_ms == 0`: wrong tone 220 Hz (600 ms), Red LED ON, LCD `"TIME OUT!       "` / `"LVL:XX    SCR:YY"` -> `STATE_GAME_OVER`.<br>If `btn_event_flag == 1`: compute `reaction_us = btn_timestamp_us - react_start_us`, flash pressed LED -> `STATE_CHECK_INPUT`. |
| `STATE_CHECK_INPUT` | `5` | R1 (match): `"IN:X/Y T:XXXXms "` | Mismatch -> wrong tone 220 Hz (600 ms), Red LED ON, LCD `"GAME OVER!      "` / `"SCR:XX    HI:YY "` -> `STATE_GAME_OVER`.<br>Match -> correct tone 1047 Hz (120 ms), `input_idx++`: if `< pattern_len`, update LCD progress & `T:XXXms`, reload `timeout_ms = 5000`, refresh `react_start_us = TIM2->CNT` -> `STATE_WAIT_INPUT`; else `score = level`, update RAM `high_score`, `state_timer_ms = 800`, LCD `"CORRECT! LVL UP "` / `"SCR:XX    HI:YY "` -> `STATE_LEVEL_UP`. |
| `STATE_LEVEL_UP` | `6` | *(Shows CORRECT!)* | Wait `state_timer_ms == 0` (800 ms), `level++` (if `> 32`, wrap cleanly `level=1, pattern_len=0`), load `state_timer_ms = 1000` (configurable `1000..3000 ms`), LCD `"GET READY..."` -> `STATE_WAIT_RANDOM`. |
| `STATE_GAME_OVER` | `7` | *(Shows GAME OVER / TIME OUT)* | Enforce brief 500 ms lockout (ignore bounce/panic tap), flush stale flag, then on any `btn_event_flag == 1` -> `LED_AllOff`, `Buzzer_Stop` -> `STATE_IDLE`. |
