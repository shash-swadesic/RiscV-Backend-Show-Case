# =============================================================================
# test_prog.S -- small RV32I program used to give risc_top's instruction
# memory real, varied content for synthesis instead of an all-zero
# placeholder (opcode 0000000 isn't valid RV32I and decodes as a boring
# fixed no-op forever, which lets the optimizer collapse decode/control
# logic that would otherwise stay real). Base RV32I only -- this core has
# no M (mul/div) or C (compressed) extension support.
#
# Same "sum 1..10" loop as tb/asm.py's hand-encoded test_prog.hex (kept
# for parity with the existing cross-core test convention), plus extra ALU
# ops (sub/and/or/xor/shifts/slt) and a load-after-store so more of the
# opcode/decode space actually gets exercised in the mapped netlist.
#
# BUILD (see 5stage_pipeline_core/sw/build.sh):
#   riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -mno-relax -o test_prog.o test_prog.S
#   riscv64-unknown-elf-ld -m elf32lriscv -Ttext=0x80000000 --no-relax -o test_prog.elf test_prog.o
#   riscv64-unknown-elf-objcopy -O binary test_prog.elf test_prog.bin
# =============================================================================

.section .text
.globl _start
_start:
    addi x1, x0, 0          # sum = 0
    addi x2, x0, 1          # i = 1
    addi x3, x0, 11         # limit = 11
loop:
    add  x1, x1, x2         # sum += i
    addi x2, x2, 1          # i++
    blt  x2, x3, loop       # loop while i < limit
    sw   x1, 0(x0)          # dmem word0 = sum (55)

    addi x4, x1, -5         # x4 = sum-5  = 50
    sub  x5, x1, x4         # x5 = sum-x4 = 5
    and  x6, x1, x4         # bitwise and
    or   x7, x1, x4         # bitwise or
    xor  x8, x1, x4         # bitwise xor
    slli x9, x2, 2          # shift left logical
    srli x10, x1, 1         # shift right logical
    slt  x11, x4, x1        # set-less-than
    sw   x5, 4(x0)          # dmem word1 = 5
    lw   x12, 0(x0)         # load sum back
    sw   x12, 8(x0)         # dmem word2 = 55 (load-use forwarding check)

halt:
    beq  x0, x0, halt       # spin forever
