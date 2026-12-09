#!/usr/bin/env bash
# Compiles test_prog.S with the real riscv64-unknown-elf toolchain and
# converts the raw machine code into imem.hex (one 32-bit hex word per
# line, matching the $readmemh format instruction_memory.v expects).
set -euo pipefail
cd "$(dirname "$0")"

riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -mno-relax -o test_prog.o test_prog.S
riscv64-unknown-elf-ld -m elf32lriscv -Ttext=0x80000000 --no-relax -o test_prog.elf test_prog.o
riscv64-unknown-elf-objcopy -O binary test_prog.elf test_prog.bin

python3 - <<'PYEOF'
import struct
with open('test_prog.bin', 'rb') as f:
    data = f.read()
while len(data) % 4:
    data += b'\x00'
with open('imem.hex', 'w') as out:
    for i in range(0, len(data), 4):
        word = struct.unpack_from('<I', data, i)[0]
        out.write('%08x\n' % word)
PYEOF

echo "Wrote imem.hex ($(wc -l < imem.hex) words)"
