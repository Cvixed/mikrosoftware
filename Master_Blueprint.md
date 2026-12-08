# Master Blueprint: Color Pattern Memorization on STM32F411CEUx (100% Bare-Metal Assembly)

**Capstone Project Title:** *COLOR PATTERN MEMORIZATION DENGAN STM32F411: IMPLEMENTASI I2C, TIMER INTERRUPT, DAN REGISTER-BASED PROGRAMMING*  
**Target MCU:** STM32F411CEUx (BlackPill — ARM Cortex-M4F, 512 KB Flash @ `0x08000000`, 128 KB SRAM @ `0x20000000`)  
**Language & Constraint:** 100% Bare-Metal GNU ARM Thumb-2 Assembly (`.syntax unified`, `.cpu cortex-m4`, `.thumb`) using **direct RM0383 memory-mapped register programming ONLY**. Strictly NO HAL, NO SPL, NO CMSIS C wrappers.

---

## 1. Functional & Timing Compliance Matrix (Bab I & Bab III)

| Requirement | Specification | Bare-Metal Implementation Mechanism |
|---|---|---|
| **FR-01** | Start on any button in `IDLE`, wait **1000–3000 ms random delay**, then display pattern on 4 LEDs | `TIM2->CNT` seeds 32-bit Galois LFSR; `STATE_WAIT_RANDOM` counts down `1000..3000 ms` via `TIM3` 1 ms tick |
| **FR-02** | Detect all 4 color buttons (`PB12..PB15`) strictly via **falling-edge EXTI** (no main-loop button polling) | `SYSCFG_EXTICR4 = 0x1111`, `EXTI_FTSR |= 0xF000`, `EXTI15_10_IRQHandler` (IRQ #40, Prio 2) + 20 ms `TIM3` debounce |
| **FR-03** | Validate sequence; match -> level/score++ & append 1 random color; mismatch/timeout -> `GAME_OVER` | `pattern_buf[32]` in SRAM, 8-state non-blocking FSM in `src/main.s` |
| **FR-04** | Dual Timer Subsystem: `TIM2` 32-bit 1 µs free-running (< 1% error) + `TIM3` 16-bit 1 ms IRQ | `TIM2` (`PSC=15, ARR=0xFFFFFFFF`) for reaction time `t_end - t_start` & PRNG seed; `TIM3` (`PSC=15, ARR=999`) for ticks, debounce & timeouts |
| **FR-05** | 16x2 LCD over I2C1 (100 kHz) showing Level, Score, Progress, and Reaction Time cleanly | Timeout-guarded `I2C1_WriteByte` (`CR2=16, CCR=0x50, TRISE=0x11`, `0x7E` / `0x4E` fallback) + HD44780 4-bit driver |
| **FR-06** | Distinct buzzer tones on `PA5` for correct (1047 Hz), wrong/game-over (220 Hz), and playback | `TIM4` (IRQ #30, Prio 3) half-period square-wave toggle on `PA5` (`BUZZER_PASSIVE=1`) or active DC GPIO (`BUZZER_PASSIVE=0`) |
| **Latency** | Button interrupt latency **< 100 µs**, zero hang on I2C faults | Leaf `EXTI15_10_IRQHandler` (< 1.5 µs), zero I2C/delays inside ISRs, 50,000-loop timeout + `SWRST` recovery in `I2C1_WriteByte` |
| **Pacing** | LED ON **500 ms**, LED OFF gap **250 ms**, Input Timeout **5000 ms**, Debounce **`t_stable = 20 ms`** | Non-blocking `TIM3`-decremented `state_timer_ms` and `timeout_ms` counters |
| **Scope** | Single-player, volatile RAM `high_score` only (no persistent Flash/EEPROM storage) | `high_score` stored in `.bss` SRAM (resets on power cycle) |

---

## 2. System Architecture & Peripheral Allocation

```mermaid
flowchart TB
    subgraph HW["STM32F411CEUx Hardware Layer (16 MHz HSI, AHB=APB1=APB2=/1)"]
        LED["LEDs D1-D4\nPA1..PA4 Push-Pull\nActive-High (220 Ohm)"]
        BUZ["Buzzer BZ1\nPA5 Push-Pull Output\nTIM4 Toggle / Active DC"]
        BTN["Buttons SW1-SW4\nPB12..PB15 Pull-Up\nActive-Low EXTI12..15"]
        LCD["LCD 16x2 + PCF8574AP\nPB6=SCL, PB7=SDA\nI2C1 100 kHz @ 0x7E"]
        T2["TIM2 (32-bit)\n1 us Free-Running CNT\n(Pure, No IRQ)"]
        T3["TIM3 (16-bit)\n1 ms Periodic IRQ #29"]
        T4["TIM4 (16-bit)\nPassive Tone IRQ #30"]
    end

    subgraph ISR["Interrupt Layer (Zero I2C, Zero Blocking Delays)"]
        T3_ISR["TIM3_IRQHandler (0xB4, Prio 1)\nClear UIF, timers--, 20ms debounce"]
        EXTI_ISR["EXTI15_10_IRQHandler (0xE0, Prio 2)\nW1C EXTI_PR, capture TIM2->CNT,\nlatch btn, arm 20ms debounce"]
        T4_ISR["TIM4_IRQHandler (0xB8, Prio 3)\nClear UIF, toggle PA5"]
    end

    subgraph SRAM["Shared Volatile State (.bss)"]
        VARS["state_timer_ms, timeout_ms, buzzer_timer_ms,\ndebounce_cnt, btn_event_flag, btn_id,\nbtn_timestamp_us, pattern_buf[32], lfsr_state"]
    end

    subgraph APP["Foreground Super-Loop (src/main.s)"]
        FSM["8-State Non-Blocking FSM\nIDLE -> WAIT_RANDOM -> GEN_PATTERN -> SHOW_PATTERN\n-> WAIT_INPUT -> CHECK_INPUT -> LEVEL_UP / GAME_OVER"]
        I2C["Timeout-Guarded I2C1 + HD44780 Driver"]
    end

    BTN --> EXTI_ISR --> VARS
    T2 -->|"Timestamp & Seed"| EXTI_ISR
    T2 -->|"Reaction & Seed"| FSM
    T3 --> T3_ISR --> VARS
    T4 --> T4_ISR --> BUZ
    VARS --> FSM
    FSM --> LED
    FSM --> T4
    FSM --> I2C --> LCD
```

---

## 3. Verified Hardware Pin Mapping & Interrupt Vector Map

### Pinout Table
| Pin | Signal | Mode / AF | Electrical Config | Notes |
|---|---|---|---|---|
| `PA1` | `D1` (Biru) | GP Output | Push-Pull, No Pull, Active-High | 220 Ω resistor to GND |
| `PA2` | `D2` (Hijau) | GP Output | Push-Pull, No Pull, Active-High | 220 Ω resistor to GND |
| `PA3` | `D3` (Kuning) | GP Output | Push-Pull, No Pull, Active-High | 220 Ω resistor to GND |
| `PA4` | `D4` (Merah) | GP Output | Push-Pull, No Pull, Active-High | 220 Ω resistor to GND |
| `PA5` | `BZ1` (Buzzer) | GP Output | Push-Pull, Medium Speed | Toggled by `TIM4` (`BUZZER_PASSIVE=1`) or DC HIGH (`=0`) |
| `PB6` | `I2C1_SCL` | `AF4` | Open-Drain, Fast Speed, No Int Pull | Ext 4.7 kΩ pull-up to +5V (`FT` 5V-tolerant) |
| `PB7` | `I2C1_SDA` | `AF4` | Open-Drain, Fast Speed, No Int Pull | **I2C1 Errata Fix** (not `PB3`); Ext 4.7 kΩ to +5V |
| `PB12` | `SW1` (Biru) | Input + `EXTI12` | Internal Pull-Up, Active-Low | Falling-Edge (`SYSCFG_EXTICR4 = 0x1111`) |
| `PB13` | `SW2` (Hijau) | Input + `EXTI13` | Internal Pull-Up, Active-Low | Falling-Edge |
| `PB14` | `SW3` (Kuning) | Input + `EXTI14` | Internal Pull-Up, Active-Low | Falling-Edge |
| `PB15` | `SW4` (Merah) | Input + `EXTI15` | Internal Pull-Up, Active-Low | Falling-Edge |

### NVIC & Vector Table Allocation (RM0383 Table 38)
| Handler | IRQ # | Vector Offset | NVIC Register / Bit | Priority (`IPR`) | Purpose |
|---|---|---|---|---|---|
| `TIM2_IRQHandler` | 28 | `0xB0` | *(Disabled — Free-Running)* | — | Reserved slot; `TIM2` runs free at 1 MHz (1 µs) |
| `TIM3_IRQHandler` | 29 | `0xB4` | `NVIC_ISER0` bit 29 (`0x20000000`) | **Priority 1 (`0x10`)** | 1 ms system tick, timers, 20 ms debounce, buzzer auto-off |
| `TIM4_IRQHandler` | 30 | `0xB8` | `NVIC_ISER0` bit 30 (`0x40000000`) | **Priority 3 (`0x30`)** | Passive buzzer square-wave toggle on `PA5` (only when active) |
| `EXTI15_10_IRQHandler` | 40 | `0xE0` | `NVIC_ISER1` bit 8 (`0x00000100`) | **Priority 2 (`0x20`)** | Capture `TIM2->CNT`, clear `EXTI_PR` (W1C), arm 20 ms debounce |

### Buzzer Tone Table (`TIM4` @ 1 MHz Half-Period Toggle, `ARR = round(500000/f) - 1`)
| Tone ID | Event / Color | Frequency | `TIM4_ARR` | Default Duration |
|---|---|---|---|---|
| `0` | Playback Biru | 523 Hz (C5) | `955` | 500 ms |
| `1` | Playback Hijau | 659 Hz (E5) | `758` | 500 ms |
| `2` | Playback Kuning | 784 Hz (G5) | `637` | 500 ms |
| `3` | Playback Merah | 988 Hz (B5) | `505` | 500 ms |
| `4` | Correct Input | 1047 Hz (C6) | `477` | 120 ms |
| `5` | Wrong / Game Over | 220 Hz (A3) | `2272` | 600 ms |

---

## 4. Repository Layout & 5-Step Execution Plan

```text
d:\mikrotubessoftware\
├── Master_Blueprint.md
├── spec.md
├── Makefile
├── .agent/
│   ├── agents/
│   │   ├── rm0383-register-auditor.md
│   │   ├── asm-driver-engineer.md
│   │   ├── fsm-game-architect.md
│   │   ├── build-qa-debugger.md
│   │   └── report-sync-writer.md
│   └── skills/
│       ├── stm32f411-asm-baremetal/SKILL.md
│       └── systematic-hw-debugging/SKILL.md
├── inc/
│   └── stm32f411_regs.inc
├── linker/
│   └── stm32f411ce.ld
├── src/
│   ├── startup_stm32f411.s
│   ├── rcc_gpio.s
│   ├── i2c1_lcd.s
│   ├── timers_buzzer.s
│   ├── exti_nvic.s
│   └── main.s
├── build/
└── docs/
    ├── bab5_register_tables.md
    └── test_plan_bab6.md
```

1. **Step 1 (Current):** Scaffold `Master_Blueprint.md`, `spec.md`, `.agent/agents/*` (5 agents), and `.agent/skills/*` (2 skills).
2. **Step 2:** Update `inc/stm32f411_regs.inc`, `linker/stm32f411ce.ld`, `src/startup_stm32f411.s`, and `Makefile`.
3. **Step 3:** Implement `src/rcc_gpio.s`, `src/i2c1_lcd.s`, `src/timers_buzzer.s`, and `src/exti_nvic.s` with RM0383 citations.
4. **Step 4:** Implement `src/main.s` with the full 8-state Color Pattern Memorization FSM.
5. **Step 5:** Run `@rm0383-register-auditor` and `@build-qa-debugger` to build/verify `.elf`/`.bin`/`.lst`, then output `docs/bab5_register_tables.md` and `docs/test_plan_bab6.md`.
