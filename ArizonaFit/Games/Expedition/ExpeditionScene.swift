import SwiftUI

/// Where everything beside a trail stands on screen. The traveller stays put and the world moves.
/// An expedition level and a bike ride both fill it in, so they share every landscape.
struct TrailView {
    let size: CGSize
    /// Points in a metre.
    let unit: Double
    let riderX: Double
    /// Height of the trail at the traveller.
    let ground: Double
    let distance: Double
    let time: Double
    /// How far along the trip is, from 0 to 1.
    let progress: Double
    let isRiver: Bool
    /// The sun is down, so a land that has one leaves it out.
    let isNight: Bool
    /// Every trip starts somewhere else in its land, so the same land never repeats itself.
    private let start: Double
    /// The trail's height and slope, in metres, at a place along it.
    private let heightAt: (Double) -> Double
    private let gradeAt: (Double) -> Double
    private let climbed: Double

    /// Drawn steeper than ridden, so a slope reads at a glance.
    private static let steepness = 1.7

    /// - Parameter metres: How much trail fits across an upright screen.
    init(size: CGSize, across metres: Double = 13, distance: Double, time: Double, progress: Double, isRiver: Bool = false, isNight: Bool,
         start: Double, ground: Double? = nil, heightAt: @escaping (Double) -> Double, gradeAt: @escaping (Double) -> Double) {
        self.size = size
        let isUpright = size.height > size.width, zoom = metres / 13
        unit = isUpright ? size.width / metres : min(size.height / (11.5 * zoom), size.width / (20 * zoom))
        riderX = size.width * (isUpright ? 0.38 : 0.36)
        // A view from behind the bike puts the far land on its horizon instead.
        self.ground = ground ?? size.height * (isUpright ? 0.66 : 0.74)
        self.distance = distance
        self.time = time
        self.progress = progress
        self.isRiver = isRiver
        self.isNight = isNight
        self.start = start
        self.heightAt = heightAt
        self.gradeAt = gradeAt
        climbed = heightAt(distance)
    }

    init(game: ExpeditionGame, size: CGSize) {
        let course = game.course
        self.init(size: size, distance: game.distance, time: game.elapsed, progress: game.progress, isRiver: game.machine == .rower,
                  isNight: game.level.mood == .night, start: Double(game.level.number - 1) * 173,
                  heightAt: { course.height(at: $0) }, gradeAt: { course.grade(at: $0) })
    }

    /// Phone on its side: too short for things that hang down or stand up in front.
    var isShort: Bool { size.height < unit * 17 }

    var width: Double { size.width }
    var height: Double { size.height }
    /// The stretch of trail on screen, in metres.
    var from: Double { distance - riderX / unit - 1.5 }
    var to: Double { distance + (size.width - riderX) / unit + 1.5 }
    /// The outline of the trail, from one edge of the screen to the other.
    var line: [CGPoint] {
        let steps = 72
        return (0...steps).map { screen(from + (to - from) * Double($0) / Double(steps)) }
    }

    /// A river has no hills: the current does that work, and shows in the water.
    func screen(_ metres: Double, lift: Double = 0) -> CGPoint {
        let rise = isRiver ? 0 : (heightAt(metres) - climbed) * Self.steepness
        return CGPoint(x: riderX + (metres - distance) * unit, y: ground - (rise + lift) * unit)
    }

    func slope(at metres: Double) -> Angle {
        isRiver ? .zero : .radians(-atan(gradeAt(metres) * Self.steepness))
    }

    /// How far a layer has scrolled, in points. `depth` 0 is the sky, 1 is the trail.
    func scroll(_ depth: Double) -> Double { (distance + (depth < 0.02 ? 0 : start)) * unit * depth }

    /// Climbing lowers the distant land a little. It never falls out of view.
    func sink(_ depth: Double) -> Double { isRiver ? 0 : (climbed * depth).clamped(to: -1.5...1.5) * unit }
}

/// How a landscape's trail is built: the way itself, the ground under it, and the river the rower gets instead.
struct TrailStyle {
    var edge: Tone
    var surface: Tone
    var shine: Tone
    /// Planks, cobbles or tiles, this many metres apart.
    var joints: Double?
    var ground: [Tone]
    var water: [Tone]
    var glint: Tone
    var isSnow = false
}

/// The scenery of one level.
protocol LandscapeArt {
    init()
    var trail: TrailStyle { get }
    /// Metres between things beside the trail.
    var spacing: Double { get }
    /// Sky and everything in the distance.
    func backdrop(_ context: GraphicsContext, _ view: TrailView)
    /// One thing standing beside the trail, or nothing.
    func object(_ context: GraphicsContext, _ view: TrailView, index: Int, foot: CGPoint)
    /// What's buried in the ground, or in the river.
    func below(_ context: GraphicsContext, _ view: TrailView, trail line: [CGPoint])
    /// Weather, and things that pass close to you.
    func front(_ context: GraphicsContext, _ view: TrailView)
    /// What chases you here. `head` is the front of it, at ground level.
    func chaser(_ context: GraphicsContext, _ view: TrailView, head: CGPoint)
}

extension Landscape {
    var art: any LandscapeArt {
        switch self {
        case .cove: CoveArt()
        case .farmland: FarmlandArt()
        case .redwoods: RedwoodArt()
        case .canyon: CanyonArt()
        case .lanternCity: LanternCityArt()
        case .cavern: CavernArt()
        case .icePass: IcePassArt()
        case .jungle: JungleArt()
        case .dunes: DuneArt()
        case .volcano: VolcanoArt()
        case .skyIslands: SkyIslandArt()
        case .moon: MoonArt()
        }
    }
}

extension GameArt {
    /// Calls `body` with the index and left edge of every slot of a scrolling row that can be on screen.
    static func row(_ offset: Double, slot: Double, width: Double, margin: Int = 1, _ body: (Int, Double) -> Void) {
        let first = Int((offset / slot).rounded(.down)) - margin
        for index in first...(first + Int(width / slot) + 2 * margin + 1) { body(index, Double(index) * slot - offset) }
    }
}

/// An expedition level: its landscape, the trail or river through it, the challenges, and you.
struct ExpeditionScene {
    let game: ExpeditionGame

    func draw(in context: GraphicsContext, size: CGSize) {
        let view = TrailView(game: game, size: size), art = game.level.landscape.art
        art.backdrop(context, view)

        let line = view.line
        for index in Int(view.from / art.spacing) - 1...Int(view.to / art.spacing) + 1 {
            let place = (Double(index) + 0.7 * GameArt.noise(index, 401)) * art.spacing
            guard place > 5, place < game.course.length - 5 || place > game.course.length + 6 else { continue }
            let foot = view.screen(place)
            art.object(context, view, index: index + game.level.number * 211, foot: CGPoint(x: foot.x, y: foot.y + (view.isRiver ? -0.42 : 0.06) * view.unit))
        }
        if view.isRiver { river(context, view, art) } else { view.drawGround(context, art.trail, line: line) }
        art.below(context, view, trail: line)
        if !view.isRiver { view.drawSurface(context, art.trail, line: line) }
        let mood = MoodArt(mood: game.level.mood, isDark: game.level.landscape.isDark)
        mood.light(context, view)

        for challenge in game.challenges { draw(challenge, context, view) }
        view.drawFinish(context, at: game.course.length)
        chase(context, view, art)
        traveller(context, view, isSnow: art.trail.isSnow)
        relic(context, view)
        art.front(context, view)
        mood.weather(context, view)
    }

    // MARK: Trail

    /// A river instead of a trail. White water runs against you on a climb and with you on a descent.
    private func river(_ context: GraphicsContext, _ view: TrailView, _ art: any LandscapeArt) {
        let style = art.trail, unit = view.unit, top = view.ground - unit * 0.2
        let depth: Double = view.height - top
        // The far bank.
        context.fill(Path(CGRect(x: 0, y: top - unit * 0.3, width: view.width, height: unit * 0.5)), with: .linearGradient(
            Gradient(colors: [style.edge.color, style.edge.mixed(with: Tone(0), 0.35).color]), startPoint: CGPoint(x: 0, y: top - unit * 0.3), endPoint: CGPoint(x: 0, y: top + unit * 0.1)))
        GameArt.fill(context, view.size, top: top, tones: style.water)

        let current = game.grade, rough = min(abs(current) * 12, 1)
        for row in 0..<11 {
            let t = pow((Double(row) + 0.4) / 11, 1.5), y = top + depth * t
            let length = unit * (0.7 + 2.4 * t), slot = length * 2.3
            // The water itself moves too: toward you on a climb.
            let offset = view.scroll(0.75 + 0.6 * t) + view.time * unit * (current * 22 + 0.25) + Double(row) * 53
            var waves = Path()
            GameArt.row(offset, slot: slot, width: view.width) { index, x in
                let start = x + slot * 0.6 * GameArt.noise(index, 410 + row)
                let bob = sin(view.time * 1.6 + Double(index) * 2 + Double(row)) * unit * 0.05
                let lift = unit * (0.08 + 0.12 * t + 0.16 * rough)
                waves.move(to: CGPoint(x: start, y: y + bob))
                waves.addQuadCurve(to: CGPoint(x: start + length * 0.5, y: y + bob), control: CGPoint(x: start + length * 0.25, y: y + bob - lift))
                waves.addQuadCurve(to: CGPoint(x: start + length, y: y + bob), control: CGPoint(x: start + length * 0.75, y: y + bob + lift * 0.7))
            }
            context.stroke(waves, with: .color(style.glint.color(0.2 + 0.18 * (1 - t) + 0.25 * rough)),
                           style: StrokeStyle(lineWidth: unit * (0.03 + 0.05 * t + 0.05 * rough), lineCap: .round))
        }
        guard rough > 0.25 else { return }
        // Foam and rocks where the current is strong.
        GameArt.row(view.scroll(1), slot: unit * 3.1, width: view.width) { index, x in
            let n = GameArt.noise(index, 430), y = top + unit * (0.25 + 0.5 * n)
            let rock = CGPoint(x: x + unit * 2 * GameArt.noise(index, 431), y: y)
            context.fill(GameArt.ellipse(CGPoint(x: rock.x + unit * (current > 0 ? -0.35 : 0.35), y: rock.y + unit * 0.05), unit * 1.5, unit * 0.22), with: .color(.white.opacity(0.65 * rough)))
            context.fill(GameArt.ellipse(rock, unit * (0.5 + 0.4 * n), unit * 0.36), with: .color(style.edge.mixed(with: Tone(0), 0.45).color(rough)))
        }
    }

    // MARK: Challenges

    private func draw(_ challenge: ExpeditionGame.Challenge, _ context: GraphicsContext, _ view: TrailView) {
        guard challenge.start < view.to + 4, challenge.end > view.from - 4 || challenge.kind == .chase else { return }
        let unit = view.unit, watts = Int((challenge.effort * game.steadyWatts).rounded())
        if challenge.start > view.from - 3 { sign(context, view, challenge, watts: watts) }
        guard challenge.kind != .chase else { return }
        for index in 0..<ExpeditionGame.Challenge.marks {
            let place = challenge.place(ofMark: index)
            guard place > view.from - 1, place < view.to + 1 else { continue }
            let isLit: Bool? = index < challenge.lit.count ? challenge.lit[index] : nil
            let foot = view.screen(place)
            if challenge.kind == .sprint { flag(context, view, at: foot, index: index, isLit: isLit) }
            else { lantern(context, view, at: CGPoint(x: foot.x, y: foot.y - unit * (3.1 + 0.25 * sin(Double(index) * 1.3))), foot: foot, index: index, isLit: isLit) }
        }
    }

    private func sign(_ context: GraphicsContext, _ view: TrailView, _ challenge: ExpeditionGame.Challenge, watts: Int) {
        let unit = view.unit, foot = view.screen(challenge.start), top = CGPoint(x: foot.x, y: foot.y - unit * 2.35)
        GameArt.line(context, [CGPoint(x: foot.x, y: foot.y + unit * 0.1), top], Tone(0x4A3426).color, unit * 0.14)
        let tone = challenge.kind == .chase ? Tone(0xE23B32) : challenge.kind == .sprint ? Tone(0xF59A1B) : Tone(0x2D7BD8)
        GameArt.sign(context, "\(watts) W", at: top, size: unit * 0.62, fill: tone.color, text: .white, border: .white)
    }

    private func flag(_ context: GraphicsContext, _ view: TrailView, at foot: CGPoint, index: Int, isLit: Bool?) {
        let unit = view.unit, top = CGPoint(x: foot.x, y: foot.y - unit * 2.5)
        let tone = isLit == true ? Tone(0xFFC928) : isLit == false ? Tone(0x7A8290) : Tone(0xF4F6FA)
        if isLit == true { GameArt.glow(context, CGPoint(x: foot.x + unit * 0.4, y: top.y + unit * 0.7), unit * 1.5, Tone(0xFFD45A), 0.6) }
        GameArt.line(context, [CGPoint(x: foot.x, y: foot.y + unit * 0.05), top], Tone(0x33363F).color, unit * 0.08)
        let wave = sin(view.time * 6 + Double(index)) * unit * 0.09
        // A tall feather flag that bends with the wind.
        let cloth = Path { path in
            path.move(to: top)
            path.addQuadCurve(to: CGPoint(x: top.x + unit * 0.78, y: top.y + unit * 0.5 + wave), control: CGPoint(x: top.x + unit * 0.62, y: top.y - unit * 0.1))
            path.addQuadCurve(to: CGPoint(x: top.x, y: top.y + unit * 1.75), control: CGPoint(x: top.x + unit * 0.55, y: top.y + unit * 1.35 - wave))
            path.closeSubpath()
        }
        context.fill(cloth, with: .linearGradient(Gradient(colors: [tone.color, tone.mixed(with: Tone(0xE2562A), isLit == false ? 0 : 0.5).color]), startPoint: top, endPoint: CGPoint(x: top.x, y: top.y + unit * 1.8)))
    }

    private func lantern(_ context: GraphicsContext, _ view: TrailView, at center: CGPoint, foot: CGPoint, index: Int, isLit: Bool?) {
        let unit = view.unit, sway = sin(view.time * 1.4 + Double(index)) * unit * 0.08
        let hook = CGPoint(x: foot.x - unit * 0.5, y: center.y - unit * 0.75)
        context.stroke(Path { path in
            path.move(to: CGPoint(x: foot.x - unit * 0.62, y: foot.y + unit * 0.05))
            path.addLine(to: CGPoint(x: foot.x - unit * 0.62, y: hook.y + unit * 0.3))
            path.addQuadCurve(to: CGPoint(x: center.x, y: hook.y + unit * 0.08), control: CGPoint(x: foot.x - unit * 0.55, y: hook.y - unit * 0.2))
        }, with: .color(Tone(0x2B2A33).color), style: StrokeStyle(lineWidth: unit * 0.09, lineCap: .round))
        let middle = CGPoint(x: center.x + sway, y: center.y)
        let isGlowing = isLit == true
        if isGlowing { GameArt.glow(context, middle, unit * 1.9, Tone(0xFFC75A), 0.9) }
        GameArt.line(context, [CGPoint(x: center.x, y: hook.y + unit * 0.08), middle], Tone(0x2B2A33).color, unit * 0.04)
        let body = GameArt.ellipse(middle, unit * 0.72, unit * 0.86)
        let tones = isGlowing ? [Tone(0xFFF3B8), Tone(0xFFB52E), Tone(0xF0662A)] : isLit == false ? [Tone(0x565B69), Tone(0x3C404C)] : [Tone(0xD9DEE8), Tone(0x98A0B2)]
        context.fill(body, with: .linearGradient(Gradient(colors: tones.map(\.color)), startPoint: CGPoint(x: middle.x, y: middle.y - unit * 0.2), endPoint: CGPoint(x: middle.x, y: middle.y + unit * 0.45)))
        for rib in [-0.18, 0.18] {
            context.stroke(GameArt.ellipse(middle, unit * abs(rib) * 2, unit * 0.86), with: .color(Tone(0x6B2A1A).color(isGlowing ? 0.35 : 0.2)), lineWidth: unit * 0.025)
        }
        for cap in [-0.43, 0.43] {
            context.fill(Path(roundedRect: CGRect(x: middle.x - unit * 0.19, y: middle.y + unit * cap - unit * 0.05, width: unit * 0.38, height: unit * 0.11), cornerRadius: unit * 0.04), with: .color(Tone(0x2B2A33).color))
        }
    }

    private func chase(_ context: GraphicsContext, _ view: TrailView, _ art: any LandscapeArt) {
        guard let challenge = game.challenges.last(where: { $0.kind == .chase && $0.state != .ahead }) else { return }
        let unit = view.unit
        let gap: Double
        switch challenge.state {
        case .ahead: return
        case .active: gap = challenge.gap
        // It drops back once you've outrun it, or breaks over you and falls behind.
        case .won(let at): gap = challenge.gap + (view.time - at) * 9
        case .lost(let at): gap = (view.time - at) * 7
        }
        let x = view.riderX - unit * (1.5 + gap * 0.21)
        guard x > -unit * 7 else { return }
        let foot = view.screen(view.distance + (x - view.riderX) / unit)
        art.chaser(context, view, head: CGPoint(x: x, y: foot.y + unit * 0.12))
    }

    // MARK: You

    private func traveller(_ context: GraphicsContext, _ view: TrailView, isSnow: Bool) {
        let unit = view.unit, foot = view.screen(view.distance), angle = view.slope(at: view.distance)
        let effort = (game.speed / game.feel.cruise - 0.6).clamped(to: 0...1)
        if game.boost > 0 { streaks(context, view, foot: foot) }
        if !view.isRiver {
            context.fill(GameArt.ellipse(CGPoint(x: foot.x, y: foot.y + unit * 0.07), unit * 2.1, unit * 0.2), with: .color(Tone(0).color(0.28)))
        }
        TravellerArt(machine: game.machine, distance: view.distance, strokes: game.strokes, push: max(effort, max(game.grade, 0) * 8).clamped(to: 0...1),
                     speed: game.speed / game.feel.cruise, time: view.time, isSnow: isSnow, isDizzy: game.stumble > 0)
            .draw(context, at: foot, unit: unit * 1.3, angle: angle)
    }

    private func streaks(_ context: GraphicsContext, _ view: TrailView, foot: CGPoint) {
        let unit = view.unit, strength = min(game.boost, 1)
        GameArt.glow(context, CGPoint(x: foot.x, y: foot.y - unit * 1.1), unit * 2.6, Tone(0xFFE27A), 0.5 * strength)
        for index in 0..<9 {
            let t = (view.time * 2.6 + GameArt.noise(index, 441)).wrapped(1), y = foot.y - unit * (0.2 + 2.3 * GameArt.noise(index, 442))
            let x = foot.x - unit * (0.6 + 4.2 * t)
            GameArt.line(context, [CGPoint(x: x, y: y), CGPoint(x: x - unit * 1.3, y: y)], Tone(0xFFF4C4).color(0.8 * (1 - t) * strength), unit * 0.07)
        }
    }

    /// The relic you just won, rising from the trail.
    private func relic(_ context: GraphicsContext, _ view: TrailView) {
        for challenge in game.challenges {
            guard case .won(let at) = challenge.state, view.time - at < 2.2 else { continue }
            let t = (view.time - at) / 2.2, unit = view.unit
            let center = CGPoint(x: view.riderX + unit * 0.2, y: view.ground - unit * (2.6 + 1.6 * t.squareRoot())), fade = min((1 - t) * 3, 1)
            GameArt.glow(context, center, unit * 2.2, Tone(0xFFE27A), 0.9 * fade)
            for ray in 0..<10 {
                let a = Double(ray) * .pi / 5 + view.time, near = unit * 0.9, far = unit * (1.1 + 0.5 * t)
                GameArt.line(context, [CGPoint(x: center.x + cos(a) * near, y: center.y + sin(a) * near), CGPoint(x: center.x + cos(a) * far, y: center.y + sin(a) * far)], Tone(0xFFF4C4).color(fade), unit * 0.07)
            }
            var c = context
            c.opacity = fade
            RelicArt.draw(c, at: center, size: unit * 1.15, tone: game.level.landscape.relic)
        }
    }
}

// What an expedition and a bike ride draw the same way.
extension TrailView {
    func drawGround(_ context: GraphicsContext, _ style: TrailStyle, line: [CGPoint]) {
        guard let first = line.first, let last = line.last, !style.ground.isEmpty else { return }
        let top = Double(line.map(\.y).min() ?? 0)
        context.fill(GameArt.polygon(line + [CGPoint(x: last.x, y: size.height + 2), CGPoint(x: first.x, y: size.height + 2)]),
                     with: .linearGradient(Gradient(colors: style.ground.map(\.color)), startPoint: CGPoint(x: 0, y: top),
                                           endPoint: CGPoint(x: 0, y: max(size.height, top + 1))))
    }

    /// The way you ride on, over whatever the landscape put in the ground.
    func drawSurface(_ context: GraphicsContext, _ style: TrailStyle, line: [CGPoint]) {
        func lowered(_ metres: Double) -> [CGPoint] { line.map { CGPoint(x: $0.x, y: $0.y + metres * unit) } }
        GameArt.line(context, lowered(0.44), style.edge.color, unit * 0.36)
        GameArt.line(context, lowered(0.2), style.surface.color, unit * 0.48)
        if let joints = style.joints {
            var gaps = Path()
            for index in Int(from / joints)...Int(to / joints) + 1 {
                let spot = screen(Double(index) * joints)
                gaps.move(to: CGPoint(x: spot.x, y: spot.y + unit * 0.02))
                gaps.addLine(to: CGPoint(x: spot.x - unit * 0.08, y: spot.y + unit * 0.42))
            }
            context.stroke(gaps, with: .color(style.surface.mixed(with: Tone(0), 0.45).color(0.7)), lineWidth: max(unit * 0.05, 1))
        }
        GameArt.line(context, lowered(-0.01), style.shine.color, unit * 0.08)
    }

    func drawFinish(_ context: GraphicsContext, at end: Double) {
        guard end < to + 3, end > from - 3 else { return }
        let foot = screen(end), tall = unit * 4.1
        for side in [-1.5, 1.5] {
            let post = CGPoint(x: foot.x + side * unit, y: foot.y + unit * 0.15)
            GameArt.line(context, [post, CGPoint(x: post.x, y: foot.y - tall)], Tone(0x5A3A28).color, unit * 0.24)
            GameArt.line(context, [CGPoint(x: post.x - unit * 0.05, y: post.y), CGPoint(x: post.x - unit * 0.05, y: foot.y - tall)], Tone(0x9A6A48).color, unit * 0.07)
            let wave = sin(time * 5 + side) * unit * 0.12, pole = CGPoint(x: post.x, y: foot.y - tall)
            GameArt.line(context, [pole, CGPoint(x: pole.x, y: pole.y - unit)], Tone(0xF4F6FA).color, unit * 0.07)
            context.fill(GameArt.polygon([CGPoint(x: pole.x, y: pole.y - unit), CGPoint(x: pole.x + unit * 0.95, y: pole.y - unit * 0.72 + wave), CGPoint(x: pole.x, y: pole.y - unit * 0.42)]), with: .color(Tone(0xFFC928).color))
        }
        let banner = CGRect(x: foot.x - unit * 1.9, y: foot.y - tall - unit * 0.15, width: unit * 3.8, height: unit * 1.05)
        context.fill(Path(roundedRect: banner, cornerRadius: unit * 0.14), with: .color(Tone(0xD8352A).color))
        for square in 0..<32 where (square % 16 + square / 16) % 2 == 0 {
            context.fill(Path(CGRect(x: banner.minX + banner.width * Double(square % 16) / 16, y: banner.minY + unit * (0.6 + 0.2 * Double(square / 16)), width: banner.width / 16, height: unit * 0.2)), with: .color(.white))
        }
        GameArt.star(context, CGPoint(x: foot.x, y: banner.minY + unit * 0.32), unit * 0.24, Tone(0xFFE27A).color)
    }
}

extension GameArt {
    static func star(_ context: GraphicsContext, _ center: CGPoint, _ radius: Double, _ color: Color) {
        let points = (0..<10).map { index -> CGPoint in
            let a = Double(index) * .pi / 5 - .pi / 2, r = index % 2 == 0 ? radius : radius * 0.46
            return point(center.x + cos(a) * r, center.y + sin(a) * r)
        }
        context.fill(polygon(points), with: .color(color))
        context.stroke(polygon(points), with: .color(color), style: StrokeStyle(lineWidth: radius * 0.22, lineJoin: .round))
    }
}

extension Landscape {
    var relic: Tone {
        switch self {
        case .cove: Tone(0x2FD0C8)
        case .farmland: Tone(0xF5B82E)
        case .redwoods: Tone(0x5FC05A)
        case .canyon: Tone(0xF0704A)
        case .lanternCity: Tone(0xF04E7A)
        case .cavern: Tone(0xA06BF5)
        case .icePass: Tone(0x7CC8FF)
        case .jungle: Tone(0x35B878)
        case .dunes: Tone(0xFFC23C)
        case .volcano: Tone(0xFF5A2A)
        case .skyIslands: Tone(0xF7A8D8)
        case .moon: Tone(0x8C9CFF)
        }
    }

    /// Lands where it's already night, or underground.
    var isDark: Bool { [.lanternCity, .cavern, .icePass, .volcano, .moon].contains(self) }
}

/// A cut gem.
enum RelicArt {
    static func draw(_ context: GraphicsContext, at center: CGPoint, size: Double, tone: Tone) {
        let r = size / 2
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: center.x + x * r, y: center.y + y * r) }
        let light = tone.mixed(with: Tone(0xFFFFFF), 0.55), dark = tone.mixed(with: Tone(0x101020), 0.35)
        context.fill(GameArt.polygon([at(-0.6, -0.8), at(0.6, -0.8), at(1, -0.25), at(0, 1), at(-1, -0.25)]), with: .color(tone.color))
        context.fill(GameArt.polygon([at(-0.6, -0.8), at(0.6, -0.8), at(0.42, -0.25), at(-0.42, -0.25)]), with: .color(light.color))
        context.fill(GameArt.polygon([at(0.6, -0.8), at(1, -0.25), at(0.42, -0.25)]), with: .color(tone.mixed(with: Tone(0xFFFFFF), 0.2).color))
        context.fill(GameArt.polygon([at(-0.6, -0.8), at(-1, -0.25), at(-0.42, -0.25)]), with: .color(tone.mixed(with: Tone(0xFFFFFF), 0.35).color))
        context.fill(GameArt.polygon([at(0.42, -0.25), at(1, -0.25), at(0, 1)]), with: .color(dark.color))
        context.fill(GameArt.polygon([at(-0.42, -0.25), at(0.42, -0.25), at(0, 1)]), with: .color(tone.mixed(with: Tone(0xFFFFFF), 0.12).color))
        context.stroke(GameArt.polygon([at(-0.6, -0.8), at(0.6, -0.8), at(1, -0.25), at(0, 1), at(-1, -0.25)]), with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: r * 0.1, lineJoin: .round))
    }
}

/// Light and weather laid over a land, so the same place looks different each time you come through.
struct MoodArt {
    let mood: Mood
    let isDark: Bool

    /// Over the scenery, behind you and the challenges.
    func light(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, size = view.size
        switch mood {
        case .day: break
        case .sunset:
            GameArt.fill(context, size, top: 0, bottom: size.height, tonesWithOpacity: [(Tone(0x3A1F7A), 0.52), (Tone(0xE0457E), 0.4), (Tone(0xFF9A3A), 0.38), (Tone(0x8A2A56), 0.3), (Tone(0x3A1444), 0.34)])
            GameArt.glow(context, p(size.width * 0.8, view.ground - unit * 3), unit * 7, Tone(0xFFD27A), 0.5)
        case .night:
            GameArt.fill(context, size, top: 0, bottom: size.height, tonesWithOpacity: [(Tone(0x050824), 0.86), (Tone(0x0A1242), 0.72), (Tone(0x122058), 0.58), (Tone(0x080C2E), 0.62)])
            GameArt.stars(context, size, bottom: view.ground - unit * 4, time: view.time, opacity: 0.95)
            let moon = p(size.width * 0.74, max(view.ground - unit * 10.4, unit * 2))
            GameArt.glow(context, moon, unit * 4.4, Tone(0xCFE0FF), 0.6)
            GameArt.disc(context, moon, unit * 0.95, Tone(0xF6F4E4).color)
            for (x, y, r) in [(-0.3, -0.2, 0.22), (0.28, 0.1, 0.28), (-0.08, 0.42, 0.16)] { GameArt.disc(context, p(moon.x + x * unit, moon.y + y * unit), r * unit, Tone(0xD8D6C6).color) }
        case .rain:
            GameArt.fill(context, size, top: 0, bottom: size.height, tonesWithOpacity: [(Tone(0x1C2A48), 0.68), (Tone(0x34466A), 0.52), (Tone(0x2A3A5A), 0.4), (Tone(0x141E38), 0.4)])
            GameArt.clouds(context, size, from: 0, to: view.ground - unit * 9, count: 7, width: unit * 7, offset: view.scroll(0.04) + view.time * 9, tone: Tone(0x5A6A88), opacity: 0.85, salt: 471)
        case .mist:
            let tone = isDark ? Tone(0x7C88C4) : Tone(0xEEF3F6), strength = isDark ? 0.6 : 0.85
            GameArt.fill(context, size, top: 0, bottom: view.ground + unit * 0.5, tonesWithOpacity: [(tone, 0.12), (tone, 0.42 * strength), (tone, 0.8 * strength), (tone, 0.3 * strength)])
        }
    }

    /// In front of everything.
    func weather(_ context: GraphicsContext, _ view: TrailView) {
        let p = GameArt.point, unit = view.unit, size = view.size
        switch mood {
        case .day, .sunset: break
        case .night:
            // Fireflies near the ground.
            for index in 0..<12 {
                let x = (GameArt.noise(index, 481) * size.width * 1.2 - view.scroll(0.9) + sin(view.time * 0.7 + Double(index)) * unit).wrapped(size.width * 1.2) - size.width * 0.1
                let at = p(x, view.ground - unit * (0.4 + 3.4 * GameArt.noise(index, 482)) + sin(view.time * 1.1 + Double(index) * 2) * unit * 0.4), pulse = 0.5 + 0.5 * sin(view.time * 2 + Double(index) * 1.7)
                GameArt.glow(context, at, unit * 0.5, Tone(0xE8FF8A), 0.7 * pulse)
                GameArt.disc(context, at, unit * 0.06, Tone(0xFBFFD0).color(0.4 + 0.6 * pulse))
            }
        case .rain:
            var drops = Path(), splashes = Path()
            for index in 0..<70 {
                let fall = (view.time * (1.5 + 0.5 * GameArt.noise(index, 491)) + GameArt.noise(index, 492)).wrapped(1), x = (GameArt.noise(index, 493) * size.width * 1.2 - view.scroll(0.5)).wrapped(size.width * 1.2) - fall * unit * 1.6
                let y = (view.height + unit * 2) * fall - unit * 1.5
                drops.move(to: p(x, y))
                drops.addLine(to: p(x - unit * 0.16, y + unit * 0.95))
            }
            for index in 0..<14 {
                let t = (view.time * 2.4 + GameArt.noise(index, 495)).wrapped(1), round = Int(view.time * 2.4 + GameArt.noise(index, 495)), x = size.width * GameArt.noise(index + round * 17, 496)
                splashes.addPath(GameArt.ellipse(p(x, view.screen(view.from + 1.5 + x / unit).y + unit * 0.1), unit * 0.9 * t, unit * 0.22 * t))
            }
            context.stroke(drops, with: .color(Tone(0xDCEBFF).color(0.5)), style: StrokeStyle(lineWidth: max(unit * 0.045, 1), lineCap: .round))
            context.stroke(splashes, with: .color(Tone(0xE8F4FF).color(0.5)), lineWidth: max(unit * 0.04, 1))
        case .mist:
            // Low banks drifting past, thin enough to see the trail through.
            let tone = isDark ? Tone(0x98A4DC) : Tone(0xFFFFFF)
            GameArt.row(view.scroll(1.1) + view.time * 10, slot: unit * 8, width: size.width) { index, x in
                GameArt.cloud(context, p(x + unit * 4 * GameArt.noise(index, 498), view.ground + unit * (1.4 + 1.6 * GameArt.noise(index, 499))), unit * 9, tone, isDark ? 0.24 : 0.4, salt: index)
            }
        }
    }
}
