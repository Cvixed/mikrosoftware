---
name: stm32f411-asm-baremetal
description: Engineering standards, directives, ABI discipline, and RM0383/PM0214 register-programming patterns for 100% bare-metal GNU ARM Thumb-2 Assembly on STM32F411CEUx (Cortex-M4F). Use whenever authoring, reviewing, or modifying .s, .inc, or .ld files in this repository.
---

# STM32F411 Bare-Metal GNU ARM Thumb-2 Assembly Skill

Mandatory engineering rules aligned with **ST RM0383** and **ST PM0214** for 100% bare-metal GNU ARM Thumb-2 Assembly.

## 1. Mandatory File Header & `.thumb_func`
- Every `.s` file MUST open with `.syntax unified`, `.cpu cortex-m4`, `.fpu softvfp`, `.thumb`.
- **ALWAYS** decorate every function and every ISR label with `.thumb_func` and `.type <sym>, %function` so vector table entries and branches have bit 0 = `1` (Thumb mode; missing bit 0 triggers `INVSTATE` HardFault).
- Verify vector table offsets (RM0383 Table 38): `0x000 _estack`, `0x004 Reset_Handler`, `0x0B0 TIM2`, `0x0B4 TIM3`, `0x0B8 TIM4`, `0x0E0 EXTI15_10`.

## 2. Critical Hardware Register Rules (RM0383 / PM0214)
- **NEVER Read-Modify-Write `EXTI_PR`:** `EXTI_PR` (`0x40013C14`) is **Write-1-to-Clear (W1C)**. Never use `ORR` on `EXTI_PR` (doing so accidentally clears unrelated pending lines!). Read `EXTI_PR`, mask the handled lines (`ANDS r1, r1, #0xF000`), and `STR` only that exact mask back to `EXTI_PR`, followed by `DSB`.
- **Clear Timer `UIF` Before ISR Exit:** Both `TIM3_IRQHandler` and `TIM4_IRQHandler` MUST write `0` to `TIMx_SR` (clearing `UIF` bit 0) at ISR entry and execute `DSB` before `BX lr` to prevent buffered-write tail-chaining infinite loops.
- **RCC Clock Enable Stabilization:** After setting enable bits in `RCC_AHB1ENR`, `RCC_APB1ENR`, or `RCC_APB2ENR`, perform a dummy read of the same register + `DSB` before accessing the peripheral.
- **NVIC Barriers:** Issue `DSB` and `ISB` after writing `NVIC_IPR` / `NVIC_ISER` and before/after `CPSIE i`.
- **SWD Preservation:** Always use Read-Modify-Write (`LDR`/`BIC`/`ORR`/`STR`) on `GPIOA`/`GPIOB` configuration registers so `PA13/PA14` (SWDIO/SWCLK) are never overwritten.
- **Atomic GPIO Outputs:** Use `GPIOA_BSRR` (`+0x18`) for `PA1..PA5` to prevent main-loop vs `TIM4_IRQHandler` read-modify-write races on `GPIOA_ODR`!

## 3. AAPCS & Thumb-2 Encoding Safety
- Callee-saved registers `r4–r11`, `lr` MUST be saved/restored with an **even register count** (8-byte stack alignment).
- Leaf ISRs (`EXTI15_10`, `TIM3`, `TIM4`) should use only hardware-stacked `r0–r3, r12` and return via `BX lr` (< 2 µs latency, well under the 100 µs spec).
- Never use `CBZ`/`CBNZ` for backward branches or forward branches > 100 bytes; use `CMP` + `BEQ`/`BNE`.
- Always compute elapsed `TIM2->CNT` reaction time with unsigned 32-bit subtraction (`SUBS r0, r_end, r_start`), which is 100% wrap-safe across the 71.5-minute 32-bit rollover.
