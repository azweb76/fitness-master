import SwiftUI

/// You, on whichever machine you're using: a road bike, a rowing scull, or skis pushed along with two poles.
struct TravellerArt {
    let machine: RogueEchoMachine
    var distance = 0.0
    /// Pulls so far; the fraction is where the handle is.
    var strokes = 0.0
    /// 0 is easy, 1 is all out.
    var push = 0.3
    /// 1 is cruising.
    var speed = 1.0
    var time = 0.0
    /// Snow skis on snow, roller skis everywhere else.
    var isSnow = false
    var isDizzy = false

    private static let jersey = Tone(0xFF5A36), jerseyShade = Tone(0xC93A1E), shorts = Tone(0x20242E), skin = Tone(0xE0A47C), helmet = Tone(0xFFFFFF)

    /// The origin is on the ground, or at the waterline, and one unit is about a metre.
    func draw(_ base: GraphicsContext, at origin: CGPoint, unit: Double, angle: Angle = .zero) {
        switch machine {
        case .bike:
            CyclistArt(crank: distance / 4.6, rolled: distance, push: push).draw(base, at: origin, scale: unit, angle: angle)
        case .rower:
            var c = placed(base, origin, unit, angle)
            c.translateBy(x: 0, y: 0.1 + sin(time * 1.5) * 0.02)
            scull(c)
        case .ski:
            skier(placed(base, origin, unit, angle))
        }
        if isDizzy {
            for index in 0..<3 {
                let a = time * 5 + Double(index) * 2.1
                GameArt.star(base, CGPoint(x: origin.x + unit * (0.25 + 0.42 * cos(a)), y: origin.y - unit * (1.95 + 0.12 * sin(a))), unit * 0.09, Tone(0xFFE27A).color)
            }
        }
    }

    private func placed(_ base: GraphicsContext, _ origin: CGPoint, _ unit: Double, _ angle: Angle) -> GraphicsContext {
        var c = base
        c.translateBy(x: origin.x, y: origin.y)
        c.rotate(by: angle)
        c.scaleBy(x: unit, y: unit)
        return c
    }

    /// Head and helmet. `facing` is 1 for right.
    private func head(_ c: GraphicsContext, at face: CGPoint, neck: CGPoint, facing: Double) {
        let p = GameArt.point
        GameArt.line(c, [neck, face], Self.skin.color, 0.09)
        c.fill(GameArt.ellipse(face, 0.21, 0.24), with: .color(Self.skin.color))
        c.fill(Path { path in
            path.move(to: p(face.x - 0.15 * facing, face.y - 0.01))
            path.addQuadCurve(to: p(face.x + 0.02 * facing, face.y - 0.19), control: p(face.x - 0.17 * facing, face.y - 0.19))
            path.addQuadCurve(to: p(face.x + 0.17 * facing, face.y - 0.05), control: p(face.x + 0.14 * facing, face.y - 0.17))
            path.closeSubpath()
        }, with: .color(Self.helmet.color))
        GameArt.line(c, [p(face.x - 0.1 * facing, face.y - 0.09), p(face.x + 0.07 * facing, face.y - 0.12)], Self.jersey.color, 0.03)
        GameArt.line(c, [p(face.x + 0.04 * facing, face.y), p(face.x + 0.12 * facing, face.y - 0.01)], Tone(0x14161C).color, 0.05)
    }

    private func torso(_ c: GraphicsContext, hip: CGPoint, shoulder: CGPoint) {
        GameArt.line(c, [hip, shoulder], Self.jerseyShade.color, 0.3)
        let dx = shoulder.x - hip.x, dy = shoulder.y - hip.y, length = max((dx * dx + dy * dy).squareRoot(), 0.01)
        let out = CGPoint(x: dy / length * 0.05, y: -dx / length * 0.05)
        GameArt.line(c, [CGPoint(x: hip.x + out.x, y: hip.y + out.y), CGPoint(x: shoulder.x + out.x, y: shoulder.y + out.y)], Self.jersey.color, 0.2)
    }

    // MARK: Rower

    /// Catch, drive, finish, recovery, facing the stern the way rowers do.
    private func scull(_ c: GraphicsContext) {
        let p = GameArt.point
        let phase = strokes.wrapped(1)
        // Strong for the first 40% of the stroke, then a slower slide back.
        let isDriving = phase < 0.4
        let reach = strokes == 0 ? 0.35 : isDriving ? 0.5 - 0.5 * cos(phase / 0.4 * .pi) : 0.5 + 0.5 * cos((phase - 0.4) / 0.6 * .pi)
        let foam = min(speed, 1.6)

        // Wake and bow wave.
        for index in 0..<11 {
            let t = (Double(index) / 11 + time * 0.5 * max(speed, 0.15)).wrapped(1)
            c.fill(GameArt.ellipse(p(-1.7 - 2.6 * t, 0.07 + 0.05 * sin(Double(index) * 3)), 0.3 + 0.8 * t, 0.05 + 0.05 * (1 - t)), with: .color(.white.opacity(0.6 * min(foam, 1) * (1 - t))))
        }
        c.fill(GameArt.ellipse(p(0, 0.16), 5, 0.26), with: .color(Tone(0x06202E).color(0.3)))

        // Far oar.
        let seat = p(-0.42 + 0.62 * reach, -0.2), foot = p(-0.72, -0.17)
        let lean = -0.34 + 0.72 * reach
        let shoulder = p(seat.x + lean * 0.62, seat.y - 0.6 + 0.08 * abs(lean))
        let handle = p(-0.72 + 1.12 * reach, -0.5 - (isDriving ? 0 : 0.09))
        let blade = p(1.15 - 2.05 * reach, isDriving && strokes > 0 ? 0.14 : -0.14)
        oar(c, handle: p(handle.x + 0.05, handle.y - 0.04), lock: p(0.14, -0.36), blade: p(blade.x + 0.12, blade.y - 0.12), tone: Tone(0x8C96A8), isWet: isDriving)

        // Hull: long, thin and low.
        let hull = Path { path in
            path.move(to: p(-2.75, -0.12))
            path.addQuadCurve(to: p(-0.9, -0.17), control: p(-1.9, -0.17))
            path.addLine(to: p(0.9, -0.17))
            path.addQuadCurve(to: p(2.85, -0.14), control: p(1.9, -0.19))
            path.addQuadCurve(to: p(1.5, 0.12), control: p(2.3, 0.1))
            path.addLine(to: p(-1.4, 0.12))
            path.addQuadCurve(to: p(-2.75, -0.12), control: p(-2.3, 0.1))
            path.closeSubpath()
        }
        c.fill(hull, with: .linearGradient(Gradient(colors: [Tone(0xFFF7E8).color, Tone(0xF2B24A).color, Tone(0xB85C22).color]), startPoint: p(0, -0.18), endPoint: p(0, 0.12)))
        GameArt.line(c, [p(-2.4, -0.06), p(-0.9, -0.05), p(0.9, -0.05), p(2.45, -0.07)], Self.jersey.color, 0.045)
        GameArt.disc(c, p(2.85, -0.14), 0.05, .white)

        // Legs drive, back opens, arms finish.
        let knee = GameArt.joint(foot, seat, 0.5, 0.5, bend: -1)
        GameArt.line(c, [foot, knee], Self.skin.mixed(with: Tone(0x5A3526), 0.15).color, 0.1)
        GameArt.line(c, [knee, seat], Self.shorts.color, 0.15)
        GameArt.line(c, [p(foot.x - 0.02, foot.y - 0.08), p(foot.x + 0.02, foot.y + 0.02)], Tone(0xF4F6FA).color, 0.1)
        torso(c, hip: p(seat.x, seat.y - 0.05), shoulder: shoulder)
        head(c, at: p(shoulder.x - 0.05, shoulder.y - 0.24), neck: p(shoulder.x, shoulder.y - 0.04), facing: -1)
        let elbow = GameArt.joint(shoulder, handle, 0.31, 0.31, bend: -1)
        GameArt.line(c, [shoulder, elbow], Self.jerseyShade.color, 0.1)
        GameArt.line(c, [elbow, handle], Self.skin.color, 0.075)
        oar(c, handle: handle, lock: p(0.02, -0.3), blade: blade, tone: Tone(0xF4F6FA), isWet: isDriving)
        if isDriving, strokes > 0 {
            let splash = sin(phase / 0.4 * .pi)
            for drop in 0..<5 {
                GameArt.disc(c, p(blade.x - 0.2 + 0.1 * Double(drop), blade.y - 0.05 - 0.28 * splash * GameArt.noise(drop, 451)), 0.035, .white.opacity(0.85 * splash))
            }
        }
    }

    private func oar(_ c: GraphicsContext, handle: CGPoint, lock: CGPoint, blade: CGPoint, tone: Tone, isWet: Bool) {
        GameArt.line(c, [handle, lock, blade], tone.color, 0.045)
        let dx = blade.x - lock.x
        GameArt.line(c, [CGPoint(x: blade.x - dx * 0.1, y: blade.y - 0.05), CGPoint(x: blade.x + dx * 0.12, y: blade.y + 0.05)], Self.jersey.color, 0.13)
        GameArt.disc(c, lock, 0.045, Tone(0x4A505E).color)
    }

    // MARK: Ski

    /// Reach high, plant both poles, and crunch down past the knees, the same as the ski trainer.
    private func skier(_ c: GraphicsContext) {
        let p = GameArt.point
        let phase = strokes.wrapped(1)
        let isPulling = phase < 0.45
        let crunch = strokes == 0 ? 0.2 : isPulling ? 0.5 - 0.5 * cos(phase / 0.45 * .pi) : 0.5 + 0.5 * cos((phase - 0.45) / 0.55 * .pi)
        // Skis.
        let length = isSnow ? 1.15 : 0.62
        for (offset, shade) in [(0.1, 0.35), (0.0, 0.0)] {
            let tone = Tone(isSnow ? 0x2D7BD8 : 0x33CFC0).mixed(with: Tone(0), shade), y = isSnow ? -0.03 : -0.13
            GameArt.line(c, [p(-length * 0.8 + offset, y), p(length * 0.92 + offset, y), p(length + offset, y - (isSnow ? 0.12 : 0.02))], tone.color, isSnow ? 0.055 : 0.06)
            guard !isSnow else { continue }
            for wheel in [-length * 0.72, length * 0.86] {
                GameArt.disc(c, p(wheel + offset, -0.08), 0.085, Tone(0x14161C).color)
                GameArt.disc(c, p(wheel + offset, -0.08), 0.035, Tone(0xC8D0DC).color)
            }
        }
        let floor = isSnow ? -0.08 : -0.2
        let ankle = p(0, floor), hip = p(-0.12 - 0.24 * crunch, floor - 0.76 + 0.16 * crunch)
        let shoulder = p(hip.x + 0.16 + 0.36 * crunch, hip.y - 0.52 + 0.26 * crunch)
        // Hands from above the eyes to behind the hips.
        let hand = p(shoulder.x + 0.42 - 0.86 * crunch, shoulder.y - 0.12 + 0.62 * crunch)
        let isPlanted = isPulling || strokes == 0
        let tip = isPlanted ? p(0.34 - 1.05 * crunch, 0) : p(hand.x - 0.62 + 0.4 * (1 - crunch), min(hand.y + 0.95, -0.04))
        func pole(_ hand: CGPoint, _ tip: CGPoint, _ tone: Tone) {
            GameArt.line(c, [hand, tip], tone.color, 0.035)
            GameArt.line(c, [p(tip.x - 0.05, tip.y - 0.07), p(tip.x + 0.05, tip.y - 0.07)], tone.color, 0.035)
        }
        pole(p(hand.x + 0.1, hand.y - 0.02), p(tip.x + 0.12, tip.y), Tone(0x5B6373))
        for (offset, shade) in [(0.1, 0.35), (0.0, 0.0)] {
            let boot = p(ankle.x + offset, ankle.y), knee = GameArt.joint(p(hip.x + offset * 0.4, hip.y), boot, 0.44, 0.42, bend: -1)
            GameArt.line(c, [knee, boot], Tone(0x233A66).mixed(with: Tone(0), shade).color, 0.13)
            GameArt.line(c, [p(hip.x + offset * 0.4, hip.y), knee], Tone(0x2C4A82).mixed(with: Tone(0), shade).color, 0.17)
            GameArt.line(c, [p(boot.x - 0.05, boot.y + 0.02), p(boot.x + 0.13, boot.y + 0.03)], Tone(0xF4F6FA).mixed(with: Tone(0), shade).color, 0.1)
        }
        torso(c, hip: hip, shoulder: shoulder)
        head(c, at: p(shoulder.x + 0.13, shoulder.y - 0.2 + 0.05 * crunch), neck: p(shoulder.x + 0.02, shoulder.y - 0.04), facing: 1)
        let elbow = GameArt.joint(shoulder, hand, 0.29, 0.29, bend: 1)
        GameArt.line(c, [shoulder, elbow], Self.jerseyShade.color, 0.11)
        GameArt.line(c, [elbow, hand], Self.skin.color, 0.08)
        pole(hand, tip, Tone(0x14161C))
        GameArt.disc(c, hand, 0.055, Tone(0x20242E).color)
        if isPlanted, strokes > 0 {
            for spark in 0..<4 { GameArt.disc(c, p(tip.x - 0.08 * Double(spark), -0.05 - 0.1 * GameArt.noise(spark, 461)), 0.03, (isSnow ? Tone(0xFFFFFF) : Tone(0xD8C9A8)).color(0.8 * (1 - crunch))) }
        }
    }
}
