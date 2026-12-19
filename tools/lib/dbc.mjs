// Minimal WDBC table reader. Field indices are zero-based 4-byte columns.
export class Dbc {
  constructor(buf) {
    if (buf.toString('latin1', 0, 4) !== 'WDBC') throw new Error('Not a WDBC file');
    this.buf = buf;
    this.rows = buf.readUInt32LE(4);
    this.fields = buf.readUInt32LE(8);
    this.rowSize = buf.readUInt32LE(12);
    this.strings = 20 + this.rows * this.rowSize;
  }
  uint(row, field) { return this.buf.readUInt32LE(20 + row * this.rowSize + field * 4); }
  int(row, field) { return this.buf.readInt32LE(20 + row * this.rowSize + field * 4); }
  string(row, field) {
    const start = this.strings + this.uint(row, field);
    let end = start;
    while (this.buf[end]) end++;
    return this.buf.toString('utf8', start, end);
  }
  index(field = 0) {
    const map = new Map();
    for (let i = 0; i < this.rows; i++) map.set(this.uint(i, field), i);
    return map;
  }
}
