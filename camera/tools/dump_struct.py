#!/usr/bin/env python3
"""Dump sensor_lib_t struct from a sensor lib .so.
Usage: dump_struct.py <so> <va_hex> [nwords]
Maps VA to file offset via PT_LOAD program headers, then dumps words."""
import sys, struct

path = sys.argv[1]
va = int(sys.argv[2], 16)
n = int(sys.argv[3]) if len(sys.argv) > 3 else 160

data = open(path, 'rb').read()
# parse ELF32 program headers
assert data[:4] == b'\x7fELF'
e_phoff = struct.unpack_from('<I', data, 28)[0]
e_phentsize = struct.unpack_from('<H', data, 42)[0]
e_phnum = struct.unpack_from('<H', data, 44)[0]

def va2off(va):
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        p_type, p_offset, p_vaddr, _, p_filesz = struct.unpack_from('<8I', data, off)[:5]
        if p_type == 1 and p_vaddr <= va < p_vaddr + p_filesz:
            return p_offset + (va - p_vaddr)
    raise SystemExit(f'VA 0x{va:x} not in any PT_LOAD')

off = va2off(va)
print(f'struct @VA 0x{va:x} -> file off 0x{off:x}, dumping {n} words:')
for i in range(0, n * 4, 16):
    row = []
    for j in range(4):
        if i + j * 4 + 4 <= n * 4:
            w = struct.unpack_from('<I', data, off + i + j * 4)[0]
            row.append(f'{w:08x}')
        else:
            row.append('--------')
    print(f'+{va+i:04x}: ' + ' '.join(row))
