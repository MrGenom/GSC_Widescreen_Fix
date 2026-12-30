// Print the listing of the function that starts at (or contains) the given address.
const { lines, funcs } = require("./funcs.js");
const a = parseInt(process.argv[2], 16); const max = parseInt(process.argv[3] || "400", 10);
let best = null;
for (const f of funcs) { if (parseInt(f.start, 16) <= a) best = f; else break; }
console.log(lines.slice(best.from, Math.min(best.to + 1, best.from + max)).join("\n"));
