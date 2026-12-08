# Bab 4: Diagram Arsitektur, Flowchart Sistem, & Finite State Machine

Seluruh diagram pada bab ini disinkronisasi **1:1** dengan kode assembly bare-metal final pada direktori `src/` dan telah diekspor dalam format siap-cetak **Vector PDF** dan **300-DPI PNG** di folder `docs/diagrams/`:

| Gambar | Deskripsi | PNG (300 DPI) | Vector PDF |
|---|---|---|---|
| **Gambar 4.1** | Boot `Reset_Handler`, Inisialisasi Peripheral, & Super-Loop FSM | [fig4_1_main_flowchart.png](diagrams/fig4_1_main_flowchart.png) | [fig4_1_main_flowchart.pdf](diagrams/fig4_1_main_flowchart.pdf) |
| **Gambar 4.2** | Finite State Machine 7-State Non-Blocking (*Color Memory Pattern*) | [fig4_2_fsm_state_diagram.png](diagrams/fig4_2_fsm_state_diagram.png) | [fig4_2_fsm_state_diagram.pdf](diagrams/fig4_2_fsm_state_diagram.pdf) |
| **Gambar 4.3** | Arsitektur Dual-ISR (`EXTI15_10` & `TIM3`) + Debounce 20 ms | [fig4_3_isr_debounce_flowchart.png](diagrams/fig4_3_isr_debounce_flowchart.png) | [fig4_3_isr_debounce_flowchart.pdf](diagrams/fig4_3_isr_debounce_flowchart.pdf) |
| **Gambar 4.4** | Protokol I2C1 Master TX Berbatas Timeout & Pemulihan NACK/Hang | [fig4_4_i2c1_tx_flowchart.png](diagrams/fig4_4_i2c1_tx_flowchart.png) | [fig4_4_i2c1_tx_flowchart.pdf](diagrams/fig4_4_i2c1_tx_flowchart.pdf) |
| **Kompilasi** | Seluruh 4 Gambar dalam Satu Dokumen PDF Multi-Halaman | — | [Bab4_All_Flowcharts.pdf](diagrams/Bab4_All_Flowcharts.pdf) |

> **Reproducibility:** Seluruh diagram PDF/PNG dapat di-regenerate kapan saja melalui skrip [generate_diagrams.py](scripts/generate_diagrams.py) menggunakan `python docs/scripts/generate_diagrams.py`.

---

## 4.1 Flowchart Boot & Foreground Super-Loop (`src/startup_stm32f411.s` & `src/main.s`)

![Gambar 4.1 — Startup & Foreground Super-Loop](diagrams/fig4_1_main_flowchart.png)

```mermaid
flowchart TD
    RST(["Reset_Handler @ 0x08000004\nMSP = 0x20020000 | CPSID i"])
    RAM["Copy .data (Flash -> SRAM)\nZero .bss | DSB / ISB"]
    RCC["rcc_gpio_init()\nHSI 16 MHz, PA1-5, PB6-7 AF4 OD, PB12-15 PU"]
    TIM["timers_init()\nTIM5 1us | TIM2 1MHz PWM | TIM3 1ms IRQ"]
    I2C["i2c1_init() & lcd_init()\n100 kHz (CCR=0x50, TRISE=0x11) | HD44780 4-bit"]
    NVIC["exti_nvic_init()\nEXTICR4=0x1111, FTSR, TIM3(P1), EXTI(P2), CPSIE i"]
    INIT["fsm_transition(STATE_IDLE)"]
    LOOP{"main_fsm_loop\nDispatch fsm_state (0..6)"}

    RST --> RAM --> RCC --> TIM --> I2C --> NVIC --> INIT --> LOOP
    LOOP -->|"0"| S0["STATE_IDLE"]
    LOOP -->|"1"| S1["STATE_GEN_PATTERN"]
    LOOP -->|"2"| S2["STATE_SHOW_PATTERN"]
    LOOP -->|"3"| S3["STATE_WAIT_INPUT"]
    LOOP -->|"4"| S4["STATE_CHECK_INPUT"]
    LOOP -->|"5"| S5["STATE_LEVEL_UP"]
    LOOP -->|"6"| S6["STATE_GAME_OVER"]

    S0 & S1 & S2 & S3 & S4 & S5 & S6 --> LOOP
```

---

## 4.2 Diagram State Machine 7-State Non-Blocking (`src/main.s`)

![Gambar 4.2 — 7-State Color Memory Pattern FSM](diagrams/fig4_2_fsm_state_diagram.png)

```mermaid
stateDiagram-v2
    [*] --> STATE_IDLE
    STATE_IDLE --> STATE_GEN_PATTERN : Any debounced button\n(Seed LFSR = TIM5->CNT, level = 1)
    STATE_GEN_PATTERN --> STATE_SHOW_PATTERN : LFSR -> pattern_buf[level-1]\n(400 ms pre-pause)
    STATE_SHOW_PATTERN --> STATE_WAIT_INPUT : All steps shown\n(Flush stale btn_event)
    STATE_WAIT_INPUT --> STATE_CHECK_INPUT : Debounced button pressed\n(Save RT via TIM5->CNT)
    STATE_WAIT_INPUT --> STATE_GAME_OVER : 5000 ms timeout expired
    STATE_CHECK_INPUT --> STATE_GAME_OVER : Mismatch\n(btn != pattern_buf[seq_idx])
    STATE_CHECK_INPUT --> STATE_WAIT_INPUT : Match & seq_idx < level\n(200 ms LED/tone feedback)
    STATE_CHECK_INPUT --> STATE_LEVEL_UP : Match & seq_idx == level
    STATE_LEVEL_UP --> STATE_GEN_PATTERN : 3-note chime done\n(Update HI, level++ max 32)
    STATE_GAME_OVER --> STATE_IDLE : 800 ms lockout elapsed\n+ any debounced button
```

---

## 4.3 Flowchart Dual-ISR Non-Blocking & Debounce 20 ms (`src/exti_nvic.s`)

![Gambar 4.3 — Dual-ISR EXTI15_10 & TIM3 Architecture](diagrams/fig4_3_isr_debounce_flowchart.png)

```mermaid
flowchart LR
    subgraph EXTI["EXTI15_10_IRQHandler (IRQ #40, 0xE0, Prio 2)"]
        E0(["Entry: SW1..SW4 Falling Edge"])
        E1{"EXTI_PR & 0xF000 != 0?"}
        E2["Write-1-to-Clear EXTI_PR"]
        E3{"debounce_state == 0?"}
        E4["debounce_timer = 20 (FIRST)\ndebounce_state = 1 (Race-Safe)"]
        E5(["DSB -> BX lr (< 1 us)"])
        E0 --> E1
        E1 -- Yes --> E2 --> E3
        E1 -- No --> E5
        E3 -- Yes --> E4 --> E5
        E3 -- No --> E5
    end

    subgraph TIM3["TIM3_IRQHandler (IRQ #29, 0xB4, Prio 1)"]
        T0(["Entry: 1.000 ms Period"])
        T1["TIM3_SR = 0 (Clear UIF)\nms_tick++"]
        T2["If tone_timer_ms > 0: dec\nOn 0 -> Mute TIM2 / PA5"]
        T3{"debounce_state?"}
        T4["State 1: timer--\nAt 0: ~GPIOB_IDR[15:12]\nRBIT+CLZ -> latch 0..3, st=2"]
        T5["State 2: Wait all HIGH\nfor 20 ms -> st=0 (IDLE)"]
        T6(["DSB -> BX lr (~2 us)"])
        T0 --> T1 --> T2 --> T3
        T3 -- "0 (IDLE)" --> T6
        T3 -- "1 (PRESS)" --> T4 --> T6
        T3 -- "2 (REL)" --> T5 --> T6
    end
```

---

## 4.4 Flowchart Transaksi I2C1 Master TX Berbatas Timeout (`src/i2c1_lcd.s`)

![Gambar 4.4 — Timeout-Guarded I2C1 Master TX](diagrams/fig4_4_i2c1_tx_flowchart.png)

```mermaid
flowchart TD
    I0(["i2c1_write_byte(r0 = data)"])
    I1["1. Poll SR2.BUSY == 0 (timeout 50k)"]
    I2["2. CR1.START = 1 -> Poll SR1.SB == 1"]
    I3["3. DR = 0x7E -> Poll SR1.ADDR or SR1.AF"]
    I4["4. Clear ADDR: Read SR1 -> Read SR2"]
    I5["5. Poll SR1.TXE == 1 -> DR = data"]
    I6["6. Poll SR1.BTF == 1 -> CR1.STOP = 1"]
    OK(["Return r0 = 0 (ACK OK)"])
    NACK["Clear SR1.AF -> CR1.STOP = 1"]
    RST["CR1.STOP -> i2c1_init() (SWRST)"]
    ERR(["Return r0 = 1 (Recovered)"])

    I0 --> I1 --> I2 --> I3 --> I4 --> I5 --> I6 --> OK
    I1 & I2 -- Timeout --> RST --> ERR
    I3 & I5 & I6 -- "SR1.AF (NACK)" --> NACK --> ERR
```
