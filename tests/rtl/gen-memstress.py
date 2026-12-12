#!/usr/bin/env python3
"""Generate a random load/store program and its expected checksums."""
import argparse
import random

BASE, SIZE = 0x8000, 0x2000
CODE = 0xC000
WAY = 1024
MASK = 0xFFFFFFFF
LOADS = [('lw', 4, False), ('lh', 2, True), ('lhu', 2, False), ('lb', 1, True), ('lbu', 1, False)]
STORES = [('sw', 4), ('sh', 2), ('sb', 1)]
LDREG = list(range(5, 13))
STREG = list(range(13, 21))


class Gen:
    def __init__(self, seed, ops, fencei=False):
        self.r = random.Random(seed)
        self.ops = ops
        self.fencei = fencei
        self.mem = bytearray(self.r.getrandbits(8) for _ in range(SIZE))
        self.init = bytes(self.mem)
        self.x = [0] * 32
        self.asm = []

    def emit(self, line):
        self.asm.append('    ' + line)

    def li(self, rd, value):
        value &= MASK
        self.emit(f'li x{rd}, {value:#x}')
        self.x[rd] = value

    def base_for(self, addr):
        k = (addr - BASE) // 0x800
        return 1 + k, addr - (BASE + 0x800 * k)

    def load(self, op, size, signed, rd, addr):
        b, off = self.base_for(addr)
        self.emit(f'{op} x{rd}, {off}(x{b})')
        v = int.from_bytes(self.mem[addr - BASE:addr - BASE + size], 'little')
        if signed and v & (1 << (8 * size - 1)):
            v -= 1 << (8 * size)
        self.x[rd] = v & MASK

    def store(self, op, size, rs, addr):
        b, off = self.base_for(addr)
        self.emit(f'{op} x{rs}, {off}(x{b})')
        self.mem[addr - BASE:addr - BASE + size] = (self.x[rs] & ((1 << (8 * size)) - 1)).to_bytes(size, 'little')

    def fold(self, rs):
        self.emit('slli x28, x31, 1')
        self.emit('srli x29, x31, 31')
        self.emit('or x31, x28, x29')
        self.emit(f'add x31, x31, x{rs}')
        v = ((self.x[31] << 1) | (self.x[31] >> 31)) & MASK
        self.x[28], self.x[29] = (self.x[31] << 1) & MASK, self.x[31] >> 31
        self.x[31] = (v + self.x[rs]) & MASK

    def line(self):
        if self.r.random() < 0.7:
            s = self.r.choice((0, 1, 2, 3, 17))
            t = self.r.randrange(SIZE // WAY)
            return BASE + t * WAY + s * 16
        return BASE + self.r.randrange(SIZE // 16) * 16

    def aligned(self, line, size):
        return line + self.r.randrange(16 // size) * size

    def rewrite(self):
        k = self.r.randrange(-2048, 2048)
        off = 16 * self.r.randrange(16) + 4 * self.r.randrange(3)
        self.li(24, ((k & 0xFFF) << 20) | (27 << 7) | 0x13)
        self.emit(f'sw x24, {off}(x25)')
        self.li(24, (26 << 15) | 0x67)
        self.emit(f'sw x24, {off + 4}(x25)')
        self.emit('fence.i')
        self.emit(f'jalr x26, {off}(x25)')
        self.x[27] = k & MASK
        self.fold(27)

    def build(self):
        self.asm += ['.option norelax', '.section .text', '.global _start', '_start:']
        for k in range(4):
            self.li(1 + k, BASE + 0x800 * k)
        for r in STREG:
            self.li(r, self.r.getrandbits(32))
        for r in LDREG + [28, 29, 30, 31]:
            self.li(r, 0)
        if self.fencei:
            self.li(25, CODE)
        for _ in range(self.ops):
            if self.fencei and self.r.random() < 0.02:
                self.rewrite()
                continue
            c = self.r.random()
            if c < 0.40:
                op, size, sg = self.r.choice(LOADS)
                self.load(op, size, sg, self.r.choice(LDREG), self.aligned(self.line(), size))
            elif c < 0.70:
                op, size = self.r.choice(STORES)
                self.store(op, size, self.r.choice(STREG), self.aligned(self.line(), size))
            elif c < 0.80:
                self.fold(self.r.choice(LDREG))
            elif c < 0.84:
                d, s = self.r.choice(STREG), self.r.choice(LDREG)
                self.emit(f'mv x{d}, x{s}')
                self.x[d] = self.x[s]
            elif c < 0.86:
                self.li(self.r.choice(STREG), self.r.getrandbits(32))
            elif c < 0.90:
                ln = self.line()
                regs = self.r.sample(LDREG, 4)
                for w, rd in enumerate(regs):
                    self.load('lw', 4, False, rd, ln + 4 * w)
            elif c < 0.93:
                op, size = self.r.choice(STORES)
                a = self.aligned(self.line(), size)
                self.store(op, size, self.r.choice(STREG), a)
                lop = {4: 'lw', 2: 'lhu', 1: 'lbu'}[size]
                self.load(lop, size, False, self.r.choice(LDREG), a)
            elif c < 0.96:
                ln = self.line()
                rd = self.r.choice(LDREG)
                self.load('lw', 4, False, rd, ln + 4 * self.r.randrange(4))
                self.store('sw', 4, self.r.choice(STREG), ln + 4 * self.r.randrange(4))
                self.fold(rd)
            else:
                src, dst = self.line(), self.line()
                for w in range(4):
                    rd = self.r.choice(LDREG)
                    self.load('lw', 4, False, rd, src + 4 * w)
                    self.emit(f'mv x13, x{rd}')
                    self.x[13] = self.x[rd]
                    self.store('sw', 4, 13, dst + 4 * w)
        for r in LDREG:
            self.fold(r)
        self.asm += ['    li x21, 0x8000', '    li x22, 0xA000', '1:',
                     '    lw x23, 0(x21)', '    slli x24, x30, 3', '    srli x25, x30, 29',
                     '    or x30, x24, x25', '    xor x30, x30, x23', '    addi x21, x21, 4',
                     '    bne x21, x22, 1b',
                     '    li x27, 0x04000000', '    sw x31, 0(x27)', '    sw x30, 4(x27)',
                     '    li x26, 0x600D', '    sw x26, 8(x27)', '2:', '    j 2b']
        s = self.x[30]
        for i in range(0, SIZE, 4):
            s = (((s << 3) | (s >> 29)) & MASK) ^ int.from_bytes(self.mem[i:i + 4], 'little')
        self.asm += ['.section .data', '.global data_start', 'data_start:']
        for i in range(0, SIZE, 16):
            words = [int.from_bytes(self.init[j:j + 4], 'little') for j in range(i, i + 16, 4)]
            self.asm.append('    .word ' + ', '.join(f'{w:#010x}' for w in words))
        return '\n'.join(self.asm) + '\n', self.x[31], s


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--seed', type=int, required=True)
    p.add_argument('--ops', type=int, default=3000)
    p.add_argument('--out', required=True, help='assembly file to write')
    p.add_argument('--fencei', action='store_true', help='also rewrite and call code after FENCE.I')
    a = p.parse_args()
    asm, ea, eb = Gen(a.seed, a.ops, a.fencei).build()
    open(a.out, 'w').write(asm)
    print(f'{ea:08x} {eb:08x}')


if __name__ == '__main__':
    main()
