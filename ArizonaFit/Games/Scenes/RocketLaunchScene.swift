import SwiftUI

/// From a morning launch pad to deep space. The sky changes with every kilometre.
struct RocketLaunchScene {
    let game: RocketLaunchGame

    /// 0 on the ground, 1 at the edge of space, and on past the planets.
    private var stage: Double {
        let km = game.altitudeKilometers
        return km < 100 ? km / 100 : 1 + (km - 100) / 220
    }

    func draw(in context: GraphicsContext, size: CGSize) {
        let p = GameArt.point, time = game.elapsed, stage = stage
        let unit = min(size.width, size.height) / 9
        let rocketX = size.width * 0.27
        let upright = size.height > size.width
        let top = size.height * (upright ? 0.3 : 0.24), bottom = size.height * (upright ? 0.8 : 0.84)
        func level(_ lift: Double) -> Double { bottom - (bottom - top) * lift / 2.4 }

        let zenith = Tone.along([Tone(0x1D6FC4), Tone(0x14489B), Tone(0x0B1F5C), Tone(0x070B2C), Tone(0x05061A)], stage)
        let middle = Tone.along([Tone(0x67B8EC), Tone(0x3F86D0), Tone(0x24499A), Tone(0x141A55), Tone(0x0D0C33)], stage)
        let horizon = Tone.along([Tone(0xFFE4B8), Tone(0xA9D6F2), Tone(0x6E9BDC), Tone(0x3E3F9C), Tone(0x1C1450)], stage)
        GameArt.fill(context, size, tones: [zenith, middle, horizon])
        GameArt.stars(context, size, bottom: size.height, time: time, drift: time * 14, opacity: ((stage - 0.35) * 1.6).clamped(to: 0...1))
        space(context, size, unit: unit, stage: stage, time: time)

        let cloudiness = (1 - stage * 1.7).clamped(to: 0...1)
        if cloudiness > 0 {
            GameArt.clouds(context, size, from: size.height * 0.22, to: size.height * 0.62, count: 6, width: unit * 4, offset: time * 26, tone: Tone(0xFFFFFF), opacity: 0.85 * cloudiness, salt: 9)
        }
        ground(context, size, unit: unit, stage: stage, time: time)
        if cloudiness > 0 {
            GameArt.clouds(context, size, from: size.height * 0.7, to: size.height * 0.86, count: 4, width: unit * 6, offset: time * 60, tone: Tone(0xFFFFFF), opacity: 0.7 * cloudiness, salt: 19)
        }

        let rocket = p(rocketX, level(game.lift))
        let speed = (size.width - rocketX) / (RocketLaunchGame.lookAhead - 1.6)
        for ring in game.rings { self.ring(context, ring, at: p(rocketX + (ring.time - time) * speed, level(ring.effort)), unit: unit, width: size.width, front: false) }
        exhaust(context, from: rocket, unit: unit, speed: speed)
        drawRocket(context, at: rocket, unit: unit)
        for ring in game.rings { self.ring(context, ring, at: p(rocketX + (ring.time - time) * speed, level(ring.effort)), unit: unit, width: size.width, front: true) }
        if let boosted = game.boostedAt, time - boosted < 0.6 {
            let t = (time - boosted) / 0.6
            context.stroke(GameArt.ellipse(rocket, unit * (1.5 + 4 * t), unit * (1.5 + 4 * t)), with: .color(Tone(0x9BFFE0).color(0.7 * (1 - t))), lineWidth: unit * 0.12 * (1 - t))
            for spark in 0..<12 {
                let a: Double = Double(spark) * 0.5236 + GameArt.noise(spark, 3)
                let r: Double = unit * (0.6 + 2.4 * t * (0.6 + 0.6 * GameArt.noise(spark, 4)))
                GameArt.disc(context, p(rocket.x + cos(a) * r, rocket.y + sin(a) * r), unit * 0.09 * (1 - t), Tone(0xFFF3A6).color(1 - t))
            }
        }
        // Speed streaks when thrust is high.
        let rush = ((game.lift - 1.2) / 1.2).clamped(to: 0...1)
        for index in 0..<16 where rush > 0 {
            let span: Double = size.width * 1.4
            let x = span - (time * unit * 26 + GameArt.noise(index, 51) * span).wrapped(span) - size.width * 0.2
            let y = size.height * (0.24 + 0.6 * GameArt.noise(index, 52))
            GameArt.line(context, [p(x, y + unit * 0.35), p(x + unit * 1.6, y)], .white.opacity(0.3 * rush), 1.5)
        }
    }

    private func space(_ context: GraphicsContext, _ size: CGSize, unit: Double, stage: Double, time: Double) {
        let p = GameArt.point
        let depth = ((stage - 0.8) / 0.5).clamped(to: 0...1)
        guard depth > 0 else { return }
        for (index, tone) in [Tone(0x7A3FF2), Tone(0x1FB5C9), Tone(0xE0408A)].enumerated() {
            let center = p(size.width * (0.2 + 0.35 * Double(index)) - (time * 3).wrapped(size.width * 0.3), size.height * (0.3 + 0.17 * GameArt.noise(index, 7)))
            GameArt.glow(context, center, unit * (4 + 1.5 * Double(index)), tone, 0.3 * depth)
        }
        let span: Double = size.width + unit * 14
        for index in 0..<3 {
            let x = size.width + unit * 5 - (time * unit * 0.2 + Double(index) * span / 3).wrapped(span)
            let center = p(x, size.height * [0.36, 0.5, 0.29][index]), radius = unit * [1.5, 0.8, 1.05][index]
            guard center.x > -radius * 2, center.x < size.width + radius * 2 else { continue }
            var layer = context
            layer.opacity = depth
            layer.drawLayer { planet($0, center, radius, index: index) }
        }
    }

    private func planet(_ layer: GraphicsContext, _ center: CGPoint, _ radius: Double, index: Int) {
        let p = GameArt.point
        let palettes = [(Tone(0xFFC58A), Tone(0xB5482F), Tone(0x8B2F2A)), (Tone(0xE8ECF5), Tone(0x8D95AE), Tone(0x666E8A)), (Tone(0xA8E8FF), Tone(0x3266C8), Tone(0x24408F))]
        let (light, dark, mark) = palettes[index]
        GameArt.glow(layer, center, radius * 1.7, light, 0.28)
        let ringed = index == 0
        let ringShape = GameArt.ellipse(.zero, radius * 4, radius * 0.95)
        func orbit(front: Bool) {
            guard ringed else { return }
            var c = layer
            c.translateBy(x: center.x, y: center.y)
            c.rotate(by: .degrees(-18))
            c.clip(to: Path(CGRect(x: -radius * 3, y: front ? 0 : -radius * 2, width: radius * 6, height: radius * 2)))
            c.stroke(ringShape, with: .color(Tone(0xFFE3B8).color(0.8)), lineWidth: radius * 0.2)
            c.stroke(GameArt.ellipse(.zero, radius * 3.3, radius * 0.75), with: .color(Tone(0xD99A6A).color(0.7)), lineWidth: radius * 0.12)
        }
        orbit(front: false)
        let body = GameArt.ellipse(center, radius * 2, radius * 2)
        layer.fill(body, with: .radialGradient(Gradient(colors: [light.color, dark.color, dark.mixed(with: Tone(0x05061A), 0.7).color]),
                                               center: p(center.x - radius * 0.4, center.y - radius * 0.45), startRadius: 0, endRadius: radius * 1.75))
        var inside = layer
        inside.clip(to: body)
        for detail in 0..<5 {
            let n = GameArt.noise(detail, 60 + index)
            if index == 1 {
                GameArt.disc(inside, p(center.x + (n - 0.5) * radius * 1.5, center.y + (GameArt.noise(detail, 70) - 0.5) * radius * 1.5), radius * (0.1 + 0.14 * n), mark.color(0.5))
            } else {
                let y = center.y + (Double(detail) / 4 - 0.5) * radius * 1.7
                inside.fill(GameArt.ellipse(p(center.x, y), radius * 2.4, radius * (0.1 + 0.14 * n)), with: .color(mark.color(0.35)))
            }
        }
        orbit(front: true)
    }

    private func ground(_ context: GraphicsContext, _ size: CGSize, unit: Double, stage: Double, time: Double) {
        let p = GameArt.point
        if stage < 0.32 {
            // The launch site drops away.
            let drop = stage / 0.32 * size.height * 0.45
            let base = size.height * 0.88 + drop
            GameArt.fillRidge(context, GameArt.ridge(size, base: base, height: unit * 1.7, step: unit * 2.6, offset: time * 9, salt: 6, sharpness: 0.5), bottom: size.height, top: Tone(0x7C93C9), foot: Tone(0xB9C6E3))
            GameArt.fillRidge(context, GameArt.ridge(size, base: base + unit * 0.5, height: unit, step: unit * 3, offset: time * 22, salt: 16, sharpness: 0.1), bottom: size.height, top: Tone(0x4E9E72), foot: Tone(0x2D6E58))
            let pad = size.width * 0.27 - time * unit * 1.6
            if pad > -unit * 4 {
                let y = base + unit * 0.35
                context.fill(Path(CGRect(x: pad - unit * 1.7, y: y, width: unit * 3.4, height: unit * 0.4)), with: .color(Tone(0x5C6478).color))
                for beam in 0..<6 {
                    let x = pad - unit * 1.35, step = unit * 0.75
                    GameArt.line(context, [p(x - unit * 0.3, y - Double(beam) * step), p(x + unit * 0.3, y - Double(beam + 1) * step)], Tone(0xD8483C).color, unit * 0.09)
                    GameArt.line(context, [p(x + unit * 0.3, y - Double(beam) * step), p(x - unit * 0.3, y - Double(beam + 1) * step)], Tone(0xD8483C).color, unit * 0.09)
                }
                for side in [-0.3, 0.3] { GameArt.line(context, [p(pad - unit * (1.35 - side), y), p(pad - unit * (1.35 - side), y - unit * 4.5)], Tone(0xB83A32).color, unit * 0.12) }
            }
        } else if stage < 1.7 {
            // The curve of the Earth, sinking.
            let rise = ((stage - 0.32) / 0.3).clamped(to: 0...1), sink = ((stage - 0.9) / 0.8).clamped(to: 0...1)
            let radius = size.width * 1.9
            let topEdge = size.height * (1.04 - 0.16 * rise + 0.2 * sink)
            let center = p(size.width * 0.5, topEdge + radius)
            GameArt.glow(context, center, radius * 1.13, Tone(0x6FC7FF), 1)
            context.fill(GameArt.ellipse(center, radius * 2, radius * 2), with: .radialGradient(
                Gradient(stops: [.init(color: Tone(0x0E3E86).color, location: 0), .init(color: Tone(0x155AAE).color, location: 0.93), .init(color: Tone(0x8FE0FF).color, location: 1)]),
                center: center, startRadius: 0, endRadius: radius))
            var land = context
            land.clip(to: GameArt.ellipse(center, radius * 1.985, radius * 1.985))
            for index in 0..<8 {
                let span: Double = size.width * 1.8
                let x = span - (time * 7 + Double(index) * span / 8).wrapped(span) - size.width * 0.4
                let n = GameArt.noise(index, 88)
                land.fill(GameArt.ellipse(p(x, topEdge + unit * (0.7 + 1.3 * n)), unit * (1.6 + 2 * n), unit * (0.28 + 0.3 * n)), with: .color((index % 3 == 0 ? Tone(0xFFFFFF) : Tone(0x3FA36B)).color(index % 3 == 0 ? 0.6 : 0.7)))
            }
        }
    }

    private func ring(_ context: GraphicsContext, _ ring: RocketLaunchGame.Ring, at center: CGPoint, unit: Double, width: Double, front: Bool) {
        guard center.x > -unit * 2, center.x < width + unit * 2 else { return }
        let p = GameArt.point
        let sprint = ring.effort >= 1.6
        var tone = sprint ? Tone(0xFF5BA8) : Tone(0xFFC53D), opacity = 1.0, grow = 1.0
        switch ring.state {
        case .ahead: break
        case .missed: tone = Tone(0x8A93AD); opacity = 0.45
        case .caught(let at):
            let t = ((game.elapsed - at) / 0.35).clamped(to: 0...1)
            tone = Tone(0x7DFFD0); opacity = 1 - t; grow = 1 + 0.6 * t
        }
        guard opacity > 0.01 else { return }
        let bob = ring.state == .ahead ? sin(game.elapsed * 2.2 + Double(ring.index)) * unit * 0.05 : 0
        var c = context
        c.opacity = opacity
        c.translateBy(x: center.x, y: center.y + bob)
        c.scaleBy(x: grow, y: grow)
        let across = unit * 0.85, height = unit * 1.9
        if !front {
            GameArt.glow(c, .zero, unit * 1.7, tone, 0.4)
            if ring.state == .ahead {
                GameArt.sign(c, "\(Int((ring.effort * game.steadyWatts).rounded())) W", at: p(0, -unit * 1.42), size: max(unit * 0.36, 11), fill: Tone(0x0B1030).color(0.75), text: tone.color, border: tone.color(0.8))
            }
        }
        // Half of the ring passes behind the rocket and half in front.
        c.clip(to: Path(CGRect(x: front ? -across : 0, y: -height, width: across, height: height * 2)))
        c.stroke(GameArt.ellipse(.zero, across, height), with: .color(tone.mixed(with: Tone(0x3A1030), 0.35).color), lineWidth: unit * 0.24)
        c.stroke(GameArt.ellipse(.zero, across, height), with: .linearGradient(Gradient(colors: [tone.mixed(with: Tone(0xFFFFFF), 0.7).color, tone.color, tone.mixed(with: Tone(0xFFFFFF), 0.35).color]),
                                                                              startPoint: p(0, -height / 2), endPoint: p(0, height / 2)), lineWidth: unit * 0.14)
    }

    private func exhaust(_ context: GraphicsContext, from rocket: CGPoint, unit: Double, speed: Double) {
        let p = GameArt.point, power = (game.lift + game.liftRate * 0.5).clamped(to: 0...2.6)
        for index in stride(from: 21, through: 0, by: -1) {
            let age = (Double(index) + (game.elapsed * 14).wrapped(1)) / 14
            let id = Int(game.elapsed * 14) - index
            let x = rocket.x - unit * 0.9 - age * speed * 0.62
            let y = rocket.y + unit * 0.55 + game.liftRate * age * unit * 1.5 + (GameArt.noise(id, 91) - 0.3) * unit * 0.7 * age
            let fade = 1 - age / 1.6
            let tone = Tone(0xFFD38A).mixed(with: Tone(0xD8DEEE), age * 2.4)
            GameArt.disc(context, p(x, y), unit * (0.16 + 0.5 * age) * (0.7 + 0.25 * power), tone.color(0.34 * fade * min(power + 0.25, 1)))
        }
    }

    private func drawRocket(_ context: GraphicsContext, at center: CGPoint, unit: Double) {
        let p = GameArt.point
        var c = context
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: .degrees(62 - game.liftRate * 30))
        c.scaleBy(x: unit * 0.92, y: unit * 0.92)
        let power = (game.lift * 0.5 + max(game.liftRate, 0) * 0.55).clamped(to: 0.12...1.5)
        let flicker = 1 + 0.12 * sin(game.elapsed * 47) + 0.08 * sin(game.elapsed * 83)
        GameArt.glow(c, p(0, 1.2), 0.9 + power * 0.9, Tone(0xFFA63D), 0.75)
        for (length, width, tone) in [(1.9, 0.62, Tone(0xFF5A2A)), (1.4, 0.44, Tone(0xFFB02E)), (0.85, 0.24, Tone(0xFFF7D0))] {
            let reach = 0.85 + length * power * flicker
            c.fill(Path { path in
                path.move(to: p(-width / 2, 0.82))
                path.addQuadCurve(to: p(0, reach), control: p(-width * 0.62, 0.85 + (reach - 0.85) * 0.45))
                path.addQuadCurve(to: p(width / 2, 0.82), control: p(width * 0.62, 0.85 + (reach - 0.85) * 0.45))
                path.closeSubpath()
            }, with: .color(tone.color(0.92)))
        }
        for side in [-1.0, 1.0] {
            c.fill(Path { path in
                path.move(to: p(side * 0.3, 0.12))
                path.addQuadCurve(to: p(side * 0.78, 0.98), control: p(side * 0.74, 0.42))
                path.addQuadCurve(to: p(side * 0.26, 0.74), control: p(side * 0.5, 0.74))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [Tone(0xFF6B57).color, Tone(0xB42339).color]), startPoint: p(-side * 0.1, 0), endPoint: p(side * 0.75, 0.9)))
        }
        c.fill(Path(roundedRect: CGRect(x: -0.24, y: 0.66, width: 0.48, height: 0.22), cornerRadius: 0.06), with: .color(Tone(0x3B4256).color))
        let body = Path { path in
            path.move(to: p(0, -1.25))
            path.addCurve(to: p(0.3, 0.72), control1: p(0.44, -0.78), control2: p(0.42, 0.18))
            path.addLine(to: p(-0.3, 0.72))
            path.addCurve(to: p(0, -1.25), control1: p(-0.42, 0.18), control2: p(-0.44, -0.78))
            path.closeSubpath()
        }
        c.fill(body, with: .linearGradient(Gradient(stops: [.init(color: Tone(0xB9C3D9).color, location: 0), .init(color: Tone(0xFFFFFF).color, location: 0.35), .init(color: Tone(0xE9EEF8).color, location: 0.6), .init(color: Tone(0x93A0BF).color, location: 1)]),
                                           startPoint: p(-0.4, 0), endPoint: p(0.4, 0)))
        var paint = c
        paint.clip(to: body)
        paint.fill(Path(CGRect(x: -0.6, y: -1.3, width: 1.2, height: 0.5)), with: .linearGradient(Gradient(colors: [Tone(0xFF7A62).color, Tone(0xC42B3F).color]), startPoint: p(-0.3, 0), endPoint: p(0.35, 0)))
        paint.fill(Path(CGRect(x: -0.6, y: 0.38, width: 1.2, height: 0.12)), with: .color(Tone(0xE23B45).color))
        let window = p(0, -0.36)
        GameArt.disc(c, window, 0.22, Tone(0x5C6884).color)
        c.fill(GameArt.ellipse(window, 0.32, 0.32), with: .linearGradient(Gradient(colors: [Tone(0xA9F0FF).color, Tone(0x1C6FC0).color]), startPoint: p(-0.1, -0.5), endPoint: p(0.1, -0.2)))
        GameArt.disc(c, p(-0.05, -0.42), 0.045, .white.opacity(0.9))
        c.fill(Path(roundedRect: CGRect(x: -0.05, y: 0.18, width: 0.1, height: 0.68), cornerRadius: 0.05), with: .color(Tone(0xB42339).color))
    }
}
