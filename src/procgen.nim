## Procedural generation engine for StrataGrid.
## Pure Nim stdlib: SplitMix64 PRNG, 2D fBm with domain warping,
## cellular automata caves, L-system rasterizer, and contour mapping.

import std/[math, strutils, hashes]

type
  Rng* = object
    state*: uint64

  NoiseParams* = object
    seed*: uint64
    octaves*: int
    frequency*: float64
    lacunarity*: float64
    gain*: float64
    warp*: float64
    timeOffset*: float64

  GenMode* = enum
    gmTerrain = "terrain"
    gmCave = "cave"
    gmLSystem = "lsystem"
    gmContours = "contours"

proc hashSeed*(s: string): uint64 =
  ## Deterministically hashes an arbitrary seed string into a 64-bit integer.
  var h: uint64 = 14695981039346656037'u64
  for ch in s:
    h = h xor uint64(ord(ch))
    h = h * 1099511628211'u64
  if h == 0'u64:
    h = uint64(hash(s)) xor 0x9E3779B97F4A7C15'u64
  result = h

proc initRng*(seed: uint64): Rng =
  Rng(state: seed)

proc nextU64*(r: var Rng): uint64 =
  r.state += 0x9E3779B97F4A7C15'u64
  var z = r.state
  z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9'u64
  z = (z xor (z shr 27)) * 0x94D049BB133111EB'u64
  result = z xor (z shr 31)

proc nextFloat*(r: var Rng): float64 =
  ## Returns a float in [0.0, 1.0).
  float64(r.nextU64() shr 11) * (1.0 / 9007199254740992.0)

proc defaultNoiseParams*(seed: uint64 = 0x57A7A91D'u64): NoiseParams =
  NoiseParams(
    seed: seed,
    octaves: 5,
    frequency: 0.065,
    lacunarity: 2.05,
    gain: 0.5,
    warp: 1.35,
    timeOffset: 0.0
  )

proc hash2D(ix, iy: int64, seed: uint64): float64 {.inline.} =
  var z = (uint64(ix) * 0x9E3779B97F4A7C15'u64) xor
          (uint64(iy) * 0xBF58476D1CE4E5B9'u64) xor seed
  z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9'u64
  z = (z xor (z shr 27)) * 0x94D049BB133111EB'u64
  z = z xor (z shr 31)
  float64(z and 0xFFFF'u64) / 65535.0

proc fade(t: float64): float64 {.inline.} =
  t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

proc lerp(a, b, t: float64): float64 {.inline.} =
  a + (b - a) * t

proc valueNoise2D*(x, y: float64, seed: uint64): float64 =
  let ix = int64(floor(x))
  let iy = int64(floor(y))
  let fx = fade(x - float64(ix))
  let fy = fade(y - float64(iy))
  let v00 = hash2D(ix, iy, seed)
  let v10 = hash2D(ix + 1, iy, seed)
  let v01 = hash2D(ix, iy + 1, seed)
  let v11 = hash2D(ix + 1, iy + 1, seed)
  lerp(lerp(v00, v10, fx), lerp(v01, v11, fx), fy)

proc fbm2D*(x, y: float64, p: NoiseParams): float64 =
  var sum = 0.0
  var amp = 1.0
  var norm = 0.0
  var freq = p.frequency
  for oct in 0 ..< max(1, min(p.octaves, 10)):
    let n = valueNoise2D(x * freq, y * freq, p.seed + uint64(oct) * 1315423911'u64)
    sum += n * amp
    norm += amp
    amp *= p.gain
    freq *= p.lacunarity
  if norm > 0.0: sum / norm else: 0.0

proc warpedFbm2D*(x, y: float64, p: NoiseParams): float64 =
  if p.warp <= 0.001:
    return fbm2D(x, y, p)
  let ox = fbm2D(x + 5.2 + p.timeOffset, y + 1.3, p)
  let oy = fbm2D(x + 1.7, y + 9.2 - p.timeOffset, p)
  fbm2D(x + ox * p.warp * 12.0, y + oy * p.warp * 12.0, p)

proc generateField*(width, height: int, p: NoiseParams,
                    energyBias: float64 = 0.0): seq[float64] =
  ## Generates a flattened width*height heightfield in [0.0, 1.0].
  result = newSeq[float64](max(0, width * height))
  if width <= 0 or height <= 0:
    return
  for y in 0 ..< height:
    for x in 0 ..< width:
      let fx = float64(x) + p.timeOffset * 6.0
      let fy = float64(y) + p.timeOffset * 2.5
      let v = warpedFbm2D(fx, fy, p)
      let biased = clamp(v * (0.85 + 0.3 * energyBias) + 0.08 * energyBias, 0.0, 1.0)
      result[y * width + x] = biased

proc generateCave*(width, height: int, seed: uint64,
                   fillProb: float64 = 0.45, steps: int = 4): seq[float64] =
  ## Generates a cellular automata cave map (0.0 = floor, 1.0 = wall).
  result = newSeq[float64](max(0, width * height))
  if width <= 0 or height <= 0:
    return
  var rng = initRng(seed)
  var grid = newSeq[bool](width * height)
  var next = newSeq[bool](width * height)
  for y in 0 ..< height:
    for x in 0 ..< width:
      if x == 0 or y == 0 or x == width - 1 or y == height - 1:
        grid[y * width + x] = true
      else:
        grid[y * width + x] = rng.nextFloat() < fillProb

  for _ in 0 ..< steps:
    for y in 0 ..< height:
      for x in 0 ..< width:
        if x == 0 or y == 0 or x == width - 1 or y == height - 1:
          next[y * width + x] = true
          continue
        var walls = 0
        for dy in -1 .. 1:
          for dx in -1 .. 1:
            if dx == 0 and dy == 0: continue
            if grid[(y + dy) * width + (x + dx)]:
              inc walls
        next[y * width + x] = walls >= 5 or (grid[y * width + x] and walls >= 4)
    swap(grid, next)

  for i in 0 ..< width * height:
    result[i] = if grid[i]: 1.0 else: 0.0

proc generateLSystem*(width, height: int, seed: uint64, iterations: int = 4): seq[float64] =
  ## Generates a procedural L-system botanical/network structure rasterized to [0.0, 1.0].
  result = newSeq[float64](max(0, width * height))
  if width <= 0 or height <= 0:
    return
  var rng = initRng(seed)
  let variant = int(rng.nextU64() mod 3'u64)
  var current = "F"
  let iters = clamp(iterations, 1, 5)
  for _ in 0 ..< iters:
    var nxt = newStringOfCap(current.len * 3)
    for ch in current:
      if ch == 'F':
        case variant
        of 0: nxt.add("F[+F]F[-F]F")
        of 1: nxt.add("FF-[-F+F+F]+[+F-F-F]")
        else: nxt.add("F[+F]F[-F][F]")
      else:
        nxt.add(ch)
    if nxt.len > 12000:
      break
    current = nxt

  let angleStep = case variant
    of 0: 0.45
    of 1: 0.39
    else: 0.50

  type Turtle = object
    x, y, ang: float64
  var stack: seq[Turtle] = @[]
  var t = Turtle(x: float64(width) * 0.5, y: float64(height - 1), ang: -PI / 2.0)
  let stepLen = max(0.7, float64(min(width, height)) / float64(iters * 4 + 2))
  for ch in current:
    case ch
    of 'F':
      let nx = t.x + cos(t.ang) * stepLen
      let ny = t.y + sin(t.ang) * stepLen
      let samples = max(2, int(stepLen * 2.5))
      for s in 0 .. samples:
        let frac = float64(s) / float64(samples)
        let px = int(round(lerp(t.x, nx, frac)))
        let py = int(round(lerp(t.y, ny, frac)))
        if px >= 0 and px < width and py >= 0 and py < height:
          result[py * width + px] = clamp(result[py * width + px] + 0.42, 0.0, 1.0)
      t.x = nx
      t.y = ny
    of '+':
      t.ang += angleStep
    of '-':
      t.ang -= angleStep
    of '[':
      stack.add(t)
    of ']':
      if stack.len > 0:
        t = stack.pop()
    else:
      discard

proc heightToGlyph*(v: float64, mode: GenMode, palette: string): char =
  if palette.len == 0:
    return '#'
  case mode
  of gmContours:
    let band = int(clamp(v, 0.0, 0.999) * 10.0)
    if (band mod 2) == 0: '.'
    elif band >= 8: '^'
    elif band >= 6: '='
    else: '-'
  of gmCave:
    if v >= 0.5: palette[palette.len - 1]
    else: palette[0]
  of gmLSystem:
    if v <= 0.05: ' '
    elif v < 0.45: '.'
    elif v < 0.75: '+'
    else: '#'
  of gmTerrain:
    let idx = clamp(int(v * float64(palette.len - 1)), 0, palette.len - 1)
    palette[idx]

proc exportFieldAscii*(field: seq[float64], width, height: int,
                       mode: GenMode = gmTerrain,
                       palette: string = " .:-=+*#%@"): string =
  result = newStringOfCap(height * (width + 1))
  for y in 0 ..< height:
    for x in 0 ..< width:
      result.add(heightToGlyph(field[y * width + x], mode, palette))
    if y < height - 1:
      result.add('\n')

proc exportFieldJson*(field: seq[float64], width, height: int,
                      seed: uint64, mode: GenMode): string =
  var lines = newSeq[string](height)
  for y in 0 ..< height:
    var row = newSeq[string](width)
    for x in 0 ..< width:
      row[x] = formatFloat(field[y * width + x], ffDecimal, 3)
    lines[y] = "    [" & row.join(", ") & "]"
  result = "{\n" &
    "  \"seed\": " & $seed & ",\n" &
    "  \"mode\": \"" & $mode & "\",\n" &
    "  \"width\": " & $width & ",\n" &
    "  \"height\": " & $height & ",\n" &
    "  \"data\": [\n" & lines.join(",\n") & "\n  ]\n}\n"
