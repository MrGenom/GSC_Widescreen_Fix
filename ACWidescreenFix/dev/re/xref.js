// Group references to an absolute address by containing function.  usage: node xref.js 0x735008
const { lines, funcs } = require("./funcs.js");
const needle = "0x" + parseInt(process.argv[2], 16).toString(16).toUpperCase();
const re = new RegExp(needle.replace("0x", "0x") + "(\\]|$|,)");
const out = [];
for (const f of funcs) {
  const hits = [];
  for (let i = f.from; i <= f.to; i++) if (lines[i].includes(needle) && re.test(lines[i])) hits.push(lines[i].split(" ")[0]);
  if (hits.length) out.push(f.start + " (" + (f.to - f.from + 1) + " lines): " + hits.join(" "));
}
console.log(out.join("\n")); console.log("functions:", out.length);
