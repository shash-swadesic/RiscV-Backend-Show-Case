// Copyright 2026
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
//
////////////////////////////////////////////////////////////////////////////////
//                                                                            //
// Design Name:    soc_pkg                                                    //
// Project Name:   CV32E40P AXI4 SoC                                          //
//                                                                            //
// Description:    THE address map. One copy, here.                           //
//                                                                            //
//                 It previously existed in four places - core_mem_top parameters,  //
//                 link.ld, elf2banks.py defaults and the datasheet - which is  //
//                 three copies too many. Everything RTL-side now reads these   //
//                 constants; tools/gen_soc_header.py emits the matching C       //
//                 header so firmware reads them too.                          //
//                                                                            //
//                 If you move a region, move it HERE and regenerate.          //
//                                                                            //
// Map                                                                        //
//                                                                            //
//   0x0000_0000  128 KB   IM    fetch + data read/write                      //
//   0x0002_0000     8 KB   ROM   boot code, fetch + data read                //
//   0x0010_0000  128 KB   DM    data read/write                              //
//   0x2000_0000   64 KB   UART   16550                                       //
//   0x2001_0000   64 KB   GPIO                                               //
//   0x2002_0000   64 KB   SoC control  (exit register)                       //
//   0x2003_0000   64 KB   CLINT  msip / mtimecmp / mtime                     //
//   0x2004_0000  256 KB   reserved - decoded, returns PSLVERR                //
//   everything else                    DECERR                                //
//                                                                            //
//   The peripheral window is one contiguous 512 KB block at 0x2000_0000 so    //
//   the data-port demux is a SINGLE range compare. Scatter the peripherals    //
//   and that compare becomes a decoder in the core's load-store path.         //
//                                                                            //
//   0x2004_0000   64 KB   SPI master                                        //
//                                                                            //
//   The window is sized for EIGHT 64 KB slots though only five are populated  //
//   today. Slots 5-7 decode and error, so growing the SoC is a parameter      //
//   change here plus an instance, never a change to the decode geometry.      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

package soc_pkg;

  // ==========================================================================
  // Bus geometry
  // ==========================================================================
  localparam int unsigned AXI_ADDR_W = 32;
  localparam int unsigned AXI_DATA_W = 32;
  localparam int unsigned AXI_ID_W = 4;
  localparam int unsigned AXI_STRB_W = AXI_DATA_W / 8;

  localparam int unsigned APB_ADDR_W = 32;
  localparam int unsigned APB_DATA_W = 32;

  // ==========================================================================
  // Memory
  // ==========================================================================
  localparam logic [31:0] IM_BASE = 32'h0000_0000;
  localparam int unsigned IM_BYTES = 32'h0002_0000;  // 128 KB
  localparam logic [31:0] IM_LIMIT = IM_BASE + IM_BYTES - 1;

  // ==========================================================================
  // Boot ROM
  //
  // Sits in the gap above IM's 128 KB and below DM, so neither moves. 8 KB is
  // enough for the flash reader, the UART fallback and a CRC with headroom;
  // ROM is cheap and a respin is not.
  //
  // On FPGA the program is in the bitstream and the core boots straight into
  // IM, which is what BOOT_ADDR still points at. On SILICON there is no
  // bitstream, IM powers up undefined, and the core must boot here instead -
  // that is BOOT_ADDR_ROM, a parameter override on soc_top, not a change to
  // the RTL. MTVEC_ADDR_ROM mirrors the IM layout: vectors at the base, entry
  // 0x80 above it.
  // ==========================================================================
  localparam logic [31:0] ROM_BASE = 32'h0002_0000;
  localparam int unsigned ROM_BYTES = 32'h0000_2000;  // 8 KB
  localparam logic [31:0] ROM_LIMIT = ROM_BASE + ROM_BYTES - 1;
  localparam int unsigned ROM_WORDS = ROM_BYTES / 4;

  localparam logic [31:0] DM_BASE = 32'h0010_0000;
  localparam int unsigned DM_BYTES = 32'h0002_0000;  // 128 KB
  localparam logic [31:0] DM_LIMIT = DM_BASE + DM_BYTES - 1;

  // ==========================================================================
  // Peripheral window
  //
  // One block, so the demux is one compare. Individual peripherals are decoded
  // again inside the APB demux, where the timing is relaxed.
  // ==========================================================================
  // Slots are 64 KB, not 4 KB. That is forced by CLINT: its register block is
  // 16 address bits wide because mtime sits at offset 0xBFF8 in the SiFive
  // layout every RISC-V SoC uses. Giving every slot the same size keeps the
  // demux a single field compare instead of a special case.
  localparam logic [31:0] PERIPH_BASE = 32'h2000_0000;
  localparam int unsigned PERIPH_BYTES = 32'h0008_0000;  // 8 x 64 KB
  localparam logic [31:0] PERIPH_LIMIT = PERIPH_BASE + PERIPH_BYTES - 1;

  localparam int unsigned PERIPH_SLOT_BYTES = 32'h0001_0000;  // 64 KB each

  localparam logic [31:0] UART_BASE = 32'h2000_0000;
  localparam logic [31:0] GPIO_BASE = 32'h2001_0000;
  localparam logic [31:0] SOCCTRL_BASE = 32'h2002_0000;
  localparam logic [31:0] CLINT_BASE = 32'h2003_0000;
  localparam logic [31:0] SPI_BASE = 32'h2004_0000;

  // SoC control registers the boot ROM needs by name.
  localparam logic [31:0] SOCCTRL_BOOTMODE = SOCCTRL_BASE + 32'h10;

  // Which bits pick the peripheral inside the window. 64 KB slots, 8 of
  // them -> 18:16. Five are populated; the rest decode and return PSLVERR.
  localparam int unsigned PERIPH_SEL_MSB = 18;
  localparam int unsigned PERIPH_SEL_LSB = 16;

  localparam int unsigned NUM_APB_SLAVES = 5;
  localparam int unsigned APB_UART = 0;
  localparam int unsigned APB_GPIO = 1;
  localparam int unsigned APB_SOCCTRL = 2;
  localparam int unsigned APB_CLINT = 3;
  localparam int unsigned APB_SPI = 4;

  // SPI register offsets from SPI_BASE. The vendored core decodes PADDR[5:2]
  // only; spi_apb4 rejects everything above the register file rather than
  // letting it alias. TXFIFO is write-only, RXFIFO and INTSTA read-only.
  //
  // NO FLOW CONTROL: the core does not gate the TX push on ready or the RX
  // pop on valid, and PREADY is always high. Pushing a full TX FIFO LOSES the
  // word; reading an empty RX FIFO returns STALE data. Firmware must read
  // SPI_STATUS and check elements_tx / elements_rx before every FIFO access.
  localparam logic [31:0] SPI_STATUS = SPI_BASE + 32'h00;
  localparam logic [31:0] SPI_CLKDIV = SPI_BASE + 32'h04;
  localparam logic [31:0] SPI_SPICMD = SPI_BASE + 32'h08;
  localparam logic [31:0] SPI_SPIADR = SPI_BASE + 32'h0C;
  localparam logic [31:0] SPI_SPILEN = SPI_BASE + 32'h10;
  localparam logic [31:0] SPI_SPIDUM = SPI_BASE + 32'h14;
  localparam logic [31:0] SPI_TXFIFO = SPI_BASE + 32'h18;
  localparam logic [31:0] SPI_RXFIFO = SPI_BASE + 32'h20;
  localparam logic [31:0] SPI_INTCFG = SPI_BASE + 32'h24;
  localparam logic [31:0] SPI_INTSTA = SPI_BASE + 32'h28;

  // CLINT internal offsets, SiFive layout. These are what firmware and
  // FreeRTOSConfig.h must use.
  localparam logic [31:0] CLINT_MSIP = CLINT_BASE + 32'h0000;
  localparam logic [31:0] CLINT_MTIMECMP = CLINT_BASE + 32'h4000;
  localparam logic [31:0] CLINT_MTIME = CLINT_BASE + 32'hBFF8;

  // ==========================================================================
  // Core entry points
  //
  // On FPGA the program is in the bitstream and the core may boot straight
  // into IM. On SILICON there is no bitstream, IM powers up undefined, and
  // BOOT_ADDR must point at a ROM instead. That is a parameter change on
  // core_mem_top plus a matching change in link.ld - the RTL does not care.
  // ==========================================================================
  localparam logic [31:0] BOOT_ADDR = 32'h0000_0080;

  // The silicon entry points. Vectors at the base of the ROM, entry 0x80
  // above it - the same layout the IM uses, so crt0 and the vector table do
  // not care which one they were linked for.
  localparam logic [31:0] BOOT_ADDR_ROM = ROM_BASE + 32'h0000_0080;
  localparam logic [31:0] MTVEC_ADDR_ROM = ROM_BASE;

  // ==========================================================================
  // Boot mode straps, read back from SOCCTRL_BOOTMODE
  //
  // FLASH is 0 so that an unpopulated board - every strap pulled low - takes
  // the PRODUCTION path. A default that needed a resistor fitted to work is a
  // default that will eventually ship missing.
  //
  // UART_ONLY exists for the case the flash holds a known-bad image: mode 0
  // would read it, fail CRC and fall back anyway, but only after a full read.
  // Reserved encodings behave as FLASH rather than halting, because a chip
  // that refuses to boot on an unexpected strap is a chip bricked by a
  // soldering error.
  // ==========================================================================
  localparam logic [1:0] BOOT_MODE_FLASH = 2'b00;  // SPI flash, UART on failure
  localparam logic [1:0] BOOT_MODE_UART = 2'b01;   // UART only, skip the flash
  localparam logic [31:0] MTVEC_ADDR = 32'h0000_0000;
  localparam logic [31:0] DM_HALT_ADDR = 32'h1A11_0800;
  localparam logic [31:0] DM_EXCEPTION_ADDR = 32'h1A11_0808;

  // ==========================================================================
  // Interrupt map - CV32E40P is CLINT mode, irq_i[31:0], no CLIC
  //
  // WATCH OUT: this core gives highest priority to the HIGHEST interrupt ID,
  // except the machine timer, which has the LOWEST priority of all. The
  // FreeRTOS tick therefore loses to every other pending interrupt.
  // ==========================================================================
  localparam int unsigned IRQ_SOFT = 3;   // software, from SoC control
  localparam int unsigned IRQ_TIMER = 7;  // mtime >= mtimecmp - the RTOS tick
  localparam int unsigned IRQ_EXT = 11;   // external, PLIC when one exists
  localparam int unsigned IRQ_FAST_UART = 16;  // fast line, direct from UART
  localparam int unsigned IRQ_FAST_GPIO = 17;
  // TWO lines, deliberately not OR'd together. Reading the core's INTSTA
  // register clears the interrupt but returns ZERO - its read mux has no case
  // for that offset - so firmware could never tell the two events apart on a
  // shared line. The core has 32 direct lines and this costs one more.
  localparam int unsigned IRQ_FAST_SPI = 18;      // TX/RX FIFO threshold
  localparam int unsigned IRQ_FAST_SPI_EOT = 19;  // end of transfer

  // ==========================================================================
  // Decode helpers. Range compares, not bit masks, so bases need no
  // power-of-two alignment and regions may be any size.
  // ==========================================================================

  function automatic logic in_periph(input logic [31:0] a);
  in_periph = (a >= PERIPH_BASE) && (a <= PERIPH_LIMIT);
endfunction

function automatic logic in_mem(input logic [31:0] a);
  in_mem = ((a >= IM_BASE) && (a <= IM_LIMIT)) ||
           ((a >= DM_BASE) && (a <= DM_LIMIT));
endfunction

function automatic logic in_rom(input logic [31:0] a);
  in_rom = (a >= ROM_BASE) && (a <= ROM_LIMIT);
endfunction


endpackage : soc_pkg
