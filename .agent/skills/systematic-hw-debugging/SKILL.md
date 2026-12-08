---
name: systematic-hw-debugging
description: Verification-before-completion protocol for STM32F411 bare-metal firmware: zero assembler/linker warnings, objdump vector table Thumb-bit verification, ISR purity checks, I2C1 hang/NACK recovery, and hardware lab triage.
---

# Systematic Bare-Metal Hardware Debugging Skill

Enforce **Verification-Before-Completion**: never declare firmware complete without executing concrete toolchain, disassembly, and register checks.

## 1. Mandatory Binary & Disassembly Verification Gate
Before completion, run `make clean && make` and `make verify-vectors` and verify ALL items:
- [ ] **Zero Warnings / Zero Errors:** Assembled with `arm-none-eabi-as --warn --fatal-warnings` and linked with `arm-none-eabi-ld` cleanly (test both `BUZZER_PASSIVE=1` and `BUZZER_PASSIVE=0`).
- [ ] **Vector Table Thumb Addresses (`objdump -s -j .isr_vector`):**
  - `0x08000000` == `0x20020000` (`_estack`)
  - `0x08000004` == `Reset_Handler | 1` (odd address)
  - `0x080000B4` == `TIM3_IRQHandler | 1` (odd address, IRQ #29)
  - `0x080000B8` == `TIM4_IRQHandler | 1` (odd address, IRQ #30)
  - `0x080000E0` == `EXTI15_10_IRQHandler | 1` (odd address, IRQ #40)
- [ ] **ISR Purity (`objdump -d`):** Inspect disassembly of `EXTI15_10_IRQHandler`, `TIM3_IRQHandler`, and `TIM4_IRQHandler`:
  - Zero calls to `I2C1_*`, `LCD_*`, or `Delay_*`.
  - Zero spin-wait loops inside any ISR.
  - `EXTI_PR` cleared via direct W1C store + `DSB`.
  - `TIM3_SR` and `TIM4_SR` `UIF` cleared + `DSB`.
- [ ] **Concurrency Safety:** `TIM4_IRQHandler` toggles `PA5` using `GPIOA_BSRR` (reading `ODR` bit 5 and writing atomic `BSRR` bit 5 or bit 21) so it NEVER corrupts `PA1..PA4` LED writes from `main` or `TIM3`!
- [ ] **I2C1 Hang/NACK Immunity:** Every flag poll (`BUSY`, `SB`, `ADDR`, `TXE`, `BTF`) in `I2C1_WriteByte` is bounded by `I2C_TIMEOUT_LOOPS`, checks `SR1.AF` (NACK), clears `ADDR` via `SR1`+`SR2` read, and executes `SWRST` recovery on stall.

## 2. Lab Root-Cause Triage Table
| Symptom | Root Cause | Fix / Verification |
|---|---|---|
| HardFault immediately on reset/IRQ | Missing `.thumb_func` on handler | Check bit 0 = `1` at `0x08000004`, `0xB4`, `0xB8`, `0xE0` |
| LCD blank / blocks only | `0x7E` vs `0x4E` address or contrast `V0` | Check ACK on logic analyzer (`PB6/PB7`), try `LCD_I2C_ADDR = 0x4E`, trim contrast pot |
| CPU hangs when LCD unplugged | Missing timeout or `SR1.AF` check | Confirm 50k timeout loop & `SWRST` in `I2C1_WriteByte` |
| LEDs flicker when buzzer plays | `TIM4_IRQHandler` used non-atomic `ODR` RMW | Verify `TIM4_IRQHandler` toggles `PA5` via atomic `GPIOA_BSRR` |
| Double button triggers | Debounce not waiting for release | Verify `debounce_state` checks 20 ms press AND 20 ms release |
| Reaction time reads garbage | `TIM2` stopped or `TIM2_PSC != 15` | Confirm `TIM2_PSC=15`, `ARR=0xFFFFFFFF`, `CEN=1`, unsigned `t_end - t_start` |
