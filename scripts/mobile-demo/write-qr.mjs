// This command only renders verified launcher-supplied public HTTPS URLs, offline.
import QRCode from './vendor/QRCode/index.js';
import levels from './vendor/QRCode/QRErrorCorrectLevel.js';
import { deflateSync } from 'node:zlib';
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [url, directory] = process.argv.slice(2);
if (process.argv.length !== 4 || !/^https:\/\/[a-z0-9](?:[a-z0-9-]{1,61}[a-z0-9])?\.trycloudflare\.com\/$/.test(url)) {
  throw new Error('Expected a verified Quick Tunnel HTTPS origin with no query, fragment or PIN');
}
const qr = new QRCode(-1, levels.M);
qr.addData(url);
qr.make();
const qrSize = qr.getModuleCount();
const padding = 4;
const dimension = qrSize + padding * 2;
const tiles = [];
for (let row = 0; row < qrSize; row++) {
  for (let column = 0; column < qrSize; column++) {
    if (qr.isDark(row, column)) tiles.push(`M${column + padding} ${row + padding}h1v1h-1z`);
  }
}
const scale = 10;
const size = dimension * scale;
const rows = Buffer.alloc(size * (size + 1), 255);
for (let y = 0; y < size; y++) {
  const row = Math.floor(y / scale) - padding;
  const offset = y * (size + 1);
  rows[offset] = 0;
  if (row < 0 || row >= qrSize) continue;
  for (let x = 0; x < size; x++) {
    const column = Math.floor(x / scale) - padding;
    if (column >= 0 && column < qrSize && qr.isDark(row, column)) rows[offset + 1 + x] = 0;
  }
}
function chunk(name, data = Buffer.alloc(0)) {
  const typeData = Buffer.concat([Buffer.from(name, 'ascii'), data]);
  let crc = 0xffffffff;
  for (const byte of typeData) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const trailer = Buffer.alloc(4);
  trailer.writeUInt32BE((crc ^ 0xffffffff) >>> 0);
  return Buffer.concat([len, typeData, trailer]);
}
const header = Buffer.alloc(13);
header.writeUInt32BE(size, 0);
header.writeUInt32BE(size, 4);
header[8] = 8; // 8-bit grayscale, filter zero, no interlace.
const png = Buffer.concat([
  Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
  chunk('IHDR', header), chunk('IDAT', deflateSync(rows)), chunk('IEND'),
]);
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${dimension} ${dimension}" shape-rendering="crispEdges"><path fill="#fff" d="M0 0h${dimension}v${dimension}H0z"/><path fill="#000" d="${tiles.join('')}"/></svg>\n`;
writeFileSync(join(directory, 'SuvdDent_Mobile_TEMPORARY_QR.png'), png, { flag: 'wx' });
writeFileSync(join(directory, 'SuvdDent_Mobile_TEMPORARY_QR.svg'), svg, { flag: 'wx' });
