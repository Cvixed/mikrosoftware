# Color Pattern Memorization — STM32F411CEUx (BlackPill)

**Implementasi I2C, Timer Interrupt, dan Register-Based Programming (Tanpa HAL/SPL)**  
Proyek Tugas Besar Mikroprosesor dan Antarmuka — Program Studi Teknik Komputer, Universitas Telkom.

---

## 1. Fitur Utama & Arsitektur
- **Register-Based CMSIS C ([`src/main.c`](src/main.c))**: Seluruh periferal (`RCC`, `GPIOA/B`, `I2C1`, `TIM2`, `TIM3`, `TIM4`, `SYSCFG`, `EXTI`, `NVIC`) dikonfigurasi langsung pada tingkat register menggunakan *header* CMSIS (`stm32f4xx.h`) tanpa HAL/SPL.
- **8-State Non-Blocking FSM**: `ST_IDLE` $\rightarrow$ `ST_WAIT_RAND` (1–3 s acak) $\rightarrow$ `ST_GEN` $\rightarrow$ `ST_SHOW` (500 ms ON / 250 ms OFF) $\rightarrow$ `ST_WAIT_IN` (timeout 5000 ms) $\rightarrow$ `ST_CHECK` $\rightarrow$ `ST_LVL_UP` / `ST_GAME_OVER`.
- **Dual Timer + Buzzer**:
  - `TIM2` (32-bit, 1 MHz / 1 µs *free-running*): Pengukuran *reaction time* ($\Delta t = t_{\text{end}} - t_{\text{start}}$) & *seed* PRNG *32-bit Galois LFSR*.
  - `TIM3` (16-bit, 1 ms *periodic IRQ*): Penjadwalan non-blocking, *software debounce* `20 ms`, jeda pola, dan *timeout* 5 s.
  - `TIM4` (16-bit *IRQ*): Pembangkit nada buzzer pasif pada `PA5` (`523 / 659 / 784 / 988 / 1047 / 220 Hz`), atau mode buzzer aktif DC melalui flag `BUZZER_PASSIVE=0`.
- **I2C1 Standard Mode 100 kHz**: Mengendalikan LCD 16x2 (`PCF8574T`/`PCF8574AP`) dengan **auto-deteksi alamat I2C** (`0x27` / `0x3F` otomatis saat boot), pemulihan bus (`16-clock SCL recovery`), dan *bounded timeout guard* + `SWRST` agar anti-*hang*.

---

## 2. Pin Mapping Hardware (STM32F411CEUx BlackPill)

| Pin STM32 | Terhubung ke | Fungsi | Konfigurasi Register |
|---|---|---|---|
| `PB6` | LCD `SCL` | I2C1 Clock | `AF4`, Open-Drain, Ext Pull-Up 4.7kΩ ke `+5V` |
| `PB7` | LCD `SDA` | I2C1 Data | `AF4`, Open-Drain, Ext Pull-Up 4.7kΩ ke `+5V` |
| `PA1` | LED Biru (`D1`) | Indikator Warna 0 (`c=0`) | GPIO Push-Pull, Active-High (220Ω ke `GND`) |
| `PA2` | LED Kuning (`D2`) | Indikator Warna 2 (`c=2`) | GPIO Push-Pull, Active-High (`LED_SWAP_PA2_PA3=1`) |
| `PA3` | LED Hijau (`D3`) | Indikator Warna 1 (`c=1`) | GPIO Push-Pull, Active-High (`LED_SWAP_PA2_PA3=1`) |
| `PA4` | LED Merah (`D4`) | Indikator Warna 3 (`c=3`) | GPIO Push-Pull, Active-High (220Ω ke `GND`) |
| `PA5` | Buzzer (`BZ1`) | Audio Feedback | GPIO Push-Pull (`TIM4` toggle / DC) |
| `PB10` | Tombol Start/Reset | Mulai & Reset Game | Input Pull-Up, Falling-Edge `EXTI10` (ke `GND`) |
| `PB12` | Tombol Biru (`SW1`) | Input Warna 0 | Input Pull-Up, Falling-Edge `EXTI12` (ke `GND`) |
| `PB13` | Tombol Hijau (`SW2`) | Input Warna 1 | Input Pull-Up, Falling-Edge `EXTI13` (ke `GND`) |
| `PB14` | Tombol Kuning (`SW3`) | Input Warna 2 | Input Pull-Up, Falling-Edge `EXTI14` (ke `GND`) |
| `PB15` | Tombol Merah (`SW4`) | Input Warna 3 | Input Pull-Up, Falling-Edge `EXTI15` (ke `GND`) |

---

## 3. Cara Membuka & Upload di PlatformIO (ST-Link)

1. Clone repositori lalu buka folder proyek di **VS Code** yang sudah terpasang ekstensi **PlatformIO IDE**:
   ```bash
   git clone https://github.com/Cvixed/mikrosoftware.git
   ```
2. Pilih environment di PlatformIO (`platformio.ini`):
   - `blackpill_f411ce_cmsis` *(default)* — Buzzer Pasif (`BUZZER_PASSIVE=1`, `upload_protocol = stlink`)
   - `blackpill_f411ce_cmsis_active_buzzer` — Buzzer Aktif DC (`BUZZER_PASSIVE=0`, `upload_protocol = stlink`)
3. Klik **Build** (`✓`) atau **Upload** (`→`), atau lewat terminal PlatformIO:
   ```bash
   pio run
   pio run -t upload
   ```

> **Catatan Hardware:** Alamat I2C LCD (`0x27` / `0x3F`) terdeteksi otomatis saat power-on. Jika rangkaian fisikmu memakai pasangan `PA2=Hijau, PA3=Kuning` dengan tombol `PB13=Hijau, PB14=Kuning`, ubah `#define LED_SWAP_PA2_PA3 1U` pada `src/main.c` menjadi `0U`.

---

## 4. Struktur Direktori
- `platformio.ini` — Konfigurasi PlatformIO (`board = blackpill_f411ce`, `framework = cmsis`, `upload_protocol = stlink`)
- `src/main.c` — Firmware utama register-based CMSIS C (dikompilasi oleh PlatformIO)
- `src/*.s`, `inc/`, `linker/`, `Makefile` — Implementasi pembanding 100% Bare-Metal GNU ARM Thumb-2 Assembly
- `docs/` — Dokumentasi laporan (Bab II, Bab III, Bab IV diagram & PlantUML, Bab V tabel register RM0383, Bab VI test plan)
