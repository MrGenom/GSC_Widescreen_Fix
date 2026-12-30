// Dev helper: generates the paintings that surround the native-size menu.
//   node dev/genart.mjs [--game nw|bfe] [--only main_menu,options] [--force] [--via agy|api] [--list]
// --via agy (default): Antigravity CLI in print mode; its image-generator subagent runs on the user's Google
//                      subscription (16:9, about 1344x756; roughly 2-3 % of the weekly limit per picture).
// --via api:           the gemini-image skill (GEMINI_API_KEY, paid: about $0.11 per picture). True 4:1 panoramas,
//                      8192x2048 at "4K" - one seamless painting across three monitors.
// Results: dev/art-src/api/<name>.jpg (api) or cache/gen/out/<name>.jpg (agy). Look at each one, then run
// dev/composeart.ps1 to build art\<name>.jpg.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, copyFileSync, writeFileSync } from "node:fs";
import { dirname, join, extname } from "node:path";
import { fileURLToPath } from "node:url";
import { homedir } from "node:os";

const here = dirname(fileURLToPath(import.meta.url));
const pkg = join(here, "..");
const game = join(pkg, "..");                    // Napoleonic Wars; --game bfe uses the Battle for Europe folder next to it
const work = join(pkg, "cache", "gen");          // results are kept in dev/art-src afterwards
const skill = join(homedir(), ".claude", "skills", "gemini-image", "gemini_image.mjs");
const agy = join(process.env.LOCALAPPDATA || "", "agy", "bin", "agy.exe");

const RULES =
  "Do not include any game interface: no frames, borders, gold ornaments, panels, parchment boxes, portrait medallions, " +
  "title bars, buttons or text of any kind. No text, no watermark, no signature. One seamless painting, not a collage and " +
  "not several panels.";

const argv = process.argv.slice(2);
const opt = (k, d) => { const i = argv.indexOf(k); return i >= 0 && i + 1 < argv.length ? argv[i + 1] : d; };
const via = opt("--via", "agy");
// what to ask for: a 4:1 panorama through the API, a 16:9 picture through agy (its generator knows nothing wider)
const SHAPE = via === "api"
  ? { pic: "a new ultra-wide 4:1 panorama of the same scene", far: "far to the left and to the right",
      calm: "The middle fifth of the panorama will be hidden behind the menu", where: "in the left and right parts",
      common: "an ultra-wide 4:1 panorama", empty: "the middle third must be almost empty" }
  : { pic: "a new wide 16:9 version of the same scene at the highest available resolution", far: "to the left and to the right",
      calm: "The middle of the picture (about half of its width and two thirds of its height) will be hidden behind the menu",
      where: "in the left and right quarters", common: "a wide 16:9 picture, at the highest available resolution,",
      empty: "the middle must be almost empty, the details are at the left and right edges" };

const extend = (what) =>
  "The reference image is a 4:3 menu screen of a 2005 strategy game about the Napoleonic wars: a digital painting " +
  `(${what}) surrounded and partly covered by game interface elements. ` +
  `Paint ${SHAPE.pic}, as if the camera pulled back and the painting continued ${SHAPE.far}. ` +
  "Keep exactly the same painting style, brushwork, colour palette, lighting and weather, and the same armies and uniforms " +
  "of the Napoleonic era. " +
  `${SHAPE.calm}, so keep it calm - sky, smoke, haze, distant troops - and put the detailed foreground groups of soldiers, ` +
  `horses and cannons ${SHAPE.where}. ` + RULES;

// name = file of the game's Interf3\background the picture belongs to; "_common" serves every screen without its own
const ART_NW = [
  { name: "main_menu", ref: "main_menu.jpg", prompt: extend("French cuirassiers and grenadiers charging through gun smoke, Russian infantry with bayonets in the foreground") },
  { name: "single_menu", ref: "single_menu.jpg", prompt: extend("a general and his staff on horseback on a hill above a burning town with a stone bridge, columns of infantry below") },
  { name: "options", ref: "options.jpg", prompt: extend("Russian infantry in greatcoats holding a line in deep snow beside a broken cannon wheel, the winter of 1812") },
  { name: "profile", ref: "profile.jpg", prompt: extend("a lone hussar galloping across a dry autumn steppe under a pale cloudy sky") },
  { name: "profile_create", ref: "profile_create.jpg", prompt: extend("French infantry in white trousers resting by sandstone ruins and a fortress under a bright blue sky, the Egyptian campaign") },
  { name: "game_select", ref: "game_select.jpg", prompt: extend("French cavalry officers on horseback before a walled city with domes and towers at sunset") },
  { name: "loading_01c", ref: "loading_01c.jpg", prompt: extend("a furious cavalry charge under a French tricolour through thick white smoke") },
  { name: "loading_02c", ref: "loading_02c.jpg", prompt: extend("Russian infantry in green coats firing a volley beside an artillery piece in dense smoke") },
  { name: "_common", ref: "loading_02c.jpg", prompt:
      "The reference image shows the painting style of a 2005 strategy game about the Napoleonic wars. In exactly this style, " +
      `paint ${SHAPE.common} of a Napoleonic battlefield at dusk after the fighting: ` +
      "abandoned cannons, drifting smoke, distant camp fires, a few silhouettes of soldiers and horses on the horizon. Dark, calm, " +
      `low contrast and muted colours, because bright parchment tables will be shown in front of it; ${SHAPE.empty}. ` + RULES },
];

// Cossacks II: Battle for Europe (--game bfe): the screens whose painting differs from Napoleonic Wars
const ART_BFE = [
  { name: "main_menu", ref: "main_menu.jpg", prompt: extend("French cavalry officers on black horses charging with raised sabres, grenadiers firing muskets in the foreground, a stormy pink and grey sky") },
  { name: "single_menu", ref: "single_menu.jpg", prompt: extend("a cuirassier on a white horse firing a carbine, a field cannon in the foreground, infantry in shakos advancing through mist") },
  { name: "game_select", ref: "game_select.jpg", prompt: extend("a hussar officer on a grey horse riding down the stone steps of a sunlit southern town under a blue sky with white clouds") },
  { name: "profile", ref: "profile.jpg", prompt: extend("infantry storming an earthwork with wicker gabions under cannon fire, dry yellow grass and smoke") },
  { name: "profile_create", ref: "profile_create.jpg", prompt: extend("riders in green coats and bicorne hats crossing a snowy alpine pass below high snow-covered mountains") },
  { name: "loading_01c", ref: "loading_01c.jpg", prompt: extend("a cuirassier on a white horse firing a carbine beside a bronze field cannon, infantry advancing through mist on a grassy field") },
  { name: "loading_02c", ref: "loading_02c.jpg", prompt: extend("an infantryman with a bayonet behind barrels and a broken gun carriage, a wounded officer sitting by a wheel, flags in the smoke behind") },
  { name: "options", ref: "options.JPG", prompt: extend("a bugler in a red and white uniform sounding the charge in tall dry grass, cavalry and smoke behind him") },
  { name: "multi_back", ref: "multi_back.JPG", prompt: extend("a column of infantry in blue coats and black shakos marching with a tricolour flag under a dusky orange evening sky") },
];
const bfe = opt("--game", "nw").toLowerCase() === "bfe";
const ART = bfe ? ART_BFE : ART_NW;
const gameDir = bfe ? join(game, "..", "Cossacks II Battle for Europe") : game;

const only = opt("--only", "").split(",").filter(Boolean);
const force = argv.includes("--force");
if (argv.includes("--list")) { for (const a of ART) console.log(`${a.name}\n  ${a.prompt}\n`); process.exit(0); }

const outDir = via === "api" ? join(here, "art-src", bfe ? "api_bfe" : "api") : join(work, bfe ? "out_bfe" : "out");
mkdirSync(outDir, { recursive: true });
if (via !== "api") mkdirSync(join(work, "ref"), { recursive: true });
let made = 0;
for (const a of ART.filter((x) => !only.length || only.includes(x.name))) {
  const out = join(outDir, a.name + ".jpg");
  if (existsSync(out) && !force) { console.log(`${a.name}: exists, skipped (use --force to redo)`); continue; }
  const src = join(gameDir, "Interf3", "background", a.ref);
  console.log(`${a.name}: generating via ${via}...`);
  try {
    if (via === "api") {
      execFileSync(process.execPath, [skill, "--prompt", a.prompt, "--in", src, "--out", out, "--aspect", "4:1", "--size", "4K"], { stdio: "inherit" });
    } else {
      copyFileSync(src, join(work, "ref", a.ref));
      const task =
        "Task: produce one image. Do not run any terminal commands and do not create, copy, move or edit files yourself.\n\n" +
        `Use the image-generator subagent, giving it the reference image ./ref/${a.ref} and this brief:\n\n"${a.prompt}"\n\n` +
        "Generate exactly one image. Reply with the full path where the subagent saved it and one sentence on anything that went wrong.";
      writeFileSync(join(work, `prompt_${a.name}.txt`), task);
      const reply = execFileSync(agy, ["-p", task, "--print-timeout", "600s"], { cwd: work, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
      // the reply also links the reference picture; the result lives in the agent's own "brain" folder
      const paths = [...reply.matchAll(/[A-Za-z]:[\\/][^\s"'<>()\]]+?\.(?:jpe?g|png|webp)/gi)].map((x) => decodeURIComponent(x[0]).replace(/\//g, "\\"));
      const got = paths.filter((p) => /[\\]brain[\\]/i.test(p) && existsSync(p)).pop();
      if (!got) { console.log(`${a.name}: no image in the reply:\n${reply.slice(-600)}`); continue; }
      const dst = extname(got).toLowerCase() === ".jpg" || extname(got).toLowerCase() === ".jpeg" ? out : out.replace(/\.jpg$/, extname(got).toLowerCase());
      copyFileSync(got, dst);
      console.log(`${a.name}: saved ${dst}`);
    }
    made++;
  } catch (e) { console.log(`${a.name}: failed - ${String(e.message || e).slice(0, 300)}`); }
}
console.log(`done: ${made} generated`);
