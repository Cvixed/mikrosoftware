# Bab 5.2 & Lampiran A: Tabel Pemetaan Register RM0383 (Color Pattern Memorization)

Seluruh register, bitfield, nilai hex/biner, dan referensi baris kode di bawah ini disinkronisasi **1:1** dengan kedua implementasi yang telah terkompilasi bebas error & warning:
- **PlatformIO CMSIS C (`src/main.c`):** Flash `3,620 B` (`0.7%`), RAM `128 B` (`0.1%`), `-Wall -Wextra -Werror` -> **SUCCESS**
- **100% Bare-Metal ARM Thumb-2 Assembly (`src/*.s`):** Flash `3,948 B` (`0.75%`), RAM `88 B` (`0.07%`), `--warn --fatal-warnings` -> **SUCCESS**

---

## 5.2.1 Tabel Register RCC — Clock Tree 16 MHz HSI (`src/rcc_gpio.s` & `src/main.c`)

| Register (Alamat) | Bitfield | Nilai Tulis (Hex) | Fungsi | Referensi RM0383 | Baris Kode (ASM / CMSIS C) |
|---|---|---|---|---|---|
| `RCC_CR` (`0x40023800`) | `HSION [0]`, `HSIRDY [1]` | `ORR 0x00000001`, poll bit 1 | Mengaktifkan osilator internal HSI 16 MHz & menunggu siap | §6.3.1 | `src/rcc_gpio.s:L31-L37` / `src/main.c:L125-L126` |
| `RCC_CFGR` (`0x40023808`) | `SW [1:0]`, `SWS [3:2]`, `HPRE`, `PPRE1/2` | `0x00000000` (poll `SWS==0`) | Memilih HSI sebagai SYSCLK dengan prescaler `/1` (16 MHz) | §6.3.3 | `src/rcc_gpio.s:L40-L45` / `src/main.c:L129-L130` |
| `RCC_AHB1ENR` (`0x40023830`) | `GPIOAEN [0]`, `GPIOBEN [1]` | `ORR 0x00000003` + dummy read | Mengaktifkan clock Port A (LED/Buzzer) & Port B (I2C1/Tombol) | §6.3.9 | `src/rcc_gpio.s:L48-L51` / `src/main.c:L134-L135` |
| `RCC_APB1ENR` (`0x40023840`) | `TIM2EN [0]`, `TIM3EN [1]`, `TIM4EN [2]`, `I2C1EN [21]` | `ORR 0x00200007` + dummy read | Mengaktifkan clock `TIM2`, `TIM3`, `TIM4`, dan `I2C1` | §6.3.11 | `src/rcc_gpio.s:L54-L58` / `src/main.c:L138-L140` |
| `RCC_APB2ENR` (`0x40023844`) | `SYSCFGEN [14]` | `ORR 0x00004000` + dummy read + `DSB` | Mengaktifkan `SYSCFG` sebelum konfigurasi `EXTICR4` | §6.3.12 | `src/rcc_gpio.s:L61-L65` / `src/main.c:L143-L145` |

---

## 5.2.2 Tabel Register GPIOA & GPIOB (`src/rcc_gpio.s` & `src/main.c`)

| Register (Alamat) | Bitfield | Nilai Tulis (Hex) | Fungsi | Referensi RM0383 | Baris Kode (ASM / CMSIS C) |
|---|---|---|---|---|---|
| `GPIOA_MODER` (`0x40020000`) | `MODER1..5 [11:2]` | RMW `BIC 0x0FFC`, `ORR 0x0554` | `PA1..PA4` (LED) & `PA5` (Buzzer) = Output; `PA13/14` SWD aman | §8.4.1 | `src/rcc_gpio.s:L85-L90` / `src/main.c:L151` |
| `GPIOA_OTYPER` (`0x40020004`) | `OT1..5 [5:1]` | `BIC 0x0000003E` | Mode output Push-Pull untuk LED & Buzzer | §8.4.2 | `src/rcc_gpio.s:L93-L95` / `src/main.c:L152` |
| `GPIOA_OSPEEDR` (`0x40020008`) | `OSPEEDR1..5 [11:2]` | RMW `ORR 0x0554` | Medium Speed untuk sinyal bersih tanpa *ringing* | §8.4.3 | `src/rcc_gpio.s:L98-L103` / `src/main.c:L153` |
| `GPIOA_PUPDR` (`0x4002000C`) | `PUPDR1..5 [11:2]` | `BIC 0x00000FFC` | No Pull-Up / Pull-Down pada pin output | §8.4.4 | `src/rcc_gpio.s:L106-L109` / `src/main.c:L154` |
| `GPIOA_BSRR` (`0x40020018`) | `BS1..5`, `BR1..5` | `0x001E0000 \| (1 << (c+1))` | Kontrol LED Active-High & toggle `PA5` secara **atomik** | §8.4.7 | `src/rcc_gpio.s:L112-L202` / `src/main.c:L155-L176` |
| `GPIOB_MODER` (`0x40020400`) | `PB6..7`, `PB10`, `PB12..15` | RMW `BIC 0xFF30F000`, `ORR 0xA000` | `PB6..PB7` = AF (I2C1); `PB10` (Start/Reset) & `PB12..15` = Input | §8.4.1 | `src/rcc_gpio.s:L119-L123` / `src/main.c:L160` |
| `GPIOB_OTYPER` (`0x40020404`) | `OT6 [6]`, `OT7 [7]` | `ORR 0x000000C0` | **Open-Drain** wajib untuk jalur I2C1 `SCL`/`SDA` | §8.4.2 | `src/rcc_gpio.s:L126-L128` / `src/main.c:L161` |
| `GPIOB_OSPEEDR` (`0x40020408`) | `PB6..7 [15:12]` | RMW `ORR 0x0000A000` | Fast Speed untuk tepi sinyal I2C1 100 kHz | §8.4.3 | `src/rcc_gpio.s:L131-L134` / `src/main.c:L162` |
| `GPIOB_PUPDR` (`0x4002040C`) | `PB6..7=00`, `PB10 & PB12..15=01` | RMW `ORR 0x55100000` | `PB6..7` *No Pull* (ext 4,7k +5V `FT`); `PB10` & `PB12..15` *Internal Pull-Up* | §8.4.4 | `src/rcc_gpio.s:L139-L144` / `src/main.c:L163` |
| `GPIOB_AFRL` (`0x40020420`) | `AFRL6 [27:24]`, `AFRL7 [31:28]` | RMW `ORR 0x44000000` | Memetakan `PB6` (`I2C1_SCL`) & **`PB7` (`I2C1_SDA`, Fix Errata)** ke `AF4` | §8.4.9 | `src/rcc_gpio.s:L146-L149` / `src/main.c:L162` |

---

## 5.2.3 Tabel Register I2C1 — 100 kHz Standard Mode (`src/i2c1_lcd.s` & `src/main.c`)

| Register (Alamat) | Bitfield | Nilai Tulis (Hex) | Fungsi | Referensi RM0383 | Baris Kode (ASM / CMSIS C) |
|---|---|---|---|---|---|
| `I2C1_CR1` (`0x40005400`) | `SWRST [15]`, `PE [0]` | `0x8000` -> `0x0000` -> `0x0001` | Reset lunak pemulihan *stuck BUSY*, lalu aktifkan I2C1 (`PE=1`) | §18.6.1 | `src/i2c1_lcd.s:L35-L62` / `src/main.c:L268-L276` |
| `I2C1_CR2` (`0x40005404`) | `FREQ [5:0]` | `0x0010` (`16`) | Menyatakan frekuensi APB1 `PCLK1 = 16 MHz` | §18.6.2 | `src/i2c1_lcd.s:L45-L46` / `src/main.c:L272` |
| `I2C1_OAR1` (`0x40005408`) | Bit `[14]` | `0x4000` (`1 << 14`) | Bit 14 wajib dijaga bernilai `1` oleh perangkat lunak | §18.6.3 | `src/i2c1_lcd.s:L49-L50` / `src/main.c:L273` |
| `I2C1_CCR` (`0x4000541C`) | `F/S [15]=0`, `CCR [11:0]` | `0x0050` (`80`) | $T_{\text{high}}=T_{\text{low}}=80\times 62.5\text{ ns}=5\,\mu\text{s} \Rightarrow 100\text{ kHz}$ | §18.6.8 | `src/i2c1_lcd.s:L53-L54` / `src/main.c:L274` |
| `I2C1_TRISE` (`0x40005420`) | `TRISE [5:0]` | `0x0011` (`17`) | $\text{TRISE} = (1000\text{ ns}/62.5\text{ ns}) + 1 = 17$ | §18.6.9 | `src/i2c1_lcd.s:L57-L58` / `src/main.c:L275` |
| `I2C1_DR / SR1 / SR2` | `SB`, `ADDR`, `TXE`, `BTF`, `AF`, `BUSY` | Alamat `0x7E` (`0x4E` fallback) | Transmisi *timeout-guarded* (50.000 loop) + `SR1`->`SR2` clear + `SWRST` | §18.6.5–7 | `src/i2c1_lcd.s:L75-L180` / `src/main.c:L280-L356` |

---

## 5.2.4 Tabel Register Timer TIM2, TIM3, & TIM4 (`src/timers_buzzer.s` & `src/main.c`)

| Register (Alamat) | Bitfield | Nilai Tulis (Hex/Dec) | Fungsi | Referensi RM0383 | Baris Kode (ASM / CMSIS C) |
|---|---|---|---|---|---|
| `TIM2_PSC` / `ARR` (`0x40000028/2C`) | `PSC`, `ARR` (32-bit) | `15` / `0xFFFFFFFF` | 16 MHz / 16 = **1 MHz (1 µs)** *free-running* (ukur *reaction time* & seed LFSR) | §12.4.11–12 | `src/timers_buzzer.s:L67-L70` / `src/main.c:L183-L184` |
| `TIM2_CR1` / `DIER` (`0x40000000/0C`) | `CEN [0]`, `DIER=0` | `0x0001` / `0x0000` | Aktifkan `TIM2` tanpa interupsi (murni *free-running*) | §12.4.1, §12.4.4 | `src/timers_buzzer.s:L65-L78` / `src/main.c:L181-L188` |
| `TIM3_PSC` / `ARR` (`0x40000428/2C`) | `PSC`, `ARR` (16-bit) | `15` / `999` (`0x03E7`) | Periode $(15+1)(999+1)/16\text{ MHz} = \mathbf{1.000\text{ ms}}$ | §13.4.11–12 | `src/timers_buzzer.s:L94-L97` / `src/main.c:L196-L197` |
| `TIM3_EGR` / `SR` / `DIER` / `CR1` | `UG`, `UIF`, `UIE`, `URS\|CEN` | `1` -> `0` -> `1` -> `0x05` | Muat *shadow*, hapus `UIF` sebelum `UIE=1`, jalankan IRQ 1 ms | §13.4.1–6 | `src/timers_buzzer.s:L100-L107` / `src/main.c:L199-L202` |
| `TIM4_PSC` / `ARR` (`0x40000828/2C`) | `PSC`, `ARR` (16-bit) | `15` / `{955,758,637,505,477,2272}` | *Half-period* 1 MHz untuk nada 523, 659, 784, 988, 1047, 220 Hz pada `PA5` | §13.4.11–12 | `src/timers_buzzer.s:L44-L50, L124-L174` / `src/main.c:L66-L68, L242` |
| `TIM4_DIER` / `CR1` (`0x4000080C/00`) | `UIE [0]`, `URS\|CEN` | `0x01` / `0x05` (aktif) atau `0` (diam) | Aktifkan `TIM4_IRQHandler` hanya saat bunyi, matikan saat diam | §13.4.1, §13.4.4 | `src/timers_buzzer.s:L134-L201` / `src/main.c:L246-L259` |

---

## 5.2.5 Tabel Register SYSCFG, EXTI, NVIC, & Vector Table (`src/exti_nvic.s`, `src/startup_stm32f411.s`, `src/main.c`)

| Register / Slot (Alamat) | Bitfield | Nilai Tulis (Hex) | Fungsi | Referensi | Baris Kode (ASM / CMSIS C) |
|---|---|---|---|---|---|
| `SYSCFG_EXTICR3` (`0x40013810`) | `EXTI10 [11:8]` | RMW `0x00000100` | Merutekan `PB10` (Start/Reset) ke kanal `EXTI10` | RM0383 §7.2.5 | `src/exti_nvic.s:L37-L40` / `src/main.c:L446` |
| `SYSCFG_EXTICR4` (`0x40013814`) | `EXTI12..15 [15:0]` | RMW `0x00001111` | Merutekan `PB12..PB15` ke kanal `EXTI12..EXTI15` | RM0383 §7.2.6 | `src/exti_nvic.s:L42-L47` / `src/main.c:L447` |
| `EXTI_RTSR` / `FTSR` (`0x40013C08/0C`) | Lines `10, 12..15` | `RTSR &= ~0xF400`, `FTSR \|= 0xF400` | Pemicu *falling-edge* saja (`PB10` + `PB12..15` aktif-rendah) | RM0383 §10.3.3–4 | `src/exti_nvic.s:L52-L60` / `src/main.c:L450-L451` |
| `EXTI_PR` (`0x40013C14`) | `PR10, PR12..15` | Direct `STR r1` (**W1C**, tanpa `ORR`) | Hapus *pending flag* secara aman tanpa mengganggu kanal lain | RM0383 §10.3.6 | `src/exti_nvic.s:L63-L64, L130` / `src/main.c:L452, L485` |
| `EXTI_IMR` (`0x40013C00`) | `MR10, MR12..15` | `ORR 0x0000F400` | Unmask interupsi `EXTI10` & `EXTI12..15` (sama-sama IRQ #40) | RM0383 §10.3.1 | `src/exti_nvic.s:L67-L69` / `src/main.c:L453` |
| `NVIC_IPR[29, 40, 30]` (`0xE000E400+n`) | Upper 4-bit priority | `0x10` (`TIM3`), `0x20` (`EXTI`), `0x30` (`TIM4`) | Hierarki: `TIM3` (Prio 1) > `EXTI15_10` (Prio 2) > `TIM4` (Prio 3) | PM0214 §4.3.7 | `src/exti_nvic.s:L67-L75` / `src/main.c:L451-L459` |
| `NVIC_ISER0` / `ISER1` (`0xE000E100/04`) | Bit 29, 30 / Bit 8 | `0x60000000` / `0x00000100` | Aktifkan `IRQ #29` (`TIM3`), `#30` (`TIM4`), `#40` (`EXTI15_10`) + `DSB`/`ISB` | PM0214 §4.3.2 | `src/exti_nvic.s:L91-L103` / `src/main.c:L455-L464` |
| Vector `0x000`, `0x004`, `0x0B0`, `0x0B4`, `0x0B8`, `0x0E0` | `.isr_vector` | `_estack=0x20020000`, seluruh handler bit-0 = `1` | Terverifikasi `objdump`: `Reset=0x08000199`, `TIM3=0x0800060F`, `TIM4=0x080006F1`, `EXTI=0x080007D7` | RM0383 Table 38 | `src/startup_stm32f411.s:L38-L96` |
