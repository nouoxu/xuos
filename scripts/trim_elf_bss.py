#!/usr/bin/env python3
"""Trim trailing and large interior all-zero 4 KiB BSS pages from freestanding ELF32/ELF64 LE images.

Leaves virtual/physical memory sizes (`p_memsz`) intact so ELF loaders zero-fill `.bss`
at load time, and drops trailing non-loaded section header tables when trimmed.
Symbols remain in companion `.symmap` files emitted by `xu build`.
"""

from __future__ import annotations

import argparse
import os
import struct

ELF_MAGIC = b"\x7fELF"
PT_LOAD = 1
PT_GNU_STACK = 0x6474E551
PAGE_SIZE = 4096
MIN_INTERIOR_RUN = 65536  # 16 pages (64 KiB)


def _write_phdr(data: bytearray, elf_class: int, ph_off: int, p_type: int, p_offset: int, p_vaddr: int, p_paddr: int, p_filesz: int, p_memsz: int, p_flags: int, p_align: int) -> None:
    if elf_class == 1:
        struct.pack_into("<IIIIIIII", data, ph_off, p_type, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align)
    else:
        struct.pack_into("<IIQQQQQQ", data, ph_off, p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align)


def _zero_shdr(data: bytearray, elf_class: int) -> None:
    if elf_class == 1:
        struct.pack_into("<I", data, 32, 0)       # e_shoff = 0
        struct.pack_into("<HH", data, 48, 0, 0)   # e_shnum = 0, e_shstrndx = 0
    else:
        struct.pack_into("<Q", data, 40, 0)       # e_shoff = 0
        struct.pack_into("<HH", data, 60, 0, 0)   # e_shnum = 0, e_shstrndx = 0


def trim_elf_bss(path: str) -> tuple[int, int]:
    with open(path, "rb") as f:
        data = bytearray(f.read())

    orig_size = len(data)
    if orig_size < 64 or data[0:4] != ELF_MAGIC or data[5] != 1:
        raise ValueError(f"{path}: not a little-endian ELF file")

    elf_class = data[4]
    if elf_class == 1:
        e_phoff, e_shoff = struct.unpack_from("<II", data, 28)
        e_phentsize, e_phnum, _e_shentsize, e_shnum, _e_shstrndx = struct.unpack_from("<HHHHH", data, 42)
    elif elf_class == 2:
        e_phoff, e_shoff = struct.unpack_from("<QQ", data, 32)
        e_phentsize, e_phnum, _e_shentsize, e_shnum, _e_shstrndx = struct.unpack_from("<HHHHH", data, 54)
    else:
        raise ValueError(f"{path}: unsupported ELF class {elf_class}")

    loads: list[tuple[int, int, int, int, int, int, int, int]] = []
    gnu_stacks: list[int] = []
    for i in range(e_phnum):
        ph_off = e_phoff + i * e_phentsize
        if elf_class == 1:
            p_type, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align = struct.unpack_from("<IIIIIIII", data, ph_off)
        else:
            p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = struct.unpack_from("<IIQQQQQQ", data, ph_off)
        if p_type == PT_LOAD and p_filesz > 0:
            loads.append((i, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align))
        elif p_type == PT_GNU_STACK:
            gnu_stacks.append(i)

    if not loads:
        return orig_size, orig_size

    modified = False
    zero_page = b"\x00" * PAGE_SIZE

    # Pass 1: trim trailing 4 KiB all-zero pages from the highest PT_LOAD.
    loads.sort(key=lambda item: item[1] + item[4])
    last_idx, last_off, last_vaddr, last_paddr, last_filesz, last_memsz, last_flags, last_align = loads[-1]
    old_end = last_off + last_filesz
    if old_end > len(data):
        raise ValueError(f"{path}: PT_LOAD[{last_idx}] exceeds file size ({old_end} > {len(data)})")

    min_end = max(last_off + min(last_filesz, PAGE_SIZE), e_phoff + e_phnum * e_phentsize)
    for _i, p_off, _pv, _pp, p_fsz, _p_msz, _pf, _pa in loads[:-1]:
        if p_off + p_fsz > min_end:
            min_end = p_off + p_fsz

    cur_end = old_end
    tail = (cur_end - last_off) % PAGE_SIZE
    if tail > 0 and cur_end - tail >= min_end:
        if data[cur_end - tail : cur_end] == b"\x00" * tail:
            cur_end -= tail
    while cur_end - PAGE_SIZE >= min_end:
        if data[cur_end - PAGE_SIZE : cur_end] == zero_page:
            cur_end -= PAGE_SIZE
        else:
            break

    if cur_end < old_end:
        last_filesz = cur_end - last_off
        _write_phdr(data, elf_class, e_phoff + last_idx * e_phentsize, PT_LOAD, last_off, last_vaddr, last_paddr, last_filesz, last_memsz, last_flags, last_align)
        loads[-1] = (last_idx, last_off, last_vaddr, last_paddr, last_filesz, last_memsz, last_flags, last_align)
        if e_shoff > 0 and e_shoff >= cur_end:
            _zero_shdr(data, elf_class)
            del data[cur_end:]
            e_shoff = 0
            e_shnum = 0
        elif e_shoff == 0 and e_shnum == 0 and cur_end < len(data):
            del data[cur_end:]
        modified = True

    # Pass 2: if single PT_LOAD + single PT_GNU_STACK, split out the largest interior zero-page run >= 64 KiB.
    if len(loads) == 1 and len(gnu_stacks) == 1 and e_phnum == 2:
        load_idx, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align = loads[0]
        gs_idx = gnu_stacks[0]
        seg_end = p_offset + p_filesz
        if p_align <= PAGE_SIZE and seg_end <= len(data) and p_filesz > MIN_INTERIOR_RUN + PAGE_SIZE:
            seg = data[p_offset:seg_end]
            n_pages = p_filesz // PAGE_SIZE
            best_z0 = 0
            best_z1 = 0
            pi = 1  # keep at least 1 page before hole
            while pi < n_pages:
                if seg[pi * PAGE_SIZE : (pi + 1) * PAGE_SIZE] == zero_page:
                    pj = pi
                    while pj < n_pages and seg[pj * PAGE_SIZE : (pj + 1) * PAGE_SIZE] == zero_page:
                        pj += 1
                    z0 = pi * PAGE_SIZE
                    z1 = pj * PAGE_SIZE
                    if z1 < p_filesz and (z1 - z0) > (best_z1 - best_z0):
                        best_z0 = z0
                        best_z1 = z1
                    pi = pj
                else:
                    pi += 1

            if (best_z1 - best_z0) >= MIN_INTERIOR_RUN:
                low_seg = (p_offset, p_vaddr, p_paddr, best_z0, best_z1, p_flags, p_align)
                high_seg = (p_offset + best_z0, p_vaddr + best_z1, p_paddr + best_z1, p_filesz - best_z1, p_memsz - best_z1, p_flags, p_align)
                new_data = bytearray(data[: p_offset + best_z0])
                new_data.extend(seg[best_z1:p_filesz])
                _zero_shdr(new_data, elf_class)
                # Write Phdr[0] = low_seg, Phdr[1] = high_seg (ascending p_vaddr order).
                _write_phdr(new_data, elf_class, e_phoff + 0 * e_phentsize, PT_LOAD, *low_seg)
                _write_phdr(new_data, elf_class, e_phoff + 1 * e_phentsize, PT_LOAD, *high_seg)
                data = new_data
                modified = True

    if not modified:
        return orig_size, orig_size

    tmp_path = f"{path}.trimtmp.{os.getpid()}"
    with open(tmp_path, "wb") as f:
        f.write(data)
    os.replace(tmp_path, path)
    return orig_size, len(data)


def main() -> int:
    ap = argparse.ArgumentParser(description="Trim trailing and interior all-zero BSS pages from freestanding ELF images")
    ap.add_argument("files", nargs="+")
    args = ap.parse_args()
    for fp in args.files:
        orig_sz, new_sz = trim_elf_bss(fp)
        saved = orig_sz - new_sz
        if saved > 0:
            pct = (saved * 100.0) / orig_sz if orig_sz else 0.0
            print(f"[trim_elf_bss] {fp}: {orig_sz} -> {new_sz} bytes (-{saved} B, -{pct:.1f}%)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
