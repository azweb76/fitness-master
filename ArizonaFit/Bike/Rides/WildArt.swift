import SwiftUI

/// Country made up from one number: the season, the colors of sky, rock and leaves, the shape of the mountains,
/// what grows there and how thickly. No two numbers look the same, and the same number always does.
struct WildArt: LandscapeArt {
    private enum Plant: Int {
        case pine, broadleaf, birch, cypress, saguaro, deadwood
    }

    /// Colors that go together. The number picks a set, then shifts it a little.
    private struct Palette {
        let sky: [UInt32], rock: UInt32, leaf: UInt32, leafLight: UInt32, soil: UInt32, trail: UInt32, plants: [Plant]
    }

    private static let palettes: [Palette] = [
        // Alpine summer, autumn hills, high desert, spring valley, heather moor, coast range, red rock, winter forest.
        Palette(sky: [0x2F7FD0, 0x8CC4EE, 0xF3F1DC], rock: 0x6E86A8, leaf: 0x2E6B45, leafLight: 0x6FAE57, soil: 0x6A4A2E, trail: 0xB98A58, plants: [.pine, .pine, .birch]),
        Palette(sky: [0x4C86C6, 0xA9CDE6, 0xFCE6C2], rock: 0x7C7AA0, leaf: 0xB4481F, leafLight: 0xF0A02C, soil: 0x5E3F2A, trail: 0xA9743F, plants: [.broadleaf, .birch, .pine]),
        Palette(sky: [0x3C8FD9, 0xA7D8EE, 0xFFE9BF], rock: 0xB27A5C, leaf: 0x5F7D3A, leafLight: 0x9DB35A, soil: 0x9A623A, trail: 0xE0AE74, plants: [.saguaro, .saguaro, .deadwood]),
        Palette(sky: [0x3FA0E0, 0xB4E2F2, 0xF4FBE4], rock: 0x86A6B4, leaf: 0x4C9A3E, leafLight: 0xA6D65C, soil: 0x5F472C, trail: 0xC29A66, plants: [.broadleaf, .broadleaf, .birch]),
        Palette(sky: [0x6C8FC0, 0xC2CFE2, 0xF3E3E6], rock: 0x7A6E98, leaf: 0x7A4C86, leafLight: 0xC98AC2, soil: 0x4A3A34, trail: 0x9C8264, plants: [.birch, .deadwood, .pine]),
        Palette(sky: [0x2A8CC8, 0x9ADBE8, 0xFFF4D8], rock: 0x5E8F96, leaf: 0x3C6E3C, leafLight: 0x8DB24A, soil: 0x74553A, trail: 0xD2A871, plants: [.cypress, .broadleaf, .cypress]),
        Palette(sky: [0x2C78C8, 0x8FC6EA, 0xFFD9AE], rock: 0xB5533A, leaf: 0x4E6B3C, leafLight: 0x8FA052, soil: 0x8C3F26, trail: 0xD98455, plants: [.deadwood, .pine, .saguaro]),
        Palette(sky: [0x6FA3CE, 0xC6DFEE, 0xF6F3F0], rock: 0x8FA2BC, leaf: 0x3E5E5C, leafLight: 0xE8F2F6, soil: 0x6E6A70, trail: 0xD9DCE2, plants: [.pine, .pine, .deadwood]),
    ]

    let number: Int
    let trail: TrailStyle
    let spacing: Double
    private let palette: Palette
    private let isSnow: Bool

    init() { self.init(seed: 0) }

    init(seed: UInt64) {
        number = Int(truncatingIfNeeded: seed % 1_000_003)
        let pick = Int(seed % UInt64(Self.palettes.count))
        palette = Self.palettes[pick]
        isSnow = pick == 7
        let soil = Tone(palette.soil), dirt = Tone(palette.trail)
        trail = TrailStyle(edge: dirt.mixed(with: soil, 0.55), surface: dirt, shine: dirt.mixed(with: Tone(0xFFFFFF), 0.35), joints: nil,
                           ground: [soil.mixed(with: Tone(palette.leaf), 0.35), soil, soil.mixed(with: Tone(0), 0.35), soil.mixed(with: Tone(0), 0.55)],
                           water: [], glint: Tone(0xFFFFFF), isSnow: isSnow)
        spacing = 1.5 + 1.6 * GameArt.noise(Int(truncatingIfNeeded: seed % 1_000_003), 2001)
    }

    /// The country's own dice: `salt` says which one.
    private func dice(_ salt: Int) -> Double { GameArt.noise(number, salt) }

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.12) - unit * 0.6
        let warm = Tone(0xFFB27A), cool = Tone(0x86A8FF), tint = (dice(2010) - 0.5) * 0.36
        let sky = palette.sky.map { Tone($0).mixed(with: tint > 0 ? warm : cool, abs(tint)) }
        GameArt.fill(context, view.size, bottom: base, tones: sky)
        let sun = p(view.width * (0.15 + 0.7 * dice(2011)), base - unit * (8 + 5 * dice(2012)))
        if !view.isNight {
            GameArt.glow(context, sun, unit * 6, Tone(0xFFF4CC), 0.85)
            GameArt.disc(context, sun, unit * 0.8, Tone(0xFFFCEA).color)
        }
        GameArt.clouds(context, view.size, from: base - unit * 14, to: base - unit * 7, count: 2 + Int(dice(2013) * 6), width: unit * (4 + 4 * dice(2014)),
                       offset: view.scroll(0.03) + view.time * 5, tone: Tone(0xFFFFFF), opacity: 0.9, salt: 2015 + number % 50)
        // Mountains, each layer nearer, darker and greener than the last.
        let layers = 3 + Int(dice(2020) * 2), haze = sky[2]
        for layer in 0..<layers {
            let near = Double(layer) / Double(layers), depth = 0.04 + 0.2 * near, sharp = max(dice(2021) - near * 0.5, 0)
            let tall = unit * (6.5 - 4.2 * near) * (0.65 + 0.7 * dice(2022 + layer)), foot = base - unit * (0.9 - 0.9 * near)
            let outline = GameArt.ridge(view.size, base: foot, height: tall, step: unit * (5.5 - 1.6 * near), offset: view.scroll(depth), salt: 2030 + number % 997 + layer * 7, sharpness: sharp)
            let tone = Tone(palette.rock).mixed(with: Tone(palette.leaf), near * 0.75)
            GameArt.fillRidge(context, outline, bottom: view.ground + unit * 2, top: tone.mixed(with: haze, 0.55 - 0.45 * near), foot: tone.mixed(with: haze, 0.8 - 0.4 * near))
            if layer == 0, sharp > 0.45, !palette.plants.contains(.saguaro) { snowcaps(context, outline, unit) }
        }
        if dice(2040) < 0.4, !view.isShort { lake(context, view, base: base) }
        birds(context, view, base: base)
        forest(context, view, base: base)
        GameArt.fill(context, view.size, top: base + unit * 0.15, tones: [Tone(palette.leaf).mixed(with: Tone(palette.leafLight), 0.35), Tone(palette.leaf)])
    }

    /// Snow on whatever stands well above the rest.
    private func snowcaps(_ context: GraphicsContext, _ outline: [CGPoint], _ unit: Double) {
        let top = outline.map(\.y).min() ?? 0, line = Double(top) + unit * 1.7
        var caps = Path()
        for (a, b) in zip(outline, outline.dropFirst()) where Double(max(a.y, b.y)) < line {
            caps.addPath(GameArt.polygon([a, b, CGPoint(x: b.x, y: b.y + (line - b.y) * 0.55), CGPoint(x: a.x, y: a.y + (line - a.y) * 0.75)]))
        }
        context.fill(caps, with: .color(Tone(0xFFFFFF).color(0.8)))
    }

    private func lake(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let unit = view.unit, water = CGRect(x: 0, y: base - unit * 1.1, width: view.width, height: unit * 1.4)
        let sky = palette.sky.map(Tone.init)
        context.fill(Path(water), with: .linearGradient(Gradient(colors: [sky[1].color, sky[0].mixed(with: Tone(palette.leaf), 0.3).color]),
                                                        startPoint: CGPoint(x: 0, y: water.minY), endPoint: CGPoint(x: 0, y: water.maxY)))
        var glints = Path()
        GameArt.row(view.scroll(0.2) + view.time * 4, slot: unit * 2.1, width: view.width) { index, x in
            glints.addPath(GameArt.ellipse(CGPoint(x: x + unit * GameArt.noise(index, 2043), y: water.minY + unit * (0.15 + 0.9 * GameArt.noise(index, 2044))), unit * 1.1, unit * 0.05))
        }
        context.fill(glints, with: .color(.white.opacity(0.6)))
    }

    private func birds(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        guard !view.isNight else { return }
        var wings = Path()
        for index in 0..<Int(dice(2045) * 6) {
            let unit = view.unit, x = (view.width * GameArt.noise(index, 2046 + number % 31) - view.scroll(0.05) - view.time * 14).wrapped(view.width * 1.2) - view.width * 0.1
            let y = base - unit * (7 + 4 * GameArt.noise(index, 2047)), flap = sin(view.time * 7 + Double(index) * 2) * unit * 0.14
            wings.move(to: CGPoint(x: x - unit * 0.32, y: y - flap))
            wings.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - unit * 0.14, y: y - unit * 0.16))
            wings.addQuadCurve(to: CGPoint(x: x + unit * 0.32, y: y - flap), control: CGPoint(x: x + unit * 0.14, y: y - unit * 0.16))
        }
        context.stroke(wings, with: .color(Tone(0x2B3040).color(0.7)), style: StrokeStyle(lineWidth: view.unit * 0.06, lineCap: .round))
    }

    /// Two rows of trees between the mountains and the trail.
    private func forest(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let unit = view.unit, crowd = 0.35 + 0.6 * dice(2050)
        for row in 0..<2 {
            let near = Double(row), depth = 0.32 + 0.22 * near, slot = unit * (1.25 + 0.5 * near)
            let shade = 0.5 - 0.28 * near
            GameArt.row(view.scroll(depth), slot: slot, width: view.width) { index, x in
                guard GameArt.noise(index, 2051 + row) < crowd else { return }
                let foot = CGPoint(x: x + slot * GameArt.noise(index, 2053), y: base + unit * (0.05 + 0.25 * near))
                plant(context, kind(index, 2055 + row), foot: foot, height: unit * (1.5 + near * 0.8) * (0.7 + 0.7 * GameArt.noise(index, 2057)), index: index, haze: shade, time: 0)
            }
        }
    }

    private func kind(_ index: Int, _ salt: Int) -> Plant { palette.plants[Int(GameArt.noise(index, salt) * 2.999)] }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let unit = view.unit, n = { GameArt.noise(index, 2070 + $0) }
        switch n(0) {
        case ..<0.34:
            plant(context, kind(index, 2075), foot: foot, height: unit * (3 + 3.6 * n(1)), index: index, haze: 0, time: view.time)
        case ..<0.5: rock(context, foot: foot, size: unit * (0.5 + 1.1 * n(2)), index: index)
        case ..<0.68: bush(context, foot: foot, size: unit * (0.5 + 0.5 * n(3)), index: index)
        case ..<0.86: flowers(context, foot: foot, unit: unit, index: index, time: view.time)
        case ..<0.9:
            // A fallen log.
            let long = unit * (1.2 + n(4))
            GameArt.line(context, [CGPoint(x: foot.x, y: foot.y - unit * 0.18), CGPoint(x: foot.x + long, y: foot.y - unit * 0.24)], Tone(0x5B3E28).color, unit * 0.36)
            GameArt.disc(context, CGPoint(x: foot.x + long, y: foot.y - unit * 0.24), unit * 0.17, Tone(0xC79A67).color)
        default: break
        }
    }

    private func plant(_ context: GraphicsContext, _ plant: Plant, foot: CGPoint, height h: Double, index: Int, haze: Double, time: Double) {
        let p = GameArt.point, sky = Tone(palette.sky[2]), sway = time == 0 ? 0 : sin(time * 1.1 + Double(index)) * h * 0.008
        let leaf = Tone(palette.leaf).mixed(with: Tone(palette.leafLight), 0.3 * GameArt.noise(index, 2080)).mixed(with: sky, haze)
        let light = Tone(palette.leafLight).mixed(with: leaf, 0.25).mixed(with: sky, haze), bark = Tone(0x5B4230).mixed(with: sky, haze)
        switch plant {
        case .pine:
            GameArt.line(context, [foot, p(foot.x, foot.y - h * 0.4)], bark.color, h * 0.05)
            for tier in 0..<4 {
                let t = Double(tier) / 4, y = foot.y - h * (0.16 + 0.62 * t), half = h * (0.25 - 0.17 * t), tall = h * 0.34
                let shape = GameArt.polygon([p(foot.x - half + sway * t, y), p(foot.x + sway, y - tall), p(foot.x + half + sway * t, y)])
                context.fill(shape, with: .color(leaf.color))
                context.fill(GameArt.polygon([p(foot.x - half + sway * t, y), p(foot.x + sway, y - tall), p(foot.x - half * 0.1, y)]), with: .color(light.color(isSnow ? 0.95 : 0.55)))
            }
        case .broadleaf:
            GameArt.line(context, [foot, p(foot.x + sway, foot.y - h * 0.55)], bark.color, h * 0.07)
            for (dx, dy, r) in [(-0.17, 0.56, 0.19), (0.18, 0.58, 0.18), (0.0, 0.76, 0.22), (0.02, 0.55, 0.2)] { GameArt.disc(context, p(foot.x + dx * h + sway, foot.y - dy * h), r * h, leaf.color) }
            for (dx, dy, r) in [(-0.2, 0.62, 0.11), (-0.05, 0.83, 0.12), (0.13, 0.65, 0.09)] { GameArt.disc(context, p(foot.x + dx * h + sway, foot.y - dy * h), r * h, light.color) }
        case .birch:
            let top = p(foot.x + sway, foot.y - h * 0.8)
            GameArt.line(context, [foot, top], Tone(0xEDE8DC).mixed(with: sky, haze).color, h * 0.035)
            if haze == 0 { for mark in 1..<6 { GameArt.line(context, [p(foot.x - h * 0.012, foot.y - h * 0.12 * Double(mark)), p(foot.x + h * 0.008, foot.y - h * 0.12 * Double(mark))], Tone(0x3A3632).color, h * 0.01) } }
            for blob in 0..<6 {
                let a = GameArt.noise(index * 7 + blob, 2083)
                context.fill(GameArt.ellipse(p(top.x + (a - 0.5) * h * 0.26, foot.y - h * (0.46 + 0.09 * Double(blob))), h * (0.24 - 0.022 * Double(blob)), h * 0.17), with: .color((blob % 2 == 0 ? leaf : light).color(0.92)))
            }
        case .cypress:
            let shape = Path { path in
                path.move(to: p(foot.x + sway * 2, foot.y - h))
                path.addQuadCurve(to: p(foot.x, foot.y - h * 0.04), control: p(foot.x + h * 0.2, foot.y - h * 0.3))
                path.addQuadCurve(to: p(foot.x + sway * 2, foot.y - h), control: p(foot.x - h * 0.2, foot.y - h * 0.3))
            }
            context.fill(shape, with: .linearGradient(Gradient(colors: [light.color, leaf.color, leaf.mixed(with: Tone(0), 0.3).color]), startPoint: p(foot.x - h * 0.1, 0), endPoint: p(foot.x + h * 0.1, 0)))
        case .saguaro:
            let tall = h * 0.72, wide = h * 0.1
            GameArt.line(context, [foot, p(foot.x, foot.y - tall)], leaf.color, wide)
            for (side, up) in [(-1.0, 0.3 + 0.15 * GameArt.noise(index, 2085)), (1.0, 0.42 + 0.12 * GameArt.noise(index, 2086))] where GameArt.noise(index, side < 0 ? 2087 : 2088) < 0.75 {
                let elbow = p(foot.x + side * h * 0.17, foot.y - tall * up)
                GameArt.line(context, [p(foot.x, elbow.y), elbow, p(elbow.x, elbow.y - h * 0.22)], leaf.color, wide * 0.7)
            }
            GameArt.line(context, [p(foot.x - wide * 0.2, foot.y - h * 0.05), p(foot.x - wide * 0.2, foot.y - tall)], light.color(0.6), wide * 0.14)
        case .deadwood:
            let tone = Tone(0x8A7A6C).mixed(with: sky, haze).color, top = p(foot.x + h * 0.06, foot.y - h * 0.62)
            GameArt.line(context, [foot, top], tone, h * 0.05)
            for (up, dx, dy) in [(0.3, -0.18, 0.16), (0.42, 0.17, 0.14), (0.52, -0.1, 0.13)] {
                let joint = p(foot.x + h * 0.06 * up / 0.62, foot.y - h * up)
                GameArt.line(context, [joint, p(joint.x + dx * h, joint.y - dy * h)], tone, h * 0.022)
            }
        }
    }

    private func rock(_ context: GraphicsContext, foot: CGPoint, size s: Double, index: Int) {
        let p = GameArt.point, n = { GameArt.noise(index, 2090 + $0) }, tone = Tone(palette.rock).mixed(with: Tone(palette.soil), 0.3)
        let outline = [p(foot.x - s * 0.8, foot.y + s * 0.1), p(foot.x - s * (0.55 + 0.2 * n(0)), foot.y - s * (0.45 + 0.3 * n(1))), p(foot.x - s * 0.05, foot.y - s * (0.75 + 0.35 * n(2))),
                       p(foot.x + s * 0.5, foot.y - s * (0.5 + 0.3 * n(3))), p(foot.x + s * 0.85, foot.y + s * 0.1)]
        context.fill(GameArt.polygon(outline), with: .color(tone.mixed(with: Tone(0), 0.18).color))
        context.fill(GameArt.polygon([outline[0], outline[1], outline[2], p(foot.x - s * 0.1, foot.y - s * 0.2)]), with: .color(tone.mixed(with: Tone(0xFFFFFF), 0.25).color))
        if isSnow { GameArt.line(context, [outline[1], outline[2], outline[3]], .white, s * 0.14) }
    }

    private func bush(_ context: GraphicsContext, foot: CGPoint, size s: Double, index: Int) {
        for blob in 0..<4 {
            let x = foot.x + (Double(blob) - 1.5) * s * 0.42, r = s * (0.34 + 0.16 * GameArt.noise(index * 5 + blob, 2095))
            GameArt.disc(context, CGPoint(x: x, y: foot.y - r * 0.8), r, (blob % 2 == 0 ? Tone(palette.leaf) : Tone(palette.leaf).mixed(with: Tone(palette.leafLight), 0.55)).color)
        }
    }

    private func flowers(_ context: GraphicsContext, foot: CGPoint, unit: Double, index: Int, time: Double) {
        let petals = [Tone(0xFFD23E), Tone(0xFF7FA8), Tone(0xFFFFFF), Tone(0x9A7BFF), Tone(0xFF7A3C)][Int(dice(2100 + index % 3) * 4.99)]
        for stem in 0..<6 {
            let a = GameArt.noise(index * 7 + stem, 2104), x = foot.x + (Double(stem) - 2.5) * unit * 0.24, h = unit * (0.35 + 0.45 * a)
            let head = CGPoint(x: x + sin(time * 1.6 + Double(stem + index)) * unit * 0.05 + (a - 0.5) * unit * 0.2, y: foot.y - h)
            GameArt.line(context, [CGPoint(x: x, y: foot.y), head], Tone(palette.leafLight).mixed(with: Tone(palette.leaf), 0.4).color, unit * 0.05)
            if !isSnow, a > 0.3 { GameArt.disc(context, head, unit * 0.09, petals.color) }
        }
    }

    /// Stones and roots in the bank under the trail.
    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let unit = view.unit, stone = Tone(palette.rock).mixed(with: Tone(palette.soil), 0.45)
        GameArt.row(view.scroll(1), slot: unit * 1.7, width: view.width) { index, x in
            let n = { GameArt.noise(index, 2110 + $0) }, spot = x + unit * n(0), surface = view.screen(view.from + 1.5 + spot / unit).y
            if n(1) < 0.7 {
                context.fill(GameArt.ellipse(CGPoint(x: spot, y: surface + unit * (1.3 + 5.5 * n(2))), unit * (0.35 + 0.7 * n(3)), unit * (0.25 + 0.35 * n(4))), with: .color(stone.color(0.75)))
            } else {
                var root = Path()
                root.move(to: CGPoint(x: spot, y: surface + unit * 0.5))
                root.addCurve(to: CGPoint(x: spot + unit * (n(2) - 0.5) * 2, y: surface + unit * (1.4 + n(3))), control1: CGPoint(x: spot + unit * 0.4, y: surface + unit * 0.9), control2: CGPoint(x: spot - unit * 0.4, y: surface + unit * 1.1))
                context.stroke(root, with: .color(Tone(0x3C2A1C).color(0.7)), style: StrokeStyle(lineWidth: unit * 0.09, lineCap: .round))
            }
        }
    }

    /// Tall grass going by close to you.
    func front(_ context: GraphicsContext, _ view: TrailView) {
        guard !view.isShort else { return }
        let unit = view.unit
        var blades = Path()
        GameArt.row(view.scroll(1.35), slot: unit * 0.9, width: view.width) { index, x in
            guard GameArt.noise(index, 2120) < 0.6 else { return }
            for blade in 0..<3 {
                let foot = CGPoint(x: x + unit * 0.2 * Double(blade), y: view.height + unit * 0.2), tall = unit * (0.8 + 1.1 * GameArt.noise(index * 3 + blade, 2121))
                blades.move(to: foot)
                blades.addQuadCurve(to: CGPoint(x: foot.x + unit * (GameArt.noise(index * 3 + blade, 2122) - 0.4) * 0.9, y: foot.y - tall), control: CGPoint(x: foot.x, y: foot.y - tall * 0.7))
            }
        }
        context.stroke(blades, with: .color(Tone(palette.leaf).mixed(with: Tone(0), 0.45).color(0.9)), style: StrokeStyle(lineWidth: unit * 0.1, lineCap: .round))
    }

    /// Nothing chases you on a ride.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {}
}
