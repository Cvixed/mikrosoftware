# ==============================================================================
# Makefile — Color Pattern Memorization on STM32F411CEUx (100% Bare-Metal ASM)
# Toolchain: GNU Arm Embedded Binutils (arm-none-eabi-as / ld / objcopy / size)
# Usage:
#   make                     -> Passive buzzer mode (TIM4 toggle, default)
#   make BUZZER_PASSIVE=0    -> Active DC buzzer mode (PA5 GPIO HIGH/LOW)
#   make verify-vectors      -> Dump .isr_vector & verify odd Thumb addresses
#   make flash               -> Flash build/color_memory.bin via st-flash
#   make flash-openocd       -> Flash build/color_memory.elf via OpenOCD
#   make clean               -> Remove build/ directory
# ==============================================================================

TARGET          := color_memory
BUILD_DIR       := build
SRC_DIR         := src
INC_DIR         := inc
LD_SCRIPT       := linker/stm32f411ce.ld

PREFIX          ?= arm-none-eabi-
AS              := $(PREFIX)as
LD              := $(PREFIX)ld
OBJCOPY         := $(PREFIX)objcopy
OBJDUMP         := $(PREFIX)objdump
SIZE            := $(PREFIX)size
NM              := $(PREFIX)nm

SRCS            := $(SRC_DIR)/startup_stm32f411.s \
                   $(SRC_DIR)/rcc_gpio.s \
                   $(SRC_DIR)/i2c1_lcd.s \
                   $(SRC_DIR)/timers_buzzer.s \
                   $(SRC_DIR)/exti_nvic.s \
                   $(SRC_DIR)/main.s

OBJS            := $(patsubst $(SRC_DIR)/%.s,$(BUILD_DIR)/%.o,$(SRCS))

BUZZER_PASSIVE  ?= 1
AS_DEFS         := --defsym BUZZER_PASSIVE=$(BUZZER_PASSIVE)

ASFLAGS         := -mcpu=cortex-m4 -mthumb -mfpu=softvfp -g --warn --fatal-warnings -I$(INC_DIR) $(AS_DEFS)
LDFLAGS         := -T $(LD_SCRIPT) -Map=$(BUILD_DIR)/$(TARGET).map --gc-sections --cref

ELF             := $(BUILD_DIR)/$(TARGET).elf
BIN             := $(BUILD_DIR)/$(TARGET).bin
HEX             := $(BUILD_DIR)/$(TARGET).hex
LST             := $(BUILD_DIR)/$(TARGET).lst

.PHONY: all clean verify-vectors flash flash-openocd

all: $(ELF) $(BIN) $(HEX) $(LST)
	@echo "=== Section Sizes ($(TARGET).elf, BUZZER_PASSIVE=$(BUZZER_PASSIVE)) ==="
	$(SIZE) -A -x $(ELF)
	$(SIZE) $(ELF)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/%.o: $(SRC_DIR)/%.s $(INC_DIR)/stm32f411_regs.inc | $(BUILD_DIR)
	$(AS) $(ASFLAGS) -o $@ $<

$(ELF): $(OBJS) $(LD_SCRIPT)
	$(LD) $(LDFLAGS) -o $@ $(OBJS)

$(BIN): $(ELF)
	$(OBJCOPY) -O binary $< $@

$(HEX): $(ELF)
	$(OBJCOPY) -O ihex $< $@

$(LST): $(ELF)
	$(OBJDUMP) -d -S -h -t $< > $@

verify-vectors: $(ELF)
	@echo "=== Vector Table Dump (.isr_vector @ 0x08000000) ==="
	$(OBJDUMP) -s -j .isr_vector $(ELF)
	@echo "=== Key Handler Symbols (Verify Bit 0 = 1 in Vector Table) ==="
	$(NM) -n $(ELF) | grep -E "Reset_Handler|TIM3_IRQHandler|TIM4_IRQHandler|EXTI15_10_IRQHandler|main"

flash: $(BIN)
	st-flash --reset write $(BIN) 0x08000000

flash-openocd: $(ELF)
	openocd -f interface/stlink.cfg -f target/stm32f4x.cfg \
		-c "program $(ELF) verify reset exit"

clean:
	rm -rf $(BUILD_DIR)
