import SwiftUI

// The dunes, and the moon at the end of the map.

/// Golden dunes, with pyramids on the horizon and a caravan on the ridge.
struct DuneArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0xE9B45E), surface: Tone(0xD8955A), shine: Tone(0xFFE2A0), joints: 1.4,
                           ground: [Tone(0xF2BC62), Tone(0xDB8F45), Tone(0xAE6236), Tone(0x6A3A2C)],
                           water: [Tone(0x9BE6CC), Tone(0x35B5A6), Tone(0x1B7E88), Tone(0x12506A)], glint: Tone(0xFFF6D8))
    let spacing = 4.0

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.14) + unit * 0.4
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x1F9BB8), Tone(0x7FD0C4), Tone(0xF9E7A8), Tone(0xFFC774)])
        let sun = p(view.width * 0.68, base - unit * 7.2)
        GameArt.glow(context, sun, unit * 7, Tone(0xFFF4C4), 0.95)
        if !view.isNight { GameArt.disc(context, sun, unit * 1.15, Tone(0xFFFBE6).color) }

        dunes(context, view, base: base - unit * 0.6, tall: 1.8, slot: 8, depth: 0.03, light: Tone(0xF7CF8A), dark: Tone(0xE3A866), salt: 1801)
        GameArt.row(view.scroll(0.07), slot: unit * 13, width: view.width) { index, x in
            let foot = p(x + unit * (3.5 + 3 * GameArt.noise(index, 1811)), base - unit * 0.1), s = unit * (2.7 + 1.1 * GameArt.noise(index, 1812))
            pyramid(context, p(foot.x + s * 1.35, foot.y), s * 0.55)
            pyramid(context, foot, s)
        }
        dunes(context, view, base: base + unit * 0.1, tall: 2.3, slot: 9.5, depth: 0.14, light: Tone(0xF6BE66), dark: Tone(0xD2853F), salt: 1821)
        caravan(context, view, base: base)
        dunes(context, view, base: base + unit * 0.7, tall: 2, slot: 7.5, depth: 0.38, light: Tone(0xFFCF78), dark: Tone(0xC87636), salt: 1831)
        GameArt.fill(context, view.size, top: base + unit * 0.6, tones: [Tone(0xD98F45), Tone(0xA5602F)])
    }

    /// Dunes with a lit face and a shaded one, meeting at a curling crest.
    private func dunes(_ context: GraphicsContext, _ view: TrailView, base: Double, tall: Double, slot: Double, depth: Double, light: Tone, dark: Tone, salt: Int) {
        let p = GameArt.point, unit = view.unit, wide = unit * slot
        GameArt.row(view.scroll(depth), slot: wide, width: view.width) { index, x in
            let h = unit * tall * (0.6 + 0.6 * GameArt.noise(index, salt)), crest = p(x + wide * (0.45 + 0.2 * GameArt.noise(index, salt + 1)), base - h)
            let left = p(x - wide * 0.35, base + 1), right = p(x + wide * 1.35, base + 1)
            context.fill(Path { path in
                path.move(to: left)
                path.addCurve(to: crest, control1: p(left.x + wide * 0.4, base - h * 0.1), control2: p(crest.x - wide * 0.25, crest.y + h * 0.05))
                path.addCurve(to: right, control1: p(crest.x + wide * 0.18, crest.y + h * 0.45), control2: p(right.x - wide * 0.4, base - h * 0.05))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [light.color, light.mixed(with: dark, 0.5).color]), startPoint: crest, endPoint: p(crest.x, base)))
            context.fill(Path { path in
                path.move(to: crest)
                path.addCurve(to: right, control1: p(crest.x + wide * 0.18, crest.y + h * 0.45), control2: p(right.x - wide * 0.4, base - h * 0.05))
                path.addLine(to: p(crest.x + wide * 0.02, base + 1))
                path.addCurve(to: crest, control1: p(crest.x + wide * 0.26, base - h * 0.3), control2: p(crest.x - wide * 0.1, crest.y + h * 0.5))
            }, with: .linearGradient(Gradient(colors: [dark.color, dark.mixed(with: light, 0.45).color]), startPoint: crest, endPoint: p(crest.x, base)))
        }
    }

    func pyramid(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double) {
        let p = GameArt.point, top = p(foot.x, foot.y - s * 1.25), edge = p(foot.x + s * 0.28, foot.y)
        context.fill(GameArt.polygon([top, edge, p(foot.x - s, foot.y)]), with: .linearGradient(Gradient(colors: [Tone(0xFFE9B0).color, Tone(0xF0BE72).color]), startPoint: top, endPoint: foot))
        context.fill(GameArt.polygon([top, p(foot.x + s, foot.y), edge]), with: .linearGradient(Gradient(colors: [Tone(0xD29452).color, Tone(0xC07F45).color]), startPoint: top, endPoint: foot))
        for course in 1..<7 {
            let t = Double(course) / 7, y = top.y + (foot.y - top.y) * t
            GameArt.line(context, [p(foot.x - s * t, y), p(foot.x + s * 0.28 * t, y)], Tone(0xC98A4A).color(0.4), s * 0.018)
        }
        context.fill(GameArt.polygon([top, p(foot.x + s * 0.18, top.y + s * 0.225), p(foot.x - s * 0.18, top.y + s * 0.225)]), with: .color(Tone(0xFFF7D0).color(0.85)))
    }

    /// Camels in a line along the far ridge.
    private func caravan(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.2) - view.time * 4, slot: unit * 26, width: view.width, margin: 2) { index, x in
            for camel in 0..<4 {
                let s = unit * 0.62, foot = p(x + unit * (4 + 1.75 * Double(camel)), base - unit * (0.95 + 0.12 * sin(Double(camel) + Double(index)))), step = sin(view.time * 3 + Double(camel)) * s * 0.12
                let tone = Tone(0x7A4128).color
                for leg in [-0.5, -0.3, 0.32, 0.5] { GameArt.line(context, [p(foot.x + leg * s, foot.y - s * 0.7), p(foot.x + leg * s + (leg < 0 ? step : -step), foot.y + s * 0.35)], tone, s * 0.1) }
                context.fill(GameArt.ellipse(p(foot.x, foot.y - s * 0.8), s * 1.35, s * 0.6), with: .color(tone))
                context.fill(GameArt.ellipse(p(foot.x - s * 0.02, foot.y - s * 1.12), s * 0.5, s * 0.6), with: .color(tone))
                GameArt.line(context, [p(foot.x + s * 0.55, foot.y - s * 0.8), p(foot.x + s * 0.85, foot.y - s * 0.75), p(foot.x + s * 0.95, foot.y - s * 1.4)], tone, s * 0.17)
                GameArt.line(context, [p(foot.x + s * 0.95, foot.y - s * 1.42), p(foot.x + s * 1.2, foot.y - s * 1.36)], tone, s * 0.16)
                context.fill(Path(roundedRect: CGRect(x: foot.x - s * 0.34, y: foot.y - s * 1.18, width: s * 0.6, height: s * 0.5), cornerRadius: s * 0.1), with: .color(Tone([0xE8453A, 0x2AA5A0, 0xFFC93C, 0x7A5AC4][camel]).color))
            }
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1841) {
        case ..<0.34: CoveArt().palm(context, p(foot.x, foot.y + unit * 0.1), unit * (3.4 + 1.6 * GameArt.noise(index, 1842)), lean: GameArt.noise(index, 1843) - 0.5, time: view.time + Double(index))
        case ..<0.52:
            // Columns of a buried temple, one of them broken.
            for (dx, tall) in [(-0.9, 3.1), (0.15, 3.1), (1.2, 1.5)] {
                let x = foot.x + dx * unit, top = foot.y - tall * unit
                context.fill(Path(CGRect(x: x - unit * 0.3, y: top, width: unit * 0.6, height: tall * unit + unit * 0.1)), with: .linearGradient(Gradient(colors: [Tone(0xFFEBC0).color, Tone(0xC99A62).color]), startPoint: p(x - unit * 0.3, 0), endPoint: p(x + unit * 0.3, 0)))
                for flute in [-0.12, 0.08] { GameArt.line(context, [p(x + flute * unit, top + unit * 0.2), p(x + flute * unit, foot.y - unit * 0.1)], Tone(0xA8763F).color(0.55), unit * 0.05) }
                if tall > 2 { context.fill(Path(roundedRect: CGRect(x: x - unit * 0.42, y: top - unit * 0.12, width: unit * 0.84, height: unit * 0.3), cornerRadius: unit * 0.08), with: .color(Tone(0xFFF3D2).color)) }
            }
            context.fill(Path(roundedRect: CGRect(x: foot.x - unit * 1.4, y: foot.y - unit * 3.55, width: unit * 2.05, height: unit * 0.42), cornerRadius: unit * 0.06), with: .color(Tone(0xF0CE94).color))
        case ..<0.68:
            // A striped tent.
            let wide = unit * 1.7, top = p(foot.x, foot.y - unit * 2.2)
            for stripe in 0..<6 {
                let a = -1 + Double(stripe) / 3, b = a + 1.0 / 3
                context.fill(GameArt.polygon([top, p(foot.x + b * wide, foot.y + unit * 0.08), p(foot.x + a * wide, foot.y + unit * 0.08)]), with: .color(Tone(stripe % 2 == 0 ? 0xD8443A : 0xFFF1D0).color))
            }
            context.fill(GameArt.polygon([p(foot.x, foot.y - unit * 1.35), p(foot.x + unit * 0.42, foot.y + unit * 0.08), p(foot.x - unit * 0.42, foot.y + unit * 0.08)]), with: .color(Tone(0x5A2A2A).color))
            GameArt.line(context, [top, p(top.x, top.y - unit * 0.5)], Tone(0x7A4A2A).color, unit * 0.08)
            context.fill(GameArt.polygon([p(top.x, top.y - unit * 0.55), p(top.x + unit * 0.55, top.y - unit * 0.4 + sin(view.time * 5) * unit * 0.06), p(top.x, top.y - unit * 0.22)]), with: .color(Tone(0x2AA5A0).color))
        case ..<0.8:
            // Painted jars.
            for (dx, size, tone) in [(-0.42, 0.9, Tone(0xC4562E)), (0.38, 1.15, Tone(0x2A8F94))] {
                let center = p(foot.x + dx * unit, foot.y - unit * size * 0.42), r = unit * size * 0.5
                context.fill(GameArt.ellipse(center, r * 1.5, r * 1.8), with: .color(tone.color))
                context.fill(Path(CGRect(x: center.x - r * 0.3, y: center.y - r * 1.35, width: r * 0.6, height: r * 0.6)), with: .color(tone.color))
                GameArt.line(context, [p(center.x - r * 0.42, center.y - r * 1.35), p(center.x + r * 0.42, center.y - r * 1.35)], tone.mixed(with: Tone(0xFFFFFF), 0.4).color, r * 0.2)
                GameArt.line(context, [p(center.x - r * 0.66, center.y - r * 0.1), p(center.x + r * 0.66, center.y - r * 0.1)], Tone(0xFFE2A0).color, r * 0.16)
            }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Lily pads, some in flower.
            GameArt.row(view.scroll(1), slot: unit * 2.7, width: view.width) { index, x in
                let spot = p(x + unit * 1.5 * GameArt.noise(index, 1851), view.ground + unit * (1.7 + 5.8 * GameArt.noise(index, 1852)) + sin(view.time + Double(index)) * unit * 0.04), r = unit * (0.5 + 0.35 * GameArt.noise(index, 1853))
                context.fill(GameArt.ellipse(spot, r * 2, r * 0.8), with: .color(Tone(0x3E9A4A).color))
                context.fill(GameArt.ellipse(p(spot.x - r * 0.15, spot.y - r * 0.06), r * 1.5, r * 0.5), with: .color(Tone(0x6CC45A).color))
                guard index % 3 == 0 else { return }
                for petal in -2...2 { context.fill(GameArt.polygon([p(spot.x, spot.y), p(spot.x + (Double(petal) * 0.3 - 0.12) * r, spot.y - r * 0.55), p(spot.x + Double(petal) * 0.42 * r, spot.y - r * (1 - 0.12 * abs(Double(petal))))]), with: .color(Tone(petal % 2 == 0 ? 0xFFB4D2 : 0xFF86B8).color)) }
            }
            return
        }
        // Ripples in the sand, and what the desert has kept.
        for band in 0..<5 {
            let depth: Double = 1.4 + 1.5 * Double(band), shift: Double = Double(band) * 2 + view.distance * 0.9
            let ripple = line.enumerated().map { step, spot -> CGPoint in
                let wave: Double = 0.22 * sin(Double(step) * 0.5 + shift)
                return p(spot.x, spot.y + unit * (depth + wave))
            }
            GameArt.line(context, ripple, Tone(band % 2 == 0 ? 0xFFDC9A : 0x8A4A2A).color(0.35), unit * 0.12)
        }
        GameArt.row(view.scroll(1), slot: unit * 7.5, width: view.width) { index, x in
            let at = x + unit * 3 * GameArt.noise(index, 1861), spot = p(at, view.screen(view.from + at / unit).y + unit * (2.6 + 3.2 * GameArt.noise(index, 1862)))
            if index % 2 == 0 {
                // A chest of gold.
                GameArt.glow(context, p(spot.x, spot.y - unit * 0.4), unit * 1.5, Tone(0xFFE27A), 0.5)
                for coin in 0..<7 { GameArt.disc(context, p(spot.x + unit * (Double(coin) - 3) * 0.18, spot.y - unit * (0.5 + 0.1 * Double(coin % 3))), unit * 0.17, Tone(coin % 2 == 0 ? 0xFFD54A : 0xFFF0A0).color) }
                context.fill(Path(roundedRect: CGRect(x: spot.x - unit * 0.75, y: spot.y - unit * 0.45, width: unit * 1.5, height: unit * 0.85), cornerRadius: unit * 0.08), with: .color(Tone(0x7A3E22).color))
                GameArt.line(context, [p(spot.x - unit * 0.7, spot.y - unit * 0.1), p(spot.x + unit * 0.7, spot.y - unit * 0.1)], Tone(0xFFC93C).color, unit * 0.1)
            } else {
                // Ribs of something enormous.
                let bone = Tone(0xFFF0CE).color(0.75)
                GameArt.line(context, [p(spot.x - unit * 1.5, spot.y), p(spot.x + unit * 1.4, spot.y - unit * 0.15)], bone, unit * 0.14)
                for rib in 0..<6 {
                    let rx = spot.x + unit * (Double(rib) * 0.48 - 1.2), long = unit * (0.6 + 0.35 * sin(Double(rib) * 0.6))
                    context.stroke(Path { path in
                        path.move(to: p(rx, spot.y))
                        path.addQuadCurve(to: p(rx + unit * 0.2, spot.y + long), control: p(rx - unit * 0.3, spot.y + long * 0.55))
                    }, with: .color(bone), style: StrokeStyle(lineWidth: unit * 0.09, lineCap: .round))
                }
            }
        }
    }

    /// Sand on the wind.
    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        var sand = Path()
        for index in 0..<16 {
            let x = view.width * 1.2 - (GameArt.noise(index, 1871) * view.width * 1.5 + view.scroll(0.8) + view.time * 60).wrapped(view.width * 1.5), y = view.ground - unit * (0.2 + 5 * GameArt.noise(index, 1872)) + sin(view.time + Double(index)) * unit * 0.3
            sand.move(to: CGPoint(x: x, y: y))
            sand.addQuadCurve(to: CGPoint(x: x + unit * 2, y: y - unit * 0.1), control: CGPoint(x: x + unit, y: y - unit * 0.35))
        }
        context.stroke(sand, with: .color(Tone(0xFFF0C4).color(0.45)), style: StrokeStyle(lineWidth: unit * 0.05, lineCap: .round))
    }

    /// A giant scorpion.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, shell = Tone(0x8A2E3E), light = Tone(0xD8584A), dark = Tone(0x4A1626)
        let bob = sin(view.time * 9) * unit * 0.06, body = p(head.x - unit * 2.3, head.y - unit * 0.95 + bob)
        for leg in 0..<4 {
            let x = body.x + unit * (Double(leg) * 0.55 - 0.8), step = sin(view.time * 12 + Double(leg) * 1.7) * unit * 0.22
            GameArt.line(context, [p(x, body.y), p(x + step * 0.6 - unit * 0.2, body.y - unit * 0.6), p(x + step - unit * 0.35, head.y + unit * 0.05)], dark.color, unit * 0.15)
        }
        // The tail curls over its back, stinger first.
        var tail = p(body.x - unit * 1.3, body.y - unit * 0.1)
        for joint in 0..<7 {
            let a = Double.pi * (1.08 + 0.155 * Double(joint)) + sin(view.time * 4) * 0.05, next = p(tail.x + cos(a) * unit * 0.62, tail.y + sin(a) * unit * 0.62), r = unit * (0.42 - 0.03 * Double(joint))
            GameArt.disc(context, next, r, shell.color)
            GameArt.disc(context, p(next.x - r * 0.2, next.y - r * 0.3), r * 0.5, light.color)
            tail = next
        }
        context.fill(GameArt.polygon([p(tail.x + unit * 0.1, tail.y - unit * 0.25), p(tail.x + unit * 0.75, tail.y + unit * 0.35), p(tail.x - unit * 0.05, tail.y + unit * 0.25)]), with: .color(Tone(0xFFE27A).color))
        for plate in 0..<4 {
            let center = p(body.x + unit * (Double(plate) * 0.62 - 1), body.y - unit * 0.05)
            context.fill(GameArt.ellipse(center, unit * 1.05, unit * 1.15), with: .linearGradient(Gradient(colors: [light.color, shell.color, dark.color]), startPoint: p(center.x, center.y - unit * 0.6), endPoint: p(center.x, center.y + unit * 0.6)))
        }
        let snap = 0.22 + 0.2 * sin(view.time * 8)
        for (dy, tone) in [(-0.55, dark), (0.25, shell)] {
            let elbow = p(body.x + unit * 1.75, body.y + unit * (dy - 0.25)), claw = p(body.x + unit * 2.35, body.y + unit * (dy - 0.1))
            GameArt.line(context, [p(body.x + unit * 1, body.y), elbow, claw], tone.color, unit * 0.22)
            for side in [-1.0, 1.0] {
                context.fill(Path { path in
                    path.move(to: claw)
                    path.addQuadCurve(to: p(claw.x + unit * 1.05, claw.y + side * unit * snap * 0.5), control: p(claw.x + unit * 0.4, claw.y + side * unit * (0.45 + snap)))
                    path.addQuadCurve(to: claw, control: p(claw.x + unit * 0.5, claw.y + side * unit * snap * 0.4))
                }, with: .color((side < 0 ? light : tone).color))
            }
        }
        for eye in [0.0, 0.34] {
            GameArt.disc(context, p(body.x + unit * (1 + eye), body.y - unit * 0.42), unit * 0.17, .white)
            GameArt.disc(context, p(body.x + unit * (1.05 + eye), body.y - unit * 0.4), unit * 0.08, Tone(0x1C0E16).color)
        }
    }
}

/// The far end of the map: a base on the moon, with home hanging in the sky.
struct MoonArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0xB9BEDC), surface: Tone(0x6E759C), shine: Tone(0x7DF0FF), joints: 1.6,
                           ground: [Tone(0x9AA0C4), Tone(0x646A96), Tone(0x3A3E66), Tone(0x1C1E3C)],
                           water: [Tone(0xB4FFF4), Tone(0x4AD0F0), Tone(0x4A6CE0), Tone(0x3A2A8E)], glint: Tone(0xFFFFFF))
    let spacing = 4.3

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.14) + unit * 0.4
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x05061A), Tone(0x0E1038), Tone(0x2A1F5E), Tone(0x5A3A86)])
        GameArt.stars(context, view.size, bottom: base, time: view.time, opacity: 1)
        // A band of distant stars.
        for index in 0..<9 {
            let t = Double(index) / 8
            GameArt.glow(context, p(view.width * (1.05 - 1.1 * t), base - unit * (5.5 + 8 * t)), unit * (2.4 + GameArt.noise(index, 1901)), Tone([0x8A6CF0, 0x4AB4F0, 0xF07AC4][index % 3]), 0.28)
        }
        home(context, p(view.width * 0.3 - view.scroll(0.002).truncatingRemainder(dividingBy: unit * 2), base - unit * 8.6), unit * 1.75)
        shootingStars(context, view)

        let far = GameArt.ridge(view.size, base: base - unit * 0.5, height: unit * 3.4, step: unit * 3.6, offset: view.scroll(0.05), salt: 1911, sharpness: 0.55)
        GameArt.fillRidge(context, far, bottom: base, top: Tone(0x7A80B8), foot: Tone(0x4A4E88))
        rocket(context, view, base: base)
        let near = GameArt.ridge(view.size, base: base + unit * 0.1, height: unit * 1.9, step: unit * 4.4, offset: view.scroll(0.13), salt: 1921, sharpness: 0.35)
        GameArt.fillRidge(context, near, bottom: base + unit * 0.4, top: Tone(0xA6ACD2), foot: Tone(0x666C9E))
        GameArt.row(view.scroll(0.22), slot: unit * 12, width: view.width) { index, x in
            station(context, p(x + unit * (3 + 3 * GameArt.noise(index, 1931)), base + unit * 0.35), unit * 1.05, isLit: sin(view.time * 2 + Double(index)) > 0)
        }
        GameArt.fill(context, view.size, top: base + unit * 0.3, tones: [Tone(0x8088B4), Tone(0x4A5080)])
        craters(context, view, base: base)
    }

    /// Home, with its seas and clouds.
    private func home(_ context: GraphicsContext, _ center: CGPoint, _ r: Double) {
        let p = GameArt.point, disc = GameArt.ellipse(center, r * 2, r * 2)
        GameArt.glow(context, center, r * 2.1, Tone(0x7CC8FF), 0.55)
        context.fill(disc, with: .linearGradient(Gradient(colors: [Tone(0x5AC4FF).color, Tone(0x1F6FD8).color]), startPoint: p(center.x - r, center.y - r), endPoint: p(center.x + r, center.y + r)))
        var inside = context
        inside.clip(to: disc)
        for (x, y, wide, tall) in [(-0.45, -0.35, 0.9, 0.75), (-0.2, 0.35, 0.5, 0.8), (0.62, -0.05, 0.65, 0.9), (0.35, -0.75, 0.6, 0.3)] { inside.fill(GameArt.ellipse(p(center.x + x * r, center.y + y * r), wide * r, tall * r), with: .color(Tone(0x4FBF6A).color)) }
        for (x, y, wide) in [(-0.1, -0.12, 1.2), (0.3, 0.42, 1.0), (-0.55, 0.62, 0.8), (0.1, -0.68, 0.7)] { inside.fill(GameArt.ellipse(p(center.x + x * r, center.y + y * r), wide * r, r * 0.15), with: .color(.white.opacity(0.85))) }
        inside.fill(GameArt.ellipse(p(center.x + r * 0.95, center.y + r * 0.7), r * 2.2, r * 2.4), with: .color(Tone(0x05061A).color(0.42)))
    }

    private func shootingStars(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        for star in 0..<3 {
            let clock = view.time / 3.7 + Double(star) * 0.37, round = Int(clock), t = clock.wrapped(1) * 2.6
            guard t < 1 else { continue }
            let x = view.width * (0.25 + 0.75 * GameArt.noise(round, 1941 + star)) - unit * 5 * t, y = view.height * 0.32 * GameArt.noise(round, 1944 + star) + unit * 2.4 * t
            GameArt.line(context, [CGPoint(x: x, y: y), CGPoint(x: x + unit * 1.7, y: y - unit * 0.8)], .white.opacity(0.8 * sin(t * .pi)), unit * 0.06)
        }
    }

    /// Now and then a rocket leaves for somewhere further.
    private func rocket(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.06), slot: unit * 15, width: view.width) { index, x in
            let t = (view.time / 14 + GameArt.noise(index, 1951)).wrapped(1), lift = t < 0.3 ? 0 : pow((t - 0.3) / 0.7, 2) * unit * 16
            let foot = p(x + unit * (7 + 3 * GameArt.noise(index, 1952)), base - unit * 0.7 - lift), s = unit * 0.85
            if t >= 0.3 {
                for puff in 0..<6 { GameArt.disc(context, p(foot.x + s * 0.25 * sin(Double(puff) * 2 + view.time * 6), foot.y + s * (0.5 + 0.5 * Double(puff))), s * (0.24 + 0.08 * Double(puff)), Tone(0xE4DCFF).color(0.55 - 0.08 * Double(puff))) }
                context.fill(GameArt.polygon([p(foot.x - s * 0.22, foot.y), p(foot.x + s * 0.22, foot.y), p(foot.x, foot.y + s * (1 + 0.25 * sin(view.time * 30)))]), with: .color(Tone(0xFFC04A).color))
            }
            for side in [-1.0, 1.0] { context.fill(GameArt.polygon([p(foot.x + side * s * 0.25, foot.y - s * 0.9), p(foot.x + side * s * 0.62, foot.y + s * 0.1), p(foot.x + side * s * 0.2, foot.y)]), with: .color(Tone(0xE8453A).color)) }
            context.fill(Path { path in
                path.move(to: p(foot.x - s * 0.3, foot.y))
                path.addCurve(to: p(foot.x, foot.y - s * 2.5), control1: p(foot.x - s * 0.5, foot.y - s * 1.2), control2: p(foot.x - s * 0.3, foot.y - s * 2.1))
                path.addCurve(to: p(foot.x + s * 0.3, foot.y), control1: p(foot.x + s * 0.3, foot.y - s * 2.1), control2: p(foot.x + s * 0.5, foot.y - s * 1.2))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [.white, Tone(0xB4B8D8).color]), startPoint: p(foot.x - s * 0.4, 0), endPoint: p(foot.x + s * 0.4, 0)))
            GameArt.disc(context, p(foot.x, foot.y - s * 1.45), s * 0.17, Tone(0x3AB4E8).color)
        }
    }

    /// Glass domes joined by a corridor, with gardens inside.
    func station(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double, isLit: Bool) {
        let p = GameArt.point
        context.fill(Path(CGRect(x: foot.x - s * 2.6, y: foot.y - s * 0.55, width: s * 5.2, height: s * 0.6)), with: .color(Tone(0xDDE0F2).color))
        for window in 0..<8 { context.fill(Path(roundedRect: CGRect(x: foot.x + s * (Double(window) * 0.62 - 2.35), y: foot.y - s * 0.4, width: s * 0.32, height: s * 0.24), cornerRadius: s * 0.06), with: .color(Tone(0xFFD87A).color)) }
        for (dx, r) in [(-1.5, 1.15), (1.35, 1.45)] {
            let center = p(foot.x + dx * s, foot.y - s * 0.5), radius = r * s
            GameArt.glow(context, p(center.x, center.y - radius * 0.4), radius * 1.6, Tone(0x7DF0FF), 0.35)
            for tree in [-0.5, -0.05, 0.42] {
                GameArt.line(context, [p(center.x + tree * radius, center.y), p(center.x + tree * radius, center.y - radius * 0.4)], Tone(0x6A4A3A).color, s * 0.09)
                GameArt.disc(context, p(center.x + tree * radius, center.y - radius * 0.48), radius * 0.2, Tone(0x4FC07A).color)
            }
            let dome = Path { path in
                path.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                path.closeSubpath()
            }
            context.fill(dome, with: .linearGradient(Gradient(colors: [Tone(0xE4FBFF).color(0.55), Tone(0x6CC8F0).color(0.25)]), startPoint: p(center.x - radius, center.y - radius), endPoint: center))
            context.stroke(dome, with: .color(.white.opacity(0.9)), lineWidth: s * 0.08)
        }
        GameArt.line(context, [p(foot.x, foot.y - s * 0.5), p(foot.x, foot.y - s * 2.6)], Tone(0xC4C8E4).color, s * 0.08)
        GameArt.disc(context, p(foot.x, foot.y - s * 2.65), s * 0.13, Tone(isLit ? 0xFF5A5A : 0x7A2A3A).color)
    }

    private func craters(_ context: GraphicsContext, _ view: TrailView, base: Double) {
        guard !view.isRiver else { return }
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(0.5), slot: unit * 3.6, width: view.width) { index, x in
            let spot = p(x + unit * 2 * GameArt.noise(index, 1961), base + unit * (0.55 + 0.5 * GameArt.noise(index, 1962))), wide = unit * (0.9 + 1.2 * GameArt.noise(index, 1963))
            context.fill(GameArt.ellipse(spot, wide, wide * 0.24), with: .color(Tone(0xC4C9E8).color))
            context.fill(GameArt.ellipse(p(spot.x + wide * 0.04, spot.y + wide * 0.02), wide * 0.8, wide * 0.16), with: .color(Tone(0x50568A).color))
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 1971) {
        case ..<0.24:
            // A dish listening to the stars.
            GameArt.line(context, [p(foot.x - unit * 0.6, foot.y), p(foot.x, foot.y - unit * 1.4), p(foot.x + unit * 0.6, foot.y)], Tone(0xB4B8D8).color, unit * 0.13)
            var dish = context
            dish.translateBy(x: foot.x, y: foot.y - unit * 1.9)
            dish.rotate(by: .degrees(-28 + 8 * sin(view.time * 0.5 + Double(index))))
            dish.fill(Path { path in
                path.move(to: p(-unit * 1.1, -unit * 0.25))
                path.addQuadCurve(to: p(unit * 1.1, -unit * 0.25), control: p(0, unit * 1.15))
                path.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [.white, Tone(0x9AA0C8).color]), startPoint: p(-unit, 0), endPoint: p(unit, 0)))
            dish.fill(GameArt.ellipse(p(0, -unit * 0.25), unit * 2.2, unit * 0.4), with: .color(Tone(0x7A80B0).color))
            GameArt.line(dish, [p(0, -unit * 0.2), p(0, -unit * 1.05)], Tone(0xDDE0F2).color, unit * 0.08)
            GameArt.disc(dish, p(0, -unit * 1.1), unit * 0.14, Tone(0xFF7A5A).color)
        case ..<0.46:
            // Glowing crystals.
            GameArt.glow(context, p(foot.x, foot.y - unit * 0.8), unit * 2, Tone(0x7DF0FF), 0.5)
            CavernArt.cluster(context, foot, unit * (1.5 + 0.8 * GameArt.noise(index, 1972)), Tone(index % 2 == 0 ? 0x7DF0FF : 0xE08CFF), salt: index, pulse: 0.7 + 0.3 * sin(view.time * 2 + Double(index)))
        case ..<0.62:
            // Someone waving.
            let s = unit * 0.95, wave = sin(view.time * 5 + Double(index)) * 0.25
            for leg in [-0.2, 0.2] { GameArt.line(context, [p(foot.x + leg * s, foot.y - s * 0.75), p(foot.x + leg * s, foot.y - s * 0.08)], Tone(0xDDE0F2).color, s * 0.3) }
            context.fill(Path(roundedRect: CGRect(x: foot.x - s * 0.52, y: foot.y - s * 1.65, width: s * 0.3, height: s * 0.85), cornerRadius: s * 0.1), with: .color(Tone(0x8A90B8).color))
            context.fill(Path(roundedRect: CGRect(x: foot.x - s * 0.36, y: foot.y - s * 1.6, width: s * 0.72, height: s), cornerRadius: s * 0.24), with: .color(.white))
            GameArt.line(context, [p(foot.x + s * 0.3, foot.y - s * 1.4), p(foot.x + s * 0.72, foot.y - s * (1.75 + wave * 0.4)), p(foot.x + s * (0.75 + wave), foot.y - s * 2.3)], Tone(0xF4F6FF).color, s * 0.22)
            GameArt.disc(context, p(foot.x, foot.y - s * 1.95), s * 0.44, .white)
            context.fill(GameArt.ellipse(p(foot.x + s * 0.08, foot.y - s * 1.95), s * 0.62, s * 0.5), with: .linearGradient(Gradient(colors: [Tone(0xFFD87A).color, Tone(0xE07A3A).color]), startPoint: p(foot.x, foot.y - s * 2.2), endPoint: p(foot.x, foot.y - s * 1.7)))
        case ..<0.76:
            // A rover, parked.
            let wheel = unit * 0.36
            context.fill(Path(roundedRect: CGRect(x: foot.x - unit * 1.3, y: foot.y - unit * 1.15, width: unit * 2.6, height: unit * 0.5), cornerRadius: unit * 0.15), with: .color(Tone(0xF0B43A).color))
            GameArt.line(context, [p(foot.x + unit * 0.7, foot.y - unit * 1.1), p(foot.x + unit * 0.9, foot.y - unit * 2)], Tone(0xDDE0F2).color, unit * 0.09)
            context.fill(Path(roundedRect: CGRect(x: foot.x + unit * 0.62, y: foot.y - unit * 2.3, width: unit * 0.6, height: unit * 0.36), cornerRadius: unit * 0.08), with: .color(Tone(0xDDE0F2).color))
            context.fill(GameArt.polygon([p(foot.x - unit * 1.2, foot.y - unit * 1.2), p(foot.x - unit * 0.9, foot.y - unit * 1.85), p(foot.x + unit * 0.5, foot.y - unit * 1.85), p(foot.x + unit * 0.2, foot.y - unit * 1.2)]), with: .color(Tone(0x2A5AB8).color))
            for x in [-0.95, 0.0, 0.95] {
                GameArt.disc(context, p(foot.x + x * unit, foot.y - wheel), wheel, Tone(0x2A2C48).color)
                GameArt.disc(context, p(foot.x + x * unit, foot.y - wheel), wheel * 0.45, Tone(0xC4C8E4).color)
            }
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Stars that fell in, still shining.
            GameArt.row(view.scroll(1.05), slot: unit * 1.7, width: view.width) { index, x in
                let spot = p(x + unit * GameArt.noise(index, 1981), view.ground + unit * (1.5 + 6.5 * GameArt.noise(index, 1982)) + sin(view.time * 1.3 + Double(index)) * unit * 0.1), r = unit * (0.13 + 0.14 * GameArt.noise(index, 1983))
                GameArt.glow(context, spot, r * 4, Tone(0xE4FFFF), 0.55)
                GameArt.star(context, spot, r, Tone(index % 3 == 0 ? 0xFFF0A0 : 0xFFFFFF).color(0.95))
            }
            return
        }
        // Craters cut open, with veins of light between them.
        var veins = Path()
        GameArt.row(view.scroll(1), slot: unit * 4.2, width: view.width) { index, x in
            var spot = p(x + unit * 2 * GameArt.noise(index, 1985), view.screen(view.from + x / unit).y + unit * 1.6)
            veins.move(to: spot)
            for step in 0..<5 {
                spot = p(spot.x + unit * 1.8 * (GameArt.noise(index * 5 + step, 1986) - 0.4), spot.y + unit * (0.5 + 0.8 * GameArt.noise(index * 5 + step, 1987)))
                veins.addLine(to: spot)
            }
        }
        context.stroke(veins, with: .color(Tone(0x7DF0FF).color(0.25)), style: StrokeStyle(lineWidth: unit * 0.3, lineCap: .round, lineJoin: .round))
        context.stroke(veins, with: .color(Tone(0xC4FBFF).color(0.85)), style: StrokeStyle(lineWidth: unit * 0.07, lineCap: .round, lineJoin: .round))
        GameArt.row(view.scroll(1), slot: unit * 3.1, width: view.width) { index, x in
            let at = x + unit * 2 * GameArt.noise(index, 1991), r = unit * (0.3 + 0.5 * GameArt.noise(index, 1992)), spot = p(at, view.screen(view.from + at / unit).y + unit * (1.8 + 5 * GameArt.noise(index, 1993)))
            GameArt.disc(context, spot, r, Tone(0x4A4F7C).color)
            GameArt.disc(context, p(spot.x - r * 0.15, spot.y - r * 0.18), r * 0.78, Tone(0x5E6492).color)
            for pit in 0..<3 { GameArt.disc(context, p(spot.x + r * 0.45 * cos(Double(pit) * 2.1 + Double(index)), spot.y + r * 0.45 * sin(Double(pit) * 2.1 + Double(index))), r * 0.17, Tone(0x3C4068).color) }
        }
    }

    /// Dust that never quite settles.
    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        for index in 0..<26 {
            let x = (GameArt.noise(index, 1995) * view.width * 1.2 - view.scroll(0.7)).wrapped(view.width * 1.2) - view.width * 0.1, y = view.ground - unit * 7 * GameArt.noise(index, 1996) + sin(view.time * 0.8 + Double(index)) * unit * 0.4
            GameArt.disc(context, CGPoint(x: x, y: y), unit * (0.03 + 0.05 * GameArt.noise(index, 1997)), Tone(0xDDF6FF).color(0.35 + 0.35 * sin(view.time + Double(index) * 2)))
        }
    }

    /// A flying saucer with its beam on.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, ship = p(head.x - unit * 1.9, head.y - unit * 4.4 + sin(view.time * 3) * unit * 0.2)
        context.fill(GameArt.polygon([p(ship.x - unit * 0.6, ship.y + unit * 0.3), p(ship.x + unit * 0.6, ship.y + unit * 0.3), p(head.x + unit * 0.15, head.y), p(head.x - unit * 3.6, head.y)]),
                     with: .linearGradient(Gradient(colors: [Tone(0xB4FF7A).color(0.85), Tone(0x7DFF9A).color(0.2)]), startPoint: ship, endPoint: p(ship.x, head.y)))
        for ring in 0..<3 {
            let t = (view.time * 1.2 + Double(ring) / 3).wrapped(1), wide = unit * (1.2 + 2.6 * t)
            context.stroke(GameArt.ellipse(p(ship.x + unit * 0.1 * t, ship.y + (head.y - ship.y) * (0.1 + 0.9 * t)), wide, wide * 0.18), with: .color(Tone(0xE4FFC4).color(0.8 * (1 - t))), lineWidth: unit * 0.07)
        }
        context.fill(Path { path in
            path.addArc(center: p(ship.x, ship.y - unit * 0.1), radius: unit * 0.95, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            path.closeSubpath()
        }, with: .linearGradient(Gradient(colors: [Tone(0xDDFBFF).color(0.9), Tone(0x6CC8F0).color(0.6)]), startPoint: p(ship.x - unit, ship.y - unit), endPoint: ship))
        // The pilot.
        context.fill(GameArt.ellipse(p(ship.x, ship.y - unit * 0.42), unit * 0.72, unit * 0.8), with: .color(Tone(0x7AD84A).color))
        for eye in [-0.16, 0.18] { context.fill(GameArt.ellipse(p(ship.x + eye * unit, ship.y - unit * 0.5), unit * 0.2, unit * 0.28), with: .color(Tone(0x16321A).color)) }
        context.fill(GameArt.ellipse(p(ship.x, ship.y + unit * 0.1), unit * 4, unit * 0.95), with: .linearGradient(Gradient(colors: [Tone(0xF0F2FF).color, Tone(0x8A8FC0).color, Tone(0x4A4E80).color]), startPoint: p(ship.x, ship.y - unit * 0.4), endPoint: p(ship.x, ship.y + unit * 0.55)))
        for light in 0..<6 {
            let isOn = Int(view.time * 6) % 6 == light || Int(view.time * 6 + 3) % 6 == light
            GameArt.disc(context, p(ship.x + unit * (Double(light) - 2.5) * 0.6, ship.y + unit * (0.22 - 0.028 * pow(Double(light) - 2.5, 2))), unit * 0.14, Tone(isOn ? 0xFFF27A : 0xE0508A).color)
        }
    }
}
