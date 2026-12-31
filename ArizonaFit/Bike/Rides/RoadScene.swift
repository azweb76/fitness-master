import SwiftUI

/// A ride seen from behind the bike, drawn from its state alone: the trail comes toward you with its bends and hills,
/// its forks and rocks, the signs at each climb, and the pacer.
///
/// It's a flat drawing made to look deep: the trail is cut into slices, each one is placed where a camera behind you
/// would see it, and they're painted from the farthest to the nearest.
struct RoadScene {
    /// Hills are drawn this much steeper than they are.
    static let steepness = 2.0
    /// Metres the camera is behind you and above the ground, and how far it sees.
    static let back = 5.5, eye = 2.1, far = 320.0

    let ride: BikeRide
    var showsPacer = true

    /// One place along the trail, from the camera: metres to the right of it, above it and ahead of it.
    private struct Slice {
        let place: Double
        let x, y, z: Double
        let heading: Double
        /// The lines of the trail here: how far each is to the side of the middle, and above the ground.
        /// One, or on a fork the low one and then the one over the hill.
        let lines: [(shift: Double, lift: Double)]

        func line(_ index: Int) -> (shift: Double, lift: Double) { lines[min(index, lines.count - 1)] }
    }

    private struct Camera {
        let size: CGSize
        let focal: Double
        let horizon: Double
        /// Where straight ahead is on the screen, from the left.
        let centre: Double
        /// Metres to the right of the middle of the trail.
        let x: Double

        func scale(_ z: Double) -> Double { focal / max(z, 0.5) }

        func point(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            let scale = scale(z)
            return CGPoint(x: centre + (x - self.x) * scale, y: horizon - y * scale)
        }

        /// A point `across` metres to the right of a slice's middle and `up` metres above its ground.
        func point(_ slice: Slice, across: Double, up: Double = 0) -> CGPoint {
            point(slice.x + across * cos(slice.heading), slice.y + up, slice.z - across * sin(slice.heading))
        }
    }

    /// Something that stands on the trail or beside it, drawn with the slice it's in.
    private struct Thing {
        let place: Double
        let draw: (GraphicsContext, Slice) -> Void
    }

    private var trail: TrailCourse { ride.trail }
    private var isDirt: Bool { ride.plan.ground == .mountainBike }
    /// Half the width of the trail, in metres.
    private var half: Double { isDirt ? 1.5 : 3 }
    /// How far each line of a fork is from the middle.
    private var apart: Double { half + 3 }

    func draw(in context: GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0, let here = trail.scenery(at: ride.distance) else { return }
        let slices = slices(), camera = camera(size)
        guard slices.count > 2 else { return }
        let into = (ride.distance - here.start) / RideScene.blend
        if into < 1, here.start > 0, let last = trail.scenery(at: here.start - 1) {
            land(context, camera, slices, last)
            var fading = context
            fading.opacity = into.clamped(to: 0...1)
            fading.drawLayer { land($0, camera, slices, here) }
        } else {
            land(context, camera, slices, here)
        }
        rider(context, camera, slices)
        here.moodArt.weather(context, flat(camera, here))
    }

    // MARK: Where things are

    /// The land's height at a place, and how far a jump or a roller lifts the trail above it there.
    private func ground(_ place: Double) -> Double { trail.height(at: place) * Self.steepness }
    private func bump(_ place: Double) -> Double { (trail.feature(at: place)?.lift(at: place) ?? 0) * 1.3 }

    /// How far to the side of the middle a rider on `line` is.
    private func across(_ place: Double, line: TrailSide?, lateral: Double) -> Double {
        let inLine = lateral * (half - 0.3)
        guard let line, let fork = trail.fork(at: place) else { return inLine }
        return inLine + (line == .left ? -1 : 1) * fork.spread(at: place) * apart
    }

    private func camera(_ size: CGSize) -> Camera {
        let isUpright = size.height > size.width
        // The horizon sits above the middle, and your wheel a fixed way below it.
        // Sideways, both are lower: the numbers take the top half, and you ride under them.
        let level = size.height * (isUpright ? 0.42 : 0.5), foot = size.height * (isUpright ? 0.68 : 0.83)
        let focal = (foot - level) * Self.back / Self.eye
        // Looking up a climb the horizon drops, and looking down one it rises.
        let slope = (ground(ride.distance + 30) - ground(ride.distance - Self.back)) / (30 + Self.back)
        let horizon = (level + focal * atan(slope) * 0.2).clamped(to: size.height * 0.2...size.height * 0.65)
        // Sideways you ride left of the middle, between the buttons and the gears.
        return Camera(size: size, focal: focal, horizon: horizon, centre: size.width * (isUpright ? 0.5 : 0.38),
                      x: across(ride.distance, line: ride.line, lateral: ride.lateral) * 0.85)
    }

    private func slices() -> [Slice] {
        let from = ride.distance - Self.back
        let floor = ground(ride.distance) + bump(ride.distance) * 0.6 + ride.lineLift * Self.steepness + Self.eye + ride.lift * 0.4
        var result: [Slice] = [], place = from, heading = 0.0, x = 0.0, z = 0.0
        result.reserveCapacity(110)
        while z < Self.far, cos(heading) > 0.15, result.count < 160 {
            // Slices stand at round places along the trail, so stripes and stones don't swim as you move.
            let step: Double = z < 30 ? 1 : z < 80 ? 2 : z < 160 ? 4 : 8
            let next = result.isEmpty ? from + 1 : ((place / step).rounded(.down) + 1) * step
            let run = next - place
            heading += trail.bend(at: place + run / 2) * run
            x += sin(heading) * run
            z += cos(heading) * run
            place = next
            let bump = bump(place)
            var lines = [(shift: 0.0, lift: bump)]
            if let fork = trail.fork(at: place) {
                let side = fork.spread(at: place) * apart * (fork.high == .left ? 1 : -1)
                lines = [(side, bump), (-side, bump + fork.lift(at: place) * Self.steepness)]
            }
            result.append(Slice(place: place, x: x, y: ground(place) - floor, z: z, heading: heading, lines: lines))
        }
        return result
    }

    /// The trail at any place in view, between the two slices around it.
    private func spot(_ place: Double, _ slices: [Slice]) -> Slice? {
        guard let after = slices.firstIndex(where: { $0.place >= place }), after > 0 else { return nil }
        let a = slices[after - 1], b = slices[after], t = (place - a.place) / max(b.place - a.place, 0.001)
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * t }
        return Slice(place: place, x: mix(a.x, b.x), y: ground(place) - (ground(a.place) - a.y), z: mix(a.z, b.z), heading: mix(a.heading, b.heading), lines: b.lines)
    }

    /// The same view for the art that was made for a ride from the side: its ground is this view's horizon,
    /// and it moves sideways as the trail turns.
    private func flat(_ camera: Camera, _ stretch: SceneryStretch) -> TrailView {
        let size = camera.size, isUpright = size.height > size.width
        // About nine metres of sky, so the mountains and the sun fit under the numbers.
        let across = isUpright ? 13 : max(13 * (size.height / 11.5) / (camera.horizon / 9), 13)
        let unit = isUpright ? size.width / across : min(size.height / (11.5 * across / 13), size.width / (20 * across / 13))
        let pan = trail.turned(at: ride.distance) * camera.focal / (0.15 * unit) + ride.distance * 0.01
        return TrailView(size: size, across: across, distance: pan, time: ride.elapsed, progress: ride.progress, isNight: stretch.mood == .night,
                         start: stretch.shift, ground: camera.horizon, heightAt: { _ in 0 }, gradeAt: { _ in 0 })
    }

    // MARK: The land

    private func land(_ context: GraphicsContext, _ camera: Camera, _ slices: [Slice], _ stretch: SceneryStretch) {
        let art = stretch.art, flat = flat(camera, stretch), size = camera.size
        let style = isDirt ? RideScene.dirt(art.trail) : art.trail
        let earth = art.trail.ground.first ?? Tone(0x4C7A3C), haze = earth.mixed(with: Tone(0xD5DEE8), 0.5)
        art.backdrop(context, flat)
        context.fill(Path(CGRect(x: 0, y: camera.horizon, width: size.width, height: size.height - camera.horizon)), with: .color(haze.color))

        var things = things(camera, slices, stretch, flat).sorted { $0.place > $1.place }[...]
        for index in stride(from: slices.count - 2, through: 0, by: -1) {
            let near = slices[index], far = slices[index + 1], fade = (far.z / Self.far).clamped(to: 0...1) * 0.75
            let top = camera.point(far, across: 0).y, bottom = index == 0 ? size.height : camera.point(near, across: 0).y
            // Past the top of a hill the ground faces away, and what's nearer covers it.
            if bottom > top {
                let stripe = Int((far.place / 8).rounded(.down)) & 1 == 0 ? earth : earth.mixed(with: Tone(0xFFFFFF), 0.045)
                context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top + 0.6)), with: .color(stripe.mixed(with: haze, fade).color))
            }
            for line in 0..<max(near.lines.count, far.lines.count) {
                way(context, camera, near, far, line: line, style: style, earth: earth, haze: haze, fade: fade)
            }
            while let thing = things.first, thing.place > near.place {
                things = things.dropFirst()
                if thing.place <= far.place, let slice = spot(thing.place, slices) { thing.draw(context, slice) }
            }
        }
        stretch.moodArt.light(context, flat)
    }

    /// One slice of one line of the trail: the bank under it if it's the line over the hill, its edges and its top.
    private func way(_ context: GraphicsContext, _ camera: Camera, _ near: Slice, _ far: Slice, line: Int, style: TrailStyle, earth: Tone, haze: Tone, fade: Double) {
        let a = near.line(line), b = far.line(line)
        func strip(_ from: Double, _ to: Double, _ tone: Tone, raise: Double = 0) {
            // A little over the slice behind it, which is already painted, so no seam shows between them.
            var farLeft = camera.point(far, across: b.shift + from, up: b.lift + raise), farRight = camera.point(far, across: b.shift + to, up: b.lift + raise)
            farLeft.y -= 1.5
            farRight.y -= 1.5
            context.fill(GameArt.polygon([camera.point(near, across: a.shift + from, up: a.lift + raise), farLeft, farRight,
                                          camera.point(near, across: a.shift + to, up: a.lift + raise)]),
                         with: .color(tone.mixed(with: haze, fade).color))
        }
        let verge = half + 0.4
        if a.lift > 0.02 || b.lift > 0.02 {
            let bank = earth.mixed(with: Tone(0), 0.22).mixed(with: haze, fade).color
            for side in [-1.0, 1.0] {
                // No wider than the gap to the other line.
                func foot(_ line: (shift: Double, lift: Double)) -> Double {
                    verge + min(line.lift * 0.5, abs(line.shift) > 0.01 ? max(abs(line.shift) * 2 - verge * 2 - 0.3, 0) : .infinity)
                }
                context.fill(GameArt.polygon([camera.point(near, across: a.shift + side * foot(a)), camera.point(far, across: b.shift + side * foot(b)),
                                              camera.point(far, across: b.shift + side * verge, up: b.lift), camera.point(near, across: a.shift + side * verge, up: a.lift)]), with: .color(bank))
            }
        }
        strip(-verge, verge, style.edge)
        strip(-half, half, style.surface)
        guard far.z < 150 else { return }
        if isDirt {
            // Two tire tracks, and a stone here and there.
            for track in [-0.45, 0.45] { strip(track - 0.1, track + 0.1, style.surface.mixed(with: style.shine, 0.45)) }
            let index = Int(far.place.rounded()), n = GameArt.noise(index, 2301)
            if n < 0.3, far.z < 60 {
                let spot = camera.point(far, across: b.shift + (GameArt.noise(index, 2302) - 0.5) * 2 * (half - 0.2), up: b.lift), scale = camera.scale(far.z)
                context.fill(GameArt.ellipse(spot, scale * (0.16 + 0.5 * n), scale * 0.06), with: .color(style.surface.mixed(with: Tone(n < 0.15 ? 0x5C5C66 : 0xE8DCC8), 0.5).mixed(with: haze, fade).color))
            }
        } else {
            // A line down the middle of a road, and one along each side.
            if Int((far.place / 4).rounded(.down)) & 1 == 0 { strip(-0.09, 0.09, Tone(0xFFF4C4)) }
            for side in [-1.0, 1.0] { strip(side * (half - 0.28) - 0.06, side * (half - 0.28) + 0.06, Tone(0xF4F6FA)) }
        }
    }

    // MARK: Things on the trail and beside it

    private func things(_ camera: Camera, _ slices: [Slice], _ stretch: SceneryStretch, _ flat: TrailView) -> [Thing] {
        guard let first = slices.first, let last = slices.last else { return [] }
        let from = first.place, to = last.place, art = stretch.art
        var things: [Thing] = []

        // The land's own trees and rocks on both sides, nearer or farther from the trail.
        let gap = max(art.spacing * 2.4, 4.5)
        for index in Int(from / gap) - 1...Int(to / gap) + 1 {
            let place = (Double(index) + 0.7 * GameArt.noise(index, 401)) * gap
            guard place > 5, place > from + 3, abs(place - trail.length) > 6 else { continue }
            let side: Double = GameArt.noise(index, 402) < 0.5 ? -1 : 1, away = GameArt.noise(index, 403)
            let wide = (trail.fork(at: place)?.spread(at: place) ?? 0) * apart
            let across = side * (half + wide + 1.6 + 11 * away * away)
            things.append(Thing(place: place) { context, slice in
                // Anything this close has left the screen to one side, or would fill it.
                guard slice.z < 230, slice.z > 6 else { return }
                var scaled = context
                let foot = camera.point(slice, across: across), scale = camera.scale(slice.z) / flat.unit
                scaled.translateBy(x: foot.x, y: foot.y)
                scaled.scaleBy(x: scale, y: scale)
                art.object(scaled, flat, index: index + Int(stretch.shift), foot: .zero)
            })
        }
        for rock in trail.rocks(from: from, to: to) {
            things.append(Thing(place: rock.place) { context, slice in self.rock(context, camera, slice, rock) })
        }
        for fork in trail.forks(from: from, to: to) where fork.start > from {
            // An arrow up, on the side that goes over the hill.
            let side: Double = fork.high == .left ? -1 : 1
            things.append(Thing(place: fork.start) { context, slice in
                sign(context, camera, slice, across: side * (half + 0.9), height: 2.1, text: "▲", fill: Tone(0xF2B632), ink: .black)
            })
        }
        for section in [trail.section(at: from), trail.nextWork(after: from)].compactMap({ $0 }).filter(\.isWork) {
            let watts = Int(((section.effort ?? 1) * Double(ride.plan.steadyWatts)).rounded())
            things.append(Thing(place: section.start) { context, slice in
                sign(context, camera, slice, across: half + 0.9, height: 2.6, text: "\(watts) W", fill: Tone(0xE23B32), ink: .white)
            })
            things.append(Thing(place: section.end) { context, slice in flag(context, camera, slice) })
        }
        things.append(Thing(place: trail.length) { context, slice in finish(context, camera, slice) })
        if showsPacer, let pacer = ride.pacer, pacer.distance > from + 1.5 {
            things.append(Thing(place: pacer.distance) { context, slice in self.pacer(context, camera, slice, pacer) })
        }
        return things
    }

    private func rock(_ context: GraphicsContext, _ camera: Camera, _ slice: Slice, _ rock: TrailRock) {
        let foot = camera.point(slice, across: rock.side * (half - 0.3)), scale = camera.scale(slice.z)
        let index = Int(rock.place), wide = TrailRock.reach * half * 1.1 * scale
        context.fill(GameArt.ellipse(CGPoint(x: foot.x, y: foot.y + wide * 0.08), wide * 2.5, wide * 0.5), with: .color(Tone(0).color(0.28)))
        // A lump with a flat foot, lit from above.
        let outline = (0...8).map { step -> CGPoint in
            let turn = Double.pi * Double(step) / 8, reach = wide * (0.82 + 0.3 * GameArt.noise(index + step, 2310))
            return CGPoint(x: foot.x - cos(turn) * reach, y: foot.y - sin(turn) * reach * 0.95)
        }
        context.fill(GameArt.polygon(outline), with: .color(Tone(0x6B6F7A).color))
        context.fill(GameArt.polygon(Array(outline[2...6]) + [CGPoint(x: foot.x + wide * 0.1, y: foot.y - wide * 0.45)]), with: .color(Tone(0xA4A9B4).color))
        context.stroke(GameArt.polygon(outline), with: .color(Tone(0x2E3038).color(0.7)), lineWidth: max(wide * 0.07, 0.5))
    }

    private func sign(_ context: GraphicsContext, _ camera: Camera, _ slice: Slice, across: Double, height: Double, text: String, fill: Tone, ink: Color) {
        let foot = camera.point(slice, across: across), top = camera.point(slice, across: across, up: height), scale = camera.scale(slice.z)
        GameArt.line(context, [foot, top], Tone(0x4A3426).color, max(scale * 0.12, 1))
        guard scale > 5 else { return }
        GameArt.sign(context, text, at: top, size: scale * 0.75, fill: fill.color, text: ink, border: .white)
    }

    /// A green flag at the top of a climb.
    private func flag(_ context: GraphicsContext, _ camera: Camera, _ slice: Slice) {
        let across = -(half + 0.9), foot = camera.point(slice, across: across), top = camera.point(slice, across: across, up: 3.3), scale = camera.scale(slice.z)
        let wave = sin(ride.elapsed * 5) * scale * 0.14
        GameArt.line(context, [foot, top], Tone(0xF4F6FA).color, max(scale * 0.1, 1))
        context.fill(GameArt.polygon([top, CGPoint(x: top.x + scale * 1.5, y: top.y + scale * 0.45 + wave), CGPoint(x: top.x, y: top.y + scale * 0.95)]), with: .color(Tone(0x35C46A).color))
    }

    /// Two posts and a checkered banner across the trail.
    private func finish(_ context: GraphicsContext, _ camera: Camera, _ slice: Slice) {
        let post = half + 0.5, scale = camera.scale(slice.z)
        for side in [-1.0, 1.0] {
            GameArt.line(context, [camera.point(slice, across: side * post), camera.point(slice, across: side * post, up: 4.1)], Tone(0xF4F6FA).color, max(scale * 0.16, 1))
        }
        let squares = 12
        for row in 0..<2 {
            for column in 0..<squares {
                let left = -post + 2 * post * Double(column) / Double(squares), right = left + 2 * post / Double(squares)
                let low = 3.1 + 0.5 * Double(row), high = low + 0.5
                context.fill(GameArt.polygon([camera.point(slice, across: left, up: low), camera.point(slice, across: right, up: low),
                                              camera.point(slice, across: right, up: high), camera.point(slice, across: left, up: high)]),
                             with: .color((row + column) & 1 == 0 ? .black : .white))
            }
        }
    }

    // MARK: Riders

    private func pacer(_ context: GraphicsContext, _ camera: Camera, _ slice: Slice, _ pacer: BikeRide.Pacer) {
        // It keeps to the left of the low line, out of your way.
        let foot = camera.point(slice, across: slice.line(0).shift - half * 0.45, up: bump(pacer.distance)), scale = camera.scale(slice.z)
        var art = RearCyclistArt(crank: pacer.distance / 5.2, isDirt: isDirt)
        art.jersey = Tone(0x8A5CF6)
        art.jerseyShade = Tone(0x5B36C4)
        art.frame = Tone(0xF4F6FA)
        art.helmet = Tone(0xFFD23F)
        art.draw(context, at: foot, scale: scale)
        guard scale > 7 else { return }
        GameArt.sign(context, "\(Int(pacer.watts.rounded())) W", at: CGPoint(x: foot.x, y: foot.y - scale * 2.1 - 14), size: (scale * 0.42).clamped(to: 11...17),
                     fill: Tone(0x5B36C4).color, text: .white, border: .white)
    }

    private func rider(_ context: GraphicsContext, _ camera: Camera, _ slices: [Slice]) {
        guard let slice = spot(ride.distance, slices) else { return }
        let side = across(ride.distance, line: ride.line, lateral: ride.lateral), up = ride.lineLift * Self.steepness + bump(ride.distance)
        let foot = camera.point(slice, across: side, up: up), wheel = camera.point(slice, across: side, up: up + ride.lift), scale = camera.scale(slice.z)
        let shadow = 1 - (ride.lift / 2).clamped(to: 0...0.6)
        context.fill(GameArt.ellipse(CGPoint(x: foot.x, y: foot.y + scale * 0.03), scale * 0.95 * shadow, scale * 0.2 * shadow), with: .color(Tone(0).color(0.32 * shadow)))
        if ride.boost.isOn {
            // A sprint leaves streaks behind.
            for index in 0..<8 {
                let t = (ride.elapsed * 3 + GameArt.noise(index, 2320)).wrapped(1), side = (GameArt.noise(index, 2321) - 0.5) * scale * 1.5
                GameArt.line(context, [CGPoint(x: wheel.x + side, y: wheel.y - scale * (0.3 + 1.2 * GameArt.noise(index, 2322)) + scale * t),
                                       CGPoint(x: wheel.x + side * 1.25, y: wheel.y - scale * (0.3 + 1.2 * GameArt.noise(index, 2322)) + scale * (t + 0.5))],
                             Tone(0xFFE27A).color(0.75 * (1 - t)), scale * 0.05)
            }
        }
        var art = RearCyclistArt(crank: ride.crank, isDirt: isDirt)
        let target = ride.targetWatts ?? Double(ride.plan.steadyWatts)
        art.push = ride.boost.isOn || ride.section.isWork ? 0.85 : (max(ride.feltGrade, 0) * 8 + 0.25 * min(ride.averageWatts / max(target, 1), 1)).clamped(to: 0...0.7)
        art.draw(context, at: wheel, scale: scale)
    }
}

/// A rider seen from behind. The origin is where the back wheel touches the ground, and one unit is about a metre.
struct RearCyclistArt {
    var jersey = Tone(0xFF5A36)
    var jerseyShade = Tone(0xC93A1E)
    var shorts = Tone(0x20242E)
    var skin = Tone(0xE0A47C)
    var helmet = Tone(0xFFFFFF)
    var frame = Tone(0x2AD4C4)
    var tire = Tone(0x14161C)
    var tireWidth = 0.07
    /// Turns of the crank.
    var crank = 0.0
    /// 0 is sitting up, 1 is a full sprint out of the saddle.
    var push = 0.3

    init(crank: Double, isDirt: Bool) {
        self.crank = crank
        guard isDirt else { return }
        jersey = Tone(0x2F7BE8)
        jerseyShade = Tone(0x1D56B0)
        frame = Tone(0xFF8A2A)
        helmet = Tone(0x20242E)
        tireWidth = 0.12
    }

    func draw(_ base: GraphicsContext, at origin: CGPoint, scale: Double) {
        var c = base
        c.translateBy(x: origin.x, y: origin.y)
        c.scaleBy(x: scale, y: scale)
        let p = GameArt.point, turn = crank * 2 * .pi
        // Out of the saddle the bike rocks from side to side.
        let sway = push > 0.7 ? sin(turn) * 0.05 : 0, rise = push * 0.1
        let hips = -1.0 - rise, shoulders = -1.5 - rise * 0.4

        // Wheel, frame and handlebar.
        c.fill(Path(roundedRect: CGRect(x: -tireWidth / 2, y: -0.68, width: tireWidth, height: 0.68), cornerRadius: tireWidth / 2), with: .color(tire.color))
        GameArt.line(c, [p(0, -0.34), p(sway * 0.5, hips + 0.06)], frame.color, 0.05)
        GameArt.line(c, [p(-0.07, -0.34), p(0.07, -0.34)], Tone(0xC8D0DC).color, 0.04)
        GameArt.line(c, [p(-0.31 + sway, -1.06), p(0.31 + sway, -1.06)], tire.color, 0.045)
        GameArt.line(c, [p(-0.11 + sway * 0.5, hips + 0.04), p(0.11 + sway * 0.5, hips + 0.04)], tire.color, 0.07)

        // Legs: one foot is down while the other is up.
        for side in [-1.0, 1.0] {
            let pedal = p(side * 0.15, -0.32 + sin(turn + (side < 0 ? 0 : .pi)) * 0.17)
            let hip = p(side * 0.1 + sway, hips), knee = p(side * 0.19 + sway * 0.5, (hip.y + pedal.y) / 2 - 0.04)
            GameArt.line(c, [knee, p(pedal.x, pedal.y - 0.07)], skin.color, 0.1)
            GameArt.line(c, [hip, knee], shorts.color, 0.16)
            GameArt.line(c, [p(pedal.x - 0.03, pedal.y), p(pedal.x + 0.03, pedal.y)], Tone(0xF4F6FA).color, 0.09)
        }

        // Arms out to the bar, then the back over them.
        for side in [-1.0, 1.0] {
            let shoulder = p(side * 0.2 + sway, shoulders + 0.05), hand = p(side * 0.29 + sway, -1.08)
            GameArt.line(c, [shoulder, p(side * 0.31 + sway, (shoulder.y + hand.y) / 2)], jerseyShade.color, 0.1)
            GameArt.line(c, [p(side * 0.31 + sway, (shoulder.y + hand.y) / 2), hand], skin.color, 0.075)
        }
        let back = Path { path in
            path.move(to: p(-0.16 + sway, hips + 0.06))
            path.addQuadCurve(to: p(-0.23 + sway, shoulders + 0.04), control: p(-0.24 + sway, hips - 0.2))
            path.addQuadCurve(to: p(0.23 + sway, shoulders + 0.04), control: p(sway, shoulders - 0.12))
            path.addQuadCurve(to: p(0.16 + sway, hips + 0.06), control: p(0.24 + sway, hips - 0.2))
            path.closeSubpath()
        }
        c.fill(back, with: .linearGradient(Gradient(colors: [jersey.mixed(with: Tone(0xFFFFFF), 0.18).color, jersey.color, jerseyShade.color]),
                                           startPoint: p(0, shoulders - 0.1), endPoint: p(0, hips + 0.06)))
        GameArt.line(c, [p(-0.15 + sway, hips + 0.03), p(0.15 + sway, hips + 0.03)], shorts.color, 0.1)

        // Head and helmet.
        let head = p(sway * 1.2, shoulders - 0.15)
        c.fill(GameArt.ellipse(head, 0.2, 0.22), with: .color(skin.color))
        c.fill(GameArt.ellipse(p(head.x, head.y - 0.045), 0.25, 0.2), with: .color(helmet.color))
        GameArt.line(c, [p(head.x - 0.05, head.y - 0.12), p(head.x - 0.05, head.y + 0.02)], jersey.color, 0.025)
        GameArt.line(c, [p(head.x + 0.05, head.y - 0.12), p(head.x + 0.05, head.y + 0.02)], jersey.color, 0.025)
    }
}
