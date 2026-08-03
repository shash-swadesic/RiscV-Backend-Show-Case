# Minimal RV32I encoder for a tiny test program:
#   addi x1,x0,0        ; sum=0
#   addi x2,x0,1        ; i=1
#   addi x3,x0,11        ; limit=11
# loop:
#   add  x1,x1,x2
#   addi x2,x2,1
#   blt  x2,x3,loop
#   sw   x1,0(x0)
# halt:
#   beq  x0,x0,halt

def rtype(f7,rs2,rs1,f3,rd,op): return (f7<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def itype(imm,rs1,f3,rd,op): return ((imm&0xFFF)<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def stype(imm,rs2,rs1,f3,op):
    imm = imm & 0xFFF
    return ((imm>>5)<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|((imm&0x1F)<<7)|op
def btype(imm,rs2,rs1,f3,op):
    imm = imm & 0x1FFF
    b12=(imm>>12)&1; b11=(imm>>11)&1; b105=(imm>>5)&0x3F; b41=(imm>>1)&0xF
    return (b12<<31)|(b105<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|(b41<<8)|(b11<<7)|op

OP_ITYPE=0b0010011; OP_RTYPE=0b0110011; OP_STORE=0b0100011; OP_BRANCH=0b1100011

prog = []
prog.append(itype(0,0,0b000,1,OP_ITYPE))     # addi x1,x0,0
prog.append(itype(1,0,0b000,2,OP_ITYPE))     # addi x2,x0,1
prog.append(itype(11,0,0b000,3,OP_ITYPE))    # addi x3,x0,11
loop_addr = len(prog)*4
prog.append(rtype(0,2,1,0b000,1,OP_RTYPE))   # add x1,x1,x2
prog.append(itype(1,2,0b000,2,OP_ITYPE))     # addi x2,x2,1
# blt x2,x3,loop  -> offset = loop_addr - current_pc
blt_pc = len(prog)*4
offset = loop_addr - blt_pc
prog.append(btype(offset,3,2,0b100,OP_BRANCH)) # blt x2,x3,loop
prog.append(stype(0,1,0,0b010,OP_STORE))     # sw x1,0(x0)
halt_pc = len(prog)*4
prog.append(btype(0,0,0,0b000,OP_BRANCH))    # beq x0,x0,halt (self)

with open('/tmp/test_prog.hex','w') as f:
    for w in prog:
        f.write('%08x\n' % (w & 0xFFFFFFFF))

print("Program:", len(prog), "instructions")
for i,w in enumerate(prog):
    print(i*4, hex(w))
print("Expected sum 1..10 =", sum(range(1,11)))
