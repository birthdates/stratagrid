## Local JSON persistence + undo/redo stack for StrataGrid presets and bookmarks.

import std/[json, os, strutils]
import procgen

type
  Preset* = object
    name*: string
    seed*: string
    mode*: GenMode
    octaves*: int
    warp*: float64
    tag*: string

  AppState* = object
    activeTheme*: int
    alertCpuThreshold*: float64
    presets*: seq[Preset]
    undoStack*: seq[seq[Preset]]
    redoStack*: seq[seq[Preset]]

proc defaultConfigPath*(): string =
  let home = getHomeDir()
  home / ".config" / "stratagrid" / "state.json"

proc defaultPresets*(): seq[Preset] =
  @[
    Preset(name: "Alpine Telemetry", seed: "strata-alpine-01", mode: gmTerrain, octaves: 5, warp: 1.35, tag: "terrain"),
    Preset(name: "Karst Contours", seed: "karst-ridge-77", mode: gmContours, octaves: 6, warp: 1.80, tag: "contours"),
    Preset(name: "Subterranean Mesh", seed: "cavern-depth-09", mode: gmCave, octaves: 4, warp: 0.90, tag: "cave"),
    Preset(name: "Canopy Topology", seed: "botanical-net-42", mode: gmLSystem, octaves: 4, warp: 1.10, tag: "lsystem"),
    Preset(name: "Thermal Drift", seed: "thermal-surge-88", mode: gmTerrain, octaves: 7, warp: 2.15, tag: "terrain")
  ]

proc defaultState*(): AppState =
  AppState(
    activeTheme: 0,
    alertCpuThreshold: 80.0,
    presets: defaultPresets(),
    undoStack: @[],
    redoStack: @[]
  )

proc parseMode(s: string): GenMode =
  case s.toLowerAscii()
  of "cave": gmCave
  of "lsystem": gmLSystem
  of "contours": gmContours
  else: gmTerrain

proc loadState*(path: string = defaultConfigPath()): AppState =
  if not fileExists(path):
    return defaultState()
  try:
    let node = parseFile(path)
    result = defaultState()
    if node.hasKey("activeTheme"):
      result.activeTheme = max(0, node["activeTheme"].getInt(0))
    if node.hasKey("alertCpuThreshold"):
      result.alertCpuThreshold = clamp(node["alertCpuThreshold"].getFloat(80.0), 10.0, 99.0)
    if node.hasKey("presets") and node["presets"].kind == JArray:
      var loaded: seq[Preset] = @[]
      for item in node["presets"]:
        loaded.add(Preset(
          name: item.getOrDefault("name").getStr("Untitled"),
          seed: item.getOrDefault("seed").getStr("default"),
          mode: parseMode(item.getOrDefault("mode").getStr("terrain")),
          octaves: clamp(item.getOrDefault("octaves").getInt(5), 1, 10),
          warp: clamp(item.getOrDefault("warp").getFloat(1.35), 0.0, 4.0),
          tag: item.getOrDefault("tag").getStr("custom")
        ))
      if loaded.len > 0:
        result.presets = loaded
  except CatchableError:
    result = defaultState()

proc saveState*(state: AppState, path: string = defaultConfigPath()): bool =
  try:
    let dir = parentDir(path)
    if dir.len > 0 and not dirExists(dir):
      createDir(dir)
    var arr = newJArray()
    for p in state.presets:
      arr.add(%*{
        "name": p.name,
        "seed": p.seed,
        "mode": $p.mode,
        "octaves": p.octaves,
        "warp": p.warp,
        "tag": p.tag
      })
    let root = %*{
      "version": "0.1.0",
      "activeTheme": state.activeTheme,
      "alertCpuThreshold": state.alertCpuThreshold,
      "presets": arr
    }
    writeFile(path, pretty(root, 2) & "\n")
    result = true
  except CatchableError:
    result = false

proc pushUndo*(state: var AppState) =
  state.undoStack.add(state.presets)
  if state.undoStack.len > 32:
    state.undoStack.delete(0)
  state.redoStack.setLen(0)

proc undo*(state: var AppState): bool =
  if state.undoStack.len == 0:
    return false
  state.redoStack.add(state.presets)
  state.presets = state.undoStack.pop()
  true

proc redo*(state: var AppState): bool =
  if state.redoStack.len == 0:
    return false
  state.undoStack.add(state.presets)
  state.presets = state.redoStack.pop()
  true
