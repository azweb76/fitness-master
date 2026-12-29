import SwiftUI

// Levels 7 to 10: the ice pass, the jungle, the volcano, and the islands in the sky.

/// Level 7. Polar night on a mountain pass, under the northern lights.
struct IcePassArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0xFFFFFF), surface: Tone(0xDCEEFB), shine: Tone(0xFFFFFF), joints: nil,
                           ground: [Tone(0xE4F3FD), Tone(0xA8D4F2), Tone(0x5C9ED6), Tone(0x2A5C9C)],
                           water: [Tone(0x9FE0F0), Tone(0x3E8FC0), Tone(0x1C4F8C), Tone(0x0D2654)], glint: Tone(0xF2FCFF), isSnow: true)
    let spacing = 3.1

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.15) + unit * 0.4
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x050B26), Tone(0x0C2350), Tone(0x1F5080), Tone(0x6FB0CC)])
        GameArt.stars(context, view.size, bottom: base * 0.85, time: view.time, opacity: 1)
        aurora(context, view, base: base)

        let far = GameArt.ridge(view.size, base: base - unit * 0.8, height: unit * 6.4, step: unit * 3.4, offset: view.scroll(0.04), salt: 1201, sharpness: 1)
        GameArt.fillRidge(context, far, bottom: base, top: Tone(0x5B86B8), foot: Tone(0xA9CCE4))
        faces(context, far, base: base, unit: unit, light: Tone(0xE8F6FF), strength: 0.75)
        let near = GameArt.ridge(view.size, base: base, height: unit * 4.2, step: unit * 4.3, offset: view.scroll(0.12), salt: 1211, sharpness: 1)
        GameArt.fillRidge(context, near, bottom: base, top: Tone(0x2F5C94), foot: Tone(0x86B4D8))
        faces(context, near, base: base, unit: unit, light: Tone(0xFFFFFF), strength: 0.9)
        // A frozen icefall, and the forest below the pass.
        for (depth, size, tone, salt) in [(0.26, 0.8, Tone(0x3A6A94), 1221), (0.46, 1.25, Tone(0x1D4468), 1231)] {
            GameArt.row(view.scroll(depth), slot: unit * size, width: view.width) { index, x in
                guard GameArt.noise(index, salt) < 0.72 else { return }
                pine(context, p(x + unit * GameArt.noise(index, salt + 1), base + unit * (depth - 0.2)), unit * size * (1.7 + 1.4 * GameArt.noise(index, salt + 2)), tone: tone)
            }
        }
        GameArt.fill(context, view.size, top: base + unit * 0.2, tones: [Tone(0xBBDDF2), Tone(0x8FC0E2)])
    }

    /// Three curtains of rays. Each ray overlaps the next, so they run together.
    private func aurora(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit, rays = min(max(Int(view.width / 8.5), 24), 96), wide = view.width / Double(rays)
        for (curtain, tones) in [[Tone(0x3CF5A8), Tone(0x2AB8E8)], [Tone(0x7CF07A), Tone(0x9A5CF0)], [Tone(0x3CE8D8), Tone(0xE06BD8)]].enumerated() {
            let middle = base - unit * (7.4 + 1.6 * Double(curtain))
            for ray in -1...rays {
                let a = Double(ray) * wide / unit * 0.57 + view.time * 0.22 + Double(curtain) * 2.1 + view.distance * 0.004
                let hem = middle + sin(a) * unit * 1.3 + sin(a * 2.3) * unit * 0.4, tall = unit * (3.6 + 1.3 * sin(a * 1.7 + 1))
                let glow = 0.19 + 0.09 * sin(a * 3 + view.time * 0.6)
                context.fill(Path(CGRect(x: Double(ray) * wide, y: hem - tall, width: wide * 2, height: tall)), with: .linearGradient(
                    Gradient(colors: [tones[1].color(0), tones[1].color(glow * 0.6), tones[0].color(glow * 1.3), tones[0].color(0)]), startPoint: p(0, hem - tall), endPoint: p(0, hem)))
            }
        }
    }

    /// Moonlit snow on the right-hand side of every peak.
    private func faces(_ context: GraphicsContext, _ outline: [CGPoint], base: Double, unit: Double, light: Tone, strength: Double) {
        let p = GameArt.point
        guard outline.count > 3 else { return }
        var snow = Path()
        for index in 1..<(outline.count - 1) where outline[index].y < outline[index - 1].y && outline[index].y <= outline[index + 1].y {
            let peak = outline[index]
            guard base - peak.y > unit * 1.4 else { continue }
            var end = index + 1
            while end + 1 < outline.count, outline[end + 1].y > outline[end].y { end += 1 }
            let foot = outline[end], run = foot.x - peak.x
            snow.addPath(GameArt.polygon(Array(outline[index...end]) + [p(peak.x + run * 0.5, foot.y), p(peak.x + run * 0.28, peak.y + (foot.y - peak.y) * 0.62), p(peak.x + run * 0.34, peak.y + (foot.y - peak.y) * 0.4), p(peak.x - run * 0.1, peak.y + (foot.y - peak.y) * 0.24)]))
        }
        context.fill(snow, with: .color(light.color(strength)))
    }

    func pine(_ context: GraphicsContext, _ foot: CGPoint, _ height: Double, tone: Tone) {
        let p = GameArt.point
        var boughs = Path(), snow = Path()
        for tier in 0..<4 {
            let half = height * (0.32 - 0.06 * Double(tier)), y = foot.y - height * (0.1 + 0.21 * Double(tier)), top = y - height * 0.33
            boughs.addPath(GameArt.polygon([p(foot.x, top), p(foot.x + half, y), p(foot.x, y - height * 0.04), p(foot.x - half, y)]))
            snow.addPath(GameArt.polygon([p(foot.x, top), p(foot.x + half * 0.95, y - height * 0.02), p(foot.x + half * 0.35, y - height * 0.1), p(foot.x, y - height * 0.06), p(foot.x - half * 0.4, y - height * 0.13)]))
        }
        GameArt.line(context, [foot, p(foot.x, foot.y - height * 0.2)], Tone(0x4A3A3A).color, height * 0.06)
        context.fill(boughs, with: .color(tone.color))
        context.fill(snow, with: .color(Tone(0xEAF6FF).color(0.92)))
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1241) {
        case ..<0.36: pine(context, p(foot.x, foot.y + unit * 0.1), unit * (2.6 + 1.6 * GameArt.noise(index, 1242)), tone: Tone(0x1C5650))
        case ..<0.5:
            // A cabin with a fire lit.
            let wide = unit * 2.4, wall = foot.y - unit * 1.2
            GameArt.glow(context, p(foot.x, wall + unit * 0.6), unit * 2.4, Tone(0xFFB45A), 0.55)
            context.fill(Path(CGRect(x: foot.x - wide / 2, y: wall, width: wide, height: unit * 1.3)), with: .color(Tone(0x6B4030).color))
            for log in 1..<4 { GameArt.line(context, [p(foot.x - wide / 2, wall + unit * 0.32 * Double(log)), p(foot.x + wide / 2, wall + unit * 0.32 * Double(log))], Tone(0x452518).color, unit * 0.05) }
            context.fill(Path(CGRect(x: foot.x - unit * 0.75, y: wall + unit * 0.3, width: unit * 0.6, height: unit * 0.5)), with: .color(Tone(0xFFD98A).color))
            context.fill(Path(CGRect(x: foot.x + unit * 0.2, y: wall + unit * 0.3, width: unit * 0.55, height: unit * 1)), with: .color(Tone(0x3A1E16).color))
            context.fill(Path(CGRect(x: foot.x + unit * 0.55, y: wall - unit * 1.5, width: unit * 0.4, height: unit)), with: .color(Tone(0x7A6A6E).color))
            context.fill(Path { path in
                path.move(to: p(foot.x - wide * 0.66, wall + unit * 0.14))
                path.addLine(to: p(foot.x - unit * 0.1, wall - unit * 1.15))
                path.addQuadCurve(to: p(foot.x + unit * 0.1, wall - unit * 1.15), control: p(foot.x, wall - unit * 1.25))
                path.addLine(to: p(foot.x + wide * 0.66, wall + unit * 0.14))
                path.addQuadCurve(to: p(foot.x - wide * 0.66, wall + unit * 0.14), control: p(foot.x, wall - unit * 0.12))
            }, with: .linearGradient(Gradient(colors: [.white, Tone(0xB9DAF0).color]), startPoint: p(0, wall - unit * 1.2), endPoint: p(0, wall + unit * 0.2)))
            for puff in 0..<5 {
                let t = (view.time * 0.25 + Double(puff) / 5).wrapped(1)
                GameArt.disc(context, p(foot.x + unit * (0.75 - 1.4 * t), wall - unit * (1.6 + 1.9 * t)), unit * (0.16 + 0.34 * t), Tone(0xE4F0FA).color(0.6 * (1 - t)))
            }
        case ..<0.64:
            // Blue ice pushed up through the snow.
            for (offset, tall) in [(-0.5, 1.1), (0.45, 1.4), (0.0, 2.1)] {
                let base = foot.x + offset * unit, h = unit * tall * (0.8 + 0.5 * GameArt.noise(index, 1243))
                context.fill(GameArt.polygon([p(base - unit * 0.42, foot.y + unit * 0.1), p(base - unit * 0.2, foot.y - h * 0.8), p(base + unit * 0.05, foot.y - h), p(base + unit * 0.1, foot.y + unit * 0.1)]), with: .linearGradient(Gradient(colors: [.white, Tone(0x6CC4F0).color]), startPoint: p(0, foot.y - h), endPoint: foot))
                context.fill(GameArt.polygon([p(base + unit * 0.05, foot.y - h), p(base + unit * 0.36, foot.y - h * 0.62), p(base + unit * 0.45, foot.y + unit * 0.1), p(base + unit * 0.1, foot.y + unit * 0.1)]), with: .linearGradient(Gradient(colors: [Tone(0x8AD8F8).color, Tone(0x2F7EC0).color]), startPoint: p(0, foot.y - h), endPoint: foot))
            }
        case ..<0.7:
            // A snowman.
            for (up, r) in [(0.5, 0.6), (1.32, 0.44), (1.92, 0.31)] { context.fill(GameArt.ellipse(p(foot.x, foot.y - unit * up), unit * r * 2, unit * r * 2), with: .linearGradient(Gradient(colors: [.white, Tone(0xB4D4EC).color]), startPoint: p(foot.x - unit * r, foot.y - unit * (up + r)), endPoint: p(foot.x + unit * r, foot.y - unit * (up - r)))) }
            GameArt.line(context, [p(foot.x - unit * 0.32, foot.y - unit * 1.65), p(foot.x + unit * 0.32, foot.y - unit * 1.65), p(foot.x + unit * 0.42, foot.y - unit * 1.15)], Tone(0xE8463A).color, unit * 0.16)
            context.fill(GameArt.polygon([p(foot.x + unit * 0.02, foot.y - unit * 1.98), p(foot.x + unit * 0.44, foot.y - unit * 1.88), p(foot.x + unit * 0.02, foot.y - unit * 1.84)]), with: .color(Tone(0xF08A2B).color))
            for eye in [-0.08, 0.12] { GameArt.disc(context, p(foot.x + eye * unit, foot.y - unit * 2.03), unit * 0.045, Tone(0x20242E).color) }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Ice floes.
            GameArt.row(view.scroll(1.05), slot: unit * 3.6, width: view.width) { index, x in
                let wide = unit * (1 + 1.1 * GameArt.noise(index, 1251)), spot = p(x + unit * 1.5 * GameArt.noise(index, 1252), view.ground + unit * (1.7 + 6 * GameArt.noise(index, 1253)) + sin(view.time + Double(index)) * unit * 0.06)
                let top = [p(spot.x - wide, spot.y), p(spot.x - wide * 0.5, spot.y - unit * 0.3), p(spot.x + wide * 0.4, spot.y - unit * 0.34), p(spot.x + wide, spot.y - unit * 0.05), p(spot.x + wide * 0.4, spot.y + unit * 0.2), p(spot.x - wide * 0.5, spot.y + unit * 0.22)]
                context.fill(GameArt.polygon(top.map { p($0.x, $0.y + unit * 0.24) }), with: .color(Tone(0x5CB4E0).color))
                context.fill(GameArt.polygon(top), with: .color(Tone(0xF4FBFF).color))
            }
            return
        }
        // Cracks through the blue ice, bubbles, and something very old.
        var cracks = Path()
        GameArt.row(view.scroll(1), slot: unit * 3, width: view.width) { index, x in
            var spot = p(x + unit * 2 * GameArt.noise(index, 1261), view.screen(view.from + x / unit).y + unit * 1.3)
            cracks.move(to: spot)
            for step in 0..<5 {
                spot = p(spot.x + unit * 1.3 * (GameArt.noise(index * 5 + step, 1262) - 0.5), spot.y + unit * (0.6 + 0.6 * GameArt.noise(index * 5 + step, 1263)))
                cracks.addLine(to: spot)
                if step == 2 {
                    cracks.addLine(to: p(spot.x + unit * 0.8, spot.y + unit * 0.7))
                    cracks.move(to: spot)
                }
            }
        }
        context.stroke(cracks, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: unit * 0.07, lineJoin: .round))
        GameArt.row(view.scroll(1), slot: unit * 1.4, width: view.width) { index, x in
            let spot = p(x + unit * GameArt.noise(index, 1265), view.screen(view.from + x / unit).y + unit * (1.4 + 6.5 * GameArt.noise(index, 1266)))
            context.stroke(GameArt.ellipse(spot, unit * 0.24, unit * 0.24), with: .color(.white.opacity(0.5)), lineWidth: unit * 0.04)
        }
        GameArt.row(view.scroll(1), slot: unit * 26, width: view.width) { index, x in
            let foot = p(x + unit * 16, view.screen(view.from + (x + unit * 16) / unit).y + unit * 6)
            mammoth(context, foot, unit * 1.15)
        }
    }

    private func mammoth(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double) {
        var layer = context
        layer.opacity = 0.55
        // One layer, so the legs don't show through the body.
        layer.drawLayer { mammothParts($0, foot, s) }
    }

    private func mammothParts(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double) {
        let p = { (x: Double, y: Double) in CGPoint(x: foot.x + x * s, y: foot.y + y * s) }, tone = Tone(0x24487A).color
        for leg in [-1.1, -0.65, 0.45, 0.9] { GameArt.line(context, [p(leg, -1), p(leg, -0.1)], tone, s * 0.4) }
        context.fill(Path { path in
            path.move(to: p(-1.6, -0.9))
            path.addCurve(to: p(0.5, -2.7), control1: p(-1.8, -2.4), control2: p(-0.6, -2.5))
            path.addCurve(to: p(1.9, -2.1), control1: p(1, -3.3), control2: p(1.8, -3))
            path.addCurve(to: p(2.35, -0.3), control1: p(2, -1.3), control2: p(2.5, -1))
            path.addLine(to: p(2, -0.3))
            path.addCurve(to: p(1.3, -1.1), control1: p(2, -0.9), control2: p(1.6, -1.1))
            path.addLine(to: p(-1.5, -0.7))
            path.closeSubpath()
        }, with: .color(tone))
        context.stroke(Path { path in
            path.move(to: p(1.7, -1.3))
            path.addQuadCurve(to: p(3.05, -1.35), control: p(2.6, -0.4))
        }, with: .color(.white), style: StrokeStyle(lineWidth: s * 0.13, lineCap: .round))
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        for index in 0..<46 {
            let near = GameArt.noise(index, 1271), x = view.width * 1.1 - (GameArt.noise(index, 1272) * view.width * 1.2 + view.scroll(0.3 + 0.7 * near) + view.time * 18).wrapped(view.width * 1.2)
            let y = (GameArt.noise(index, 1273) * view.height + view.time * unit * (0.9 + 1.4 * near)).wrapped(view.height)
            GameArt.disc(context, CGPoint(x: x, y: y), unit * (0.05 + 0.1 * near * near), .white.opacity(0.55 + 0.4 * near))
        }
    }

    /// An avalanche.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit
        GameArt.fill(context, CGSize(width: max(head.x - unit * 1.6, 0), height: view.height), top: head.y - unit * 4.6, bottom: head.y + unit * 0.2, tones: [Tone(0xE4F2FC), Tone(0xFFFFFF)])
        for index in 0..<44 {
            let t = GameArt.noise(index, 1281), churn = view.time * (3 + 2 * GameArt.noise(index, 1282)) + Double(index), up = unit * 4.8 * GameArt.noise(index, 1283)
            let bulge = unit * 1.5 * sin(min(up / (unit * 4.8), 1) * .pi)
            let center = p(head.x - unit * (0.9 + 2.6 * t) + bulge * 0.7 + sin(churn) * unit * 0.25, head.y - up + cos(churn) * unit * 0.25), r = unit * (0.55 + 0.75 * GameArt.noise(index, 1284))
            context.fill(GameArt.ellipse(center, r * 2, r * 2), with: .linearGradient(Gradient(colors: [.white, Tone(0xB4D6EE).color]), startPoint: p(center.x - r * 0.5, center.y - r), endPoint: p(center.x + r * 0.4, center.y + r)))
        }
        for chunk in 0..<9 {
            let t = (view.time * 1.5 + Double(chunk) / 9).wrapped(1), n = GameArt.noise(chunk, 1286)
            GameArt.disc(context, p(head.x + unit * (0.2 + 1.7 * t), head.y - unit * (0.2 + 2.4 * n * sin(t * .pi))), unit * (0.12 + 0.16 * n), .white)
        }
    }
}

/// Level 8. Steaming jungle around a lost temple.
struct JungleArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0x4FA84A), surface: Tone(0x8F8A6E), shine: Tone(0xC9C49C), joints: 1.1,
                           ground: [Tone(0x4A5A2E), Tone(0x38401F), Tone(0x262A17), Tone(0x14170E)],
                           water: [Tone(0x8FD0A0), Tone(0x3C9A7C), Tone(0x1C6458), Tone(0x0C3436)], glint: Tone(0xE4FFE0))
    let spacing = 2.0

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.12) + unit * 0.3
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x1F8F96), Tone(0x5CC2B0), Tone(0xB8E8BE), Tone(0xF2F5C4)])
        GameArt.glow(context, p(view.width * 0.4, base - unit * 7), unit * 7, Tone(0xFFFBD0), 0.8)
        // Karst towers furred with trees, fading into steam.
        for (depth, tall, tone, foot, salt) in [(0.03, 7.6, Tone(0x7CC4AE), Tone(0xCDEBC4), 1301), (0.08, 5.6, Tone(0x4A9E84), Tone(0xA8DCB0), 1311)] {
            GameArt.row(view.scroll(depth), slot: unit * 3.4, width: view.width) { index, x in
                let half = unit * (0.9 + 0.8 * GameArt.noise(index, salt)), h = unit * tall * (0.45 + 0.55 * GameArt.noise(index, salt + 1)), center = x + unit * 2.6 * GameArt.noise(index, salt + 2)
                context.fill(Path { path in
                    path.move(to: p(center - half * 1.2, base))
                    path.addCurve(to: p(center, base - h), control1: p(center - half * 0.9, base - h * 0.7), control2: p(center - half * 0.8, base - h))
                    path.addCurve(to: p(center + half * 1.2, base), control1: p(center + half * 0.9, base - h), control2: p(center + half * 0.8, base - h * 0.6))
                    path.closeSubpath()
                }, with: .linearGradient(Gradient(colors: [tone.color, foot.color]), startPoint: p(0, base - h), endPoint: p(0, base)))
            }
        }
        GameArt.row(view.scroll(0.16), slot: unit * 16, width: view.width) { index, x in temple(context, p(x + unit * (6 + 3 * GameArt.noise(index, 1321)), base + unit * 0.2), unit * 1.05, time: view.time) }
        canopy(context, view, base: base - unit * 0.1, depth: 0.24, size: 1.1, tones: [Tone(0x3E9A62), Tone(0x5BB86A)], salt: 1331)
        canopy(context, view, base: base + unit * 0.5, depth: 0.45, size: 1.6, tones: [Tone(0x1F6E48), Tone(0x2F8A4E)], salt: 1341)
        GameArt.fill(context, view.size, top: base - unit * 2.2, bottom: base + unit * 0.6, tonesWithOpacity: [(Tone(0xE4F7CC), 0), (Tone(0xE4F7CC), 0.4), (Tone(0xE4F7CC), 0)])
        GameArt.fill(context, view.size, top: base + unit * 0.5, tones: [Tone(0x2F7A42), Tone(0x1C4A2C)])
    }

    private func canopy(_ context: GraphicsContext, _ view: TrailView, base: Double, depth: Double, size: Double, tones: [Tone], salt: Int) {
        let p = GameArt.point, unit = view.unit * size
        GameArt.row(view.scroll(depth), slot: unit * 1.05, width: view.width) { index, x in
            let r = unit * (0.7 + 0.5 * GameArt.noise(index, salt)), y = base - unit * 0.9 * GameArt.noise(index, salt + 1)
            GameArt.disc(context, p(x, y), r, tones[0].color)
            GameArt.disc(context, p(x - r * 0.25, y - r * 0.35), r * 0.6, tones[1].color)
        }
        GameArt.row(view.scroll(depth), slot: unit * 3.1, width: view.width) { index, x in
            guard GameArt.noise(index, salt + 2) < 0.6 else { return }
            let foot = p(x + unit * GameArt.noise(index, salt + 3), base), top = p(foot.x + unit * 0.4 * (GameArt.noise(index, salt + 4) - 0.5), foot.y - unit * (2.4 + 1.2 * GameArt.noise(index, salt + 5)))
            GameArt.line(context, [foot, top], tones[0].mixed(with: Tone(0x2A2418), 0.4).color, unit * 0.13)
            for frond in 0..<7 {
                let a = Double.pi * (Double(frond) / 6), tip = p(top.x - cos(a) * unit * 1.25, top.y - sin(a) * unit * 0.5 + unit * 0.45)
                context.fill(Path { path in
                    path.move(to: top)
                    path.addQuadCurve(to: tip, control: p(top.x - cos(a) * unit * 0.75, top.y - unit * 0.55 - sin(a) * unit * 0.3))
                    path.addQuadCurve(to: top, control: p(top.x - cos(a) * unit * 0.6, top.y - unit * 0.15 - sin(a) * unit * 0.2))
                }, with: .color(tones[frond % 2].color))
            }
        }
    }

    /// A stepped pyramid with a stair up the front and a fire at the top.
    func temple(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double, time: Double) {
        let p = GameArt.point
        for step in 0..<6 {
            let half = s * (4.4 - 0.62 * Double(step)), y = foot.y - s * 0.92 * Double(step)
            context.fill(Path(CGRect(x: foot.x - half, y: y - s * 0.92, width: half * 2, height: s * 0.96)), with: .linearGradient(Gradient(colors: [Tone(0xD9D2A4).color, Tone(0x8C9A72).color]), startPoint: p(foot.x - half, 0), endPoint: p(foot.x + half, 0)))
            context.fill(Path(CGRect(x: foot.x - half, y: y - s * 0.92, width: half * 2, height: s * 0.16)), with: .color(Tone(0xF2ECC4).color(0.8)))
            context.fill(GameArt.ellipse(p(foot.x - half * (0.75 - 1.2 * GameArt.noise(step, 1351)), y - s * 0.86), s * 1.3, s * 0.36), with: .color(Tone(0x4F9A4E).color(0.9)))
        }
        let top = foot.y - s * 5.52
        context.fill(GameArt.polygon([p(foot.x - s * 0.85, foot.y), p(foot.x - s * 0.5, top), p(foot.x + s * 0.5, top), p(foot.x + s * 0.85, foot.y)]), with: .color(Tone(0xBDB78C).color))
        for tread in 0..<18 {
            let t = Double(tread) / 18, half = s * (0.85 - 0.35 * t), y = foot.y - s * 5.52 * t
            GameArt.line(context, [p(foot.x - half, y), p(foot.x + half, y)], Tone(0x7C7A58).color(0.8), s * 0.06)
        }
        context.fill(Path(CGRect(x: foot.x - s * 1.05, y: top - s * 1.25, width: s * 2.1, height: s * 1.3)), with: .color(Tone(0xC9C296).color))
        context.fill(Path(CGRect(x: foot.x - s * 0.32, y: top - s * 0.85, width: s * 0.64, height: s * 0.9)), with: .color(Tone(0x2A2A1C).color))
        context.fill(Path(CGRect(x: foot.x - s * 1.25, y: top - s * 1.5, width: s * 2.5, height: s * 0.32)), with: .color(Tone(0xE4DDB2).color))
        GameArt.glow(context, p(foot.x, top - s * 1.9), s * 1.6, Tone(0xFFB04A), 0.7)
        for flame in [-0.2, 0.0, 0.2] { context.fill(GameArt.ellipse(p(foot.x + flame * s, top - s * (1.8 + 0.1 * sin(time * 9 + flame * 20))), s * 0.26, s * (0.62 - abs(flame))), with: .color(Tone(flame == 0 ? 0xFFE27A : 0xFF8A2B).color)) }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1361) {
        case ..<0.45:
            // Broad leaves with a pale rib.
            for leaf in 0..<6 {
                let a = Double.pi * (0.14 + 0.72 * Double(leaf) / 5), r = unit * (1.25 + 0.7 * GameArt.noise(index * 6 + leaf, 1362)), tip = p(foot.x - cos(a) * r, foot.y - sin(a) * r)
                let nx = sin(a) * r * 0.24, ny = -cos(a) * r * 0.24, middle = p((foot.x + tip.x) / 2, (foot.y + tip.y) / 2)
                context.fill(Path { path in
                    path.move(to: foot)
                    path.addQuadCurve(to: tip, control: p(middle.x + nx, middle.y + ny))
                    path.addQuadCurve(to: foot, control: p(middle.x - nx, middle.y - ny))
                }, with: .color(Tone([0x2F9A50, 0x55BE5C, 0x1F7A48][leaf % 3]).color))
                GameArt.line(context, [foot, p(foot.x - cos(a) * r * 0.86, foot.y - sin(a) * r * 0.86)], Tone(0xBCE88A).color(0.8), unit * 0.045)
            }
        case ..<0.6:
            // A bright bloom.
            GameArt.line(context, [foot, p(foot.x, foot.y - unit * 1.15)], Tone(0x2F8A4E).color, unit * 0.11)
            let center = p(foot.x, foot.y - unit * 1.25), tone = GameArt.noise(index, 1363) < 0.5 ? Tone(0xFF5A8E) : Tone(0xFF8A2B)
            for petal in 0..<6 { let a = Double(petal) * .pi / 3 + 0.3; context.fill(GameArt.ellipse(p(center.x + cos(a) * unit * 0.32, center.y + sin(a) * unit * 0.28), unit * 0.52, unit * 0.44), with: .color(petal % 2 == 0 ? tone.color : tone.mixed(with: Tone(0xFFFFFF), 0.25).color)) }
            GameArt.disc(context, center, unit * 0.18, Tone(0xFFE27A).color)
        case ..<0.72:
            // A carved stone head, half swallowed by moss.
            let wide = unit * 1.35, top = foot.y - unit * 2.1
            context.fill(Path(roundedRect: CGRect(x: foot.x - wide / 2, y: top, width: wide, height: unit * 2.25), cornerRadius: unit * 0.3), with: .linearGradient(Gradient(colors: [Tone(0xC4C09A).color, Tone(0x7C8468).color]), startPoint: p(foot.x - wide / 2, 0), endPoint: p(foot.x + wide / 2, 0)))
            for eye in [-0.3, 0.3] { context.fill(GameArt.ellipse(p(foot.x + eye * unit, top + unit * 0.82), unit * 0.34, unit * 0.2), with: .color(Tone(0x33382A).color)) }
            GameArt.line(context, [p(foot.x - unit * 0.52, top + unit * 0.58), p(foot.x + unit * 0.52, top + unit * 0.58)], Tone(0x9A9A78).color, unit * 0.16)
            GameArt.line(context, [p(foot.x, top + unit * 0.75), p(foot.x, top + unit * 1.25)], Tone(0x9A9A78).color, unit * 0.2)
            GameArt.line(context, [p(foot.x - unit * 0.3, top + unit * 1.62), p(foot.x + unit * 0.3, top + unit * 1.62)], Tone(0x33382A).color, unit * 0.13)
            for clump in 0..<4 { context.fill(GameArt.ellipse(p(foot.x + (Double(clump) - 1.5) * unit * 0.36, top + unit * 0.08), unit * 0.52, unit * (0.3 + 0.2 * GameArt.noise(clump, 1364))), with: .color(Tone(0x4FA84A).color)) }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Crocodiles, minding their own business.
            GameArt.row(view.scroll(0.95), slot: unit * 7.5, width: view.width) { index, x in
                let spot = p(x + unit * 4 * GameArt.noise(index, 1371), view.ground + unit * (2.6 + 4.5 * GameArt.noise(index, 1372)) + sin(view.time + Double(index)) * unit * 0.05), tone = Tone(0x3F6B34).color
                context.fill(GameArt.ellipse(p(spot.x, spot.y + unit * 0.1), unit * 3.4, unit * 0.34), with: .color(.white.opacity(0.18)))
                for bump in 0..<7 { context.fill(GameArt.ellipse(p(spot.x - unit * (1.3 - 0.32 * Double(bump)), spot.y), unit * 0.4, unit * (0.2 + 0.03 * Double(bump))), with: .color(tone)) }
                context.fill(GameArt.ellipse(p(spot.x + unit * 1.2, spot.y), unit * 1.3, unit * 0.28), with: .color(tone))
                GameArt.disc(context, p(spot.x + unit * 0.9, spot.y - unit * 0.16), unit * 0.14, tone)
                GameArt.disc(context, p(spot.x + unit * 0.94, spot.y - unit * 0.19), unit * 0.06, Tone(0xFFE27A).color)
            }
            return
        }
        // Carved blocks from an older road.
        GameArt.row(view.scroll(1), slot: unit * 3.7, width: view.width) { index, x in
            let n = { GameArt.noise(index, 1375 + $0) }, left = x + unit * n(0), y = view.screen(view.from + left / unit).y + unit * (1.5 + 4.2 * n(1)), wide = unit * (1.5 + 0.9 * n(2)), tall = unit * 1.25
            var block = context
            block.translateBy(x: left + wide / 2, y: y + tall / 2)
            block.rotate(by: .degrees((n(3) - 0.5) * 26))
            block.fill(Path(roundedRect: CGRect(x: -wide / 2, y: -tall / 2, width: wide, height: tall), cornerRadius: unit * 0.12), with: .linearGradient(Gradient(colors: [Tone(0x8C8E6C).color, Tone(0x5A5E44).color]), startPoint: p(0, -tall / 2), endPoint: p(0, tall / 2)))
            // A squared spiral.
            let q = unit * 0.13
            GameArt.line(block, [p(-3 * q, 3 * q), p(-3 * q, -3 * q), p(3 * q, -3 * q), p(3 * q, 2 * q), p(-1 * q, 2 * q), p(-1 * q, -1 * q), p(1 * q, -1 * q)], Tone(0x33382A).color(0.8), unit * 0.1)
        }
        var roots = Path()
        GameArt.row(view.scroll(1), slot: unit * 1.7, width: view.width) { index, x in
            let top = view.screen(view.from + x / unit).y + unit * 0.6, long = unit * (1 + 3 * GameArt.noise(index, 1385))
            roots.move(to: p(x, top))
            roots.addCurve(to: p(x + unit * (GameArt.noise(index, 1386) - 0.5) * 2, top + long), control1: p(x + unit * 0.5, top + long * 0.3), control2: p(x - unit * 0.6, top + long * 0.7))
        }
        context.stroke(roots, with: .color(Tone(0x7C9A4A).color(0.5)), style: StrokeStyle(lineWidth: unit * 0.1, lineCap: .round))
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit
        // Creepers hanging from above, and big leaves sliding past below.
        GameArt.row(view.scroll(1.25), slot: unit * 4.4, width: view.width) { index, x in
            let long = view.height * (view.isShort ? 0.12 : 0.2) * (1 + GameArt.noise(index, 1391)), sway = sin(view.time * 0.9 + Double(index)) * unit * 0.35, start = x + unit * 2 * GameArt.noise(index, 1392)
            context.stroke(Path { path in
                path.move(to: p(start, -5))
                path.addQuadCurve(to: p(start + sway, long), control: p(start + unit * 0.4, long * 0.5))
            }, with: .color(Tone(0x14502F).color), lineWidth: unit * 0.13)
            for leaf in 1..<8 {
                let t = Double(leaf) / 7.5, side = leaf % 2 == 0 ? 1.0 : -1.0, spot = p(start + sway * t * t + unit * 0.8 * t * (1 - t), long * t)
                context.fill(GameArt.ellipse(p(spot.x + side * unit * 0.24, spot.y), unit * 0.5, unit * 0.26), with: .color(Tone(leaf % 3 == 0 ? 0x2F8A4E : 0x1B6A3C).color))
            }
        }
        GameArt.row(view.scroll(1.6), slot: unit * 5, width: view.width) { index, x in
            let foot = p(x + unit * 3 * GameArt.noise(index, 1395), view.height + unit * (view.isShort ? 1.7 : 0.4))
            for leaf in 0..<5 {
                let a = Double.pi * (0.2 + 0.15 * Double(leaf)), r = unit * (2 + GameArt.noise(index + leaf, 1396)), tip = p(foot.x - cos(a) * r, foot.y - sin(a) * r), nx = sin(a) * r * 0.2, ny = -cos(a) * r * 0.2
                let middle = p(foot.x - cos(a) * r * 0.5, foot.y - sin(a) * r * 0.5)
                context.fill(Path { path in
                    path.move(to: foot)
                    path.addQuadCurve(to: tip, control: p(middle.x + nx, middle.y + ny))
                    path.addQuadCurve(to: foot, control: p(middle.x - nx, middle.y - ny))
                }, with: .color(Tone(leaf % 2 == 0 ? 0x0C2E1E : 0x123C26).color(0.95)))
            }
        }
        for index in 0..<4 {
            // Butterflies.
            let x = view.width * 1.1 - (GameArt.noise(index, 1401) * view.width * 1.2 + view.scroll(0.5) + view.time * 6).wrapped(view.width * 1.2), y = view.ground - unit * (2.6 + 4 * GameArt.noise(index, 1402)) + sin(view.time * 2.4 + Double(index)) * unit * 0.5, open = abs(sin(view.time * 9 + Double(index)))
            for side in [-1.0, 1.0] { context.fill(GameArt.ellipse(p(x + side * unit * 0.17 * open, y), unit * 0.32 * open, unit * 0.42), with: .color(Tone(index % 2 == 0 ? 0x3E9AF5 : 0xFFC928).color)) }
        }
    }

    /// The temple's stone ball, rolling again.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, r = unit * 2.05, center = p(head.x - r, head.y - r - abs(sin(view.time * 5)) * unit * 0.1), turn = view.time * 3.6
        for puff in 0..<9 {
            let t = (view.time * 1.7 + Double(puff) / 9).wrapped(1)
            GameArt.disc(context, p(center.x - r * (0.3 + 1.6 * t), head.y - unit * (0.1 + 0.9 * t * GameArt.noise(puff, 1411))), unit * (0.25 + 0.55 * t), Tone(0xC9C49C).color(0.65 * (1 - t)))
        }
        context.fill(GameArt.ellipse(center, r * 2, r * 2), with: .linearGradient(Gradient(colors: [Tone(0xD6D0A4).color, Tone(0x8C8E6C).color, Tone(0x4A5038).color]), startPoint: p(center.x - r * 0.6, center.y - r), endPoint: p(center.x + r * 0.6, center.y + r)))
        var face = context
        face.clip(to: GameArt.ellipse(center, r * 2, r * 2))
        face.translateBy(x: center.x, y: center.y)
        face.rotate(by: .radians(turn))
        face.scaleBy(x: r, y: r)
        for eye in [-0.38, 0.38] {
            face.fill(GameArt.ellipse(p(eye, -0.2), 0.42, 0.34), with: .color(Tone(0x33382A).color))
            face.fill(GameArt.ellipse(p(eye + 0.04, -0.17), 0.16, 0.18), with: .color(Tone(0xFF8A2B).color))
        }
        GameArt.line(face, [p(-0.66, -0.52), p(-0.12, -0.36)], Tone(0x5A5E44).color, 0.13)
        GameArt.line(face, [p(0.66, -0.52), p(0.12, -0.36)], Tone(0x5A5E44).color, 0.13)
        face.fill(Path(roundedRect: CGRect(x: -0.5, y: 0.28, width: 1, height: 0.34), cornerRadius: 0.08), with: .color(Tone(0x33382A).color))
        for tooth in 0..<5 { face.fill(Path(CGRect(x: -0.44 + 0.185 * Double(tooth), y: 0.28, width: 0.13, height: 0.18)), with: .color(Tone(0xE4DDB2).color)) }
        for moss in 0..<3 { face.fill(GameArt.ellipse(p(cos(Double(moss) * 2.1) * 0.85, sin(Double(moss) * 2.1) * 0.85), 0.55, 0.4), with: .color(Tone(0x4FA84A).color(0.8))) }
    }
}

/// Level 9. Black rock and running lava on the side of a live volcano.
struct VolcanoArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0x5B4A50), surface: Tone(0x2F272E), shine: Tone(0xFF8A3A), joints: nil,
                           ground: [Tone(0x3A2B30), Tone(0x2A1D22), Tone(0x1C1216), Tone(0x0E080B)],
                           water: [Tone(0xD96A3A), Tone(0x6E3038), Tone(0x33202E), Tone(0x150E18)], glint: Tone(0xFFC48A))
    let spacing = 3.0

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.12) + unit * 0.4
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x120A12), Tone(0x3A1218), Tone(0x8E2A1C), Tone(0xF07A2A)])
        // The cone grows as you climb toward it.
        let near = 0.8 + 0.45 * view.game.progress, mouth = p(view.width * 0.63 - view.scroll(0.004), base - unit * 7.4 * near)
        plume(context, view, mouth: mouth)
        cone(context, view, mouth: mouth, base: base, scale: near)
        let ridge = GameArt.ridge(view.size, base: base, height: unit * 2.8, step: unit * 2.4, offset: view.scroll(0.1), salt: 1501, sharpness: 1)
        GameArt.fillRidge(context, ridge, bottom: base, top: Tone(0x4A2228), foot: Tone(0x8E3420))
        lavafalls(context, view, base: base)
        columns(context, view, base: base + unit * 0.3)
        GameArt.fill(context, view.size, top: base + unit * 0.2, tones: [Tone(0x2A181C), Tone(0x170D10)])
        // A river of lava behind the trail.
        let y = base + unit * 0.12
        GameArt.glow(context, p(view.width * 0.5, y), view.width * 0.55, Tone(0xFF6A1A), 0.35)
        context.fill(Path(CGRect(x: 0, y: y - unit * 0.2, width: view.width, height: unit * 0.5)), with: .linearGradient(Gradient(colors: [Tone(0xFFE27A).color, Tone(0xFF7A1A).color]), startPoint: p(0, y - unit * 0.2), endPoint: p(0, y + unit * 0.3)))
        GameArt.row(view.scroll(0.62) + view.time * 8, slot: unit * 1.8, width: view.width) { index, x in context.fill(GameArt.ellipse(p(x, y + unit * 0.1 * GameArt.noise(index, 1505)), unit * (0.6 + 0.8 * GameArt.noise(index, 1506)), unit * 0.15), with: .color(Tone(0x5A1A12).color(0.75))) }
    }

    private func plume(_ context: GraphicsContext, _ view: TrailView, mouth: CGPoint) {
        let p = GameArt.point, unit = view.unit
        GameArt.glow(context, mouth, unit * 6.5, Tone(0xFF7A2A), 0.95)
        for puff in 0..<22 {
            let t = (Double(puff) / 22 + view.time * 0.03).wrapped(1), r = unit * (0.7 + 2.5 * t), drift = -unit * 7 * t * t + sin(Double(puff) * 2.4) * unit * (0.3 + 1.1 * t)
            GameArt.disc(context, p(mouth.x + drift, mouth.y - unit * 6.8 * t), r, Tone(0xB4482A).mixed(with: Tone(0x1C1418), min(t * 1.9, 1)).color(0.9 * min((1 - t) * 4, 1)))
        }
        // Lava bombs.
        for bomb in 0..<11 {
            let t = (view.time * 0.42 + GameArt.noise(bomb, 1511)).wrapped(1), aim = (GameArt.noise(bomb, 1512) - 0.5) * 6
            func at(_ t: Double) -> CGPoint { p(mouth.x + aim * unit * t, mouth.y - unit * (6.4 * t - 7.6 * t * t)) }
            GameArt.line(context, [at(max(t - 0.05, 0)), at(t)], Tone(0xFFB04A).color(1 - t * 0.7), unit * 0.13)
        }
    }

    private func cone(_ context: GraphicsContext, _ view: TrailView, mouth: CGPoint, base: Double, scale: Double) {
        let p = GameArt.point, unit = view.unit * scale
        let shape = Path { path in
            path.move(to: p(mouth.x - unit * 8, base))
            path.addQuadCurve(to: p(mouth.x - unit * 1.05, mouth.y), control: p(mouth.x - unit * 2.4, base - (base - mouth.y) * 0.45))
            path.addQuadCurve(to: p(mouth.x + unit * 1.05, mouth.y + unit * 0.05), control: p(mouth.x, mouth.y + unit * 0.5))
            path.addQuadCurve(to: p(mouth.x + unit * 8, base), control: p(mouth.x + unit * 2.4, base - (base - mouth.y) * 0.45))
            path.closeSubpath()
        }
        context.fill(shape, with: .linearGradient(Gradient(colors: [Tone(0x5A2224).color, Tone(0x2E161C).color, Tone(0x6E2A20).color]), startPoint: mouth, endPoint: p(mouth.x, base)))
        var inside = context
        inside.clip(to: shape)
        for stream in 0..<5 {
            let side = (Double(stream) - 2) * 0.42, end = p(mouth.x + side * unit * 5.4, base)
            for (width, tone) in [(0.5, Tone(0xE8401A)), (0.24, Tone(0xFFD45A))] {
                inside.stroke(Path { path in
                    path.move(to: p(mouth.x + side * unit * 0.8, mouth.y - unit * 0.1))
                    path.addCurve(to: end, control1: p(mouth.x + side * unit * 1.2 + unit * 0.5, mouth.y + (base - mouth.y) * 0.35), control2: p(mouth.x + side * unit * 2.6 - unit * 0.5, mouth.y + (base - mouth.y) * 0.62))
                }, with: .color(tone.color(0.95)), style: StrokeStyle(lineWidth: unit * width * (0.7 + 0.16 * Double(stream % 3)), lineCap: .round))
            }
        }
        context.fill(GameArt.ellipse(p(mouth.x, mouth.y + unit * 0.08), unit * 2, unit * 0.5), with: .color(Tone(0xFFE27A).color))
    }

    private func lavafalls(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.2), slot: unit * 9, width: view.width) { index, x in
            let center = x + unit * (3 + 3 * GameArt.noise(index, 1521)), tall = unit * (2.6 + 1.6 * GameArt.noise(index, 1522))
            context.fill(GameArt.polygon([p(center - unit * 2.3, base), p(center - unit * 1.7, base - tall * 0.9), p(center - unit * 0.6, base - tall), p(center + unit * 0.7, base - tall * 0.97), p(center + unit * 1.9, base - tall * 0.84), p(center + unit * 2.5, base)]), with: .linearGradient(Gradient(colors: [Tone(0x3E2026).color, Tone(0x24131A).color]), startPoint: p(0, base - tall), endPoint: p(0, base)))
            GameArt.glow(context, p(center, base - unit * 0.3), unit * 2.3, Tone(0xFF6A1A), 0.8)
            context.fill(GameArt.polygon([p(center - unit * 0.3, base - tall * 0.98), p(center + unit * 0.34, base - tall * 0.97), p(center + unit * 0.52, base), p(center - unit * 0.5, base)]), with: .linearGradient(Gradient(colors: [Tone(0xFFE27A).color, Tone(0xFF6A1A).color]), startPoint: p(0, base - tall), endPoint: p(0, base)))
            for clot in 0..<5 {
                let t = (view.time * 0.3 + Double(clot) / 5).wrapped(1)
                context.fill(GameArt.ellipse(p(center + unit * 0.3 * (GameArt.noise(clot, 1523) - 0.5), base - tall * (0.95 - 0.92 * t)), unit * 0.24, unit * 0.44), with: .color(Tone(0xC93A12).color(0.8)))
            }
        }
    }

    /// Six-sided pillars of basalt.
    private func columns(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.42), slot: unit * 0.62, width: view.width) { index, x in
            let hill = 0.5 + 0.5 * sin(Double(index) * 0.21), tall = unit * (0.3 + 2.4 * hill * hill + 0.5 * GameArt.noise(index, 1531)), top = base - tall
            context.fill(Path(CGRect(x: x, y: top, width: unit * 0.63, height: tall + 2)), with: .linearGradient(Gradient(colors: [Tone(0x4A3238).color, Tone(0x1E1418).color]), startPoint: p(x, 0), endPoint: p(x + unit * 0.63, 0)))
            context.fill(GameArt.polygon([p(x, top), p(x + unit * 0.14, top - unit * 0.12), p(x + unit * 0.49, top - unit * 0.12), p(x + unit * 0.63, top), p(x + unit * 0.49, top + unit * 0.1), p(x + unit * 0.14, top + unit * 0.1)]), with: .color(Tone(0xA85A44).color))
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1541) {
        case ..<0.34:
            // A burnt tree, still smoldering.
            let tall = unit * (2 + 1.2 * GameArt.noise(index, 1542)), dark = Tone(0x140C10).color
            GameArt.line(context, [foot, p(foot.x + unit * 0.12, foot.y - tall * 0.55), p(foot.x - unit * 0.1, foot.y - tall)], dark, unit * 0.22)
            for branch in 0..<5 {
                let t = 0.38 + 0.12 * Double(branch), reach = (branch % 2 == 0 ? 1.0 : -1.0) * unit * (0.85 - 0.1 * Double(branch))
                let from = p(foot.x + unit * 0.06, foot.y - tall * t), tip = p(from.x + reach, from.y - unit * 0.55)
                GameArt.line(context, [from, p(from.x + reach / 2, from.y - unit * 0.12), tip], dark, unit * 0.1)
                GameArt.disc(context, tip, unit * 0.06, Tone(0xFF8A2B).color(0.6 + 0.4 * sin(view.time * 4 + Double(branch))))
            }
        case ..<0.56:
            // A vent, breathing steam.
            context.fill(GameArt.polygon([p(foot.x - unit * 0.95, foot.y + unit * 0.1), p(foot.x - unit * 0.32, foot.y - unit * 0.85), p(foot.x + unit * 0.32, foot.y - unit * 0.85), p(foot.x + unit * 0.95, foot.y + unit * 0.1)]), with: .linearGradient(Gradient(colors: [Tone(0x6A4448).color, Tone(0x24161B).color]), startPoint: p(foot.x, foot.y - unit), endPoint: foot))
            context.fill(GameArt.ellipse(p(foot.x, foot.y - unit * 0.84), unit * 0.64, unit * 0.2), with: .color(Tone(0xFFB04A).color))
            for puff in 0..<6 {
                let t = (view.time * 0.4 + Double(puff) / 6).wrapped(1)
                GameArt.disc(context, p(foot.x - unit * 0.9 * t + sin(Double(puff)) * unit * 0.15, foot.y - unit * (0.95 + 2.3 * t)), unit * (0.18 + 0.5 * t), Tone(0xE8C4B4).color(0.42 * (1 - t)))
            }
        case ..<0.78:
            // Obsidian, sharp and shining.
            for (offset, tall) in [(-0.45, 1.0), (0.42, 1.25), (0.0, 1.8)] {
                let x = foot.x + offset * unit, h = unit * tall
                context.fill(GameArt.polygon([p(x - unit * 0.36, foot.y + unit * 0.1), p(x - unit * 0.12, foot.y - h), p(x + unit * 0.08, foot.y + unit * 0.1)]), with: .color(Tone(0x5A4A66).color))
                context.fill(GameArt.polygon([p(x - unit * 0.12, foot.y - h), p(x + unit * 0.38, foot.y + unit * 0.1), p(x + unit * 0.08, foot.y + unit * 0.1)]), with: .color(Tone(0x1C1424).color))
                GameArt.line(context, [p(x - unit * 0.12, foot.y - h), p(x + unit * 0.07, foot.y - unit * 0.05)], Tone(0xFF9A5A).color(0.8), unit * 0.045)
            }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Cooled plates of rock with fire between them, and steam off the water.
            GameArt.row(view.scroll(1), slot: unit * 2.6, width: view.width) { index, x in
                let spot = p(x + unit * GameArt.noise(index, 1551), view.ground + unit * (1.5 + 6.6 * GameArt.noise(index, 1552))), wide = unit * (0.7 + 0.8 * GameArt.noise(index, 1553))
                GameArt.glow(context, spot, wide * 1.7, Tone(0xFF6A1A), 0.75)
                context.fill(GameArt.ellipse(spot, wide * 1.8, unit * 0.46), with: .color(Tone(0x1C1014).color))
                GameArt.line(context, [p(spot.x - wide * 0.6, spot.y), p(spot.x - wide * 0.1, spot.y - unit * 0.08), p(spot.x + wide * 0.2, spot.y + unit * 0.07), p(spot.x + wide * 0.6, spot.y)], Tone(0xFFB04A).color, unit * 0.06)
            }
            return
        }
        // Veins of lava, brighter and dimmer as they pulse.
        for (width, tone) in [(0.34, Tone(0xE8401A)), (0.14, Tone(0xFFD45A))] {
            var veins = Path()
            GameArt.row(view.scroll(1), slot: unit * 3.4, width: view.width) { index, x in
                var spot = p(x + unit * 2 * GameArt.noise(index, 1561), view.screen(view.from + x / unit).y + unit * 1.5)
                veins.move(to: spot)
                for step in 0..<6 {
                    let next = p(spot.x + unit * 2.2 * (GameArt.noise(index * 6 + step, 1562) - 0.42), spot.y + unit * (0.5 + 0.9 * GameArt.noise(index * 6 + step, 1563)))
                    veins.addLine(to: next)
                    if step == 1 || step == 3 {
                        veins.addLine(to: p(next.x - unit * 1.1, next.y + unit * 0.5))
                        veins.move(to: next)
                    }
                    spot = next
                }
            }
            context.stroke(veins, with: .color(tone.color(0.75 + 0.25 * sin(view.time * 1.7))), style: StrokeStyle(lineWidth: unit * width, lineCap: .round, lineJoin: .round))
        }
        GameArt.row(view.scroll(1), slot: unit * 9, width: view.width) { index, x in
            let spot = p(x + unit * 5 * GameArt.noise(index, 1571), view.screen(view.from + x / unit).y + unit * (4.2 + 2 * GameArt.noise(index, 1572)))
            GameArt.glow(context, spot, unit * 2.6, Tone(0xFF6A1A), 0.7)
            context.fill(GameArt.ellipse(spot, unit * 2.8, unit * 1.3), with: .linearGradient(Gradient(colors: [Tone(0xFFE27A).color, Tone(0xFF5A1A).color]), startPoint: p(0, spot.y - unit * 0.6), endPoint: p(0, spot.y + unit * 0.6)))
            for bubble in 0..<3 { let t = (view.time * 0.7 + Double(bubble) / 3).wrapped(1); context.stroke(GameArt.ellipse(p(spot.x + (Double(bubble) - 1) * unit * 0.7, spot.y), unit * 0.5 * t, unit * 0.34 * t), with: .color(Tone(0xFFF3B8).color(1 - t)), lineWidth: unit * 0.07) }
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        for index in 0..<34 {
            let near = GameArt.noise(index, 1581), x = view.width * 1.1 - (GameArt.noise(index, 1582) * view.width * 1.2 + view.scroll(0.5 * near) + view.time * 9).wrapped(view.width * 1.2)
            let y = view.height * 0.95 - (GameArt.noise(index, 1583) * view.height + view.time * unit * (0.8 + 1.8 * near)).wrapped(view.height)
            GameArt.disc(context, CGPoint(x: x + sin(view.time * 2 + Double(index)) * unit * 0.3, y: y), unit * (0.04 + 0.08 * near), Tone(index % 3 == 0 ? 0xFFE27A : 0xFF7A2A).color(0.55 + 0.4 * sin(view.time * 5 + Double(index))))
        }
        for index in 0..<16 {
            let x = view.width * 1.1 - (GameArt.noise(index, 1585) * view.width * 1.2 + view.scroll(0.4) + view.time * 10).wrapped(view.width * 1.2), y = (GameArt.noise(index, 1586) * view.height + view.time * unit * 0.8).wrapped(view.height)
            GameArt.disc(context, CGPoint(x: x, y: y), unit * 0.06, Tone(0xB8A4A4).color(0.5))
        }
    }

    /// A surge of lava.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, back = head.x - unit * 9
        GameArt.glow(context, p(head.x - unit * 1.4, head.y - unit), unit * 4, Tone(0xFF6A1A), 0.8)
        let body = Path { path in
            path.move(to: p(head.x, head.y + unit * 0.2))
            path.addCurve(to: p(head.x - unit * 1.6, head.y - unit * 2.4), control1: p(head.x + unit * 0.7, head.y - unit * 0.7), control2: p(head.x - unit * 0.1, head.y - unit * 2.3))
            var x = head.x - unit * 1.6
            var hump = 0
            while x > back {
                let lift = unit * (2.4 + 0.45 * sin(view.time * 4 + Double(hump) * 1.6))
                path.addQuadCurve(to: p(x - unit * 1.3, head.y - lift), control: p(x - unit * 0.65, head.y - lift - unit * 0.65))
                x -= unit * 1.3
                hump += 1
            }
            path.addLine(to: p(back, head.y + unit * 0.2))
            path.closeSubpath()
        }
        context.fill(body, with: .linearGradient(Gradient(colors: [Tone(0xFFF0A0).color, Tone(0xFF9A2A).color, Tone(0xD8330E).color]), startPoint: p(0, head.y - unit * 2.9), endPoint: p(0, head.y + unit * 0.2)))
        var inside = context
        inside.clip(to: body)
        for crust in 0..<16 {
            let x = head.x - (GameArt.noise(crust, 1591) * unit * 8 + view.time * unit * 0.4).wrapped(unit * 8), y = head.y - unit * 1.9 * GameArt.noise(crust, 1592)
            inside.fill(GameArt.polygon([p(x - unit * 0.5, y), p(x - unit * 0.15, y - unit * 0.26), p(x + unit * 0.45, y - unit * 0.12), p(x + unit * 0.2, y + unit * 0.24)]), with: .color(Tone(0x3A1410).color(0.85)))
        }
        for spit in 0..<9 {
            let t = (view.time * 1.4 + Double(spit) / 9).wrapped(1), n = GameArt.noise(spit, 1595)
            GameArt.disc(context, p(head.x - unit * (1.4 - 2.4 * t * n), head.y - unit * (2.1 + 2.6 * n * sin(t * .pi) - 1.9 * t)), unit * (0.17 - 0.08 * t), Tone(0xFFC04A).color)
        }
    }
}

/// Level 10. A bridge between floating islands, with a sea of clouds where the ground should be.
struct SkyIslandArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0xE4CDE8), surface: Tone(0xFFF4EC), shine: Tone(0xFFFFFF), joints: 0.8, ground: [],
                           water: [Tone(0xE8FBFF), Tone(0x9CDCF5), Tone(0x86B8F0), Tone(0xB4A4EC)], glint: Tone(0xFFFFFF))
    let spacing = 4.4

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit
        GameArt.fill(context, view.size, tones: [Tone(0x4A5CC4), Tone(0x8C8CE4), Tone(0xF0A8D4), Tone(0xFFD4B8), Tone(0xFFE9D0), Tone(0xF5C4DC)])
        GameArt.stars(context, view.size, bottom: view.height * 0.3, time: view.time, opacity: 0.75)
        // A ringed moon, and a rainbow through the clouds.
        let moon = p(view.width * 0.2, view.ground - unit * 9.6)
        GameArt.glow(context, moon, unit * 3.4, Tone(0xFFF4E0), 0.5)
        ring(context, moon, unit, front: false)
        context.fill(GameArt.ellipse(moon, unit * 2.3, unit * 2.3), with: .linearGradient(Gradient(colors: [Tone(0xFFF9EA).color, Tone(0xE8B4E0).color]), startPoint: p(moon.x - unit * 0.7, moon.y - unit), endPoint: p(moon.x + unit * 0.7, moon.y + unit)))
        ring(context, moon, unit, front: true)
        for (band, tone) in [Tone(0xFF7A8E), Tone(0xFFB45A), Tone(0xFFE97A), Tone(0x8CE89A), Tone(0x7CC4FF), Tone(0xB49AF5)].enumerated() {
            let r = unit * (9.6 - 0.34 * Double(band)), center = p(view.width * 0.95 - view.scroll(0.003), view.ground + unit * 1.5)
            context.stroke(Path { $0.addArc(center: center, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) }, with: .color(tone.color(0.55)), lineWidth: unit * 0.36)
        }
        clouds(context, view, y: view.ground - unit * 1.2, depth: 0.05, size: 1.5, tone: Tone(0xFFE4EC), shade: Tone(0xE8B4D8), salt: 1601)
        islands(context, view, depth: 0.09, size: 0.62, top: view.ground - unit * 5.4, spread: 3.4, salt: 1611)
        balloons(context, view)
        clouds(context, view, y: view.ground + unit * 0.9, depth: 0.16, size: 1.9, tone: Tone(0xFFF1F2), shade: Tone(0xF0BEDC), salt: 1621)
        islands(context, view, depth: 0.28, size: 1.15, top: view.ground - unit * 3, spread: 2.6, salt: 1631)
        clouds(context, view, y: view.ground + unit * 3.6, depth: 0.36, size: 2.3, tone: Tone(0xFFF8F6), shade: Tone(0xE4B8E4), salt: 1641)
    }

    private func ring(_ context: GraphicsContext, _ center: CGPoint, _ unit: Double, front: Bool) {
        var c = context
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: .degrees(-18))
        c.stroke(Path { path in
            for step in 0...30 {
                let a = (front ? 0 : .pi) + Double(step) / 30 * .pi, spot = CGPoint(x: cos(a) * unit * 2.05, y: sin(a) * unit * 0.5)
                if step == 0 { path.move(to: spot) } else { path.addLine(to: spot) }
            }
        }, with: .color(Tone(0xFFE4C4).color(0.9)), lineWidth: unit * 0.24)
    }

    /// Banks of cloud with flat, shaded feet.
    private func clouds(_ context: GraphicsContext, _ view: TrailView, y: Double, depth: Double, size: Double, tone: Tone, shade: Tone, salt: Int) {
        let p = GameArt.point, unit = view.unit * size
        var bank = Path()
        GameArt.row(view.scroll(depth) + view.time * 3, slot: unit * 0.95, width: view.width) { index, x in
            let r = unit * (0.62 + 0.62 * GameArt.noise(index, salt))
            bank.addPath(GameArt.ellipse(p(x + unit * 0.5, y + unit * 0.45 * GameArt.noise(index, salt + 1)), r * 2, r * 1.8))
        }
        context.fill(bank, with: .linearGradient(Gradient(colors: [tone.color, shade.color]), startPoint: p(0, y - unit), endPoint: p(0, y + unit * 1.3)))
        GameArt.fill(context, view.size, top: y + unit * 0.5, bottom: y + unit * 3.4, tones: [shade.mixed(with: tone, 0.35), tone])
    }

    /// Grassy on top, bare rock below, with a stream falling off the edge.
    private func islands(_ context: GraphicsContext, _ view: TrailView, depth: Double, size: Double, top: Double, spread: Double, salt: Int) {
        let p = GameArt.point, unit = view.unit * size
        GameArt.row(view.scroll(depth), slot: unit * 9, width: view.width) { index, x in
            let half = unit * (2.2 + 1.3 * GameArt.noise(index, salt)), center = p(x + unit * (3 + 3 * GameArt.noise(index, salt + 1)), top + view.unit * spread * (GameArt.noise(index, salt + 2) - 0.5) + sin(view.time * 0.6 + Double(index)) * unit * 0.12)
            // The fall drops away into the clouds.
            let spill = center.x + half * 0.55
            context.fill(GameArt.polygon([p(spill - unit * 0.16, center.y), p(spill + unit * 0.16, center.y), p(spill + unit * 0.34, center.y + unit * 5), p(spill - unit * 0.34, center.y + unit * 5)]), with: .linearGradient(Gradient(colors: [.white.opacity(0.95), Tone(0xD8F0FF).color(0)]), startPoint: p(0, center.y), endPoint: p(0, center.y + unit * 5)))
            context.fill(GameArt.polygon([p(center.x - half, center.y), p(center.x - half * 0.7, center.y + unit * 0.9), p(center.x - half * 0.42, center.y + unit * 1.1), p(center.x - half * 0.25, center.y + unit * 2.3), p(center.x, center.y + unit * 3.1), p(center.x + half * 0.2, center.y + unit * 1.9), p(center.x + half * 0.5, center.y + unit * 1.35), p(center.x + half * 0.72, center.y + unit * 0.7), p(center.x + half, center.y)]),
                         with: .linearGradient(Gradient(colors: [Tone(0xB98AA8).color, Tone(0x6E5A9C).color]), startPoint: p(center.x - half, center.y), endPoint: p(center.x + half * 0.5, center.y + unit * 3)))
            context.fill(GameArt.ellipse(center, half * 2.06, unit * 0.86), with: .linearGradient(Gradient(colors: [Tone(0xB4EC9A).color, Tone(0x5CB89A).color]), startPoint: p(0, center.y - unit * 0.4), endPoint: p(0, center.y + unit * 0.4)))
            for tree in 0..<4 {
                let foot = p(center.x + half * (Double(tree) - 1.7) * 0.42, center.y - unit * 0.08), h = unit * (0.9 + 0.8 * GameArt.noise(index * 4 + tree, salt + 4))
                GameArt.line(context, [foot, p(foot.x, foot.y - h * 0.6)], Tone(0x8A5A7A).color, unit * 0.12)
                GameArt.disc(context, p(foot.x, foot.y - h), h * 0.44, Tone([0xFF9AC0, 0x7CD8B0, 0xFFC4DA][(tree + index % 3 + 3) % 3]).color)
                GameArt.disc(context, p(foot.x - h * 0.13, foot.y - h * 1.12), h * 0.22, .white.opacity(0.35))
            }
            guard index % 2 == 0 else { return }
            // A little domed observatory.
            let hut = p(center.x + half * 0.28, center.y - unit * 0.05)
            context.fill(Path(CGRect(x: hut.x - unit * 0.5, y: hut.y - unit * 0.9, width: unit, height: unit * 0.92)), with: .color(Tone(0xFFF6EA).color))
            context.fill(Path { path in
                path.addArc(center: p(hut.x, hut.y - unit * 0.88), radius: unit * 0.58, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                path.closeSubpath()
            }, with: .color(Tone(0x6A7CE0).color))
            context.fill(Path(roundedRect: CGRect(x: hut.x - unit * 0.15, y: hut.y - unit * 0.55, width: unit * 0.3, height: unit * 0.57), cornerRadius: unit * 0.14), with: .color(Tone(0xFFC46B).color))
        }
    }

    private func balloons(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.13) + view.time * 5, slot: unit * 8, width: view.width) { index, x in
            let r = unit * (0.75 + 0.4 * GameArt.noise(index, 1651)), center = p(x + unit * 4 * GameArt.noise(index, 1652), view.ground - unit * (4.6 + 4.6 * GameArt.noise(index, 1653)) + sin(view.time * 0.7 + Double(index)) * unit * 0.2)
            let tones = [[Tone(0xFF6B7A), Tone(0xFFF1D6)], [Tone(0x6A7CE0), Tone(0xFFE27A)], [Tone(0x4AC4B0), Tone(0xFFF6EA)]][((index % 3) + 3) % 3]
            for rope in [-0.32, 0.32] { GameArt.line(context, [p(center.x + rope * r * 1.7, center.y + r * 0.8), p(center.x + rope * r * 0.6, center.y + r * 1.7)], Tone(0x7A5A6E).color, unit * 0.04) }
            context.fill(Path(roundedRect: CGRect(x: center.x - r * 0.26, y: center.y + r * 1.65, width: r * 0.52, height: r * 0.4), cornerRadius: r * 0.08), with: .color(Tone(0x9A6A4A).color))
            let bag = Path { path in
                path.move(to: p(center.x - r * 0.28, center.y + r * 1.2))
                path.addCurve(to: p(center.x, center.y - r), control1: p(center.x - r * 1.3, center.y + r * 0.35), control2: p(center.x - r * 1.1, center.y - r))
                path.addCurve(to: p(center.x + r * 0.28, center.y + r * 1.2), control1: p(center.x + r * 1.1, center.y - r), control2: p(center.x + r * 1.3, center.y + r * 0.35))
                path.closeSubpath()
            }
            context.fill(bag, with: .color(tones[0].color))
            var inside = context
            inside.clip(to: bag)
            for stripe in [-0.62, 0.0, 0.62] { inside.fill(GameArt.ellipse(p(center.x + stripe * r, center.y + r * 0.1), r * (stripe == 0 ? 0.42 : 0.3), r * 2.6), with: .color(tones[1].color)) }
            inside.fill(GameArt.ellipse(p(center.x - r * 0.4, center.y - r * 0.4), r * 0.4, r * 0.7), with: .color(.white.opacity(0.35)))
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1661) {
        case ..<0.36:
            // A crystal lamp.
            GameArt.line(context, [foot, p(foot.x, foot.y - unit * 1.7)], Tone(0xC4A4DC).color, unit * 0.15)
            GameArt.glow(context, p(foot.x, foot.y - unit * 2.1), unit * 1.5, Tone(0xBCE4FF), 0.75)
            RelicArt.draw(context, at: p(foot.x, foot.y - unit * 2.1), size: unit * 0.8, tone: Tone(0x8CC4FF))
        case ..<0.6:
            // Prayer flags between two poles.
            let span = unit * 3.2
            for x in [0, span] { GameArt.line(context, [p(foot.x + x, foot.y), p(foot.x + x, foot.y - unit * 2.4)], Tone(0xB08AC4).color, unit * 0.11) }
            for flag in 0..<7 {
                let t = (Double(flag) + 0.5) / 7, y = foot.y - unit * (2.3 - 2.2 * t * (1 - t)), x = foot.x + span * t, wave = sin(view.time * 4 + Double(flag)) * unit * 0.08
                context.fill(GameArt.polygon([p(x - unit * 0.18, y), p(x + unit * 0.18, y), p(x + unit * 0.18 + wave, y + unit * 0.5), p(x - unit * 0.18 + wave, y + unit * 0.42)]), with: .color(Tone([0xFF7A8E, 0xFFD45A, 0x7CD8B0, 0x7CB8FF, 0xFFFFFF][flag % 5]).color))
            }
        case ..<0.76:
            // An open archway.
            for side in [-0.75, 0.75] { GameArt.line(context, [p(foot.x + side * unit, foot.y + unit * 0.05), p(foot.x + side * unit, foot.y - unit * 2.1)], Tone(0xFFF1F4).color, unit * 0.34) }
            context.stroke(Path { $0.addArc(center: p(foot.x, foot.y - unit * 2.1), radius: unit * 0.75, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) }, with: .color(Tone(0xFFF1F4).color), lineWidth: unit * 0.34)
            GameArt.star(context, p(foot.x, foot.y - unit * 3.05), unit * 0.24, Tone(0xFFD45A).color)
        default: break
        }
    }

    /// The bridge's arches, open to the clouds below.
    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // The river runs through the clouds.
            GameArt.row(view.scroll(1.15), slot: unit * 3.3, width: view.width) { index, x in
                GameArt.cloud(context, p(x + unit * 2 * GameArt.noise(index, 1671), view.ground + unit * (2.2 + 6 * GameArt.noise(index, 1672))), unit * (2 + 1.6 * GameArt.noise(index, 1673)), Tone(0xFFFFFF), 0.85, salt: index)
            }
            return
        }
        let span = 5.2
        for index in Int((view.from / span).rounded(.down)) - 1...Int(view.to / span) + 1 {
            let left = view.screen(Double(index) * span), right = view.screen(Double(index + 1) * span), middle = view.screen((Double(index) + 0.5) * span)
            let deck = unit * 1.05, pier = unit * 0.5
            var stone = Path()
            stone.move(to: p(left.x, left.y + unit * 0.3))
            stone.addLine(to: p(middle.x, middle.y + unit * 0.3))
            stone.addLine(to: p(right.x, right.y + unit * 0.3))
            stone.addLine(to: p(right.x, right.y + unit * 5))
            stone.addLine(to: p(right.x - pier, right.y + unit * 4.4))
            stone.addCurve(to: p(left.x + pier, left.y + unit * 4.4), control1: p(right.x - pier, middle.y + deck - unit * 0.35), control2: p(left.x + pier, middle.y + deck - unit * 0.35))
            stone.addLine(to: p(left.x, left.y + unit * 5))
            stone.closeSubpath()
            context.fill(stone, with: .linearGradient(Gradient(colors: [Tone(0xFFF1EC).color, Tone(0xE4C4E4).color, Tone(0xB49AD8).color]), startPoint: p(0, middle.y), endPoint: p(0, middle.y + unit * 5)))
            context.stroke(Path { path in
                path.move(to: p(left.x + pier, left.y + unit * 4.4))
                path.addCurve(to: p(right.x - pier, right.y + unit * 4.4), control1: p(left.x + pier, middle.y + deck - unit * 0.35), control2: p(right.x - pier, middle.y + deck - unit * 0.35))
            }, with: .color(Tone(0xC49AD0).color), lineWidth: unit * 0.13)
            GameArt.star(context, p(left.x, left.y + unit * 1.9), unit * 0.22, Tone(0xFFD45A).color)
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit
        // Clouds drifting between you and the camera, low enough to keep the trail clear.
        GameArt.row(view.scroll(1.3) + view.time * 6, slot: unit * 7, width: view.width) { index, x in
            GameArt.cloud(context, p(x + unit * 4 * GameArt.noise(index, 1681), view.height + unit * ((view.isShort ? 1.6 : -0.2) - 2.2 * GameArt.noise(index, 1682))), unit * (5 + 2.5 * GameArt.noise(index, 1683)), Tone(0xFFFFFF), 0.9, salt: index)
        }
        for index in 0..<18 {
            let x = (GameArt.noise(index, 1685) * view.width * 1.2 - view.scroll(0.4)).wrapped(view.width * 1.2) - view.width * 0.1, y = view.ground - unit * 9 * GameArt.noise(index, 1686) + sin(view.time + Double(index)) * unit * 0.3
            GameArt.star(context, p(x, y), unit * 0.09 * (0.5 + 0.5 * abs(sin(view.time * 1.6 + Double(index)))), Tone(0xFFF6D2).color(0.9))
        }
    }

    /// A thunderhead with a temper.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, middle = p(head.x - unit * 2.2, head.y - unit * 3.3 + sin(view.time * 2) * unit * 0.15)
        let isFlashing = sin(view.time * 7) > 0.55 || sin(view.time * 11) > 0.8
        if isFlashing {
            GameArt.glow(context, middle, unit * 4.5, Tone(0xE4D4FF), 0.8)
            for bolt in [-0.9, 0.7] {
                let x = middle.x + bolt * unit
                GameArt.line(context, [p(x, middle.y + unit * 0.9), p(x - unit * 0.35, middle.y + unit * 1.8), p(x + unit * 0.15, middle.y + unit * 1.85), p(x - unit * 0.2, head.y + unit * 0.1)], Tone(0xFFF3A0).color, unit * 0.17)
            }
        }
        for puff in 0..<18 {
            let a = Double(puff) * 2.4, far = Double(puff) / 18, r = unit * (1.05 + 0.4 * GameArt.noise(puff, 1691) - 0.3 * far)
            let center = p(middle.x + cos(a) * far * unit * 2.1, middle.y + sin(a) * far * unit * 0.95 + sin(view.time * 3 + Double(puff)) * unit * 0.07)
            context.fill(GameArt.ellipse(center, r * 2, r * 1.9), with: .linearGradient(Gradient(colors: [Tone(isFlashing ? 0x9A8CD0 : 0x6E64A4).color, Tone(0x2E2A5C).color]), startPoint: p(center.x, center.y - r), endPoint: p(center.x, center.y + r)))
        }
        for eye in [0.0, 1.05] {
            let center = p(middle.x + unit * (0.35 + eye), middle.y - unit * 0.1)
            context.fill(GameArt.ellipse(center, unit * 0.62, unit * 0.62), with: .color(.white))
            GameArt.disc(context, p(center.x + unit * 0.1, center.y + unit * 0.04), unit * 0.15, Tone(0x1C1838).color)
            let inner = eye == 0 ? 1.0 : -1.0
            GameArt.line(context, [p(center.x - inner * unit * 0.4, center.y - unit * 0.48), p(center.x + inner * unit * 0.34, center.y - unit * 0.2)], Tone(0x1C1838).color, unit * 0.17)
        }
        context.stroke(Path { path in
            path.move(to: p(middle.x + unit * 0.4, middle.y + unit * 0.72))
            path.addQuadCurve(to: p(middle.x + unit * 1.35, middle.y + unit * 0.72), control: p(middle.x + unit * 0.88, middle.y + unit * 0.36))
        }, with: .color(Tone(0x1C1838).color), style: StrokeStyle(lineWidth: unit * 0.13, lineCap: .round))
    }
}
