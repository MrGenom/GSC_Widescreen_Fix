// Linear-sweep disassembly of a raw code blob into a text listing for grep.
// usage: node dis.js <file> <fileOffset> <size> <baseVA hex> <out>
const fs = require("fs");
const { Decoder, DecoderOptions, Formatter, FormatterSyntax } = require("iced-x86");
const [,, inFile, off, size, base, outFile] = process.argv;
const fd = fs.openSync(inFile, "r"); const buf = Buffer.alloc(parseInt(size)); fs.readSync(fd, buf, 0, buf.length, parseInt(off)); fs.closeSync(fd);
const dec = new Decoder(32, buf, DecoderOptions.None); dec.ip = BigInt("0x" + base);
const fmt = new Formatter(FormatterSyntax.Intel);
fmt.hexPrefix = "0x"; fmt.hexSuffix = ""; fmt.spaceAfterOperandSeparator = false;
const out = fs.openSync(outFile, "w");
let chunk = [], n = 0;
while (dec.canDecode) {
  const i = dec.decode();
  chunk.push(i.ip.toString(16) + " " + fmt.format(i));
  i.free();
  if (++n % 100000 === 0) { fs.writeSync(out, chunk.join("\n") + "\n"); chunk = []; }
}
fs.writeSync(out, chunk.join("\n") + "\n"); fs.closeSync(out);
console.log("instructions:", n);
