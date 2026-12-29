import SwiftUI

/// A lonely road past the graveyard. The night turns to sunrise as you hold out.
struct ZombieChaseScene {
    let game: ZombieChaseGame

    func draw(in context: GraphicsContext, size: CGSize) {
        let p = GameArt.point, time = game.elapsed, night = game.night
        let upright = size.height > size.width
        let unit = max(size.width / 11, min(size.height / 8, size.width / 19))
        let ground = size.height * (upright ? 0.66 : 0.76)
        let riderX = size.width * (upright ? 0.68 : 0.64)
        let distance = game.distance
        // Dark for most of the night, then the sky catches light.
        let dawn = ((night - 0.55) / 0.45).clamped(to: 0...1)

        GameArt.fill(context, size, bottom: ground + unit, tones: [
            Tone.along([Tone(0x070B1F), Tone(0x142850), Tone(0x3E6FB0)], dawn), Tone.along([Tone(0x10203F), Tone(0x4A4580), Tone(0x9FB6DA)], dawn),
            Tone.along([Tone(0x1D3A54), Tone(0xB0607A), Tone(0xFFB27A)], dawn), Tone.along([Tone(0x2F5B60), Tone(0xF29070), Tone(0xFFE0A0)], dawn)])
        GameArt.stars(context, size, bottom: ground, time: time, opacity: 0.9 * (1 - dawn))
        let moon = p(size.width * 0.3, size.height * (0.37 + 0.26 * night)), moonRadius = min(size.width, size.height) * 0.12
        let moonlight = 1 - dawn * 0.9
        GameArt.glow(context, moon, moonRadius * 3.4, Tone(0xCFE8D8), 0.5 * moonlight)
        GameArt.disc(context, moon, moonRadius, Tone(0xF3F1D8).color(moonlight))
        for crater in 0..<5 {
            GameArt.disc(context, p(moon.x + (GameArt.noise(crater, 3) - 0.5) * moonRadius * 1.2, moon.y + (GameArt.noise(crater, 4) - 0.5) * moonRadius * 1.2),
                         moonRadius * (0.08 + 0.12 * GameArt.noise(crater, 5)), Tone(0xCFCDB0).color(0.55 * moonlight))
        }
        if dawn > 0 {
            let sun = p(size.width * 0.8, ground - unit * (4.2 * dawn - 1.2))
            GameArt.glow(context, sun, size.width * 0.75, Tone(0xFFE3A0), 0.85 * dawn)
            GameArt.disc(context, sun, unit * 1.1, Tone(0xFFF6D8).color(dawn))
        }
        GameArt.clouds(context, size, from: size.height * 0.24, to: size.height * 0.44, count: 5, width: unit * 5, offset: distance * 0.8 + time * 4,
                       tone: Tone(0x32466B).mixed(with: Tone(0xFFC3A6), dawn), opacity: 0.55, salt: 23)

        let shadow = Tone(0x0B1626).mixed(with: Tone(0x5A4560), dawn)
        let far = Tone(0x1C3850).mixed(with: Tone(0xB27C88), dawn), middle = Tone(0x11273A).mixed(with: Tone(0x7F5A72), dawn)
        GameArt.fillRidge(context, GameArt.ridge(size, base: ground, height: unit * 3.2, step: unit * 5, offset: distance * 2, salt: 5, sharpness: 0.1), bottom: size.height, top: far, foot: far)
        house(context, size, ground: ground - unit * 1.2, unit: unit, offset: distance * 3.2, tone: middle)
        GameArt.fillRidge(context, GameArt.ridge(size, base: ground, height: unit * 1.7, step: unit * 4, offset: distance * 5, salt: 15, sharpness: 0.1), bottom: size.height, top: middle, foot: middle)
        trees(context, size, ground: ground, unit: unit, offset: distance * 9, tone: shadow)
        graves(context, size, ground: ground, unit: unit, offset: distance * 16, tone: shadow, dawn: dawn)
        fog(context, size, ground: ground, unit: unit, opacity: 0.34 * (1 - dawn * 0.6), salt: 1)

        // Road.
        GameArt.fill(context, size, top: ground - unit * 0.1, tones: [Tone(0x2A3140).mixed(with: Tone(0x8A7078), dawn), Tone(0x171B27).mixed(with: Tone(0x4C3E4E), dawn), Tone(0x0B0D16).mixed(with: Tone(0x2A2030), dawn)])
        GameArt.line(context, [p(0, ground - unit * 0.1), p(size.width, ground - unit * 0.1)], Tone(0x5D6B80).mixed(with: Tone(0xFFD0A8), dawn).color(0.7), unit * 0.06)
        context.stroke(Path { $0.addLines([p(0, ground + unit * 1.25), p(size.width, ground + unit * 1.25)]) }, with: .color(Tone(0xE8D48A).color(0.6)),
                       style: StrokeStyle(lineWidth: unit * 0.12, dash: [unit * 1.4, unit * 1.2], dashPhase: (distance * unit).wrapped(unit * 2.6)))

        let lane = ground + unit * 0.55
        headlight(context, size, from: p(riderX + unit * 0.8, lane - unit * 1.15), lane: lane, unit: unit, strength: 0.75 * (1 - dawn * 0.8))
        horde(context, riderX: riderX, lane: lane, unit: unit, dawn: dawn)
        if let sprinter = game.sprinter { self.sprinter(context, sprinter, riderX: riderX, lane: lane, unit: unit) }

        let effort = (game.speed / 6).clamped(to: 0...2)
        context.fill(GameArt.ellipse(p(riderX, lane + unit * 0.05), unit * 2.1, unit * 0.24), with: .color(Tone(0).color(0.45)))
        CyclistArt(jersey: Tone(0xFFD23C), jerseyShade: Tone(0xD79A16), helmet: Tone(0xFF4D3D), frame: Tone(0xE9EEF7), crank: distance / 4.6, rolled: distance,
                   push: ((effort - 0.9) * 2.4).clamped(to: 0.15...1))
            .draw(context, at: p(riderX, lane), scale: unit * 1.25)
        GameArt.glow(context, p(riderX - unit * 0.72, lane - unit * 1.05), unit * 0.5, Tone(0xFF2A2A), 0.5 + 0.5 * max(sin(time * 9), 0))

        fog(context, size, ground: ground + unit * 2.6, unit: unit * 1.5, opacity: 0.28 * (1 - dawn * 0.7), salt: 2)
        foreground(context, size, unit: unit, dawn: dawn)
        danger(context, size)
    }

    // MARK: Scenery

    /// Leaning headstones and long grass between you and the road.
    private func foreground(_ context: GraphicsContext, _ size: CGSize, unit: Double, dawn: Double) {
        let p = GameArt.point, tone = Tone(0x05080F).mixed(with: Tone(0x2B1D2C), dawn)
        let base: Double = size.height, scale = unit * (size.height > size.width ? 1.5 : 0.75)
        let offset = game.distance * unit * 1.55, slot = scale * 3.4
        let first = Int((offset / slot).rounded(.down)) - 1
        // A wide screen has no room for headstones in front of the riders.
        for index in first...(first + Int(size.width / slot) + 3) where size.height > size.width && GameArt.noise(index, 95) < 0.62 {
            var c = context
            c.translateBy(x: (Double(index) + 0.5 * GameArt.noise(index, 96)) * slot - offset, y: base - scale * 0.5)
            c.rotate(by: .degrees((GameArt.noise(index, 97) - 0.5) * 22))
            let w = scale * 1.35, h = scale * (1.5 + 0.7 * GameArt.noise(index, 98))
            c.fill(Path { path in
                path.move(to: p(-w / 2, scale))
                path.addLine(to: p(-w / 2, -h * 0.55))
                path.addQuadCurve(to: p(w / 2, -h * 0.55), control: p(0, -h * 1.35))
                path.addLine(to: p(w / 2, scale))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [tone.mixed(with: Tone(0x6F93A8), 0.32).color, tone.color]), startPoint: p(-w / 2, -h), endPoint: p(w * 0.2, 0)))
            GameArt.line(c, [p(-w * 0.18, -h * 0.55), p(w * 0.18, -h * 0.55)], tone.color, scale * 0.09)
            GameArt.line(c, [p(0, -h * 0.75), p(0, -h * 0.25)], tone.color, scale * 0.09)
        }
        var grass = Path()
        let gap = scale * 0.17
        let blades = Int((offset / gap).rounded(.down))
        for index in blades...(blades + Int(size.width / gap) + 2) {
            let x = Double(index) * gap - offset, height = scale * (0.45 + 0.75 * GameArt.noise(index, 93))
            let sway = sin(game.elapsed * 1.6 + Double(index) * 0.4) * scale * 0.08 - scale * 0.15
            grass.move(to: p(x - gap * 0.6, base + 1))
            grass.addQuadCurve(to: p(x + sway, base - height), control: p(x - gap * 0.2, base - height * 0.5))
            grass.addQuadCurve(to: p(x + gap * 0.7, base + 1), control: p(x + gap * 0.5, base - height * 0.45))
            grass.closeSubpath()
        }
        context.fill(grass, with: .color(tone.color))
    }

    private func house(_ context: GraphicsContext, _ size: CGSize, ground: Double, unit: Double, offset: Double, tone: Tone) {
        let p = GameArt.point
        let span: Double = size.width + unit * 16
        let x = span - (offset + unit * 6).wrapped(span) - unit * 6
        let wall = Path { path in
            path.addRect(CGRect(x: x - unit * 1.7, y: ground - unit * 2.2, width: unit * 3.4, height: unit * 3))
            path.addRect(CGRect(x: x + unit * 0.6, y: ground - unit * 3.8, width: unit * 1.2, height: unit * 3))
            path.addRect(CGRect(x: x - unit * 1.2, y: ground - unit * 3.6, width: unit * 0.35, height: unit * 1.2))
        }
        context.fill(wall, with: .color(tone.color))
        context.fill(GameArt.polygon([p(x - unit * 2.1, ground - unit * 2.1), p(x - unit * 0.6, ground - unit * 3.4), p(x + unit * 1.1, ground - unit * 2.1)]), with: .color(tone.color))
        context.fill(GameArt.polygon([p(x + unit * 0.4, ground - unit * 3.7), p(x + unit * 1.2, ground - unit * 5.4), p(x + unit * 2, ground - unit * 3.7)]), with: .color(tone.color))
        let flicker = 0.7 + 0.3 * sin(game.elapsed * 5) * sin(game.elapsed * 2.3)
        for (dx, dy) in [(-1.1, 1.5), (-0.1, 1.5), (1.05, 3.2)] {
            context.fill(Path(CGRect(x: x + dx * unit, y: ground - dy * unit, width: unit * 0.4, height: unit * 0.6)), with: .color(Tone(0xFFC857).color(flicker)))
        }
    }

    private func trees(_ context: GraphicsContext, _ size: CGSize, ground: Double, unit: Double, offset: Double, tone: Tone) {
        let p = GameArt.point, slot = unit * 5.2
        let first = Int((offset / slot).rounded(.down)) - 1
        for index in first...(first + Int(size.width / slot) + 3) {
            let x = (Double(index) + GameArt.noise(index, 41) * 0.6) * slot - offset
            let height = unit * (3.4 + 2.2 * GameArt.noise(index, 42)), lean = (GameArt.noise(index, 43) - 0.5) * unit
            let crown = p(x + lean, ground - height)
            GameArt.line(context, [p(x, ground), p(x + lean * 0.4, ground - height * 0.5), crown], tone.color, unit * 0.26)
            for branch in 0..<6 {
                let t = 0.42 + 0.1 * Double(branch), side: Double = branch % 2 == 0 ? 1 : -1
                let root = p(x + lean * t, ground - height * t)
                let reach = unit * (1.5 - 1.1 * (t - 0.4)) * (0.7 + 0.5 * GameArt.noise(index * 7 + branch, 44))
                let bend = p(root.x + side * reach * 0.6, root.y - reach * 0.3), tip = p(root.x + side * reach, root.y - reach * 0.95)
                GameArt.line(context, [root, bend, tip], tone.color, unit * 0.1)
                GameArt.line(context, [bend, p(bend.x + side * reach * 0.5, bend.y - reach * 0.1)], tone.color, unit * 0.06)
            }
        }
    }

    private func graves(_ context: GraphicsContext, _ size: CGSize, ground: Double, unit: Double, offset: Double, tone: Tone, dawn: Double) {
        let p = GameArt.point, slot = unit * 2.1
        let first = Int((offset / slot).rounded(.down)) - 1
        let stone = Tone(0x35506A).mixed(with: Tone(0xB08A98), dawn)
        for index in first...(first + Int(size.width / slot) + 3) {
            let x = Double(index) * slot - offset, n = GameArt.noise(index, 51)
            if n < 0.55 {
                var c = context
                c.translateBy(x: x, y: ground)
                c.rotate(by: .degrees((GameArt.noise(index, 52) - 0.5) * 18))
                let w = unit * (0.62 + 0.3 * GameArt.noise(index, 53)), h = unit * (0.9 + 0.4 * GameArt.noise(index, 54))
                if n < 0.38 {
                    let shape = Path { path in
                        path.move(to: p(-w / 2, 0))
                        path.addLine(to: p(-w / 2, -h * 0.6))
                        path.addQuadCurve(to: p(w / 2, -h * 0.6), control: p(0, -h * 1.4))
                        path.addLine(to: p(w / 2, 0))
                        path.closeSubpath()
                    }
                    c.fill(shape, with: .linearGradient(Gradient(colors: [stone.mixed(with: Tone(0xFFFFFF), 0.16).color, tone.color]), startPoint: p(-w / 2, -h), endPoint: p(w / 2, 0)))
                    GameArt.line(c, [p(-w * 0.2, -h * 0.55), p(w * 0.2, -h * 0.55)], tone.color(0.8), unit * 0.05)
                    GameArt.line(c, [p(-w * 0.14, -h * 0.4), p(w * 0.14, -h * 0.4)], tone.color(0.8), unit * 0.05)
                } else {
                    GameArt.line(c, [p(0, 0), p(0, -h * 1.15)], stone.color, unit * 0.2)
                    GameArt.line(c, [p(-w * 0.4, -h * 0.8), p(w * 0.4, -h * 0.8)], stone.color, unit * 0.2)
                }
            }
        }
        // Iron fence along the road.
        let gap = unit * 0.5
        let start = -offset.wrapped(gap)
        var bars = Path()
        for index in 0...Int(size.width / gap) + 1 {
            let x = start + Double(index) * gap
            bars.move(to: p(x, ground))
            bars.addLine(to: p(x, ground - unit * 0.8))
        }
        for height in [0.2, 0.65] {
            bars.move(to: p(0, ground - unit * height))
            bars.addLine(to: p(size.width, ground - unit * height))
        }
        context.stroke(bars, with: .color(tone.color), style: StrokeStyle(lineWidth: unit * 0.06, lineCap: .round))
    }

    private func fog(_ context: GraphicsContext, _ size: CGSize, ground: Double, unit: Double, opacity: Double, salt: Int) {
        for index in 0..<7 {
            let span: Double = size.width + unit * 14
            let x = span - (game.elapsed * unit * 0.4 + game.distance * unit * 0.35 + GameArt.noise(index, 60 + salt) * span).wrapped(span) - unit * 7
            let y = ground - unit * 0.6 * GameArt.noise(index, 70 + salt)
            var c = context
            c.translateBy(x: x, y: y)
            c.scaleBy(x: 1, y: 0.17)
            GameArt.glow(c, .zero, unit * (4 + 3 * GameArt.noise(index, 80 + salt)), Tone(0xA9D3CE), opacity)
        }
    }

    private func headlight(_ context: GraphicsContext, _ size: CGSize, from lamp: CGPoint, lane: Double, unit: Double, strength: Double) {
        let p = GameArt.point
        guard strength > 0 else { return }
        let reach = unit * 7
        for (spread, opacity) in [(1.0, 0.2), (0.72, 0.22), (0.45, 0.24)] {
            let beam = GameArt.polygon([lamp, p(lamp.x + reach, lamp.y - unit * 1.2 * spread), p(lamp.x + reach, lamp.y + unit * 2.1 * spread)])
            context.fill(beam, with: .linearGradient(Gradient(colors: [Tone(0xFFF4C2).color(opacity * strength), Tone(0xFFF4C2).color(0)]), startPoint: lamp, endPoint: p(lamp.x + reach, lamp.y)))
        }
        var pool = context
        pool.translateBy(x: lamp.x + unit * 2.6, y: lane + unit * 0.1)
        pool.scaleBy(x: 1, y: 0.16)
        GameArt.glow(pool, .zero, unit * 2.4, Tone(0xFFF4C2), 0.6 * strength)
        GameArt.glow(context, lamp, unit * 0.9, Tone(0xFFF6D0), strength)
    }

    // MARK: Zombies

    private func hordeX(_ gap: Double, riderX: Double) -> Double {
        riderX - 0.04 * riderX - pow((gap / ZombieChaseGame.widestGap).clamped(to: 0...1), 0.75) * riderX * 1.12
    }

    private func horde(_ context: GraphicsContext, riderX: Double, lane: Double, unit: Double, dawn: Double) {
        let front = hordeX(game.gap, riderX: riderX)
        // Back rows first, so the leaders overlap them.
        for row in 0..<3 {
            for index in 0..<6 {
                let id = row * 10 + index
                let x = front - Double(index) * unit * 1.15 - GameArt.noise(id, 31) * unit * 0.9 - Double(2 - row) * unit * 0.5
                guard x > -unit * 1.5 else { continue }
                let y = lane - unit * 0.32 + Double(row) * unit * 0.34
                var zombie = ZombieArt(id: id, walk: game.elapsed * (0.95 + 0.4 * GameArt.noise(id, 32)) + GameArt.noise(id, 33))
                zombie.light = 0.55 + 0.2 * Double(row) + dawn * 0.2
                zombie.draw(context, at: GameArt.point(x, y), scale: unit * (1.12 + 0.08 * Double(row) + 0.18 * GameArt.noise(id, 34)))
            }
        }
    }

    private func sprinter(_ context: GraphicsContext, _ sprinter: ZombieChaseGame.Sprinter, riderX: Double, lane: Double, unit: Double) {
        let p = GameArt.point
        let gap = sprinter.gap + max(ZombieChaseGame.Sprinter.warning - sprinter.age, 0) * 8
        let x = riderX - unit * 1.1 - gap / 24 * (riderX - unit * 1.6)
        guard x > -unit * 3 else { return }
        let foot = p(x, lane + unit * 0.3)
        GameArt.glow(context, p(x, foot.y - unit), unit * 2.4, Tone(0xFF2E3C), sprinter.isShaken ? 0.15 : 0.42)
        var zombie = ZombieArt(id: 77, walk: game.elapsed * 2.9)
        zombie.isSprinter = true
        zombie.light = 1
        zombie.draw(context, at: foot, scale: unit * 1.5)
    }

    private func danger(_ context: GraphicsContext, _ size: CGSize) {
        var strength = ((16 - game.gap) / 16).clamped(to: 0...1) * (0.6 + 0.4 * sin(game.elapsed * 8))
        if let sprinter = game.sprinter, sprinter.isChasing { strength = max(strength, (1 - sprinter.gap / 24) * 0.9) }
        if let bitten = game.bittenAt, game.elapsed - bitten < 0.8 { strength = max(strength, 1 - (game.elapsed - bitten) / 0.8) }
        guard strength > 0.01 else { return }
        let center = GameArt.point(size.width / 2, size.height / 2), radius = max(size.width, size.height) * 0.72
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(stops: [.init(color: Tone(0xC4001A).color(0), location: 0.45), .init(color: Tone(0xC4001A).color(0.62 * strength), location: 1)]),
            center: center, startRadius: 0, endRadius: radius))
    }
}

/// A cartoon zombie facing right. The origin is under its feet and it stands about 1.7 units tall.
struct ZombieArt {
    let id: Int
    /// Walk cycles so far.
    var walk: Double
    var isSprinter = false
    var light = 1.0

    func draw(_ base: GraphicsContext, at foot: CGPoint, scale: Double) {
        let p = GameArt.point
        var c = base
        c.translateBy(x: foot.x, y: foot.y)
        c.fill(GameArt.ellipse(p(0, 0.02), 0.95, 0.13), with: .color(Tone(0).color(0.4 * scale / max(scale, 1))), style: FillStyle())
        c.scaleBy(x: scale, y: scale)

        let night = Tone(0x0E1C2C), swing = sin(walk * 2 * .pi)
        func lit(_ hex: UInt32) -> Color { Tone(hex).mixed(with: night, 1 - light).color }
        let skins: [UInt32] = [0x8FBF6A, 0x7FB58A, 0xA5B96B, 0x79A877], shirts: [UInt32] = [0x6B4A7A, 0x8A4B3C, 0x3F5F87, 0x59683F, 0x7A6A52], pants: [UInt32] = [0x2F3547, 0x463A38, 0x3A4636]
        let skin = lit(isSprinter ? 0xC5D86A : skins[id % skins.count]), shirt = lit(isSprinter ? 0xB3262E : shirts[id % shirts.count]), trousers = lit(pants[id % pants.count])
        let lean = isSprinter ? 0.34 : 0.1 + 0.05 * swing, bob = abs(cos(walk * 2 * .pi)) * (isSprinter ? 0.07 : 0.03)
        let hip = p(0, -0.72 - bob), neck = p(lean, -1.28 - bob)
        let stride = isSprinter ? 0.46 : 0.24

        func leg(_ side: Double, _ color: Color) {
            let lift = max(cos(walk * 2 * .pi) * side, 0) * (isSprinter ? 0.3 : 0.1)
            let sole = p(swing * side * stride, -0.05 - lift)
            let knee = GameArt.joint(hip, sole, 0.38, 0.38, bend: -1)
            GameArt.line(c, [hip, knee, sole], color, 0.15)
            GameArt.line(c, [sole, p(sole.x + 0.13, sole.y + 0.02)], lit(0x1C1E28), 0.1)
        }
        func arm(_ side: Double, _ color: Color, _ sleeve: Color) {
            let shoulder = p(neck.x - 0.02, neck.y + 0.1)
            let reach = isSprinter ? p(shoulder.x + 0.3 - 0.35 * swing * side, shoulder.y + 0.12 + 0.12 * swing * side)
                : p(shoulder.x + 0.56, shoulder.y + 0.02 + 0.08 * side + 0.07 * sin(walk * 4 * .pi + side))
            let elbow = p((shoulder.x + reach.x) * 0.5, (shoulder.y + reach.y) * 0.5 + 0.06)
            GameArt.line(c, [shoulder, elbow, reach], color, 0.09)
            GameArt.line(c, [shoulder, elbow], sleeve, 0.12)
            for finger in -1...1 { GameArt.line(c, [reach, p(reach.x + 0.08, reach.y + Double(finger) * 0.045)], color, 0.03) }
        }

        leg(-1, trousers)
        arm(-1, skin, shirt)
        leg(1, trousers)
        // A torn shirt.
        c.fill(GameArt.polygon([p(neck.x - 0.16, neck.y + 0.02), p(neck.x + 0.15, neck.y + 0.04), p(hip.x + 0.2, hip.y - 0.02), p(hip.x + 0.12, hip.y + 0.1), p(hip.x + 0.04, hip.y), p(hip.x - 0.05, hip.y + 0.12), p(hip.x - 0.17, hip.y - 0.02)]), with: .color(shirt))
        GameArt.line(c, [p(neck.x - 0.12, neck.y + 0.06), p(neck.x + 0.1, neck.y + 0.07)], shirt, 0.12)
        arm(1, skin, shirt)

        // Head, tilted, with a slack jaw and glowing eyes.
        c.translateBy(x: neck.x + 0.06, y: neck.y - 0.17)
        c.rotate(by: .degrees((GameArt.noise(id, 12) - 0.4) * 24 + 5 * swing))
        c.fill(Path(roundedRect: CGRect(x: -0.17, y: -0.21, width: 0.35, height: 0.4), cornerRadius: 0.14), with: .color(skin))
        c.fill(Path(roundedRect: CGRect(x: -0.02, y: 0.1, width: 0.19, height: 0.13), cornerRadius: 0.05), with: .color(skin))
        c.fill(GameArt.ellipse(p(0.09, 0.11), 0.13, 0.09), with: .color(lit(0x2A1420)))
        if id % 3 != 0 || isSprinter {
            let hair = lit(id % 2 == 0 ? 0x2A2430 : 0x5A4330)
            for tuft in 0..<4 { GameArt.line(c, [p(-0.15 + 0.08 * Double(tuft), -0.17), p(-0.2 + 0.09 * Double(tuft), -0.28 - 0.04 * GameArt.noise(tuft, id))], hair, 0.055) }
        }
        let eyes = isSprinter ? Tone(0xFF3A2E) : Tone(0xE9FF6A)
        for x in [0.02, 0.13] {
            GameArt.glow(c, p(x, -0.05), 0.15, eyes, 0.75)
            GameArt.disc(c, p(x, -0.05), 0.038, eyes.mixed(with: Tone(0xFFFFFF), 0.5).color)
        }
    }
}
