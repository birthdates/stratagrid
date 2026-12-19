import std/[unittest, os, strutils, json]
import ../src/[procgen, themes, telemetry, storage, tui]

suite "procgen":
  test "hashSeed is deterministic":
    check hashSeed("alpha-01") == hashSeed("alpha-01")
    check hashSeed("alpha-01") != hashSeed("alpha-02")

  test "generateField bounds and size":
    let np = defaultNoiseParams(hashSeed("test-field"))
    let f = generateField(32, 16, np, 0.4)
    check f.len == 32 * 16
    for v in f:
      check v >= 0.0 and v <= 1.0

  test "generateCave produces walls and floors":
    let c = generateCave(40, 20, hashSeed("cave-seed"), 0.45, 4)
    check c.len == 40 * 20
    var walls = 0
    var floors = 0
    for v in c:
      if v >= 0.5: inc walls else: inc floors
    check walls > 0
    check floors > 0

  test "generateLSystem rasterizes non-empty structure":
    let l = generateLSystem(48, 24, hashSeed("tree-seed"), 4)
    check l.len == 48 * 24
    var lit = 0
    for v in l:
      if v > 0.1: inc lit
    check lit > 10

  test "exportFieldJson produces valid JSON":
    let np = defaultNoiseParams(1234'u64)
    let f = generateField(8, 6, np)
    let j = parseJson(exportFieldJson(f, 8, 6, 1234'u64, gmTerrain))
    check j["width"].getInt() == 8
    check j["height"].getInt() == 6
    check j["data"].len == 6

suite "themes":
  test "builtInThemes has curated palettes":
    let ths = builtInThemes()
    check ths.len >= 4
    check ths[0].glyphs.len >= 6

  test "generateProceduralTheme is deterministic":
    let a = generateProceduralTheme(hashSeed("ocean"))
    let b = generateProceduralTheme(hashSeed("ocean"))
    check a.accent == b.accent
    check a.bg == b.bg

  test "sampleGradient interpolates RGB":
    let th = builtInThemes()[0]
    let c0 = sampleGradient(th, 0.0)
    let c1 = sampleGradient(th, 1.0)
    check c0 == th.gradient[0]
    check c1 == th.gradient[4]

suite "telemetry":
  test "simulated collector tracks history":
    var col = initCollector(99'u64, simulate = true)
    for _ in 0 ..< 5:
      let s = col.sample()
      check s.cpuPct >= 0.0 and s.cpuPct <= 100.0
      check s.memPct >= 0.0 and s.memPct <= 100.0
      check s.procs.len > 0
    check col.lastCpuHistory.len == 5

suite "storage":
  test "save/load state roundtrip and undo/redo":
    let tmp = getTempDir() / "stratagrid_test_state.json"
    defer:
      if fileExists(tmp): removeFile(tmp)
    var st = defaultState()
    let origCount = st.presets.len
    st.pushUndo()
    st.presets.add(Preset(name: "UnitTest", seed: "ut-1", mode: gmCave, octaves: 4, warp: 1.0, tag: "test"))
    check st.presets.len == origCount + 1
    check saveState(st, tmp)
    let loaded = loadState(tmp)
    check loaded.presets.len == origCount + 1
    check loaded.presets[^1].name == "UnitTest"
    check st.undo()
    check st.presets.len == origCount
    check st.redo()
    check st.presets.len == origCount + 1

suite "tui":
  test "renderFrame works across all tabs and help overlay":
    var app = initApp("ui-test", simulate = true, configPath = getTempDir() / "sg_ui_unused.json")
    for tabKey in ['1', '2', '3', '4']:
      app.handleKey(tabKey)
      let outPlain = renderFrame(app, ansi = false)
      check "STRATAGRID" in outPlain
    app.handleKey('?')
    check app.showHelp
    check "SHORTCUTS" in renderFrame(app, ansi = false)
