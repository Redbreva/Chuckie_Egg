# Chuckie Egg — v0.1 (BBC Micro Edition for macOS)

A faithful native macOS port of **Chuckie Egg** — Doug Anderson / A&F Software's 1983 BBC Micro Model B conversion of Nigel Alderton's classic platform game.

> **v0.1 status:** Authentic BBC Micro **MODE 2** edition built directly from the verified 1983 6502 disassembly ([`ChuckieEgg_BBC_Disassembly`](https://github.com/Redbreva/ChuckieEgg_BBC_Disassembly)). Ready for playtesting and feedback before starting Stage 2 (Hi-Res edition).

## Gallery (v0.1)

| Title screen | Level 1 |
|---|---|
| ![Title screen](docs/00_title.png) | ![Level 1](docs/04_level1.png) |
| **Level 3 — Alternating Lifts** | **Level 9 — Mother Duck Released** |
| ![Level 3 lifts](docs/05_level3_lifts.png) | ![Round 1 duck](docs/06_round1_duck.png) |
| **High scores (F5)** | **Mission briefing (F7)** |
| ![High scores](docs/01_high_scores.png) | ![Mission briefing](docs/03_briefing.png) |
| **Controls (F6)** | **Paused** |
| ![Controls](docs/02_controls.png) | ![Paused](docs/07_paused.png) |

## What's in v0.1

- **Shared BBC frame:** fixed 4:3 picture (`1024 × 768`) above the 12-key red BBC function-key strip (`1024 × 832` window, letterboxed in black on resize or full screen).
- **100% verified 1983 data:** imported from `ChuckieEgg_BBC_Disassembly/data/` via `tools/import_disassembly_data.py`:
  - Authentic BBC Micro **MODE 2 4-plane XOR palette** (`Green` walls, `Magenta` ladders/grain, `Yellow` Harry/eggs/lifts/duck/banner, `Cyan` hens).
  - All **54 decoded sprites** including the giant **`CHUCKIE EGG`** title banner, Harry walk/climb frames, hens walk/climb/eat, duck cage, flying duck, and HUD digits.
  - All **8 classic scenarios** (`20×25` boards, 12 eggs each), including alternating vertical lifts on **Levels 3–7**.
  - Verified **~33.3 Hz** game loop, **5 lives** per player (**1–4 players** via `F9`), extra life every **10,000** points, egg scoring (`100`–`1,000` scaling every 4 levels), grain (`50` pts + **20-tick** bonus clock freeze), exact bird hitboxes, Round 0→4+ progression, and `"A&F"` / `1,000` default high scores.
- **SN76489-style audio (`AVAudioEngine`):** footsteps, ladder ticks, jump/fall pitch sweeps, egg/grain chirps, bonus countdown blips, extra-life chime, and the exact 16-note `dead_tune` melody.
- **Controls (`F8`):** **KEYS** (default) or **JOYSTICK** when a controller is connected (dimmed on `KEYS` otherwise; DualSense / Xbox with `✕`/`A` start & jump, `○`/`B` back/resume, `Options`/`Share`/`✕`/`○` pause/resume, and **CoreHaptics** death rumble + subtle pickup kicks).
- **Reserved for Stage 2 (dimmed in v0.1):** `F4` Music, `F12` Hi-Res mode.

## Building & Testing

```zsh
# Re-import 1983 data from ../ChuckieEgg_BBC_Disassembly/data/
python3 tools/import_disassembly_data.py

# Run unit tests (12/12 deterministic 6502 rules tests)
./run_tests.sh

# Build & ad-hoc sign ~/Developer/Builds/ChuckieEgg/ChuckieEgg.app
./bundle_app.sh

# Build the illustrated A4 PDF user guide
python3 docs/guide/build_guide.py
```

The playable release bundle and PDF are also surfaced in `~/Documents/Programming Projects/Games/Chuckie Egg/`.
