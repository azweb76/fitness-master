import SwiftUI

extension SceneryStretch {
    var art: any LandscapeArt {
        switch land {
        case .known(let landscape): landscape.art
        case .wild(let seed): WildArt(seed: seed)
        }
    }

    var moodArt: MoodArt {
        if case .known(let landscape) = land { return MoodArt(mood: mood, isDark: landscape.isDark) }
        return MoodArt(mood: mood, isDark: false)
    }
}

/// A ride, drawn from its state alone: the country, the trail, the signs at each climb, and you.
struct RideScene {
    /// How far into a new land the old one is still fading out, in metres.
    static let blend = 40.0
    /// Hills are drawn this much steeper than they are. A true 6% hardly shows on a phone.
    static let steepness = 2.2

    let ride: BikeRide
    var showsPacer = true

    func draw(in context: GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0, let here = ride.trail.scenery(at: ride.distance) else { return }
        let view = view(size, here), into = (ride.distance - here.start) / Self.blend
        if into < 1, here.start > 0, let last = ride.trail.scenery(at: here.start - 1) {
            layers(context, self.view(size, last), last)
            var fading = context
            fading.opacity = into.clamped(to: 0...1)
            fading.drawLayer { layers($0, view, here) }
        } else {
            layers(context, view, here)
        }
        signs(context, view)
        view.drawFinish(context, at: ride.trail.length)
        pacer(context, view)
        rider(context, view)
        here.art.front(context, view)
        here.moodArt.weather(context, view)
    }

    private func view(_ size: CGSize, _ stretch: SceneryStretch) -> TrailView {
        let trail = ride.trail
        func ground(_ place: Double) -> Double { trail.ground(at: place) + (Self.steepness - 1) * trail.height(at: place) }
        return TrailView(size: size, across: 17, distance: ride.distance, time: ride.elapsed, progress: ride.progress, isNight: stretch.mood == .night, start: stretch.shift,
                         heightAt: { ground($0) }, gradeAt: { ground($0 + 0.5) - ground($0 - 0.5) })
    }

    /// Everything behind you.
    private func layers(_ context: GraphicsContext, _ view: TrailView, _ stretch: SceneryStretch) {
        let art = stretch.art, line = view.line
        // On a steep way down the trail can drop below the land behind it.
        if let ground = art.trail.ground.first { context.fill(Path(CGRect(origin: .zero, size: view.size)), with: .color(ground.color)) }
        art.backdrop(context, view)
        for index in Int(view.from / art.spacing) - 1...Int(view.to / art.spacing) + 1 {
            let place = (Double(index) + 0.7 * GameArt.noise(index, 401)) * art.spacing
            // The finish and the climbs have signs of their own.
            guard place > 5, abs(place - ride.trail.length) > 5 else { continue }
            let foot = view.screen(place)
            art.object(context, view, index: index + Int(stretch.shift), foot: CGPoint(x: foot.x, y: foot.y + 0.06 * view.unit))
        }
        let style = ride.plan.ground == .mountainBike ? Self.dirt(art.trail) : art.trail
        view.drawGround(context, style, line: line)
        art.below(context, view, trail: line)
        view.drawSurface(context, style, line: line)
        if ride.plan.ground == .mountainBike { stones(context, view, style) }
        stretch.moodArt.light(context, view)
    }

    /// A trail through the same land: packed earth instead of planks or tarmac.
    static func dirt(_ style: TrailStyle) -> TrailStyle {
        var style = style
        let earth = Tone(style.isSnow ? 0xDDE4EC : 0x9C6B42)
        style.surface = style.surface.mixed(with: earth, 0.6)
        style.edge = style.edge.mixed(with: earth.mixed(with: Tone(0), 0.45), 0.6)
        style.shine = style.surface.mixed(with: Tone(0xFFFFFF), 0.28)
        style.joints = nil
        return style
    }

    /// Stones, roots and tire tracks on a dirt trail.
    private func stones(_ context: GraphicsContext, _ view: TrailView, _ style: TrailStyle) {
        let unit = view.unit
        for index in Int(view.from / 0.8)...Int(view.to / 0.8) + 1 {
            let n = GameArt.noise(index, 2201), spot = view.screen((Double(index) + n) * 0.8)
            if n < 0.4 {
                context.fill(GameArt.ellipse(CGPoint(x: spot.x, y: spot.y + unit * (0.04 + 0.2 * n)), unit * (0.14 + 0.3 * n), unit * 0.13), with: .color(style.surface.mixed(with: Tone(n < 0.2 ? 0x5C5C66 : 0xE8DCC8), 0.55).color))
            } else if n > 0.88 {
                // A root across the trail.
                context.fill(GameArt.ellipse(CGPoint(x: spot.x, y: spot.y + unit * 0.05), unit * 0.34, unit * 0.15), with: .color(style.edge.mixed(with: Tone(0x3A2718), 0.6).color))
            }
        }
    }

    // MARK: Climbs

    /// A red sign with the watts where a climb starts, and a flag at its top.
    private func signs(_ context: GraphicsContext, _ view: TrailView) {
        for place in [ride.trail.section(at: view.to), ride.trail.section(at: ride.distance), ride.trail.section(at: view.from)].compactMap({ $0 }).filter(\.isWork) {
            let unit = view.unit
            if place.start > view.from - 3, place.start < view.to + 3 {
                let foot = view.screen(place.start), top = CGPoint(x: foot.x, y: foot.y - unit * 2.6)
                GameArt.line(context, [CGPoint(x: foot.x, y: foot.y + unit * 0.1), top], Tone(0x4A3426).color, unit * 0.14)
                GameArt.sign(context, "\(Int(((place.effort ?? 1) * Double(ride.plan.steadyWatts)).rounded())) W", at: top, size: unit * 0.8, fill: Tone(0xE23B32).color, text: .white, border: .white)
            }
            if place.end > view.from - 3, place.end < view.to + 3 {
                let foot = view.screen(place.end), top = CGPoint(x: foot.x, y: foot.y - unit * 3.4), wave = sin(view.time * 5) * unit * 0.14
                GameArt.line(context, [foot, top], Tone(0xF4F6FA).color, unit * 0.12)
                context.fill(GameArt.polygon([top, CGPoint(x: top.x + unit * 1.5, y: top.y + unit * 0.45 + wave), CGPoint(x: top.x, y: top.y + unit * 0.95)]), with: .color(Tone(0x35C46A).color))
            }
        }
    }

    // MARK: You

    private func rider(_ context: GraphicsContext, _ view: TrailView) {
        let unit = view.unit, isTrail = ride.plan.ground == .mountainBike, lift = ride.lift
        let foot = view.screen(view.distance), wheel = view.screen(view.distance, lift: lift)
        let shadow = 1 - (lift / 2).clamped(to: 0...0.6)
        context.fill(GameArt.ellipse(CGPoint(x: foot.x, y: foot.y + unit * 0.07), unit * 2.1 * shadow, unit * 0.2 * shadow), with: .color(Tone(0).color(0.3 * shadow)))
        if isTrail, lift == 0 { dust(context, view, foot: foot) }
        var art = CyclistArt(crank: ride.crank, rolled: view.distance)
        if isTrail {
            art.jersey = Tone(0x2F7BE8)
            art.jerseyShade = Tone(0x1D56B0)
            art.frame = Tone(0xFF8A2A)
            art.helmet = Tone(0x20242E)
            art.tireWidth = 0.1
        }
        let target = (ride.targetWatts ?? Double(ride.plan.steadyWatts))
        art.push = ride.section.isWork ? 0.8 : (max(ride.feltGrade, 0) * 8 + 0.25 * min(ride.averageWatts / max(target, 1), 1)).clamped(to: 0...0.7)
        // In the air the bike levels out.
        art.draw(context, at: wheel, scale: unit * 1.3, angle: lift > 0 ? .radians(view.slope(at: view.distance).radians * 0.3) : view.slope(at: view.distance))
    }

    /// The pacer, as a ghost of you.
    private func pacer(_ context: GraphicsContext, _ view: TrailView) {
        guard showsPacer, let pacer = ride.pacer, pacer.distance > view.from, pacer.distance < view.to else { return }
        var art = CyclistArt(crank: pacer.distance / 5.2, rolled: pacer.distance)
        art.silhouette = Tone(0x8A5CF6)
        art.opacity = 0.6
        art.draw(context, at: view.screen(pacer.distance), scale: view.unit * 1.3, angle: view.slope(at: pacer.distance))
    }

    private func dust(_ context: GraphicsContext, _ view: TrailView, foot: CGPoint) {
        guard ride.speed > 4 else { return }
        let unit = view.unit, strength = min((ride.speed - 4) / 6, 1)
        for index in 0..<7 {
            let t = (view.time * 2.2 + GameArt.noise(index, 2210)).wrapped(1)
            GameArt.disc(context, CGPoint(x: foot.x - unit * (0.8 + 2.6 * t), y: foot.y - unit * (0.1 + 0.5 * t * GameArt.noise(index, 2211))), unit * (0.1 + 0.3 * t), Tone(0xD8BE98).color(0.45 * (1 - t) * strength))
        }
    }
}

/// The trail around you from the side: where you are, and the climbs to come in red.
struct RideProfile {
    static let behind = 300.0, ahead = 1_700.0

    let trail: TrailCourse
    let distance: Double

    func draw(in context: GraphicsContext, size: CGSize) {
        let from = max(distance - Self.behind, 0), to = min(from + Self.behind + Self.ahead, trail.length), span = max(to - from, 1), steps = 100
        let heights = (0...steps).map { trail.height(at: from + span * Double($0) / Double(steps)) }
        // At least 30 m from top to bottom, so a flat trail doesn't look like mountains.
        let low = heights.min() ?? 0, tall = max((heights.max() ?? 0) - low, 30)
        func point(_ index: Int) -> CGPoint { CGPoint(x: size.width * Double(index) / Double(steps), y: size.height * (0.92 - 0.8 * (heights[index] - low) / tall)) }
        for index in 0..<steps {
            let place = from + span * (Double(index) + 0.5) / Double(steps), a = point(index), b = point(index + 1)
            let isWork = trail.section(at: place)?.isWork == true, isPast = place < distance
            let tone = isWork ? Tone(isPast ? 0x8E5A58 : 0xFF5A4A) : Tone(isPast ? 0x7D858E : 0xD3D9E0)
            context.fill(GameArt.polygon([a, CGPoint(x: b.x + 0.5, y: b.y), CGPoint(x: b.x + 0.5, y: size.height), CGPoint(x: a.x, y: size.height)]), with: .color(tone.color))
        }
        let spot = point(Int(((distance - from) / span * Double(steps)).rounded()).clamped(to: 0...steps))
        GameArt.disc(context, spot, 6, .white)
        GameArt.disc(context, spot, 4, Tone(0x1E7FE0).color)
    }
}
