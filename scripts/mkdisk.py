#!/usr/bin/env python3
"""Create, inject into, or inspect XuFS v5 (XUFS0050) 4 KiB-block CoW B+Tree disk images."""

from __future__ import annotations

import os
import re
import struct
import sys
import uuid

SECTOR_SIZE = 512
BLOCK_SIZE = 4096
BLOCK_SECTORS = 8
DEFAULT_TOTAL_BLOCKS = 16384  # 64 MiB (131,072 sectors)

XUFS_MAGIC = 0x3035303053465558       # "XUFS0050" LE
XUFS_VERSION = 5
XUFS_SUPER_BLK_A = 1
XUFS_SUPER_BLK_B = 2
XUFS_ZIL_START_BLK = 3
XUFS_AG_BLOCKS = 32768                # 128 MiB per AG (1 x 4K bitmap block)
XUFS_ROOT_INO = 1
XUFS_FIRST_INO = 2
XUFS_DEFAULT_SUBVOL_ID = 1

XUFS_BTREE_MAGIC = 0x4E544258         # "XBTN" LE
XUFS_TREE_ROOT = 1
XUFS_TREE_FS = 2
XUFS_TREE_REFCOUNT = 3
XUFS_TREE_CSUM = 4

XUFS_ITEM_INODE = 1
XUFS_ITEM_DIR_ENTRY = 2
XUFS_ITEM_EXTENT = 3
XUFS_ITEM_XATTR = 4
XUFS_ITEM_ORPHAN = 5

XUFS_CSUM_KIND_CRC32C = 1
XUFS_CSUM_KIND_AEAD = 2

XUFS_FLAG_FILE = 1
XUFS_FLAG_EXEC = 2
XUFS_FLAG_DIR = 4
XUFS_FLAG_QUARANTINE = 8
XUFS_FLAG_COW_SHARED = 32
XUFS_FLAG_ENCRYPTED = 64
XUFS_FLAG_SYMLINK = 128
XUFS_FLAG_ENC_DIR = 256

XUFS_EXT_INLINE = 1
XUFS_EXT_HOLE = 2
XUFS_EXT_SHARED = 4
XUFS_EXT_ENCRYPTED = 8
XUFS_MAX_INLINE_BYTES = 1536

XUFS_MAX_COMP = 255
XUFS_MAX_PATH = 4095

BLOCK_PTR_FMT = "<QQIBBHQ"            # 32 bytes
AG_DESC_FMT = "<QIIIIQ"               # 32 bytes
BTREE_HDR_FMT = "<IHBBHHIQQQ24s"      # 64 bytes
PTR_ENTRY_FMT = "<QQQQQIB3s"          # 48 bytes
LEAF_SLOT_FMT = "<QQQHHI"             # 32 bytes
SUBVOL_HEAD_FMT = "<QQQIB3s"          # 32 bytes (+ 32B BlockPtr + 64B name = 128B)
INODE_FMT = "<IIIIQQIHHQqqqqQ16sII16s"  # 128 bytes
DIRENT_HEAD_FMT = "<QBBHI"            # 16 bytes
EXTENT_REG_FMT = "<IIQQQ"             # 32 bytes
EXTENT_INLINE_HDR_FMT = "<IIQ"        # 16 bytes

MAX_INTERNAL_ENTRIES = (BLOCK_SIZE - 64) // 48  # 84
assert struct.calcsize(BLOCK_PTR_FMT) == 32
assert struct.calcsize(AG_DESC_FMT) == 32
assert struct.calcsize(BTREE_HDR_FMT) == 64
assert struct.calcsize(PTR_ENTRY_FMT) == 48
assert struct.calcsize(LEAF_SLOT_FMT) == 32
assert struct.calcsize(SUBVOL_HEAD_FMT) + 32 + 64 == 128
assert struct.calcsize(INODE_FMT) == 128
assert struct.calcsize(DIRENT_HEAD_FMT) == 16
assert struct.calcsize(EXTENT_REG_FMT) == 32
assert struct.calcsize(EXTENT_INLINE_HDR_FMT) == 16


def _make_crc32c_table() -> tuple[int, ...]:
    poly = 0x82F63B78
    tbl = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = ((c >> 1) ^ poly) if (c & 1) else (c >> 1)
        tbl.append(c & 0xFFFFFFFF)
    return tuple(tbl)


_CRC32C_BYTE = _make_crc32c_table()


def crc32c(data: bytes | bytearray | memoryview) -> int:
    if len(data) == 0:
        return 0
    crc = 0xFFFFFFFF
    tbl = _CRC32C_BYTE
    for b in data:
        crc = (crc >> 8) ^ tbl[(crc ^ b) & 0xFF]
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF


assert crc32c(b"123456789") == 0xE3069283


def fnv1a48(data: bytes) -> int:
    h = 0xCBF29CE484222325
    for b in data:
        h = ((h ^ b) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h & 0x0000FFFFFFFFFFFF


def fnv1a32(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


def choose_zil_blocks(total_blocks: int) -> int:
    if total_blocks < 512:
        return 0
    if total_blocks < 16384:
        return 32
    if total_blocks < 262144:
        return 64
    return 256


def pack_block_ptr(blk: int, txg: int, crc: int, level: int = 0, flags: int = 0) -> bytes:
    return struct.pack(BLOCK_PTR_FMT, blk, txg, crc & 0xFFFFFFFF, level & 0xFF, flags & 0xFF, 0, 0)


def unpack_block_ptr(buf: bytes | bytearray, off: int) -> tuple[int, int, int, int, int]:
    blk, txg, crc, level, flags, _pad, _res = struct.unpack_from(BLOCK_PTR_FMT, buf, off)
    return blk, txg, crc, level, flags


def seal_btree_node(node: bytearray) -> int:
    struct.pack_into("<I", node, 12, 0)
    c = crc32c(node)
    struct.pack_into("<I", node, 12, c)
    return c


def verify_btree_node(buf: bytes | bytearray, off: int, expect_crc: int | None = None) -> tuple[int, int, int, int, int, int]:
    raw = bytearray(buf[off : off + BLOCK_SIZE])
    if len(raw) != BLOCK_SIZE:
        raise ValueError("truncated XuFS v5 B+Tree node")
    magic, ver, level, tkind, nitems, free_off, stored_crc, txg, self_blk, owner_id, _res = struct.unpack_from(
        BTREE_HDR_FMT, raw, 0
    )
    if magic != XUFS_BTREE_MAGIC or ver != XUFS_VERSION:
        raise ValueError(f"bad XBTN header magic=0x{magic:08X} ver={ver}")
    struct.pack_into("<I", raw, 12, 0)
    calc_crc = crc32c(raw)
    if calc_crc != stored_crc:
        raise ValueError(f"XBTN CRC mismatch blk={self_blk}: stored=0x{stored_crc:08X} calc=0x{calc_crc:08X}")
    if expect_crc is not None and stored_crc != expect_crc:
        raise ValueError(f"XBTN Merkle CRC mismatch blk={self_blk}: ptr=0x{expect_crc:08X} node=0x{stored_crc:08X}")
    return level, tkind, nitems, free_off, txg, self_blk


def _pack_super(
    *,
    txg: int,
    total_blocks: int,
    free_blocks: int,
    data_start_blk: int,
    next_ino: int,
    total_inodes: int,
    ag_count: int,
    zil_blocks: int,
    vol_uuid: bytes,
    label: bytes,
    root_tree_ptr: bytes,
    refcount_tree_ptr: bytes,
    csum_tree_ptr: bytes,
    ag_dir_ptr: bytes,
    keybag_ptr: bytes,
    zil_checkpoint_seq: int = 0,
    default_subvol_id: int = XUFS_DEFAULT_SUBVOL_ID,
) -> bytes:
    sb = bytearray(BLOCK_SIZE)
    struct.pack_into(
        "<QIIQQQQQQIIIIQQQQQ",
        sb,
        0,
        XUFS_MAGIC,
        XUFS_VERSION,
        BLOCK_SIZE,
        txg,
        total_blocks,
        free_blocks,
        data_start_blk,
        next_ino,
        total_inodes,
        XUFS_AG_BLOCKS,
        ag_count,
        XUFS_ZIL_START_BLK,
        zil_blocks,
        zil_checkpoint_seq,
        default_subvol_id,
        0,  # compat_flags
        0,  # ro_compat_flags
        0,  # incompat_flags
    )
    sb[120:136] = vol_uuid[:16].ljust(16, b"\x00")
    sb[136:200] = label[:64].ljust(64, b"\x00")
    sb[200:232] = root_tree_ptr
    sb[232:264] = refcount_tree_ptr
    sb[264:296] = csum_tree_ptr
    sb[296:328] = ag_dir_ptr
    sb[328:360] = keybag_ptr
    sb_crc = crc32c(sb[:4092])
    struct.pack_into("<I", sb, 4092, sb_crc)
    return bytes(sb)


def _build_btree(
    buf: bytearray,
    alloc_blk,
    tree_kind: int,
    owner_id: int,
    txg: int,
    items: list[tuple[tuple[int, int, int], bytes]],
) -> bytes:
    """Pack sorted (key, payload) items into a balanced 4 KiB CoW B+Tree and return root BlockPtr."""
    items_sorted = sorted(items, key=lambda kv: kv[0])
    # Pack leaf nodes
    cur_level: list[tuple[tuple[int, int, int], int, int, int]] = []  # (first_key, blk, txg, crc)
    idx = 0
    if not items_sorted:
        blk = alloc_blk()
        node = bytearray(BLOCK_SIZE)
        struct.pack_into(BTREE_HDR_FMT, node, 0, XUFS_BTREE_MAGIC, XUFS_VERSION, 0, tree_kind, 0, BLOCK_SIZE, 0, txg, blk, owner_id, b"\x00" * 24)
        c = seal_btree_node(node)
        buf[blk * BLOCK_SIZE : (blk + 1) * BLOCK_SIZE] = node
        return pack_block_ptr(blk, txg, c, 0, 0)

    while idx < len(items_sorted):
        chunk: list[tuple[tuple[int, int, int], bytes]] = []
        used_slots_end = 64
        free_off = BLOCK_SIZE
        while idx < len(items_sorted):
            k, payload = items_sorted[idx]
            plen = len(payload)
            if plen > 2048:
                raise ValueError(f"B+Tree leaf payload too large: {plen}")
            need_end = used_slots_end + 32
            new_free = free_off - plen
            if chunk and need_end > new_free:
                break
            chunk.append((k, payload))
            used_slots_end = need_end
            free_off = new_free
            idx += 1
        blk = alloc_blk()
        node = bytearray(BLOCK_SIZE)
        w_off = BLOCK_SIZE
        for si, (k, payload) in enumerate(chunk):
            w_off -= len(payload)
            node[w_off : w_off + len(payload)] = payload
            struct.pack_into(LEAF_SLOT_FMT, node, 64 + si * 32, k[0], k[1], k[2], w_off, len(payload), 0)
        struct.pack_into(
            BTREE_HDR_FMT, node, 0,
            XUFS_BTREE_MAGIC, XUFS_VERSION, 0, tree_kind,
            len(chunk), w_off, 0, txg, blk, owner_id, b"\x00" * 24,
        )
        c = seal_btree_node(node)
        buf[blk * BLOCK_SIZE : (blk + 1) * BLOCK_SIZE] = node
        cur_level.append((chunk[0][0], blk, txg, c))

    level = 0
    while len(cur_level) > 1:
        level += 1
        next_level: list[tuple[tuple[int, int, int], int, int, int]] = []
        pos = 0
        while pos < len(cur_level):
            grp = cur_level[pos : pos + MAX_INTERNAL_ENTRIES]
            pos += MAX_INTERNAL_ENTRIES
            blk = alloc_blk()
            node = bytearray(BLOCK_SIZE)
            for si, (fk, cblk, ctxg, ccrc) in enumerate(grp):
                struct.pack_into(
                    PTR_ENTRY_FMT, node, 64 + si * 48,
                    fk[0], fk[1], fk[2], cblk, ctxg, ccrc, level - 1, b"\x00\x00\x00",
                )
            struct.pack_into(
                BTREE_HDR_FMT, node, 0,
                XUFS_BTREE_MAGIC, XUFS_VERSION, level, tree_kind,
                len(grp), BLOCK_SIZE, 0, txg, blk, owner_id, b"\x00" * 24,
            )
            c = seal_btree_node(node)
            buf[blk * BLOCK_SIZE : (blk + 1) * BLOCK_SIZE] = node
            next_level.append((grp[0][0], blk, txg, c))
        cur_level = next_level

    _fk, root_blk, root_txg, root_crc = cur_level[0]
    return pack_block_ptr(root_blk, root_txg, root_crc, level, 0)


def _pack_ag_dir(buf: bytearray, alloc_blk, txg: int, ag_count: int, ag_descs: dict[int, bytes]) -> bytes:
    """Build hierarchical 128-way Merkle AG-Dir (level 0: <=128 AGs, level 1: <=16384, level 2: <=2M)."""
    leaf_blocks: dict[int, bytes] = {}
    used_l0 = sorted({ag_idx >> 7 for ag_idx in ag_descs.keys()})
    for l0_idx in used_l0:
        leaf = bytearray(BLOCK_SIZE)
        for sub in range(128):
            ag_idx = (l0_idx << 7) + sub
            desc = ag_descs.get(ag_idx)
            if desc is not None:
                leaf[sub * 32 : sub * 32 + 32] = desc
        blk = alloc_blk()
        buf[blk * BLOCK_SIZE : (blk + 1) * BLOCK_SIZE] = leaf
        leaf_blocks[l0_idx] = pack_block_ptr(blk, txg, crc32c(leaf), 0, 0)

    if ag_count <= 128:
        return leaf_blocks.get(0, pack_block_ptr(0, 0, 0, 0, 0))

    l1_blocks: dict[int, bytes] = {}
    used_l1 = sorted({l0_idx >> 7 for l0_idx in leaf_blocks.keys()})
    for l1_idx in used_l1:
        node = bytearray(BLOCK_SIZE)
        for sub in range(128):
            l0_idx = (l1_idx << 7) + sub
            ptr = leaf_blocks.get(l0_idx)
            if ptr is not None:
                node[sub * 32 : sub * 32 + 32] = ptr
        blk = alloc_blk()
        buf[blk * BLOCK_SIZE : (blk + 1) * BLOCK_SIZE] = node
        l1_blocks[l1_idx] = pack_block_ptr(blk, txg, crc32c(node), 1, 0)

    if ag_count <= 128 * 128:
        return l1_blocks.get(0, pack_block_ptr(0, 0, 0, 1, 0))

    root = bytearray(BLOCK_SIZE)
    for l1_idx, ptr in l1_blocks.items():
        if l1_idx < 128:
            root[l1_idx * 32 : l1_idx * 32 + 32] = ptr
    blk = alloc_blk()
    buf[blk * BLOCK_SIZE : (blk + 1) * BLOCK_SIZE] = root
    return pack_block_ptr(blk, txg, crc32c(root), 2, 0)


def _normalize_entries(entries: list[tuple[str, bytes, int]]) -> list[tuple[str, bytes, int]]:
    """Deduplicate by normalized path (later entry wins)."""
    ordered: dict[str, tuple[bytes, int]] = {}
    for raw_path, data, flags in entries:
        parts = [p for p in raw_path.replace("\\", "/").split("/") if p and p != "."]
        if not parts:
            continue
        norm = "/" + "/".join(parts)
        ordered[norm] = (data, flags)
    return [(k, v[0], v[1]) for k, v in ordered.items()]


def build_xufs_image_bytes(
    files: list[tuple[str, bytes, int]],
    *,
    dirs: list[str] | None = None,
    total_blocks: int = DEFAULT_TOTAL_BLOCKS,
    base_txg: int = 0,
    vol_uuid: bytes | None = None,
    label: bytes = b"XUOS-ROOT",
) -> bytes:
    """Build a complete valid XuFS v5 (XUFS0050) image bytearray of `total_blocks` 4 KiB blocks."""
    norm_files = _normalize_entries(files)
    # Estimate required blocks and auto-grow if necessary
    data_blks_est = sum(0 if len(d) <= XUFS_MAX_INLINE_BYTES else (len(d) + BLOCK_SIZE - 1) // BLOCK_SIZE for _p, d, _f in norm_files)
    meta_blks_est = max(64, len(norm_files) * 2 + 128)
    zil_blocks = choose_zil_blocks(total_blocks)
    min_blocks = XUFS_ZIL_START_BLK + zil_blocks + data_blks_est + meta_blks_est + 2048
    while total_blocks < min_blocks:
        total_blocks += 4096  # +16 MiB increments
        zil_blocks = choose_zil_blocks(total_blocks)

    data_start_blk = XUFS_ZIL_START_BLK + zil_blocks
    ag_count = (total_blocks + XUFS_AG_BLOCKS - 1) // XUFS_AG_BLOCKS
    has_backup_sb = total_blocks >= 4096
    backup_sb_blk = total_blocks - 1 if has_backup_sb else -1

    buf = bytearray(total_blocks * BLOCK_SIZE)
    # Block 0: Host seed for blktest
    seed = b"XU-HOST-SEED-SECTOR0"
    buf[0 : len(seed)] = seed

    # Track allocated blocks across AGs (using simple bump cursor per AG)
    alloc_cursor = data_start_blk
    ag_bitmaps: dict[int, bytearray] = {}

    def _mark_used(blk: int) -> None:
        ag = blk // XUFS_AG_BLOCKS
        off_in_ag = blk % XUFS_AG_BLOCKS
        bm = ag_bitmaps.get(ag)
        if bm is None:
            bm = bytearray(BLOCK_SIZE)
            ag_bitmaps[ag] = bm
        bm[off_in_ag >> 3] |= 1 << (off_in_ag & 7)

    # Reserve fixed header blocks [0 .. data_start_blk - 1]
    for b in range(data_start_blk):
        _mark_used(b)
    if has_backup_sb:
        _mark_used(backup_sb_blk)

    def alloc_blk() -> int:
        nonlocal alloc_cursor
        while alloc_cursor < total_blocks:
            if alloc_cursor == backup_sb_blk:
                alloc_cursor += 1
                continue
            b = alloc_cursor
            alloc_cursor += 1
            _mark_used(b)
            return b
        raise ValueError("Out of space building XuFS v5 image")

    def alloc_run(count: int) -> int:
        nonlocal alloc_cursor
        if has_backup_sb and alloc_cursor <= backup_sb_blk < alloc_cursor + count:
            raise ValueError("Out of contiguous space before backup superblock")
        if alloc_cursor + count > total_blocks:
            raise ValueError(f"Out of space allocating {count} blocks in XuFS v5 image")
        start = alloc_cursor
        alloc_cursor += count
        for b in range(start, start + count):
            _mark_used(b)
        return start

    txg = base_txg + 1
    next_ino = XUFS_FIRST_INO
    live_inodes = 1
    fs_items: list[tuple[tuple[int, int, int], bytes]] = []
    csum_chunks: dict[int, list[int]] = {}
    dir_inos: dict[str, int] = {"/": XUFS_ROOT_INO}
    dir_entries_seen: dict[tuple[int, int], int] = {}

    def _next_dir_key(parent_ino: int, wire_name: bytes) -> tuple[int, int, int]:
        h48 = fnv1a48(wire_name)
        seq = dir_entries_seen.get((parent_ino, h48), 0)
        dir_entries_seen[(parent_ino, h48)] = seq + 1
        return (parent_ino, XUFS_ITEM_DIR_ENTRY, (h48 << 16) | (seq & 0xFFFF))

    def _pack_inode(mode: int, nlink: int, size: int, blocks_4k: int, flags: int, parent_ino: int, file_crc: int) -> bytes:
        nonce = os.urandom(16)
        return struct.pack(
            INODE_FMT,
            mode,
            0,  # uid
            0,  # gid
            nlink,
            size,
            blocks_4k,
            flags,
            0,  # xattr_count
            0,  # crypt_slot
            parent_ino,
            0,  # atime_ns
            0,  # mtime_ns
            0,  # ctime_ns
            0,  # btime_ns
            txg,
            nonce,
            file_crc & 0xFFFFFFFF,
            0,
            b"\x00" * 16,
        )

    def _ensure_dir(path_str: str) -> int:
        nonlocal next_ino, live_inodes
        norm = "/" + "/".join(p for p in path_str.replace("\\", "/").split("/") if p and p != ".")
        if norm in dir_inos:
            return dir_inos[norm]
        parts = norm.strip("/").split("/")
        cur_path = ""
        parent_ino = XUFS_ROOT_INO
        for seg in parts:
            cur_path = f"{cur_path}/{seg}"
            if cur_path in dir_inos:
                parent_ino = dir_inos[cur_path]
                continue
            seg_b = seg.encode("utf-8")
            if not (0 < len(seg_b) <= XUFS_MAX_COMP):
                raise ValueError(f"UTF-8 component length out of range (1..255): {seg}")
            ino = next_ino
            next_ino += 1
            live_inodes += 1
            dir_inos[cur_path] = ino
            fs_items.append(((ino, XUFS_ITEM_INODE, 0), _pack_inode(0o040755, 2, 0, 0, XUFS_FLAG_DIR, parent_ino, 0)))
            dhead = struct.pack(DIRENT_HEAD_FMT, ino, 4, 0, len(seg_b), fnv1a32(seg_b))
            fs_items.append((_next_dir_key(parent_ino, seg_b), dhead + seg_b))
            parent_ino = ino
        return parent_ino

    # Root directory inode 1
    fs_items.append(((XUFS_ROOT_INO, XUFS_ITEM_INODE, 0), _pack_inode(0o040755, 2, 0, 0, XUFS_FLAG_DIR, XUFS_ROOT_INO, 0)))
    for base_d in ("/etc", "/tmp", "/bin", "/apps"):
        _ensure_dir(base_d)
    if dirs:
        for d in dirs:
            _ensure_dir(d)

    for path_str, data, flags in norm_files:
        if len(path_str.encode("utf-8")) > XUFS_MAX_PATH:
            raise ValueError(f"Path exceeds MAX_PATH ({XUFS_MAX_PATH}): {path_str}")
        parent_path, base_name = path_str.rsplit("/", 1)
        parent_ino = _ensure_dir(parent_path or "/")
        base_b = base_name.encode("utf-8")
        if not (0 < len(base_b) <= XUFS_MAX_COMP):
            raise ValueError(f"Component exceeds MAX_COMP ({XUFS_MAX_COMP}): {base_name}")
        ino = next_ino
        next_ino += 1
        live_inodes += 1
        is_exec = (flags & XUFS_FLAG_EXEC) != 0
        is_sym = (flags & XUFS_FLAG_SYMLINK) != 0
        mode = 0o120777 if is_sym else (0o100755 if is_exec else 0o100644)
        dtype = 10 if is_sym else 8
        ino_flags = (flags | (XUFS_FLAG_SYMLINK if is_sym else XUFS_FLAG_FILE)) & ~XUFS_FLAG_DIR
        file_crc = crc32c(data)

        if len(data) <= XUFS_MAX_INLINE_BYTES:
            fs_items.append(((ino, XUFS_ITEM_INODE, 0), _pack_inode(mode, 1, len(data), 0, ino_flags, parent_ino, file_crc)))
            ehdr = struct.pack(EXTENT_INLINE_HDR_FMT, XUFS_EXT_INLINE, len(data), txg)
            fs_items.append(((ino, XUFS_ITEM_EXTENT, 0), ehdr + data))
        else:
            blk_cnt = (len(data) + BLOCK_SIZE - 1) // BLOCK_SIZE
            start_blk = alloc_run(blk_cnt)
            off = start_blk * BLOCK_SIZE
            buf[off : off + len(data)] = data
            for bi in range(blk_cnt):
                bnum = start_blk + bi
                boff = bnum * BLOCK_SIZE
                bcrc = crc32c(buf[boff : boff + BLOCK_SIZE])
                cbase = bnum & ~255
                arr = csum_chunks.get(cbase)
                if arr is None:
                    arr = [0] * 256
                    csum_chunks[cbase] = arr
                arr[bnum & 255] = bcrc
            fs_items.append(((ino, XUFS_ITEM_INODE, 0), _pack_inode(mode, 1, len(data), blk_cnt, ino_flags, parent_ino, file_crc)))
            fs_items.append(((ino, XUFS_ITEM_EXTENT, 0), struct.pack(EXTENT_REG_FMT, 0, blk_cnt, start_blk, txg, 0)))

        dhead = struct.pack(DIRENT_HEAD_FMT, ino, dtype, 0, len(base_b), fnv1a32(base_b))
        fs_items.append((_next_dir_key(parent_ino, base_b), dhead + base_b))

    # Build CSUM_TAG_TREE, FS_TREE, and ROOT_TREE
    csum_items = [
        ((0, XUFS_CSUM_KIND_CRC32C, cbase), struct.pack("<256I", *vals))
        for cbase, vals in csum_chunks.items()
    ]
    csum_root_ptr = _build_btree(buf, alloc_blk, XUFS_TREE_CSUM, 0, txg, csum_items) if csum_items else pack_block_ptr(0, 0, 0, 0, 0)
    fs_root_ptr = _build_btree(buf, alloc_blk, XUFS_TREE_FS, XUFS_DEFAULT_SUBVOL_ID, txg, fs_items)

    subvol_name = b"@root".ljust(64, b"\x00")
    subvol_payload = struct.pack(SUBVOL_HEAD_FMT, XUFS_DEFAULT_SUBVOL_ID, 0, txg, 0, 5, b"\x00\x00\x00") + fs_root_ptr + subvol_name
    root_tree_ptr = _build_btree(buf, alloc_blk, XUFS_TREE_ROOT, 0, txg, [((XUFS_DEFAULT_SUBVOL_ID, 1, 0), subvol_payload)])
    refcount_root_ptr = pack_block_ptr(0, 0, 0, 0, 0)
    keybag_ptr = pack_block_ptr(0, 0, 0, 0, 0)

    # Reserve AG bitmap blocks + AG directory blocks iteratively until fixed point
    active_ags = sorted(ag_bitmaps.keys())
    bm_blks: dict[int, int] = {}
    for ag in active_ags:
        bm_blks[ag] = alloc_blk()

    # Reserve AG dir blocks (at most 1 leaf for <=128 AGs, +1 for <=16384, +1 for >16384)
    ag_dir_count = 1 if ag_count <= 128 else (2 if ag_count <= 16384 else 3)
    # Allocate AG-dir blocks up front so bitmaps reflect them accurately
    ag_dir_reserved = [alloc_blk() for _ in range(ag_dir_count)]
    # Re-write AG-dir using exact reserved blocks
    ag_dir_idx_pos = 0

    def _alloc_ag_dir_blk() -> int:
        nonlocal ag_dir_idx_pos
        if ag_dir_idx_pos >= len(ag_dir_reserved):
            raise ValueError("AG-dir reservation overflow")
        b = ag_dir_reserved[ag_dir_idx_pos]
        ag_dir_idx_pos += 1
        return b

    # Write final AG bitmap blocks & compute exact free_blocks
    ag_descs: dict[int, bytes] = {}
    total_used_blocks = 0
    for ag in active_ags:
        bm = ag_bitmaps[ag]
        ag_start = ag * XUFS_AG_BLOCKS
        ag_span = min(XUFS_AG_BLOCKS, total_blocks - ag_start)
        used_in_ag = 0
        for off in range(ag_span):
            if (bm[off >> 3] & (1 << (off & 7))) != 0:
                used_in_ag += 1
        total_used_blocks += used_in_ag
        bm_blk = bm_blks[ag]
        buf[bm_blk * BLOCK_SIZE : (bm_blk + 1) * BLOCK_SIZE] = bm
        ag_free = ag_span - used_in_ag
        ag_descs[ag] = struct.pack(AG_DESC_FMT, bm_blk, ag_free, 0, crc32c(bm), 0, 0)

    # Ensure ag_idx 0 exists even if empty
    ag_dir_ptr = _pack_ag_dir(buf, _alloc_ag_dir_blk, txg, ag_count, ag_descs)
    free_blocks = total_blocks - total_used_blocks
    if vol_uuid is None:
        vol_uuid = uuid.uuid4().bytes

    sb_a = _pack_super(
        txg=base_txg + 1,
        total_blocks=total_blocks,
        free_blocks=free_blocks,
        data_start_blk=data_start_blk,
        next_ino=next_ino,
        total_inodes=live_inodes,
        ag_count=ag_count,
        zil_blocks=zil_blocks,
        vol_uuid=vol_uuid,
        label=label,
        root_tree_ptr=root_tree_ptr,
        refcount_tree_ptr=refcount_root_ptr,
        csum_tree_ptr=csum_root_ptr,
        ag_dir_ptr=ag_dir_ptr,
        keybag_ptr=keybag_ptr,
    )
    sb_b = _pack_super(
        txg=base_txg + 2,
        total_blocks=total_blocks,
        free_blocks=free_blocks,
        data_start_blk=data_start_blk,
        next_ino=next_ino,
        total_inodes=live_inodes,
        ag_count=ag_count,
        zil_blocks=zil_blocks,
        vol_uuid=vol_uuid,
        label=label,
        root_tree_ptr=root_tree_ptr,
        refcount_tree_ptr=refcount_root_ptr,
        csum_tree_ptr=csum_root_ptr,
        ag_dir_ptr=ag_dir_ptr,
        keybag_ptr=keybag_ptr,
    )
    buf[XUFS_SUPER_BLK_A * BLOCK_SIZE : (XUFS_SUPER_BLK_A + 1) * BLOCK_SIZE] = sb_a
    buf[XUFS_SUPER_BLK_B * BLOCK_SIZE : (XUFS_SUPER_BLK_B + 1) * BLOCK_SIZE] = sb_b
    if has_backup_sb:
        buf[backup_sb_blk * BLOCK_SIZE : (backup_sb_blk + 1) * BLOCK_SIZE] = sb_b
    return bytes(buf)


def build_disk(disk_path: str, file_specs: list[tuple[str, str]], total_blocks: int = DEFAULT_TOTAL_BLOCKS) -> None:
    files: list[tuple[str, bytes, int]] = [
        ("/etc/motd", b"Welcome to Xu OS (XuFS on VirtIO-Blk)!\n", XUFS_FLAG_FILE),
        ("/etc/locale.conf", b"en-US\n", XUFS_FLAG_FILE),
    ]
    fixture_packed = False
    for guest_path, host_path in file_specs:
        with open(host_path, "rb") as f:
            files.append((guest_path, f.read(), XUFS_FLAG_EXEC))
        if (
            not fixture_packed
            and guest_path.startswith("/apps/XuNative.xapp/bin/main-")
            and guest_path.endswith(".xex")
        ):
            fix_path = host_path + ".pkgfix"
            if os.path.exists(fix_path):
                with open(fix_path, "rb") as ff:
                    files.append(("/etc/pkg/xunative_fixtures.dat", ff.read(), XUFS_FLAG_FILE))
                fixture_packed = True

    img = build_xufs_image_bytes(files, total_blocks=total_blocks)
    os.makedirs(os.path.dirname(os.path.abspath(disk_path)), exist_ok=True)
    with open(disk_path, "wb") as f:
        f.write(img)


def _load_super_bytes(buf: bytes | bytearray, part_lba: int = 0) -> tuple[int, dict]:
    base = part_lba * SECTOR_SIZE
    best_slot = -1
    best_sb: dict | None = None
    best_txg = -1
    for slot in (XUFS_SUPER_BLK_A, XUFS_SUPER_BLK_B):
        off = base + slot * BLOCK_SIZE
        if off + BLOCK_SIZE > len(buf):
            continue
        raw = buf[off : off + BLOCK_SIZE]
        magic, ver, bsz, txg, tot, free, dstart, next_ino, tot_ino, ag_b, ag_c, zil_s, zil_b, zil_seq, def_sv, compat, ro_compat, incompat = struct.unpack_from(
            "<QIIQQQQQQIIIIQQQQQ", raw, 0
        )
        scrc = struct.unpack_from("<I", raw, 4092)[0]
        if magic != XUFS_MAGIC or ver != XUFS_VERSION or bsz != BLOCK_SIZE:
            continue
        if crc32c(raw[:4092]) != scrc:
            continue
        if txg >= best_txg:
            best_txg = txg
            best_slot = slot
            best_sb = {
                "slot": slot,
                "version": ver,
                "block_bytes": bsz,
                "txg": txg,
                "total_blocks": tot,
                "free_blocks": free,
                "data_start_blk": dstart,
                "next_ino": next_ino,
                "total_inodes": tot_ino,
                "ag_blocks": ag_b,
                "ag_count": ag_c,
                "zil_start_blk": zil_s,
                "zil_blocks": zil_b,
                "zil_checkpoint_seq": zil_seq,
                "default_subvol_id": def_sv,
                "compat_flags": compat,
                "ro_compat_flags": ro_compat,
                "incompat_flags": incompat,
                "uuid": bytes(raw[120:136]),
                "label": bytes(raw[136:200]),
                "root_tree": unpack_block_ptr(raw, 200),
                "refcount_tree": unpack_block_ptr(raw, 232),
                "csum_tree": unpack_block_ptr(raw, 264),
                "ag_dir_root": unpack_block_ptr(raw, 296),
                "keybag_ptr": unpack_block_ptr(raw, 328),
                "super_crc32c": scrc,
            }
    if best_sb is None:
        raise ValueError("invalid or missing XuFS v5 (XUFS0050) superblock")
    return best_slot, best_sb


def _btree_collect_items(buf: bytes | bytearray, base: int, ptr: tuple[int, int, int, int, int]) -> list[tuple[tuple[int, int, int], bytes]]:
    blk, _txg, ecrc, _lvl, _fl = ptr
    if blk == 0:
        return []
    out: list[tuple[tuple[int, int, int], bytes]] = []

    def _walk(b: int, want_crc: int) -> None:
        off = base + b * BLOCK_SIZE
        level, _tk, nitems, _fo, _ntxg, self_b = verify_btree_node(buf, off, want_crc)
        if self_b != b:
            raise ValueError(f"XBTN self_blk mismatch: expected {b}, got {self_b}")
        if level == 0:
            for i in range(nitems):
                oid, kind, koff, doff, dlen, _fl = struct.unpack_from(LEAF_SLOT_FMT, buf, off + 64 + i * 32)
                out.append(((oid, kind, koff), bytes(buf[off + doff : off + doff + dlen])))
        else:
            for i in range(nitems):
                _k0, _k1, _k2, cblk, _ctxg, ccrc, _clvl, _pad = struct.unpack_from(PTR_ENTRY_FMT, buf, off + 64 + i * 48)
                _walk(cblk, ccrc)

    _walk(blk, ecrc)
    return out


def _extract_volume(buf: bytes | bytearray, part_lba: int = 0) -> tuple[dict, dict[int, tuple], list[tuple[int, int, bytes]], dict[int, list[tuple[int, bytes]]]]:
    """Parse superblock, root tree, and default subvolume FS tree items with full Merkle verification."""
    _slot, sb = _load_super_bytes(buf, part_lba)
    base = part_lba * SECTOR_SIZE
    root_items = _btree_collect_items(buf, base, sb["root_tree"])
    fs_root_ptr = None
    for (oid, kind, _koff), payload in root_items:
        if oid == sb["default_subvol_id"] and kind == 1 and len(payload) >= 64:
            fs_root_ptr = unpack_block_ptr(payload, 32)
            break
    if fs_root_ptr is None:
        raise ValueError("missing default subvolume in XuFS v5 root tree")
    fs_items = _btree_collect_items(buf, base, fs_root_ptr)
    inodes: dict[int, tuple] = {}
    dirents: list[tuple[int, int, bytes]] = []  # (parent_ino, child_ino, name_bytes)
    extents: dict[int, list[tuple[int, bytes]]] = {}
    for (oid, kind, koff), payload in fs_items:
        if kind == XUFS_ITEM_INODE and len(payload) >= 128:
            inodes[oid] = struct.unpack_from(INODE_FMT, payload, 0)
        elif kind == XUFS_ITEM_DIR_ENTRY and len(payload) >= 16:
            child_ino, _dt, _fl, nlen, _hh = struct.unpack_from(DIRENT_HEAD_FMT, payload, 0)
            dirents.append((oid, child_ino, payload[16 : 16 + nlen]))
        elif kind == XUFS_ITEM_EXTENT:
            extents.setdefault(oid, []).append((koff, payload))
    return sb, inodes, dirents, extents


def _read_inode_data(buf: bytes | bytearray, base: int, ino_tup: tuple, ext_list: list[tuple[int, bytes]]) -> bytes:
    size = ino_tup[4]
    if size == 0:
        return b""
    ext_map: dict[int, bytes] = dict(ext_list)
    # Check inline extent
    if 0 in ext_map and len(ext_map[0]) >= 16:
        eflags, ilen, _wtxg = struct.unpack_from(EXTENT_INLINE_HDR_FMT, ext_map[0], 0)
        if (eflags & XUFS_EXT_INLINE) != 0:
            return ext_map[0][16 : 16 + min(ilen, size)]
    total_blks = (size + BLOCK_SIZE - 1) // BLOCK_SIZE
    out = bytearray(total_blks * BLOCK_SIZE)
    for lstart, payload in sorted(ext_list):
        if len(payload) < 32:
            continue
        eflags, bcnt, pblk, _wtxg, _res = struct.unpack_from(EXTENT_REG_FMT, payload, 0)
        if (eflags & XUFS_EXT_HOLE) != 0 or pblk == 0:
            continue
        for bi in range(bcnt):
            lblk = lstart + bi
            if lblk >= total_blks:
                break
            src_off = base + (pblk + bi) * BLOCK_SIZE
            dst_off = lblk * BLOCK_SIZE
            out[dst_off : dst_off + BLOCK_SIZE] = buf[src_off : src_off + BLOCK_SIZE]
    return bytes(out[:size])


def inspect_xufs_bytes(buf: bytes | bytearray, part_lba: int = 0) -> dict:
    """Return verified XuFS v5 superblock metadata and `{full_path: (ino, mode, size, flags)}` map."""
    sb, inodes, dirents, _extents = _extract_volume(buf, part_lba)
    children: dict[int, list[tuple[str, int]]] = {}
    for p_ino, c_ino, nb in dirents:
        children.setdefault(p_ino, []).append((nb.decode("utf-8", errors="replace"), c_ino))
    paths: dict[str, tuple[int, int, int, int]] = {}

    def _visit(cur_ino: int, cur_path: str) -> None:
        tup = inodes.get(cur_ino)
        if tup is None:
            return
        mode, size, flags = tup[0], tup[4], tup[6]
        paths[cur_path] = (cur_ino, mode, size, flags)
        for nm, c_ino in children.get(cur_ino, []):
            np = f"/{nm}" if cur_path == "/" else f"{cur_path}/{nm}"
            _visit(c_ino, np)

    _visit(XUFS_ROOT_INO, "/")
    return {"super": sb, "paths": paths}


def read_xufs_file_bytes(buf: bytes | bytearray, target_path: str, part_lba: int = 0) -> bytes | None:
    sb, inodes, dirents, extents = _extract_volume(buf, part_lba)
    _ = sb
    base = part_lba * SECTOR_SIZE
    parts = [p for p in target_path.replace("\\", "/").split("/") if p and p != "."]
    if not parts:
        return None
    child_map: dict[tuple[int, bytes], int] = {(p_ino, nb): c_ino for p_ino, c_ino, nb in dirents}
    cur = XUFS_ROOT_INO
    for seg in parts:
        nxt = child_map.get((cur, seg.encode("utf-8")))
        if nxt is None:
            return None
        cur = nxt
    tup = inodes.get(cur)
    if tup is None or (tup[6] & XUFS_FLAG_DIR) != 0:
        return None
    return _read_inode_data(buf, base, tup, extents.get(cur, []))


def read_xufs_file(disk_path: str, target_path: str) -> bytes | None:
    with open(disk_path, "rb") as f:
        return read_xufs_file_bytes(f.read(), target_path, 0)


def inject_xufs_files(disk_bytes: bytes, extras: list[tuple[str, bytes, int]]) -> bytes:
    """Merge `extras` into an existing XuFS v5 image, auto-growing in 16 MiB steps if needed."""
    sb, inodes, dirents, extents = _extract_volume(disk_bytes, 0)
    children: dict[int, list[tuple[bytes, int]]] = {}
    for p_ino, c_ino, nb in dirents:
        children.setdefault(p_ino, []).append((nb, c_ino))
    files: list[tuple[str, bytes, int]] = []
    dirs: list[str] = []

    def _collect(cur_ino: int, cur_path: str) -> None:
        tup = inodes.get(cur_ino)
        if tup is None:
            return
        if (tup[6] & XUFS_FLAG_DIR) != 0:
            if cur_path != "/":
                dirs.append(cur_path)
            for nb, c_ino in children.get(cur_ino, []):
                nm = nb.decode("utf-8")
                np = f"/{nm}" if cur_path == "/" else f"{cur_path}/{nm}"
                _collect(c_ino, np)
        else:
            payload = _read_inode_data(disk_bytes, 0, tup, extents.get(cur_ino, []))
            files.append((cur_path, payload, tup[6]))

    _collect(XUFS_ROOT_INO, "/")
    files.extend(extras)
    return build_xufs_image_bytes(
        files,
        dirs=dirs,
        total_blocks=sb["total_blocks"],
        base_txg=sb["txg"],
        vol_uuid=sb["uuid"],
        label=sb["label"],
    )


def print_xufs_info(disk_path: str) -> int:
    with open(disk_path, "rb") as f:
        buf = f.read()
    info = inspect_xufs_bytes(buf, 0)
    sb = info["super"]
    print(
        f"XuFS v5 (XUFS0050) slot={sb['slot']} txg={sb['txg']} block_bytes=4096 "
        f"total_blocks={sb['total_blocks']} free_blocks={sb['free_blocks']} "
        f"ag_count={sb['ag_count']} zil_blocks={sb['zil_blocks']} "
        f"inodes={sb['total_inodes']} super_crc=0x{sb['super_crc32c']:08X} (OK)"
    )
    for path, (ino, mode, size, flags) in sorted(info["paths"].items()):
        kind = "DIR " if (flags & XUFS_FLAG_DIR) != 0 else ("LINK" if (flags & XUFS_FLAG_SYMLINK) != 0 else "FILE")
        print(f"  [{ino:4d}] {kind} mode=0{mode & 0o7777:03o} size={size:8d} flags={flags:3d} {path}")
    return 0


def collect_xu_stdlib_specs(src_root: str) -> list[tuple[str, str]]:
    seeds = [
        "runtime/core", "runtime", "errors", "unicode", "unicode/utf8",
        "strings", "strconv", "math", "fmt", "io", "os",
        "bytes", "cmp", "sort", "sync", "time",
    ]
    seen: set[str] = set()
    queue = list(seeds)
    specs: list[tuple[str, str]] = []
    imp_re = re.compile(r"^(?:[a-zA-Z0-9_]+\s+)?#([a-zA-Z0-9_/]+)", re.M)
    while queue:
        pkg = queue.pop(0)
        if pkg in seen:
            continue
        seen.add(pkg)
        d = os.path.join(src_root, pkg)
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".xu"):
                continue
            hp = os.path.join(d, fn)
            specs.append((f"/etc/xu/src/{pkg}/{fn}", hp))
            with open(hp, encoding="utf-8", errors="ignore") as f:
                txt = f.read()
            for m in imp_re.finditer(txt):
                imp = m.group(1)
                if imp not in seen and os.path.isdir(os.path.join(src_root, imp)):
                    queue.append(imp)
    return specs


def main() -> int:
    if len(sys.argv) == 4 and sys.argv[1] == "--read":
        data = read_xufs_file(sys.argv[2], sys.argv[3])
        if data is None:
            return 1
        sys.stdout.buffer.write(data)
        return 0
    if len(sys.argv) == 3 and sys.argv[1] in ("--info", "--list"):
        return print_xufs_info(sys.argv[2])
    total_blocks = DEFAULT_TOTAL_BLOCKS
    argv = sys.argv[1:]
    if len(argv) >= 2 and argv[0] == "--size-mib":
        total_blocks = (int(argv[1]) * 1024 * 1024) // BLOCK_SIZE
        argv = argv[2:]
    if len(argv) < 2:
        print(
            f"usage: {sys.argv[0]} [--size-mib N] <disk.img> [<guest_path=host_file>|--xu-stdlib <src_dir>]... | --read <disk.img> <path> | --info <disk.img>",
            file=sys.stderr,
        )
        return 1
    disk_path = argv[0]
    specs: list[tuple[str, str]] = []
    i = 1
    while i < len(argv):
        arg = argv[i]
        if arg == "--xu-stdlib":
            if i + 1 >= len(argv):
                print("missing directory after --xu-stdlib", file=sys.stderr)
                return 1
            specs.extend(collect_xu_stdlib_specs(argv[i + 1]))
            i += 2
            continue
        if "=" in arg:
            gp, hp = arg.split("=", 1)
            specs.append((gp, hp))
        else:
            specs.append((f"/bin/{os.path.basename(arg)}", arg))
        i += 1
    build_disk(disk_path, specs, total_blocks=total_blocks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
