## Interactive TUI renderer & input loop for StrataGrid.
## Pure Nim stdlib with POSIX termios raw mode & SGR mouse support.

import std/[os, strutils, math, algorithm, terminal]
import procgen, themes, telemetry, storage

when not defined(windows):
  import std/[posix, termios]

type
  ViewTab* = enum
    vtStrata = "Strata"
    vtProcs = "Processes"
    vtLab = "Lab"
    vtPresets = "Presets"

  TuiApp* = object
    tab*: ViewTab
    width*: int
    height*: int
    running*: bool
    showHelp*: bool
    paused*: bool
    statusMsg*: string
    noise*: NoiseParams
    seedStr*: string
    genMode*: GenMode
    themesList*: seq[Theme]
    themeIdx*: int
    selectedRow*: int
    sortByMem*: bool
    filterText*: string
    collector*: TelemetryCollector
    snap*: TelemetrySnapshot
    state*: AppState
    configPath*: string

proc currentTheme*(app: TuiApp): Theme =
  if app.themesList.len == 0:
    return builtInThemes()[0]
  app.themesList[app.themeIdx mod app.themesList.len]

proc initApp*(seedStr: string = "strata-alpine-01", simulate: bool = false,
              configPath: string = defaultConfigPath()): TuiApp =
  var ths = builtInThemes()
  ths.add(loadCustomThemes(getHomeDir() / ".config" / "stratagrid" / "themes"))
  ths.add(generateProceduralTheme(hashSeed(seedStr), "Procedural (" & seedStr & ")"))
  let st = loadState(configPath)
  var np = defaultNoiseParams(hashSeed(seedStr))
  var col = initCollector(hashSeed(seedStr), simulate)
  let snap = col.sample()
  TuiApp(
    tab: vtStrata,
    width: 100,
    height: 30,
    running: true,
    showHelp: false,
    paused: false,
    statusMsg: "Ready — press ? for help",
    noise: np,
    seedStr: seedStr,
    genMode: gmTerrain,
    themesList: ths,
    themeIdx: st.activeTheme mod ths.len,
    selectedRow: 0,
    sortByMem: false,
    filterText: "",
    collector: col,
    snap: snap,
    state: st,
    configPath: configPath
  )

proc getTermSize*(): tuple[w, h: int] =
  try:
    let w = terminalWidth()
    let h = terminalHeight()
    if w > 0 and h > 0:
      return (w, h)
  except CatchableError:
    discard
  return (100, 30)

proc padRight(s: string, width: int): string =
  if s.len >= width: s[0 ..< width]
  else: s & repeat(' ', width - s.len)

proc barGauge(pct: float64, width: int): string =
  let filled = clamp(int(round(clamp(pct, 0.0, 100.0) / 100.0 * float64(width))), 0, width)
  repeat('#', filled) & repeat('-', width - filled)

proc sparkline(vals: seq[float64], width: int): string =
  const chars = " .:-=+*#@"
  if vals.len == 0 or width <= 0:
    return repeat('.', max(0, width))
  var lo = vals[0]
  var hi = vals[0]
  for v in vals:
    if v < lo: lo = v
    if v > hi: hi = v
  let span = max(1e-6, hi - lo)
  let startIdx = max(0, vals.len - width)
  result = newStringOfCap(width)
  for i in startIdx ..< vals.len:
    let idx = clamp(int(round((vals[i] - lo) / span * float64(chars.len - 1))), 0, chars.len - 1)
    result.add(chars[idx])
  if result.len < width:
    result = repeat(' ', width - result.len) & result

proc renderHeader(app: TuiApp, th: Theme, ansi: bool): string =
  let tabs = [
    ("1", "Strata", vtStrata),
    ("2", "Processes", vtProcs),
    ("3", "Lab", vtLab),
    ("4", "Presets", vtPresets)
  ]
  var line = ""
  if ansi:
    line.add(bgAnsi(th.panelBg) & fgAnsi(th.accent) & " STRATAGRID ")
    line.add(fgAnsi(th.muted) & "| ")
  else:
    line.add(" STRATAGRID | ")

  for (key, label, vt) in tabs:
    let active = (app.tab == vt)
    if ansi:
      if active:
        line.add(bgAnsi(th.accent) & fgAnsi(th.bg) & " [" & key & "] " & label & " " & bgAnsi(th.panelBg))
      else:
        line.add(fgAnsi(th.fg) & " " & key & ":" & label & " ")
    else:
      if active:
        line.add("[" & key & ":" & label & "] ")
      else:
        line.add(" " & key & ":" & label & "  ")

  let rightInfo = " " & app.snap.hostname & " | " & th.name & " "
  if ansi:
    line.add(fgAnsi(th.muted) & " | " & rightInfo & "\e[0m")
  else:
    line.add("|" & rightInfo)
  result = line

proc renderStrataView(app: TuiApp, th: Theme, mapW, mapH: int, ansi: bool): seq[string] =
  result = @[]
  let energy = clamp(app.snap.cpuPct / 100.0, 0.0, 1.0)
  let field = case app.genMode
    of gmCave: generateCave(mapW, mapH, app.noise.seed)
    of gmLSystem: generateLSystem(mapW, mapH, app.noise.seed, clamp(app.noise.octaves, 2, 5))
    else: generateField(mapW, mapH, app.noise, energy)

  let title = " TOPOLOGY [" & $app.genMode & "]  seed=" & app.seedStr &
              "  oct=" & $app.noise.octaves & "  warp=" & formatFloat(app.noise.warp, ffDecimal, 2)
  if ansi:
    result.add(bgAnsi(th.bg) & fgAnsi(th.accentAlt) & padRight(title, mapW) & "\e[0m")
  else:
    result.add(padRight(title, mapW))

  for y in 0 ..< mapH:
    var row = if ansi: bgAnsi(th.bg) else: ""
    for x in 0 ..< mapW:
      let v = field[y * mapW + x]
      let ch = heightToGlyph(v, app.genMode, th.glyphs)
      if ansi:
        let c = sampleGradient(th, v)
        row.add(fgAnsi(c) & $ch)
      else:
        row.add(ch)
    if ansi:
      row.add("\e[0m")
    result.add(row)

  let cpuBar = barGauge(app.snap.cpuPct, 20)
  let memBar = barGauge(app.snap.memPct, 20)
  let netBar = barGauge(clamp(app.snap.netRateMbps / 1.6, 0.0, 100.0), 20)
  let spk = sparkline(app.collector.lastCpuHistory, 24)
  let stats1 = " CPU " & formatFloat(app.snap.cpuPct, ffDecimal, 1) & "% [" & cpuBar & "]   " &
               "MEM " & formatFloat(app.snap.memPct, ffDecimal, 1) & "% [" & memBar & "]   " &
               "LOAD " & formatFloat(app.snap.load1, ffDecimal, 2) & "/" & formatFloat(app.snap.load5, ffDecimal, 2)
  let stats2 = " NET " & formatFloat(app.snap.netRateMbps, ffDecimal, 1) & " Mb/s [" & netBar & "]  " &
               "HIST [" & spk & "]  MODE:" & (if app.snap.simulated: "DEMO" else: "LIVE")
  if ansi:
    result.add(bgAnsi(th.panelBg) & fgAnsi(th.ok) & padRight(stats1, mapW) & "\e[0m")
    result.add(bgAnsi(th.panelBg) & fgAnsi(th.accent) & padRight(stats2, mapW) & "\e[0m")
  else:
    result.add(padRight(stats1, mapW))
    result.add(padRight(stats2, mapW))

proc renderProcsView(app: TuiApp, th: Theme, w, h: int, ansi: bool): seq[string] =
  result = @[]
  var procs = app.snap.procs
  if app.filterText.len > 0:
    let q = app.filterText.toLowerAscii()
    var filtered: seq[ProcInfo] = @[]
    for p in procs:
      if q in p.name.toLowerAscii(): filtered.add(p)
    procs = filtered
  if app.sortByMem:
    procs.sort(proc(a, b: ProcInfo): int = cmp(b.memMb, a.memMb))
  else:
    procs.sort(proc(a, b: ProcInfo): int = cmp(b.cpu, a.cpu))

  let sortLabel = if app.sortByMem: "MEM" else: "CPU"
  let hdr = " PID     PROCESS              STATE   CPU%    MEM(MB)   LOAD BAR        (sort: " & sortLabel & ", s=toggle)"
  if ansi:
    result.add(bgAnsi(th.panelBg) & fgAnsi(th.accent) & padRight(hdr, w) & "\e[0m")
  else:
    result.add(padRight(hdr, w))

  let rows = max(4, h - 5)
  for i in 0 ..< min(rows, procs.len):
    let p = procs[i]
    let selected = (i == app.selectedRow)
    let line = " " & align($p.pid, 6) & "  " & padRight(p.name, 20) & " " &
               padRight(p.state, 6) & "  " & align(formatFloat(p.cpu, ffDecimal, 1), 5) & "%  " &
               align(formatFloat(p.memMb, ffDecimal, 1), 7) & "   [" & barGauge(clamp(p.cpu * 2.0, 0.0, 100.0), 14) & "]"
    if ansi:
      if selected:
        result.add(bgAnsi(th.accent) & fgAnsi(th.bg) & padRight(line, w) & "\e[0m")
      else:
        let col = if p.cpu > 30.0: th.warn else: th.fg
        result.add(bgAnsi(th.bg) & fgAnsi(col) & padRight(line, w) & "\e[0m")
    else:
      result.add((if selected: ">" else: " ") & padRight(line, w - 1))

proc renderLabView(app: TuiApp, th: Theme, w, h: int, ansi: bool): seq[string] =
  result = @[]
  let info = " PROCEDURAL LAB  |  m: mode (" & $app.genMode & ")  +/-: octaves (" & $app.noise.octaves &
             ")  [/]: warp (" & formatFloat(app.noise.warp, ffDecimal, 2) & ")  n: new seed  e: export ASCII"
  if ansi:
    result.add(bgAnsi(th.panelBg) & fgAnsi(th.accentAlt) & padRight(info, w) & "\e[0m")
  else:
    result.add(padRight(info, w))
  let mapH = max(6, h - 6)
  let field = case app.genMode
    of gmCave: generateCave(w, mapH, app.noise.seed)
    of gmLSystem: generateLSystem(w, mapH, app.noise.seed, clamp(app.noise.octaves, 2, 5))
    else: generateField(w, mapH, app.noise, 0.25)
  for y in 0 ..< mapH:
    var row = if ansi: bgAnsi(th.bg) else: ""
    for x in 0 ..< w:
      let v = field[y * w + x]
      let ch = heightToGlyph(v, app.genMode, th.glyphs)
      if ansi: row.add(fgAnsi(sampleGradient(th, v)) & $ch)
      else: row.add(ch)
    if ansi: row.add("\e[0m")
    result.add(row)

proc renderPresetsView(app: TuiApp, th: Theme, w, h: int, ansi: bool): seq[string] =
  result = @[]
  let hdr = " SAVED PRESETS (" & $app.state.presets.len & ")  |  Enter: load  a: add current  d: delete  u: undo  y: redo"
  if ansi:
    result.add(bgAnsi(th.panelBg) & fgAnsi(th.accent) & padRight(hdr, w) & "\e[0m")
  else:
    result.add(padRight(hdr, w))
  for i, p in app.state.presets:
    if i >= max(4, h - 6): break
    let selected = (i == app.selectedRow)
    let line = " " & padRight(p.name, 22) & "  seed=" & padRight(p.seed, 20) &
               "  mode=" & padRight($p.mode, 10) & "  oct=" & $p.octaves &
               "  warp=" & formatFloat(p.warp, ffDecimal, 2)
    if ansi:
      if selected:
        result.add(bgAnsi(th.accent) & fgAnsi(th.bg) & padRight(line, w) & "\e[0m")
      else:
        result.add(bgAnsi(th.bg) & fgAnsi(th.fg) & padRight(line, w) & "\e[0m")
    else:
      result.add((if selected: ">" else: " ") & padRight(line, w - 1))

proc renderHelpOverlay(w: int, th: Theme, ansi: bool): seq[string] =
  let lines = [
    "  STRATAGRID KEYBOARD & MOUSE SHORTCUTS",
    "  -------------------------------------",
    "  1-4 / Tab   Switch tabs (Strata, Processes, Lab, Presets)",
    "  j/k, Up/Dn  Navigate rows",
    "  m           Cycle procedural mode (terrain/cave/lsystem/contours)",
    "  n           Generate fresh procedural seed",
    "  +/-         Increase / decrease octaves",
    "  [/]         Decrease / increase domain warp",
    "  t           Cycle theme (built-in, custom JSON, procedural)",
    "  p / Space   Pause / resume live telemetry",
    "  a / d       Add current seed as preset / delete selected preset",
    "  u / y       Undo / redo preset edits",
    "  e           Export current procedural field to snapshot file",
    "  Enter       Apply selected preset",
    "  ?           Toggle this help overlay",
    "  q           Save state & quit"
  ]
  result = @[]
  for l in lines:
    if ansi:
      result.add(bgAnsi(th.panelBg) & fgAnsi(th.fg) & padRight(l, w) & "\e[0m")
    else:
      result.add(padRight(l, w))

proc renderFrame*(app: TuiApp, ansi: bool = true): string =
  let th = app.currentTheme()
  let w = max(60, app.width)
  let h = max(18, app.height)
  var lines: seq[string] = @[]
  lines.add(renderHeader(app, th, ansi))

  if app.showHelp:
    lines.add(renderHelpOverlay(w, th, ansi))
  else:
    case app.tab
    of vtStrata:
      lines.add(renderStrataView(app, th, w, max(6, h - 6), ansi))
    of vtProcs:
      lines.add(renderProcsView(app, th, w, h, ansi))
    of vtLab:
      lines.add(renderLabView(app, th, w, h, ansi))
    of vtPresets:
      lines.add(renderPresetsView(app, th, w, h, ansi))

  let footer = " " & app.statusMsg & "  |  [1-4] tabs  [m] mode  [n] seed  [t] theme  [?] help  [q] quit"
  if ansi:
    lines.add(bgAnsi(th.panelBg) & fgAnsi(th.muted) & padRight(footer, w) & "\e[0m")
  else:
    lines.add(padRight(footer, w))
  result = lines.join("\n")

proc handleKey*(app: var TuiApp, ch: char) =
  case ch
  of 'q', 'Q':
    discard saveState(app.state, app.configPath)
    app.running = false
  of '?':
    app.showHelp = not app.showHelp
  of '1': app.tab = vtStrata; app.selectedRow = 0
  of '2': app.tab = vtProcs; app.selectedRow = 0
  of '3': app.tab = vtLab; app.selectedRow = 0
  of '4': app.tab = vtPresets; app.selectedRow = 0
  of '\t':
    app.tab = ViewTab((ord(app.tab) + 1) mod 4)
    app.selectedRow = 0
  of 'm':
    app.genMode = GenMode((ord(app.genMode) + 1) mod 4)
    app.statusMsg = "Mode -> " & $app.genMode
  of 'n':
    app.noise.seed = app.noise.seed * 6364136223846793005'u64 + 1442695040888963407'u64
    app.seedStr = "seed-" & toHex(app.noise.seed and 0xFFFF'u64, 4)
    app.statusMsg = "New seed: " & app.seedStr
  of 't':
    app.themeIdx = (app.themeIdx + 1) mod app.themesList.len
    app.state.activeTheme = app.themeIdx
    app.statusMsg = "Theme -> " & app.currentTheme().name
  of 'p', ' ':
    app.paused = not app.paused
    app.statusMsg = if app.paused: "Telemetry paused" else: "Telemetry resumed"
  of '+', '=':
    app.noise.octaves = min(10, app.noise.octaves + 1)
    app.statusMsg = "Octaves -> " & $app.noise.octaves
  of '-', '_':
    app.noise.octaves = max(1, app.noise.octaves - 1)
    app.statusMsg = "Octaves -> " & $app.noise.octaves
  of ']':
    app.noise.warp = min(4.0, app.noise.warp + 0.15)
    app.statusMsg = "Warp -> " & formatFloat(app.noise.warp, ffDecimal, 2)
  of '[':
    app.noise.warp = max(0.0, app.noise.warp - 0.15)
    app.statusMsg = "Warp -> " & formatFloat(app.noise.warp, ffDecimal, 2)
  of 'j':
    inc app.selectedRow
  of 'k':
    app.selectedRow = max(0, app.selectedRow - 1)
  of 's':
    if app.tab == vtProcs:
      app.sortByMem = not app.sortByMem
      app.statusMsg = "Sort by " & (if app.sortByMem: "MEM" else: "CPU")
  of 'a':
    if app.tab == vtPresets:
      app.state.pushUndo()
      app.state.presets.add(Preset(
        name: "Snap-" & $app.state.presets.len,
        seed: app.seedStr,
        mode: app.genMode,
        octaves: app.noise.octaves,
        warp: app.noise.warp,
        tag: $app.genMode
      ))
      discard saveState(app.state, app.configPath)
      app.statusMsg = "Saved preset: " & app.seedStr
  of 'd':
    if app.tab == vtPresets and app.state.presets.len > 0:
      let idx = clamp(app.selectedRow, 0, app.state.presets.len - 1)
      app.state.pushUndo()
      let removed = app.state.presets[idx].name
      app.state.presets.delete(idx)
      app.selectedRow = max(0, min(app.selectedRow, app.state.presets.len - 1))
      discard saveState(app.state, app.configPath)
      app.statusMsg = "Deleted preset: " & removed
  of 'u':
    if app.state.undo():
      discard saveState(app.state, app.configPath)
      app.statusMsg = "Undid last preset change"
  of 'y':
    if app.state.redo():
      discard saveState(app.state, app.configPath)
      app.statusMsg = "Redid preset change"
  of 'e':
    let fname = "stratagrid-snapshot-" & app.seedStr & ".txt"
    let f = generateField(80, 28, app.noise, 0.2)
    try:
      writeFile(fname, exportFieldAscii(f, 80, 28, app.genMode, app.currentTheme().glyphs))
      app.statusMsg = "Exported " & fname
    except CatchableError:
      app.statusMsg = "Export failed for " & fname
  of '\r', '\n':
    if app.tab == vtPresets and app.state.presets.len > 0:
      let idx = clamp(app.selectedRow, 0, app.state.presets.len - 1)
      let p = app.state.presets[idx]
      app.seedStr = p.seed
      app.noise.seed = hashSeed(p.seed)
      app.genMode = p.mode
      app.noise.octaves = p.octaves
      app.noise.warp = p.warp
      app.tab = vtStrata
      app.statusMsg = "Loaded preset: " & p.name
  else:
    discard

proc runTui*(app: var TuiApp) =
  when not defined(windows):
    var origTerm: Termios
    discard tcGetAttr(STDIN_FILENO, addr origTerm)
    var raw = origTerm
    raw.c_lflag = raw.c_lflag and not (ECHO or ICANON)
    raw.c_cc[VMIN] = 0.char
    raw.c_cc[VTIME] = 1.char
    discard tcSetAttr(STDIN_FILENO, TCSANOW, addr raw)
    stdout.write("\e[?1049h\e[?25l\e[?1000h\e[?1006h")
    stdout.flushFile()
    try:
      while app.running:
        let sz = getTermSize()
        app.width = sz.w
        app.height = sz.h
        if not app.paused:
          app.noise.timeOffset += 0.045
          app.snap = app.collector.sample()
        stdout.write("\e[H" & renderFrame(app, true))
        stdout.flushFile()
        var buf: array[16, char]
        let n = posix.read(STDIN_FILENO, addr buf[0], 16)
        if n > 0:
          if buf[0] == '\e' and n >= 3 and buf[1] == '[':
            case buf[2]
            of 'A': app.handleKey('k')
            of 'B': app.handleKey('j')
            else: discard
          else:
            app.handleKey(buf[0])
        sleep(90)
    finally:
      stdout.write("\e[?1006l\e[?1000l\e[?25h\e[?1049l\e[0m")
      stdout.flushFile()
      discard tcSetAttr(STDIN_FILENO, TCSANOW, addr origTerm)
  else:
    echo renderFrame(app, false)
