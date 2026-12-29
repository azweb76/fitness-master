import SwiftUI

/// Red rock country in the morning: mesas, saguaros and a road that never stays flat.
struct HillClimbScene {
    let game: HillClimbGame

    /// Drawn steeper than ridden, so a slope reads at a glance.
    private static let steepness = 1.9

    func draw(in context: GraphicsContext, size: CGSize) {
        let p = GameArt.point
        let unit = max(size.width / 13, min(size.height / 9, size.width / 20))
        let riderX = size.width * 0.36
        let ground = size.height * (size.height > size.width ? 0.64 : 0.7)
        let distance = game.distance
        let climbed = game.course.height(at: distance)

        GameArt.fill(context, size, tones: [Tone(0x2F8FCB), Tone(0x6DBBE0), Tone(0xBFE3E6), Tone(0xFFE9C6), Tone(0xFFDDAE)])
        let sun = p(size.width * 0.78, size.height * 0.3)
        GameArt.glow(context, sun, min(size.width, size.height) * 0.42, Tone(0xFFF7D6), 0.85)
        GameArt.disc(context, sun, min(size.width, size.height) * 0.055, Tone(0xFFFDF0).color)
        GameArt.clouds(context, size, from: size.height * 0.2, to: size.height * 0.36, count: 5, width: unit * 4.5, offset: distance * 1.5 + game.elapsed * 4,
                       tone: Tone(0xFFFFFF), opacity: 0.8, salt: 5)
        birds(context, size, unit: unit)

        // The mountain rises behind the rider as the summit gets closer.
        let sink = climbed * 0.5
        buttes(context, size, base: ground + unit * 1.2 + sink * 0.12, unit: unit * 0.8, offset: distance * 1.1, salt: 3, top: Tone(0xD8A29A), foot: Tone(0xF3CDB2))
        buttes(context, size, base: ground + unit * 1.8 + sink * 0.25, unit: unit * 1.05, offset: distance * 2.6, salt: 8, top: Tone(0xC06A4E), foot: Tone(0xE9A77E))
        let hills = GameArt.ridge(size, base: ground + unit * 1.6 + sink * 0.4, height: unit * 2.3, step: unit * 4, offset: distance * 6, salt: 14, sharpness: 0.15)
        GameArt.fillRidge(context, hills, bottom: size.height, top: Tone(0x8A8B4E), foot: Tone(0xC98A56))
        for (index, spot) in hills.enumerated() where index % 5 == 2 {
            let world = Int((distance * 6 + spot.x) / (unit * 4) * 6)
            guard GameArt.noise(world, 33) < 0.6 else { continue }
            saguaro(context, p(spot.x, spot.y + unit * 0.1), unit * (0.5 + 0.3 * GameArt.noise(world, 34)), Tone(0x5E7347), Tone(0x475C3B))
        }

        func screen(_ worldX: Double, lift: Double = 0) -> CGPoint {
            p(riderX + (worldX - distance) * unit, ground - (game.course.height(at: worldX) - climbed) * unit * Self.steepness - lift * unit)
        }
        let from = distance - riderX / unit - 1, to = distance + (size.width - riderX) / unit + 1
        let steps = 90
        let road = (0...steps).map { screen(from + (to - from) * Double($0) / Double(steps)) }

        roadside(context, from: from, to: to, unit: unit, screen: screen)
        rock(context, size, road: road, from: from, unit: unit)
        signs(context, from: from, to: to, unit: unit, screen: screen)

        let slope = { (x: Double) in Angle.radians(-atan(game.course.grade(at: x) * Self.steepness)) }
        if let ghost = game.ghostDistance {
            let place = screen(ghost)
            if place.x > -unit * 2, place.x < size.width + unit * 2 {
                CyclistArt(crank: ghost / 4.6, rolled: ghost, push: 0.35, opacity: 0.42, silhouette: Tone(0xFFFFFF))
                    .draw(context, at: place, scale: unit * 1.25, angle: slope(ghost))
            }
        }
        let effort = ((game.speed - 3) / 7).clamped(to: 0...1)
        let foot = screen(distance)
        context.fill(GameArt.ellipse(p(foot.x, foot.y + unit * 0.06), unit * 2, unit * 0.2), with: .color(Tone(0).color(0.25)))
        CyclistArt(jersey: Tone(0x1E7FE0), jerseyShade: Tone(0x1558A8), frame: Tone(0xF8C537), crank: distance / 4.6, rolled: distance,
                   push: max(effort * 0.5, min(max(game.grade, 0) * 7.5, 1)))
            .draw(context, at: foot, scale: unit * 1.25, angle: slope(distance))
        if game.speed > 7 {
            for index in 0..<6 {
                let t = (game.elapsed * 2.4 + Double(index) / 6).wrapped(1)
                GameArt.disc(context, p(foot.x - unit * (0.7 + 2 * t), foot.y - unit * (0.08 + 0.35 * t * GameArt.noise(index, 71))), unit * (0.05 + 0.16 * t),
                             Tone(0xF3C79A).color(0.55 * (1 - t)))
            }
        }
        GameArt.fill(context, size, top: size.height * 0.84, tonesWithOpacity: [(Tone(0x3A1410), 0), (Tone(0x3A1410), 0.5)])
    }

    private func birds(_ context: GraphicsContext, _ size: CGSize, unit: Double) {
        for index in 0..<4 {
            let x = size.width - (game.elapsed * (9 + 4 * GameArt.noise(index, 81)) + GameArt.noise(index, 82) * 900).wrapped(size.width * 1.6) + size.width * 0.3
            let y = size.height * (0.27 + 0.1 * GameArt.noise(index, 83)), wing = unit * 0.22
            let flap = sin(game.elapsed * 6 + Double(index) * 2) * wing * 0.5
            let shape = Path { path in
                path.move(to: CGPoint(x: x - wing, y: y - flap))
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - wing * 0.5, y: y - wing * 0.5 - flap))
                path.addQuadCurve(to: CGPoint(x: x + wing, y: y - flap), control: CGPoint(x: x + wing * 0.5, y: y - wing * 0.5 - flap))
            }
            context.stroke(shape, with: .color(Tone(0x4A3A44).color(0.75)), style: StrokeStyle(lineWidth: max(unit * 0.05, 1), lineCap: .round))
        }
    }

    /// Flat-topped sandstone with banded cliffs and a skirt of rubble.
    private func buttes(_ context: GraphicsContext, _ size: CGSize, base: Double, unit: Double, offset: Double, salt: Int, top: Tone, foot: Tone) {
        let p = GameArt.point, slot = unit * 7
        let first = Int((offset / slot).rounded(.down)) - 1
        for index in first...(first + Int(size.width / slot) + 3) {
            let n = { GameArt.noise(index, salt + $0) }
            let center = (Double(index) + 0.5 + (n(1) - 0.5) * 0.5) * slot - offset
            let half = unit * (1.2 + 2.2 * n(2)), height = unit * (3 + 3.6 * n(3))
            let cap = base - height, shoulder = base - height * (0.42 + 0.12 * n(4)), notch = half * (0.3 + 0.4 * n(5))
            let outline = [p(center - half * 2.3, base), p(center - half * 1.12, shoulder), p(center - half, cap + height * 0.05), p(center - half * 0.9, cap),
                           p(center - half + notch, cap), p(center - half + notch * 1.12, cap + height * 0.09), p(center + half * 0.88, cap + height * 0.08),
                           p(center + half, cap + height * 0.13), p(center + half * 1.1, shoulder), p(center + half * 2.4, base)]
            let shape = GameArt.polygon(outline)
            context.fill(shape, with: .linearGradient(Gradient(colors: [top.color, foot.color]), startPoint: p(0, cap), endPoint: p(0, base)))
            // Bands of rock and the shaded side.
            for band in 0..<3 {
                let y = cap + (shoulder - cap) * (0.3 + 0.26 * Double(band))
                GameArt.line(context, [p(center - half * 1.02, y), p(center + half * 1.02, y + height * 0.01)], foot.mixed(with: Tone(0xFFFFFF), 0.25).color(0.5), unit * 0.1)
            }
            context.fill(GameArt.polygon([p(center + half * 0.35, cap + height * 0.085), p(center + half * 0.88, cap + height * 0.08), p(center + half, cap + height * 0.13),
                                          p(center + half * 1.1, shoulder), p(center + half * 2.4, base), p(center + half * 0.9, base), p(center + half * 0.5, shoulder)]),
                         with: .color(Tone(0x6B2B35).color(0.22)))
        }
        context.fill(Path(CGRect(x: 0, y: base - 1, width: size.width, height: max(size.height - base, 0) + 1)), with: .color(foot.color))
    }

    private func saguaro(_ context: GraphicsContext, _ foot: CGPoint, _ height: Double, _ light: Tone, _ shade: Tone) {
        let p = GameArt.point, w = height * 0.17
        GameArt.line(context, [foot, p(foot.x, foot.y - height)], shade.color, w)
        for (side, low, high) in [(-1.0, 0.45, 0.82), (1.0, 0.35, 0.68)] {
            let elbow = p(foot.x + side * height * 0.24, foot.y - height * low)
            GameArt.line(context, [p(foot.x, foot.y - height * low), elbow, p(elbow.x, foot.y - height * high)], shade.color, w * 0.72)
            GameArt.line(context, [p(elbow.x - w * 0.12, elbow.y - w * 0.3), p(elbow.x - w * 0.12, foot.y - height * high)], light.color, w * 0.26)
        }
        GameArt.line(context, [p(foot.x - w * 0.18, foot.y - w * 0.4), p(foot.x - w * 0.18, foot.y - height)], light.color, w * 0.34)
    }

    private func roadside(_ context: GraphicsContext, from: Double, to: Double, unit: Double, screen: (Double, Double) -> CGPoint) {
        let p = GameArt.point
        let spacing = 3.4
        for index in Int(from / spacing) - 1...Int(to / spacing) + 1 {
            let place = Double(index) * spacing + GameArt.noise(index, 41) * 2
            guard place > 4 else { continue }
            let foot = screen(place, 0)
            switch GameArt.noise(index, 42) {
            case ..<0.22: saguaro(context, p(foot.x, foot.y + unit * 0.1), unit * (1.7 + 1.5 * GameArt.noise(index, 43)), Tone(0x6FA35A), Tone(0x3E7046))
            case ..<0.5:
                let r = unit * (0.24 + 0.24 * GameArt.noise(index, 44))
                for leaf in 0..<7 {
                    let a = Double.pi * (0.08 + 0.84 * Double(leaf) / 6)
                    GameArt.line(context, [foot, p(foot.x - cos(a) * r * 1.5, foot.y - sin(a) * r * 1.6)], (leaf % 2 == 0 ? Tone(0x7F9B4C) : Tone(0x5F7F42)).color, r * 0.2)
                }
            case ..<0.72:
                let r = unit * (0.22 + 0.34 * GameArt.noise(index, 45))
                context.fill(GameArt.polygon([p(foot.x - r * 1.3, foot.y + r * 0.2), p(foot.x - r * 0.9, foot.y - r * 0.7), p(foot.x - r * 0.1, foot.y - r * 1.05), p(foot.x + r * 0.8, foot.y - r * 0.6), p(foot.x + r * 1.3, foot.y + r * 0.2)]),
                             with: .linearGradient(Gradient(colors: [Tone(0xE08A5E).color, Tone(0x8C4034).color]), startPoint: p(foot.x - r, foot.y - r), endPoint: p(foot.x + r, foot.y)))
            default: break
            }
        }
    }

    /// The road surface and the layered rock it's cut into.
    private func rock(_ context: GraphicsContext, _ size: CGSize, road: [CGPoint], from: Double, unit: Double) {
        let p = GameArt.point
        guard let first = road.first, let last = road.last else { return }
        let top = road.map(\.y).min() ?? 0
        context.fill(GameArt.polygon(road + [p(last.x, size.height), p(first.x, size.height)]),
                     with: .linearGradient(Gradient(colors: [Tone(0xD9703F).color, Tone(0xA9442F).color, Tone(0x6E2A2B).color]), startPoint: p(0, top), endPoint: p(0, max(size.height, top + 1))))
        let bands: [(Double, Double, Tone, Double)] = [(1.1, 0.22, Tone(0xF0A06A), 0.7), (1.75, 0.1, Tone(0x7C2E2B), 0.55), (2.5, 0.42, Tone(0xE58A55), 0.45), (3.6, 0.14, Tone(0x6A2628), 0.6), (4.4, 0.3, Tone(0xD67C50), 0.4), (5.8, 0.2, Tone(0x5B2126), 0.6), (7, 0.36, Tone(0xC2653F), 0.35)]
        for (index, band) in bands.enumerated() {
            let line = road.enumerated().map { step, spot in
                p(spot.x, spot.y + unit * (band.0 + 0.12 * sin((from + Double(step) * 0.17) * 0.9 + Double(index) * 2)))
            }
            GameArt.line(context, line, band.2.color(band.3), unit * band.1)
        }
        // Gravel edge, asphalt, and a painted line that shows how fast you're going.
        func offset(_ dy: Double) -> [CGPoint] { road.map { p($0.x, $0.y + unit * dy) } }
        GameArt.line(context, offset(0.42), Tone(0xF4B98A).color, unit * 0.34)
        GameArt.line(context, offset(0.2), Tone(0x3C3F4C).color, unit * 0.5)
        GameArt.line(context, offset(-0.01), Tone(0x6C7080).color, unit * 0.07)
        context.stroke(Path { $0.addLines(offset(0.22)) }, with: .color(Tone(0xFFE9A8).color(0.9)),
                       style: StrokeStyle(lineWidth: unit * 0.06, dash: [unit * 0.8, unit * 0.8], dashPhase: (from * unit).wrapped(unit * 1.6)))
    }

    private func signs(_ context: GraphicsContext, from: Double, to: Double, unit: Double, screen: (Double, Double) -> CGPoint) {
        let p = GameArt.point, course = game.course
        // A warning at the foot of every kicker.
        var x = max((from / HillCourse.spacing).rounded(.down) * HillCourse.spacing, 0)
        while x < min(to, course.length - 90) {
            if course.grade(at: x) < 0.09, course.grade(at: x + HillCourse.spacing) >= 0.09 {
                let peak = (0..<25).map { course.grade(at: x + Double($0) * 2) }.max() ?? 0
                let foot = screen(x, 0), top = p(foot.x, foot.y - unit * 1.9)
                GameArt.line(context, [foot, top], Tone(0x4B4F5C).color, unit * 0.1)
                let r = unit * 0.72
                context.fill(GameArt.polygon([p(top.x, top.y - r), p(top.x + r, top.y), p(top.x, top.y + r), p(top.x - r, top.y)]), with: .color(Tone(0xFFC83D).color))
                context.stroke(GameArt.polygon([p(top.x, top.y - r * 0.86), p(top.x + r * 0.86, top.y), p(top.x, top.y + r * 0.86), p(top.x - r * 0.86, top.y)]), with: .color(Tone(0x2A2A2E).color), lineWidth: unit * 0.05)
                GameArt.label(context, "\(Int((peak * 100).rounded()))%", at: top, size: unit * 0.46, color: Tone(0x2A2A2E).color)
            }
            x += HillCourse.spacing
        }
        // The summit.
        if to > course.length - 5, from < course.length + 5 {
            let foot = screen(course.length, 0), h = unit * 3.6
            for side in [-1.3, 1.3] { GameArt.line(context, [p(foot.x + side * unit, foot.y + unit * 0.2), p(foot.x + side * unit, foot.y - h)], Tone(0x7A3B2A).color, unit * 0.2) }
            let banner = CGRect(x: foot.x - unit * 1.7, y: foot.y - h - unit * 0.2, width: unit * 3.4, height: unit * 0.95)
            context.fill(Path(roundedRect: banner, cornerRadius: unit * 0.12), with: .color(Tone(0xD8352A).color))
            for square in 0..<16 where square % 2 == 0 {
                context.fill(Path(CGRect(x: banner.minX + banner.width * Double(square) / 16, y: banner.maxY - unit * 0.22, width: banner.width / 16, height: unit * 0.22)), with: .color(.white))
            }
            for flag in 0..<2 {
                let pole = p(foot.x + (flag == 0 ? -1.3 : 1.3) * unit, foot.y - h - unit * 0.2)
                GameArt.line(context, [pole, p(pole.x, pole.y - unit * 1.2)], Tone(0xEEEEEE).color, unit * 0.06)
                let wave = sin(game.elapsed * 5 + Double(flag)) * unit * 0.12
                let cloth = Path { path in
                    path.move(to: p(pole.x, pole.y - unit * 1.2))
                    path.addQuadCurve(to: p(pole.x + unit * 1.1, pole.y - unit * 0.95 + wave), control: p(pole.x + unit * 0.5, pole.y - unit * 1.35 - wave))
                    path.addQuadCurve(to: p(pole.x, pole.y - unit * 0.55), control: p(pole.x + unit * 0.5, pole.y - unit * 0.6 + wave))
                    path.closeSubpath()
                }
                context.fill(cloth, with: .color(Tone(0xFFC83D).color))
            }
        }
    }
}
