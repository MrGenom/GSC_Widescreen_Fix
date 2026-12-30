// Split the listing into functions (push ebp / mov ebp,esp) and report those matching all given regexes.
const fs = require("fs");
const lines = fs.readFileSync("../../cache/dis.txt", "utf8").split("\n");
const funcs = []; let cur = null;
for (let i = 0; i < lines.length; i++) {
  const l = lines[i];
  if (l.endsWith(" push ebp") && lines[i + 1] && lines[i + 1].endsWith(" mov ebp,esp")) { cur = { start: l.split(" ")[0], from: i, to: i }; funcs.push(cur); }
  if (cur) cur.to = i;
}
module.exports = { lines, funcs };
if (require.main === module) {
  const pats = process.argv.slice(2).map(p => new RegExp(p));
  let n = 0;
  for (const f of funcs) {
    const body = lines.slice(f.from, f.to + 1);
    const counts = pats.map(p => body.filter(l => p.test(l)).length);
    if (counts.every(c => c > 0)) { console.log(f.start, "len", body.length, "hits", counts.join("/")); n++; }
  }
  console.log("functions:", funcs.length, "matched:", n);
}
