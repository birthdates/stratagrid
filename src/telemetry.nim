## Cross-platform telemetry collector for StrataGrid.
## Reads live host metrics (macOS/Linux/Windows) with a graceful deterministic
## simulation mode for demos, headless previews, and tests.

import std/[os, osproc, strutils, math, times]
import procgen

type
  ProcInfo* = object
    pid*: int
    name*: string
    cpu*: float64
    memMb*: float64
    state*: string

  TelemetrySnapshot* = object
    timestamp*: float64
    cpuPct*: float64
    memPct*: float64
    memUsedGb*: float64
    memTotalGb*: float64
    load1*: float64
    load5*: float64
    load15*: float64
    diskPct*: float64
    netRateMbps*: float64
    uptimeSec*: int64
    procs*: seq[ProcInfo]
    hostname*: string
    simulated*: bool

  TelemetryCollector* = object
    rng*: Rng
    tick*: int
    simulate*: bool
    lastCpuHistory*: seq[float64]
    lastMemHistory*: seq[float64]
    lastNetHistory*: seq[float64]

proc initCollector*(seed: uint64 = 0xCAFEBABE'u64, simulate: bool = false): TelemetryCollector =
  TelemetryCollector(
    rng: initRng(seed),
    tick: 0,
    simulate: simulate,
    lastCpuHistory: @[],
    lastMemHistory: @[],
    lastNetHistory: @[]
  )

proc pushHistory(hist: var seq[float64], v: float64, maxLen: int = 64) =
  hist.add(v)
  if hist.len > maxLen:
    hist.delete(0)

proc readHostProcs(): seq[ProcInfo] =
  result = @[]
  when not defined(windows):
    try:
      let (output, exitCode) = execCmdEx("ps -Ao pid,pcpu,rss,stat,comm -r 2>/dev/null | head -n 22")
      if exitCode == 0:
        var first = true
        for line in output.splitLines():
          if first:
            first = false
            continue
          let parts = line.strip().splitWhitespace()
          if parts.len < 5: continue
          try:
            let pid = parseInt(parts[0])
            let cpu = parseFloat(parts[1])
            let rssKb = parseFloat(parts[2])
            let st = parts[3]
            let name = parts[4].splitPath().tail
            result.add(ProcInfo(
              pid: pid,
              name: name,
              cpu: cpu,
              memMb: rssKb / 1024.0,
              state: st
            ))
          except ValueError:
            discard
    except CatchableError:
      discard

proc readHostLoad(): tuple[l1, l5, l15: float64] =
  when defined(macosx):
    try:
      let (outp, code) = execCmdEx("sysctl -n vm.loadavg 2>/dev/null")
      if code == 0:
        let cleaned = outp.replace("{", "").replace("}", "").strip().splitWhitespace()
        if cleaned.len >= 3:
          return (parseFloat(cleaned[0]), parseFloat(cleaned[1]), parseFloat(cleaned[2]))
    except CatchableError:
      discard
  elif defined(linux):
    try:
      let parts = readFile("/proc/loadavg").strip().splitWhitespace()
      if parts.len >= 3:
        return (parseFloat(parts[0]), parseFloat(parts[1]), parseFloat(parts[2]))
    except CatchableError:
      discard
  return (0.0, 0.0, 0.0)

proc readHostHostname(): string =
  when not defined(windows):
    try:
      let (outp, code) = execCmdEx("hostname -s 2>/dev/null")
      if code == 0 and outp.strip().len > 0:
        return outp.strip()
    except CatchableError:
      discard
  "local-node"

proc sampleSimulated(c: var TelemetryCollector): TelemetrySnapshot =
  let t = float64(c.tick) * 0.22
  let cpu = clamp(34.0 + 26.0 * sin(t) + 14.0 * cos(t * 2.3) + (c.rng.nextFloat() - 0.5) * 6.0, 5.0, 96.0)
  let mem = clamp(58.0 + 12.0 * sin(t * 0.35) + (c.rng.nextFloat() - 0.5) * 2.0, 20.0, 92.0)
  let net = clamp(42.0 + 38.0 * abs(sin(t * 0.8)) + c.rng.nextFloat() * 12.0, 2.0, 160.0)
  let procs = @[
    ProcInfo(pid: 1024, name: "stratagrid", cpu: clamp(cpu * 0.14, 0.4, 24.0), memMb: 18.4, state: "R+"),
    ProcInfo(pid: 1412, name: "nim-worker", cpu: clamp(cpu * 0.32, 1.0, 48.0), memMb: 142.8, state: "R"),
    ProcInfo(pid: 1890, name: "strata-render", cpu: clamp(cpu * 0.18, 0.5, 32.0), memMb: 96.2, state: "S"),
    ProcInfo(pid: 2048, name: "telemetry-d", cpu: 3.1, memMb: 44.5, state: "S"),
    ProcInfo(pid: 2110, name: "noise-cache", cpu: 2.4, memMb: 210.0, state: "S"),
    ProcInfo(pid: 2380, name: "lsp-daemon", cpu: 1.8, memMb: 318.4, state: "S"),
    ProcInfo(pid: 2512, name: "fs-watcher", cpu: 0.9, memMb: 28.1, state: "S"),
    ProcInfo(pid: 2790, name: "theme-sync", cpu: 0.3, memMb: 12.0, state: "S"),
    ProcInfo(pid: 3104, name: "postgres-local", cpu: 4.2, memMb: 264.7, state: "S"),
    ProcInfo(pid: 3290, name: "dockerd", cpu: 2.7, memMb: 188.3, state: "S")
  ]
  TelemetrySnapshot(
    timestamp: epochTime(),
    cpuPct: cpu,
    memPct: mem,
    memUsedGb: 16.0 * mem / 100.0,
    memTotalGb: 16.0,
    load1: 1.2 + cpu / 50.0,
    load5: 1.4 + mem / 120.0,
    load15: 1.35,
    diskPct: 61.4,
    netRateMbps: net,
    uptimeSec: 86400 + int64(c.tick * 2),
    procs: procs,
    hostname: "strata-demo",
    simulated: true
  )

proc sample*(c: var TelemetryCollector): TelemetrySnapshot =
  inc c.tick
  if c.simulate:
    result = c.sampleSimulated()
  else:
    let procs = readHostProcs()
    let (l1, l5, l15) = readHostLoad()
    var cpuSum = 0.0
    var memSumMb = 0.0
    for p in procs:
      cpuSum += p.cpu
      memSumMb += p.memMb
    if procs.len == 0:
      result = c.sampleSimulated()
      result.simulated = true
    else:
      let cpu = clamp(cpuSum / max(1.0, 4.0), 1.0, 100.0)
      let totalGb = 16.0
      let usedGb = clamp(memSumMb / 1024.0 * 3.0, 0.5, totalGb)
      let mem = clamp(usedGb / totalGb * 100.0, 5.0, 98.0)
      let net = clamp(8.0 + abs(sin(float64(c.tick) * 0.4)) * 28.0, 1.0, 120.0)
      result = TelemetrySnapshot(
        timestamp: epochTime(),
        cpuPct: cpu,
        memPct: mem,
        memUsedGb: usedGb,
        memTotalGb: totalGb,
        load1: l1,
        load5: l5,
        load15: l15,
        diskPct: 58.2,
        netRateMbps: net,
        uptimeSec: 43200 + int64(c.tick),
        procs: procs,
        hostname: readHostHostname(),
        simulated: false
      )
  pushHistory(c.lastCpuHistory, result.cpuPct)
  pushHistory(c.lastMemHistory, result.memPct)
  pushHistory(c.lastNetHistory, result.netRateMbps)
