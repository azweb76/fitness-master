import SwiftUI

/// Skiing down a bright groomed run, seen from just behind the skier.
struct SlalomScene {
    let game: SlalomGame

    /// Metres from the camera to the skier.
    private static let behind = 7.0
    private static let cameraHeight = 4.3

    func draw(in context: GraphicsContext, size: CGSize) {
        let p = GameArt.point
        let upright = size.height > size.width
        let focal = (upright ? size.width * 0.92 : size.height * 0.8) as Double
        let horizon = size.height * (upright ? 0.4 : 0.32)
        let lean = (game.sideways / 7).clamped(to: -1...1)
        let cameraX = game.x * 0.8, eye = game.distance - Self.behind
        let vanishing = size.width / 2 - lean * size.width * 0.03
        // Down the slope: `z` metres from the camera, `x` metres right of the middle, `lift` metres up.
        func project(_ x: Double, _ z: Double, _ lift: Double = 0) -> CGPoint {
            let scale = focal / max(z, 0.6)
            return p(vanishing + (x - cameraX) * scale, horizon + (Self.cameraHeight - lift) * scale)
        }

        GameArt.fill(context, size, bottom: horizon + 2, tones: [Tone(0x1763B8), Tone(0x4FA3E6), Tone(0xBFE4FA), Tone(0xF1FAFF)])
        let sun = p(size.width * 0.8, horizon * 0.62)
        GameArt.glow(context, sun, min(size.width, size.height) * 0.5, Tone(0xFFFBE6), 0.95)
        GameArt.disc(context, sun, min(size.width, size.height) * 0.045, .white)
        GameArt.clouds(context, size, from: horizon * 0.55, to: horizon * 0.85, count: 4, width: size.width * 0.32, offset: game.elapsed * 5 + game.x * 3, tone: Tone(0xFFFFFF), opacity: 0.8, salt: 3)
        mountains(context, size, horizon: horizon, shift: cameraX * 5)

        // Snow.
        GameArt.fill(context, size, top: horizon, tones: [Tone(0xE6F3FD), Tone(0xD6E9F9), Tone(0xEDF6FE), Tone(0xFFFFFF)])
        corduroy(context, size, eye: eye, horizon: horizon, project: project)

        // Everything standing on the slope, from far to near.
        let nearest = 2.2, farthest = SlalomGame.horizon - 25
        var trees: [(z: Double, draw: () -> Void)] = []
        for index in Int(eye / 4)...Int((eye + farthest) / 4) {
            for side in [-1.0, 1.0] {
                let id = index * 2 + (side > 0 ? 1 : 0)
                let z = Double(index) * 4 + GameArt.noise(id, 4) * 4 - eye
                guard z > nearest, GameArt.noise(id, 5) < 0.85 else { continue }
                let x = side * (11 + 13 * pow(GameArt.noise(id, 6), 1.4)), height = 4 + 4 * GameArt.noise(id, 7)
                trees.append((z, { pine(context, at: project(x, z), height: height * focal / z, haze: (z / farthest).clamped(to: 0...1), salt: id) }))
            }
        }
        for gate in game.gates {
            let z = gate.distance - eye
            guard z > nearest, z < farthest else { continue }
            trees.append((z, { self.gate(context, gate, z: z, haze: (z / farthest).clamped(to: 0...1), project: project) }))
        }
        trees.sort { $0.z > $1.z }
        for item in trees where item.z >= Self.behind { item.draw() }
        tracks(context, eye: eye, project: project)
        skier(context, at: project(game.x, Self.behind), scale: focal / Self.behind * 1.3, lean: lean)
        for item in trees where item.z < Self.behind { item.draw() }
        flurry(context, size, horizon: horizon, center: p(vanishing, horizon))
    }

    private func mountains(_ context: GraphicsContext, _ size: CGSize, horizon: Double, shift: Double) {
        let unit = min(size.width, size.height) / 10
        for (layer, height, step, light, foot) in [(1, 3.1, 2.6, Tone(0xA9C9E8), Tone(0xE4F1FB)), (2, 2.1, 3.1, Tone(0x7FA9D3), Tone(0xD3E7F8))] {
            let offset = 400 + shift * Double(layer) * 0.5
            let outline = GameArt.ridge(size, base: horizon, height: unit * height, step: unit * step, offset: offset, salt: 70 + layer, sharpness: 1)
            GameArt.fillRidge(context, outline, bottom: horizon, top: light, foot: foot)
            // Sunlit faces: the right side of every ridge line.
            var faces = Path()
            for index in 1..<(outline.count - 1) where outline[index].y < outline[index - 1].y && outline[index].y <= outline[index + 1].y {
                let peak = outline[index]
                var end = index + 1
                while end + 1 < outline.count, outline[end + 1].y > outline[end].y { end += 1 }
                faces.addPath(GameArt.polygon(Array(outline[index...end]) + [GameArt.point(peak.x + (outline[end].x - peak.x) * 0.45, outline[end].y + unit * 0.1), GameArt.point(peak.x + unit * 0.06, peak.y + unit * 0.7), GameArt.point(peak.x - unit * 0.12, peak.y + unit * 0.32)]))
            }
            context.fill(faces, with: .color(.white.opacity(0.72)))
        }
        var forest = Path()
        let slot = unit * 0.22
        for index in 0...Int(size.width / slot) + 1 {
            let x = Double(index) * slot - (shift * 1.4).wrapped(slot), id = index + Int((shift * 1.4 / slot).rounded(.down))
            let height = unit * (0.3 + 0.34 * GameArt.noise(id, 77))
            forest.addPath(GameArt.polygon([GameArt.point(x - slot * 0.7, horizon + 1), GameArt.point(x, horizon - height), GameArt.point(x + slot * 0.7, horizon + 1)]))
        }
        context.fill(forest, with: .color(Tone(0x5F8CAB).color))
    }

    /// Groomed ridges running down the hill, and bands across it that rush toward you.
    private func corduroy(_ context: GraphicsContext, _ size: CGSize, eye: Double, horizon: Double, project: (Double, Double, Double) -> CGPoint) {
        let far = 140.0, near = 2.4
        for side in [-1.0, 1.0] {
            context.fill(GameArt.polygon([project(side * 9.6, far, 0), project(side * 9.6, near, 0), project(side * 60, near, 0), project(side * 60, far, 0)]),
                         with: .linearGradient(Gradient(colors: [Tone(0xC9E0F4).color(0.6), Tone(0xBAD5EE).color(0.8)]), startPoint: project(0, far, 0), endPoint: project(0, near, 0)))
        }
        // The ridges share one color, so they are one shape: much cheaper than 17 tall ones.
        var ridges = Path()
        for index in -8...8 {
            let x = Double(index) * 1.15
            ridges.addPath(GameArt.polygon([project(x - 0.05, far, 0), project(x + 0.05, far, 0), project(x + 0.05, near, 0), project(x - 0.05, near, 0)]))
        }
        context.fill(ridges, with: .color(Tone(0x9CC3E6).color(0.32)))
        let spacing = 5.0
        let first = Int((eye / spacing).rounded(.up))
        for index in first..<(first + 16) {
            let z = Double(index) * spacing - eye
            guard z > near else { continue }
            let wobble = GameArt.noise(index, 12) * 3 - 1.5
            context.fill(GameArt.polygon([project(-9.6, z + 0.9, 0), project(wobble, z + 1.3, 0), project(9.6, z + 0.9, 0), project(9.6, z, 0), project(wobble, z + 0.4, 0), project(-9.6, z, 0)]),
                         with: .color((index % 2 == 0 ? Tone(0xA9CBEA) : Tone(0xFFFFFF)).color(0.4 * (1 - z / 82))))
        }
        // Sparkles in the snow.
        for index in Int(eye / 1.7)...Int((eye + 45) / 1.7) {
            let z = Double(index) * 1.7 - eye
            guard z > near else { continue }
            let spot = project((GameArt.noise(index, 14) - 0.5) * 24, z, 0)
            let shine = max(sin(game.elapsed * 5 + Double(index)), 0)
            GameArt.disc(context, spot, 1 + 10 / z, .white.opacity(shine * 0.9))
        }
    }

    private func pine(_ context: GraphicsContext, at foot: CGPoint, height: Double, haze: Double, salt: Int) {
        let p = GameArt.point
        let light = Tone(0x3F8A6B).mixed(with: Tone(0xBBD9EE), haze * 0.8), dark = Tone(0x1C4F49).mixed(with: Tone(0xA9CBE4), haze * 0.8)
        // Far trees are a few points tall: two flat shapes look the same and keep the frame rate up.
        if height < 34 {
            var boughs = Path(), snow = Path()
            for tier in 0..<3 {
                let half = height * (0.27 - 0.07 * Double(tier)), y = foot.y - height * (0.08 + 0.27 * Double(tier)), top = y - height * 0.38
                boughs.addPath(GameArt.polygon([p(foot.x, top), p(foot.x + half, y), p(foot.x - half, y)]))
                snow.addPath(GameArt.polygon([p(foot.x, top), p(foot.x + half * 0.8, y - height * 0.03), p(foot.x - half * 0.3, y - height * 0.09)]))
            }
            context.fill(boughs, with: .color(dark.mixed(with: light, 0.4).color))
            context.fill(snow, with: .color(.white.opacity(0.8 - 0.3 * haze)))
            return
        }
        context.fill(GameArt.ellipse(p(foot.x + height * 0.12, foot.y), height * 0.62, height * 0.09), with: .color(Tone(0x6D9CC8).color(0.4 * (1 - haze))))
        context.fill(Path(CGRect(x: foot.x - height * 0.03, y: foot.y - height * 0.14, width: height * 0.06, height: height * 0.14)), with: .color(Tone(0x5B4033).mixed(with: Tone(0xBBD9EE), haze).color))
        for tier in 0..<4 {
            let t = Double(tier) / 4, half = height * (0.27 - 0.052 * Double(tier)), y = foot.y - height * (0.1 + 0.8 * t), top = y - height * 0.33
            let boughs = Path { path in
                path.move(to: p(foot.x, top))
                path.addQuadCurve(to: p(foot.x + half, y), control: p(foot.x + half * 0.35, y - height * 0.08))
                path.addQuadCurve(to: p(foot.x - half, y), control: p(foot.x, y + height * 0.05))
                path.addQuadCurve(to: p(foot.x, top), control: p(foot.x - half * 0.35, y - height * 0.08))
                path.closeSubpath()
            }
            context.fill(boughs, with: .linearGradient(Gradient(colors: [dark.color, light.color]), startPoint: p(foot.x - half, y), endPoint: p(foot.x + half, top)))
            // Snow on the branches.
            context.fill(Path { path in
                path.move(to: p(foot.x, top))
                path.addQuadCurve(to: p(foot.x + half * 0.86, y - height * 0.012), control: p(foot.x + half * 0.33, y - height * 0.09))
                path.addQuadCurve(to: p(foot.x + half * 0.2, y - height * 0.09), control: p(foot.x + half * 0.5, y - height * 0.02))
                path.addQuadCurve(to: p(foot.x - half * 0.42, y - height * 0.06), control: p(foot.x - half * 0.1, y - height * 0.05))
                path.closeSubpath()
            }, with: .color(.white.opacity(0.92 - 0.3 * haze)))
        }
    }

    private func gate(_ context: GraphicsContext, _ gate: SlalomGame.Gate, z: Double, haze: Double, project: (Double, Double, Double) -> CGPoint) {
        var tone = gate.index % 2 == 0 ? Tone(0xE5253A) : Tone(0x1F57E0), opacity = 1.0
        switch gate.state {
        case .ahead: break
        case .passed: tone = Tone(0x20C06B)
        case .missed: tone = Tone(0x8495A8); opacity = 0.7
        }
        let isNext = game.nextGate?.index == gate.index
        var c = context
        c.opacity = opacity
        let scale = project(1, z, 0).x - project(0, z, 0).x
        if isNext {
            // A soft carpet of light shows the way through.
            c.fill(GameArt.polygon([project(gate.x - SlalomGame.halfWidth, z + 1.6, 0), project(gate.x + SlalomGame.halfWidth, z + 1.6, 0), project(gate.x + SlalomGame.halfWidth, z - 0.6, 0), project(gate.x - SlalomGame.halfWidth, z - 0.6, 0)]),
                   with: .color(tone.color(0.2 + 0.1 * sin(game.elapsed * 6))))
        }
        let shown = tone.mixed(with: Tone(0xC9E0F4), haze * 0.55)
        for side in [-1.0, 1.0] {
            let x = gate.x + side * SlalomGame.halfWidth
            let foot = project(x, z, 0), top = project(x, z, 2.1), outer = project(x + side * 1.05, z, 0), outerTop = project(x + side * 1.05, z, 2.1)
            GameArt.line(c, [foot, GameArt.point(foot.x + scale * 0.9, foot.y + scale * 0.08)], Tone(0x6D9CC8).color(0.35), max(scale * 0.06, 0.8))
            GameArt.line(c, [foot, top], shown.color, max(scale * 0.085, 1))
            GameArt.line(c, [outer, outerTop], shown.color, max(scale * 0.085, 1))
            let wave = sin(game.elapsed * 7 + Double(gate.index)) * scale * 0.05
            let low = project(x, z, 1.05), outerLow = project(x + side * 1.05, z, 1.05)
            let panel = Path { path in
                path.move(to: top)
                path.addLine(to: outerTop)
                path.addLine(to: outerLow)
                path.addQuadCurve(to: low, control: GameArt.point((low.x + outerLow.x) * 0.5, low.y + wave))
                path.closeSubpath()
            }
            c.fill(panel, with: .linearGradient(Gradient(colors: [shown.mixed(with: Tone(0xFFFFFF), 0.28).color, shown.color]), startPoint: top, endPoint: outerLow))
            GameArt.line(c, [project(x + side * 0.12, z, 1.58), project(x + side * 0.93, z, 1.58)], .white.opacity(0.85), max(scale * 0.1, 0.8))
        }
    }

    /// Two carved lines behind the skis.
    private func tracks(_ context: GraphicsContext, eye: Double, project: (Double, Double, Double) -> CGPoint) {
        let points = game.track.filter { $0.distance - eye > 1.6 }
        guard points.count > 1 else { return }
        for ski in [-0.17, 0.17] {
            var line = points.map { project($0.x + ski, $0.distance - eye, 0) }
            line.append(project(game.x + ski, Self.behind, 0))
            GameArt.line(context, line, Tone(0x86B2DB).color(0.75), 5)
            GameArt.line(context, line.map { GameArt.point($0.x + 1.5, $0.y) }, .white.opacity(0.9), 1.5)
        }
    }

    /// Everything the skier does comes from the edge they're on and where they are in the pull.
    private func skier(_ context: GraphicsContext, at foot: CGPoint, scale: Double, lean: Double) {
        let p = GameArt.point
        let fast = (game.speed / 16).clamped(to: 0...1)
        // Snow thrown off the outside ski.
        if abs(lean) > 0.12 {
            let side = lean > 0 ? -1.0 : 1.0
            for index in 0..<26 {
                let t = (Double(index) / 26 + game.elapsed * 2.6).wrapped(1), n = GameArt.noise(index, 21)
                let spot = p(foot.x + side * scale * (0.25 + (0.6 + 1.5 * n) * t * abs(lean) * 1.4), foot.y + scale * (0.1 + 0.35 * t) - scale * (1.1 * n) * sin(t * .pi) * abs(lean))
                GameArt.disc(context, spot, scale * (0.05 + 0.1 * t) * (0.6 + 0.8 * n), .white.opacity(0.9 * (1 - t)))
            }
        }
        context.fill(GameArt.ellipse(p(foot.x + scale * 0.25, foot.y + scale * 0.06), scale * 1.5, scale * 0.24), with: .color(Tone(0x5F8FC0).color(0.4)))

        var c = context
        c.translateBy(x: foot.x, y: foot.y)
        c.scaleBy(x: scale, y: scale)
        let phase = game.strokes.wrapped(1)
        // Reach high, plant, and pull through, like the ski trainer's handles.
        let pull = game.strokes == 0 ? 0 : 0.5 - 0.5 * cos(phase * 2 * .pi)
        let crouch = 0.12 + 0.2 * pull + 0.1 * fast
        let tilt = lean * 0.62
        let hip = p(tilt * 0.95, -0.82 + crouch), chest = p(tilt * 1.35, -1.32 + crouch * 1.25), head = p(tilt * 1.5, -1.62 + crouch * 1.3)

        // Skis, seen end on and turned with the carve.
        for ski in [-1.0, 1.0] {
            let x = ski * 0.17
            var blade = c
            blade.translateBy(x: x, y: 0)
            blade.rotate(by: .degrees(lean * 26))
            blade.fill(GameArt.polygon([p(-0.055, 0.16), p(0.055, 0.16), p(0.045, -0.2), p(0, -0.27), p(-0.045, -0.2)]), with: .linearGradient(Gradient(colors: [Tone(0xFF8A2B).color, Tone(0xE0312F).color]), startPoint: p(0, -0.27), endPoint: p(0, 0.16)))
            let boot = p(x, -0.08), knee = p((x + hip.x) * 0.5 + tilt * 0.12 + ski * 0.05, -0.42 + crouch * 0.4)
            GameArt.line(c, [boot, p(x, -0.16)], Tone(0x20242E).color, 0.17)
            GameArt.line(c, [p(x, -0.2), knee, p(hip.x + ski * 0.1, hip.y)], Tone(0x233A66).color, 0.19)
            GameArt.line(c, [p(x + 0.04, -0.2), p(knee.x + 0.04, knee.y)], Tone(0x3E5F9C).color, 0.05)
        }
        let hands = [-1.0, 1.0].map { side in p(chest.x + side * (0.46 - 0.12 * pull), chest.y - 0.28 + 0.78 * pull) }
        for (index, hand) in hands.enumerated() {
            let side = index == 0 ? -1.0 : 1.0
            let tip = p(hand.x + side * (0.16 + 0.1 * pull), min(hand.y + 0.95, 0.12) - (pull < 0.15 ? 0.12 : 0))
            GameArt.line(c, [hand, tip], Tone(0x2C3444).color, 0.035)
            GameArt.line(c, [p(tip.x - 0.06, tip.y - 0.08), p(tip.x + 0.06, tip.y - 0.08)], Tone(0x2C3444).color, 0.03)
        }
        // Jacket.
        let back = Path { path in
            path.move(to: p(hip.x - 0.2, hip.y + 0.08))
            path.addQuadCurve(to: p(chest.x - 0.27, chest.y - 0.02), control: p(hip.x - 0.25, (hip.y + chest.y) * 0.5))
            path.addQuadCurve(to: p(chest.x + 0.27, chest.y - 0.02), control: p(chest.x, chest.y - 0.24))
            path.addQuadCurve(to: p(hip.x + 0.2, hip.y + 0.08), control: p(hip.x + 0.25, (hip.y + chest.y) * 0.5))
            path.closeSubpath()
        }
        c.fill(back, with: .linearGradient(Gradient(colors: [Tone(0xFFCB3D).color, Tone(0xFF8E2B).color, Tone(0xE2562A).color]), startPoint: p(chest.x + 0.2, chest.y - 0.1), endPoint: p(hip.x - 0.2, hip.y + 0.1)))
        GameArt.line(c, [p(chest.x - 0.17, chest.y + 0.12), p(hip.x, hip.y - 0.12), p(chest.x + 0.17, chest.y + 0.12)], Tone(0xFFF4DC).color(0.9), 0.05)
        for (index, hand) in hands.enumerated() {
            let shoulder = p(chest.x + (index == 0 ? -0.24 : 0.24), chest.y + 0.02)
            let elbow = p((shoulder.x + hand.x) * 0.5 + (index == 0 ? -0.09 : 0.09), (shoulder.y + hand.y) * 0.5 + 0.08)
            GameArt.line(c, [shoulder, elbow, hand], Tone(index == 0 ? 0xE8702A : 0xFFA834).color, 0.13)
            GameArt.disc(c, hand, 0.075, Tone(0x20242E).color)
        }
        // Helmet with a goggle strap.
        c.fill(GameArt.ellipse(head, 0.34, 0.38), with: .radialGradient(Gradient(colors: [Tone(0x7CE0FF).color, Tone(0x157BC4).color]), center: p(head.x + 0.07, head.y - 0.1), startRadius: 0, endRadius: 0.3))
        GameArt.line(c, [p(head.x - 0.15, head.y + 0.03), p(head.x + 0.15, head.y + 0.03)], Tone(0x15233A).color, 0.06)
        GameArt.disc(c, p(head.x + 0.07, head.y - 0.1), 0.035, .white.opacity(0.85))
    }

    /// Flakes rushing outward from the vanishing point, faster with speed.
    private func flurry(_ context: GraphicsContext, _ size: CGSize, horizon: Double, center: CGPoint) {
        let rush = game.speed / 11
        for index in 0..<34 {
            let t = (GameArt.noise(index, 31) + game.distance * 0.018 + game.elapsed * 0.05).wrapped(1)
            let a = GameArt.noise(index, 32) * 2 * .pi, reach = t * t * max(size.width, size.height) * 0.75
            let spot = GameArt.point(center.x + cos(a) * reach, center.y + sin(a) * reach)
            let tail = reach * 0.045 * rush
            GameArt.line(context, [spot, GameArt.point(spot.x - cos(a) * tail, spot.y - sin(a) * tail)], .white.opacity(0.85 * min(t * 2, 1)), 1 + 2.4 * t)
        }
    }
}
