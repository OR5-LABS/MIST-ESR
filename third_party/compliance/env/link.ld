/* Kavacha-FT compliance link script — every section contiguous at 0x8000_0000
   into the single unified RAM of rtl/kavacha_ft_isa_soc.sv (instructions and
   data together, as the official riscv-tests expect).

   Written for this repository (MIT, see ../../../LICENSE). The riscv-tests
   sources under ../riscv-tests are upstream and carry their own LICENSE. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
  . = 0x80000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text) *(.text.*) }
  .rodata    : { *(.rodata) *(.rodata.*) *(.srodata*) }
  . = ALIGN(8);
  .data      : { *(.data) *(.data.*) *(.sdata*) *(.sdata.*) }
  .bss       : { *(.bss) *(.bss.*) *(.sbss*) *(COMMON) }
  . = ALIGN(8);
  _end = .;
}
