# GSC Widescreen Fix

Unofficial fan-made widescreen and triple-monitor fixes for classic GSC Game World strategy games on Steam:

| Game | Folder | Version |
|---|---|---|
| Cossacks II: Napoleonic Wars and Cossacks II: Battle for Europe | [C2WidescreenFix/](C2WidescreenFix/) | 1.5 |
| American Conquest and American Conquest: Fight Back | [ACWidescreenFix/](ACWidescreenFix/) | 1.4 |

Both fixes are free. They need a legally owned copy of the game and do not contain or modify any original game file.

> **Disclaimer.** This is an unofficial fan project. It is not affiliated with, endorsed by or supported by GSC Game World. The menu paintings and menu frames of the Cossacks II fix (`C2WidescreenFix/art/`, `C2WidescreenFix/art_bfe/`) and the menu panoramas of the American Conquest fix (`ACWidescreenFix/art/`) were generated with an AI image model (Google Gemini) after the game's original artwork, the rights to which belong to GSC Game World. They are shared free of charge as fan material and will be removed at the request of the rights holder. "Cossacks", "Cossacks II: Napoleonic Wars", "Cossacks II: Battle for Europe" and "American Conquest" are trademarks of GSC Game World.

*Українською: [нижче](#українською).*

## What the fixes do

### Cossacks II: Napoleonic Wars and Battle for Europe

One package serves both games: `Install.bat` installs into Napoleonic Wars, `Install.bat -Game BFE` into Battle for Europe, `Install.bat -Game Both` into both. A package unpacked into a game folder picks that game by itself.

- The game no longer switches the display mode. The original sets the desktop to 1024x768 for every menu.
- Battles run at the native desktop resolution, including 5760x1200 on three monitors. The original leaves the lower part of such a frame grey; this is fixed.
- On triple-wide screens the in-game panels (resources, unit panel, minimap) sit on the centre monitor.
- Menus are shown on a panorama that fills the whole desktop, with the menu frame at the edges of the centre monitor instead of a stretched 4:3 picture.
- The game no longer dies of address-space shortage, for example when leaving a battle. Its memory manager reserves about 940 MB of the 2 GB a 32-bit program has; the fix limits that.
- Napoleonic Wars keeps player profiles and campaign progress again. The Steam version lacks the folder `Save\Battle` the game writes them to, so every start asked for a new player; the installer creates the folder.
- Rendering goes through dgVoodoo2 (Direct3D 8 to Direct3D 11).

### American Conquest / Fight Back

- Battles at the native desktop resolution, including widths above 4096 px, where the original draws the fog of war in stripes.
- In-game panels on the centre monitor on triple-wide screens.
- Map scrolling by dragging with the middle mouse button.
- Every menu screen is shown on its own panorama that fills the whole desktop: the screen itself, redrawn at high resolution, stays in the middle, and its painted scene continues to both sides. Texts, lists, buttons and map previews are still drawn by the game and laid over the picture. Screens without a panorama keep their proportions with a blurred continuation or your own pictures at the sides.
- Fight Back no longer crashes on "Quick start" in Single Player Battles when the screen is wider than the battle map.
- Rendering goes through cnc-ddraw instead of the old DirectDraw path, with an optional sharpening shader.
- Optional start without the administrator prompt.

## Installation

1. Download the repository (Code > Download ZIP) or a release archive.
2. Copy `C2WidescreenFix` or `ACWidescreenFix` anywhere, for example into the game folder.
3. Close the game and run `Install.bat` from that folder. It finds the game in your Steam libraries.
4. Start the game from Steam as usual.

`Uninstall.bat` removes everything the fix added and restores the original resolution settings. No internet connection and no extra software are needed; the installers use the PowerShell that comes with Windows.

All options are described in the README of each fix. They are in Ukrainian: [Cossacks II](C2WidescreenFix/README_UA.txt), [American Conquest](ACWidescreenFix/README_UA.txt). Options are passed to `Install.bat`, for example:

```
Install.bat -Game Both
Install.bat -Resolution 3840x800
Install.bat -MenuFrame Off
```

## Tested with

- Windows 11, NVIDIA GPU, three 1920x1200 monitors as one 5760x1200 desktop (NVIDIA Surround).
- Cossacks II: Napoleonic Wars 1.2, Steam (app 115200), Ukrainian localisation.
- Cossacks II: Battle for Europe 1.3, Steam (app 4890), English.
- American Conquest 1.46 (app 115210) and Fight Back (app 115220), Steam.

## Known limitations

- Developed and tested on one machine only. Single-monitor and other multi-monitor layouts should work, but have had little or no testing.
- Cossacks II: playing the campaign and multiplayer was not tested. The Internet game, statistics and multiplayer room screens keep their original 4:3 look.
- Napoleonic Wars: the redrawn main-menu frame carries the Ukrainian title of the game. With another localisation use `Install.bat -MenuFrame Off`. The Battle for Europe frame carries the English title.
- Battle for Europe: in the strategic mode the map of Europe and the mission briefing are shown on the panorama; the statistics screen after a battle keeps its original look. The campaign was not tested.
- Cossacks II: forced antialiasing and anisotropic filtering are off by default, because they put thin stripes on building sprites.
- The code patches are located by byte signatures. With a different game build a patch that is not found is skipped and reported in the log file in the game folder (`C2WidescreenFix.log`, `ACWidescreenFix.log`).
- American Conquest: the menu panoramas were made for a 16:10 centre monitor with a monitor on each side; other layouts show the middle part and were not tested. `Install.bat -ScreenArt Off` turns them off.
- Antivirus software may warn about `dplayx.dll`. It is an unsigned library; its full source is in `src/` of each fix.

## How it works

Both games load `dplayx.dll` (DirectPlay) from their own folder. Each fix puts a small proxy library there that forwards the DirectPlay calls to the system library and patches the game in memory after it starts. The game executable on disk stays untouched, and the Steam DRM wrapper is neither removed nor bypassed.

The technical notes are at the end of each `README_UA.txt`. The sources are in `src/`, the helper scripts used during development are in `dev/`.

## Building

The libraries are plain C without the C runtime and are built with Zig 0.14 as the C compiler:

```
src\build.cmd <path to the zig folder>
```

Ready-built libraries are in `payload/proxy/`.

## Credits and licences

- The code of the fixes is under the [MIT licence](LICENSE).
- [dgVoodoo2](https://github.com/dege-diosg/dgVoodoo2) by Dege: unmodified components, shipped as its terms allow for game mods.
- [cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw) by FunkyFr3sh: MIT licence. Its shaders belong to their authors.
- The games, their artwork and their trademarks belong to GSC Game World.

Details: [THIRD_PARTY.md](THIRD_PARTY.md).

Everything is provided "as is", without warranty of any kind. Use it at your own risk.

---

## Українською

Неофіційні фанатські виправлення для широких екранів і трьох моніторів для класичних стратегій GSC Game World у Steam: «Козаки II: Наполеонівські війни» та Cossacks II: Battle for Europe ([C2WidescreenFix/](C2WidescreenFix/)) та American Conquest і Fight Back ([ACWidescreenFix/](ACWidescreenFix/)).

Виправлення безкоштовні, потребують ліцензійної копії гри, не містять і не змінюють оригінальних файлів гри.

> **Застереження.** Це неофіційна фанатська робота. Вона не пов'язана з GSC Game World і не схвалена нею. Картини та рамки меню для «Козаків II» (`C2WidescreenFix/art/`, `C2WidescreenFix/art_bfe/`) і панорами меню для American Conquest (`ACWidescreenFix/art/`) згенеровано нейромережею (Google Gemini) за мотивами оригінальної графіки гри, права на яку належать GSC Game World. Вони поширюються безкоштовно як фанатський матеріал і будуть прибрані на вимогу правовласника.

Встановлення: скопіюйте папку потрібного виправлення будь-куди, закрийте гру, запустіть `Install.bat`, далі запускайте гру зі Steam як звичайно. `Uninstall.bat` усе прибирає.

Повний опис, опції та технічні деталі: [Козаки II](C2WidescreenFix/README_UA.txt), [American Conquest](ACWidescreenFix/README_UA.txt).

Перевірено на одному комп'ютері: Windows 11, три монітори 1920x1200 (5760x1200). Усе надається «як є», без гарантій.
