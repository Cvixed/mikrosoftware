# Color Pattern Memorization — STM32F411CEUx (BlackPill)

**Implementasi I2C, Timer Interrupt, USART1 Telemetry, dan Register-Based Programming (Tanpa HAL/SPL)**  
Proyek Tugas Besar Mikroprosesor dan Antarmuka — Program Studi Teknik Komputer, Universitas Telkom.

---

## 1. Fitur Utama & Arsitektur
- **Register-Based CMSIS C ([`src/main.c`](src/main.c))**: Seluruh periferal (`RCC`, `GPIOA/B`, `I2C1`, `TIM2`, `TIM3`, `TIM4`, `USART1`, `SYSCFG`, `EXTI`, `NVIC`) dikonfigurasi langsung pada tingkat register menggunakan *header* CMSIS (`stm32f4xx.h`) tanpa HAL/SPL.
- **9-State Non-Blocking FSM**: `ST_IDLE` → `ST_WAIT_RAND` → `ST_GEN` → `ST_SHOW` → `ST_WAIT_IN` (timeout `5000 ms`) → `ST_CHECK` → `ST_LVL_UP` (`2500 ms`) / `ST_VICTORY` / `ST_GAME_OVER`.
- **4 Mode Tingkat Kesulitan (5 Level)**:
  - `EASY`: maks 3 kombinasi (`480 ms` ON / `160 ms` OFF)
  - `NORMAL`: maks 4 kombinasi (`420 ms` ON / `140 ms` OFF)
  - `HARD`: maks 6 kombinasi (`360 ms` ON / `120 ms` OFF)
  - `IMPOSSIBLE`: maks 6 kombinasi (`110 ms` ON / `55 ms` OFF)
- **Dual Timer + Non-Blocking Buzzer**:
  - `TIM2` (32-bit, 1 MHz / 1 µs *free-running*): Timestamp *reaction time* via `EXTI15_10` & *seed* PRNG *32-bit Galois LFSR*.
  - `TIM3` (16-bit, 1 ms *periodic IRQ*): Penjadwalan FSM, timeout `5000 ms`, dan *asymmetric debounce + anti-double-touch* (`PRESS_DEB_MS = 10 ms`, `REL_DEB_MS = 50 ms`, `BTN_COOLDOWN_MS = 140 ms`).
  - `TIM4` (16-bit *IRQ*): Pembangkit nada & *SFX sequencer* buzzer pasif pada `PA5` (nada warna + `sfx_start`, `sfx_coin`, `sfx_lvl_ok`, `sfx_victory`, `sfx_pacman_death`), atau mode buzzer aktif DC melalui flag `BUZZER_PASSIVE=0`.
- **LCD 16x2 I2C1 Vertikal 90° (`PCF8574`)**: Mode tampilan vertikal (`LCD_VERT_CW=1`) dengan custom font 5×5 pada CGRAM, **auto-deteksi alamat I2C** (`0x4E` / `0x7E` / `0x20–0x27` / `0x38–0x3F`), `i2c_bus_recover()` 16-clock SCL, dan *bounded timeout guard* + `SWRST`.
- **USART1 Telemetry & Remote Control (`115200 bps 8N1`)**: Ring buffer TX/RX berbasis interrupt (`USART1_IRQHandler`) untuk mengirim JSON status real-time ke Web Console dan menerima input tombol via serial (`1`–`4`, `r`/`R`).

---

## 2. Pin Mapping Hardware (STM32F411CEUx BlackPill)

| Pin STM32 | Terhubung ke | Fungsi | Konfigurasi Register |
|---|---|---|---|
| `PB6` | LCD `SCL` | I2C1 Clock | `AF4`, Open-Drain, Ext Pull-Up 4.7kΩ ke `+5V` |
| `PB7` | LCD `SDA` | I2C1 Data | `AF4`, Open-Drain, Ext Pull-Up 4.7kΩ ke `+5V` |
| `PA1` | LED Biru (`D1`) | Indikator Warna 0 (`c=0`) | GPIO Push-Pull, Active-High |
| `PA2` | LED Kuning (`D2`) | Indikator Warna 2 (`c=2`) | GPIO Push-Pull, Active-High (`LED_SWAP_PA2_PA3=1`) |
| `PA3` | LED Hijau (`D3`) | Indikator Warna 1 (`c=1`) | GPIO Push-Pull, Active-High (`LED_SWAP_PA2_PA3=1`) |
| `PA4` | LED Merah (`D4`) | Indikator Warna 3 (`c=3`) | GPIO Push-Pull, Active-High |
| `PA5` | Buzzer (`BZ1`) | Audio Feedback | GPIO Push-Pull (`TIM4` toggle / DC) |
| `PA9` | USB-UART `RX` | `USART1_TX` (115200 bps) | `AF7`, Push-Pull |
| `PA10` | USB-UART `TX` | `USART1_RX` (115200 bps) | `AF7`, Pull-Up |
| `PB10` | Tombol Start/Reset | Reset ke Menu / IDLE | Input Pull-Up, Falling-Edge `EXTI10` (ke `GND`) |
| `PB12` | Tombol Biru (`SW1`) | Input Warna 0 / `EASY` | Input Pull-Up, Falling-Edge `EXTI12` (ke `GND`) |
| `PB13` | Tombol Hijau (`SW2`) | Input Warna 1 / `NORMAL` | Input Pull-Up, Falling-Edge `EXTI13` (ke `GND`) |
| `PB14` | Tombol Kuning (`SW3`) | Input Warna 2 / `HARD` | Input Pull-Up, Falling-Edge `EXTI14` (ke `GND`) |
| `PB15` | Tombol Merah (`SW4`) | Input Warna 3 / `IMPOSSIBLE` | Input Pull-Up, Falling-Edge `EXTI15` (ke `GND`) |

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

> **Catatan Hardware:** Alamat I2C LCD terdeteksi otomatis saat power-on. Jika orientasi header LCD vertikal berada di kiri (`90° CCW`), ubah `#define LCD_VERT_CW 1U` menjadi `0U`. Jika rangkaian fisik memakai pasangan `PA2=Hijau, PA3=Kuning`, ubah `#define LED_SWAP_PA2_PA3 1U` menjadi `0U`.

---

## 4. Web Console & Desktop UI (`ui/`)

Antarmuka pendamping tersedia di folder `ui/` untuk memantau game, live serial monitor, dan memutar efek suara tersinkronisasi (`ui/sounds/*.wav`) via USB-UART `115200 bps`:

- **Web Console (Rekomendasi, Zero-Python fallback)**:
  Jalankan [`ui/start_ui.bat`](ui/start_ui.bat) lalu buka `http://127.0.0.1:8765/index.html` di **Chrome / Edge** (Web Serial API). Jika Python tidak terpasang, `start_ui.bat` otomatis memakai server HTTP built-in Windows PowerShell ([`ui/serve_win.ps1`](ui/serve_win.ps1)).
- **Desktop UI (Alternatif Python)**:
  Jalankan [`ui/vertical_lcd_ui.py`](ui/vertical_lcd_ui.py) (`tkinter` + Win32 COM API, tanpa library tambahan).

---

## 5. Data Sampling Logic Analyzer / PulseView (`datasamples/`)

Folder `datasamples/` menyimpan hasil tangkapan sinyal hardware (`*.sr` + `*.pvs` untuk dibuka di **sigrok PulseView**) pada berbagai skenario uji:

| Skenario Uji | File Capture (`datasamples/`) |
|---|---|
| Uji dasar & sampling awal | `tes_4_50msamples.sr`, `tes_5_100msamples.*`, `tes_7_200msamples.*` |
| Uji menang & buzzer kalah ditunggu | `tes_6_100msamplesmenang.*`, `tes_8_200msamplesbuzzerkalahditunggu.*`, `tes_9_200msamplesmenang.*` |
| Transisi `IDLE` → Menang / Kalah / Timeout | `tes_10_200msamplesidle+kalah.*`, `tes_11_200msamplesidle+menang.*`, `tes_12_100msamplesidle+timeout.*` |
| Mode `NORMAL` (`IDLE` + Menang / Kalah) | `tesnormal_1_200msamplesidle+menang.*`, `tesnormal_2_200msamplesidle+kalah.*` |
| Mode `HARD` (`IDLE` + Menang / Kalah) | `teshard_1_200msamplesidle+menang.*`, `teshard_2_200msamplesidle+kalah.*` |
| Mode `IMPOSSIBLE` (Menang lalu kalah / Kalah) | `tesimpos_1_200msamplesidle+menangthenkalahcutoffditengah.*`, `tesimpos_2_200msamplesidle+kalah.*` |

---

## 6. Struktur Direktori
- `platformio.ini` — Konfigurasi PlatformIO (`board = blackpill_f411ce`, `framework = cmsis`, `upload_protocol = stlink`)
- `src/main.c` — Firmware utama register-based CMSIS C (dikompilasi oleh PlatformIO)
- `src/*.s`, `inc/`, `linker/`, `Makefile` — Implementasi pembanding 100% Bare-Metal GNU ARM Thumb-2 Assembly
- `ui/` — Web Console ([`index.html`](ui/index.html), [`start_ui.bat`](ui/start_ui.bat), [`serve_win.ps1`](ui/serve_win.ps1)), Desktop UI ([`vertical_lcd_ui.py`](ui/vertical_lcd_ui.py)), dan audio (`sounds/`)
- `datasamples/` — Rekaman sinyal Logic Analyzer (`.sr`) dan sesi PulseView (`.pvs`)
- `docs/` — Dokumentasi laporan (Bab II, Bab III, Bab IV diagram & PlantUML, Bab V tabel register RM0383, Bab VI test plan)
