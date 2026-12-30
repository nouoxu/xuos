#!/usr/bin/env python3
"""Generate a minimal valid x86_64 Mach-O executable with LC_DYLD_CHAINED_FIXUPS
calling libxucocoa.elf (non-Darwin fallback for Linux CI hosts without Apple Cocoa SDK)."""
from __future__ import annotations
import struct
import sys

PAGE = 0x1000
TEXT_VM = 0x100000000
DATA_CONST_VM = 0x100001000
LINKEDIT_VM = 0x100002000


def pad(buf: bytearray, size: int) -> None:
    if len(buf) < size:
        buf.extend(b"\x00" * (size - len(buf)))


def build_macho() -> bytes:
    # Entry machine code at offset 0x400 inside __TEXT:
    # Exercises 5 chained binds + 1 chained rebase + AppKit sharedApplication/run (fb_presents>=1).
    code = bytearray()
    code_va = TEXT_VM + 0x400
    str_msg_va = TEXT_VM + 0x500
    str_shared_va = TEXT_VM + 0x520
    str_run_va = TEXT_VM + 0x540
    got_va = DATA_CONST_VM

    def call_got(idx: int) -> None:
        rip_next = code_va + len(code) + 6
        disp = (got_va + idx * 8) - rip_next
        code.extend(b"\xFF\x15" + struct.pack("<i", disp))

    def mov_rdi_got(idx: int) -> None:
        rip_next = code_va + len(code) + 7
        disp = (got_va + idx * 8) - rip_next
        code.extend(b"\x48\x8B\x3D" + struct.pack("<i", disp))

    def lea_rsi_va(target_va: int) -> None:
        rip_next = code_va + len(code) + 7
        disp = target_va - rip_next
        code.extend(b"\x48\x8D\x35" + struct.pack("<i", disp))

    code.extend(b"\x53")               # push rbx (aligns rsp to 16 bytes)
    call_got(0)                        # _objc_autoreleasePoolPush
    code.extend(b"\x48\x89\xC3")       # mov rbx, rax (save pool)
    mov_rdi_got(5)                     # mov rdi, [GOT[5]] (rebased pointer to "XuCocoa fallback OK")
    call_got(1)                        # _puts
    mov_rdi_got(4)                     # mov rdi, [GOT[4]] (_OBJC_CLASS_$_NSApplication)
    lea_rsi_va(str_shared_va)          # lea rsi, ["sharedApplication"]
    call_got(3)                        # _objc_msgSend -> app
    code.extend(b"\x48\x89\xC7")       # mov rdi, rax
    lea_rsi_va(str_run_va)             # lea rsi, ["run"]
    call_got(3)                        # _objc_msgSend -> renders & presents /dev/fb0 in smoke mode
    code.extend(b"\x48\x89\xDF")       # mov rdi, rbx
    call_got(2)                        # _objc_autoreleasePoolPop
    code.extend(b"\x31\xC0")           # xor eax, eax
    code.extend(b"\x5B")               # pop rbx
    code.extend(b"\xC3")               # ret

    # __DATA_CONST: 5 chained bind pointers + 1 chained rebase pointer (DYLD_CHAINED_PTR_64_OFFSET).
    # stride unit is 4 bytes -> next_stride=2 advances 8 bytes to the next qword slot.
    def bind_ptr(ordinal: int, next_stride: int) -> int:
        return (1 << 63) | ((next_stride & 0xFFF) << 51) | (ordinal & 0xFFFFFF)

    def rebase_ptr(target_off: int, next_stride: int) -> int:
        return ((next_stride & 0xFFF) << 51) | (target_off & 0xFFFFFFFFF)

    got_bytes = struct.pack(
        "<QQQQQQ",
        bind_ptr(0, 2),
        bind_ptr(1, 2),
        bind_ptr(2, 2),
        bind_ptr(3, 2),
        bind_ptr(4, 2),
        rebase_ptr(str_msg_va - TEXT_VM, 0),
    )

    # __LINKEDIT: dyld_chained_fixups_header + starts_in_image + imports + symbols
    sym_names = [
        b"_objc_autoreleasePoolPush\x00",
        b"_puts\x00",
        b"_objc_autoreleasePoolPop\x00",
        b"_objc_msgSend\x00",
        b"_OBJC_CLASS_$_NSApplication\x00",
    ]
    syms = b"".join(sym_names)
    imp_entries = []
    cur_off = 0
    for name in sym_names:
        imp_entries.append((cur_off << 9) | 1)
        cur_off += len(name)
    imports = struct.pack("<IIIII", *imp_entries)

    # seg_count=2: [0]=__TEXT (0), [1]=__DATA_CONST (sio)
    seg_info = struct.pack("<IHHQIH", 24, PAGE, 6, 0x1000, 0, 1) + struct.pack("<H", 0)
    starts = struct.pack("<III", 2, 0, 12) + seg_info
    starts_off = 28
    imp_off = (starts_off + len(starts) + 3) & ~3
    sym_off = imp_off + len(imports)
    cf = bytearray()
    cf.extend(struct.pack("<IIIIIII", 0, starts_off, imp_off, sym_off, len(sym_names), 1, 0))
    cf.extend(starts)
    pad(cf, imp_off)
    cf.extend(imports)
    cf.extend(syms)

    # Load commands: __TEXT, __DATA_CONST, __LINKEDIT, LC_MAIN, LC_DYLD_CHAINED_FIXUPS
    def seg_cmd(name: str, vm: int, vmsz: int, fo: int, fsz: int, maxp: int, initp: int, fl: int = 0) -> bytes:
        return struct.pack(
            "<II16sQQQQIIII",
            0x19, 72, name.encode("ascii"), vm, vmsz, fo, fsz, maxp, initp, 0, fl
        )

    cmds = (
        seg_cmd("__TEXT", TEXT_VM, PAGE, 0, PAGE, 5, 5)
        + seg_cmd("__DATA_CONST", DATA_CONST_VM, PAGE, PAGE, PAGE, 3, 3, 0x10)
        + seg_cmd("__LINKEDIT", LINKEDIT_VM, PAGE, 2 * PAGE, len(cf), 1, 1)
        + struct.pack("<IIQQ", 0x80000028, 24, 0x400, 0)
        + struct.pack("<IIII", 0x80000034, 16, 2 * PAGE, len(cf))
    )
    hdr = struct.pack("<IIIIIIII", 0xFEEDFACF, 0x01000007, 3, 2, 5, len(cmds), 0x200085, 0)

    out = bytearray(hdr + cmds)
    pad(out, 0x400)
    out.extend(code)
    pad(out, 0x500)
    out.extend(b"XuCocoa fallback OK\x00")
    pad(out, 0x520)
    out.extend(b"sharedApplication\x00")
    pad(out, 0x540)
    out.extend(b"run\x00")
    pad(out, PAGE)
    out.extend(got_bytes)
    pad(out, 2 * PAGE)
    out.extend(cf)
    return bytes(out)


if __name__ == "__main__":
    dst = sys.argv[1]
    with open(dst, "wb") as f:
        f.write(build_macho())
