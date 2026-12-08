# Bab VI: Rencana & Matriks Pengujian Sistem (*Test Plan*)

Dokumen ini memetakan seluruh skenario pengujian **Unit Test**, **Integration Test**, dan **System Test** terhadap persyaratan fungsional (**FR-01 s.d. FR-06**) serta target performa Bab I & Bab III untuk **Color Pattern Memorization pada STM32F411CEUx**.

---

## 6.1 Pengujian Unit (*Unit Testing*)

| ID | Modul / Sub-Sistem | Alat Ukur & Probe | Prosedur Pengujian | Kriteria Lulus (*Pass Criteria*) | Status |
|---|---|---|---|---|---|
| **UT-01** | **Vector Table & Boot** (`startup_stm32f411.s` / `firmware.elf`) | `arm-none-eabi-objdump`, ST-Link V2 | Jalankan `make verify-vectors` dan cek alamat pada `0x08000000`, `0x08000004`, `0x080000B4`, `0x080000B8`, `0x080000E0`. | `_estack = 0x20020000`; seluruh alamat handler bernilai **ganjil** (bit 0 = 1, Thumb mode); tidak terjadi *HardFault* saat reset. | `[x] VERIFIED (ELF)` |
| **UT-02** | **EXTI12..15 & Software Debounce (`t_stable = 20 ms`)** | Logic Analyzer pada `PB12..PB15` + breakpoint/counter `btn_event_flag` | Tekan masing-masing tombol `SW1..SW4` 20x (termasuk tekanan cepat & menahan tombol > 1 detik). Amati *contact bounce* mekanis. | *Bounce* < 20 ms ditolak 100%; 1 tekanan menghasilkan tepat **1 event** (`btn_event_flag = 1`); menahan tombol tidak memicu *double trigger*. | `[ ] LAB` |
| **UT-03** | **Akurasi Timer `TIM2` (1 µs Free-Running)** | Stopwatch / Logic Analyzer (pulsa acuan 1,000 s & 5,000 s) | Ukur selisih `TIM2->CNT` (`t_end - t_start`) terhadap interval referensi 1 s, 3 s, dan 5 s (uji juga kondisi simulasi *wrap-around*). | Galat pengukuran **< 1%** terhadap referensi; pengurangan *unsigned 32-bit* bebas galat saat *rollover*. | `[ ] LAB` |
| **UT-04** | **Akurasi Tick `TIM3` (1,000 ms Periodic IRQ)** | Osiloskop / Logic Analyzer | Amati interval `ms_tick` selama 10.000 tick (10 s) dan ukur durasi `PATTERN_ON_MS = 500 ms`, `PATTERN_OFF_MS = 250 ms`, dan `INPUT_TIMEOUT_MS = 5000 ms`. | Periodisitas `TIM3` = $1{,}000\text{ ms} \pm 1\%$; error waktu *pacing* dan *timeout* **< 1%** (dalam toleransi HSI 16 MHz). | `[ ] LAB` |
| **UT-05** | **Latensi Interupsi Tombol (`EXTI15_10`)** | Logic Analyzer / Osiloskop / DWT `CYCCNT` | Ukur jeda waktu dari tepi turun (`falling edge`) `PB12` hingga selesai `EXTI15_10_IRQHandler`. | Latensi eksekusi **< 100 µs** (target desain aktual < 2 µs pada 16 MHz, nol I2C & nol *delay* di dalam ISR). | `[ ] LAB` |
| **UT-06** | **Komunikasi I2C1 100 kHz & LCD 16x2** | Logic Analyzer pada `PB6` (SCL) & `PB7` (SDA) | Tangkap transaksi `LCD_Init` dan `LCD_PrintStr("COLOR MEMORY")`. | Frekuensi SCL $100\text{ kHz} \pm 2\%$, ACK valid pada `0x7E` (atau `0x4E` fallback), tampilan 2 baris bersih tanpa karakter acak/korup. | `[ ] LAB` |
| **UT-07** | **Umpan Balik Buzzer `PA5` (`TIM4` / Active)** | Osiloskop pada `PA5` + Uji Audio | Uji `Buzzer_PlayTone` untuk seluruh ID `0..5` (Biru 523 Hz, Hijau 659 Hz, Kuning 784 Hz, Merah 988 Hz, Correct 1047 Hz 120 ms, Error 220 Hz 600 ms). | Frekuensi sesuai tabel `TIM4_ARR` ($\pm 1\%$), duty 50%, `PA5` kembali LOW setelah durasi habis, LED `PA1..PA4` tidak berkedip (atomic `BSRR`). | `[ ] LAB` |

---

## 6.2 Pengujian Integrasi (*Integration Testing* — Target Reliabilitas 0% Hang)

| ID | Skenario Integrasi | Prosedur Pengujian | Kriteria Lulus (*Pass Criteria*) | Status |
|---|---|---|---|---|
| **IT-01** | **Konkurensi I2C1 + EXTI15_10 + TIM2 + TIM3** | Tekan tombol `SW1..SW4` berulang kali tepat saat LCD sedang melakukan pembaruan teks via I2C1 dan `TIM2` berjalan. | Tidak ada *deadlock*, karakter LCD tidak rusak (*no corruption*), *timestamp* `TIM2->CNT` tetap terekam akurat oleh `EXTI15_10` (Prio 2), dan *tick* `TIM3` (Prio 1) tidak terhenti. | `[ ] LAB` |
| **IT-02** | **Ketahanan Gangguan Bus I2C (*Hang Immunity*)** | Cabut kabel `PB7` (SDA) atau `PB6` (SCL) saat permainan sedang berjalan, tekan tombol beberapa kali, lalu pasang kembali. | CPU **tidak pernah *hang*** (`I2C1_WriteByte` keluar lewat *timeout guard* 50k loop + `SWRST`), LED & buzzer tetap merespons penuh sesuai FSM. | `[ ] LAB` |
| **IT-03** | **Isolasi Input Saat `WAIT_RANDOM` & `SHOW_PATTERN`** | Tekan tombol sembarangan secara agresif selama jeda acak 1–3 s (`STATE_WAIT_RANDOM`) dan saat pola LED sedang diputar (`STATE_SHOW_PATTERN`). | Tombol liar diabaikan (`btn_flush_events` sebelum masuk `WAIT_INPUT`); pemain tidak langsung dinyatakan *Game Over* secara tidak adil. | `[ ] LAB` |
| **IT-04** | **Stres Multi-Level Kontinu** | Mainkan 10+ sesi berturut-turut hingga Level 8+, uji *Game Over* karena salah tombol maupun *Timeout*, lalu ulangi dari `IDLE`. | 0% *hang*, tidak ada *memory leak* / *stack overflow*, RAM `high_score` tersimpan selama daya menyala dan kembali `00` setelah *power cycle* (sesuai Bab 1.4). | `[ ] LAB` |

---

## 6.3 Pengujian Sistem (*System Testing* — Traceability FR-01 s.d. FR-06)

| ID | Ref. FR | Skenario End-to-End | Ekspektasi Output Perangkat Keras & LCD 16x2 | Status |
|---|---|---|---|---|
| **ST-01** | **FR-01** | Dari `STATE_IDLE` (`"COLOR MEMORY"` / `"ANY KEY HI-SC:00"`), tekan salah satu tombol warna. Ulangi 5 kali & ukur jeda sebelum LED pertama menyala. | LCD berubah menjadi `"GET READY..."`, sistem menunggu jeda acak bervariasi antara **1000 ms – 3000 ms**, lalu memutar pola LED (500 ms ON / 250 ms OFF). | `[ ] LAB` |
| **ST-02** | **FR-02** | Tekan setiap tombol warna (`SW1` Biru, `SW2` Hijau, `SW3` Kuning, `SW4` Merah) pada `STATE_WAIT_INPUT`. | Setiap penekanan terdeteksi penuh via `EXTI15_10_IRQHandler` (tanpa polling tombol di *main loop*), menyalakan kilas LED warna bersangkutan selama 120 ms. | `[ ] LAB` |
| **ST-03** | **FR-03** | (a) Masukkan urutan benar untuk Level 1 -> Level 2 -> Level 3.<br>(b) Pada Level 3, tekan warna salah pada langkah ke-2. | (a) Tiap level selesai menampilkan `"CORRECT! LVL UP"`, `SCR` & `HI` bertambah, panjang pola bertambah 1 warna acak.<br>(b) Salah warna langsung masuk `"GAME OVER!"`, LED Merah menyala, nada 220 Hz berbunyi 600 ms. | `[ ] LAB` |
| **ST-04** | **FR-04** | (a) Uji kecepatan respon 1 s & 3 s pada `WAIT_INPUT`.<br>(b) Biarkan tidak menekan tombol apa pun pada `WAIT_INPUT`. | (a) LCD menampilkan `T:XXXms` dengan galat **< 1%** dibanding stopwatch.<br>(b) Tepat pada **5000 ms** (`±50 ms`), sistem berpindah ke `"TIME OUT!"` (`GAME_OVER`) + LED Merah + buzzer 220 Hz. | `[ ] LAB` |
| **ST-05** | **FR-05** | Amati tampilan LCD 16x2 pada seluruh 8 state FSM (`IDLE`, `WAIT_RANDOM`, `GEN_PATTERN`, `SHOW_PATTERN`, `WAIT_INPUT`, `CHECK_INPUT`, `LEVEL_UP`, `GAME_OVER`). | Seluruh baris menampilkan Level (`LVL:XX`), Score (`SCR:XX`), High Score (`HI:XX`), dan progres input (`IN:X/Y T:XXXms`) dengan rapi maksimal 16 karakter tanpa terpotong atau korup. | `[ ] LAB` |
| **ST-06** | **FR-06** | Dengarkan keluaran buzzer `PA5` saat pemutaran pola, input benar, dan input salah / timeout. | Nada tiap warna berbeda (523/659/784/988 Hz), input benar berbunyi *beep* tinggi 1047 Hz (120 ms), salah/timeout berbunyi nada rendah 220 Hz (600 ms). | `[ ] LAB` |
