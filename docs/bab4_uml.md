# Kode UML (PlantUML) — Color Memory Pattern STM32F411CEUx

Seluruh file PlantUML (`.puml`) di bawah ini sudah menggunakan tema akademik bersih (`linetype ortho`, palet navy/slate cetak-aman, tanpa gradien/shadow) dan disinkronisasi 1:1 dengan kode assembly pada direktori `src/`:

| No | Jenis Diagram UML | File Sumber `.puml` | Cakupan |
|---|---|---|---|
| **1** | **UML State Machine Diagram** | [01_state_machine_fsm.puml](uml/01_state_machine_fsm.puml) | 7-State Non-Blocking FSM (`S0 IDLE` s.d. `S6 GAME_OVER`), guard transisi, timeout `5000 ms`, lockout `800 ms`. |
| **2** | **UML Activity Diagram (Swimlanes)** | [02_activity_main_isr.puml](uml/02_activity_main_isr.puml) | Alur `Reset_Handler` -> init peripheral -> super-loop `main.s` serta swimlane `EXTI15_10_IRQHandler` & `TIM3_IRQHandler` (debounce 20 ms). |
| **3** | **UML Sequence Diagram** | [03_sequence_gameplay_isr.puml](uml/03_sequence_gameplay_isr.puml) | Interaksi *end-to-end* pemain -> `EXTI15_10` -> `TIM3` -> Shared SRAM `.bss` -> `main.s` -> `GPIOA`/`TIM2`/`I2C1` LCD. |
| **4** | **UML Component & Deployment Diagram** | [04_component_architecture.puml](uml/04_component_architecture.puml) | Relasi modul assembly (`src/*.s`, `inc/stm32f411_regs.inc`), register on-chip RM0383, hingga perangkat keras eksternal + 2 perbaikan errata. |

### Cara Render ke PNG / SVG / PDF
1. **PlantUML Online:** Copy isi file `.puml` ke [plantuml.com/plantuml](https://www.plantuml.com/plantuml/) lalu klik **SVG** atau **PNG**.
2. **Draw.io (diagrams.net):** Menu `Arrange -> Insert -> Advanced -> PlantUML`, paste isi `.puml`, lalu ekspor ke **PDF/PNG**.
3. **VS Code:** Install ekstensi *PlantUML* (`jebbs.plantuml`), buka file `.puml`, tekan `Alt + D` untuk preview & export.
