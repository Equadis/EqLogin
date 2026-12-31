"""A small read-only MPQ (v1) reader: list files, look one up by name, read its bytes.

This is the first piece of the MpqAdapter described in reforged.py. It exists so EqUpdater can see *inside* a patch (what a
Reforged module replaces) without unpacking gigabytes. It never writes, never opens an archive for writing, and holds only the
hash and block tables (a few hundred KB) in memory.

Scope, on purpose
-----------------
* Format version 1 and 2 headers (WoW 1.12 and Project Reforged use version 1; version 2 only adds 64-bit positions): hash table, block table, sector-based files.
* A file's name is needed to find it, so enumeration relies on the archive's own ``(listfile)``. Files not named there are
  counted, not listed.
* Compression: zlib and bzip2, plus none. PKWARE implode, Huffman and ADPCM are recognised and raise MpqUnsupported with the
  name of the method; nothing is guessed.
* No encryption of file data beyond what Blizzard's tables need. An encrypted file raises MpqUnsupported.
"""

from __future__ import annotations

import bz2
import os
import struct
import zlib
from dataclasses import dataclass

MPQ_EXISTS = 0x80000000
MPQ_SINGLE_UNIT = 0x01000000
MPQ_COMPRESS = 0x00000200
MPQ_IMPLODE = 0x00000100
MPQ_ENCRYPTED = 0x00010000
MPQ_SECTOR_CRC = 0x04000000
MPQ_DELETE_MARKER = 0x02000000

_EMPTY, _DELETED = 0xFFFFFFFF, 0xFFFFFFFE
_MASK = 0xFFFFFFFF


class MpqError(ValueError):
    pass


class MpqUnsupported(MpqError):
    pass


def _crypt_table() -> list:
    table = [0] * 0x500
    seed = 0x00100001
    for i in range(256):
        idx = i
        for _ in range(5):
            seed = (seed * 125 + 3) % 0x2AAAAB
            t1 = (seed & 0xFFFF) << 16
            seed = (seed * 125 + 3) % 0x2AAAAB
            t2 = seed & 0xFFFF
            table[idx] = t1 | t2
            idx += 256
    return table


_T = _crypt_table()
HASH_OFFSET, HASH_A, HASH_B, HASH_KEY = 0, 1, 2, 3


def hash_string(name: str, kind: int) -> int:
    s1, s2 = 0x7FED7FED, 0xEEEEEEEE
    for ch in name.upper().replace("/", "\\"):
        c = ord(ch)
        s1 = _T[(kind << 8) + c] ^ ((s1 + s2) & _MASK)
        s2 = (c + s1 + s2 + (s2 << 5) + 3) & _MASK
    return s1


def decrypt(data: bytes, key: int) -> bytes:
    n = len(data) // 4
    words = struct.unpack("<%dI" % n, data[:n * 4])
    out = []
    s2 = 0xEEEEEEEE
    for w in words:
        s2 = (s2 + _T[0x400 + (key & 0xFF)]) & _MASK
        c = w ^ ((key + s2) & _MASK)
        key = ((((~key) & _MASK) << 0x15) + 0x11111111) & _MASK | (key >> 0x0B)
        s2 = (c + s2 + (s2 << 5) + 3) & _MASK
        out.append(c)
    return struct.pack("<%dI" % n, *out) + data[n * 4:]


@dataclass(frozen=True)
class Block:
    offset: int
    comp_size: int
    size: int
    flags: int

    @property
    def compressed(self) -> bool:
        return bool(self.flags & (MPQ_COMPRESS | MPQ_IMPLODE))


class Archive:
    """One MPQ file, opened for reading."""

    def __init__(self, path: str):
        self.path = path
        self._f = open(path, "rb")
        try:
            self._read_header()
            self._read_tables()
        except Exception:
            self._f.close()
            raise
        self._names: list | None = None

    def close(self):
        self._f.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    # ── tables ───────────────────────────────────────────────────────────────

    def _read_header(self):
        f = self._f
        head = f.read(4)
        self.base = 0
        if head == b"MPQ\x1b":                      # a user-data header in front of the real one
            f.seek(8)
            self.base = struct.unpack("<I", f.read(4))[0]
            f.seek(self.base)
            head = f.read(4)
        if head != b"MPQ\x1a":
            raise MpqError("%s is not an MPQ" % self.path)
        (self.header_size, self.archive_size, self.format, shift,
         self.hash_pos, self.block_pos, self.hash_count, self.block_count) = struct.unpack("<IIHHIIII", f.read(28))
        if self.format > 1:
            raise MpqUnsupported("MPQ format version %d (versions 1 and 2 are read)" % (self.format + 1))
        self.hi_block_pos = 0
        if self.format == 1:                          # version 2 adds 64-bit table positions (archives over 4 GB)
            self.hi_block_pos, hash_hi, block_hi = struct.unpack("<QHH", f.read(12))
            self.hash_pos |= hash_hi << 32
            self.block_pos |= block_hi << 32
        self.sector_size = 512 << shift

    def _table(self, pos: int, count: int, key_name: str) -> bytes:
        self._f.seek(self.base + pos)
        raw = self._f.read(count * 16)
        if len(raw) != count * 16:
            raise MpqError("%s: a table runs past the end of the file" % self.path)
        return decrypt(raw, hash_string(key_name, HASH_KEY))

    def _read_tables(self):
        h = self._table(self.hash_pos, self.hash_count, "(hash table)")
        self._hash = struct.unpack("<" + "IIHHI" * self.hash_count, h)
        b = self._table(self.block_pos, self.block_count, "(block table)")
        raw = struct.unpack("<" + "IIII" * self.block_count, b)
        self.blocks = [Block(*raw[i * 4:i * 4 + 4]) for i in range(self.block_count)]
        if self.hi_block_pos:                          # high 16 bits of each block's offset
            self._f.seek(self.base + self.hi_block_pos)
            hi = struct.unpack("<%dH" % self.block_count, self._f.read(self.block_count * 2))
            self.blocks = [Block(b.offset | (h << 32), b.comp_size, b.size, b.flags) for b, h in zip(self.blocks, hi)]
        if self.hash_count & (self.hash_count - 1):
            raise MpqError("%s: hash table size is not a power of two" % self.path)

    # ── lookup ───────────────────────────────────────────────────────────────

    def find(self, name: str) -> Block | None:
        mask = self.hash_count - 1
        a, b = hash_string(name, HASH_A), hash_string(name, HASH_B)
        i = hash_string(name, HASH_OFFSET) & mask
        for _ in range(self.hash_count):
            ha, hb, _loc, _plat, blk = self._hash[i * 5:i * 5 + 5]
            if blk == _EMPTY:
                return None
            if ha == a and hb == b and blk != _DELETED and blk < self.block_count:
                block = self.blocks[blk]
                return block if (block.flags & MPQ_EXISTS) and not (block.flags & MPQ_DELETE_MARKER) else None
            i = (i + 1) & mask
        return None

    def __contains__(self, name: str) -> bool:
        return self.find(name) is not None

    def read(self, name: str) -> bytes:
        block = self.find(name)
        if block is None:
            raise KeyError(name)
        return self._read_block(block, name)

    def _read_block(self, block: Block, name: str) -> bytes:
        if block.flags & MPQ_ENCRYPTED:
            raise MpqUnsupported("%s is encrypted" % name)
        f = self._f
        f.seek(self.base + block.offset)
        raw = f.read(block.comp_size)
        if not block.compressed:
            return raw[:block.size]
        if block.flags & MPQ_SINGLE_UNIT:
            return self._unpack(raw, block.size, name)
        n = (block.size + self.sector_size - 1) // self.sector_size
        offsets = struct.unpack("<%dI" % (n + 1), raw[:(n + 1) * 4])
        out = bytearray()
        for s in range(n):
            chunk = raw[offsets[s]:offsets[s + 1]]
            want = min(self.sector_size, block.size - s * self.sector_size)
            out += chunk if len(chunk) == want else self._unpack(chunk, want, name)
        return bytes(out)

    def read_head(self, name: str, n: int = 512) -> bytes:
        """The first ``n`` bytes of a file (at most one sector) without unpacking the rest: enough for a texture's header
        in a large archive. Single-unit files are read whole."""
        block = self.find(name)
        if block is None:
            raise KeyError(name)
        if block.flags & MPQ_ENCRYPTED:
            raise MpqUnsupported("%s is encrypted" % name)
        n = min(n, self.sector_size, block.size)
        f = self._f
        f.seek(self.base + block.offset)
        if not block.compressed:
            return f.read(n)
        if block.flags & MPQ_SINGLE_UNIT:
            return self._unpack(f.read(block.comp_size), block.size, name)[:n]
        sectors = (block.size + self.sector_size - 1) // self.sector_size
        offsets = struct.unpack("<2I", f.read(8))
        raw = f.read(offsets[1] - 8) if offsets[1] >= 8 else b""
        first = (struct.pack("<2I", *offsets) + raw)[offsets[0]:offsets[1]]
        want = min(self.sector_size, block.size)
        data = first if len(first) == want else self._unpack(first, want, name)
        return data[:n]

    def raw_block(self, block: Block) -> bytes:
        """The block's stored bytes exactly as they sit in the archive (still compressed), for copying into another."""
        self._f.seek(self.base + block.offset)
        return self._f.read(block.comp_size)

    @staticmethod
    def _unpack(chunk: bytes, size: int, name: str) -> bytes:
        if not chunk:
            return b""
        mask, body = chunk[0], chunk[1:]
        if mask & 0x01:
            raise MpqUnsupported("%s: Huffman compression" % name)
        if mask & 0x08:
            raise MpqUnsupported("%s: PKWARE implode compression" % name)
        if mask & 0xC0:
            raise MpqUnsupported("%s: ADPCM compression" % name)
        if mask & 0x20:
            raise MpqUnsupported("%s: sparse compression" % name)
        if mask & 0x10:
            body = bz2.decompress(body)
        if mask & 0x02:
            body = zlib.decompress(body)
        if len(body) != size:
            raise MpqError("%s: unpacked %d bytes, expected %d" % (name, len(body), size))
        return body

    # ── names ────────────────────────────────────────────────────────────────

    def names(self) -> list:
        """File names from the archive's own (listfile) that really resolve; [] if it has none."""
        if self._names is None:
            self._names = []
            if "(listfile)" in self:
                text = self.read("(listfile)").decode("latin-1")
                seen = set()
                for line in text.replace("\r", "\n").split("\n"):
                    line = line.strip().strip(";")
                    if line and line.lower() not in seen:
                        seen.add(line.lower())
                        if self.find(line) is not None:
                            self._names.append(line)
        return self._names

    def live_blocks(self) -> int:
        """How many files the tables say exist (named or not)."""
        return sum(1 for b in self.blocks if (b.flags & MPQ_EXISTS) and not (b.flags & MPQ_DELETE_MARKER))


class ArchiveSet:
    """Several archives in load order; a later one wins, as the client's patch chain does."""

    def __init__(self, paths):
        self.archives = [Archive(p) for p in paths]

    def close(self):
        for a in self.archives:
            a.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def locate(self, name: str):
        """(archive, block) of the winning copy of a name, or None."""
        for a in reversed(self.archives):
            b = a.find(name)
            if b is not None:
                return a, b
        return None

    def read(self, name: str) -> bytes:
        hit = self.locate(name)
        if hit is None:
            raise KeyError(name)
        return hit[0]._read_block(hit[1], name)


def client_load_order(data_dir: str, exclude=()) -> list:
    """The client's archives in the order the 1.12 client reads them: base archives, patch.MPQ, patch-2..9, then letters.
    ``exclude`` names (case-insensitive) are skipped. Whatever else sits in Data is left out: the order is only as
    verified as that rule is, which is not fully (see reforged.LOAD_ORDER_NOTE)."""
    skip = {e.lower() for e in exclude}
    names = {n.lower(): n for n in os.listdir(data_dir) if n.lower().endswith(".mpq")}
    order = []
    for base in ("base", "backup", "dbc", "fonts", "interface", "misc", "model", "sound", "speech", "terrain",
                 "texture", "wmo", "patch"):
        if base + ".mpq" in names:
            order.append(names[base + ".mpq"])
    numbered = sorted(n for n in names if n.startswith("patch-") and len(n) == len("patch-0.mpq") and n[6].isdigit())
    lettered = sorted(n for n in names if n.startswith("patch-") and len(n) == len("patch-a.mpq") and n[6].isalpha())
    order += [names[n] for n in numbered + lettered]
    return [os.path.join(data_dir, n) for n in order if n.lower() not in skip]
