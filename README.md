# StrataGrid

[![CI & Release](https://github.com/birthdates/stratagrid/actions/workflows/ci.yml/badge.svg)](https://github.com/birthdates/stratagrid/actions/workflows/ci.yml)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Language: Nim](https://img.shields.io/badge/Language-Nim-FFE953.svg)](https://nim-lang.org/)

> **Procedural Terminal Workspace & Live Telemetry Observatory** — built in pure Nim with zero external dependencies.

![StrataGrid Live Preview](assets/preview.svg)

## Why I built this

Most terminal system monitors show the same flat wall of numbers. **StrataGrid** projects live host telemetry (CPU, memory, load, network, processes) onto a procedurally generated heightfield, contour map, cellular automata cave, or L-system canopy—paired with a tactile 4-tab TUI, deterministic seed-based themes, persistent presets with undo/redo, and a fast pure-Nim engine that compiles cleanly on macOS, Linux, and Windows.

## Features

| Feature | Description |
| :--- | :--- |
| **Live Strata Topology** | Real-time telemetry mapped onto domain-warped fBm terrain & isoline contours |
| **Process Observatory** | Sortable (CPU/MEM) live process table with load bars and keyboard/mouse navigation |
| **Procedural Lab** | Interactive seed studio for **fBm Terrain**, **Contours**, **Cellular Caves**, and **L-Systems** |
| **Presets & Undo/Redo** | Save, load, delete, undo (`u`), and redo (`y`) workspace seeds in `~/.config/stratagrid/state.json` |
| **Theme Engine** | 4 built-in palettes, deterministic procedural HSL themes from any seed, and custom JSON theme packs |
| **Export & CLI Modes** | Non-interactive `--demo`, `--bench`, and `--export <file.{txt,json}>` modes |
| **Zero Dependencies** | Pure Nim standard library — tiny, fast, single-binary builds across macOS, Linux, and Windows |

## Quick Start

```bash
git clone https://github.com/birthdates/stratagrid.git
cd stratagrid
make demo        # build and render a live demo snapshot
./build/stratagrid  # launch the interactive TUI
```

### Keyboard Shortcuts

| Key | Action |
| :--- | :--- |
| `1`-`4` / `Tab` | Switch tabs (`Strata`, `Processes`, `Lab`, `Presets`) |
| `j`/`k`, `↑`/`↓` | Navigate rows |
| `m` | Cycle procedural mode (`terrain` / `cave` / `lsystem` / `contours`) |
| `n` | Generate a fresh procedural seed |
| `+`/`-` | Adjust fBm octaves |
| `[`/`]` | Adjust domain warp intensity |
| `t` | Cycle theme (built-in, custom JSON, procedural) |
| `p` / `Space` | Pause / resume telemetry |
| `a` / `d` | Save current seed as preset / delete selected preset |
| `u` / `y` | Undo / redo preset edits |
| `e` | Export current procedural field snapshot |
| `?` | Toggle help overlay |
| `q` | Save state & quit |

## Benchmarks

Measured on macOS arm64 (`nim c -d:release --opt:speed`, `./build/stratagrid --bench`):

| Workload | Grid | Time |
| :--- | :--- | :--- |
| Warped fBm field (5 octaves) | 128 × 64 (8,192 cells) | **1.51 ms** |
| Cellular automata cave (5 steps) | 128 × 64 (8,192 cells) | **0.39 ms** |
| L-system botanical tree (4 iters) | 128 × 64 (8,192 cells) | **0.03 ms** |

## Testing

```bash
make test
```

## License

Licensed under the [GNU General Public License v3.0](LICENSE).
