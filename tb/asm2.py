def itype(imm,rs1,f3,rd,op): return ((imm&0xFFF)<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def stype(imm,rs2,rs1,f3,op):
    imm = imm & 0xFFF
    return ((imm>>5)<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|((imm&0x1F)<<7)|op
def rtype(f7,rs2,rs1,f3,rd,op): return (f7<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def btype(imm,rs2,rs1,f3,op):
    imm = imm & 0x1FFF
    b12=(imm>>12)&1; b11=(imm>>11)&1; b105=(imm>>5)&0x3F; b41=(imm>>1)&0xF
    return (b12<<31)|(b105<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|(b41<<8)|(b11<<7)|op

OP_ITYPE=0b0010011; OP_RTYPE=0b0110011; OP_STORE=0b0100011; OP_LOAD=0b0000011; OP_BRANCH=0b1100011

prog = []
prog.append(itype(100,0,0b000,5,OP_ITYPE))   # addi x5,x0,100
prog.append(stype(0,5,0,0b010,OP_STORE))     # sw x5,0(x0)
prog.append(itype(0,0,0b010,6,OP_LOAD))      # lw x6,0(x0)   -> x6=100
prog.append(rtype(0,6,6,0b000,7,OP_RTYPE))   # add x7,x6,x6  -> load-use hazard! x7=200
prog.append(stype(4,7,0,0b010,OP_STORE))     # sw x7,4(x0)
halt_pc = len(prog)*4
prog.append(btype(0,0,0,0b000,OP_BRANCH))    # beq x0,x0,halt (self)

with open('/tmp/test_prog2.hex','w') as f:
    for w in prog:
        f.write('%08x\n' % (w & 0xFFFFFFFF))
print("expected dmem[1] (word addr 4) = 200")
