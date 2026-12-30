# Third-party components and artwork

## dgVoodoo2

- Files: `C2WidescreenFix/payload/dgVoodoo2/D3D8.dll`, `DDraw.dll`, `dgVoodoo.conf` (version 2.87.8, unmodified).
- Author: Dege. Project: https://github.com/dege-diosg/dgVoodoo2
- Terms: dgVoodoo2 is not open source. Its documentation ("Redistribution rights") says: "You can freely ship your game or game mod with unmodified individual dgVoodoo components (files) included." The files here are shipped on that basis. The installer writes its own `dgVoodoo.conf` into the game folder from the stock one.

## cnc-ddraw

- Files: `ACWidescreenFix/payload/cnc-ddraw/` (version 7.1.0.0).
- Author: FunkyFr3sh. Project: https://github.com/FunkyFr3sh/cnc-ddraw
- Licence: MIT, see `ACWidescreenFix/payload/cnc-ddraw/LICENSE.txt`.
- The shaders in `ACWidescreenFix/payload/cnc-ddraw/Shaders/` belong to their authors and carry their own licence notes.
- `ACWidescreenFix/src/acfix_dplayx.c` is based on the DirectPlay proxy from the same project.

## Menu artwork of the Cossacks II fix

- Files: `C2WidescreenFix/art/` (Napoleonic Wars) and `C2WidescreenFix/art_bfe/` (Battle for Europe): `*.jpg` (panoramas), `frame/*.png` (menu frames), `matte/*.png` (masks).
- Origin: generated with an AI image model (Google Gemini) after the original menu artwork of Cossacks II: Napoleonic Wars and Cossacks II: Battle for Europe. The prompts are in `C2WidescreenFix/dev/prompts/` and `C2WidescreenFix/dev/genart.mjs`.
- Rights: the original artwork belongs to GSC Game World. These files are derivative fan material. They are not covered by the MIT licence of this repository, are shared free of charge, and will be removed at the request of the rights holder.
- The intermediate files that contain edited copies of original game images are deliberately not part of this repository.

## Menu artwork of the American Conquest fix

- Files: `ACWidescreenFix/art/ac/` (American Conquest), `ACWidescreenFix/art/fb/` (Fight Back), `ACWidescreenFix/art/common/` (screens both games share): `<screen id>_center.jpg`, `_left.jpg`, `_right.jpg`.
- Origin: generated with an AI image model (Google Gemini) after the menu screens of American Conquest and American Conquest: Fight Back. The prompts are in `ACWidescreenFix/dev/genscreens.mjs`.
- Rights: the original artwork belongs to GSC Game World. These files are derivative fan material. They are not covered by the MIT licence of this repository, are shared free of charge, and will be removed at the request of the rights holder.
- No picture of the games is shipped: the fix takes the menu background it compares frames with from the running game. The screen dumps and intermediate files the pictures were made from are deliberately not part of this repository.

## The games

Cossacks II: Napoleonic Wars, Cossacks II: Battle for Europe, American Conquest and American Conquest: Fight Back, their code, artwork and trademarks belong to GSC Game World. This repository contains no files of the games. The fixes patch the running game in memory for interoperability with modern displays; they do not remove or bypass copy protection.
