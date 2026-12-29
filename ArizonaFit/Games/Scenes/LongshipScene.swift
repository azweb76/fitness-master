import SwiftUI

/// Four dragon ships racing down a fjord at first light.
struct LongshipScene {
    let game: LongshipGame

    func draw(in context: GraphicsContext, size: CGSize) {
        let p = GameArt.point, time = game.elapsed, distance = game.distance
        let upright = size.height > size.width
        let unit = max(size.width / 15, min(size.height / 9, size.width / 24))
        let shore = size.height * (upright ? 0.44 : 0.42)

        GameArt.fill(context, size, bottom: shore + unit, tones: [Tone(0x2C5D8F), Tone(0x6FA3BF), Tone(0xF6C99B), Tone(0xFFE6BD)])
        let sun = p(size.width * 0.6, shore - unit * 1.3)
        GameArt.glow(context, sun, size.width * (upright ? 0.8 : 0.4), Tone(0xFFF1C4), 0.95)
        GameArt.disc(context, sun, unit * 0.85, Tone(0xFFFBEA).color)
        GameArt.clouds(context, size, from: size.height * 0.2, to: shore - unit * 3, count: 5, width: unit * 5, offset: distance * 0.6 + time * 2, tone: Tone(0xFFE9D6), opacity: 0.6, salt: 4)

        // Fjord walls: snow caps far off, dark pines close by.
        let peaks = GameArt.ridge(size, base: shore, height: unit * 5.4, step: unit * 3.6, offset: distance * 1.1, salt: 2, sharpness: 0.95)
        GameArt.fillRidge(context, peaks, bottom: shore, top: Tone(0x7C93B8), foot: Tone(0xD8C3BE))
        snow(context, peaks, base: shore, unit: unit)
        GameArt.fillRidge(context, GameArt.ridge(size, base: shore, height: unit * 3.2, step: unit * 4.2, offset: distance * 2.6, salt: 12, sharpness: 0.6), bottom: shore, top: Tone(0x40607E), foot: Tone(0x86929F))
        let bank = GameArt.ridge(size, base: shore, height: unit * 1.3, step: unit * 3, offset: distance * 5.5, salt: 22, sharpness: 0.2)
        pines(context, size, shore: shore, unit: unit, offset: distance * 5.5)
        GameArt.fillRidge(context, bank, bottom: shore + unit * 0.12, top: Tone(0x2F5A4C), foot: Tone(0x1E3F3C))
        GameArt.fill(context, size, top: shore - unit * 0.9, bottom: shore + unit * 0.3, tonesWithOpacity: [(Tone(0xFFE9CC), 0), (Tone(0xFFE9CC), 0.5), (Tone(0xFFE9CC), 0)])

        water(context, size, shore: shore, unit: unit, sun: sun)

        // Lanes from the far bank to the near one. Yours is the closest.
        let lanes = upright ? [0.10, 0.27, 0.47, 0.75] : [0.12, 0.29, 0.5, 0.82]
        let depth: Double = size.height - shore
        let playerX = size.width * (upright ? 0.46 : 0.42)
        for rival in game.rivals.sorted(by: { $0.id > $1.id }) {
            let lane = [2, 1, 0][rival.id]
            let scale = 0.52 + 0.17 * Double(lane)
            let x = playerX + (rival.distance - distance) * unit * 0.62 * scale
            let spot = p(x, shore + depth * lanes[lane])
            if x < -unit * 3.4 * scale || x > size.width + unit * 3.4 * scale {
                marker(context, size, rival, y: spot.y, unit: unit)
            } else {
                let rate = 25 + 2 * Double(rival.id)
                ShipArt(style: rival.id, strokes: time * rate / 60 + rival.phase, speed: rival.speed / LongshipGame.cruise, time: time + rival.phase)
                    .draw(context, at: spot, unit: unit * scale)
            }
        }
        finish(context, size, shore: shore, playerX: playerX, unit: unit)
        ShipArt(style: 3, strokes: game.strokes, speed: game.speed / LongshipGame.cruise, time: time)
            .draw(context, at: p(playerX, shore + depth * lanes[3]), unit: unit * (upright ? 1.16 : 1.05))
        GameArt.fill(context, size, top: size.height * 0.88, tonesWithOpacity: [(Tone(0x0B2338), 0), (Tone(0x0B2338), 0.55)])
    }

    private func snow(_ context: GraphicsContext, _ outline: [CGPoint], base: Double, unit: Double) {
        guard outline.count > 2 else { return }
        for index in 1..<(outline.count - 1) {
            let peak = outline[index]
            guard base - peak.y > unit * 2.7, peak.y <= outline[index - 1].y, peak.y <= outline[index + 1].y else { continue }
            let depth = min((base - peak.y) * 0.34, unit * 1.7)
            func along(_ step: Int) -> CGPoint {
                // Follow the slope down until the snow line.
                var spot = peak, at = index
                while at + step > 0, at + step < outline.count, outline[at + step].y - peak.y < depth, outline[at + step].y >= spot.y { at += step; spot = outline[at] }
                return spot
            }
            let left = along(-1), right = along(1)
            guard right.x - left.x > unit * 0.2 else { continue }
            let low = max(left.y, right.y) + unit * 0.1, third: Double = (right.x - left.x) / 4
            let cap = outline.filter { $0.x >= left.x && $0.x <= right.x }
            let edge = [GameArt.point(right.x - third * 0.7, low + unit * 0.12), GameArt.point(right.x - third * 1.4, low - unit * 0.26), GameArt.point(left.x + third * 1.7, low + unit * 0.22), GameArt.point(left.x + third * 0.8, low - unit * 0.18)]
            context.fill(GameArt.polygon(cap + edge), with: .color(.white.opacity(0.88)))
        }
    }

    private func pines(_ context: GraphicsContext, _ size: CGSize, shore: Double, unit: Double, offset: Double) {
        let p = GameArt.point, slot = unit * 0.62
        let first = Int((offset / slot).rounded(.down)) - 1
        var trees = Path()
        for index in first...(first + Int(size.width / slot) + 3) where GameArt.noise(index, 25) < 0.78 {
            let x = (Double(index) + GameArt.noise(index, 26)) * slot - offset
            let height = unit * (1.1 + 1.2 * GameArt.noise(index, 27)), foot = shore - unit * 0.35
            for tier in 0..<3 {
                let t = Double(tier) / 3, half = unit * (0.34 - 0.08 * Double(tier))
                trees.move(to: p(x - half, foot - height * t))
                trees.addLine(to: p(x, foot - height * (t + 0.5)))
                trees.addLine(to: p(x + half, foot - height * t))
                trees.closeSubpath()
            }
        }
        context.fill(trees, with: .linearGradient(Gradient(colors: [Tone(0x4A7C6B).color, Tone(0x21483F).color]), startPoint: p(0, shore - unit * 2.6), endPoint: p(0, shore)))
    }

    private func water(_ context: GraphicsContext, _ size: CGSize, shore: Double, unit: Double, sun: CGPoint) {
        let p = GameArt.point
        GameArt.fill(context, size, top: shore, tones: [Tone(0xF3CFA4), Tone(0x7FB0B8), Tone(0x2F7F97), Tone(0x1B5B7C), Tone(0x113F61)])
        let depth: Double = size.height - shore
        // Sun glitter, then waves that slide by faster the nearer they are.
        for index in 0..<26 {
            let t = pow(Double(index) / 26, 1.5), y = shore + depth * t
            let wide = unit * (0.6 + 4.2 * t) * (0.5 + 0.5 * abs(sin(game.elapsed * 1.7 + Double(index) * 1.9)))
            context.fill(GameArt.ellipse(p(sun.x + sin(Double(index) * 5) * unit * 0.4, y), wide, unit * (0.05 + 0.12 * t)), with: .color(Tone(0xFFF6D8).color(0.55 * (1 - t * 0.75))))
        }
        for row in 0..<13 {
            let t = pow((Double(row) + 0.6) / 13, 1.35), y = shore + depth * t
            let length = unit * (0.7 + 2.6 * t), slot = length * 2.1
            let offset = game.distance * unit * (0.2 + 0.75 * t) + Double(row) * 37
            let first = Int((offset / slot).rounded(.down)) - 1
            var waves = Path()
            for index in first...(first + Int(size.width / slot) + 3) {
                let x = (Double(index) + 0.8 * GameArt.noise(index, 30 + row)) * slot - offset
                let crest = y + sin(game.elapsed * 1.5 + Double(index) * 2 + Double(row)) * unit * 0.05
                waves.move(to: p(x, crest))
                waves.addQuadCurve(to: p(x + length * 0.5, crest), control: p(x + length * 0.25, crest - unit * 0.14 * (0.4 + t)))
                waves.addQuadCurve(to: p(x + length, crest), control: p(x + length * 0.75, crest + unit * 0.1 * (0.4 + t)))
            }
            context.stroke(waves, with: .color(Tone(row % 3 == 0 ? 0x0E3B58 : 0xDDF3F4).color(row % 3 == 0 ? 0.25 : 0.3)), style: StrokeStyle(lineWidth: unit * (0.025 + 0.07 * t), lineCap: .round))
        }
    }

    /// A rival off the edge of the screen: its shield, and how far away it is.
    private func marker(_ context: GraphicsContext, _ size: CGSize, _ rival: LongshipGame.Rival, y: Double, unit: Double) {
        let ahead = rival.distance > game.distance, metres = Int(abs(rival.distance - game.distance).rounded())
        let r = max(unit * 0.5, 13), x = ahead ? size.width - r * 1.7 : r * 1.7
        let tone = ShipArt.sails[rival.id].0
        GameArt.disc(context, GameArt.point(x, y), r * 1.12, Tone(0x3B2A20).color)
        GameArt.disc(context, GameArt.point(x, y), r, tone.color)
        GameArt.label(context, "\(metres)", at: GameArt.point(x, y), size: r * 0.95, color: .white)
        let tip = x + (ahead ? 1 : -1) * r * 1.6, back = x + (ahead ? 1 : -1) * r * 1.2
        context.fill(GameArt.polygon([GameArt.point(tip, y), GameArt.point(back, y - r * 0.4), GameArt.point(back, y + r * 0.4)]), with: .color(tone.color))
    }

    private func finish(_ context: GraphicsContext, _ size: CGSize, shore: Double, playerX: Double, unit: Double) {
        let p = GameArt.point
        let left = game.raceDistance - game.distance
        let far = playerX + (left + 6) * unit * 0.4, near = playerX + (left + 6) * unit * 0.72
        guard far < size.width + unit * 3, near > -unit * 3 else { return }
        let depth: Double = size.height - shore
        for step in 0...9 {
            let t = Double(step) / 9, x = far + (near - far) * t, y = shore + depth * (0.05 + 0.86 * t), r = unit * (0.1 + 0.2 * t)
            GameArt.disc(context, p(x, y), r, step % 2 == 0 ? Tone(0xE23B45).color : .white)
        }
        for (x, y, scale) in [(far, shore + depth * 0.05, 0.6)] {
            GameArt.line(context, [p(x, y), p(x, y - unit * 4 * scale)], Tone(0x4A3426).color, unit * 0.2 * scale)
            let wave = sin(game.elapsed * 4) * unit * 0.15
            context.fill(GameArt.polygon([p(x, y - unit * 4 * scale), p(x + unit * 2.2 * scale, y - unit * 3.5 * scale + wave), p(x, y - unit * 2.8 * scale)]), with: .color(Tone(0xE23B45).color))
        }
    }
}

/// A dragon ship from the side, heading right. The origin is at the waterline amidships and it is about 6.4 units long.
struct ShipArt {
    /// Sail stripe and pale stripe for each rival, then for you.
    static let sails: [(Tone, Tone)] = [(Tone(0x3E7C59), Tone(0xE9E2C6)), (Tone(0x3B5F9E), Tone(0xE8E4D4)), (Tone(0x6A4A8C), Tone(0xE9DCC8)), (Tone(0xD23B32), Tone(0xFFF3DC))]

    let style: Int
    let strokes: Double
    let speed: Double
    let time: Double

    func draw(_ base: GraphicsContext, at waterline: CGPoint, unit: Double) {
        let p = GameArt.point
        var c = base
        let phase = strokes.wrapped(1)
        // The hull lifts and surges with each pull.
        let surge = sin(phase * 2 * .pi) * 0.09 * min(speed, 1.4)
        let bob = sin(time * 1.3) * 0.05 + surge * 0.4
        c.translateBy(x: waterline.x + surge * unit, y: waterline.y)
        c.scaleBy(x: unit, y: unit)

        reflection(c)
        var ship = c
        ship.translateBy(x: 0, y: bob)
        ship.rotate(by: .degrees(sin(time * 1.1) * 0.9 - surge * 8))
        oars(ship, phase: phase, far: true)
        sail(ship)
        hull(ship)
        oars(ship, phase: phase, far: false)
        foam(c, phase: phase)
        _ = p
    }

    private var hullShape: Path {
        let p = GameArt.point
        return Path { path in
            path.move(to: p(-3.1, -1.25))
            path.addCurve(to: p(-1.9, -0.52), control1: p(-2.85, -0.85), control2: p(-2.5, -0.56))
            path.addCurve(to: p(1.9, -0.52), control1: p(-0.7, -0.42), control2: p(0.7, -0.42))
            path.addCurve(to: p(3.05, -1.35), control1: p(2.5, -0.58), control2: p(2.85, -0.9))
            path.addCurve(to: p(1.7, 0.28), control1: p(3.0, -0.4), control2: p(2.5, 0.16))
            path.addLine(to: p(-1.7, 0.28))
            path.addCurve(to: p(-3.1, -1.25), control1: p(-2.6, 0.16), control2: p(-3.05, -0.4))
            path.closeSubpath()
        }
    }

    private func reflection(_ c: GraphicsContext) {
        c.fill(GameArt.ellipse(GameArt.point(0, 0.36), 6.2, 0.62), with: .color(Tone(0x0B2A40).color(0.42)))
        c.fill(GameArt.ellipse(GameArt.point(0.1, 0.72), 3.4, 0.5), with: .color(Self.sails[style].0.color(0.18)))
    }

    private func hull(_ c: GraphicsContext) {
        let p = GameArt.point
        // Dragon's neck and head at the bow, and a curled stern.
        let neck = Path { path in
            path.move(to: p(2.6, -0.75))
            path.addCurve(to: p(3.35, -2.1), control1: p(3.05, -1.1), control2: p(3.0, -1.7))
        }
        c.stroke(neck, with: .linearGradient(Gradient(colors: [Tone(0x7A4524).color, Tone(0xB87436).color]), startPoint: p(2.6, -0.8), endPoint: p(3.3, -2.1)), style: StrokeStyle(lineWidth: 0.3, lineCap: .round))
        c.fill(Path { path in
            path.move(to: p(3.16, -2.2))
            path.addQuadCurve(to: p(3.5, -2.45), control: p(3.22, -2.5))
            path.addLine(to: p(3.98, -2.2))
            path.addLine(to: p(3.62, -2.12))
            path.addLine(to: p(3.92, -1.98))
            path.addQuadCurve(to: p(3.22, -1.95), control: p(3.5, -1.86))
            path.closeSubpath()
        }, with: .color(Tone(0xC9853F).color))
        for spike in 0..<4 {
            let t = Double(spike) / 3
            let root = p(3.18 - 0.28 * t, -2.35 + 0.9 * t)
            c.fill(GameArt.polygon([p(root.x + 0.04, root.y - 0.1), p(root.x - 0.24, root.y - 0.08), p(root.x + 0.02, root.y + 0.12)]), with: .color(Self.sails[style].0.color))
        }
        GameArt.disc(c, p(3.5, -2.27), 0.05, Tone(0xFFE36A).color)
        c.stroke(Path { path in
            path.move(to: p(-2.75, -0.8))
            path.addCurve(to: p(-3.05, -2.0), control1: p(-3.25, -1.1), control2: p(-3.45, -1.7))
            path.addQuadCurve(to: p(-2.8, -1.7), control: p(-2.7, -2.1))
        }, with: .color(Tone(0x8A5028).color), style: StrokeStyle(lineWidth: 0.2, lineCap: .round))

        // Planks.
        c.fill(hullShape, with: .linearGradient(Gradient(colors: [Tone(0xB46C36).color, Tone(0x7C4524).color, Tone(0x4A2816).color]), startPoint: p(0, -0.9), endPoint: p(0, 0.28)))
        var inside = c
        inside.clip(to: hullShape)
        for plank in 0..<4 {
            let y = -0.34 + 0.17 * Double(plank)
            inside.stroke(Path { path in
                path.move(to: p(-3.2, y - 0.75))
                path.addCurve(to: p(3.2, y - 0.8), control1: p(-1.9, y + 0.12), control2: p(1.9, y + 0.12))
            }, with: .color(Tone(0x2E170C).color(0.5)), lineWidth: 0.035)
        }
        inside.fill(Path(CGRect(x: -3.2, y: 0.1, width: 6.4, height: 0.3)), with: .color(Tone(0x0E3550).color(0.45)))

        // Rowers behind the rail, and a row of shields on it.
        let phase = strokes.wrapped(1), lean = -cos(phase * 2 * .pi) * 0.16
        for seat in 0..<6 {
            let x = -1.75 + 0.68 * Double(seat)
            let head = p(x + lean, -0.98)
            GameArt.line(c, [p(x, -0.52), p(x + lean * 0.8, -0.82)], Tone(seat % 2 == 0 ? 0x5B6E7E : 0x7A5B46).color, 0.24)
            GameArt.disc(c, head, 0.125, Tone(0xE8B48C).color)
            c.fill(Path { path in
                path.addArc(center: p(head.x, head.y - 0.02), radius: 0.145, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                path.closeSubpath()
            }, with: .color(Tone(0xB9C2CC).color))
            GameArt.line(c, [p(head.x + 0.02, head.y + 0.08), p(head.x + 0.05, head.y + 0.15)], Tone(seat % 3 == 0 ? 0xD98A3A : 0x8A4F2A).color, 0.11)
        }
        let (stripe, pale) = Self.sails[style]
        for shield in 0..<7 {
            let center = p(-2.05 + 0.68 * Double(shield), -0.4 + 0.012 * pow(Double(shield) - 3, 2) * -1)
            GameArt.disc(c, center, 0.255, Tone(0x3A2316).color)
            GameArt.disc(c, center, 0.22, shield % 2 == 0 ? stripe.color : pale.color)
            GameArt.line(c, [p(center.x - 0.15, center.y), p(center.x + 0.15, center.y)], (shield % 2 == 0 ? pale : stripe).color(0.85), 0.05)
            GameArt.line(c, [p(center.x, center.y - 0.15), p(center.x, center.y + 0.15)], (shield % 2 == 0 ? pale : stripe).color(0.85), 0.05)
            GameArt.disc(c, center, 0.075, Tone(0xE4C368).color)
        }
    }

    private func sail(_ c: GraphicsContext) {
        let p = GameArt.point
        let belly = 0.34 + 0.05 * sin(time * 1.7) + 0.16 * min(speed, 1.5)
        GameArt.line(c, [p(0, -0.5), p(0, -4.05)], Tone(0x5E3A22).color, 0.14)
        GameArt.line(c, [p(0, -3.95), p(2.7, -0.95)], Tone(0x3A2A20).color(0.7), 0.025)
        GameArt.line(c, [p(0, -3.95), p(-2.7, -0.95)], Tone(0x3A2A20).color(0.7), 0.025)
        let cloth = Path { path in
            path.move(to: p(-1.35, -3.7))
            path.addLine(to: p(1.35, -3.7))
            path.addQuadCurve(to: p(1.45, -1.55), control: p(1.45 + belly * 1.6, -2.7))
            path.addQuadCurve(to: p(-1.2, -1.55), control: p(0.15 + belly, -1.2))
            path.addQuadCurve(to: p(-1.35, -3.7), control: p(-1.2 + belly * 1.4, -2.7))
            path.closeSubpath()
        }
        let (stripe, pale) = Self.sails[style]
        c.fill(cloth, with: .color(pale.color))
        var inside = c
        inside.clip(to: cloth)
        for band in 0..<4 {
            let x = -1.32 + 0.78 * Double(band)
            inside.fill(Path { path in
                path.move(to: p(x, -3.75))
                path.addQuadCurve(to: p(x + 0.05, -1.1), control: p(x + belly * 1.5, -2.6))
                path.addLine(to: p(x + 0.45, -1.1))
                path.addQuadCurve(to: p(x + 0.4, -3.75), control: p(x + 0.4 + belly * 1.5, -2.6))
                path.closeSubpath()
            }, with: .color(stripe.color))
        }
        // Light through the cloth, and the shaded belly.
        inside.fill(Path(CGRect(x: -2, y: -3.8, width: 4.6, height: 2.8)), with: .linearGradient(
            Gradient(colors: [Tone(0xFFF4D0).color(0.32), Tone(0x20162A).color(0.02), Tone(0x20162A).color(0.32)]), startPoint: p(-1.4, -3.6), endPoint: p(1.9, -1.5)))
        GameArt.line(c, [p(-1.5, -3.72), p(1.5, -3.72)], Tone(0x5E3A22).color, 0.12)
        let flutter = sin(time * 6) * 0.08
        c.fill(GameArt.polygon([p(0, -4.35), p(0.85, -4.2 + flutter), p(0, -4.02)]), with: .color(stripe.color))
        GameArt.line(c, [p(0, -4.0), p(0, -4.38)], Tone(0x5E3A22).color, 0.08)
    }

    /// One stroke: the blades enter near the bow, pull back through the water, lift and return.
    private func oars(_ c: GraphicsContext, phase: Double, far: Bool) {
        let p = GameArt.point
        let pull = -cos(phase * 2 * .pi), inWater = sin(phase * 2 * .pi) >= 0
        let wood = far ? Tone(0x5A3A22) : Tone(0xD9A05B)
        for oar in 0..<6 {
            let x = -1.65 + 0.68 * Double(oar)
            let grip = p(x, far ? -0.5 : -0.24)
            let sweep = -pull * 0.62, blade = p(x + sweep, (far ? 0.02 : 0.5) + (inWater ? 0 : -0.34 * abs(sin(phase * 2 * .pi))))
            GameArt.line(c, [grip, blade], wood.color, 0.06)
            GameArt.line(c, [p(blade.x - sweep * 0.12, blade.y - 0.1), p(blade.x + sweep * 0.08, blade.y + 0.08)], wood.mixed(with: Tone(0xFFFFFF), 0.15).color, 0.15)
            if inWater, !far, speed > 0.1 {
                let splash = sin(phase * 2 * .pi)
                c.fill(GameArt.ellipse(p(blade.x, blade.y + 0.1), 0.34 + 0.3 * splash, 0.1), with: .color(.white.opacity(0.65 * splash)))
                for drop in 0..<3 { GameArt.disc(c, p(blade.x - 0.14 + 0.14 * Double(drop), blade.y - 0.26 * splash * GameArt.noise(oar * 3 + drop, 8)), 0.032, .white.opacity(0.8 * splash)) }
            }
        }
    }

    private func foam(_ c: GraphicsContext, phase: Double) {
        let p = GameArt.point, strength = min(speed, 1.6) / 1.6
        guard strength > 0.02 else { return }
        for index in 0..<14 {
            let t = (Double(index) / 14 + time * 0.45 * max(speed, 0.2)).wrapped(1)
            let x = 2.75 - t * (6.2 + 3 * strength)
            let y = 0.27 + 0.16 * t + 0.05 * sin(Double(index) * 3)
            c.fill(GameArt.ellipse(p(x, y), 0.4 + 0.75 * t, 0.09 + 0.1 * (1 - t)), with: .color(.white.opacity(0.62 * strength * (1 - t * 0.85))))
        }
        // The bow wave.
        c.fill(Path { path in
            path.move(to: p(1.7, 0.34))
            path.addQuadCurve(to: p(2.95, 0.12 - 0.22 * strength), control: p(2.5, 0.3))
            path.addQuadCurve(to: p(3.35, 0.34), control: p(3.2, 0.1))
            path.closeSubpath()
        }, with: .color(.white.opacity(0.75 * strength)))
    }
}
