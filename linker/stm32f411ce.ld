/* ============================================================================
 * File:    linker/stm32f411ce.ld
 * Target:  STM32F411CEUx (BlackPill: 512KB Flash @ 0x08000000, 128KB SRAM)
 * Mode:    100% Bare-Metal GNU ARM Assembly (No C Runtime / No libc)
 * ============================================================================ */

ENTRY(Reset_Handler)

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x08000000, LENGTH = 512K
    RAM   (rwx) : ORIGIN = 0x20000000, LENGTH = 128K
}

/* Initial Main Stack Pointer at top of 128KB SRAM (8-byte aligned) */
_estack = ORIGIN(RAM) + LENGTH(RAM);    /* 0x20020000 */

SECTIONS
{
    /* Vector table MUST reside at 0x08000000 (Flash start) */
    .isr_vector :
    {
        . = ALIGN(4);
        KEEP(*(.isr_vector))
        . = ALIGN(4);
    } > FLASH

    /* Executable Thumb-2 instructions & read-only constants */
    .text :
    {
        . = ALIGN(4);
        *(.text)
        *(.text*)
        *(.rodata)
        *(.rodata*)
        . = ALIGN(4);
        _etext = .;
    } > FLASH

    /* Load address (LMA) in Flash for initialized .data section */
    _sidata = LOADADDR(.data);

    /* Initialized read-write data copied from Flash -> SRAM by Reset_Handler */
    .data :
    {
        . = ALIGN(4);
        _sdata = .;
        *(.data)
        *(.data*)
        . = ALIGN(4);
        _edata = .;
    } > RAM AT > FLASH

    /* Zero-initialized data cleared by Reset_Handler */
    .bss (NOLOAD) :
    {
        . = ALIGN(4);
        _sbss = .;
        *(.bss)
        *(.bss*)
        *(COMMON)
        . = ALIGN(4);
        _ebss = .;
    } > RAM

    /* Discard unneeded unwind/comment metadata */
    /DISCARD/ :
    {
        *(.ARM.exidx*)
        *(.ARM.extab*)
        *(.comment)
    }
}
