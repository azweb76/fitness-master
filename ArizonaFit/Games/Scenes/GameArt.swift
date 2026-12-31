import SwiftUI

/// A color that can be mixed, so skies and light can change during a game.
struct Tone {
    var red: Double, green: Double, blue: Double

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    func mixed(with other: Tone, _ amount: Double) -> Tone {
        let t = min(max(amount, 0), 1)
        var result = self
        result.red += (other.red - red) * t
        result.green += (other.green - green) * t
        result.blue += (other.blue - blue) * t
        return result
    }

    var color: Color { Color(red: red, green: green, blue: blue) }
    func color(_ opacity: Double) -> Color { Color(red: red, green: green, blue: blue, opacity: opacity) }

    /// The tone at `position` (0 to 1) along a list of evenly spaced tones.
    static func along(_ tones: [Tone], _ position: Double) -> Tone {
        guard let first = tones.first, tones.count > 1 else { return tones.first ?? Tone(0) }
        let scaled = min(max(position, 0), 1) * Double(tones.count - 1)
        let index = min(Int(scaled), tones.count - 2)
        return index < 0 ? first : tones[index].mixed(with: tones[index + 1], scaled - Double(index))
    }
}

/// Drawing shared by the game scenes. Everything is a function of its inputs, so a scene is
/// redrawn from the game's state alone and pauses, resumes and replays exactly.
enum GameArt {
    /// A stable pseudo-random value from 0 to 1 for an index.
    static func noise(_ index: Int, _ salt: Int = 0) -> Double {
        var z = UInt64(bitPattern: Int64(index)) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(bitPattern: Int64(salt)) &* 0xD1B5_4A32_D192_ED03
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }

    static func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    /// The size of one scene unit. Upright, `across` units fill the width. Sideways, the scene is framed by
    /// its height (`tall` units top to bottom), capped so that at least `wide` units fit across, so the
    /// riders and the ground stay in view under the numbers instead of being zoomed in by the width.
    static func unit(_ size: CGSize, across: Double, tall: Double, wide: Double) -> Double {
        let width = Double(size.width), height = Double(size.height)
        return height > width ? width / across : min(height / tall, width / wide)
    }

    static func fill(_ context: GraphicsContext, _ size: CGSize, top: Double = 0, bottom: Double? = nil, tones: [Tone]) {
        let bottom = bottom ?? size.height
        context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: max(bottom - top, 0))),
                     with: .linearGradient(Gradient(colors: tones.map(\.color)), startPoint: point(0, top), endPoint: point(0, bottom)))
    }

    static func glow(_ context: GraphicsContext, _ center: CGPoint, _ radius: Double, _ tone: Tone, _ strength: Double = 1) {
        guard radius > 0, strength > 0 else { return }
        let gradient = Gradient(stops: [.init(color: tone.color(strength), location: 0),
                                        .init(color: tone.color(strength * 0.35), location: 0.4),
                                        .init(color: tone.color(0), location: 1)])
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                     with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius))
    }

    static func disc(_ context: GraphicsContext, _ center: CGPoint, _ radius: Double, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                     with: .color(color))
    }

    static func ellipse(_ center: CGPoint, _ width: Double, _ height: Double) -> Path {
        Path(ellipseIn: CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height))
    }

    static func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }

    static func line(_ context: GraphicsContext, _ points: [CGPoint], _ color: Color, _ width: Double) {
        context.stroke(Path { $0.addLines(points) }, with: .color(color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    static func stars(_ context: GraphicsContext, _ size: CGSize, bottom: Double, time: Double, drift: Double = 0, opacity: Double) {
        guard opacity > 0.01 else { return }
        for index in 0..<90 {
            let x = (noise(index, 1) * size.width - drift * (0.4 + noise(index, 4))).wrapped(size.width)
            let y = noise(index, 2) * bottom
            let twinkle = 0.55 + 0.45 * sin(time * (0.8 + noise(index, 5) * 2) + Double(index))
            disc(context, point(x, y), 0.5 + noise(index, 3) * noise(index, 3) * 1.6, .white.opacity(opacity * twinkle))
        }
    }

    /// The outline of a mountain range that scrolls by `offset` points. `sharpness` 1 is alpine, 0 is rolling.
    static func ridge(_ size: CGSize, base: Double, height: Double, step: Double, offset: Double, salt: Int, sharpness: Double) -> [CGPoint] {
        let first = Int((offset / step).rounded(.down)) - 1
        let count = Int(size.width / step) + 4
        var points: [CGPoint] = []
        for index in first..<(first + count) {
            let x = Double(index) * step - offset
            let from = noise(index, salt), to = noise(index + 1, salt)
            let parts = 6
            for part in 0..<parts {
                let t = Double(part) / Double(parts)
                let smooth = t * t * (3 - 2 * t)
                let shape = from + (to - from) * (smooth + (t - smooth) * sharpness)
                let rough = (noise(index * parts + part, salt + 90) - 0.5) * 0.16 * sharpness
                points.append(point(x + t * step, base - height * (shape + rough)))
            }
        }
        return points
    }

    static func fillRidge(_ context: GraphicsContext, _ outline: [CGPoint], bottom: Double, top: Tone, foot: Tone) {
        guard let first = outline.first, let last = outline.last else { return }
        let peak = outline.map(\.y).min() ?? 0
        context.fill(polygon(outline + [point(last.x, bottom), point(first.x, bottom)]),
                     with: .linearGradient(Gradient(colors: [top.color, foot.color]), startPoint: point(0, peak), endPoint: point(0, bottom)))
    }

    static func cloud(_ context: GraphicsContext, _ center: CGPoint, _ width: Double, _ tone: Tone, _ opacity: Double, salt: Int = 0) {
        var shape = Path()
        for index in 0..<6 {
            let t = Double(index) / 5
            let puff = width * (0.16 + 0.17 * sin(t * .pi) + 0.05 * noise(index, salt))
            shape.addEllipse(in: CGRect(x: center.x - width / 2 + t * (width - puff), y: center.y - puff * 0.78, width: puff * 1.25, height: puff))
        }
        shape.addRoundedRect(in: CGRect(x: center.x - width * 0.47, y: center.y - width * 0.06, width: width * 1.02, height: width * 0.12),
                             cornerSize: CGSize(width: width * 0.06, height: width * 0.06))
        context.fill(shape, with: .linearGradient(Gradient(colors: [tone.color(opacity), tone.color(opacity * 0.55)]),
                                                  startPoint: point(0, center.y - width * 0.25), endPoint: point(0, center.y + width * 0.08)))
    }

    static func clouds(_ context: GraphicsContext, _ size: CGSize, from top: Double, to bottom: Double, count: Int, width: Double, offset: Double,
                       tone: Tone, opacity: Double, salt: Int) {
        let span: Double = size.width + width * 2
        for index in 0..<count {
            let x = (noise(index, salt) * span + Double(index) * span / Double(count) - offset * (0.7 + 0.6 * noise(index, salt + 1))).wrapped(span) - width
            cloud(context, point(x, top + (bottom - top) * noise(index, salt + 2)),
                  width * (0.55 + 0.6 * noise(index, salt + 3)), tone, opacity, salt: salt + index)
        }
    }

    static func label(_ context: GraphicsContext, _ text: String, at center: CGPoint, size: Double, color: Color) {
        context.draw(Text(verbatim: text).font(.system(size: size, weight: .heavy, design: .rounded)).foregroundStyle(color), at: center)
    }

    /// A rounded sign with centred text.
    static func sign(_ context: GraphicsContext, _ text: String, at center: CGPoint, size: Double, fill: Color, text color: Color, border: Color) {
        let width = Double(text.count) * size * 0.64 + size * 1.1, height = size * 1.75
        let shape = Path(roundedRect: CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height),
                         cornerRadius: height * 0.32, style: .continuous)
        context.fill(shape, with: .color(fill))
        context.stroke(shape, with: .color(border), lineWidth: max(size * 0.12, 1))
        label(context, text, at: center, size: size, color: color)
    }

    /// Where a two-part limb bends, given its ends. `bend` picks the side.
    static func joint(_ from: CGPoint, _ to: CGPoint, _ upper: Double, _ lower: Double, bend: Double) -> CGPoint {
        let dx = to.x - from.x, dy = to.y - from.y
        let distance = min(max((dx * dx + dy * dy).squareRoot(), 0.001), (upper + lower) * 0.999)
        let along = (upper * upper - lower * lower + distance * distance) / (2 * distance)
        let across = max(upper * upper - along * along, 0).squareRoot() * bend
        let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
        return point(from.x + (dx * along - dy * across) / length, from.y + (dy * along + dx * across) / length)
    }
}

extension Double {
    func wrapped(_ span: Double) -> Double {
        let value = truncatingRemainder(dividingBy: span)
        return value < 0 ? value + span : value
    }
}

/// A rider on a road bike, seen from the side and facing right. The origin is on the ground between the wheels,
/// and one unit is about a metre.
struct CyclistArt {
    var jersey = Tone(0xFF5A36)
    var jerseyShade = Tone(0xC93A1E)
    var shorts = Tone(0x20242E)
    var skin = Tone(0xE0A47C)
    var helmet = Tone(0xFFFFFF)
    var frame = Tone(0x2AD4C4)
    var tire = Tone(0x14161C)
    /// Wide on a mountain bike.
    var tireWidth = 0.055
    /// Turns of the crank, and distance rolled in metres.
    var crank = 0.0
    var rolled = 0.0
    /// 0 is sitting up, 1 is a full sprint out of the saddle.
    var push = 0.3
    var opacity = 1.0
    /// A single flat color, for the ghost.
    var silhouette: Tone?

    func draw(_ base: GraphicsContext, at origin: CGPoint, scale: Double, angle: Angle = .zero) {
        var context = base
        context.translateBy(x: origin.x, y: origin.y)
        context.rotate(by: angle)
        context.scaleBy(x: scale, y: scale)
        context.opacity = opacity
        // One layer, so a see-through ghost doesn't show its overlapping parts.
        if opacity < 1 { context.drawLayer { parts($0) } } else { parts(context) }
    }

    private func shade(_ tone: Tone) -> Color { (silhouette ?? tone).color }

    private func parts(_ c: GraphicsContext) {
        let p = GameArt.point
        let radius = 0.34
        let rear = p(-0.5, -radius), front = p(0.52, -radius)
        let bracket = p(-0.06, -0.3), seat = p(-0.2, -0.98), head = p(0.36, -0.92)
        let sway = push > 0.7 ? sin(crank * 2 * .pi) * 0.03 : 0
        let hip = p(-0.2 + push * 0.13 + sway, -1.04 - push * 0.12)
        let shoulder = p(0.2 + push * 0.12 + sway, -1.44 + push * 0.12)
        let hand = p(0.47, -0.98)

        func foot(_ phase: Double) -> CGPoint {
            let turn = (crank + phase) * 2 * .pi
            return p(bracket.x + cos(turn) * 0.17, bracket.y + sin(turn) * 0.17)
        }

        func leg(_ phase: Double, _ short: Color, _ calf: Color) {
            let pedal = foot(phase), ankle = p(pedal.x - 0.06, pedal.y - 0.09)
            let knee = GameArt.joint(hip, ankle, 0.46, 0.46, bend: -1)
            GameArt.line(c, [bracket, pedal], shade(Tone(0x8A93A5)), 0.035)
            GameArt.line(c, [knee, ankle], calf, 0.095)
            GameArt.line(c, [hip, knee], short, 0.15)
            GameArt.line(c, [p(ankle.x - 0.02, ankle.y + 0.04), p(pedal.x + 0.09, pedal.y - 0.02)], shade(Tone(0xF4F6FA)), 0.075)
        }

        // Far leg, wheels, frame, near leg, then the rider's body on top.
        leg(0.5, shade(shorts.mixed(with: Tone(0), 0.35)), shade(skin.mixed(with: Tone(0x5A3526), 0.45)))
        for (index, wheel) in [rear, front].enumerated() {
            c.stroke(GameArt.ellipse(wheel, radius * 2 - 0.05, radius * 2 - 0.05), with: .color(shade(tire)), lineWidth: tireWidth)
            c.stroke(GameArt.ellipse(wheel, radius * 2 - 0.13, radius * 2 - 0.13), with: .color(shade(frame.mixed(with: Tone(0xFFFFFF), 0.5)).opacity(0.8)), lineWidth: 0.02)
            let turn = rolled / radius + Double(index)
            for spoke in 0..<6 {
                let a = turn + Double(spoke) * .pi / 3
                GameArt.line(c, [wheel, p(wheel.x + cos(a) * (radius - 0.06), wheel.y + sin(a) * (radius - 0.06))], shade(Tone(0xC8D0DC)).opacity(0.55), 0.012)
            }
            GameArt.disc(c, wheel, 0.035, shade(Tone(0xC8D0DC)))
        }
        let tube = shade(frame), dark = shade(frame.mixed(with: Tone(0), 0.25))
        GameArt.line(c, [rear, bracket], dark, 0.035)
        GameArt.line(c, [rear, p(-0.16, -0.84)], dark, 0.03)
        GameArt.line(c, [bracket, seat], tube, 0.05)
        GameArt.line(c, [p(-0.15, -0.82), p(0.35, -0.84)], tube, 0.05)
        GameArt.line(c, [bracket, p(0.37, -0.78)], tube, 0.06)
        GameArt.line(c, [head, p(0.4, -0.74), front], dark, 0.04)
        GameArt.line(c, [p(-0.3, -1.0), p(-0.1, -0.98)], shade(tire), 0.06)
        GameArt.line(c, [head, p(0.5, -0.99), p(0.55, -0.9), p(0.47, -0.83)], shade(tire), 0.035)
        GameArt.disc(c, bracket, 0.07, shade(Tone(0x5B6373)))
        leg(0, shade(shorts), shade(skin))

        // Far arm, torso with a lighter back, near arm.
        let elbowFar = GameArt.joint(shoulder, hand, 0.3, 0.3, bend: 1)
        GameArt.line(c, [shoulder, elbowFar, hand], shade(skin.mixed(with: Tone(0x5A3526), 0.4)), 0.07)
        let belly = p(0.5 * (hip.x + shoulder.x) + 0.12, 0.5 * (hip.y + shoulder.y) + 0.12)
        let back = Path { path in
            path.move(to: p(hip.x - 0.1, hip.y + 0.05))
            path.addQuadCurve(to: p(shoulder.x - 0.03, shoulder.y - 0.1), control: p(hip.x + 0.02, shoulder.y - 0.02))
            path.addQuadCurve(to: p(shoulder.x + 0.08, shoulder.y + 0.08), control: p(shoulder.x + 0.11, shoulder.y - 0.08))
            path.addQuadCurve(to: p(hip.x + 0.12, hip.y + 0.04), control: belly)
            path.closeSubpath()
        }
        c.fill(back, with: silhouette == nil
               ? .linearGradient(Gradient(colors: [jersey.mixed(with: Tone(0xFFFFFF), 0.18).color, jersey.color, jerseyShade.color]),
                                 startPoint: p(0, shoulder.y - 0.1), endPoint: p(0.05, hip.y + 0.05))
               : .color(shade(jersey)))
        let elbow = GameArt.joint(shoulder, hand, 0.31, 0.3, bend: 1)
        GameArt.line(c, [shoulder, p(shoulder.x + (elbow.x - shoulder.x) * 0.55, shoulder.y + (elbow.y - shoulder.y) * 0.55)], shade(jerseyShade), 0.105)
        GameArt.line(c, [elbow, hand], shade(skin), 0.07)
        GameArt.line(c, [p(shoulder.x + (elbow.x - shoulder.x) * 0.6, shoulder.y + (elbow.y - shoulder.y) * 0.6), elbow], shade(skin), 0.08)
        GameArt.disc(c, hand, 0.045, shade(tire))

        // Head and helmet.
        let face = p(shoulder.x + 0.13, shoulder.y - 0.2)
        GameArt.line(c, [p(shoulder.x + 0.02, shoulder.y - 0.04), face], shade(skin), 0.09)
        c.fill(GameArt.ellipse(face, 0.21, 0.24), with: .color(shade(skin)))
        let shell = Path { path in
            path.move(to: p(face.x - 0.21, face.y - 0.03))
            path.addQuadCurve(to: p(face.x + 0.02, face.y - 0.2), control: p(face.x - 0.17, face.y - 0.2))
            path.addQuadCurve(to: p(face.x + 0.16, face.y - 0.05), control: p(face.x + 0.15, face.y - 0.18))
            path.addQuadCurve(to: p(face.x - 0.21, face.y - 0.03), control: p(face.x - 0.02, face.y - 0.02))
            path.closeSubpath()
        }
        c.fill(shell, with: .color(shade(helmet)))
        GameArt.line(c, [p(face.x - 0.12, face.y - 0.11), p(face.x + 0.07, face.y - 0.13)], shade(jersey), 0.03)
        GameArt.line(c, [p(face.x + 0.04, face.y + 0.0), p(face.x + 0.12, face.y - 0.01)], shade(tire), 0.05)
    }
}
