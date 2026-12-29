import SwiftUI

// Levels 1 to 3: the coast, the farms and the big trees.

/// Level 1. A bright lagoon with palms leaning over the boardwalk.
struct CoveArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0xF7DFA6), surface: Tone(0xC98F55), shine: Tone(0xF3CE97), joints: 0.55,
                           ground: [Tone(0xF9E3AE), Tone(0xEFC987), Tone(0xD9A462), Tone(0xA8703F)],
                           water: [Tone(0x9FF0E4), Tone(0x3CCFCB), Tone(0x149FB5), Tone(0x0E6C94)], glint: Tone(0xFFFFFF))
    let spacing = 4.6

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, sea = view.ground - unit * 3.4
        GameArt.fill(context, view.size, bottom: sea + 2, tones: [Tone(0x1C86D6), Tone(0x57B8EE), Tone(0xB6E6F6), Tone(0xFFF3D6)])
        let sun = p(view.width * 0.74, sea - unit * 4.6)
        GameArt.glow(context, sun, unit * 6, Tone(0xFFF7CF), 0.9)
        GameArt.disc(context, sun, unit * 0.85, Tone(0xFFFDEB).color)
        GameArt.clouds(context, view.size, from: sea - unit * 7, to: sea - unit * 2, count: 5, width: unit * 5, offset: view.scroll(0.03) + view.time * 4, tone: Tone(0xFFFFFF), opacity: 0.95, salt: 501)

        // Steep green islands standing in the sea.
        GameArt.row(view.scroll(0.06), slot: unit * 5.2, width: view.width) { index, x in
            let n = { GameArt.noise(index, 505 + $0) }
            guard n(0) < 0.8 else { return }
            let center = x + unit * 2.5 * n(1) + unit, half = unit * (0.9 + 1.1 * n(2)), tall = unit * (1.7 + 2.3 * n(3))
            let shape = Path { path in
                path.move(to: p(center - half, sea))
                path.addCurve(to: p(center - half * 0.15, sea - tall), control1: p(center - half * 1.1, sea - tall * 0.8), control2: p(center - half * 0.6, sea - tall))
                path.addCurve(to: p(center + half, sea), control1: p(center + half * 0.7, sea - tall * 0.95), control2: p(center + half * 0.95, sea - tall * 0.35))
                path.closeSubpath()
            }
            context.fill(shape, with: .linearGradient(Gradient(colors: [Tone(0x4FA37F).color, Tone(0x7FC0A6).color, Tone(0xD9CDA8).color]), startPoint: p(center, sea - tall), endPoint: p(center, sea)))
var shade = context
            shade.clip(to: shape)
            shade.fill(GameArt.ellipse(p(center + half * 0.95, sea - tall * 0.2), half * 1.5, tall * 1.9), with: .color(Tone(0x2F7F6A).color(0.35)))
        }
        // The lagoon, from deep blue to the shallows.
        GameArt.fill(context, view.size, top: sea, bottom: view.ground + unit * 2, tones: [Tone(0x1579B8), Tone(0x1FA6C4), Tone(0x5FD9D0), Tone(0xBDF3E2)])
        for band in 0..<9 {
            let t = Double(band) / 9, y = sea + unit * (0.15 + 3.4 * t * t)
            var glints = Path()
            GameArt.row(view.scroll(0.08 + 0.3 * t) + view.time * 5, slot: unit * (1.3 + 2.2 * t), width: view.width) { index, x in
                let long = unit * (0.3 + 1.1 * t) * GameArt.noise(index, 515 + band)
                glints.addPath(GameArt.ellipse(p(x + unit * GameArt.noise(index, 525 + band), y + sin(view.time + Double(index)) * unit * 0.04), long, unit * (0.03 + 0.05 * t)))
            }
            context.fill(glints, with: .color(.white.opacity(0.55)))
        }
        // Sailing boats.
        GameArt.row(view.scroll(0.16) + view.time * 6, slot: unit * 9, width: view.width) { index, x in
            let spot = p(x + unit * 5 * GameArt.noise(index, 531), sea + unit * (0.75 + 0.7 * GameArt.noise(index, 532))), s = unit * 0.95
            let tone = [Tone(0xFF6B4A), Tone(0xFFC928), Tone(0xFFFFFF)][Int(GameArt.noise(index, 533) * 2.99)]
            context.fill(GameArt.polygon([p(spot.x + s * 0.05, spot.y - s * 1.9), p(spot.x + s * 0.9, spot.y - s * 0.3), p(spot.x + s * 0.05, spot.y - s * 0.3)]), with: .color(tone.color))
            context.fill(GameArt.polygon([p(spot.x - s * 0.05, spot.y - s * 1.6), p(spot.x - s * 0.55, spot.y - s * 0.3), p(spot.x - s * 0.05, spot.y - s * 0.3)]), with: .color(.white.opacity(0.95)))
            context.fill(GameArt.polygon([p(spot.x - s * 0.8, spot.y - s * 0.2), p(spot.x + s, spot.y - s * 0.2), p(spot.x + s * 0.7, spot.y + s * 0.15), p(spot.x - s * 0.6, spot.y + s * 0.15)]), with: .color(Tone(0x7A4A2A).color))
        }
        guard !view.isRiver else { return }
        // Foam where the lagoon meets the sand.
        var foam = Path()
        GameArt.row(view.scroll(0.8), slot: unit * 1.1, width: view.width) { index, x in
            foam.addPath(GameArt.ellipse(p(x, view.ground + view.sink(0.1) - unit * (0.5 + 0.12 * sin(view.time * 1.2 + Double(index)))), unit * 1.6, unit * 0.5))
        }
        context.fill(foam, with: .color(.white.opacity(0.75)))
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit, n = GameArt.noise(index, 541)
        switch n {
        case ..<0.45: palm(context, foot, unit * (4 + 2.2 * GameArt.noise(index, 542)), lean: GameArt.noise(index, 543) - 0.4, time: view.time + Double(index))
        case ..<0.6:
            // A striped parasol.
            let top = p(foot.x + unit * 0.2, foot.y - unit * 2.1)
            GameArt.line(context, [foot, top], Tone(0xF4F6FA).color, unit * 0.1)
            for slice in 0..<6 {
                let a = Double.pi + Double(slice) * .pi / 6, b = a + .pi / 6
                context.fill(GameArt.polygon([p(top.x, top.y - unit * 0.1), p(top.x + cos(a) * unit * 1.25, top.y + unit * 0.45 + sin(a) * unit * 0.75), p(top.x + cos(b) * unit * 1.25, top.y + unit * 0.45 + sin(b) * unit * 0.75)]),
                             with: .color(slice % 2 == 0 ? Tone(0xFF5A5F).color : .white))
            }
        case ..<0.74:
            for (offset, tone) in [(-0.25, Tone(0xFFC928)), (0.25, Tone(0x2FB6E8))] {
                let base = p(foot.x + offset * unit, foot.y), board = GameArt.ellipse(p(base.x, base.y - unit * 1.05), unit * 0.46, unit * 2.2)
                context.fill(board, with: .color(tone.color))
                GameArt.line(context, [p(base.x, base.y - unit * 0.15), p(base.x, base.y - unit * 2)], .white.opacity(0.85), unit * 0.07)
            }
        case ..<0.88: grass(context, foot, unit)
        default: break
        }
    }

    private func grass(_ context: GraphicsContext, _ foot: CGPoint, _ unit: Double) {
        for blade in 0..<7 {
            let a = Double(blade) / 6 - 0.5
            GameArt.line(context, [foot, GameArt.point(foot.x + a * unit * 0.9, foot.y - unit * (0.8 - abs(a) * 0.5))], Tone(blade % 2 == 0 ? 0x8FBF5A : 0x5E9C4C).color, unit * 0.08)
        }
    }

    func palm(_ context: GraphicsContext, _ foot: CGPoint, _ height: Double, lean: Double, time: Double) {
        let p = GameArt.point, crown = p(foot.x + lean * height * 0.6 + sin(time) * height * 0.012, foot.y - height)
        let trunk = Path { path in
            path.move(to: foot)
            path.addQuadCurve(to: crown, control: p(foot.x + lean * height * 0.05, foot.y - height * 0.6))
        }
        context.stroke(trunk, with: .color(Tone(0x7E5637).color), style: StrokeStyle(lineWidth: height * 0.065, lineCap: .round))
        context.stroke(trunk, with: .color(Tone(0xB98757).color), style: StrokeStyle(lineWidth: height * 0.045, dash: [height * 0.03, height * 0.022]))
        for leaf in 0..<8 {
            let side = leaf % 2 == 0 ? 1.0 : -1.0, step = Double(leaf / 2)
            let reach = height * (0.42 - 0.03 * step), drop = height * (0.26 - 0.16 * step) + sin(time * 1.6 + Double(leaf)) * height * 0.015
            let tip = p(crown.x + side * reach, crown.y + drop)
            let frond = Path { path in
                path.move(to: crown)
                path.addQuadCurve(to: tip, control: p(crown.x + side * reach * 0.5, crown.y + drop - height * 0.24))
                path.addQuadCurve(to: crown, control: p(crown.x + side * reach * 0.42, crown.y + drop - height * 0.07))
            }
            context.fill(frond, with: .linearGradient(Gradient(colors: [Tone(0x1F7A4A).color, Tone(leaf < 4 ? 0x3FA45B : 0x7CCB5E).color]), startPoint: crown, endPoint: tip))
        }
        for nut in [-0.03, 0.035] { GameArt.disc(context, p(crown.x + nut * height, crown.y + height * 0.035), height * 0.032, Tone(0x5A3A22).color) }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Bright fish under the boat.
            GameArt.row(view.scroll(0.9) - view.time * 16, slot: unit * 4.2, width: view.width) { index, x in
                let spot = p(x + unit * 2 * GameArt.noise(index, 551), view.ground + unit * (1.8 + 5.5 * GameArt.noise(index, 552))), s = unit * (0.3 + 0.3 * GameArt.noise(index, 553))
                let tone = [Tone(0xFFC928), Tone(0xFF7A4A), Tone(0xF4F6FA)][Int(GameArt.noise(index, 554) * 2.99)], flick = sin(view.time * 7 + Double(index)) * s * 0.25
                context.fill(GameArt.ellipse(spot, s * 2, s), with: .color(tone.color(0.8)))
                context.fill(GameArt.polygon([p(spot.x - s * 0.8, spot.y), p(spot.x - s * 1.6, spot.y - s * 0.45 + flick), p(spot.x - s * 1.6, spot.y + s * 0.45 + flick)]), with: .color(tone.color(0.8)))
                GameArt.disc(context, p(spot.x + s * 0.6, spot.y - s * 0.1), s * 0.1, Tone(0x20242E).color)
            }
            return
        }
        GameArt.row(view.scroll(1), slot: unit * 1.9, width: view.width) { index, x in
            let n = { GameArt.noise(index, 561 + $0) }, metres = view.from + (x + unit * n(0)) / unit
            let spot = p(x + unit * n(0), view.screen(metres).y + unit * (1.6 + 5 * n(1))), s = unit * (0.13 + 0.16 * n(2))
            if n(3) < 0.4 {
                // Scallop shells.
                for rib in 0..<5 { GameArt.line(context, [spot, p(spot.x + cos(.pi * (0.15 + 0.175 * Double(rib))) * s * 1.7, spot.y - sin(.pi * (0.15 + 0.175 * Double(rib))) * s * 1.7)], Tone(0xFFF1DE).color(0.85), s * 0.6) }
            } else if n(3) < 0.55 {
                GameArt.star(context, spot, s * 1.7, Tone(0xE8764A).color)
            } else {
                context.fill(GameArt.ellipse(spot, s * 2.4, s * 1.4), with: .color(Tone(0xB9834C).color(0.45)))
            }
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        // Gulls.
        for index in 0..<4 {
            let unit = view.unit, x = view.width * 1.2 - (view.time * (14 + 6 * GameArt.noise(index, 571)) + view.width * 1.7 * GameArt.noise(index, 572)).wrapped(view.width * 1.6)
            let y = view.ground - unit * (6 + 3 * GameArt.noise(index, 573)), wing = unit * 0.42, flap = sin(view.time * 4 + Double(index) * 2) * wing * 0.45
            context.stroke(Path { path in
                path.move(to: CGPoint(x: x - wing, y: y - flap))
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - wing * 0.45, y: y - wing * 0.5 - flap))
                path.addQuadCurve(to: CGPoint(x: x + wing, y: y - flap), control: CGPoint(x: x + wing * 0.45, y: y - wing * 0.5 - flap))
            }, with: .color(.white), style: StrokeStyle(lineWidth: unit * 0.09, lineCap: .round))
        }
    }

    /// A great curling wave.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, tall = unit * (4.3 + 0.2 * sin(view.time * 3)), back = head.x - unit * 9
        let body = Path { path in
            path.move(to: p(head.x - unit * 0.6, head.y + unit * 0.3))
            path.addCurve(to: p(head.x + unit * 0.5, head.y - tall * 0.78), control1: p(head.x - unit * 2.6, head.y - tall * 0.25), control2: p(head.x - unit * 1.5, head.y - tall * 0.85))
            path.addCurve(to: p(head.x - unit * 2.2, head.y - tall), control1: p(head.x - unit * 0.1, head.y - tall * 1.05), control2: p(head.x - unit, head.y - tall * 1.08))
            path.addCurve(to: p(back, head.y - tall * 0.5), control1: p(head.x - unit * 4.5, head.y - tall * 0.92), control2: p(head.x - unit * 6, head.y - tall * 0.5))
            path.addLine(to: p(back, head.y + unit * 0.3))
            path.closeSubpath()
        }
        context.fill(body, with: .linearGradient(Gradient(colors: [Tone(0xBDF6EC).color(0.97), Tone(0x2CB9C9).color(0.97), Tone(0x0E6FA0).color]), startPoint: p(head.x, head.y - tall), endPoint: p(head.x, head.y)))
        var inside = context
        inside.clip(to: body)
        for streak in 0..<6 {
            let x = head.x - unit * (1.5 + Double(streak) * 0.95)
            inside.stroke(Path { path in
                path.move(to: p(x + unit * 0.6, head.y + unit * 0.3))
                path.addQuadCurve(to: p(x + unit * 1.1, head.y - tall * 0.95), control: p(x - unit * 0.9, head.y - tall * 0.5))
            }, with: .color(.white.opacity(0.35)), lineWidth: unit * 0.12)
        }
        for index in 0..<26 {
            let t = Double(index) / 25, puff = unit * (0.24 + 0.24 * GameArt.noise(index, 581)), churn = sin(view.time * 7 + Double(index) * 1.7) * unit * 0.12
            GameArt.disc(context, p(head.x + unit * 0.55 - t * unit * 3.2, head.y - tall * (0.8 + 0.24 * sin(t * .pi)) + churn), puff, .white)
            GameArt.disc(context, p(head.x - unit * 0.7 + unit * 1.1 * GameArt.noise(index, 582), head.y - unit * 0.6 * GameArt.noise(index, 583) + churn), puff * 0.8, .white.opacity(0.9))
        }
    }
}

/// Level 2. Late afternoon over rolling fields, a red barn and rows of sunflowers.
struct FarmlandArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0x8CBF4A), surface: Tone(0xC79A62), shine: Tone(0xE8C48E), joints: nil,
                           ground: [Tone(0x9A6238), Tone(0x7C4A2A), Tone(0x5A331F), Tone(0x3B2116)],
                           water: [Tone(0xC9E3B0), Tone(0x7FB994), Tone(0x3F8A7E), Tone(0x22585C)], glint: Tone(0xFFF4C8))
    let spacing = 2.7

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.12)
        GameArt.fill(context, view.size, bottom: base, tones: [Tone(0x3E7FC4), Tone(0x8DB8DC), Tone(0xFFD79A), Tone(0xFFB868)])
        let sun = p(view.width * 0.24, base - unit * 5.4)
        GameArt.glow(context, sun, unit * 7.5, Tone(0xFFE9A6), 0.95)
        GameArt.disc(context, sun, unit * 1.05, Tone(0xFFF6D2).color)
        GameArt.clouds(context, view.size, from: base - unit * 10, to: base - unit * 6.5, count: 5, width: unit * 4.6, offset: view.scroll(0.03) + view.time * 3, tone: Tone(0xFFEBCB), opacity: 0.85, salt: 601)

        let far = GameArt.ridge(view.size, base: base - unit * 1.6, height: unit * 2.4, step: unit * 6, offset: view.scroll(0.05), salt: 604, sharpness: 0)
        GameArt.fillRidge(context, far, bottom: base, top: Tone(0x86A978), foot: Tone(0xC9C98A))
        patchwork(context, view, base: base - unit * 0.4, height: unit * 2.3, step: unit * 5.4, scroll: view.scroll(0.14), salt: 607, tones: [Tone(0x7DB04A), Tone(0xD9C04E), Tone(0x5C9A44), Tone(0xE6A640)])
        GameArt.row(view.scroll(0.14), slot: unit * 7.4, width: view.width) { index, x in
            let spot = p(x + unit * 3 * GameArt.noise(index, 611), base - unit * (1.7 + 0.4 * GameArt.noise(index, 612)))
            if index % 2 == 0 { windmill(context, spot, unit * 1.05, turn: view.time * 0.8 + Double(index)) }
            else { barn(context, spot, unit * 1.05) }
        }
        patchwork(context, view, base: base + unit * 0.7, height: unit * 1.9, step: unit * 4.6, scroll: view.scroll(0.34), salt: 617, tones: [Tone(0xF0B93A), Tone(0x6BAA3F), Tone(0xE8CF62), Tone(0x4C8E3C)])
        // Round trees along the near hedge.
        GameArt.row(view.scroll(0.55), slot: unit * 2.6, width: view.width) { index, x in
            guard GameArt.noise(index, 621) < 0.55 else { return }
            let foot = p(x + unit * GameArt.noise(index, 622), base + unit * 0.1), r = unit * (0.6 + 0.45 * GameArt.noise(index, 623))
            GameArt.line(context, [foot, p(foot.x, foot.y - r)], Tone(0x5B3B22).color, r * 0.25)
            GameArt.disc(context, p(foot.x, foot.y - r * 1.7), r, Tone(0x2F6B34).color)
            GameArt.disc(context, p(foot.x - r * 0.3, foot.y - r * 2), r * 0.66, Tone(0x5B9A3E).color)
            GameArt.disc(context, p(foot.x - r * 0.45, foot.y - r * 2.2), r * 0.3, Tone(0xA8CF58).color)
        }
        GameArt.fill(context, view.size, top: base, tones: [Tone(0x7DB04A), Tone(0x5C8A3A)])
    }

    /// Hills striped with crops. The stripes follow the slope.
    private func patchwork(_ context: GraphicsContext, _ view: TrailView, base: Double, height: Double, step: Double, scroll: Double, salt: Int, tones: [Tone]) {
        let p = GameArt.point, unit = view.unit
        let outline = GameArt.ridge(view.size, base: base, height: height, step: step, offset: scroll, salt: salt, sharpness: 0)
        guard let first = outline.first, let last = outline.last else { return }
        let hill = GameArt.polygon(outline + [p(last.x, view.ground + unit * 3), p(first.x, view.ground + unit * 3)])
        context.fill(hill, with: .color(tones[0].color))
        var inside = context
        inside.clip(to: hill)
        GameArt.row(scroll, slot: step * 0.62, width: view.width, margin: 2) { index, x in
            let tone = tones[((index % tones.count) + tones.count) % tones.count], top = base - height * 1.1, wide = step * 0.62, low = base + unit * 1.6
            inside.fill(GameArt.polygon([p(x, top), p(x + wide, top), p(x + wide * 1.9, low), p(x + wide * 0.9, low)]), with: .color(tone.color))
            var rows = Path()
            for furrow in 1..<6 {
                let t = Double(furrow) / 6
                rows.move(to: p(x + wide * t, top))
                rows.addLine(to: p(x + wide * (0.9 + t), low))
            }
            inside.stroke(rows, with: .color(tone.mixed(with: Tone(0x2F3A12), 0.4).color(0.55)), lineWidth: unit * 0.07)
        }
        context.stroke(Path { $0.addLines(outline) }, with: .color(Tone(0xFFF2B8).color(0.6)), lineWidth: unit * 0.08)
    }

    func windmill(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double, turn: Double) {
        let p = GameArt.point, hub = p(foot.x, foot.y - s * 2.5)
        context.fill(GameArt.polygon([p(foot.x - s * 0.62, foot.y + s * 0.3), p(foot.x - s * 0.36, hub.y), p(foot.x + s * 0.36, hub.y), p(foot.x + s * 0.62, foot.y + s * 0.3)]),
                     with: .linearGradient(Gradient(colors: [Tone(0xFFF6E2).color, Tone(0xD9C3A0).color]), startPoint: p(foot.x - s * 0.5, 0), endPoint: p(foot.x + s * 0.5, 0)))
        context.fill(GameArt.polygon([p(hub.x - s * 0.46, hub.y + s * 0.02), p(hub.x, hub.y - s * 0.55), p(hub.x + s * 0.46, hub.y + s * 0.02)]), with: .color(Tone(0xB5482E).color))
        context.fill(Path(roundedRect: CGRect(x: foot.x - s * 0.15, y: foot.y - s * 0.4, width: s * 0.3, height: s * 0.7), cornerRadius: s * 0.15), with: .color(Tone(0x6B3E26).color))
        for blade in 0..<4 {
            let a = turn + Double(blade) * .pi / 2, dx = cos(a), dy = sin(a)
            GameArt.line(context, [hub, p(hub.x + dx * s * 1.75, hub.y + dy * s * 1.75)], Tone(0x6B3E26).color, s * 0.07)
            context.fill(GameArt.polygon([p(hub.x + dx * s * 0.4, hub.y + dy * s * 0.4), p(hub.x + dx * s * 1.7, hub.y + dy * s * 1.7),
                                          p(hub.x + dx * s * 1.7 - dy * s * 0.36, hub.y + dy * s * 1.7 + dx * s * 0.36), p(hub.x + dx * s * 0.4 - dy * s * 0.36, hub.y + dy * s * 0.4 + dx * s * 0.36)]), with: .color(Tone(0xFFFDF4).color(0.92)))
        }
        GameArt.disc(context, hub, s * 0.12, Tone(0x3B2418).color)
    }

    func barn(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double) {
        let p = GameArt.point
        // Silo behind, then the barn.
        context.fill(Path(roundedRect: CGRect(x: foot.x + s * 1.25, y: foot.y - s * 2.3, width: s * 0.75, height: s * 2.6), cornerRadius: s * 0.36), with: .linearGradient(Gradient(colors: [Tone(0xF1F1EC).color, Tone(0xA9B0B4).color]), startPoint: p(foot.x + s * 1.25, 0), endPoint: p(foot.x + s * 2, 0)))
        let wall = Tone(0xC23B2C)
        context.fill(GameArt.polygon([p(foot.x - s * 1.15, foot.y + s * 0.3), p(foot.x - s * 1.15, foot.y - s * 0.95), p(foot.x - s * 0.75, foot.y - s * 1.6), p(foot.x, foot.y - s * 1.95), p(foot.x + s * 0.75, foot.y - s * 1.6), p(foot.x + s * 1.15, foot.y - s * 0.95), p(foot.x + s * 1.15, foot.y + s * 0.3)]), with: .color(wall.color))
        GameArt.line(context, [p(foot.x - s * 1.25, foot.y - s * 0.85), p(foot.x - s * 0.8, foot.y - s * 1.62), p(foot.x, foot.y - s * 2), p(foot.x + s * 0.8, foot.y - s * 1.62), p(foot.x + s * 1.25, foot.y - s * 0.85)], Tone(0x5B2A24).color, s * 0.15)
        let door = CGRect(x: foot.x - s * 0.45, y: foot.y - s * 0.7, width: s * 0.9, height: s)
        context.fill(Path(door), with: .color(Tone(0x8E2820).color))
        context.stroke(Path(door), with: .color(.white), lineWidth: s * 0.07)
        GameArt.line(context, [p(door.minX, door.minY), p(door.maxX, door.maxY)], .white, s * 0.06)
        GameArt.line(context, [p(door.maxX, door.minY), p(door.minX, door.maxY)], .white, s * 0.06)
        context.fill(Path(CGRect(x: foot.x - s * 0.18, y: foot.y - s * 1.4, width: s * 0.36, height: s * 0.32)), with: .color(Tone(0xFFE9A6).color))
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        // White fence most of the way, with things standing at it.
        if GameArt.noise(index / 5, 631) < 0.6 {
            for post in 0..<3 { GameArt.line(context, [p(foot.x + Double(post) * unit * 0.9, foot.y), p(foot.x + Double(post) * unit * 0.9, foot.y - unit * 0.95)], Tone(0xFBF7EC).color, unit * 0.13) }
            for rail in [0.35, 0.72] { GameArt.line(context, [p(foot.x - unit * 0.2, foot.y - unit * rail), p(foot.x + unit * 2.3, foot.y - unit * rail)], Tone(0xE9E1CE).color, unit * 0.1) }
        }
        switch GameArt.noise(index, 632) {
        case ..<0.5:
            for stem in 0..<3 { sunflower(context, p(foot.x + (Double(stem) - 1) * unit * 0.72, foot.y), unit * (1.75 + 0.6 * GameArt.noise(index * 3 + stem, 633)), sway: sin(view.time * 1.3 + Double(index + stem)) * 0.05) }
        case ..<0.68:
            let r = unit * 0.72, center = p(foot.x, foot.y - r * 0.95)
            GameArt.disc(context, center, r, Tone(0xD9A441).color)
            for ring in [0.78, 0.52, 0.26] { context.stroke(GameArt.ellipse(center, r * 2 * ring, r * 2 * ring), with: .color(Tone(0xA8742A).color(0.8)), lineWidth: unit * 0.05) }
        case ..<0.8:
            // A scarecrow.
            let head = p(foot.x, foot.y - unit * 2.15)
            GameArt.line(context, [foot, head], Tone(0x7A5230).color, unit * 0.1)
            GameArt.line(context, [p(foot.x - unit * 0.8, foot.y - unit * 1.5), p(foot.x + unit * 0.8, foot.y - unit * 1.6)], Tone(0x3E6FA8).color, unit * 0.26)
            GameArt.line(context, [p(foot.x, foot.y - unit * 0.8), p(foot.x, foot.y - unit * 1.55)], Tone(0x3E6FA8).color, unit * 0.5)
            GameArt.disc(context, head, unit * 0.28, Tone(0xF1D9A4).color)
            context.fill(GameArt.polygon([p(head.x - unit * 0.55, head.y - unit * 0.12), p(head.x + unit * 0.55, head.y - unit * 0.18), p(head.x + unit * 0.2, head.y - unit * 0.3), p(head.x + unit * 0.02, head.y - unit * 0.78), p(head.x - unit * 0.22, head.y - unit * 0.28)]), with: .color(Tone(0x8A5A2C).color))
        default: break
        }
    }

    private func sunflower(_ context: GraphicsContext, _ foot: CGPoint, _ height: Double, sway: Double) {
        let p = GameArt.point, head = p(foot.x + sway * height, foot.y - height), r = height * 0.15
        GameArt.line(context, [foot, head], Tone(0x4C8A36).color, height * 0.045)
        for (side, up) in [(-1.0, 0.35), (1.0, 0.5)] { context.fill(GameArt.ellipse(p(foot.x + side * height * 0.12, foot.y - height * up), height * 0.24, height * 0.09), with: .color(Tone(0x6BAA3F).color)) }
        var petals = Path()
        for petal in 0..<12 {
            let a = Double(petal) * .pi / 6, tip = p(head.x + cos(a) * r * 1.75, head.y + sin(a) * r * 1.75)
            petals.addPath(GameArt.polygon([p(head.x + cos(a - 0.28) * r, head.y + sin(a - 0.28) * r), tip, p(head.x + cos(a + 0.28) * r, head.y + sin(a + 0.28) * r)]))
        }
        context.fill(petals, with: .color(Tone(0xFFC928).color))
        GameArt.disc(context, head, r * 1.05, Tone(0x6B3E1C).color)
        GameArt.disc(context, p(head.x - r * 0.2, head.y - r * 0.2), r * 0.5, Tone(0x8F5A2A).color)
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Lily pads.
            GameArt.row(view.scroll(1.1), slot: unit * 3.4, width: view.width) { index, x in
                let spot = p(x + unit * 2 * GameArt.noise(index, 641), view.ground + unit * (2 + 5.5 * GameArt.noise(index, 642))), s = unit * (0.7 + 0.5 * GameArt.noise(index, 643))
                context.fill(GameArt.ellipse(spot, s * 1.5, s * 0.55), with: .color(Tone(0x4C8E3C).color))
                context.fill(GameArt.ellipse(p(spot.x - s * 0.1, spot.y - s * 0.05), s * 1.2, s * 0.38), with: .color(Tone(0x7DB04A).color))
                if index % 3 == 0 { for petal in 0..<5 { GameArt.line(context, [spot, p(spot.x + (Double(petal) - 2) * s * 0.13, spot.y - s * 0.35)], Tone(0xFFB7C8).color, s * 0.13) } }
            }
            return
        }
        // Carrots and turnips under the fields.
        GameArt.row(view.scroll(1), slot: unit * 1.15, width: view.width) { index, x in
            let n = { GameArt.noise(index, 645 + $0) }, metres = view.from + (x + unit * n(0) * 0.6) / unit, surface = view.screen(metres).y
            let top = p(x + unit * n(0) * 0.6, surface + unit * 0.85), long = unit * (0.7 + 0.6 * n(1))
            if n(2) < 0.35 {
                context.fill(Path { path in
                    path.move(to: p(top.x - unit * 0.17, top.y))
                    path.addQuadCurve(to: p(top.x, top.y + long), control: p(top.x - unit * 0.13, top.y + long * 0.6))
                    path.addQuadCurve(to: p(top.x + unit * 0.17, top.y), control: p(top.x + unit * 0.13, top.y + long * 0.6))
                    path.closeSubpath()
                }, with: .color(Tone(0xF08A2B).color))
            } else if n(2) < 0.5 {
                GameArt.disc(context, p(top.x, top.y + unit * 0.24), unit * 0.25, Tone(0xE8D9E0).color)
                GameArt.disc(context, p(top.x, top.y + unit * 0.14), unit * 0.2, Tone(0xB65A8E).color)
            }
            let stone = p(x + unit * n(3), surface + unit * (2.6 + 5 * n(4)))
            context.fill(GameArt.ellipse(stone, unit * (0.3 + 0.4 * n(5)), unit * (0.2 + 0.18 * n(6))), with: .color(Tone(0xB98F66).color(0.5)))
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit
        // Seeds drifting in the low light.
        for index in 0..<16 {
            let x = (GameArt.noise(index, 651) * view.width * 1.2 - view.scroll(0.5) + view.time * 12).wrapped(view.width * 1.2) - view.width * 0.1
            let y = view.ground - unit * (0.6 + 6 * GameArt.noise(index, 652)) + sin(view.time + Double(index)) * unit * 0.3
            GameArt.disc(context, CGPoint(x: x, y: y), unit * 0.07, Tone(0xFFF6D2).color(0.8))
        }
    }

    /// A furious flock of geese.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit
        for bird in (0..<7).reversed() {
            let n = { GameArt.noise(bird, 661 + $0) }, run = view.time * (9 + n(0)) + Double(bird)
            let s = unit * (0.95 + 0.25 * n(1)), at = p(head.x - unit * (0.4 + Double(bird) * 0.95), head.y - s * 0.55 - abs(sin(run)) * s * 0.35 - (bird % 3 == 2 ? s * 1.5 : 0))
            let flap = sin(run * 1.3)
            for leg in [-1.0, 1.0] { GameArt.line(context, [p(at.x, at.y + s * 0.3), p(at.x + sin(run * 2) * leg * s * 0.25, at.y + s * 0.62)], Tone(0xF08A2B).color, s * 0.08) }
            context.fill(GameArt.ellipse(at, s * 1.35, s * 0.72), with: .color(Tone(0xF7F4EC).color))
            context.fill(GameArt.polygon([p(at.x - s * 0.5, at.y - s * 0.1), p(at.x - s * 1.05, at.y - s * 0.35), p(at.x - s * 0.5, at.y + s * 0.18)]), with: .color(Tone(0xDAD5C8).color))
            let beak = p(at.x + s * 1.12, at.y - s * 0.62)
            GameArt.line(context, [p(at.x + s * 0.42, at.y - s * 0.12), p(at.x + s * 0.78, at.y - s * 0.52), beak], Tone(0xF7F4EC).color, s * 0.2)
            GameArt.line(context, [p(beak.x + s * 0.08, beak.y - s * 0.03), p(beak.x + s * 0.34, beak.y - s * 0.09)], Tone(0xF08A2B).color, s * 0.1)
            GameArt.line(context, [p(beak.x + s * 0.08, beak.y + s * 0.03), p(beak.x + s * 0.3, beak.y + s * 0.12)], Tone(0xD86A1B).color, s * 0.07)
            GameArt.disc(context, p(beak.x + s * 0.02, beak.y - s * 0.03), s * 0.045, Tone(0x20242E).color)
            context.fill(GameArt.polygon([p(at.x + s * 0.2, at.y - s * 0.15), p(at.x - s * 0.55, at.y - s * (0.3 + 0.75 * flap)), p(at.x - s * 0.35, at.y + s * 0.05)]), with: .color(Tone(0xC9C3B4).color))
        }
    }
}

/// Level 3. Under giant trees, with mist and shafts of light between the trunks.
struct RedwoodArt: LandscapeArt {
    let trail = TrailStyle(edge: Tone(0x5F8F3E), surface: Tone(0x7A5236), shine: Tone(0xB98A5E), joints: nil,
                           ground: [Tone(0x4A3222), Tone(0x3A2519), Tone(0x281912), Tone(0x170E0B)],
                           water: [Tone(0xA9CDA6), Tone(0x4F8F78), Tone(0x235A54), Tone(0x103434)], glint: Tone(0xE9FFE2))
    let spacing = 2.2

    func backdrop(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, base = view.ground + view.sink(0.1) + unit * 0.4
        GameArt.fill(context, view.size, tones: [Tone(0x5E8F6E), Tone(0xA9CBA0), Tone(0xE6EFC2), Tone(0xBFD8A4), Tone(0x6F9A6A)])
        GameArt.glow(context, p(view.width * 0.68, base - unit * 8.5), unit * 8, Tone(0xFFFBD8), 0.9)

        trunks(context, view, base: base - unit * 1.3, depth: 0.08, slot: 1.5, wide: 0.55, tone: Tone(0x9DBB98), shade: Tone(0x8BAF8C), salt: 701)
        mist(context, view, y: base - unit * 1.2, tone: Tone(0xE4F0CF), strength: 0.75)
        trunks(context, view, base: base - unit * 0.6, depth: 0.2, slot: 2.7, wide: 1.05, tone: Tone(0x7C8F68), shade: Tone(0x5E7A5A), salt: 711)
        // Light coming down through the canopy.
        for beam in 0..<5 {
            let x = view.width * (0.1 + 0.24 * Double(beam)) - view.scroll(0.05).wrapped(view.width * 0.24), glow = 0.16 + 0.07 * sin(view.time * 0.6 + Double(beam) * 2)
            context.fill(GameArt.polygon([p(x + unit * 4.5, -10), p(x + unit * 6.1, -10), p(x + unit * 1.4, base), p(x - unit * 1.6, base)]),
                         with: .linearGradient(Gradient(colors: [Tone(0xFFFBD0).color(glow * 1.6), Tone(0xFFFBD0).color(glow * 0.3)]), startPoint: p(0, 0), endPoint: p(0, base)))
        }
        ferns(context, view, base: base - unit * 0.3, depth: 0.2, size: 0.9, tone: Tone(0x5F9150), salt: 716)
        mist(context, view, y: base - unit * 0.3, tone: Tone(0xD8E8C0), strength: 0.5)
        trunks(context, view, base: base + unit * 0.2, depth: 0.48, slot: 5.6, wide: 2.2, tone: Tone(0x9A5A3C), shade: Tone(0x5B2F22), salt: 721)
        ferns(context, view, base: base + unit * 0.35, depth: 0.48, size: 1.4, tone: Tone(0x3F7A3C), salt: 726)
        GameArt.fill(context, view.size, top: base + unit * 0.3, tones: [Tone(0x3E6B34), Tone(0x2A4A26)])
        // The canopy hides the tops.
        GameArt.row(view.scroll(0.3), slot: unit * 1.5, width: view.width) { index, x in
            let r = unit * (1.4 + 0.9 * GameArt.noise(index, 731))
            GameArt.disc(context, p(x, -r * 0.1 + unit * 0.4 * GameArt.noise(index, 732)), r, Tone(index % 2 == 0 ? 0x2E5B36 : 0x3F7443).color)
        }
    }

    private func trunks(_ context: GraphicsContext, _ view: TrailView, base: Double, depth: Double, slot: Double, wide: Double, tone: Tone, shade: Tone, salt: Int) {
        let p = GameArt.point, unit = view.unit
        GameArt.row(view.scroll(depth), slot: unit * slot, width: view.width) { index, x in
            let half = unit * wide * (0.32 + 0.24 * GameArt.noise(index, salt)), center = x + unit * slot * 0.6 * GameArt.noise(index, salt + 1) + half
            let trunk = Path { path in
                path.move(to: p(center - half * 0.78, -4))
                path.addLine(to: p(center - half, base - unit * wide * 0.9))
                path.addQuadCurve(to: p(center - half * 1.7, base + unit * 0.2), control: p(center - half * 1.05, base - unit * 0.1))
                path.addLine(to: p(center + half * 1.7, base + unit * 0.2))
                path.addQuadCurve(to: p(center + half, base - unit * wide * 0.9), control: p(center + half * 1.05, base - unit * 0.1))
                path.addLine(to: p(center + half * 0.78, -4))
                path.closeSubpath()
            }
            context.fill(trunk, with: .linearGradient(Gradient(colors: [shade.color, tone.color, shade.color]), startPoint: p(center - half, 0), endPoint: p(center + half * 1.1, 0)))
            guard wide > 0.8 else { return }
            var bark = Path()
            for groove in 0..<4 {
                let t = Double(groove) / 4 + 0.12 + 0.08 * GameArt.noise(index * 4 + groove, salt + 2), gx = center - half + 2 * half * t
                bark.move(to: p(gx, -4))
                bark.addQuadCurve(to: p(gx + (t - 0.5) * half * 0.7, base), control: p(gx + unit * 0.08, base * 0.5))
            }
            context.stroke(bark, with: .color(shade.mixed(with: Tone(0), 0.3).color(0.45)), lineWidth: unit * 0.05 * wide)
        }
    }

    private func mist(_ context: GraphicsContext, _ view: TrailView, y: Double, tone: Tone, strength: Double) {
        let unit = view.unit
        GameArt.fill(context, view.size, top: y - unit * 2.6, bottom: y + unit * 1.2, tonesWithOpacity: [(tone, 0), (tone, strength), (tone, 0)])
    }

    private func ferns(_ context: GraphicsContext, _ view: TrailView, base: Double, depth: Double, size: Double, tone: Tone, salt: Int) {
        let unit = view.unit
        var leaves = Path()
        GameArt.row(view.scroll(depth), slot: unit * size, width: view.width) { index, x in
            guard GameArt.noise(index, salt) < 0.8 else { return }
            RedwoodArt.fern(&leaves, GameArt.point(x + unit * GameArt.noise(index, salt + 1), base + unit * 0.2), unit * size * (0.7 + 0.5 * GameArt.noise(index, salt + 2)))
        }
        context.fill(leaves, with: .color(tone.color))
    }

    static func fern(_ path: inout Path, _ foot: CGPoint, _ size: Double) {
        for frond in 0..<7 {
            let a = Double.pi * (0.1 + 0.8 * Double(frond) / 6), tip = CGPoint(x: foot.x - cos(a) * size * 1.15, y: foot.y - sin(a) * size)
            let middle = CGPoint(x: foot.x - cos(a) * size * 0.5, y: foot.y - sin(a) * size * 0.85)
            path.move(to: foot)
            path.addQuadCurve(to: tip, control: CGPoint(x: middle.x - size * 0.08, y: middle.y - size * 0.12))
            path.addQuadCurve(to: foot, control: CGPoint(x: middle.x + size * 0.1, y: middle.y + size * 0.12))
        }
    }

    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint) {
        let p = GameArt.point, unit = view.unit
        switch GameArt.noise(index, 741) {
        case ..<0.5:
            var leaves = Path()
            Self.fern(&leaves, foot, unit * (0.9 + 0.6 * GameArt.noise(index, 742)))
            context.fill(leaves, with: .linearGradient(Gradient(colors: [Tone(0x8CC05A).color, Tone(0x3B7A38).color]), startPoint: p(foot.x, foot.y - unit * 1.2), endPoint: foot))
        case ..<0.68:
            // Red-capped toadstools.
            for (offset, size) in [(-0.3, 0.8), (0.22, 1.15), (0.62, 0.6)] {
                let s = unit * 0.62 * size, stem = p(foot.x + offset * unit, foot.y)
                GameArt.line(context, [stem, p(stem.x, stem.y - s)], Tone(0xFBF1DC).color, s * 0.3)
                let cap = Path { path in
                    path.move(to: p(stem.x - s * 0.65, stem.y - s * 0.9))
                    path.addQuadCurve(to: p(stem.x + s * 0.65, stem.y - s * 0.9), control: p(stem.x, stem.y - s * 2.1))
                    path.closeSubpath()
                }
                context.fill(cap, with: .color(Tone(0xD8362C).color))
                for (dx, dy) in [(-0.3, 1.08), (0.05, 1.3), (0.33, 1.05)] { GameArt.disc(context, p(stem.x + dx * s, stem.y - dy * s), s * 0.09, .white) }
            }
        case ..<0.8:
            // A mossy stump.
            context.fill(Path(roundedRect: CGRect(x: foot.x - unit * 0.7, y: foot.y - unit * 0.85, width: unit * 1.4, height: unit), cornerRadius: unit * 0.16), with: .linearGradient(Gradient(colors: [Tone(0x9A5A3C).color, Tone(0x5B2F22).color]), startPoint: p(foot.x - unit * 0.5, 0), endPoint: p(foot.x + unit * 0.7, 0)))
            context.fill(GameArt.ellipse(p(foot.x, foot.y - unit * 0.82), unit * 1.4, unit * 0.42), with: .color(Tone(0xE0B07C).color))
            for ring in [0.7, 0.4] { context.stroke(GameArt.ellipse(p(foot.x, foot.y - unit * 0.82), unit * 1.4 * ring, unit * 0.42 * ring), with: .color(Tone(0x9A6A44).color), lineWidth: unit * 0.04) }
            context.fill(GameArt.ellipse(p(foot.x - unit * 0.5, foot.y - unit * 0.62), unit * 0.6, unit * 0.36), with: .color(Tone(0x7FB04A).color))
        default: break
        }
    }

    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint]) {
        let p = GameArt.point, unit = view.unit
        if view.isRiver {
            // Drifting leaves.
            GameArt.row(view.scroll(1), slot: unit * 1.7, width: view.width) { index, x in
                let spot = p(x + unit * GameArt.noise(index, 751), view.ground + unit * (1.2 + 7 * GameArt.noise(index, 752)))
                var leaf = context
                leaf.translateBy(x: spot.x, y: spot.y)
                leaf.rotate(by: .radians(Double(index) + sin(view.time + Double(index)) * 0.4))
                leaf.fill(GameArt.ellipse(p(0, 0), unit * 0.5, unit * 0.2), with: .color(Tone(index % 2 == 0 ? 0xE0873A : 0xC9B03E).color(0.9)))
            }
            return
        }
        // Roots reaching down from the big trees.
        GameArt.row(view.scroll(1), slot: unit * 3.3, width: view.width) { index, x in
            let n = { GameArt.noise(index, 755 + $0) }, start = x + unit * 2 * n(0), surface = view.screen(view.from + start / unit).y + unit * 0.6
            for branch in 0..<4 {
                let side = (Double(branch) - 1.5) * unit * 0.8, deep = unit * (2 + 2.6 * GameArt.noise(index * 4 + branch, 758))
                context.stroke(Path { path in
                    path.move(to: p(start + side * 0.15, surface))
                    path.addCurve(to: p(start + side * 1.7, surface + deep), control1: p(start + side * 0.2, surface + deep * 0.5), control2: p(start + side * 1.9, surface + deep * 0.4))
                }, with: .color(Tone(0x8A5A3A).color(0.75)), style: StrokeStyle(lineWidth: unit * (0.24 - 0.035 * Double(branch)), lineCap: .round))
            }
        }
    }

    func front(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit
        for index in 0..<14 {
            let x = (GameArt.noise(index, 761) * view.width * 1.2 - view.scroll(0.7)).wrapped(view.width * 1.2) - view.width * 0.1, y = view.ground - unit * (0.5 + 8 * GameArt.noise(index, 762)) + sin(view.time * 0.8 + Double(index)) * unit * 0.4
            GameArt.disc(context, p(x, y), unit * 0.06, Tone(0xFFFBD0).color(0.5 + 0.4 * sin(view.time * 2 + Double(index))))
        }
        // Ferns brushing past at the bottom of the screen.
        var close = Path()
        GameArt.row(view.scroll(1.5), slot: unit * 4.2, width: view.width) { index, x in
            Self.fern(&close, p(x + unit * 2 * GameArt.noise(index, 765), view.height + unit * (view.isShort ? 1.7 : 0.6)), unit * (2.2 + GameArt.noise(index, 766)))
        }
        context.fill(close, with: .color(Tone(0x12261A).color(0.9)))
    }

    /// A felled trunk, rolling end over end behind you.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint) {
        let p = GameArt.point, unit = view.unit, r = unit * 1.75, hop = abs(sin(view.time * 4)) * unit * 0.18
        let center = p(head.x - r, head.y - r - hop), turn = view.time * 5
        for puff in 0..<8 {
            let t = (view.time * 1.8 + Double(puff) / 8).wrapped(1)
            GameArt.disc(context, p(center.x - r * (0.6 + 1.7 * t), head.y - unit * (0.1 + 0.8 * t * GameArt.noise(puff, 771))), unit * (0.25 + 0.5 * t), Tone(0xC9A67C).color(0.6 * (1 - t)))
        }
        // The far end, then the near end with its rings.
        GameArt.line(context, [p(center.x - unit * 1.5, center.y - unit * 0.5), center], Tone(0x6B3826).color, r * 1.96)
        GameArt.line(context, [p(center.x - unit * 1.5, center.y - unit * 1.1), p(center.x, center.y - unit * 0.7)], Tone(0x9A5A3C).color, r * 0.5)
        GameArt.disc(context, center, r, Tone(0x5B2F22).color)
        GameArt.disc(context, center, r * 0.88, Tone(0xE3B17E).color)
        for ring in [0.7, 0.5, 0.3, 0.12] { context.stroke(GameArt.ellipse(center, r * 1.76 * ring, r * 1.76 * ring), with: .color(Tone(0x9A6A44).color), lineWidth: unit * 0.07) }
        for crack in 0..<5 {
            let a = turn + Double(crack) * 1.257
            GameArt.line(context, [p(center.x + cos(a) * r * 0.35, center.y + sin(a) * r * 0.35), p(center.x + cos(a + 0.08) * r * 0.86, center.y + sin(a + 0.08) * r * 0.86)], Tone(0x7A4A30).color, unit * 0.08)
        }
    }
}
