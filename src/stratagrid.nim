## StrataGrid CLI & TUI entry point.

import std/[os, strutils, times, monotimes]
import procgen, telemetry, storage, tui

const Version = "0.1.0"

proc printHelp() =
  echo """StrataGrid v""" & Version & """ — Procedural Terminal Workspace & Live Telemetry Observatory

Usage:
  stratagrid [options]

Options:
  --demo                 Render a single demo dashboard frame to stdout and exit
  --plain                Disable ANSI colors in --demo output
  --bench                Run reproducible procedural generation benchmarks
  --seed <string>        Set initial procedural seed (default: strata-alpine-01)
  --mode <mode>          terrain | contours | cave | lsystem
  --export <path>        Export procedural field to .txt (ASCII) or .json
  --width <n>            Export/demo width (default: 96)
  --height <n>           Export/demo height (default: 26)
  --sim                  Use simulated telemetry instead of host metrics
  --config <path>        Path to JSON state file
  -v, --version          Show version and exit
  -h, --help             Show this help message and exit"""

proc runBench() =
  echo "StrataGrid v" & Version & " — Procedural Engine Benchmarks"
  echo "--------------------------------------------------------"
  let np = defaultNoiseParams(hashSeed("bench-seed-2026"))
  let t0 = getMonoTime()
  let field = generateField(128, 64, np, 0.3)
  let t1 = getMonoTime()
  let msTerrain = inMicroseconds(t1 - t0).float64 / 1000.0

  let t2 = getMonoTime()
  let cave = generateCave(128, 64, hashSeed("bench-cave"), 0.45, 5)
  let t3 = getMonoTime()
  let msCave = inMicroseconds(t3 - t2).float64 / 1000.0

  let t4 = getMonoTime()
  let lsys = generateLSystem(128, 64, hashSeed("bench-lsys"), 4)
  let t5 = getMonoTime()
  let msLsys = inMicroseconds(t5 - t4).float64 / 1000.0

  echo "  warped fBm field (128x64, 5 octaves):  " & formatFloat(msTerrain, ffDecimal, 2) & " ms  (" & $field.len & " cells)"
  echo "  cellular cave    (128x64, 5 steps):    " & formatFloat(msCave, ffDecimal, 2) & " ms  (" & $cave.len & " cells)"
  echo "  L-system tree    (128x64, 4 iters):    " & formatFloat(msLsys, ffDecimal, 2) & " ms  (" & $lsys.len & " cells)"

proc parseGenMode(s: string): GenMode =
  case s.toLowerAscii()
  of "cave": gmCave
  of "lsystem": gmLSystem
  of "contours": gmContours
  else: gmTerrain

proc main() =
  var demo = false
  var plain = false
  var bench = false
  var sim = false
  var seedStr = "strata-alpine-01"
  var mode = gmTerrain
  var exportPath = ""
  var w = 96
  var h = 26
  var cfgPath = defaultConfigPath()

  let args = commandLineParams()
  var i = 0
  while i < args.len:
    let a = args[i]
    case a
    of "-h", "--help":
      printHelp(); quit(0)
    of "-v", "--version":
      echo "stratagrid " & Version; quit(0)
    of "--demo": demo = true
    of "--plain": plain = true
    of "--bench": bench = true
    of "--sim": sim = true
    of "--seed":
      inc i
      if i < args.len: seedStr = args[i]
      else: stderr.writeLine("Error: --seed requires a value"); quit(1)
    of "--mode":
      inc i
      if i < args.len: mode = parseGenMode(args[i])
      else: stderr.writeLine("Error: --mode requires a value"); quit(1)
    of "--export":
      inc i
      if i < args.len: exportPath = args[i]
      else: stderr.writeLine("Error: --export requires a file path"); quit(1)
    of "--width":
      inc i
      if i < args.len: w = clamp(parseInt(args[i]), 20, 240)
    of "--height":
      inc i
      if i < args.len: h = clamp(parseInt(args[i]), 10, 120)
    of "--config":
      inc i
      if i < args.len: cfgPath = args[i]
    else:
      stderr.writeLine("Unknown option: " & a & " (try --help)")
      quit(1)
    inc i

  if bench:
    runBench()
    quit(0)

  if exportPath.len > 0:
    let np = defaultNoiseParams(hashSeed(seedStr))
    let field = case mode
      of gmCave: generateCave(w, h, np.seed)
      of gmLSystem: generateLSystem(w, h, np.seed, 4)
      else: generateField(w, h, np, 0.25)
    if exportPath.toLowerAscii().endsWith(".json"):
      writeFile(exportPath, exportFieldJson(field, w, h, np.seed, mode))
    else:
      writeFile(exportPath, exportFieldAscii(field, w, h, mode))
    echo "Exported " & $mode & " (" & $w & "x" & $h & ") to " & exportPath
    quit(0)

  var app = initApp(seedStr, sim or demo, cfgPath)
  app.genMode = mode
  app.width = w
  app.height = h
  if demo:
    # Advance a few ticks so sparkline looks alive
    for _ in 0 ..< 18:
      app.snap = app.collector.sample()
      app.noise.timeOffset += 0.04
    echo renderFrame(app, not plain)
    quit(0)

  runTui(app)

when isMainModule:
  main()
