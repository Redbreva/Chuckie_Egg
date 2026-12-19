---
title: Chuckie Egg
subtitle: BBC Micro (A&F Software, 1983) edition for macOS, version 0.1
cover: ../00_title.png
cover_alt: Chuckie Egg v0.1 title screen in authentic BBC Micro MODE 2
palette: 1A0826 8A1FA0 F4E8FF
---
A faithful native macOS port of **Chuckie Egg** — **Doug Anderson** / **A&F Software**'s classic 1983 BBC Micro Model B conversion of **Nigel Alderton**'s iconic platform game.

**v0.1** delivers the authentic **BBC Micro MODE 2** experience — all 54 decoded sprites, exact 4-plane XOR colours, all 8 classic scenarios (including alternating lifts on Levels 3-7), 1-4 player support, exact jump/ladder/lift physics, grain-eating hens, the caged mother duck released on Level 9, SN76489-style sound effects & `dead_tune` melody, and DualSense / Xbox controller support with `CoreHaptics` rumble — inside the collection's standard BBC function-key frame. Stage 2 (**Hi-Res** edition) awaits your approval of v0.1.

# Gallery

| ![Title screen](../00_title.png) | ![Level 1](../04_level1.png) |
|---|---|
| ![Level 3 alternating lifts](../05_level3_lifts.png) | ![Level 9 mother duck released](../06_round1_duck.png) |

# The screen

The game runs in a fixed 4:3 picture (1024 × 768) over a strip of twelve red BBC function keys, in a 1024 × 832 window that keeps its aspect ratio when resized or full screen (letterboxed in black).

- **Along the top (44 pt):** your **SCORE** (left), the **HIGH** score (centre), and the current **LEVEL** (right; shows `!` once the mother duck breaks free on Level 9).
- **Along the bottom (24 pt):** spare Harry life pips (left), active player & eggs collected (centre), and the live **BONUS** and **TIME** counters (right; flash cyan while frozen by grain).
- **The strip:** press a function key or click it on the strip. Keys that can't be used at the moment are dimmed; a key that is on is blue.

## Function keys

| Key | What it does |
|---|---|
| F1 | PLAY from the title page; RESUME when paused (blue PLAYING during a game) |
| F2 | PAUSE, and again to carry on |
| F3 | SOUND on / off |
| F4 | MUSIC (dimmed in v0.1 - authentic BBC *Chuckie Egg* has SFX only) |
| F5 | HI-SCORES: full 10-entry high-score table (title page) |
| F6 | CONTROLS: keyboard and controller bindings (title page) |
| F7 | BRIEFING: mission rules, sprites, scoring and round progression (title page) |
| F8 | CONTROL: switches **KEYS** or **JOYSTICK** (title page or paused) |
| F9 | PLAYERS: cycles **1P**, **2P**, **3P** or **4P** (title page) |
| F10 | FULLSCRN: full screen on / off |
| F11 | TITLE: leave the current run for the title page (prompts for initials if you qualify) |
| F12 | HI-RES (dimmed in v0.1 - unlocked in Stage 2) |

| ![High scores (F5)](../01_high_scores.png) | ![Mission briefing (F7)](../03_briefing.png) |
|---|---|

# Gameplay & Rules (Verified from 1983 6502 Code)

All physics, levels, sprites, and scoring come straight from the companion disassembly repository (**`ChuckieEgg_BBC_Disassembly`**).

- **Objective:** collect all **12 yellow eggs** on each level before **TIME** (`900`) reaches zero.
- **Lifts (Levels 3-7):** two alternating yellow platforms ride upward and wrap from top to bottom. Jump cleanly onto either platform to cross open gaps.
- **Scoring & Bonus:**
  - **Eggs:** `100` pts on Levels 1-4, stepping up `+100` every 4 levels (`200` on L5-8, `300` on L9-12, capped at `1,000` from L37+).
  - **Grain piles:** **`50` pts** and freezes the **TIME** / **BONUS** clock for **20 ticks**.
  - **Level bonus:** starts at `min(9, level) × 1,000` (`1,000` on L1 up to `9,000` on L9+), draining `-10` every 5 timer ticks and awarding **`10` pts** per remaining point when you clear the level.
  - **Lives:** **`5`** starting lives per player, plus **`+1` extra life every `10,000` points**.
- **Round Progression:**
  - **Round 0 (Levels 1-8):** duck **caged**, scenario base hens (`2-4`), speed `8`.
  - **Round 1 (Levels 9-16):** **mother duck released**, **`0` hens** (duck chases Harry alone!).
  - **Round 2 (Levels 17-24):** duck loose + scenario base hens (`2-4`), speed `8`.
  - **Round 3 (Levels 25-32):** duck loose + **5 hens**, speed `8`.
  - **Round 4+ (Levels 33+):** duck loose + **5 fast hens**, speed `5`!
- **High scores:** 10 entries seeded with the original `"A&F"` / `1,000` defaults, saved to `~/Library/Application Support/ChuckieEgg/highscores.json`.

\pagebreak

# Controls

The keyboard always works. **F8** (on the title page or when paused) switches between **KEYS** (default) and **JOYSTICK** (DualSense / Xbox controller). Your control mode and player count are remembered between launches.

| Action | Keyboard | DualSense / Xbox (F8 JOYSTICK) |
|---|---|---|
| Start | Space, Return or F1 | ✕ / A |
| Run / Climb | ← → ↑ ↓ or W A S D | Left stick or D-pad |
| Jump | Space, Z, J, Shift or Ctrl | ✕ / A, ○ / B, RT / R2 or RB / R1 |
| Pause / Resume | F2, Esc or P (F1 / Space / Return resumes) | Options, Share, ✕ / A or ○ / B |
| Back (close page) | Esc or same F-key | ○ / B |
| Sound | F3 or M |  |
| Players (title) | F9 (1P-4P) |  |
| Full screen / Title | F10 or ⌃⌘F · F11 (Title) |  |

With **F8 = JOYSTICK**, compatible DualSense / Xbox controllers trigger **CoreHaptics** death rumble and subtle pickup kicks for eggs, grain, and extra lives.

# Credits & Reference

- **Original game:** *Chuckie Egg* (1983), written by **Nigel Alderton** (ZX Spectrum) and ported to BBC Micro by **Doug Anderson** (**A&F Software**).
- **Disassembly & extracted data:** `ChuckieEgg_BBC_Disassembly` (from `mungre/chuckie` BeebAsm source).
- **macOS v0.1 build:** Swift 5.10+, AppKit, Metal, AVFoundation, GameController, CoreHaptics, zero external dependencies.
