import SwiftUI

// The canyon, the city at night, and the caves.

/// A narrow gorge at dusk: banded walls to the top of the screen, stone arches and a ribbon of sky.
struct CanyonArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0xF2A07A), surface: Tone(0xA85A4E), shine: Tone(0xFFD0A8), joints: nil,
                           ground: [Tone(0xE8785A), Tone(0xB84A52), Tone(0x7A2F52), Tone(0x43204A)],
                           water: [Tone(0xF2B79A), Tone(0x9C7FA8), Tone(0x4F5F9C), Tone(0x25346B)], glint: Tone(0xFFE3C4))
    let spacing = 3.6

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.15)
        GameArt.fill(context, view.size, tones: [Tone(0x2A2560), Tone(0x6B3F8E), Tone(0xD9608A), Tone(0xFFA86B), Tone(0xFFD9A0)])
        GameArt.stars(context, view.size, bottom: view.height * 0.3, time: view.time, opacity: 0.7)
        GameArt.glow(context, p(view.width * 0.6, base - unit * 2.5), unit * 6, Tone(0xFFE0A8), 0.9)

        // Far walls close in from both sides, so the sky is a gap that wanders.
        let gap = view.width * (0.6 + 0.08 * sin(view.distance / 130))
        cliff(context, view, edge: gap - unit * 2.4, side: -1, base: base, tones: [Tone(0xB4557E), Tone(0xF0917A)], depth: 0.05, salt: 801)
        cliff(context, view, edge: gap + unit * 2.6, side: 1, base: base, tones: [Tone(0xA84B7C), Tone(0xEE8A78)], depth: 0.05, salt: 811)
        waterfall(context, view, x: gap + unit * 4.2, top: base - unit * 8.5, base: base)
        cliff(context, view, edge: gap - unit * 4.6, side: -1, base: base, tones: [Tone(0x7F3468), Tone(0xD2625F)], depth: 0.12, salt: 821)
        cliff(context, view, edge: gap + unit * 6, side: 1, base: base, tones: [Tone(0x722F66), Tone(0xC9585F)], depth: 0.12, salt: 831)
        spires(context, view, base: base + unit * 0.4)
        // Stone arches you ride toward and past.
        GameArt.row(view.scroll(0.5), slot: unit * 17, width: view.width) { index, x in
            arch(context, foot: p(x + unit * (4 + 5 * GameArt.noise(index, 841)), base + unit * 0.7), s: unit * (1 + 0.25 * GameArt.noise(index, 842)))
        }
        GameArt.fill(context, view.size, top: base + unit * 0.3, tones: [Tone(0xB84A52), Tone(0x7A2F52)])
    }

    /// A wall that reaches past the top of the screen, stepped and banded.
    private func cliff(_ context: GraphicsContext, _ view: TrailView, edge: Double, side: Double, base: Double, tones: [Tone], depth: Double, salt: Int) {
        let p = GameArt.point, unit = view.unit, shift = Int(view.scroll(depth) / (unit * 1.4)), slide = view.scroll(depth) / (unit * 1.4) - Double(shift)
        let outer = side < 0 ? -unit * 3 : view.width + unit * 3
        var points = [p(outer, -10)]
        let steps = 11
        for step in 0...steps {
            let t = Double(step) / Double(steps), y = -10 + (base + 10) * t
            let jag = (GameArt.noise(step + shift, salt) * (1 - slide) + GameArt.noise(step + shift + 1, salt) * slide - 0.5) * unit * 1.5
            let x = edge - side * (unit * 1.5 * t * t) + jag
            points.append(p(x, y))
            if step < steps { points.append(p(x - side * unit * 0.25, y + (base / Double(steps)) * 0.72)) }
        }
        points.append(p(outer, base))
        let shape = GameArt.polygon(points)
        context.fill(shape, with: .linearGradient(Gradient(colors: tones.map(\.color)), startPoint: p(0, 0), endPoint: p(0, base)))
        var inside = context
        inside.clip(to: shape)
        for band in 0..<13 {
            let y = base * (Double(band) + 0.5) / 13, thick = unit * (0.12 + 0.3 * GameArt.noise(band, salt + 3))
            inside.stroke(Path { path in
                path.move(to: p(-unit * 3, y))
                path.addCurve(to: p(view.width + unit * 3, y + unit * 0.3), control1: p(view.width * 0.3, y - unit * 0.7), control2: p(view.width * 0.7, y + unit * 0.8))
            }, with: .color((band % 3 == 0 ? Tone(0xFFD0A8) : tones[0].mixed(with: Tone(0x2A1040), 0.35)).color(0.32)), lineWidth: thick)
        }
        // The lit rim beside the gap.
        inside.stroke(Path { $0.addLines(Array(points.dropFirst().dropLast())) }, with: .color(Tone(0xFFE3B0).color(0.4)), style: StrokeStyle(lineWidth: unit * 0.16, lineJoin: .round))
    }

    private func waterfall(_ context: GraphicsContext, _ view: TrailView, x: Double, top: Double, base: Double) {
        let p = GameArt.point, unit = view.unit
        context.fill(GameArt.polygon([p(x - unit * 0.28, top), p(x + unit * 0.28, top), p(x + unit * 0.5, base), p(x - unit * 0.5, base)]),
                     with: .linearGradient(Gradient(colors: [Tone(0xFFE9DC).color(0.95), Tone(0xFFD0CC).color(0.7)]), startPoint: p(0, top), endPoint: p(0, base)))
        for drop in 0..<9 {
            let t = (view.time * 0.7 + Double(drop) / 9).wrapped(1), y = top + (base - top) * t
            GameArt.line(context, [p(x + unit * 0.5 * (GameArt.noise(drop, 845) - 0.5), y), p(x + unit * 0.5 * (GameArt.noise(drop, 845) - 0.5), y + unit * 0.7)], .white.opacity(0.7), unit * 0.07)
        }
        for puff in 0..<6 { GameArt.disc(context, p(x + unit * (Double(puff) - 2.5) * 0.35, base - unit * 0.2 - unit * 0.12 * sin(view.time * 3 + Double(puff))), unit * 0.42, Tone(0xFFE9E0).color(0.5)) }
    }

    private func spires(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.28), slot: unit * 2.3, width: view.width) { index, x in
            guard GameArt.noise(index, 851) < 0.7 else { return }
            let center = x + unit * GameArt.noise(index, 852), tall = unit * (1.6 + 2.6 * GameArt.noise(index, 853)), half = unit * (0.26 + 0.2 * GameArt.noise(index, 854))
            var left: [CGPoint] = [], right: [CGPoint] = []
            for knob in 0...7 {
                let t = Double(knob) / 7, wide = half * (knob % 2 == 0 ? 1.2 : 0.72) * (0.65 + 0.6 * t), y = base - tall * (1 - t)
                left.append(p(center - wide, y))
                right.insert(p(center + wide, y), at: 0)
            }
            context.fill(GameArt.polygon(left + right), with: .linearGradient(Gradient(colors: [Tone(0xF59A76).color, Tone(0x9C3E5C).color]), startPoint: p(center - half, 0), endPoint: p(center + half, 0)))
            GameArt.disc(context, p(center, base - tall - half * 0.4), half * 1.15, Tone(0xE27F68).color)
        }
    }

    func arch(_ context: GraphicsContext, foot: CGPoint, s: Double) {
        let p = GameArt.point
        let shape = Path { path in
            path.move(to: p(foot.x - s * 4.4, foot.y))
            path.addCurve(to: p(foot.x - s * 0.8, foot.y - s * 5.6), control1: p(foot.x - s * 4.2, foot.y - s * 3), control2: p(foot.x - s * 3.4, foot.y - s * 5.4))
            path.addCurve(to: p(foot.x + s * 4.2, foot.y), control1: p(foot.x + s * 2.6, foot.y - s * 5.9), control2: p(foot.x + s * 4.4, foot.y - s * 3.6))
            path.addLine(to: p(foot.x + s * 2.4, foot.y))
            path.addCurve(to: p(foot.x - s * 0.5, foot.y - s * 4), control1: p(foot.x + s * 2.6, foot.y - s * 2.4), control2: p(foot.x + s * 1.6, foot.y - s * 4.1))
            path.addCurve(to: p(foot.x - s * 2.3, foot.y), control1: p(foot.x - s * 2, foot.y - s * 3.8), control2: p(foot.x - s * 2.6, foot.y - s * 2.4))
            path.closeSubpath()
        }
        context.fill(shape, with: .linearGradient(Gradient(colors: [Tone(0xF7A57C).color, Tone(0xC4505A).color, Tone(0x7A2F52).color]), startPoint: p(foot.x - s * 3, foot.y - s * 5.6), endPoint: p(foot.x + s * 2, foot.y)))
        var inside = context
        inside.clip(to: shape)
        for band in 0..<8 {
            let y = foot.y - s * (0.4 + 0.72 * Double(band))
            inside.stroke(Path { path in
                path.move(to: p(foot.x - s * 5, y + s * 0.2))
                path.addQuadCurve(to: p(foot.x + s * 5, y), control: p(foot.x, y - s * 0.8))
            }, with: .color((band % 2 == 0 ? Tone(0xFFD0A8) : Tone(0x6B2348)).color(0.35)), lineWidth: s * 0.16)
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit, n = { GameArt.noise(index, 861 + $0) }
        switch n(0) {
        case ..<0.3:
            // Boulders balanced one on another.
            var y = foot.y + unit * 0.1
            for stone in 0..<4 {
                let wide = unit * (1.35 - 0.28 * Double(stone)), tall = wide * 0.55
                y -= tall * 0.86
                context.fill(GameArt.ellipse(p(foot.x + unit * 0.12 * (GameArt.noise(index * 4 + stone, 866) - 0.5), y + tall * 0.42), wide, tall), with: .linearGradient(Gradient(colors: [Tone(0xF7A57C).color, Tone(0x8E3A5A).color]), startPoint: p(foot.x - wide * 0.4, y), endPoint: p(foot.x + wide * 0.4, y + tall)))
            }
        case ..<0.55:
            // Agave with a tall flower.
            for leaf in 0..<9 {
                let a = Double.pi * (0.06 + 0.88 * Double(leaf) / 8), r = unit * (0.75 + 0.2 * n(1))
                context.fill(GameArt.polygon([p(foot.x - unit * 0.1, foot.y), p(foot.x - cos(a) * r, foot.y - sin(a) * r), p(foot.x + unit * 0.1, foot.y)]), with: .color(Tone(leaf % 2 == 0 ? 0x4F8A86 : 0x6FAE9C).color))
            }
            guard n(2) < 0.5 else { return }
            GameArt.line(context, [foot, p(foot.x, foot.y - unit * 2.9)], Tone(0x8A6A4A).color, unit * 0.09)
            for bloom in 0..<5 {
                let y = foot.y - unit * (1.7 + 0.28 * Double(bloom)), wide = unit * (0.5 - 0.08 * Double(bloom))
                GameArt.line(context, [p(foot.x - wide, y - unit * 0.1), p(foot.x, y), p(foot.x + wide, y - unit * 0.1)], Tone(0xFFC95A).color, unit * 0.13)
            }
        case ..<0.75:
            // A log rail at the edge.
            for post in [-0.9, 0.9] { GameArt.line(context, [p(foot.x + post * unit, foot.y + unit * 0.05), p(foot.x + post * unit, foot.y - unit * 0.95)], Tone(0x6B3A2E).color, unit * 0.17) }
            for rail in [0.42, 0.8] { GameArt.line(context, [p(foot.x - unit * 1.2, foot.y - unit * rail), p(foot.x + unit * 1.2, foot.y - unit * (rail + 0.03))], Tone(0xB06A4A).color, unit * 0.13) }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let unit = view.unit
        guard !view.isRiver else {
            // The walls' colors, broken up in the river.
            GameArt.row(view.scroll(0.6), slot: unit * 2.2, width: view.width) { index, x in
                let y = view.ground + unit * (0.8 + 7 * GameArt.noise(index, 871)), wide = unit * (1.5 + 2 * GameArt.noise(index, 872)) * (0.8 + 0.2 * sin(view.time * 1.5 + Double(index)))
                context.fill(GameArt.ellipse(GameArt.point(x, y), wide, unit * 0.16), with: .color(Tone(index % 2 == 0 ? 0xFFB98A : 0xD9608A).color(0.35)))
            }
            return
        }
        // Swirling layers of sandstone.
        let tones = [Tone(0xFFD9B0), Tone(0x9C3E5C), Tone(0xF7A57C), Tone(0x6B2350), Tone(0xFFB98A), Tone(0x5A2150), Tone(0xD9607A)]
        for (index, tone) in tones.enumerated() {
            let deep = 1.0 + 1.05 * Double(index)
            let swirl = line.enumerated().map { step, spot -> CGPoint in
                let metres = view.from + (view.to - view.from) * Double(step) / Double(max(line.count - 1, 1))
                let wave = 0.5 * sin(metres * 0.42 + Double(index) * 0.5) + 0.24 * sin(metres * 1.05 + Double(index))
                return CGPoint(x: spot.x, y: spot.y + unit * (deep + wave * min(deep * 0.45, 1.2)))
            }
            GameArt.line(context, swirl, tone.color(0.6), unit * (index % 2 == 0 ? 0.42 : 0.2))
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        // Bats leaving the walls at dusk, and drifting sand.
        for index in 0..<6 {
            let x = (GameArt.noise(index, 881) * view.width * 1.4 - view.scroll(0.1) - view.time * 20).wrapped(view.width * 1.4) - view.width * 0.2
            BatArt.draw(context, at: CGPoint(x: x, y: view.ground - unit * (7 + 4 * GameArt.noise(index, 882)) + sin(view.time * 2 + Double(index)) * unit * 0.4), size: unit * 0.4, flap: sin(view.time * 11 + Double(index) * 2), tone: Tone(0x3A1B4A), eyes: false)
        }
        for index in 0..<14 {
            let x = view.width - (GameArt.noise(index, 885) * view.width * 1.3 + view.scroll(1.1) + view.time * 30).wrapped(view.width * 1.3) + view.width * 0.15
            GameArt.line(context, [CGPoint(x: x, y: view.ground - unit * 2.4 * GameArt.noise(index, 886)), CGPoint(x: x + unit * 0.5, y: view.ground - unit * 2.4 * GameArt.noise(index, 886))], Tone(0xFFD9B0).color(0.45), unit * 0.05)
        }
    }

    /// A dust devil, full of grit and tumbleweed.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, foot = p(head.x - unit * 1.3, head.y)
        for coil in 0..<17 {
            let t = Double(coil) / 16, wide = unit * (0.7 + 4.6 * pow(t, 1.35)), y = foot.y - unit * 7.4 * t
            let x = foot.x + sin(view.time * 3 + t * 5) * unit * (0.2 + 0.55 * t) - unit * t * 0.9
            context.fill(GameArt.ellipse(p(x, y), wide, unit * (0.42 + 0.42 * t)), with: .color(Tone(coil % 2 == 0 ? 0xD98A62 : 0xB4625A).color(0.62)))
            let a = view.time * 9 + Double(coil) * 1.1
            context.stroke(Path { path in
                path.move(to: p(x - wide * 0.46, y))
                path.addQuadCurve(to: p(x + wide * 0.46, y), control: p(x + cos(a) * wide * 0.3, y + unit * (0.3 + 0.3 * t)))
            }, with: .color(Tone(0xFFE0BC).color(0.6)), lineWidth: unit * 0.09)
        }
        for grit in 0..<16 {
            let a = view.time * 7 + Double(grit) * 2.4, t = GameArt.noise(grit, 891), wide = unit * (0.7 + 2.6 * t)
            GameArt.disc(context, p(foot.x + cos(a) * wide - unit * t * 0.9, foot.y - unit * 7 * t + sin(a) * unit * 0.2), unit * (0.06 + 0.1 * GameArt.noise(grit, 892)), Tone(0x5A2440).color(0.85))
        }
        for puff in 0..<7 { GameArt.disc(context, p(foot.x + unit * (Double(puff) - 3.2) * 0.5, foot.y - unit * 0.15), unit * (0.35 + 0.1 * sin(view.time * 6 + Double(puff))), Tone(0xEBB08A).color(0.7)) }
    }
}

enum BatArt {
    static func draw(_ context: GraphicsContext, at center: CGPoint, size: Double, flap: Double, tone: Tone, eyes: Bool) {
        let p = { (x: Double, y: Double) in CGPoint(x: center.x + x * size, y: center.y + y * size) }
        for side in [-1.0, 1.0] {
            let lift = -0.75 * flap
            context.fill(Path { path in
                path.move(to: p(side * 0.15, -0.15))
                path.addQuadCurve(to: p(side * 1.7, lift), control: p(side * 0.9, lift - 0.55))
                path.addQuadCurve(to: p(side * 1.05, lift * 0.5 + 0.35), control: p(side * 1.3, lift * 0.5 + 0.05))
                path.addQuadCurve(to: p(side * 0.55, lift * 0.2 + 0.42), control: p(side * 0.8, lift * 0.3 + 0.12))
                path.addQuadCurve(to: p(side * 0.1, 0.35), control: p(side * 0.3, 0.12))
                path.closeSubpath()
            }, with: .color(tone.color))
            context.fill(GameArt.polygon([p(side * 0.05, -0.35), p(side * 0.24, -0.72), p(side * 0.3, -0.25)]), with: .color(tone.color))
        }
        context.fill(GameArt.ellipse(center, size * 0.55, size * 0.85), with: .color(tone.color))
        guard eyes else { return }
        for side in [-1.0, 1.0] { GameArt.disc(context, p(side * 0.12, -0.18), size * 0.08, Tone(0xFFE27A).color) }
    }
}

/// A lantern festival after dark, along a canal of tiled roofs and lit windows.
struct LanternCityArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0x55607F), surface: Tone(0x39415E), shine: Tone(0xFFB45A), joints: 0.7,
                           ground: [Tone(0x3D4663), Tone(0x2C3350), Tone(0x1D2240), Tone(0x10132A)],
                           water: [Tone(0x3A3F74), Tone(0x232A5C), Tone(0x161B45), Tone(0x0B0E2A)], glint: Tone(0xFFC98A))
    let spacing = 4.2

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.1) + unit * 0.3
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x080B24), Tone(0x161A4A), Tone(0x3E2A6E), Tone(0x8A3E78)])
        GameArt.stars(context, view.size, bottom: base * 0.7, time: view.time, opacity: 0.85)
        let moon = p(view.width * 0.8, base - unit * 9.4)
        GameArt.glow(context, moon, unit * 3.6, Tone(0xFFF1C9), 0.6)
        GameArt.disc(context, moon, unit * 1.05, Tone(0xFFF4D6).color)
        for crater in [(-0.3, -0.2, 0.2), (0.25, 0.3, 0.26), (0.35, -0.35, 0.13)] { GameArt.disc(context, p(moon.x + crater.0 * unit, moon.y + crater.1 * unit), crater.2 * unit, Tone(0xEAD7A8).color) }
        fireworks(context, view, base: base)

        towers(context, view, base: base - unit * 0.6, depth: 0.05, size: 0.85, tone: Tone(0x3B2C6A), salt: 901)
        houses(context, view, base: base - unit * 0.2, depth: 0.14, size: 0.8, tones: [Tone(0x3D2F70), Tone(0x47306F), Tone(0x352B66)], salt: 911)
        // Paper lanterns let go into the sky.
        for index in 0..<13 {
            let rise = (view.time * 0.018 + GameArt.noise(index, 921)).wrapped(1), depth = 0.4 + 0.6 * GameArt.noise(index, 922)
            let x = (GameArt.noise(index, 923) * view.width * 1.3 - view.scroll(0.08 * depth)).wrapped(view.width * 1.3) - view.width * 0.15 + sin(view.time * 0.5 + Double(index)) * unit * 0.4
            let center = p(x, base - unit * (2.5 + 11 * rise)), s = unit * 0.5 * depth
            GameArt.glow(context, center, s * 2.6, Tone(0xFFA84A), 0.7)
            context.fill(GameArt.polygon([p(center.x - s * 0.5, center.y - s * 0.7), p(center.x + s * 0.5, center.y - s * 0.7), p(center.x + s * 0.38, center.y + s * 0.5), p(center.x - s * 0.38, center.y + s * 0.5)]),
                         with: .linearGradient(Gradient(colors: [Tone(0xFF9A3A).color, Tone(0xFFE9A6).color]), startPoint: p(0, center.y - s * 0.7), endPoint: p(0, center.y + s * 0.5)))
        }
        houses(context, view, base: base + unit * 0.5, depth: 0.42, size: 1.35, tones: [Tone(0x6A2E5C), Tone(0x2F4A7A), Tone(0x7A3A44), Tone(0x3A3570)], salt: 931)
        strings(context, view, y: base - unit * 6)
        GameArt.fill(context, view.size, top: base + unit * 0.45, tones: [Tone(0x232845), Tone(0x161A33)])
    }

    private func fireworks(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        for shell in 0..<3 {
            let period = 4.6, clock = view.time + Double(shell) * 1.55 + 2, round = Int(clock / period), t = (clock / period).wrapped(1)
            guard t < 0.55 else { continue }
            let grow = 1 - pow(1 - t / 0.55, 3), fade = 1 - t / 0.55, id = round * 3 + shell
            let center = p(view.width * (0.12 + 0.76 * GameArt.noise(id, 941)), base - unit * (7.4 + 2.6 * GameArt.noise(id, 942)))
            let tone = [Tone(0xFF6B8A), Tone(0x7CE0FF), Tone(0xFFD45A), Tone(0x9CF08A)][Int(GameArt.noise(id, 943) * 3.99)]
            GameArt.glow(context, center, unit * 2.4 * grow, tone, 0.45 * fade)
            for ray in 0..<18 {
                let a = Double(ray) * .pi / 9, far = unit * (1.5 + 0.5 * Double(ray % 2)) * grow, near = far * 0.62
                GameArt.line(context, [p(center.x + cos(a) * near, center.y + sin(a) * near + unit * 0.5 * t), p(center.x + cos(a) * far, center.y + sin(a) * far + unit * 0.7 * t)], tone.mixed(with: Tone(0xFFFFFF), 0.3).color(fade), unit * 0.08)
            }
        }
    }

    /// Tiered towers with turned-up eaves.
    private func towers(_ context: GraphicsContext, _ view: TrailView, base: Double, depth: Double, size: Double, tone: Tone, salt: Int) {
        let p = GameArt.point, unit = view.unit * size
        GameArt.row(view.scroll(depth), slot: unit * 5.4, width: view.width) { index, x in
            let center = x + unit * (1.6 + 2 * GameArt.noise(index, salt)), tiers = 3 + Int(GameArt.noise(index, salt + 1) * 3)
            for tier in 0..<tiers {
                let wide = unit * (1.5 - 0.2 * Double(tier)), floor = base - unit * 1.25 * Double(tier)
                context.fill(Path(CGRect(x: center - wide * 0.62, y: floor - unit * 0.95, width: wide * 1.24, height: unit)), with: .color(tone.color))
                for window in [-0.32, 0, 0.32] where GameArt.noise(index * 9 + tier, salt + 2) < 0.8 {
                    context.fill(Path(CGRect(x: center + window * wide - unit * 0.08, y: floor - unit * 0.62, width: unit * 0.16, height: unit * 0.34)), with: .color(Tone(0xFFC46B).color(0.85)))
                }
                roof(context, center: center, y: floor - unit * 0.92, half: wide, tall: unit * 0.42, tone: tone.mixed(with: Tone(0x120A30), 0.35))
            }
            GameArt.line(context, [p(center, base - unit * (1.25 * Double(tiers) + 0.02)), p(center, base - unit * (1.25 * Double(tiers) + 0.75))], tone.color, unit * 0.09)
        }
    }

    func roof(_ context: GraphicsContext, center: Double, y: Double, half: Double, tall: Double, tone: Tone) {
        let p = GameArt.point
        context.fill(Path { path in
            path.move(to: p(center - half * 1.12, y - tall * 0.2))
            path.addQuadCurve(to: p(center - half * 0.45, y - tall), control: p(center - half * 0.7, y + tall * 0.05))
            path.addLine(to: p(center + half * 0.45, y - tall))
            path.addQuadCurve(to: p(center + half * 1.12, y - tall * 0.2), control: p(center + half * 0.7, y + tall * 0.05))
            path.addQuadCurve(to: p(center - half * 1.12, y - tall * 0.2), control: p(center, y + tall * 0.42))
            path.closeSubpath()
        }, with: .color(tone.color))
    }

    private func houses(_ context: GraphicsContext, _ view: TrailView, base: Double, depth: Double, size: Double, tones: [Tone], salt: Int) {
        let p = GameArt.point, unit = view.unit * size
        // Windows share three colors, so each color is one shape: much cheaper than a hundred small ones.
        var lit = Path(), dark = Path(), bars = Path()
        GameArt.row(view.scroll(depth), slot: unit * 2.9, width: view.width) { index, x in
            let floors = 2 + Int(GameArt.noise(index, salt) * 2.2), tall = unit * (1.15 * Double(floors) + 0.3), wide = unit * 2.7
            let tone = tones[((index % tones.count) + tones.count) % tones.count], top = base - tall
            context.fill(Path(CGRect(x: x, y: top, width: wide, height: tall + unit)), with: .linearGradient(Gradient(colors: [tone.color, tone.mixed(with: Tone(0x0B0A20), 0.45).color]), startPoint: p(0, top), endPoint: p(0, base)))
            for floor in 0..<floors {
                let y = base - unit * (1.05 + 1.15 * Double(floor))
                for window in 0..<3 {
                    let isLit = GameArt.noise(index * 31 + floor * 5 + window, salt + 1) < 0.66
                    let pane = CGRect(x: x + unit * (0.3 + 0.78 * Double(window)), y: y, width: unit * 0.52, height: unit * 0.68)
                    guard isLit else { dark.addRect(pane); continue }
                    lit.addPath(Path(roundedRect: pane, cornerRadius: unit * 0.06))
                    guard size > 1 else { continue }
                    bars.move(to: p(pane.midX, pane.minY))
                    bars.addLine(to: p(pane.midX, pane.maxY))
                    bars.move(to: p(pane.minX, pane.midY))
                    bars.addLine(to: p(pane.maxX, pane.midY))
                }
            }
            roof(context, center: x + wide / 2, y: top + unit * 0.12, half: wide * 0.55, tall: unit * 0.75, tone: tone.mixed(with: Tone(0x120A30), 0.5))
            guard size > 1 else { return }
            GameArt.line(context, [p(x + wide / 2 - wide * 0.24, top - unit * 0.6), p(x + wide / 2 + wide * 0.24, top - unit * 0.6)], Tone(0xE0705A).color(0.8), unit * 0.09)
            // Hanging shop lanterns.
            for side in [0.16, 0.84] {
                let spot = p(x + wide * side, base - unit * 0.72)
                GameArt.glow(context, spot, unit * 0.9, Tone(0xFF6B4A), 0.55)
                context.fill(GameArt.ellipse(spot, unit * 0.36, unit * 0.46), with: .color(Tone(0xF0442E).color))
                context.fill(GameArt.ellipse(spot, unit * 0.14, unit * 0.46), with: .color(Tone(0xFFB45A).color(0.9)))
            }
        }
        context.fill(dark, with: .color(Tone(0x1A1838).color))
        context.fill(lit, with: .color(Tone(0xFFCF7A).color))
        context.stroke(bars, with: .color(Tone(0x7A3E2A).color), lineWidth: unit * 0.05)
    }

    /// Strings of lanterns across the street, overhead.
    private func strings(_ context: GraphicsContext, _ view: TrailView, y: Double) {
        let p = GameArt.point, unit = view.unit, slot = unit * 7.5
        GameArt.row(view.scroll(0.7), slot: slot, width: view.width) { index, x in
            let sag = unit * (1 + 0.3 * GameArt.noise(index, 951)), lift = unit * 0.8 * GameArt.noise(index, 952), next = unit * 0.8 * GameArt.noise(index + 1, 952)
            context.stroke(Path { path in
                path.move(to: p(x, y - lift))
                path.addQuadCurve(to: p(x + slot, y - next), control: p(x + slot / 2, y - (lift + next) / 2 + sag * 2))
            }, with: .color(Tone(0x1A1230).color), lineWidth: unit * 0.05)
            for bulb in 1..<7 {
                let t = Double(bulb) / 7, spot = p(x + slot * t, y - lift + (lift - next) * t + sag * 4 * t * (1 - t) + unit * 0.32)
                let tone = [Tone(0xFF5A4A), Tone(0xFFC24A), Tone(0xF07AB8)][((index + bulb) % 3 + 3) % 3]
                GameArt.glow(context, spot, unit * 1.05, tone, 0.5)
                context.fill(GameArt.ellipse(spot, unit * 0.46, unit * 0.54), with: .linearGradient(Gradient(colors: [tone.mixed(with: Tone(0xFFFFFF), 0.5).color, tone.color]), startPoint: p(0, spot.y - unit * 0.1), endPoint: p(0, spot.y + unit * 0.27)))
            }
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 961) {
        case ..<0.4:
            // A stone lamp.
            let top = foot.y - unit * 1.75
            GameArt.line(context, [foot, p(foot.x, top)], Tone(0x7A86A8).color, unit * 0.26)
            GameArt.glow(context, p(foot.x, top - unit * 0.2), unit * 1.8, Tone(0xFFC46B), 0.7)
            context.fill(Path(CGRect(x: foot.x - unit * 0.3, y: top - unit * 0.42, width: unit * 0.6, height: unit * 0.46)), with: .color(Tone(0xFFE3A0).color))
            roof(context, center: foot.x, y: top - unit * 0.38, half: unit * 0.55, tall: unit * 0.36, tone: Tone(0x5A668A))
            GameArt.line(context, [p(foot.x - unit * 0.42, top + unit * 0.08), p(foot.x + unit * 0.42, top + unit * 0.08)], Tone(0x7A86A8).color, unit * 0.13)
        case ..<0.62:
            // A blossom tree.
            let crown = p(foot.x + unit * 0.15, foot.y - unit * 2.35)
            context.stroke(Path { path in
                path.move(to: foot)
                path.addQuadCurve(to: crown, control: p(foot.x - unit * 0.35, foot.y - unit * 1.2))
            }, with: .color(Tone(0x3B2436).color), style: StrokeStyle(lineWidth: unit * 0.24, lineCap: .round))
            for puff in 0..<11 {
                let a = Double(puff) * 2.4, r = unit * (0.25 + 0.95 * GameArt.noise(index * 11 + puff, 962))
                GameArt.disc(context, p(crown.x + cos(a) * r * 1.25, crown.y + sin(a) * r * 0.75), unit * (0.44 + 0.18 * GameArt.noise(puff, 963)), Tone([0xF59AC0, 0xE0709E, 0xFFC4DC][puff % 3]).color(0.95))
            }
        case ..<0.82:
            // A food stall with a striped awning.
            let wide = unit * 2.3, top = foot.y - unit * 1.85
            for side in [0.04, 0.96] { GameArt.line(context, [p(foot.x + wide * (side - 0.5), foot.y), p(foot.x + wide * (side - 0.5), top)], Tone(0x5A3A2E).color, unit * 0.12) }
            GameArt.glow(context, p(foot.x, top + unit * 0.7), unit * 1.6, Tone(0xFFC46B), 0.55)
            context.fill(Path(CGRect(x: foot.x - wide / 2, y: foot.y - unit * 0.8, width: wide, height: unit * 0.8)), with: .color(Tone(0x8E3A3A).color))
            for stripe in 0..<6 {
                let x = foot.x - wide * 0.56 + wide * 1.12 * Double(stripe) / 6
                context.fill(GameArt.polygon([p(x + unit * 0.1, top - unit * 0.35), p(x + wide * 1.12 / 6 - unit * 0.02, top - unit * 0.35), p(x + wide * 1.12 / 6, top + unit * 0.2), p(x, top + unit * 0.2)]), with: .color(stripe % 2 == 0 ? Tone(0xF0442E).color : Tone(0xFFF1D6).color))
            }
            for bowl in 0..<3 { context.fill(GameArt.ellipse(p(foot.x + (Double(bowl) - 1) * unit * 0.62, foot.y - unit * 0.88), unit * 0.4, unit * 0.2), with: .color(Tone(0xFFE9C4).color)) }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Window light stretched across the canal, and floating candles.
            GameArt.row(view.scroll(0.5), slot: unit * 1.5, width: view.width) { index, x in
                let tone = [Tone(0xFFC46B), Tone(0xFF6B4A), Tone(0xF07AB8), Tone(0x7CB8FF)][Int(GameArt.noise(index, 971) * 3.99)]
                for ripple in 0..<5 {
                    let y = view.ground + unit * (0.6 + 1.5 * Double(ripple)), wide = unit * (0.45 + 0.35 * sin(view.time * 2.2 + Double(ripple) * 1.7 + Double(index)))
                    context.fill(GameArt.ellipse(p(x + unit * 0.12 * sin(view.time + Double(ripple)), y), wide, unit * 0.2), with: .color(tone.color(0.5 - 0.08 * Double(ripple))))
                }
            }
            GameArt.row(view.scroll(1.1), slot: unit * 3.8, width: view.width) { index, x in
                let spot = p(x + unit * 2 * GameArt.noise(index, 975), view.ground + unit * (2.2 + 4.5 * GameArt.noise(index, 976)))
                GameArt.glow(context, spot, unit * 1.3, Tone(0xFFB45A), 0.7)
                for petal in 0..<5 { GameArt.line(context, [p(spot.x, spot.y + unit * 0.1), p(spot.x + (Double(petal) - 2) * unit * 0.2, spot.y - unit * (0.2 - 0.04 * abs(Double(petal) - 2)))], Tone(0xFFB7D0).color, unit * 0.18) }
                GameArt.disc(context, p(spot.x, spot.y - unit * 0.2), unit * 0.1, Tone(0xFFF3B8).color)
            }
            return
        }
        // The embankment: dressed stone, with barred arches onto the canal below.
        var joints = Path()
        for course in 0..<8 {
            let deep = 0.9 + 0.95 * Double(course)
            GameArt.row(view.scroll(1), slot: unit * 1.7, width: view.width) { index, x in
                let shift = course % 2 == 0 ? 0 : unit * 0.85, left = x + shift, surface = view.screen(view.from + (left / unit)).y
                let next = view.screen(view.from + (left + unit * 1.7) / unit).y
                joints.move(to: p(left, surface + unit * deep))
                joints.addLine(to: p(left + unit * 1.7, next + unit * deep))
                joints.move(to: p(left, surface + unit * deep))
                joints.addLine(to: p(left, surface + unit * (deep + 0.95)))
            }
        }
        context.stroke(joints, with: .color(Tone(0x0C0F26).color(0.75)), lineWidth: unit * 0.07)
        GameArt.row(view.scroll(1), slot: unit * 10.2, width: view.width) { index, x in
            let center = x + unit * 5, surface = view.screen(view.from + center / unit).y, top = surface + unit * 2.1, half = unit * 1.5
            let mouth = Path { path in
                path.move(to: p(center - half, top + unit * 4))
                path.addLine(to: p(center - half, top + half))
                path.addArc(center: p(center, top + half), radius: half, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                path.addLine(to: p(center + half, top + unit * 4))
                path.closeSubpath()
            }
            context.fill(mouth, with: .linearGradient(Gradient(colors: [Tone(0x090B1E).color, Tone(0x5A3A5E).color, Tone(0xE08A5A).color]), startPoint: p(0, top), endPoint: p(0, top + unit * 4)))
            context.stroke(mouth, with: .color(Tone(0x6B779C).color), lineWidth: unit * 0.24)
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        // Petals on the wind.
        for index in 0..<20 {
            let unit = view.unit, x = view.width * 1.1 - (GameArt.noise(index, 981) * view.width * 1.2 + view.scroll(0.6) + view.time * 14).wrapped(view.width * 1.2)
            let y = (GameArt.noise(index, 982) * view.height * 0.7 + view.time * unit * 0.5).wrapped(view.height * 0.7) + view.height * 0.1
            context.fill(GameArt.ellipse(CGPoint(x: x, y: y + sin(view.time * 2 + Double(index)) * unit * 0.2), unit * 0.2, unit * 0.12), with: .color(Tone(0xFFC4DC).color(0.85)))
        }
    }

    /// A paper festival dragon, weaving through the air.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, mouth = p(head.x - unit * 0.3, head.y - unit * 2.1 + sin(view.time * 4) * unit * 0.25)
        for part in (1...13).reversed() {
            let back = Double(part), x = mouth.x - unit * (0.6 + 0.62 * back), y = mouth.y + sin(view.time * 4 - back * 0.55) * unit * 0.6 - unit * 0.1
            let r = unit * (0.72 - 0.035 * back)
            context.fill(GameArt.polygon([p(x - r * 0.5, y - r * 0.7), p(x - r * 0.1, y - r * 1.65), p(x + r * 0.5, y - r * 0.7)]), with: .color(Tone(0xFFC24A).color))
            GameArt.disc(context, p(x, y), r, Tone(part % 2 == 0 ? 0xE8362E : 0xFF7A3A).color)
            GameArt.disc(context, p(x, y + r * 0.25), r * 0.62, Tone(0xFFD98A).color(0.9))
        }
        GameArt.glow(context, mouth, unit * 2.4, Tone(0xFF9A4A), 0.55)
        context.fill(GameArt.ellipse(p(mouth.x - unit * 0.3, mouth.y), unit * 2, unit * 1.6), with: .color(Tone(0xE8362E).color))
        // Jaw, teeth, whiskers, horns, eyes.
        context.fill(GameArt.polygon([p(mouth.x + unit * 0.2, mouth.y + unit * 0.05), p(mouth.x + unit * 1.25, mouth.y - unit * 0.1), p(mouth.x + unit * 1.1, mouth.y + unit * 0.28), p(mouth.x + unit * 0.3, mouth.y + unit * 0.3)]), with: .color(Tone(0xFF7A3A).color))
        context.fill(GameArt.polygon([p(mouth.x, mouth.y + unit * 0.42), p(mouth.x + unit * 1, mouth.y + unit * 0.62), p(mouth.x + unit * 0.8, mouth.y + unit * 0.88), p(mouth.x - unit * 0.2, mouth.y + unit * 0.75)]), with: .color(Tone(0xFFC24A).color))
        for tooth in 0..<4 { context.fill(GameArt.polygon([p(mouth.x + unit * (0.4 + 0.19 * Double(tooth)), mouth.y + unit * 0.28), p(mouth.x + unit * (0.56 + 0.19 * Double(tooth)), mouth.y + unit * 0.28), p(mouth.x + unit * (0.48 + 0.19 * Double(tooth)), mouth.y + unit * 0.48)]), with: .color(.white)) }
        for horn in [0.0, 0.45] { GameArt.line(context, [p(mouth.x - unit * (0.3 + horn), mouth.y - unit * 0.65), p(mouth.x - unit * (0.75 + horn), mouth.y - unit * 1.35)], Tone(0xFFE3A0).color, unit * 0.17) }
        for whisker in [0.0, 0.3] { context.stroke(Path { path in
            path.move(to: p(mouth.x + unit * 1.1, mouth.y + unit * 0.05))
            path.addQuadCurve(to: p(mouth.x + unit * 0.5, mouth.y - unit * (0.95 + whisker)), control: p(mouth.x + unit * 1.75, mouth.y - unit * (0.6 + whisker)))
        }, with: .color(Tone(0xFFE3A0).color), lineWidth: unit * 0.06) }
        GameArt.disc(context, p(mouth.x + unit * 0.15, mouth.y - unit * 0.32), unit * 0.29, .white)
        GameArt.disc(context, p(mouth.x + unit * 0.23, mouth.y - unit * 0.3), unit * 0.14, Tone(0x14161C).color)
    }
}

/// Underground: crystals and glowing mushrooms, with no sky at all.
struct CavernArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0x5A4A8E), surface: Tone(0x3E3468), shine: Tone(0x9C7CF0), joints: nil,
                           ground: [Tone(0x37305F), Tone(0x272148), Tone(0x1A1633), Tone(0x0D0B1C)],
                           water: [Tone(0x2FE0D0), Tone(0x178C9C), Tone(0x0E4A6B), Tone(0x081F3C)], glint: Tone(0xC4FFF6))
    let spacing = 2.9

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.1) + unit * 0.4
        GameArt.fill(context, view.size, tones: [Tone(0x0B0A1E), Tone(0x171540), Tone(0x24306E), Tone(0x1C5A7E), Tone(0x142A4E)])
        // Light from somewhere deep in the cave.
        GameArt.glow(context, p(view.width * 0.62, base - unit * 4), unit * 7, Tone(0x3FD0E0), 0.6)
        GameArt.glow(context, p(view.width * 0.15, base - unit * 6), unit * 5, Tone(0x8A4AE0), 0.45)

        teeth(context, view, depth: 0.05, reach: 7.5, wide: 1.5, tone: Tone(0x2A3A78), light: Tone(0x3E5A9C), salt: 1001)
        columns(context, view, base: base, depth: 0.1)
        fall(context, view, base: base)
        teeth(context, view, depth: 0.2, reach: 5.6, wide: 1.9, tone: Tone(0x1E2458), light: Tone(0x34408A), salt: 1011)
        // Stalagmites along the back.
        GameArt.row(view.scroll(0.24), slot: unit * 1.8, width: view.width) { index, x in
            let half = unit * (0.5 + 0.5 * GameArt.noise(index, 1021)), tall = unit * (0.9 + 2.3 * GameArt.noise(index, 1022)), center = x + unit * GameArt.noise(index, 1023)
            context.fill(Path { path in
                path.move(to: p(center - half, base + unit * 0.3))
                path.addQuadCurve(to: p(center, base - tall), control: p(center - half * 0.25, base - tall * 0.3))
                path.addQuadCurve(to: p(center + half, base + unit * 0.3), control: p(center + half * 0.25, base - tall * 0.3))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [Tone(0x4A5AA8).color, Tone(0x1E2458).color]), startPoint: p(center, base - tall), endPoint: p(center, base)))
        }
        crystals(context, view, base: base + unit * 0.3)
        GameArt.fill(context, view.size, top: base + unit * 0.2, tones: [Tone(0x272148), Tone(0x1A1633)])
        teeth(context, view, depth: 0.6, reach: 3.6, wide: 2.6, tone: Tone(0x120F2A), light: Tone(0x2A2458), salt: 1031)
    }

    /// Stalactites. Their roots are above the screen, so the cave has a ceiling.
    private func teeth(_ context: GraphicsContext, _ view: TrailView, depth: Double, reach: Double, wide: Double, tone: Tone, light: Tone, salt: Int) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(depth), slot: unit * wide * 0.8, width: view.width, margin: 2) { index, x in
            let half = unit * wide * (0.45 + 0.35 * GameArt.noise(index, salt)), long = unit * reach * (0.35 + 0.65 * pow(GameArt.noise(index, salt + 1), 1.6)), center = x + half
            context.fill(Path { path in
                path.move(to: p(center - half, -4))
                path.addQuadCurve(to: p(center, long), control: p(center - half * 0.2, long * 0.4))
                path.addQuadCurve(to: p(center + half, -4), control: p(center + half * 0.2, long * 0.4))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [tone.color, light.color]), startPoint: p(center, 0), endPoint: p(center, long)))
        }
    }

    private func columns(_ context: GraphicsContext, _ view: TrailView, base: Double, depth: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(depth), slot: unit * 8, width: view.width) { index, x in
            let center = x + unit * 4 * GameArt.noise(index, 1041), half = unit * (0.7 + 0.5 * GameArt.noise(index, 1042))
            context.fill(Path { path in
                path.move(to: p(center - half * 2.4, -4))
                path.addQuadCurve(to: p(center - half * 2.4, base), control: p(center + half * 1.1, base * 0.5))
                path.addLine(to: p(center + half * 2.4, base))
                path.addQuadCurve(to: p(center + half * 2.4, -4), control: p(center - half * 0.1, base * 0.5))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [Tone(0x24306E).color, Tone(0x3A6CA0).color, Tone(0x24306E).color]), startPoint: p(center - half * 1.5, 0), endPoint: p(center + half * 1.5, 0)))
        }
    }

    private func fall(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.14), slot: unit * 15, width: view.width) { index, x in
            let center = x + unit * (5 + 5 * GameArt.noise(index, 1051))
            GameArt.glow(context, p(center, base - unit * 0.5), unit * 3, Tone(0x4AF0E0), 0.6)
            context.fill(Path(CGRect(x: center - unit * 0.5, y: 0, width: unit, height: base)), with: .linearGradient(Gradient(colors: [Tone(0x7CF5EA).color(0.35), Tone(0xB8FFF6).color(0.85)]), startPoint: p(0, 0), endPoint: p(0, base)))
            for drop in 0..<8 {
                let t = (view.time * 0.6 + Double(drop) / 8).wrapped(1), dx = unit * 0.8 * (GameArt.noise(drop, 1052) - 0.5)
                GameArt.line(context, [p(center + dx, base * t), p(center + dx, base * t + unit)], .white.opacity(0.7), unit * 0.07)
            }
        }
    }

    private func crystals(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let unit = view.unit
        GameArt.row(view.scroll(0.42), slot: unit * 5.2, width: view.width) { index, x in
            guard GameArt.noise(index, 1061) < 0.8 else { return }
            let foot = GameArt.point(x + unit * 3 * GameArt.noise(index, 1062), base)
            Self.cluster(context, foot, unit * (1.7 + 1.1 * GameArt.noise(index, 1063)), [Tone(0x4AE0F5), Tone(0xC46BFF), Tone(0xFF6BC0)][Int(GameArt.noise(index, 1064) * 2.99)], salt: index, pulse: 0.8 + 0.2 * sin(view.time * 1.5 + Double(index)))
        }
    }

    static func cluster(_ context: GraphicsContext, _ foot: CGPoint, _ size: Double, _ tone: Tone, salt: Int, pulse: Double) {
        let p = GameArt.point
        GameArt.glow(context, p(foot.x, foot.y - size * 0.6), size * 1.7, tone, 0.6 * pulse)
        for shard in [0, 4, 1, 3, 2] {
            let lean = (Double(shard) - 2) * 0.34, long = size * (1.35 - 0.24 * abs(Double(shard) - 2)) * (0.8 + 0.35 * GameArt.noise(salt * 5 + shard, 1066)), half = size * 0.17
            let ax = sin(lean), ay = -cos(lean), base = p(foot.x + (Double(shard) - 2) * size * 0.17, foot.y)
            func at(_ along: Double, _ across: Double) -> CGPoint { p(base.x + ax * along - ay * across, base.y + ay * along + ax * across) }
            context.fill(GameArt.polygon([at(0, -half * 0.8), at(long * 0.78, -half), at(long, 0), at(long * 0.72, half * 0.2), at(0, half * 0.1)]), with: .linearGradient(Gradient(colors: [tone.mixed(with: Tone(0xFFFFFF), 0.7).color, tone.color]), startPoint: at(long, 0), endPoint: base))
            context.fill(GameArt.polygon([at(0, half * 0.1), at(long * 0.72, half * 0.2), at(long, 0), at(long * 0.78, half), at(0, half * 0.8)]), with: .linearGradient(Gradient(colors: [tone.color, tone.mixed(with: Tone(0x14103A), 0.6).color]), startPoint: at(long, 0), endPoint: base))
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1071) {
        case ..<0.5:
            // Glowing mushrooms, some taller than you.
            let tone = [Tone(0x4AF0D0), Tone(0xFF7AC8), Tone(0x7CB8FF)][Int(GameArt.noise(index, 1072) * 2.99)]
            for (offset, size) in [(0.45, 0.55), (-0.45, 0.8), (0.0, 1.35)] {
                let s = unit * size * (1 + 0.5 * GameArt.noise(index, 1073)), stem = p(foot.x + offset * unit * 1.2, foot.y), top = stem.y - s * 1.7
                GameArt.glow(context, p(stem.x, top), s * 1.7, tone, 0.45 + 0.1 * sin(view.time * 2 + Double(index)))
                context.stroke(Path { path in
                    path.move(to: stem)
                    path.addQuadCurve(to: p(stem.x, top), control: p(stem.x + s * 0.22, stem.y - s * 0.8))
                }, with: .color(tone.mixed(with: Tone(0xFFFFFF), 0.65).color), lineWidth: s * 0.24)
                context.fill(Path { path in
                    path.move(to: p(stem.x - s * 0.95, top + s * 0.12))
                    path.addCurve(to: p(stem.x + s * 0.95, top + s * 0.12), control1: p(stem.x - s * 0.8, top - s * 0.95), control2: p(stem.x + s * 0.8, top - s * 0.95))
                    path.addQuadCurve(to: p(stem.x - s * 0.95, top + s * 0.12), control: p(stem.x, top + s * 0.4))
                }, with: .linearGradient(Gradient(colors: [tone.mixed(with: Tone(0xFFFFFF), 0.45).color, tone.color, tone.mixed(with: Tone(0x14103A), 0.4).color]), startPoint: p(0, top - s * 0.7), endPoint: p(0, top + s * 0.3)))
                for spot in [(-0.4, -0.22), (0.05, -0.42), (0.42, -0.16)] { GameArt.disc(context, p(stem.x + spot.0 * s, top + spot.1 * s), s * 0.1, .white.opacity(0.85)) }
            }
        case ..<0.68:
            Self.cluster(context, p(foot.x, foot.y + unit * 0.1), unit * 0.95, GameArt.noise(index, 1074) < 0.5 ? Tone(0xC46BFF) : Tone(0x4AE0F5), salt: index, pulse: 0.8)
        case ..<0.8:
            // An old mine lamp and cart.
            context.fill(GameArt.polygon([p(foot.x - unit * 0.9, foot.y - unit), p(foot.x + unit * 0.9, foot.y - unit), p(foot.x + unit * 0.65, foot.y - unit * 0.22), p(foot.x - unit * 0.65, foot.y - unit * 0.22)]), with: .linearGradient(Gradient(colors: [Tone(0x9A6A48).color, Tone(0x5A3A2E).color]), startPoint: p(0, foot.y - unit), endPoint: foot))
            for gem in 0..<5 { RelicArt.draw(context, at: p(foot.x + (Double(gem) - 2) * unit * 0.33, foot.y - unit * (1.05 + 0.14 * Double(gem % 2))), size: unit * 0.44, tone: [Tone(0x4AE0F5), Tone(0xFFC928), Tone(0xFF6BC0)][gem % 3]) }
            for wheel in [-0.42, 0.42] { GameArt.disc(context, p(foot.x + wheel * unit, foot.y - unit * 0.15), unit * 0.21, Tone(0x14122A).color); GameArt.disc(context, p(foot.x + wheel * unit, foot.y - unit * 0.15), unit * 0.09, Tone(0x8A93A5).color) }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Light from the riverbed.
            GameArt.row(view.scroll(0.9), slot: unit * 2.6, width: view.width) { index, x in
                let spot = p(x + unit * GameArt.noise(index, 1081), view.ground + unit * (2 + 6 * GameArt.noise(index, 1082))), tone = index % 2 == 0 ? Tone(0x6BFFF0) : Tone(0xC46BFF)
                GameArt.glow(context, spot, unit * (0.9 + 0.3 * sin(view.time * 2 + Double(index))), tone, 0.55)
                GameArt.disc(context, spot, unit * 0.1, .white.opacity(0.9))
            }
            return
        }
        // Gems and fossils in the rock.
        GameArt.row(view.scroll(1), slot: unit * 2.1, width: view.width) { index, x in
            let n = { GameArt.noise(index, 1085 + $0) }, metres = view.from + (x + unit * n(0)) / unit
            let spot = p(x + unit * n(0), view.screen(metres).y + unit * (1.6 + 5.4 * n(1)))
            if n(2) < 0.36 {
                let tone = [Tone(0x4AE0F5), Tone(0xFF6BC0), Tone(0xFFC928), Tone(0x7CF08A)][Int(n(3) * 3.99)]
                GameArt.glow(context, spot, unit * 0.9, tone, 0.45)
                RelicArt.draw(context, at: spot, size: unit * (0.4 + 0.3 * n(4)), tone: tone)
            } else if n(2) < 0.56 {
                // An ammonite.
                context.stroke(Path { path in
                    path.move(to: spot)
                    for step in 1...40 {
                        let a = Double(step) * 0.38, r = unit * 0.024 * Double(step)
                        path.addLine(to: p(spot.x + cos(a) * r, spot.y + sin(a) * r))
                    }
                }, with: .color(Tone(0x8A7CC0).color(0.7)), style: StrokeStyle(lineWidth: unit * 0.13, lineCap: .round))
            } else {
                context.fill(GameArt.polygon([p(spot.x - unit * 0.5, spot.y), p(spot.x - unit * 0.1, spot.y - unit * 0.34), p(spot.x + unit * 0.55, spot.y - unit * 0.12), p(spot.x + unit * 0.3, spot.y + unit * 0.3)]), with: .color(Tone(0x4A4080).color(0.6)))
            }
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        for index in 0..<22 {
            let x = (GameArt.noise(index, 1095) * view.width * 1.2 - view.scroll(0.6)).wrapped(view.width * 1.2) - view.width * 0.1, y = view.ground - unit * 11 * GameArt.noise(index, 1096) + sin(view.time * 0.7 + Double(index)) * unit * 0.5
            let spark = 0.35 + 0.5 * abs(sin(view.time * 1.3 + Double(index) * 1.7))
            GameArt.disc(context, CGPoint(x: x, y: y), unit * (0.04 + 0.05 * GameArt.noise(index, 1097)), Tone(0xA8FFF4).color(spark))
        }
    }

    /// A cloud of bats.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let unit = view.unit
        for bat in (0..<17).reversed() {
            let n = { GameArt.noise(bat, 1101 + $0) }, x = head.x - unit * (0.2 + 6 * n(0) * (0.3 + 0.7 * n(1))), y = head.y - unit * (0.7 + 3.4 * n(2))
            let at = CGPoint(x: x + sin(view.time * 5 + Double(bat)) * unit * 0.3, y: y + cos(view.time * 6 + Double(bat) * 1.7) * unit * 0.35)
            BatArt.draw(context, at: at, size: unit * (0.55 + 0.4 * n(3)), flap: sin(view.time * 17 + Double(bat) * 2), tone: Tone(bat % 3 == 0 ? 0x5A2E8E : 0x2B1650), eyes: true)
        }
    }
}
