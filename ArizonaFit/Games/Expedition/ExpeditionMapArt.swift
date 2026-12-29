import SwiftUI

/// The whole expedition on one tall map: the beach at the bottom, the moon at the top, and a trail
/// through every land between them. It's drawn one land at a time, because it's far taller than a screen.
struct ExpeditionMapArt {
    static let rowHeight = 176.0
    static let margin = 96.0
    static var height: Double { rowHeight * Double(ExpeditionLevel.all.count) + margin * 2 }

    /// The furthest level that can be started. Mist covers what lies beyond it.
    let openLevel: Int
    /// Stars by level. A level that isn't here hasn't been finished.
    let stars: [Int: Set<ExpeditionGame.Star>]

    /// Where a level stands, as a share of the map's width.
    static func across(_ level: Int) -> Double { [0.3, 0.68, 0.34, 0.7, 0.3, 0.66, 0.32, 0.69, 0.33, 0.6][(level - 1) % 10] }

    static func center(_ level: Int, width: Double) -> CGPoint {
        CGPoint(x: width * across(level), y: height - margin - rowHeight * (Double(level) - 0.5))
    }

    // MARK: Sections

    /// Levels in each land.
    static let stages = 3
    static var landCount: Int { ExpeditionLevel.all.count / stages }

    /// The levels in a land, counting lands from 0 at the beach.
    static func levels(in land: Int) -> ClosedRange<Int> { (land * stages + 1)...(land * stages + stages) }
    static func land(of level: Int) -> Int { (level - 1) / stages }

    /// The strip of the map that holds a land. They're all the same height, with a margin above and below them.
    static func strip(of land: Int) -> ClosedRange<Double> {
        let foot = height - margin - rowHeight * Double(land * stages)
        return (foot - rowHeight * Double(stages))...foot
    }
    static var topMargin: ClosedRange<Double> { 0...margin }
    static var bottomMargin: ClosedRange<Double> { (height - margin)...height }

    /// Draws one strip of the map. Its neighbours reach into it, so strips meet without a seam.
    func draw(in base: GraphicsContext, width: Double, strip: ClosedRange<Double>) {
        guard width > 0 else { return }
        let count = ExpeditionLevel.all.count, size = CGSize(width: width, height: Self.height), foot = Self.height - Self.margin
        let first = Int((foot - strip.upperBound) / Self.rowHeight) - 1, last = Int((foot - strip.lowerBound) / Self.rowHeight) + 2
        let near = first.clamped(to: 1...count)...last.clamped(to: 1...count)
        var context = base
        context.translateBy(x: 0, y: -strip.lowerBound)
        if near.upperBound == count {
            GameArt.fill(context, size, bottom: Self.margin + Self.rowHeight, tones: [Tone(0x05061A), Tone(0x1A1548), Tone(0x4A3482)])
            GameArt.stars(context, size, bottom: Self.margin + 60, time: 0, opacity: 1)
        }
        // From the top down, so each nearer level overlaps the one behind it.
        for level in near.reversed() { land(context, size, level: level) }
        if near.lowerBound == 1 { sea(context, size) }
        trail(context, size, near)
        if openLevel < count { mist(context, size, near) }
        for level in near { stop(context, size, level: level) }
        if near.contains(openLevel) { you(context, size) }
    }

    // MARK: Lands

    private struct Ground {
        let top: Tone, foot: Tone, rim: Tone
        /// 0 is rolling, 1 is jagged.
        let sharpness: Double
    }

    private func ground(_ landscape: Landscape) -> Ground {
        switch landscape {
        case .cove: Ground(top: Tone(0xFBE7B2), foot: Tone(0xF0CB88), rim: Tone(0xFFF6D8), sharpness: 0)
        case .farmland: Ground(top: Tone(0x9CCB4E), foot: Tone(0x6FA83E), rim: Tone(0xD9EC8A), sharpness: 0)
        case .redwoods: Ground(top: Tone(0x3F8A4A), foot: Tone(0x276338), rim: Tone(0x7CC06A), sharpness: 0.1)
        case .canyon: Ground(top: Tone(0xE8835E), foot: Tone(0xB04E50), rim: Tone(0xFFC49A), sharpness: 0.7)
        case .lanternCity: Ground(top: Tone(0x2F4A82), foot: Tone(0x1C2C5A), rim: Tone(0xFFB45A), sharpness: 0)
        case .cavern: Ground(top: Tone(0x5C3A92), foot: Tone(0x2A1850), rim: Tone(0xB49AF5), sharpness: 0.8)
        case .icePass: Ground(top: Tone(0xE4F3FD), foot: Tone(0x9CCBEC), rim: Tone(0xFFFFFF), sharpness: 0.9)
        case .dunes: Ground(top: Tone(0xFBC868), foot: Tone(0xD98F45), rim: Tone(0xFFEBB0), sharpness: 0)
        case .moon: Ground(top: Tone(0xAEB4D8), foot: Tone(0x5C6294), rim: Tone(0xE4E8FF), sharpness: 0.3)
        case .jungle: Ground(top: Tone(0x2F9A5C), foot: Tone(0x17603F), rim: Tone(0x86DC7A), sharpness: 0.1)
        case .volcano: Ground(top: Tone(0x5A2C30), foot: Tone(0x2C161C), rim: Tone(0xFF8A3A), sharpness: 0.8)
        case .skyIslands: Ground(top: Tone(0xFFF4F6), foot: Tone(0xF0C4E0), rim: Tone(0xFFFFFF), sharpness: 0)
        }
    }

    private func top(_ level: Int) -> Double { Self.height - Self.margin - Self.rowHeight * Double(level) }

    private func land(_ context: GraphicsContext, _ size: CGSize, level: Int) {
        let p = GameArt.point, landscape = ExpeditionLevel.all[level - 1].landscape, ground = ground(landscape), top = top(level)
        let bottom = level == 1 ? size.height : top + Self.rowHeight + 70
        guard landscape != .skyIslands else { return sky(context, size, top: top, level: level) }
        let steps = 48
        let edge = (0...steps).map { step -> CGPoint in
            let x = size.width * Double(step) / Double(steps), turn = Double(step) * 0.26 + Double(level) * 1.9
            let smooth = sin(turn) * 13 + sin(turn * 2.1 + 1) * 6, rough = (GameArt.noise(step, 1700 + level) - 0.5) * 34
            return p(x, top + 10 + smooth + rough * ground.sharpness)
        }
        context.fill(GameArt.polygon(edge + [p(size.width, bottom), p(0, bottom)]), with: .linearGradient(Gradient(colors: [ground.top.color, ground.foot.color]), startPoint: p(0, top), endPoint: p(0, bottom)))
        GameArt.line(context, edge, ground.rim.color(0.85), landscape == .lanternCity ? 2.5 : 5)
        texture(context, size, landscape, top: top, level: level)
        // The middle level of a land is open country.
        guard level % Self.stages != 2 else { return }
        let isLeft = Self.across(level) < 0.5
        landmark(context, landscape, foot: p(size.width * (isLeft ? 0.79 : 0.2), top + Self.rowHeight * 0.76), side: isLeft ? 1 : -1)
    }

    /// Small things scattered over a land, kept off the trail's stop and its landmark.
    private func texture(_ context: GraphicsContext, _ size: CGSize, _ landscape: Landscape, top: Double, level: Int) {
        let p = GameArt.point, stop = Self.center(level, width: size.width)
        var spots: [(at: CGPoint, id: Int)] = []
        for index in 0..<22 {
            let id = level * 100 + index
            let at = p(size.width * (0.02 + 0.96 * GameArt.noise(id, 1711)), top + 34 + (Self.rowHeight - 20) * (Double(index) / 22))
            if abs(at.x - stop.x) > 74 || abs(at.y - stop.y - 14) > 62 { spots.append((at, id)) }
        }
        for (at, id) in spots {
            let n = GameArt.noise(id, 1712)
            switch landscape {
            case .cove:
                if n < 0.25 { GameArt.star(context, at, 5, Tone(0xF08A5A).color) }
                else { context.fill(GameArt.ellipse(at, 16 + 14 * n, 5), with: .color(Tone(0xE4B86E).color(0.6))) }
            case .farmland:
                let tone = [Tone(0xF0C23A), Tone(0x5C9A38), Tone(0xE8D86A)][id % 3]
                for row in 0..<4 { GameArt.line(context, [p(at.x - 17, at.y + Double(row) * 6), p(at.x + 17, at.y - 5 + Double(row) * 6)], tone.color(0.75), 3) }
            case .redwoods:
                let tall = 40 + 26 * n
                GameArt.line(context, [at, p(at.x, at.y - tall * 0.4)], Tone(0x7A4630).color, 5)
                for tier in 0..<3 {
                    let y = at.y - tall * (0.2 + 0.24 * Double(tier)), half = 14.0 - 3 * Double(tier)
                    context.fill(GameArt.polygon([p(at.x - half, y), p(at.x, y - tall * 0.42), p(at.x + half, y)]), with: .color(Tone(tier % 2 == 0 ? 0x1E5432 : 0x2F7040).color))
                }
            case .canyon:
                GameArt.line(context, [p(at.x - 26, at.y), p(at.x - 8, at.y - 4), p(at.x + 10, at.y - 1), p(at.x + 28, at.y - 5)], (n < 0.5 ? Tone(0xFFC49A) : Tone(0x7A2F4A)).color(0.5), 4)
            case .lanternCity:
                let tone = [Tone(0x5A3A78), Tone(0x3A4A86), Tone(0x7A3A5C)][id % 3], tall = 18 + 14 * n
                context.fill(Path(CGRect(x: at.x - 13, y: at.y - tall, width: 26, height: tall)), with: .color(tone.color))
                for window in [-6.0, 4.0] { context.fill(Path(CGRect(x: at.x + window - 2, y: at.y - tall + 8, width: 5, height: 7)), with: .color(Tone(0xFFCF7A).color)) }
                LanternCityArt().roof(context, center: at.x, y: at.y - tall + 2, half: 17, tall: 9, tone: Tone(0x1C1638))
            case .cavern:
                if n < 0.4 { CavernArt.cluster(context, at, 13 + 10 * n, id % 2 == 0 ? Tone(0x4AE0F5) : Tone(0xC46BFF), salt: id, pulse: 0.5) }
                else { context.fill(GameArt.polygon([p(at.x - 14, at.y), p(at.x - 3, at.y - 12), p(at.x + 15, at.y - 2), p(at.x + 5, at.y + 6)]), with: .color(Tone(0x7A56B4).color(0.6))) }
            case .icePass:
                if n < 0.6 { IcePassArt().pine(context, at, 30 + 22 * n, tone: Tone(0x2A6A80)) }
                else { context.fill(GameArt.ellipse(at, 34, 7), with: .color(Tone(0x86BCE4).color(0.5))) }
            case .jungle:
                GameArt.disc(context, at, 13 + 8 * n, Tone(id % 2 == 0 ? 0x1E7A4A : 0x3FAE5C).color)
                GameArt.disc(context, p(at.x - 4, at.y - 6), 7 + 4 * n, Tone(0x6FCC6A).color(0.85))
            case .volcano:
                if n < 0.45 { GameArt.line(context, [p(at.x - 20, at.y + 4), p(at.x - 6, at.y - 3), p(at.x + 6, at.y + 3), p(at.x + 22, at.y - 4)], Tone(0xFF7A2A).color(0.9), 3) }
                else { context.fill(GameArt.polygon([p(at.x - 11, at.y + 4), p(at.x - 3, at.y - 17), p(at.x + 10, at.y + 4)]), with: .color(Tone(0x1C1014).color(0.75))) }
            case .dunes:
                let long = 24 + 20 * n
                context.stroke(Path { path in
                    path.move(to: p(at.x - long, at.y + 6))
                    path.addQuadCurve(to: p(at.x + long, at.y + 4), control: p(at.x - long * 0.1, at.y - 12))
                }, with: .color((id % 2 == 0 ? Tone(0xB96C32) : Tone(0xFFE9A8)).color(0.6)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            case .moon:
                let wide = 18 + 26 * n
                context.fill(GameArt.ellipse(at, wide, wide * 0.42), with: .color(Tone(0xDDE1FA).color(0.8)))
                context.fill(GameArt.ellipse(p(at.x + 1.5, at.y + 1), wide * 0.76, wide * 0.28), with: .color(Tone(0x50568A).color(0.9)))
            case .skyIslands: break
            }
        }
    }

    private func landmark(_ context: GraphicsContext, _ landscape: Landscape, foot: CGPoint, side: Double) {
        let p = GameArt.point
        switch landscape {
        case .cove:
            CoveArt().palm(context, p(foot.x - 14, foot.y), 88, lean: -0.25, time: 0)
            CoveArt().palm(context, p(foot.x + 16, foot.y + 8), 70, lean: 0.35, time: 2)
        case .farmland:
            FarmlandArt().barn(context, p(foot.x + 26 * side, foot.y), 22)
            FarmlandArt().windmill(context, p(foot.x - 26 * side, foot.y + 6), 27, turn: 0.5)
        case .redwoods:
            for (dx, tall, wide) in [(-26.0, 118.0, 19.0), (28.0, 104.0, 17.0), (2.0, 138.0, 24.0)] {
                let base = p(foot.x + dx, foot.y + 10)
                context.fill(GameArt.polygon([p(base.x - wide * 0.75, base.y), p(base.x - wide * 0.42, base.y - 20), p(base.x - wide * 0.3, base.y - tall * 0.7), p(base.x + wide * 0.3, base.y - tall * 0.7), p(base.x + wide * 0.42, base.y - 20), p(base.x + wide * 0.75, base.y)]),
                             with: .linearGradient(Gradient(colors: [Tone(0xB56A48).color, Tone(0x6B3626).color]), startPoint: p(base.x - wide * 0.5, 0), endPoint: p(base.x + wide * 0.5, 0)))
                for (ox, oy, r) in [(-0.7, 0.62, 0.85), (0.75, 0.66, 0.8), (0.0, 0.82, 1.05)] { GameArt.disc(context, p(base.x + ox * wide, base.y - tall * oy), wide * r, Tone(0x2F7A42).color) }
                GameArt.disc(context, p(base.x - wide * 0.25, base.y - tall * 0.88), wide * 0.6, Tone(0x62B45A).color)
            }
        case .canyon: CanyonArt().arch(context, foot: p(foot.x, foot.y + 14), s: 17)
        case .lanternCity:
            for tier in 0..<4 {
                let y = foot.y + 12 - 25 * Double(tier), half = 32 - 5 * Double(tier)
                context.fill(Path(CGRect(x: foot.x - half * 0.7, y: y - 24, width: half * 1.4, height: 25)), with: .color(Tone(0xA8364A).color))
                for window in [-0.4, 0.0, 0.4] { context.fill(Path(roundedRect: CGRect(x: foot.x + window * half - 3.5, y: y - 16, width: 7, height: 12), cornerRadius: 2), with: .color(Tone(0xFFD98A).color)) }
                LanternCityArt().roof(context, center: foot.x, y: y - 22, half: half * 1.08, tall: 11, tone: Tone(0x241A48))
            }
            for lamp in [-44.0, 44.0] {
                GameArt.glow(context, p(foot.x + lamp, foot.y - 18), 24, Tone(0xFF9A4A), 0.8)
                context.fill(GameArt.ellipse(p(foot.x + lamp, foot.y - 18), 13, 16), with: .color(Tone(0xFF6B3A).color))
            }
        case .cavern:
            // The way in, with light spilling out.
            let mouth = Path { path in
                path.move(to: p(foot.x - 46, foot.y + 16))
                path.addCurve(to: p(foot.x + 46, foot.y + 16), control1: p(foot.x - 50, foot.y - 92), control2: p(foot.x + 50, foot.y - 92))
                path.closeSubpath()
            }
            context.stroke(mouth, with: .color(Tone(0x57509A).color), style: StrokeStyle(lineWidth: 16, lineJoin: .round))
            context.fill(mouth, with: .linearGradient(Gradient(colors: [Tone(0x0E0B22).color, Tone(0x1C5A7E).color, Tone(0x4AE0E8).color]), startPoint: p(0, foot.y - 66), endPoint: p(0, foot.y + 18)))
            CavernArt.cluster(context, p(foot.x - 16, foot.y + 16), 27, Tone(0xC46BFF), salt: 3, pulse: 0.9)
            CavernArt.cluster(context, p(foot.x + 18, foot.y + 17), 21, Tone(0x4AE0F5), salt: 8, pulse: 0.9)
        case .icePass:
            for (dx, half, tall) in [(-34.0, 36.0, 84.0), (36.0, 34.0, 74.0), (0.0, 48.0, 118.0)] {
                let peak = p(foot.x + dx, foot.y + 12 - tall), base = foot.y + 14
                context.fill(GameArt.polygon([peak, p(peak.x + half, base), p(peak.x - half, base)]), with: .linearGradient(Gradient(colors: [Tone(0x4A84BC).color, Tone(0x9CC8E8).color]), startPoint: peak, endPoint: p(peak.x, base)))
                context.fill(GameArt.polygon([peak, p(peak.x + half, base), p(peak.x + half * 0.42, base), p(peak.x + half * 0.2, peak.y + tall * 0.56), p(peak.x + half * 0.24, peak.y + tall * 0.36), p(peak.x - half * 0.06, peak.y + tall * 0.3), p(peak.x - half * 0.3, peak.y + tall * 0.36)]), with: .color(.white))
            }
        case .jungle: JungleArt().temple(context, p(foot.x, foot.y + 16), 13, time: 0)
        case .volcano:
            let mouth = p(foot.x, foot.y - 84), base = foot.y + 20
            GameArt.glow(context, mouth, 80, Tone(0xFF7A2A), 0.9)
            for puff in 0..<5 { GameArt.disc(context, p(mouth.x + 7 * Double(puff), mouth.y - 10 - 6 * Double(puff)), 9 + 2.5 * Double(puff), Tone(0x8E4A40).mixed(with: Tone(0x4A3A42), Double(puff) / 4).color(0.92)) }
            let cone = Path { path in
                path.move(to: p(foot.x - 78, base))
                path.addQuadCurve(to: p(mouth.x - 14, mouth.y), control: p(foot.x - 28, foot.y - 26))
                path.addLine(to: p(mouth.x + 14, mouth.y))
                path.addQuadCurve(to: p(foot.x + 78, base), control: p(foot.x + 28, foot.y - 26))
                path.closeSubpath()
            }
            context.fill(cone, with: .linearGradient(Gradient(colors: [Tone(0xB8523A).color, Tone(0x8A3C34).color, Tone(0x4A2228).color]), startPoint: mouth, endPoint: p(mouth.x, base)))
            var inside = context
            inside.clip(to: cone)
            for stream in [-0.8, 0.0, 0.8] {
                for (width, tone) in [(9.0, Tone(0xE8401A)), (4.0, Tone(0xFFD45A))] {
                    inside.stroke(Path { path in
                        let near: Double = stream * 12 + 7, far: Double = stream * 30 - 8
                        path.move(to: p(mouth.x + stream * 8, mouth.y))
                        path.addCurve(to: p(mouth.x + stream * 46, base), control1: p(mouth.x + near, mouth.y + 34), control2: p(mouth.x + far, mouth.y + 66))
                    }, with: .color(tone.color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
            }
            context.fill(GameArt.ellipse(mouth, 29, 9), with: .color(Tone(0xFFE27A).color))
        case .dunes:
            DuneArt().pyramid(context, p(foot.x + 26 * side, foot.y + 4), 34)
            DuneArt().pyramid(context, p(foot.x - 12 * side, foot.y + 14), 58)
        case .moon: MoonArt().station(context, p(foot.x, foot.y + 12), 21, isLit: true)
        case .skyIslands: break
        }
    }

    /// The islands float, so there's sky between them and everything below. It darkens on the way up to the moon.
    private func sky(_ context: GraphicsContext, _ size: CGSize, top: Double, level: Int) {
        let p = GameArt.point, tones = [Tone(0x2A2670), Tone(0x4F5CC4), Tone(0x9A84DC), Tone(0xF0A8D4), Tone(0xFFD9C4), Tone(0xFFE9D8)], step = Double(2 - (level - 1) % Self.stages)
        GameArt.fill(context, size, top: top, bottom: top + Self.rowHeight + 40, tones: [0, 0.5, 1].map { Tone.along(tones, (step + $0 * 1.22) / 3.2) })
        if step == 0 { for index in 0..<7 { GameArt.cloud(context, p(size.width * (Double(index) + 0.4) / 6.6, top + 14 + 14 * GameArt.noise(index, 1735)), 130 + 50 * GameArt.noise(index, 1736), Tone(0xF4E4FF), 1, salt: index) } }
        if step == 1 { for (band, tone) in [Tone(0xFF7A8E), Tone(0xFFB45A), Tone(0xFFE97A), Tone(0x8CE89A), Tone(0x7CC4FF), Tone(0xB49AF5)].enumerated() {
            context.stroke(Path { $0.addArc(center: p(size.width * 0.52, top + 196), radius: size.width * 0.46 - 8 * Double(band), startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) }, with: .color(tone.color(0.6)), lineWidth: 8.5)
        } }
        for (x, y, half) in [(0.18, 0.18, 44.0), (0.88, 0.1, 34.0), (0.6, 0.74, 92.0)] {
            let center = p(size.width * x, top + Self.rowHeight * y)
            context.fill(GameArt.polygon([p(center.x - half, center.y), p(center.x - half * 0.6, center.y + half * 0.36), p(center.x - half * 0.2, center.y + half * 0.75), p(center.x + half * 0.05, center.y + half * 0.95), p(center.x + half * 0.35, center.y + half * 0.5), p(center.x + half * 0.7, center.y + half * 0.28), p(center.x + half, center.y)]),
                         with: .linearGradient(Gradient(colors: [Tone(0xC49AB8).color, Tone(0x6E5A9C).color]), startPoint: center, endPoint: p(center.x, center.y + half)))
            context.fill(GameArt.ellipse(center, half * 2.06, half * 0.4), with: .linearGradient(Gradient(colors: [Tone(0xB4EC9A).color, Tone(0x5CB89A).color]), startPoint: p(0, center.y - half * 0.2), endPoint: p(0, center.y + half * 0.2)))
            for tree in [-0.72, 0.7] {
                let foot = p(center.x + tree * half, center.y - 1), tall: Double = 15 + half * 0.16
                GameArt.line(context, [foot, p(foot.x, foot.y - tall * 0.7)], Tone(0x8A5A7A).color, 3)
                GameArt.disc(context, p(foot.x, foot.y - tall), tall * 0.46, (tree < 0 ? Tone(0xFF9AC0) : Tone(0x7CD8B0)).color)
            }
        }
        for index in 0..<(step == 2 ? 9 : 3) {
            GameArt.cloud(context, p(size.width * GameArt.noise(index + level, 1731), top + Self.rowHeight + 4 + 26 * GameArt.noise(index, 1732)), 110 + 60 * GameArt.noise(index, 1733), Tone(0xFFFFFF), 0.95, salt: index)
        }
    }

    private func sea(_ context: GraphicsContext, _ size: CGSize) {
        let p = GameArt.point, shore: Double = size.height - 62
        func edge(_ lift: Double) -> [CGPoint] {
            (0...40).map { step -> CGPoint in
                let t = Double(step), swell = sin(t * 0.42) * 9 + sin(t * 0.9) * 4
                return p(size.width * t / 40, shore - lift + swell)
            }
        }
        context.fill(GameArt.polygon(edge(12) + [p(size.width, size.height), p(0, size.height)]), with: .color(.white.opacity(0.85)))
        context.fill(GameArt.polygon(edge(4) + [p(size.width, size.height), p(0, size.height)]), with: .linearGradient(Gradient(colors: [Tone(0x6FE0D8).color, Tone(0x1FA6C4).color]), startPoint: p(0, shore), endPoint: p(0, size.height)))
        for index in 0..<10 {
            let at = p(size.width * GameArt.noise(index, 1741), shore + 16 + 40 * GameArt.noise(index, 1742))
            GameArt.line(context, [p(at.x - 10, at.y), p(at.x - 3, at.y - 3), p(at.x + 4, at.y), p(at.x + 11, at.y - 3)], .white.opacity(0.7), 2)
        }
    }

    // MARK: Trail

    private func path(from first: Int, to last: Int, width: Double) -> Path {
        Path { path in
            path.move(to: Self.center(first, width: width))
            guard first < last else { return }
            for level in (first + 1)...last {
                let from = Self.center(level - 1, width: width), to = Self.center(level, width: width)
                path.addCurve(to: to, control1: CGPoint(x: from.x, y: from.y - Self.rowHeight * 0.62), control2: CGPoint(x: to.x, y: to.y + Self.rowHeight * 0.62))
            }
        }
    }

    private func trail(_ context: GraphicsContext, _ size: CGSize, _ levels: ClosedRange<Int>) {
        let whole = path(from: levels.lowerBound, to: levels.upperBound, width: size.width)
        context.stroke(whole, with: .color(Tone(0x2A1C1C).color(0.35)), style: StrokeStyle(lineWidth: 17, lineCap: .round))
        context.stroke(whole, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [0.5, 14]))
        guard openLevel > levels.lowerBound else { return }
        let done = path(from: levels.lowerBound, to: min(openLevel, levels.upperBound), width: size.width)
        context.stroke(done, with: .color(Tone(0xFFF3D0).color), style: StrokeStyle(lineWidth: 13, lineCap: .round))
        context.stroke(done, with: .color(Tone(0xF59A1B).color), style: StrokeStyle(lineWidth: 7, lineCap: .round))
    }

    /// Everything past the next level is still in cloud.
    private func mist(_ context: GraphicsContext, _ size: CGSize, _ levels: ClosedRange<Int>) {
        let p = GameArt.point, edge = top(openLevel) - 26
        guard levels.upperBound > openLevel else { return }
        GameArt.fill(context, size, top: 0, bottom: edge, tonesWithOpacity: [(Tone(0xE8EEF8), 0.62), (Tone(0xE8EEF8), 0.62), (Tone(0xF4F7FC), 0.72)])
        for index in 0..<14 {
            let x = size.width * (Double(index % 7) + 0.6 * GameArt.noise(index, 1751)) / 6.4
            GameArt.cloud(context, p(x, edge + 16 - (index < 7 ? 0 : 18)), 118 + 54 * GameArt.noise(index, 1752), Tone(0xFFFFFF), 0.97, salt: index)
        }
    }

    // MARK: Stops

    private func stop(_ context: GraphicsContext, _ size: CGSize, level number: Int) {
        let p = GameArt.point, level = ExpeditionLevel.all[number - 1], center = Self.center(number, width: size.width), tone = level.landscape.relic
        let isOpen = number <= openLevel, isNext = number == openLevel && stars[number] == nil, r = isNext ? 35.0 : 30.0
        context.fill(GameArt.ellipse(p(center.x, center.y + r * 0.96), r * 1.9, r * 0.5), with: .color(.black.opacity(0.28)))
        if isNext { GameArt.glow(context, center, r * 2.5, Tone(0xFFF1A8), 0.95) }
        // A thick coin: its edge, its rim, and a face in the land's color.
        GameArt.disc(context, p(center.x, center.y + 5), r, (isOpen ? Tone(0xB4651A) : Tone(0x7C8698)).color)
        GameArt.disc(context, center, r, (isOpen ? Tone(0xFFD45A) : Tone(0xC4CCDA)).color)
        let face = isOpen ? [tone.mixed(with: Tone(0xFFFFFF), 0.25), tone.mixed(with: Tone(0x10142A), 0.28)] : [Tone(0xA8B2C4), Tone(0x8A94A8)]
        context.fill(GameArt.ellipse(center, r * 1.64, r * 1.64), with: .linearGradient(Gradient(colors: face.map(\.color)), startPoint: p(0, center.y - r * 0.8), endPoint: p(0, center.y + r * 0.8)))
        if isOpen { GameArt.label(context, "\(number)", at: center, size: r * 0.98, color: .white) } else { lock(context, center, r * 0.42) }

        // Its name once it's open, and always what it takes to get there.
        let middle = min(max(center.x, 92), size.width - 92), y = center.y + r + 23
        if isOpen { GameArt.sign(context, level.title, at: p(middle, y), size: 13, fill: Tone(0x1C2030).color(0.88), text: .white, border: .white.opacity(0.25)) }
        GameArt.sign(context, "\(level.machine.shortName) · \(level.distance)", at: p(middle, isOpen ? y + 23 : y), size: 12,
                     fill: isOpen ? level.machine.tone.color : level.machine.tone.mixed(with: Tone(0x5A6478), 0.45).color(0.92), text: .white, border: .white.opacity(0.4))
        guard let earned = stars[number] else { return }
        for (index, star) in ExpeditionGame.Star.allCases.enumerated() {
            let spot = p(center.x + Double(index - 1) * 21, center.y - r - (index == 1 ? 14 : 8))
            GameArt.star(context, p(spot.x, spot.y + 1.5), 9.5, Tone(0x5A3A12).color(0.85))
            GameArt.star(context, spot, 7.6, (earned.contains(star) ? Tone(0xFFD028) : Tone(0xD4D8E2)).color)
        }
    }

    private func lock(_ context: GraphicsContext, _ center: CGPoint, _ s: Double) {
        let p = GameArt.point
        context.stroke(Path { path in
            path.move(to: p(center.x - s * 0.52, center.y))
            path.addLine(to: p(center.x - s * 0.52, center.y - s * 0.5))
            path.addArc(center: p(center.x, center.y - s * 0.5), radius: s * 0.52, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            path.addLine(to: p(center.x + s * 0.52, center.y))
        }, with: .color(.white), lineWidth: s * 0.28)
        context.fill(Path(roundedRect: CGRect(x: center.x - s * 0.85, y: center.y - s * 0.12, width: s * 1.7, height: s * 1.2), cornerRadius: s * 0.22), with: .color(.white))
    }

    /// You, waiting at the furthest level that's open.
    private func you(_ context: GraphicsContext, _ size: CGSize) {
        let level = ExpeditionLevel.level(openLevel), machine = level.machine, center = Self.center(openLevel, width: size.width), side = Self.across(openLevel) < 0.5 ? 1.0 : -1.0
        let foot = CGPoint(x: center.x + side * (machine == .rower ? 84 : 66), y: center.y + 14)
        context.fill(GameArt.ellipse(CGPoint(x: foot.x, y: foot.y + 2), 58, 9), with: .color(.black.opacity(0.25)))
        TravellerArt(machine: machine, distance: 0.6, strokes: machine == .bike ? 0 : 0.2, push: 0.3, speed: 0, time: 0,
                     isSnow: level.landscape == .icePass)
            .draw(context, at: foot, unit: machine == .rower ? 17 : 34)
    }
}

extension RogueEchoMachine {
    /// Its color on the map.
    var tone: Tone {
        switch self {
        case .bike: Tone(0xE05A1E)
        case .rower: Tone(0x1F6FD0)
        case .ski: Tone(0x7A3FC0)
        }
    }
}

/// A level's course from the side: hills for the bike and skis, and the strength of the current for the rower.
struct CourseMapArt {
    let level: ExpeditionLevel
    let course: HillCourse
    let isRiver: Bool

    func draw(in context: GraphicsContext, size: CGSize) {
        let p = GameArt.point, steps = 100, top = 22.0, tall: Double = size.height - top - 4
        let values = (0...steps).map { step -> Double in
            let x = course.length * Double(step) / Double(steps)
            return isRiver ? course.grade(at: x) : course.height(at: x)
        }
        let low = values.min() ?? 0, span = max((values.max() ?? 1) - low, isRiver ? 0.1 : 8)
        let line = values.enumerated().map { step, value in p(size.width * Double(step) / Double(steps), top + tall * (0.86 - 0.8 * (value - low) / span)) }
        let tone = level.landscape.relic, dark = tone.mixed(with: Tone(0x10142A), 0.35)
        context.fill(GameArt.polygon(line + [p(size.width, size.height), p(0, size.height)]), with: .linearGradient(Gradient(colors: [tone.color, dark.color]), startPoint: p(0, top), endPoint: p(0, size.height)))
        for stop in level.stops {
            let spot = line[min(Int(stop.position * Double(steps)), steps)], center = p(min(max(spot.x, 9), size.width - 9), spot.y - 11)
            let mark = switch stop.kind {
            case .sprint: Tone(0xF59A1B)
            case .lanterns: Tone(0x2D7BD8)
            case .chase: Tone(0xE23B32)
            }
            GameArt.line(context, [spot, center], mark.color, 2)
            GameArt.disc(context, center, 6.5, .white)
            GameArt.disc(context, center, 5, mark.color)
        }
    }
}
