## Theme engine for StrataGrid.
## Supports built-in themes, deterministic procedural HSL themes from any seed,
## and loading custom JSON theme packs from ~/.config/stratagrid/themes/.

import std/[math, json, os, strutils]
import procgen

type
  Rgb* = object
    r*, g*, b*: uint8

  Theme* = object
    name*: string
    glyphs*: string
    bg*: Rgb
    panelBg*: Rgb
    fg*: Rgb
    muted*: Rgb
    accent*: Rgb
    accentAlt*: Rgb
    ok*: Rgb
    warn*: Rgb
    crit*: Rgb
    gradient*: array[5, Rgb]

proc rgb*(r, g, b: int): Rgb =
  Rgb(r: uint8(clamp(r, 0, 255)), g: uint8(clamp(g, 0, 255)), b: uint8(clamp(b, 0, 255)))

proc hslToRgb*(h, s, l: float64): Rgb =
  let hue = h - floor(h)
  let sat = clamp(s, 0.0, 1.0)
  let lig = clamp(l, 0.0, 1.0)
  if sat == 0.0:
    let v = uint8(round(lig * 255.0))
    return Rgb(r: v, g: v, b: v)
  let q = if lig < 0.5: lig * (1.0 + sat) else: lig + sat - lig * sat
  let p = 2.0 * lig - q
  proc hue2rgb(p, q, t0: float64): float64 =
    var t = t0
    if t < 0.0: t += 1.0
    if t > 1.0: t -= 1.0
    if t < 1.0/6.0: return p + (q - p) * 6.0 * t
    if t < 1.0/2.0: return q
    if t < 2.0/3.0: return p + (q - p) * (2.0/3.0 - t) * 6.0
    return p
  Rgb(
    r: uint8(round(hue2rgb(p, q, hue + 1.0/3.0) * 255.0)),
    g: uint8(round(hue2rgb(p, q, hue) * 255.0)),
    b: uint8(round(hue2rgb(p, q, hue - 1.0/3.0) * 255.0))
  )

proc builtInThemes*(): seq[Theme] =
  @[
    Theme(
      name: "Obsidian Strata",
      glyphs: " .:-=+*#%@",
      bg: rgb(11, 15, 22),
      panelBg: rgb(17, 23, 33),
      fg: rgb(224, 232, 244),
      muted: rgb(118, 134, 156),
      accent: rgb(88, 196, 221),
      accentAlt: rgb(156, 128, 245),
      ok: rgb(92, 214, 146),
      warn: rgb(245, 194, 88),
      crit: rgb(242, 100, 100),
      gradient: [
        rgb(24, 42, 68),
        rgb(38, 86, 122),
        rgb(56, 148, 168),
        rgb(122, 206, 178),
        rgb(238, 228, 168)
      ]
    ),
    Theme(
      name: "Basalt Amber",
      glyphs: " .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$",
      bg: rgb(16, 13, 12),
      panelBg: rgb(26, 21, 18),
      fg: rgb(242, 230, 214),
      muted: rgb(146, 126, 110),
      accent: rgb(242, 158, 76),
      accentAlt: rgb(232, 92, 82),
      ok: rgb(146, 204, 112),
      warn: rgb(248, 208, 96),
      crit: rgb(235, 76, 76),
      gradient: [
        rgb(48, 32, 26),
        rgb(96, 54, 34),
        rgb(164, 88, 42),
        rgb(228, 146, 62),
        rgb(252, 224, 146)
      ]
    ),
    Theme(
      name: "Moss & Slate",
      glyphs: " .,:;i1tfLCG08@",
      bg: rgb(12, 18, 16),
      panelBg: rgb(18, 28, 24),
      fg: rgb(222, 238, 228),
      muted: rgb(116, 144, 130),
      accent: rgb(104, 218, 156),
      accentAlt: rgb(88, 188, 204),
      ok: rgb(112, 224, 148),
      warn: rgb(232, 202, 92),
      crit: rgb(232, 104, 96),
      gradient: [
        rgb(22, 46, 38),
        rgb(38, 86, 64),
        rgb(66, 136, 94),
        rgb(122, 194, 122),
        rgb(214, 236, 164)
      ]
    ),
    Theme(
      name: "Polar Blueprint",
      glyphs: " .:-=+*#%@",
      bg: rgb(10, 16, 32),
      panelBg: rgb(16, 26, 52),
      fg: rgb(230, 242, 255),
      muted: rgb(122, 148, 192),
      accent: rgb(118, 214, 255),
      accentAlt: rgb(182, 164, 255),
      ok: rgb(106, 228, 182),
      warn: rgb(252, 206, 112),
      crit: rgb(255, 112, 138),
      gradient: [
        rgb(24, 48, 92),
        rgb(42, 92, 156),
        rgb(66, 148, 208),
        rgb(128, 206, 238),
        rgb(226, 244, 255)
      ]
    )
  ]

proc generateProceduralTheme*(seed: uint64, label: string = ""): Theme =
  ## Generates a harmonious dark-mode terminal theme from a 64-bit seed.
  var rng = initRng(seed)
  let baseHue = rng.nextFloat()
  const golden = 0.618033988749895
  let name = if label.len > 0: label else: "Seed-" & toHex(seed and 0xFFFF'u64, 4)
  Theme(
    name: name,
    glyphs: " .:-=+*#%@",
    bg: hslToRgb(baseHue, 0.25, 0.06),
    panelBg: hslToRgb(baseHue, 0.24, 0.10),
    fg: hslToRgb(baseHue, 0.14, 0.90),
    muted: hslToRgb(baseHue, 0.15, 0.54),
    accent: hslToRgb(baseHue + 0.08, 0.72, 0.64),
    accentAlt: hslToRgb(baseHue + golden, 0.68, 0.68),
    ok: rgb(98, 218, 148),
    warn: rgb(245, 196, 92),
    crit: rgb(242, 102, 108),
    gradient: [
      hslToRgb(baseHue, 0.45, 0.18),
      hslToRgb(baseHue + 0.04, 0.52, 0.30),
      hslToRgb(baseHue + 0.09, 0.58, 0.44),
      hslToRgb(baseHue + 0.14, 0.62, 0.60),
      hslToRgb(baseHue + 0.20, 0.68, 0.78)
    ]
  )

proc fgAnsi*(c: Rgb): string {.inline.} =
  "\e[38;2;" & $c.r & ";" & $c.g & ";" & $c.b & "m"

proc bgAnsi*(c: Rgb): string {.inline.} =
  "\e[48;2;" & $c.r & ";" & $c.g & ";" & $c.b & "m"

proc sampleGradient*(t: Theme, v: float64): Rgb =
  let x = clamp(v, 0.0, 1.0) * 4.0
  let idx = clamp(int(floor(x)), 0, 3)
  let frac = x - float64(idx)
  let a = t.gradient[idx]
  let b = t.gradient[idx + 1]
  Rgb(
    r: uint8(clamp(int(round(float64(a.r) + (float64(b.r) - float64(a.r)) * frac)), 0, 255)),
    g: uint8(clamp(int(round(float64(a.g) + (float64(b.g) - float64(a.g)) * frac)), 0, 255)),
    b: uint8(clamp(int(round(float64(a.b) + (float64(b.b) - float64(a.b)) * frac)), 0, 255))
  )

proc loadCustomThemes*(dirPath: string): seq[Theme] =
  result = @[]
  if not dirExists(dirPath):
    return
  for kind, path in walkDir(dirPath):
    if kind != pcFile or not path.endsWith(".json"):
      continue
    try:
      let node = parseFile(path)
      let name = node.getOrDefault("name").getStr(splitFile(path).name)
      let seedStr = node.getOrDefault("seed").getStr(name)
      var th = generateProceduralTheme(hashSeed(seedStr), name)
      if node.hasKey("glyphs"):
        let g = node["glyphs"].getStr()
        if g.len >= 4: th.glyphs = g
      result.add(th)
    except CatchableError:
      discard
