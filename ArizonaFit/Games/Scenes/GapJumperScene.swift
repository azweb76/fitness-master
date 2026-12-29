import SwiftUI

/// Rooftops at sunset: a warm sky, layers of city, and a rider in the foreground.
struct GapJumperScene {
    let game: GapJumperGame

    func draw(in context: GraphicsContext, size: CGSize) {
        let time = game.elapsed, x = game.x
        // Metres to points: keep about 18 m of roof in view on a phone held upright, more on a wide screen.
        let unit = max(size.width / 18, min(size.height / 17, size.width / 30))
        let riderX = size.width * 0.24
        let ground = size.height * 0.68
        let p = GameArt.point

        // Sky and sun.
        GameArt.fill(context, size, tones: [Tone(0x2B1B54), Tone(0x6A2C70), Tone(0xD5495B), Tone(0xFF9A56), Tone(0xFFD48A), Tone(0xFFD48A)])
        GameArt.stars(context, size, bottom: size.height * 0.26, time: time, opacity: 0.5)
        let sun = p(size.width * 0.66, size.height * 0.44)
        let sunRadius = min(size.width, size.height) * 0.17
        GameArt.glow(context, sun, sunRadius * 3.6, Tone(0xFFE3A1), 0.75)
        context.fill(GameArt.ellipse(sun, sunRadius * 2, sunRadius * 2),
                     with: .linearGradient(Gradient(colors: [Tone(0xFFF6CF).color, Tone(0xFFB35C).color]),
                                           startPoint: p(0, sun.y - sunRadius), endPoint: p(0, sun.y + sunRadius)))
        for band in 0..<4 {
            let y = sun.y + sunRadius * (0.18 + 0.2 * Double(band))
            context.fill(Path(CGRect(x: sun.x - sunRadius, y: y, width: sunRadius * 2, height: sunRadius * 0.035 * Double(band + 1))),
                         with: .color(Tone(0xF9805A).color(0.55)))
        }
        GameArt.clouds(context, size, from: size.height * 0.2, to: size.height * 0.4, count: 5, width: unit * 9, offset: x * 1.2 + time * 3,
                       tone: Tone(0xFFB199), opacity: 0.38, salt: 11)

        skyline(context, size, base: ground + unit * 2, unit: unit * 0.55, offset: x * unit * 0.06, salt: 21, tone: Tone(0xC2566B), haze: Tone(0xF79A6E), windows: 0.18)
        skyline(context, size, base: ground + unit * 3, unit: unit * 0.8, offset: x * unit * 0.14, salt: 31, tone: Tone(0x7D3563), haze: Tone(0xD9626A), windows: 0.4)
        skyline(context, size, base: ground + unit * 5, unit: unit * 1.1, offset: x * unit * 0.28, salt: 41, tone: Tone(0x40214F), haze: Tone(0x8C3B63), windows: 0.65)

        // The camera follows the roofs up and down, a little behind the rider.
        let camera = cameraHeight
        func screen(_ worldX: Double, _ worldY: Double) -> CGPoint { p(riderX + (worldX - x) * unit, ground - (worldY - camera) * unit) }

        for building in game.buildings {
            let left = screen(building.start, building.height)
            let right = screen(building.end, building.height)
            guard right.x > -unit * 3, left.x < size.width + unit * 3 else { continue }
            roof(context, building, left: left, right: right, size: size, unit: unit)
        }
        jumpSign(context, unit: unit, screen: screen)
        rider(context, at: screen(x, game.y), unit: unit, screen: screen)
        speedLines(context, size, unit: unit)

        // Warm light from the sun over everything, darker toward the edges of the street.
        GameArt.fill(context, size, top: size.height * 0.8, tonesWithOpacity: [(Tone(0x1B1030), 0), (Tone(0x1B1030), 0.55)])
    }

    private var cameraHeight: Double {
        let roof = game.building
        guard let next = game.buildings.first(where: { $0.index == roof.index + 1 }) else { return roof.height }
        let t = ((game.x - (roof.end - 5)) / (next.start + 3 - (roof.end - 5))).clamped(to: 0...1)
        let mix = t * t * (3 - 2 * t)
        return roof.height + (next.height - roof.height) * mix
    }

    private func skyline(_ context: GraphicsContext, _ size: CGSize, base: Double, unit: Double, offset: Double, salt: Int,
                         tone: Tone, haze: Tone, windows: Double) {
        let slot = unit * 3.2
        let first = Int((offset / slot).rounded(.down)) - 1
        var towers = Path(), lights = Path()
        for index in first...(first + Int(size.width / slot) + 3) {
            let left = Double(index) * slot - offset
            let width = slot * (0.72 + 0.4 * GameArt.noise(index, salt))
            let height = unit * (5 + 9 * pow(GameArt.noise(index, salt + 1), 1.6))
            let top = base - height
            towers.addRect(CGRect(x: left, y: top, width: width, height: size.height - top))
            switch Int(GameArt.noise(index, salt + 2) * 5) {
            case 0:
                towers.addRect(CGRect(x: left + width * 0.2, y: top - unit * 0.7, width: width * 0.6, height: unit * 0.8))
                towers.addRect(CGRect(x: left + width * 0.48, y: top - unit * 2.4, width: unit * 0.1, height: unit * 2))
            case 1:
                towers.move(to: CGPoint(x: left, y: top + 1))
                towers.addLine(to: CGPoint(x: left + width / 2, y: top - unit * 1.5))
                towers.addLine(to: CGPoint(x: left + width, y: top + 1))
                towers.closeSubpath()
            case 2:
                towers.addRect(CGRect(x: left + width * 0.1, y: top - unit * 0.45, width: width * 0.35, height: unit * 0.5))
            default: break
            }
            let columns = 4, rows = min(Int(height / (unit * 0.85)), 12)
            for row in 0..<max(rows, 0) {
                for column in 0..<columns where GameArt.noise(index * 97 + row * 7 + column, salt + 3) < 0.34 {
                    lights.addRect(CGRect(x: left + width * (0.14 + 0.2 * Double(column)), y: top + unit * (0.45 + 0.85 * Double(row)),
                                          width: width * 0.1, height: unit * 0.34))
                }
            }
        }
        context.fill(towers, with: .linearGradient(Gradient(colors: [tone.color, haze.color]),
                                                   startPoint: CGPoint(x: 0, y: base - unit * 9), endPoint: CGPoint(x: 0, y: base + unit * 4)))
        context.fill(lights, with: .color(Tone(0xFFD58A).color(windows)))
    }

    private func roof(_ context: GraphicsContext, _ building: GapJumperGame.Building, left: CGPoint, right: CGPoint, size: CGSize, unit: Double) {
        let p = GameArt.point, bottom = Double(size.height)
        let walls: [(Tone, Tone)] = [(Tone(0x5B2F4E), Tone(0x2A1733)), (Tone(0x3A3560), Tone(0x1D1A38)), (Tone(0x6A3A3E), Tone(0x2E1828)), (Tone(0x2E4158), Tone(0x171F35))]
        let wall = walls[building.index % walls.count]
        let body = CGRect(x: left.x, y: left.y, width: right.x - left.x, height: max(bottom - left.y, 1))
        context.fill(Path(body), with: .linearGradient(Gradient(colors: [wall.0.color, wall.1.color]), startPoint: left, endPoint: p(left.x, bottom)))

        // Windows, only where the screen shows them.
        var lit = Path(), unlit = Path()
        let columns = max(Int(building.length / 2.6), 1)
        for column in 0..<columns {
            let x = left.x + (Double(column) + 0.5) * (body.width / Double(columns)) - unit * 0.55
            guard x > -unit * 2, x < size.width else { continue }
            for row in 0..<8 {
                let y = left.y + unit * (1.5 + 2.3 * Double(row))
                guard y < bottom else { break }
                let window = CGRect(x: x, y: y, width: unit * 1.1, height: unit * 1.35)
                if GameArt.noise(building.index * 131 + column * 11 + row, 7) < 0.42 { lit.addRect(window) } else { unlit.addRect(window) }
            }
        }
        context.fill(unlit, with: .color(Tone(0x120C22).color(0.5)))
        context.fill(lit, with: .linearGradient(Gradient(colors: [Tone(0xFFE3A0).color, Tone(0xFFA85C).color]), startPoint: p(0, left.y), endPoint: p(0, left.y + unit * 9)))

        // Rooftop props sit behind the rider.
        for slot in 0..<max(Int(building.length / 9), 1) {
            let place = building.start + 6 + Double(slot) * 9 + GameArt.noise(building.index * 17 + slot, 8) * 3
            guard place < building.end - 9 else { continue }
            let foot = p(left.x + (place - building.start) * unit, left.y)
            guard foot.x > -unit * 4, foot.x < size.width + unit * 4 else { continue }
            prop(context, Int(GameArt.noise(building.index * 29 + slot, 9) * 4), foot, unit)
        }

        // Parapet catching the light.
        context.fill(Path(CGRect(x: left.x - unit * 0.18, y: left.y, width: body.width + unit * 0.36, height: unit * 0.42)),
                     with: .linearGradient(Gradient(colors: [Tone(0xFFC78A).color, Tone(0xA8596A).color]), startPoint: left, endPoint: p(left.x, left.y + unit * 0.42)))
        context.fill(Path(CGRect(x: left.x, y: left.y + unit * 0.42, width: body.width, height: unit * 0.3)), with: .color(Tone(0).color(0.28)))
    }

    private func prop(_ context: GraphicsContext, _ kind: Int, _ foot: CGPoint, _ unit: Double) {
        let p = GameArt.point, dark = Tone(0x2C1A3C).color, edge = Tone(0xF08A6A).color(0.8)
        switch kind {
        case 0: // Water tank.
            for leg in [-0.8, 0.0, 0.8] { GameArt.line(context, [p(foot.x + leg * unit, foot.y), p(foot.x + leg * unit * 0.8, foot.y - unit * 1.4)], dark, unit * 0.12) }
            context.fill(Path(CGRect(x: foot.x - unit, y: foot.y - unit * 3.1, width: unit * 2, height: unit * 1.8)),
                         with: .linearGradient(Gradient(colors: [Tone(0x4A2A4C).color, Tone(0x8E4D59).color]), startPoint: p(foot.x - unit, 0), endPoint: p(foot.x + unit, 0)))
            context.fill(GameArt.polygon([p(foot.x - unit * 1.15, foot.y - unit * 3.05), p(foot.x, foot.y - unit * 4), p(foot.x + unit * 1.15, foot.y - unit * 3.05)]), with: .color(dark))
            for band in [1.75, 2.45] { GameArt.line(context, [p(foot.x - unit, foot.y - unit * band), p(foot.x + unit, foot.y - unit * band)], dark, unit * 0.06) }
        case 1: // Cooling unit with a fan.
            context.fill(Path(roundedRect: CGRect(x: foot.x - unit * 1.1, y: foot.y - unit * 1.2, width: unit * 2.2, height: unit * 1.2), cornerRadius: unit * 0.1),
                         with: .linearGradient(Gradient(colors: [Tone(0x4F3A5E).color, Tone(0x9A5F6E).color]), startPoint: p(foot.x - unit, 0), endPoint: p(foot.x + unit, 0)))
            let hub = p(foot.x, foot.y - unit * 0.6)
            GameArt.disc(context, hub, unit * 0.46, dark)
            for blade in 0..<3 {
                let a = game.elapsed * 7 + Double(blade) * 2.094
                GameArt.line(context, [hub, p(hub.x + cos(a) * unit * 0.36, hub.y + sin(a) * unit * 0.36)], edge, unit * 0.1)
            }
        case 2: // Antenna with a blinking light.
            GameArt.line(context, [foot, p(foot.x, foot.y - unit * 3.4)], dark, unit * 0.1)
            for bar in 0..<3 {
                let half = unit * (0.7 - 0.15 * Double(bar)), y = foot.y - unit * (2.1 + 0.5 * Double(bar))
                GameArt.line(context, [p(foot.x - half, y), p(foot.x + half, y)], dark, unit * 0.07)
            }
            let blink = max(sin(game.elapsed * 3), 0)
            GameArt.glow(context, p(foot.x, foot.y - unit * 3.4), unit * 0.8, Tone(0xFF4040), blink)
        default: // Stairwell door with a warm window.
            context.fill(Path(CGRect(x: foot.x - unit * 1.1, y: foot.y - unit * 2.1, width: unit * 2.2, height: unit * 2.1)),
                         with: .linearGradient(Gradient(colors: [Tone(0x3E2550).color, Tone(0x7C4258).color]), startPoint: p(foot.x - unit, 0), endPoint: p(foot.x + unit, 0)))
            context.fill(Path(CGRect(x: foot.x - unit * 1.25, y: foot.y - unit * 2.25, width: unit * 2.5, height: unit * 0.22)), with: .color(edge))
            context.fill(Path(CGRect(x: foot.x - unit * 0.4, y: foot.y - unit * 1.6, width: unit * 0.8, height: unit * 1.6)), with: .color(Tone(0xFFCB7A).color(0.85)))
        }
    }

    /// The sign at the edge says how many watts clear the gap. It turns green when you're fast enough.
    private func jumpSign(_ context: GraphicsContext, unit: Double, screen: (Double, Double) -> CGPoint) {
        guard game.motion == .riding else { return }
        let roof = game.building, ready = game.isFastEnough
        let tone = ready ? Tone(0x5CF2A0) : roof.isBigJump ? Tone(0xFF5470) : Tone(0xFFC24D)
        // Chevrons run toward the edge.
        for index in 0..<7 {
            let at = roof.end - 1 - Double(index) * 1.5
            guard at > roof.start else { continue }
            let tip = screen(at, roof.height)
            let pulse = 0.35 + 0.65 * max(sin(game.elapsed * 7 + Double(index) * 0.9), 0)
            GameArt.line(context, [CGPoint(x: tip.x - unit * 0.4, y: tip.y + unit * 0.08), CGPoint(x: tip.x, y: tip.y + unit * 0.21), CGPoint(x: tip.x - unit * 0.4, y: tip.y + unit * 0.34)],
                         tone.color(pulse), unit * 0.1)
        }
        let foot = screen(roof.end - 0.4, roof.height)
        let top = CGPoint(x: foot.x, y: foot.y - unit * 3.9)
        GameArt.line(context, [foot, top], Tone(0x2C1A3C).color, unit * 0.14)
        GameArt.glow(context, top, unit * 3.2, tone, 0.5)
        GameArt.sign(context, "\(Int(game.targetWatts.rounded())) W", at: top, size: max(unit * 0.95, 13),
                     fill: Tone(0x1F1230).color(0.92), text: tone.color, border: tone.color)
    }

    private func rider(_ context: GraphicsContext, at foot: CGPoint, unit: Double, screen: (Double, Double) -> CGPoint) {
        var angle = 0.0, push = 0.25 + 0.75 * ((game.speed - 8) / 6).clamped(to: 0...1)
        let p = GameArt.point
        switch game.motion {
        case .riding:
            // Shadow, and dust where the wheels just landed.
            context.fill(GameArt.ellipse(p(foot.x, foot.y + unit * 0.12), unit * 2.4, unit * 0.28), with: .color(Tone(0).color(0.3)))
            if let landed = game.lastLandingAt, game.elapsed - landed < 0.7 {
                let t = (game.elapsed - landed) / 0.7
                for index in 0..<10 {
                    let side = Double(index) - 4.5
                    let spot = p(foot.x + side * unit * 0.32 * (1 + t * 1.6) - t * unit * 2, foot.y - unit * 0.5 * t * (0.5 + GameArt.noise(index, 5)))
                    GameArt.disc(context, spot, unit * (0.14 + 0.32 * t), Tone(0xFFD9B0).color(0.5 * (1 - t)))
                }
                angle = -0.1 * (1 - t)
            }
        case .airborne(let vertical):
            angle = (-vertical / 20).clamped(to: -0.38...0.42)
            push = 0.95
            // A ribbon of light behind the jump.
            for index in 1..<9 {
                let t = Double(index) / 9
                GameArt.disc(context, p(foot.x - Double(index) * unit * 0.5, foot.y - unit * 0.5 + vertical * Double(index) * unit * 0.03),
                             unit * 0.3 * (1 - t), Tone(0xFFF1B8).color(0.5 * (1 - t)))
            }
        case .falling(let since, _):
            angle = (game.elapsed - since) * 3.2
            push = 0.9
        }
        var opacity = 1.0
        if let respawned = game.respawnedAt, game.elapsed - respawned < 1.6 { opacity = 0.55 + 0.45 * cos((game.elapsed - respawned) * 16) }
        let cyclist = CyclistArt(crank: game.x / 4.6, rolled: game.x, push: push, opacity: opacity)
        cyclist.draw(context, at: foot, scale: unit * 1.32, angle: .radians(angle))
    }

    private func speedLines(_ context: GraphicsContext, _ size: CGSize, unit: Double) {
        let strength = ((game.speed - 9.5) / 5).clamped(to: 0...1)
        guard strength > 0 else { return }
        for index in 0..<14 {
            let span: Double = size.width * 1.5
            let x = span - (game.x * unit * 1.9 + GameArt.noise(index, 61) * span).wrapped(span) - size.width * 0.2
            let y = size.height * (0.36 + 0.33 * GameArt.noise(index, 62))
            GameArt.line(context, [CGPoint(x: x, y: y), CGPoint(x: x + unit * (2 + 4 * strength), y: y)], .white.opacity(0.28 * strength), 1.5)
        }
    }
}

extension GameArt {
    static func fill(_ context: GraphicsContext, _ size: CGSize, top: Double, bottom: Double? = nil, tonesWithOpacity: [(Tone, Double)]) {
        let bottom = bottom ?? size.height
        context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: max(bottom - top, 0))),
                     with: .linearGradient(Gradient(colors: tonesWithOpacity.map { $0.0.color($0.1) }), startPoint: point(0, top), endPoint: point(0, bottom)))
    }
}
