# Chuckie Egg — v1.4 (2027 Hi-Res & BBC Micro Edition for macOS and the web)

A faithful port of **Chuckie Egg** — Doug Anderson / A&F Software's 1983 BBC Micro Model B conversion of Nigel Alderton's classic platform game — rebuilt with a switchable **2027 Hi-Res Edition** and authentic **1983 BBC Micro MODE 2** mode. There are two versions, made from the same source:

- **macOS:** a native Mac app, ready to [download](https://github.com/Redbreva/Chuckie_Egg/releases/latest).
- **Web:** the same game in a browser, on a Mac, Windows or Linux computer. You build it yourself: see [Web/README.md](Web/README.md).

> **Source & data:** Built directly from the verified 1983 6502 disassembly ([`ChuckieEgg_BBC_Disassembly`](https://github.com/Redbreva/ChuckieEgg_BBC_Disassembly)).

## What's New in v1.4

- **`F1` works on the GAME OVER card**: the card says it returns to the title, but it did nothing.

## What Was New in v1.3

- **A new title page**, like the other games in the series: the title, how to start and the best three scores, over a barn with the hens walking about.
- **Harry stands still when he is still**: in Hi-Res he waited in a running pose.
- **A clean start**: the key or button that starts a game is no longer also taken as your first move or shot in it.

## What Was New in v1.2

- **The game starts in the BBC Micro picture the first time** you play, in place of Hi-Res. After that it starts in whichever you last chose with `F12`, as before; a choice you have already saved is kept.

The game is unchanged.

## What Was New in v1.1

- **The app is now called Chuckie Egg** (it was ChuckieEgg). Delete the old `ChuckieEgg.app` from Applications; your high scores are kept.
- **Clearer app icon**, with a softer background.

## Gallery

| 2027 Hi-Res title screen | Level 1 — 2027 Hi-Res |
|---|---|
| ![Title screen](docs/00_title.png) | ![Level 1](docs/04_level1.png) |
| **Level 3 — Alternating Lifts** | **Level 9 — Mother Duck Released** |
| ![Level 3 lifts](docs/05_level3_lifts.png) | ![Round 1 duck](docs/06_round1_duck.png) |
| **Authentic 1983 BBC Micro (F12)** | **Paused (F11 End Game)** |
| ![BBC Micro mode](docs/08_bbc_micro.png) | ![Paused](docs/07_paused.png) |
| **High scores (F5)** | **Mission briefing (F7)** |
| ![High scores](docs/01_high_scores.png) | ![Mission briefing](docs/03_briefing.png) |

## What's in v1.0

- **Live `F12` dual mode**, starting in the BBC picture the first time and then in whichever you used last:
  - **2027 Hi-Res Edition**: full 15-sprite stylized miniature-diorama barn art set (Harry and turquoise ostrich-hens with **4-stage passing walk cycles** and **back-view climbing animations**, Mother Duck wings up/down, golden eggs, grain sheaves, chroma-keyed wrought-iron birdcage), animated lanterns, dust/burst particles, and warm HDR lighting.
  - **Authentic 1983 BBC Micro MODE 2:** exact 4-plane XOR palette and all **54 decoded sprites** including the giant `CHUCKIE EGG` title banner.
- **Shared BBC frame:** fixed 4:3 picture (`1024 × 768`) above the 12-key red BBC function-key strip (`1024 × 832` window, letterboxed in black on resize or full screen).
- **100% verified 1983 gameplay:** imported from `ChuckieEgg_BBC_Disassembly/data/` via `tools/import_disassembly_data.py` — all **8 scenarios** (including alternating lifts on **Levels 3–7**), ~33.3 Hz game loop, **5 lives** per player, extra life every **10,000** points, egg scoring (`100`–`1,000`), grain (`50` pts + brief clock freeze), exact bird hitboxes, Round 0→4+ progression, and `"A&F"` / `1,000` default high scores.
- **Turn-based multiplayer (`F9`: 1P–4P):**
  - Classic **pass-and-play (hot-seat)** sharing a single keyboard or controller — one player plays at a time.
  - Each player keeps their own separate **score**, **5 lives**, **level number**, and partially cleared egg/grain state.
  - Losing a life rotates to the next player with lives remaining via the **`GET READY — PLAYER X · LEVEL Y`** handover card; once all players finish, qualifying players enter their high-score initials in turn.
- **Audio (`AVAudioEngine`, `F3` SFX / `F4` Music):** warm acoustic-style Hi-Res soundtrack (no square waves) and SFX with stereo reverb, plus authentic SN76489-style chip SFX in BBC Micro mode.
- **Controls (`F8`, powered by [`BBCGameKit 1.4.0`](https://github.com/Redbreva/BBCGameKit)):** always labelled **`KEYS`** or **`JOYSTICK`** (dimmed when no controller is connected). DualSense / Xbox controllers support `✕`/`A` start & jump, `○`/`B` back/resume, `Options`/`Share` pause/resume, light-bar alerts, and **CoreHaptics** rumble.
  - **Disconnect protection:** if a controller disconnects or runs flat mid-game, Chuckie Egg **auto-pauses** and automatically restores `JOYSTICK` on reconnect.
  - **Low-battery warning:** pops a non-blocking banner on startup, `F8` selection, reconnect, and every 90 s during play while discharging at ≤ 20%, and displays the exact battery % on the **`F6` Controls** and **`PAUSED`** status lines (`JOYSTICK (80%)` / `JOYSTICK (CHARGING 80%)`).
- **Clear mid-game exit (`F11`):** labelled **`END GAME` / `TITLE`** during gameplay and pause, and mirrored in the macOS **`Game`** menu (**Pause / Resume (F2)** and **End Current Game (F11)**).

## Building & Testing

```zsh
# Re-import 1983 data from ../ChuckieEgg_BBC_Disassembly/data/
python3 tools/import_disassembly_data.py

# Run unit tests (13/13 deterministic 6502 rules tests)
./run_tests.sh

# Build & ad-hoc sign ~/Developer/Builds/ChuckieEgg/Chuckie Egg.app
./bundle_app.sh

# Build the illustrated A4 PDF user guide
python3 docs/guide/build_guide.py
```

### The web version

`Web` builds the same game for a web browser, from the same source: see [Web/README.md](Web/README.md). It is not part of the
Mac downloads, and the Mac app doesn't need it.

The playable release bundle and 4-page PDF guide are surfaced in `~/Documents/Programming Projects/Games/Chuckie Egg/`.
