# BAB II LANDASAN TEORI

*(Seluruh subbab telah disesuaikan persis dengan struktur template laporan: subbab "jika digunakan" yang tidak dipakai — UART, SPI, dan ADC — dihapus; setiap subbab memakai sitasi `[n]`, diakhiri daftar register yang benar-benar dipakai, serta dihubungkan langsung ke Subbab Bab V yang mengonfigurasinya.)*

---

## 2.1 Mikrokontroler STM32F411

Proyek *Color Pattern Memorization* menggunakan papan pengembangan **WeAct Studio BlackPill V2.0** berbasis mikrokontroler **STM32F411CEUx**. Mikrokontroler ini ditenagai inti prosesor 32-bit **ARM Cortex-M4F** dengan arsitektur *Harvard*, himpunan instruksi **Thumb-2**, unit *Floating-Point* presisi tunggal (FPU), serta instruksi DSP [1], [2]. Dari sisi kapasitas dan sumber daya *on-chip*, STM32F411CEUx mendukung frekuensi kerja maksimum hingga **100 MHz**, dilengkapi memori **Flash 512 KB** (`0x08000000–0x0807FFFF`) dan **SRAM 128 KB** (`0x20000000–0x2001FFFF`), serta beragam *peripheral* terintegrasi meliputi **8 buah timer** (1 *advanced timer* `TIM1` dan 7 *general-purpose timer* `TIM2–TIM5`, `TIM9–TIM11`), **3 kanal I2C**, **3 USART**, **5 SPI**, dan **1 modul ADC 12-bit** (16 kanal) [1].

Distribusi sinyal *clock* dari sumber osilator menuju inti prosesor dan bus *peripheral* dikendalikan oleh modul **RCC (*Reset and Clock Control*)**. Karena nilai *prescaler* timer (`PSC`) dan pembagi kecepatan I2C (`CCR`, `TRISE`) bergantung langsung pada frekuensi bus, perancangan ini menetapkan sumber *clock* internal **HSI (*High-Speed Internal RC Oscillator*) 16 MHz** tanpa menggunakan PLL, dengan seluruh pembagi bus (`HPRE`, `PPRE1`, `PPRE2`) bernilai `/1` [1]. Konfigurasi ini memastikan seluruh domain *clock* (`SYSCLK`, `HCLK`, `PCLK1`, `PCLK2`, dan `TIMCLK`) bernilai bulat eksak **16 MHz**, sehingga bebas galat pembulatan untuk resolusi timer $1\,\mu\text{s}$ dan komunikasi I2C $100\text{ kHz}$. Diagram pohon *clock* yang digunakan diperlihatkan pada **Gambar 2.1**.

![Gambar 2.1 — Diagram Pohon Clock STM32F411CEUx (HSI 16 MHz)](diagrams/fig2_1_clock_tree.png)

```mermaid
flowchart LR
    HSI["HSI RC Internal\n16 MHz (RCC_CR.HSION=1)"] --> MUX["SW = 00\n(RCC_CFGR)"]
    MUX --> SYS["SYSCLK\n16 MHz"]
    SYS --> AHB["AHB Prescaler /1\n(HPRE = 0)"]
    AHB --> HCLK["HCLK = 16 MHz\nCPU Cortex-M4, GPIOA, GPIOB"]
    HCLK --> APB1["APB1 Prescaler /1\n(PPRE1 = 0)"]
    HCLK --> APB2["APB2 Prescaler /1\n(PPRE2 = 0)"]
    APB1 --> P1["PCLK1 = 16 MHz\nI2C1 (100 kHz)"]
    APB1 --> T1["APB1 Timer x1\nTIMCLK = 16 MHz\nTIM2 (1us), TIM3 (1ms), TIM4"]
    APB2 --> P2["PCLK2 = 16 MHz\nSYSCFG, EXTI"]
```

Setiap pengaktifan *clock peripheral* pada register `RCC_AHB1ENR`, `RCC_APB1ENR`, dan `RCC_APB2ENR` diikuti pembacaan ulang (*dummy read*) dan instruksi penghalang memori `DSB` agar sinyal *clock* stabil sebelum register *peripheral* diakses [1], [2].

**Daftar Register yang Digunakan:** `RCC_CR`, `RCC_CFGR`, `RCC_AHB1ENR`, `RCC_APB1ENR`, dan `RCC_APB2ENR` (konfigurasi lengkap beserta nilai bitmask dijabarkan pada **Bab V Subbab 5.2.1**).

---

## 2.2 Komunikasi Serial

### 2.2.1 Protokol I2C

**I2C (*Inter-Integrated Circuit*)** merupakan protokol komunikasi serial sinkron *half-duplex* dua kabel yang terdiri atas jalur *clock* (**`SCL`**) dan jalur data dua arah (**`SDA`**) [1]. Kedua jalur bersifat *open-drain* dan ditarik ke tegangan logika tinggi melalui resistor *pull-up* eksternal ($4{,}7\text{ k}\Omega$ ke $+5\text{ V}$), sehingga banyak perangkat dapat terhubung pada bus yang sama tanpa saling merusak. Setiap transaksi diawali kondisi **START** (transisi jatuh `SDA` saat `SCL` tinggi), pengiriman **alamat *slave* 7-bit** beserta 1 bit arah tulis (`0`), verifikasi bit **ACK/NACK**, transmisi byte data 8-bit, dan diakhiri kondisi **STOP** (transisi naik `SDA` saat `SCL` tinggi) [1].

Pada STM32F411CEUx, kanal **`I2C1`** terhubung ke bus **APB1** dengan $f_{\text{PCLK1}} = 16\text{ MHz}$ ($T_{\text{PCLK1}} = 62{,}5\text{ ns}$). Untuk beroperasi pada **Standard Mode 100 kHz** ($T_{\text{high}} = T_{\text{low}} = 5\,\mu\text{s}$ dan waktu naik maksimum $t_{r(\max)} = 1000\text{ ns}$), nilai register pembangkit *clock* dihitung sebagai [1]:

$$\text{I2C\_CR2.FREQ} = 16\ (\text{0x10})$$

$$\text{I2C\_CCR} = \frac{T_{\text{high}}}{T_{\text{PCLK1}}} = \frac{5000\text{ ns}}{62{,}5\text{ ns}} = 80\ (\text{0x50}, \text{F/S}=0)$$

$$\text{I2C\_TRISE} = \frac{t_{r(\max)}}{T_{\text{PCLK1}}} + 1 = \frac{1000\text{ ns}}{62{,}5\text{ ns}} + 1 = 17\ (\text{0x11})$$

Dalam mode *Master Transmitter*, setelah flag alamat **`SR1.ADDR`** aktif, perangkat lunak wajib menjalankan sekuens **membaca `I2C1_SR1` diikuti membaca `I2C1_SR2`** agar flag `ADDR` terhapus dan transmisi data dapat dilanjutkan [1]. Untuk menjamin reliabilitas sistem (**0% *hang***), setiap penantian status (`BUSY`, `SB`, `ADDR`, `TXE`, `BTF`) dibatasi *bounded timeout counter* (`50.000` iterasi $\approx 12\text{ ms}$), dilengkapi deteksi NACK (`SR1.AF`), serta mekanisme pemulihan *software reset* (`I2C1_CR1.SWRST`) apabila jalur I2C terlepas atau macet.

Bus I2C1 digunakan untuk mengendalikan modul **LCD 16x2 (`LCD-016N002L`)** berbasis pengendali **HD44780** melalui IC ekspander I/O 8-bit **PCF8574AP** [3], [4]. Dengan konfigurasi pin alamat `A2=A1=A0=+5V`, PCF8574AP memiliki alamat 7-bit **`0x3F`** (alamat tulis 8-bit **`0x7E`**; opsi cadangan `0x4E` untuk PCF8574 non-A beralamat 7-bit `0x27`) [3]. Delapan keluaran PCF8574AP dipetakan ke antarmuka 4-bit HD44780 (`P0=RS`, `P1=RW`, `P2=E`, `P3=Backlight`, `P4..P7=D4..D7`), di mana setiap *nibble* dikirim memakai *strobe* 3-tahap (`E=0` $\rightarrow$ `E=1` selama $2\,\mu\text{s}$ $\rightarrow$ `E=0` dengan jeda $50\,\mu\text{s}$) guna memenuhi syarat waktu *setup* alamat ($t_{\text{AS}} \ge 40\text{ ns}$) dan lebar pulsa *enable* ($t_{\text{PW}} \ge 450\text{ ns}$) [4].

**Daftar Register yang Digunakan:** `I2C1_CR1`, `I2C1_CR2`, `I2C1_OAR1`, `I2C1_CCR`, `I2C1_TRISE`, `I2C1_DR`, `I2C1_SR1`, dan `I2C1_SR2` (konfigurasi lengkap dijabarkan pada **Bab V Subbab 5.2.3**).

*(Catatan template: Subbab 2.2.2 Protokol UART dan 2.2.3 Protokol SPI dihapus karena proyek tidak menggunakan peripheral UART maupun SPI.)*

---

## 2.3 Timer dan Counter

*General-Purpose Timer* pada STM32F411 berfungsi sebagai pencacah waktu presisi berbasis perangkat keras [1]. Sumber *clock* timer berasal dari bus APB terkait dengan aturan perangkat keras khusus: **apabila *prescaler* bus APB1/APB2 bernilai $\neq 1$, maka *clock* timer dikalikan faktor $\times 2$**; sebaliknya, bila *prescaler* bus bernilai `/1`, maka $f_{\text{TIMCLK}} = f_{\text{PCLK}}$ ($\times 1$) [1]. Karena proyek ini menggunakan `PPRE1 = /1`, seluruh timer pada APB1 (`TIM2`, `TIM3`, `TIM4`) menerima $f_{\text{TIMCLK}} = 16\text{ MHz}$.

Dalam mode ***up-counting***, pencacah (`CNT`) bertambah dari `0` hingga mencapai nilai muat-ulang otomatis (`ARR`) pada laju yang diturunkan oleh *prescaler* 16-bit (`PSC`), lalu menghasilkan ***Update Event* (`UEV`)** yang men-set flag `SR.UIF` dan memicu interupsi bila `DIER.UIE = 1` [1]. Nilai `PSC` dan `ARR` dimuat langsung ke register *shadow* melalui penulisan bit `EGR.UG = 1` saat inisialisasi. Persamaan dasar frekuensi cacah dan periode *update* adalah:

$$f_{\text{cnt}} = \frac{f_{\text{TIMCLK}}}{\text{PSC} + 1}, \qquad T_{\text{update}} = \frac{(\text{PSC} + 1)(\text{ARR} + 1)}{f_{\text{TIMCLK}}}$$

Pada STM32F411, **`TIM2` dan `TIM5` memiliki pencacah berlebar 32-bit**, sedangkan timer lainnya (`TIM3`, `TIM4`, `TIM9–TIM11`) berlebar **16-bit** [1]. Proyek ini membagi tugas ke tiga timer independen (`PSC = 15` $\Rightarrow f_{\text{cnt}} = 1\text{ MHz}$ / resolusi $1\,\mu\text{s}$):

1. **`TIM2` (32-bit, *Free-Running*, Tanpa IRQ):** Diatur dengan `PSC = 15` dan `ARR = 0xFFFFFFFF`, memberikan rentang pencacahan kontinu hingga $2^{32}\,\mu\text{s} \approx 71{,}58\text{ menit}$. `TIM2->CNT` digunakan untuk mengukur waktu reaksi pemain (*reaction time*) menggunakan pengurangan tak-bertanda 32-bit ($\Delta t = (t_{\text{btn}} - t_{\text{start}}) \bmod 2^{32}$) yang kebal *rollover* dengan target galat $< 1\%$, serta menyediakan *seed* entropi bagi PRNG.
2. **`TIM3` (16-bit, *Periodic Interrupt* 1 ms):** Diatur dengan `PSC = 15` dan `ARR = 999` sehingga memicu interupsi tepat setiap $T = (16 \times 1000) / 16\text{ MHz} = \mathbf{1{,}000\text{ ms}}$. Tick 1 ms ini menjadi basis penjadwalan *non-blocking* untuk *software debounce* ($t_{\text{stable}} = 20\text{ ms}$), jeda acak pra-pola 1000–3000 ms, durasi LED 500 ms ON / 250 ms OFF, dan *timeout* input 5000 ms.
3. **`TIM4` (16-bit, *Half-Period Toggle* Buzzer `PA5`):** Diatur dengan `PSC = 15` dan aktif hanya ketika nada berbunyi (`BUZZER_PASSIVE = 1`). Nilai `ARR` dihitung pada setengah periode gelombang persegi (*duty cycle* 50%), yaitu $\text{ARR} = \lfloor 500.000 / f_{\text{nada}} + 0{,}5 \rfloor - 1$, menghasilkan nada Biru 523 Hz (`ARR=955`), Hijau 659 Hz (`758`), Kuning 784 Hz (`637`), Merah 988 Hz (`505`), Benar 1047 Hz (`477`), dan Salah/Game Over 220 Hz (`2272`).

**Daftar Register yang Digunakan:** `TIMx_CR1`, `TIMx_PSC`, `TIMx_ARR`, `TIMx_CNT`, `TIMx_EGR`, `TIMx_DIER`, dan `TIMx_SR` untuk `TIM2`, `TIM3`, dan `TIM4` (konfigurasi lengkap dijabarkan pada **Bab V Subbab 5.2.4**).

---

## 2.4 Sistem Interrupt

Sistem interupsi pada ARM Cortex-M4 dikelola oleh **NVIC (*Nested Vectored Interrupt Controller*)** yang memetakan setiap sumber interupsi ke nomor **IRQ** dan alamat handler di dalam ***Vector Table*** (`.isr_vector` di `0x08000000`, setiap entri 4 byte pada offset $\text{0x40} + 4 \times \text{IRQ}$) [1], [2]. Pada arsitektur Thumb-2 Cortex-M4, bit-0 alamat handler pada *vector table* wajib bernilai `1` (melalui direktif `.thumb_func`) agar tidak memicu *UsageFault* (`INVSTATE`) [2].

NVIC mendukung pembagian prioritas menjadi ***preemption priority*** (kemampuan menyela ISR lain yang sedang berjalan; angka lebih kecil berarti prioritas lebih tinggi) dan ***sub-priority*** (urutan penanganan saat dua IRQ datang bersamaan) [2]. STM32F411 mengimplementasikan 4 bit MSB prioritas pada register `NVIC_IPR`. Proyek ini menerapkan tiga jalur interupsi aktif dengan hierarki prioritas:

- **`TIM3_IRQHandler` (IRQ #29, offset `0xB4`, Prioritas 1 / `0x10`):** Prioritas tertinggi agar *tick* 1 ms dan *debounce* 20 ms tidak pernah meleset akibat pantulan tombol maupun frekuensi buzzer.
- **`EXTI15_10_IRQHandler` (IRQ #40, offset `0xE0`, Prioritas 2 / `0x20`):** Menangani seluruh 5 tombol secara perangkat keras tanpa *polling* di *main loop*.
- **`TIM4_IRQHandler` (IRQ #30, offset `0xB8`, Prioritas 3 / `0x30`):** Membalik keluaran `PA5` untuk nada buzzer pasif secara atomik.

Deteksi tepi sinyal tombol dilakukan oleh pengendali **EXTI** setelah pin dipetakan melalui multiplekser **SYSCFG** [1]:
- `SYSCFG_EXTICR3` bit `[11:8] = 0b0001` (`0x0100`) menghubungkan **`PB10`** (tombol START/RESET) ke **`EXTI10`**.
- `SYSCFG_EXTICR4` bernilai `0x1111` menghubungkan **`PB12–PB15`** (4 tombol warna) ke **`EXTI12–EXTI15`**.
- Seluruh lima jalur (mask `0x0000F400`) dikonfigurasi pada tepi turun (*falling-edge*) via `EXTI_FTSR` dan dibuka pada `EXTI_IMR`.

Untuk memenuhi target **latensi interupsi tombol $< 100\,\mu\text{s}$** dan mencegah *starvation* pada sistem *real-time*, seluruh ISR dirancang ultra-singkat (**aktual $< 2\,\mu\text{s}$ pada 16 MHz**), bebas fungsi *delay* pemblokir, dan **dilarang melakukan transaksi I2C/LCD**. Pada awal `EXTI15_10_IRQHandler`, *timestamp* `TIM2->CNT` langsung dicatat, lalu flag `EXTI_PR` dihapus dengan penulisan langsung **Write-1-to-Clear (W1C)** (bukan operasi RMW `ORR`), diikuti instruksi `DSB` agar *write buffer* prosesor tidak memicu *re-entry* ganda [1], [2]. Hal serupa diterapkan pada pembersihan `TIM3_SR.UIF` dan `TIM4_SR.UIF`, sedangkan pembacaan variabel bersama antara ISR dan *main loop* diamankan menggunakan *critical section* singkat (`CPSID i` / `CPSIE i`).

**Daftar Register yang Digunakan:** `SYSCFG_EXTICR3`, `SYSCFG_EXTICR4`, `EXTI_IMR`, `EXTI_RTSR`, `EXTI_FTSR`, `EXTI_PR`, `NVIC_ISER0`, `NVIC_ISER1`, `NVIC_ICPR0`, `NVIC_ICPR1`, dan `NVIC_IPR` (konfigurasi lengkap dijabarkan pada **Bab V Subbab 5.2.5**).

---

## 2.5 Konfigurasi GPIO

Setiap pin pada port **GPIO (*General-Purpose Input/Output*)** STM32F411 dapat diprogram menjadi empat mode utama melalui `GPIOx_MODER`: **Input (`00`)**, **General-Purpose Output (`01`)**, ***Alternate Function* (`10`)**, dan **Analog (`11`)** [1]. Karakteristik elektris pin selanjutnya ditentukan oleh tipe keluaran (`GPIOx_OTYPER`: *push-pull* `0` atau *open-drain* `1`), kecepatan *slew rate* (`GPIOx_OSPEEDR`: *low*, *medium*, *fast*, *high*), resistor internal (`GPIOx_PUPDR`: *no-pull*, *pull-up*, *pull-down*), serta pemilihan fungsi alternatif 4-bit (`GPIOx_AFRL` untuk pin `0–7` dan `GPIOx_AFRH` untuk pin `8–15`) [1].

Pada proyek ini, seluruh konfigurasi register GPIO dilakukan dengan pola ***Read-Modify-Write* (RMW)** agar pin debug **SWD (`PA13/PA14`)** tidak tertimpa, dengan alokasi pin:
1. **`PA1–PA4` (LED Biru, Hijau, Kuning, Merah) & `PA5` (Buzzer):** Mode *Output Push-Pull* (`MODER=01`, `OTYPER=0`, *Medium Speed*, *No Pull*), aktif-tinggi (*Active-High*) dengan resistor pembatas arus $220\,\Omega$ pada tiap LED. Perubahan status keluaran dilakukan secara **atomik melalui `GPIOA_BSRR`** (bit `[15:0]` set, bit `[31:16]` reset; `BSx` memiliki prioritas di atas `BRx`) sehingga penulisan LED di *main loop* tidak pernah bertabrakan dengan *toggle* `PA5` di `TIM4_IRQHandler` [1].
2. **`PB6` (`I2C1_SCL`) & `PB7` (`I2C1_SDA`):** Mode *Alternate Function* **`AF4`** (`GPIOB_AFRL[31:24] = 0x44`), tipe ***Open-Drain*** (`OTYPER = 1`), *Fast Speed*, dan *No Internal Pull-Up* karena keduanya merupakan pin *5V-tolerant* (`FT`) yang telah diberi *pull-up* eksternal $4{,}7\text{ k}\Omega$ ke $+5\text{ V}$.
3. **`PB10` (Tombol START/RESET) & `PB12–PB15` (Tombol Warna `SW1–SW4`):** Mode *Input* (`MODER = 00`) dengan ***Internal Pull-Up*** (`PUPDR = 01`) karena tombol terhubung ke GND (*Active-Low*), dibaca melalui `GPIOB_IDR` saat validasi *debounce* 20 ms.

**Daftar Register yang Digunakan:** `GPIOA_MODER`, `GPIOA_OTYPER`, `GPIOA_OSPEEDR`, `GPIOA_PUPDR`, `GPIOA_ODR`, `GPIOA_BSRR`, `GPIOB_MODER`, `GPIOB_OTYPER`, `GPIOB_OSPEEDR`, `GPIOB_PUPDR`, `GPIOB_IDR`, dan `GPIOB_AFRL` (konfigurasi lengkap dijabarkan pada **Bab V Subbab 5.2.2**).

---

## 2.6 *Non-Blocking* FSM, *Software Debounce*, dan PRNG Galois LFSR

*(Catatan template: Subbab 2.6 ADC dihapus karena proyek tidak menggunakan ADC, dan digantikan landasan perangkat lunak inti yang digunakan langsung pada `src/main.c` dan `src/main.s`.)*

### 2.6.1 *Non-Blocking* 8-State *Finite State Machine* (FSM) dan *Software Debounce*
Agar antarmuka tetap responsif terhadap tombol RESET `PB10` dan batas waktu 5000 ms tanpa menghentikan CPU menggunakan *blocking delay*, kendali permainan dirancang sebagai **8-State Non-Blocking FSM** (`STATE_IDLE`, `STATE_WAIT_RANDOM`, `STATE_GEN_PATTERN`, `STATE_SHOW_PATTERN`, `STATE_WAIT_INPUT`, `STATE_CHECK_INPUT`, `STATE_LEVEL_UP`, `STATE_GAME_OVER`). Seluruh waktu tunda dihitung mundur oleh `TIM3_IRQHandler`. Pantulan mekanis tombol (*contact bounce* 1–15 ms) disaring oleh FSM *debounce* 3-state (`IDLE` $\rightarrow$ `PRESS_WAIT` 20 ms $\rightarrow$ `RELEASE_WAIT` 20 ms) sehingga setiap penekanan menghasilkan tepat satu *event* yang bersih dan tervalidasi [1].

### 2.6.2 Pembangkit Pola Acak *32-Bit Galois LFSR*
Untuk menghasilkan warna acak (`0..3`) ke dalam `pattern_buf[32]` serta jeda pra-pola acak 1000–3000 ms (FR-01) secara ringan tanpa pustaka standar C, digunakan **32-bit Galois Linear Feedback Shift Register (LFSR)** dengan polinomial primitif `0x80200003` (periode maksimal $2^{32}-1$):

$$s_{k+1} = \begin{cases} (s_k \gg 1) \oplus \text{0x80200003}, & \text{jika } (s_k \land 1) = 1 \\ s_k \gg 1, & \text{jika } (s_k \land 1) = 0 \end{cases}$$

Nilai awal (*seed*) diambil dari entropi waktu penekanan tombol START oleh pengguna melalui `TIM2->CNT ^ (ms_tick << 7)` (dengan penjaga non-nol `0xA5C35A3C`). Setiap pembangkitan warna memajukan LFSR 2 bit (`s & 3`), sedangkan jeda acak dihitung melalui $T_{\text{delay}} = 1000 + ((s \land \text{0xFFFF}) \bmod 2001)\text{ ms}$.

**Daftar Register yang Terkait:** `TIM2_CNT` (sumber entropi *seed* dan *reaction time*) serta `TIM3_SR` / `GPIOB_IDR` (basis *tick* 1 ms FSM dan *software debounce* 20 ms), yang seluruh implementasinya dijabarkan pada **Bab IV** dan **Bab V Subbab 5.2.4–5.2.5**.

---

## Daftar Pustaka Acuan Bab II

- `[1]` STMicroelectronics, *RM0383: STM32F411xC/xE Advanced ARM-Based 32-Bit MCUs Reference Manual*, Rev. 3, 2018.
- `[2]` STMicroelectronics, *PM0214: STM32 Cortex-M4 MCUs and MPUs Programming Manual*, Rev. 10, 2020.
- `[3]` NXP Semiconductors, *PCF8574; PCF8574A Remote 8-Bit I/O Expander for I2C-Bus Product Data Sheet*, Rev. 5, 2013.
- `[4]` Hitachi Ltd., *HD44780U (LCD-II) Dot Matrix Liquid Crystal Display Controller/Driver Datasheet*, ADE-207-272(Z), 1998.
