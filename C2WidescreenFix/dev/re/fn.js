// Print the function containing the given address (functions start at push ebp / mov ebp,esp).  node fn.js <addr hex> [maxLines]
const fs = require("fs"); const rl = require("readline");
const target = parseInt(process.argv[2], 16), max = parseInt(process.argv[3] || "600", 10);
let cur = [], curStart = 0, prev = null, found = null;
const r = rl.createInterface({ input: fs.createReadStream(__dirname + "/../../cache/dis.txt") });
r.on("line", l => {
  if (found) return;
  const sp = l.indexOf(" "); const a = parseInt(l.slice(0, sp), 16);
  if (prev !== null && prev.endsWith(" push ebp") && l.endsWith(" mov ebp,esp")) {
    const pa = parseInt(prev.slice(0, prev.indexOf(" ")), 16);
    if (curStart <= target && target < pa && cur.length) { cur.pop(); found = cur; r.close(); return; }
    cur = [prev]; curStart = pa;
  }
  cur.push(l); prev = l;
});
r.on("close", () => { const f = found || cur; console.log(f.filter(x => !x.endsWith(" int3")).slice(0, max).join("\n")); });
