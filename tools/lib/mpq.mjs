import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

// Standard MoPaQ (MPQ) StormLib hash & decryption table
const cryptTable = new Uint32Array(0x500);
(function initCryptTable() {
  let seed = 0x00100001;
  for (let index1 = 0; index1 < 0x100; index1++) {
    for (let index2 = index1, i = 0; i < 5; i++, index2 += 0x100) {
      seed = (seed * 125 + 3) % 0x2AAAAB;
      const temp1 = (seed & 0xFFFF) << 0x10;
      seed = (seed * 125 + 3) % 0x2AAAAB;
      const temp2 = (seed & 0xFFFF);
      cryptTable[index2] = (temp1 | temp2) >>> 0;
    }
  }
})();

export function hashString(str, hashType) {
  let seed1 = 0x7FED7FED;
  let seed2 = 0xEEEEEEEE;
  for (let i = 0; i < str.length; i++) {
    let ch = str.charCodeAt(i);
    if (ch >= 97 && ch <= 122) ch -= 32; // toupper
    if (ch === 47) ch = 92; // '/' -> '\\'
    const val = cryptTable[(hashType << 8) + ch];
    seed1 = (val ^ ((seed1 + seed2) >>> 0)) >>> 0;
    seed2 = (ch + seed1 + seed2 + (seed2 << 5) + 3) >>> 0;
  }
  return seed1 >>> 0;
}

export function decryptBlock(buf, key) {
  let seed1 = key >>> 0;
  let seed2 = 0xEEEEEEEE;
  const count = buf.length >>> 2;
  const out = Buffer.allocUnsafe(buf.length);
  buf.copy(out);
  for (let i = 0; i < count; i++) {
    seed2 = (seed2 + cryptTable[0x400 + (seed1 & 0xFF)]) >>> 0;
    const ch = (out.readUInt32LE(i * 4) ^ ((seed1 + seed2) >>> 0)) >>> 0;
    seed1 = ((((~seed1) << 0x15) + 0x11111111) | (seed1 >>> 0x0B)) >>> 0;
    seed2 = (ch + seed2 + (seed2 << 5) + 3) >>> 0;
    out.writeUInt32LE(ch, i * 4);
  }
  return out;
}

const MPQ_HASH_TABLE_OFFSET = 0;
const MPQ_HASH_NAME_A = 1;
const MPQ_HASH_NAME_B = 2;
const MPQ_HASH_FILE_KEY = 3;

const MPQ_FILE_IMPLODE       = 0x00000100;
const MPQ_FILE_COMPRESS      = 0x00000200;
const MPQ_FILE_ENCRYPTED     = 0x00010000;
const MPQ_FILE_FIX_KEY       = 0x00020000;
const MPQ_FILE_SINGLE_UNIT   = 0x01000000;
const MPQ_FILE_SECTOR_CRC    = 0x04000000;
const MPQ_FILE_EXISTS        = 0x80000000;

export class MpqArchive {
  constructor(filePath) {
    this.filePath = filePath;
    this.fd = fs.openSync(filePath, 'r');
    const stat = fs.fstatSync(this.fd);
    this.fileSize = stat.size;
    this.headerOffset = this._findHeader();
    if (this.headerOffset < 0) throw new Error(`No MPQ header in ${filePath}`);

    const hdr = Buffer.alloc(44);
    fs.readSync(this.fd, hdr, 0, Math.min(44, this.fileSize - this.headerOffset), this.headerOffset);
    this.headerSize = hdr.readUInt32LE(4);
    this.archiveSize = hdr.readUInt32LE(8);
    this.formatVersion = hdr.readUInt16LE(12);
    this.sectorSizeShift = hdr.readUInt16LE(14);
    this.sectorSize = 512 << this.sectorSizeShift;

    let htPos = hdr.readUInt32LE(16);
    let btPos = hdr.readUInt32LE(20);
    this.hashTableEntries = hdr.readUInt32LE(24);
    this.blockTableEntries = hdr.readUInt32LE(28);

    let hiBtOff = 0n;
    if (this.formatVersion >= 1 && this.headerSize >= 44) {
      hiBtOff = hdr.readBigUInt64LE(32);
      const htPosHi = hdr.readUInt16LE(40);
      const btPosHi = hdr.readUInt16LE(42);
      htPos = Number((BigInt(htPosHi) << 32n) | BigInt(htPos));
      btPos = Number((BigInt(btPosHi) << 32n) | BigInt(btPos));
    }

    const rawHt = Buffer.alloc(this.hashTableEntries * 16);
    fs.readSync(this.fd, rawHt, 0, rawHt.length, this.headerOffset + htPos);
    this.hashTable = decryptBlock(rawHt, hashString('(hash table)', MPQ_HASH_FILE_KEY));

    const rawBt = Buffer.alloc(this.blockTableEntries * 16);
    fs.readSync(this.fd, rawBt, 0, rawBt.length, this.headerOffset + btPos);
    this.blockTable = decryptBlock(rawBt, hashString('(block table)', MPQ_HASH_FILE_KEY));

    this.hiBlockTable = null;
    if (hiBtOff > 0n) {
      this.hiBlockTable = Buffer.alloc(this.blockTableEntries * 2);
      fs.readSync(this.fd, this.hiBlockTable, 0, this.hiBlockTable.length, this.headerOffset + Number(hiBtOff));
    }
  }

  _findHeader() {
    const buf = Buffer.alloc(16);
    let offset = 0;
    while (offset + 32 <= this.fileSize && offset < 0x100000) {
      fs.readSync(this.fd, buf, 0, 16, offset);
      const sig = buf.readUInt32LE(0);
      if (sig === 0x1A51504D) { // 'MPQ\x1A'
        return offset;
      }
      if (sig === 0x1B51504D) { // 'MPQ\x1B' user data header
        const hdrOff = buf.readUInt32LE(8);
        return offset + hdrOff;
      }
      offset += 0x200;
    }
    return -1;
  }

  findBlockIndex(name) {
    const mask = this.hashTableEntries - 1;
    const start = hashString(name, MPQ_HASH_TABLE_OFFSET) & mask;
    const nameA = hashString(name, MPQ_HASH_NAME_A);
    const nameB = hashString(name, MPQ_HASH_NAME_B);
    let idx = start;
    for (let step = 0; step < this.hashTableEntries; step++) {
      const off = idx * 16;
      const blockIdx = this.hashTable.readUInt32LE(off + 12);
      if (blockIdx === 0xFFFFFFFF) return -1;
      if (blockIdx !== 0xFFFFFFFE) {
        const ha = this.hashTable.readUInt32LE(off);
        const hb = this.hashTable.readUInt32LE(off + 4);
        if (ha === nameA && hb === nameB && blockIdx < this.blockTableEntries) {
          const flags = this.blockTable.readUInt32LE(blockIdx * 16 + 12);
          if ((flags & MPQ_FILE_EXISTS) !== 0) return blockIdx;
        }
      }
      idx = (idx + 1) & mask;
    }
    return -1;
  }

  hasFile(name) {
    return this.findBlockIndex(name) >= 0;
  }

  readFile(name) {
    const blockIdx = this.findBlockIndex(name);
    if (blockIdx < 0) return null;
    const boff = blockIdx * 16;
    let filePos = BigInt(this.blockTable.readUInt32LE(boff));
    if (this.hiBlockTable) {
      const hi = BigInt(this.hiBlockTable.readUInt16LE(blockIdx * 2));
      filePos |= (hi << 32n);
    }
    const cmpSize = this.blockTable.readUInt32LE(boff + 4);
    const fSize = this.blockTable.readUInt32LE(boff + 8);
    const flags = this.blockTable.readUInt32LE(boff + 12) >>> 0;
    if (fSize === 0) return Buffer.alloc(0);

    const raw = Buffer.alloc(cmpSize);
    fs.readSync(this.fd, raw, 0, cmpSize, this.headerOffset + Number(filePos));

    let baseKey = 0;
    if (flags & MPQ_FILE_ENCRYPTED) {
      const baseName = name.replace(/^.*[\\/]/, '');
      baseKey = hashString(baseName, MPQ_HASH_FILE_KEY);
      if (flags & MPQ_FILE_FIX_KEY) {
        baseKey = ((baseKey + Number(filePos)) ^ fSize) >>> 0;
      }
    }

    if (flags & MPQ_FILE_SINGLE_UNIT) {
      let data = raw;
      if (flags & MPQ_FILE_ENCRYPTED) data = decryptBlock(data, baseKey);
      if ((flags & MPQ_FILE_COMPRESS) && cmpSize < fSize) {
        return this._decompressSector(data, fSize);
      }
      return data;
    }

    const numSectors = Math.ceil(fSize / this.sectorSize);
    const hasCrc = (flags & MPQ_FILE_SECTOR_CRC) !== 0;
    const tableEntries = numSectors + 1 + (hasCrc ? 1 : 0);

    if (!(flags & (MPQ_FILE_COMPRESS | MPQ_FILE_IMPLODE))) {
      let data = raw;
      if (flags & MPQ_FILE_ENCRYPTED) {
        const out = Buffer.alloc(fSize);
        for (let s = 0; s < numSectors; s++) {
          const sStart = s * this.sectorSize;
          const sLen = Math.min(this.sectorSize, fSize - sStart);
          const dec = decryptBlock(raw.subarray(sStart, sStart + sLen), (baseKey + s) >>> 0);
          dec.copy(out, sStart);
        }
        return out;
      }
      return data.subarray(0, fSize);
    }

    let sotBuf = raw.subarray(0, tableEntries * 4);
    if (flags & MPQ_FILE_ENCRYPTED) {
      sotBuf = decryptBlock(sotBuf, (baseKey - 1) >>> 0);
    }

    const out = Buffer.alloc(fSize);
    let outOff = 0;
    for (let s = 0; s < numSectors; s++) {
      const startOff = sotBuf.readUInt32LE(s * 4);
      const endOff = sotBuf.readUInt32LE((s + 1) * 4);
      const expectedLen = Math.min(this.sectorSize, fSize - outOff);
      let sector = raw.subarray(startOff, endOff);
      if (flags & MPQ_FILE_ENCRYPTED) {
        sector = decryptBlock(sector, (baseKey + s) >>> 0);
      }
      if (sector.length < expectedLen) {
        if (flags & MPQ_FILE_COMPRESS) {
          sector = this._decompressSector(sector, expectedLen);
        } else {
          throw new Error(`Unsupported PKWare implode on ${name}`);
        }
      }
      sector.copy(out, outOff, 0, expectedLen);
      outOff += expectedLen;
    }
    return out;
  }

  _decompressSector(buf, expectedLen) {
    const mask = buf[0];
    const payload = buf.subarray(1);
    if (mask === 0x02) {
      return zlib.inflateSync(payload);
    }
    throw new Error(`Unsupported MPQ compression mask 0x${mask.toString(16)} (expectedLen=${expectedLen})`);
  }

  close() {
    if (this.fd !== null) {
      fs.closeSync(this.fd);
      this.fd = null;
    }
  }
}

