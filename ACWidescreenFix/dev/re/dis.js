// Linear-sweep disassembly of the dumped .text (base 0x401000) into a text listing for grep.
const fs = require("fs");
const { Decoder, DecoderOptions, Formatter, FormatterSyntax } = require("iced-x86");
const [,, inFile, outFile] = process.argv;
const buf = fs.readFileSync(inFile);
const BASE = 0x401000n;
const dec = new Decoder(32, buf, DecoderOptions.None); dec.ip = BASE;
const fmt = new Formatter(FormatterSyntax.Intel);
fmt.hexPrefix = "0x"; fmt.hexSuffix = ""; fmt.spaceAfterOperandSeparator = false;
const out = fs.createWriteStream(outFile);
let chunk = [], n = 0;
while (dec.canDecode) {
  const i = dec.decode();
  chunk.push(i.ip.toString(16) + " " + fmt.format(i));
  i.free();
  if (++n % 50000 === 0) { out.write(chunk.join("\n") + "\n"); chunk = []; }
}
out.write(chunk.join("\n") + "\n"); out.end();
console.log("instructions:", n);
