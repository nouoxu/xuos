/* Freestanding Read-Only XuFS v5 (XUFS0050) + GPT XUOS_ROOT Reader.
 * Zero system headers, zero 64-bit div/mod, zero recursion (safe for 32-bit BIOS stage2).
 * Expects uint8_t, uint16_t, uint32_t, uint64_t to be defined by the includer.
 */
#ifndef XUOS_ARCH_COMMON_XUFS_RO_H
#define XUOS_ARCH_COMMON_XUFS_RO_H

#define XUFS_RO_MAGIC       0x3035303053465558ULL /* "XUFS0050" LE */
#define XUFS_RO_BTREE_MAGIC 0x4E544258U           /* "XBTN" LE */
#define XUFS_RO_VER         5U
#define XUFS_RO_BLK_BYTES   4096U
#define XUFS_RO_BLK_SECS    8U
#define XUFS_RO_SUPER_A     1U
#define XUFS_RO_SUPER_B     2U

#define XUFS_RO_ITEM_INODE  1ULL
#define XUFS_RO_ITEM_DIRENT 2ULL
#define XUFS_RO_ITEM_EXTENT 3ULL

#define XUFS_RO_FL_DIR      4U
#define XUFS_RO_FL_SYMLINK  128U
#define XUFS_RO_EXT_INLINE  1U
#define XUFS_RO_EXT_HOLE    2U

typedef int (*XuFsRoReadFn)(void *ctx, uint64_t abs_lba, uint32_t count, uint8_t *dst);

typedef struct {
    uint64_t oid;
    uint64_t kind;
    uint64_t off;
} XuFsRoKey;

typedef struct {
    XuFsRoReadFn read_fn;
    void *ctx;
    uint64_t part_lba;
    uint64_t total_blocks;
    uint64_t data_start_blk;
    uint64_t total_inodes;
    uint64_t fs_root_blk;
    uint32_t fs_root_crc;
    uint8_t fs_root_lvl;
    uint8_t pad[3];
    uint8_t node_buf[4096];
} XuFsRoVol;

static inline uint16_t xufs_ro_u16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static inline uint32_t xufs_ro_u32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline uint64_t xufs_ro_u64(const uint8_t *p) {
    return (uint64_t)xufs_ro_u32(p) | ((uint64_t)xufs_ro_u32(p + 4) << 32);
}

static inline void xufs_ro_copy(uint8_t *dst, const uint8_t *src, uint32_t n) {
    for (uint32_t i = 0; i < n; i++) dst[i] = src[i];
}

static inline void xufs_ro_zero(uint8_t *dst, uint32_t n) {
    for (uint32_t i = 0; i < n; i++) dst[i] = 0;
}

static inline uint32_t xufs_ro_crc32c_skip(const uint8_t *buf, uint32_t len, uint32_t skip_off, uint32_t skip_len) {
    static const uint32_t nib[16] = {
        0x00000000U, 0x105EC76FU, 0x20BD8EDEU, 0x30E349B1U,
        0x417B1DBCU, 0x5125DAD3U, 0x61C69362U, 0x7198540DU,
        0x82F63B78U, 0x92A8FC17U, 0xA24BB5A6U, 0xB21572C9U,
        0xC38D26C4U, 0xD3D3E1ABU, 0xE330A81AU, 0xF36E6F75U
    };
    if (len == 0U) return 0U;
    uint32_t crc = 0xFFFFFFFFU;
    for (uint32_t i = 0; i < len; i++) {
        uint8_t b = (skip_len > 0U && i >= skip_off && i < skip_off + skip_len) ? 0U : buf[i];
        crc = (crc >> 4) ^ nib[(crc ^ (b & 0x0FU)) & 0x0FU];
        crc = (crc >> 4) ^ nib[(crc ^ ((b >> 4) & 0x0FU)) & 0x0FU];
    }
    return crc ^ 0xFFFFFFFFU;
}

static inline uint32_t xufs_ro_crc32c(const uint8_t *buf, uint32_t len) {
    return xufs_ro_crc32c_skip(buf, len, 0U, 0U);
}

static inline uint64_t xufs_ro_fnv1a48(const uint8_t *buf, uint32_t len) {
    uint64_t h = 0xCBF29CE484222325ULL;
    for (uint32_t i = 0; i < len; i++) {
        h = (h ^ (uint64_t)buf[i]) * 0x100000001B3ULL;
    }
    return h & 0x0000FFFFFFFFFFFFULL;
}

static inline int xufs_ro_key_cmp(const XuFsRoKey *a, const XuFsRoKey *b) {
    if (a->oid < b->oid) return -1;
    if (a->oid > b->oid) return 1;
    if (a->kind < b->kind) return -1;
    if (a->kind > b->kind) return 1;
    if (a->off < b->off) return -1;
    if (a->off > b->off) return 1;
    return 0;
}

static inline void xufs_ro_read_key(const uint8_t *p, XuFsRoKey *out) {
    out->oid = xufs_ro_u64(p);
    out->kind = xufs_ro_u64(p + 8);
    out->off = xufs_ro_u64(p + 16);
}

static inline int xufs_ro_read_blk(XuFsRoVol *v, uint64_t blk, uint8_t *dst) {
    if (blk >= v->total_blocks) return -1;
    return v->read_fn(v->ctx, v->part_lba + (blk << 3), XUFS_RO_BLK_SECS, dst);
}

/* XUOS_ROOT_GUID: 58554F53-524F-4F54-5041-525458554653 */
static inline int xufs_ro_is_root_guid(const uint8_t g[16]) {
    return xufs_ro_u32(g) == 0x58554F53U &&
           xufs_ro_u16(g + 4) == 0x524FU &&
           xufs_ro_u16(g + 6) == 0x4F54U &&
           g[8] == 0x50U && g[9] == 0x41U && g[10] == 0x52U && g[11] == 0x54U &&
           g[12] == 0x58U && g[13] == 0x55U && g[14] == 0x46U && g[15] == 0x53U;
}

static inline int xufs_ro_gpt_find_root(XuFsRoReadFn rd, void *ctx, uint64_t *out_first_lba, uint64_t *out_last_lba) {
    uint8_t hdr[512];
    if (!rd || rd(ctx, 1ULL, 1U, hdr) != 0) return -1;
    if (hdr[0] != 'E' || hdr[1] != 'F' || hdr[2] != 'I' || hdr[3] != ' ' ||
        hdr[4] != 'P' || hdr[5] != 'A' || hdr[6] != 'R' || hdr[7] != 'T') {
        return -1;
    }
    uint64_t part_lba = xufs_ro_u64(hdr + 72);
    uint32_t num_entries = xufs_ro_u32(hdr + 80);
    uint32_t ent_sz = xufs_ro_u32(hdr + 84);
    if (ent_sz != 128U || num_entries == 0U) return -1;
    if (num_entries > 128U) num_entries = 128U;
    uint32_t psecs = (num_entries + 3U) >> 2;
    for (uint32_t s = 0; s < psecs; s++) {
        uint8_t psec[512];
        if (rd(ctx, part_lba + (uint64_t)s, 1U, psec) != 0) return -1;
        for (uint32_t e = 0; e < 4U && (s * 4U + e) < num_entries; e++) {
            const uint8_t *pe = psec + e * 128U;
            if (xufs_ro_is_root_guid(pe)) {
                uint64_t fl = xufs_ro_u64(pe + 32);
                uint64_t ll = xufs_ro_u64(pe + 40);
                if (fl >= 34ULL && ll >= fl) {
                    if (out_first_lba) *out_first_lba = fl;
                    if (out_last_lba) *out_last_lba = ll;
                    return 0;
                }
            }
        }
    }
    return -1;
}

static inline int xufs_ro_load_node(XuFsRoVol *v, uint64_t blk, uint32_t expect_crc, uint8_t *out_lvl, uint16_t *out_n) {
    if (xufs_ro_read_blk(v, blk, v->node_buf) != 0) return -1;
    const uint8_t *nb = v->node_buf;
    if (xufs_ro_u32(nb) != XUFS_RO_BTREE_MAGIC || xufs_ro_u16(nb + 4) != XUFS_RO_VER) return -1;
    if (xufs_ro_u64(nb + 24) != blk) return -1;
    uint32_t stored = xufs_ro_u32(nb + 12);
    if (expect_crc != 0U && stored != expect_crc) return -1;
    if (xufs_ro_crc32c_skip(nb, XUFS_RO_BLK_BYTES, 12U, 4U) != stored) return -1;
    *out_lvl = nb[6];
    *out_n = xufs_ro_u16(nb + 8);
    return 0;
}

/* Search B+Tree for first item >= seek_key. If found, fills found_key, data_off, data_len in v->node_buf. */
static inline int xufs_ro_btree_ge(XuFsRoVol *v, uint64_t root_blk, uint32_t root_crc,
                                   const XuFsRoKey *seek, XuFsRoKey *found_key,
                                   uint16_t *out_off, uint16_t *out_len) {
    uint64_t cur_blk = root_blk;
    uint32_t cur_crc = root_crc;
    for (int depth = 0; depth < 8; depth++) {
        uint8_t lvl = 0U;
        uint16_t n = 0U;
        if (xufs_ro_load_node(v, cur_blk, cur_crc, &lvl, &n) != 0) return -1;
        if (n == 0U) return -1;
        const uint8_t *nb = v->node_buf;
        if (lvl == 0U) {
            uint32_t lo = 0U, hi = (uint32_t)n;
            while (lo < hi) {
                uint32_t mid = (lo + hi) >> 1;
                XuFsRoKey mk;
                xufs_ro_read_key(nb + 64U + mid * 32U, &mk);
                if (xufs_ro_key_cmp(&mk, seek) < 0) lo = mid + 1U;
                else hi = mid;
            }
            if (lo >= (uint32_t)n) return -1;
            const uint8_t *sl = nb + 64U + lo * 32U;
            if (found_key) xufs_ro_read_key(sl, found_key);
            uint16_t doff = xufs_ro_u16(sl + 24);
            uint16_t dlen = xufs_ro_u16(sl + 26);
            if ((uint32_t)doff + (uint32_t)dlen > XUFS_RO_BLK_BYTES) return -1;
            if (out_off) *out_off = doff;
            if (out_len) *out_len = dlen;
            return 0;
        }
        /* Internal node: pick last child whose first_key <= seek (else 0). */
        uint32_t chosen = 0U;
        uint32_t lo = 0U, hi = (uint32_t)n;
        while (lo < hi) {
            uint32_t mid = (lo + hi) >> 1;
            XuFsRoKey mk;
            xufs_ro_read_key(nb + 64U + mid * 48U, &mk);
            if (xufs_ro_key_cmp(&mk, seek) <= 0) {
                chosen = mid;
                lo = mid + 1U;
            } else {
                hi = mid;
            }
        }
        /* If seek is strictly greater than max key in subtree? Still descend chosen; if miss in child, return -1. */
        const uint8_t *pe = nb + 64U + chosen * 48U;
        cur_blk = xufs_ro_u64(pe + 24);
        cur_crc = xufs_ro_u32(pe + 40);
    }
    return -1;
}

static inline int xufs_ro_mount(XuFsRoVol *v, XuFsRoReadFn rd, void *ctx, uint64_t part_lba) {
    if (!v || !rd) return -1;
    xufs_ro_zero((uint8_t *)v, (uint32_t)sizeof(*v));
    uint64_t best_txg = 0ULL;
    int found = 0;
    uint64_t tot_blks = 0ULL, dstart = 0ULL, tot_ino = 0ULL, def_sv = 1ULL;
    uint64_t rt_blk = 0ULL;
    uint32_t rt_crc = 0U;

    for (uint32_t idx = 0; idx < 2U; idx++) {
        uint64_t slot = (idx == 0U) ? XUFS_RO_SUPER_A : XUFS_RO_SUPER_B;
        if (rd(ctx, part_lba + (slot << 3), XUFS_RO_BLK_SECS, v->node_buf) != 0) continue;
        const uint8_t *sb = v->node_buf;
        if (xufs_ro_u64(sb) != XUFS_RO_MAGIC) continue;
        if (xufs_ro_u32(sb + 8) != XUFS_RO_VER) continue;
        if (xufs_ro_u32(sb + 12) != XUFS_RO_BLK_BYTES) continue;
        if (xufs_ro_crc32c(sb, 4092U) != xufs_ro_u32(sb + 4092)) continue;
        uint64_t txg = xufs_ro_u64(sb + 16);
        if (!found || txg >= best_txg) {
            found = 1;
            best_txg = txg;
            tot_blks = xufs_ro_u64(sb + 24);
            dstart = xufs_ro_u64(sb + 40);
            tot_ino = xufs_ro_u64(sb + 56);
            def_sv = xufs_ro_u64(sb + 88);
            rt_blk = xufs_ro_u64(sb + 200);
            rt_crc = xufs_ro_u32(sb + 216);
        }
    }
    if (!found || tot_blks < 16ULL || rt_blk == 0ULL || rt_blk >= tot_blks) return -1;

    v->read_fn = rd;
    v->ctx = ctx;
    v->part_lba = part_lba;
    v->total_blocks = tot_blks;
    v->data_start_blk = dstart;
    v->total_inodes = tot_ino;

    XuFsRoKey seek = { def_sv, 1ULL, 0ULL };
    XuFsRoKey fk;
    uint16_t doff = 0U, dlen = 0U;
    if (xufs_ro_btree_ge(v, rt_blk, rt_crc, &seek, &fk, &doff, &dlen) != 0) return -1;
    if (fk.oid != def_sv || fk.kind != 1ULL || dlen < 64U) return -1;
    const uint8_t *sv = v->node_buf + doff;
    v->fs_root_blk = xufs_ro_u64(sv + 32);
    v->fs_root_crc = xufs_ro_u32(sv + 48);
    v->fs_root_lvl = sv[52];
    if (v->fs_root_blk == 0ULL || v->fs_root_blk >= tot_blks) return -1;
    return 0;
}

static inline char xufs_ro_low_ch(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c;
}

static inline int xufs_ro_comp_match(const uint8_t *iname, uint32_t ilen,
                                     const char *comp, uint32_t clen, int ci) {
    if (ilen != clen || ilen == 0U || ilen > 255U) return 0;
    for (uint32_t i = 0; i < clen; i++) {
        char a = (char)iname[i];
        char b = comp[i];
        if (ci) {
            a = xufs_ro_low_ch(a);
            b = xufs_ro_low_ch(b);
        }
        if (a != b) return 0;
    }
    return 1;
}

static inline int xufs_ro_find_child(XuFsRoVol *v, uint64_t parent_ino,
                                     const char *comp, uint32_t clen, uint64_t *out_ino) {
    uint64_t h48 = xufs_ro_fnv1a48((const uint8_t *)comp, clen);
    /* Fast path: exact hash lookup */
    for (uint64_t seq = 0ULL; seq < 16ULL; seq++) {
        XuFsRoKey seek = { parent_ino, XUFS_RO_ITEM_DIRENT, (h48 << 16) | seq };
        XuFsRoKey fk;
        uint16_t doff = 0U, dlen = 0U;
        if (xufs_ro_btree_ge(v, v->fs_root_blk, v->fs_root_crc, &seek, &fk, &doff, &dlen) != 0) break;
        if (fk.oid != parent_ino || fk.kind != XUFS_RO_ITEM_DIRENT || (fk.off >> 16) != h48) break;
        const uint8_t *de = v->node_buf + doff;
        uint16_t nlen = xufs_ro_u16(de + 10);
        if (dlen >= 16U + nlen && xufs_ro_comp_match(de + 16U, nlen, comp, clen, 0)) {
            *out_ino = xufs_ro_u64(de);
            return 0;
        }
        if (fk.off == ((h48 << 16) | 0xFFFFULL)) break;
    }
    /* Case-insensitive fallback scan over directory entries (UEFI uppercase paths) */
    XuFsRoKey cursor = { parent_ino, XUFS_RO_ITEM_DIRENT, 0ULL };
    for (uint32_t guard = 0U; guard < 1024U; guard++) {
        XuFsRoKey fk;
        uint16_t doff = 0U, dlen = 0U;
        if (xufs_ro_btree_ge(v, v->fs_root_blk, v->fs_root_crc, &cursor, &fk, &doff, &dlen) != 0) break;
        if (fk.oid != parent_ino || fk.kind != XUFS_RO_ITEM_DIRENT) break;
        const uint8_t *de = v->node_buf + doff;
        uint16_t nlen = xufs_ro_u16(de + 10);
        if (dlen >= 16U + nlen && xufs_ro_comp_match(de + 16U, nlen, comp, clen, 1)) {
            *out_ino = xufs_ro_u64(de);
            return 0;
        }
        if (fk.off == ~0ULL) break;
        cursor.off = fk.off + 1ULL;
    }
    return -1;
}

static inline int xufs_ro_load_inode(XuFsRoVol *v, uint64_t ino, uint8_t out_ino[128]) {
    XuFsRoKey seek = { ino, XUFS_RO_ITEM_INODE, 0ULL };
    XuFsRoKey fk;
    uint16_t doff = 0U, dlen = 0U;
    if (xufs_ro_btree_ge(v, v->fs_root_blk, v->fs_root_crc, &seek, &fk, &doff, &dlen) != 0) return -1;
    if (fk.oid != ino || fk.kind != XUFS_RO_ITEM_INODE || dlen < 128U) return -1;
    xufs_ro_copy(out_ino, v->node_buf + doff, 128U);
    return 0;
}

static inline int xufs_ro_find_inode(XuFsRoVol *v, const char *path, uint64_t *out_ino, uint8_t out_inode[128]) {
    if (!v || !v->read_fn || !path) return -1;
    uint64_t cur = 1ULL; /* XUFS_ROOT_INO */
    uint32_t pos = 0U;
    while (path[pos] == '/' || path[pos] == '\\') pos++;
    if (path[pos] == 0) return -1;

    while (path[pos] != 0) {
        char comp[256];
        uint32_t clen = 0U;
        while (path[pos] != 0 && path[pos] != '/' && path[pos] != '\\') {
            if (clen >= 255U) return -1;
            comp[clen++] = path[pos++];
        }
        comp[clen] = 0;
        while (path[pos] == '/' || path[pos] == '\\') pos++;
        if (clen == 1U && comp[0] == '.') continue;
        uint64_t child = 0ULL;
        if (xufs_ro_find_child(v, cur, comp, clen, &child) != 0) return -1;
        uint8_t ino_buf[128];
        if (xufs_ro_load_inode(v, child, ino_buf) != 0) return -1;
        uint32_t flags = xufs_ro_u32(ino_buf + 32);
        if (path[pos] != 0) {
            if ((flags & XUFS_RO_FL_DIR) == 0U) return -1;
            cur = child;
        } else {
            if ((flags & XUFS_RO_FL_DIR) != 0U) return -1;
            if (out_ino) *out_ino = child;
            if (out_inode) xufs_ro_copy(out_inode, ino_buf, 128U);
            return 0;
        }
    }
    return -1;
}

static inline int xufs_ro_stat(XuFsRoVol *v, const char *path, uint32_t *out_size) {
    uint8_t ino[128];
    if (xufs_ro_find_inode(v, path, (uint64_t *)0, ino) != 0) return -1;
    uint64_t sz = xufs_ro_u64(ino + 16);
    if (sz > 0xFFFFFFFFULL) return -1;
    if (out_size) *out_size = (uint32_t)sz;
    return 0;
}

static inline int xufs_ro_read_file(XuFsRoVol *v, const char *path, uint8_t *dst, uint32_t max_bytes, uint32_t *out_size) {
    uint64_t ino_num = 0ULL;
    uint8_t ino[128];
    if (xufs_ro_find_inode(v, path, &ino_num, ino) != 0) return -1;

    uint64_t fsize64 = xufs_ro_u64(ino + 16);
    if (fsize64 > (uint64_t)max_bytes) return -1;
    uint32_t fsize = (uint32_t)fsize64;
    if (out_size) *out_size = fsize;
    if (fsize == 0U) return 0;

    uint32_t need_blks = (fsize + XUFS_RO_BLK_BYTES - 1U) >> 12;
    xufs_ro_zero(dst, fsize);

    uint64_t cur_lblk = 0ULL;
    while (cur_lblk < (uint64_t)need_blks) {
        XuFsRoKey seek = { ino_num, XUFS_RO_ITEM_EXTENT, cur_lblk };
        XuFsRoKey fk;
        uint16_t doff = 0U, dlen = 0U;
        if (xufs_ro_btree_ge(v, v->fs_root_blk, v->fs_root_crc, &seek, &fk, &doff, &dlen) != 0) break;
        if (fk.oid != ino_num || fk.kind != XUFS_RO_ITEM_EXTENT) break;
        const uint8_t *ex = v->node_buf + doff;
        if (dlen < 16U) return -1;
        uint32_t eflags = xufs_ro_u32(ex);
        if ((eflags & XUFS_RO_EXT_INLINE) != 0U) {
            uint32_t ilen = xufs_ro_u32(ex + 4);
            if (ilen > fsize) ilen = fsize;
            if (dlen < 16U + ilen) return -1;
            xufs_ro_copy(dst, ex + 16U, ilen);
            return 0;
        }
        if (dlen < 32U) return -1;
        uint32_t bcnt = xufs_ro_u32(ex + 4);
        uint64_t pblk = xufs_ro_u64(ex + 8);
        uint64_t lstart = fk.off;
        if ((eflags & XUFS_RO_EXT_HOLE) == 0U && pblk != 0ULL && pblk < v->total_blocks) {
            for (uint32_t bi = 0U; bi < bcnt && (lstart + (uint64_t)bi) < (uint64_t)need_blks; bi++) {
                uint64_t lblk = lstart + (uint64_t)bi;
                uint32_t dst_off = (uint32_t)(lblk << 12);
                uint32_t take = fsize - dst_off;
                if (take >= XUFS_RO_BLK_BYTES) {
                    if (xufs_ro_read_blk(v, pblk + (uint64_t)bi, dst + dst_off) != 0) return -1;
                } else {
                    if (xufs_ro_read_blk(v, pblk + (uint64_t)bi, v->node_buf) != 0) return -1;
                    xufs_ro_copy(dst + dst_off, v->node_buf, take);
                }
            }
        }
        cur_lblk = lstart + (uint64_t)bcnt;
        if (bcnt == 0U) break;
    }
    return 0;
}

#endif
