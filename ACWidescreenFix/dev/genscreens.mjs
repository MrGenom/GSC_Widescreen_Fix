// Dev helper: per-screen menu pictures for American Conquest / Fight Back.
//   node dev/genscreens.mjs [--only ID,ID] [--force] [--step restore|edit|wide|compose]
// For every dumped menu background (dev/art-src/screens/<set>/<ID>.bmp, made by the game with DumpScreens=1):
//   1. <ID>_src.png   the dump with run-time areas (map previews) painted flat
//   2. <ID>_r.png     faithful high-resolution restoration by the image model (4:3, 2K)
//   3. <ID>_w.jpg     8:1 panorama: the restored screen in the middle sixth, the scene continued to both sides
//   4. art/<set>/<ID>_center.jpg, _left.jpg, _right.jpg and, where needed, _rects.txt ("x,y,w,h" per line: areas
//      that always show the game's own frame). Dumps and everything in art-src stay local - they are game pictures.
// Sets: ac = American Conquest only, fb = Fight Back only, common = screens both games share.
// Two paid Gemini API images per screen (about $0.17 together); needs the gemini-image skill and GEMINI_API_KEY.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { homedir } from "node:os";

const here = dirname(fileURLToPath(import.meta.url)), pkg = join(here, "..");
const skill = join(homedir(), ".claude", "skills", "gemini-image", "gemini_image.mjs");
const work = join(here, "art-src", "screens", "work");
const ps = (script, ...a) => execFileSync("powershell", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", join(here, script), ...a], { stdio: "inherit" });

const PLATE = 'the small plate under the panel with the Latin inscription in italic script "Non progredi est regredi." and below it the year "1632" between flourishes - reproduce this text exactly and legibly';
const RESTORE_HEAD =
  "The attached image is a menu screen of a 2002 strategy game, stored at low resolution in only 256 colours, so it is coarse and dithered.\n\n" +
  "Produce a faithful high-resolution restoration of exactly this picture: the same framing and aspect ratio, every element at exactly the same position, " +
  "size and shape, the same colours. Only remove the dithering and the pixelation and render every detail cleanly, as the original painting would look at high resolution. " +
  "Do not redesign, move, mirror, rotate, add or remove anything.\n\n";
const restoreMain = (logo, parchment) => RESTORE_HEAD +
  `Keep unchanged in particular: the logo lettering "${logo}"; the parchment panel, which is empty except for its faint antique map drawings (${parchment}) - keep each drawing exactly where it is; ${PLATE}.\n\n` +
  "No new text, no watermark, no signature.";
const restorePanel = RESTORE_HEAD +
  "The screen consists of a painted scene and interface elements drawn over it: a title plate at the top, wooden-framed brown panels with rows, fields and button plates, " +
  "frame bars and corner ornaments. All plates, panels, rows, fields and buttons are EMPTY in the source and must stay empty and flat: do not write any text and do not draw any " +
  "symbols, icons or pictures in them.\n\nNo text anywhere, no watermark, no signature.";
const wide = (left, right) =>
  "The attached image is a very wide 8:1 canvas. Only its central sixth is filled: it is a menu screen of a 2002 strategy game about the conquest of America - a painted scene " +
  "with interface elements on top. Everything else on the canvas is a flat magenta placeholder.\n\n" +
  "Paint the whole canvas as ONE seamless panoramic painting in the same classic hand-painted style as the scene of the central picture.\n\n" +
  "- Do not change the central sixth in any way: same content, same positions, same size.\n" +
  "- The painted scene of the central picture is the middle of the panorama: continue it seamlessly beyond its left and right edges. Figures, animals and objects that those " +
  "edges cut off are completed outside them; ground, sky and horizon run on without a break. There must be NO vertical frame, pillar, column, border or seam between the " +
  "central picture and the rest.\n" +
  `- Further out, to the left: ${left}. To the right: ${right}. Same lighting and colour palette, calmer towards the outer edges, no trace of the magenta.\n` +
  "- The panels, plates and buttons belong to the central picture only: do not repeat or add any panels, plates, buttons or logos outside it. Only where the central picture has a " +
  "horizontal frame bar along its top edge or its bottom edge, continue that bar in the same style across the whole width of the canvas. Small ornaments in the top corners of " +
  "the central picture stay as they are and are not extended downward.\n" +
  "- No text, no watermark, no signature.";

// second edit of a restored screen (optional): the areas the game never repaints may be changed freely, because the
// game only overlays what differs from its own background - so side pillars and dark margins can be painted away
const EDIT_HEAD = "The attached image is a menu screen of an old strategy game: a painted scene with interface elements on top (a title plate with frame bars and corner ornaments along the top edge, wooden-framed brown panels, a bar along the bottom edge). ";
const EDIT_TAIL = " Keep every panel, plate, button, the top bar with its ornaments and the bottom bar exactly as they are: same position, same size, same look, all of them empty. Same framing and aspect ratio. No text, no watermark.";
const editPillars = EDIT_HEAD + "Remove the vertical frame bars that run down the left edge and the right edge of the picture, together with the small metal ornaments and the globe attached to their lower ends, and paint the scene behind them instead, so that the painted scene reaches the left and right edges of the picture without any border." + EDIT_TAIL;
const editDeck = EDIT_HEAD + "The painted scene (the gun deck of a wooden sailing ship with two sailors) is surrounded by dark, empty brown margins on the left, on the right and at the bottom. Replace these dark margins by a continuation of the same gun-deck scene in the same style and lighting - planks, beams, ropes, barrels, cannon balls - so that the scene reaches the left and right edges of the picture and nothing looks like a dark border. Also remove the vertical frame bars at the left and right edges." + EDIT_TAIL;
const SPAIN = "more of the Spanish army of the conquest - pikemen, armoured horsemen, banners, a camp and galleons at a misty coast";
const NATIVE = "more Aztec and Maya warriors, jungle, temples and step pyramids in haze";
const SCREENS = [
  { set: "ac", id: "C9485FFD", restore: restoreMain("AMERICAN CONQUEST", "a compass circle at the top left, dashed and solid route lines, a coast with tiny place names at the bottom left, a sailing ship at the bottom right"), wide: wide(SPAIN, NATIVE) },
  { set: "ac", id: "78603A23", wide: wide("more native warriors and bearers on a grassy plain, palms and a distant pyramid", "grassland with running warriors, jungle edge and hills in haze") },
  { set: "ac", id: "82C4F062", wide: wide("more mounted conquistadors and pikemen in dust and smoke", "native warriors falling back through tall grass towards a jungle and a distant temple") },
  { set: "fb", id: "05DF8217", restore: restoreMain("AMERICAN CONQUEST FIGHT BACK", "a coast with tiny place names at the top left, solid and dashed route lines, a compass rose at the bottom right"), wide: wide("more mounted Native American warriors charging across a dusty prairie, tipis and hills in the distance", "more colonial infantry and artillery in gun smoke, a wooden frontier fort and forest in haze") },
  { set: "fb", id: "4F17178D", wide: wide("more 18th-century infantry in tricorne hats advancing with flags through gun smoke", "a battlefield with cannons, earthworks and distant red-coated troops in haze") },
  { set: "fb", id: "7E0A33D9", wide: wide("a pine forest with a Native American village of the north-west coast, totem poles and canoes", "a cold lake shore with pebbles, canoes and snowy mountains") },
  { set: "fb", id: "90CE02AE", edit: editDeck, wide: wide("the dark gun deck of a wooden sailing ship with sailors hauling ropes, barrels and lanterns", "more of the gun deck with cannons at open gun ports, smoke and a glimpse of the sea") },
  { set: "common", id: "32A55105", blank: "589,123,398,227", edit: editPillars, wide: wide("mounted conquistadors and Spanish infantry in smoke", "a battlefield with native warriors, jungle and hills in haze") },
  { set: "common", id: "32AE5671", wide: wide(SPAIN, NATIVE) },
  { set: "common", id: "6B00E607", wide: wide("more colonial militia and regular infantry with muskets and flags on a grassy field", "a wooden frontier fort with a watchtower, gun smoke and forest in haze") },
  { set: "common", id: "93BCB3BD", live: "505,243,352,28;443,279,450,209", wide: wide("more native warriors and bearers on a grassy plain, palms and a distant pyramid", "grassland with running warriors, jungle edge and hills in haze") },
  { set: "common", id: "C38A710E", blank: "589,461,398,214", edit: editPillars, wide: wide("more Spanish soldiers in morion helmets with arquebuses and pikes, banners and smoke", "a hazy battlefield with distant troops, hills and a coast") },
  { set: "common", id: "AA734E5D", live: "589,461,398,214", edit: editPillars, wide: wide("mounted conquistadors and Spanish infantry with pikes and banners in smoke", "a battlefield with native warriors in tall grass, a cannon, jungle and hills in haze") },
  { set: "common", id: "2E763A78", blank: "589,123,398,227", edit: editPillars, wide: wide("mounted conquistadors and Spanish infantry with pikes and banners in smoke", "a battlefield with native warriors in tall grass, jungle and hills in haze") },
  { set: "common", id: "4F2DAA07", edit: editPillars, wide: wide("more Spanish soldiers in morion helmets with arquebuses and pikes, banners, horsemen and smoke", "native warriors in tall grass, a hazy battlefield with hills and a distant coast") },
];

const argv = process.argv.slice(2);
const opt = (k, d) => { const i = argv.indexOf(k); return i >= 0 && i + 1 < argv.length ? argv[i + 1] : d; };
const only = opt("--only", "").split(",").filter(Boolean), force = argv.includes("--force"), step = opt("--step", "");
mkdirSync(work, { recursive: true });
for (const s of SCREENS.filter((x) => !only.length || only.includes(x.id))) {
  const dumpSet = s.set === "common" ? "ac" : s.set;
  const dump = join(here, "art-src", "screens", dumpSet, s.id + ".bmp");
  const src = join(work, s.id + "_src.png"), r = join(work, s.id + "_r.png"), canvas = join(work, s.id + "_canvas.png"), w = join(work, s.id + "_w.jpg");
  const outDir = join(pkg, "art", s.set); mkdirSync(outDir, { recursive: true });
  try {
    if (!existsSync(src) || force) ps("screenprep.ps1", "-In", dump, "-Out", src, "-Blank", s.blank || "");
    if ((!existsSync(r) || (force && (!step || step === "restore"))) && (!step || step === "restore")) {
      console.log(`${s.id}: restoring...`);
      execFileSync(process.execPath, [skill, "--prompt", s.restore || restorePanel, "--in", src, "--out", r, "--aspect", "4:3", "--size", "2K"], { stdio: "inherit" });
    }
    const e = join(work, s.id + "_e.png");
    if (s.edit && existsSync(r) && (!existsSync(e) || (force && (!step || step === "edit"))) && (!step || step === "edit")) {
      console.log(`${s.id}: editing...`);
      execFileSync(process.execPath, [skill, "--prompt", s.edit, "--in", r, "--out", e, "--aspect", "4:3", "--size", "2K"], { stdio: "inherit" });
    }
    const mid = s.edit && existsSync(e) ? e : r;          // the picture that goes into the middle of the panorama
    if ((!existsSync(w) || (force && (!step || step === "wide"))) && (!step || step === "wide") && existsSync(r)) {
      ps("artcanvas.ps1", "-In", mid, "-Out", canvas, "-W", "8192", "-H", "1024", "-PicW", "1365");
      console.log(`${s.id}: panorama...`);
      execFileSync(process.execPath, [skill, "--prompt", s.wide, "--in", canvas, "--out", w, "--aspect", "8:1", "--size", "4K"], { stdio: "inherit" });
    }
    if (existsSync(r) && existsSync(w) && (!step || step === "compose")) {
      ps("screencompose.ps1", "-Restored", mid, "-Wide", w, "-OutBase", join(outDir, s.id));
      // areas that always show the game's own frame: what the game paints there before its first text depends on its state
      const live = s.live || s.blank;
      if (live) writeFileSync(join(outDir, s.id + "_rects.txt"), live.split(";").join("\r\n") + "\r\n");
    }
  } catch (e) { console.log(`${s.id}: failed - ${String(e.message || e).slice(0, 200)}`); }
}
console.log("done");
