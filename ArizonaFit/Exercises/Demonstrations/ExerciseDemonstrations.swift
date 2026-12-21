import Foundation

/// Original, schematic exercise illustrations rendered locally from normalized keyframes.
struct ExerciseDemonstration: Sendable {
    struct Point: Equatable, Sendable {
        let x: Double
        let y: Double

        fileprivate func interpolated(to other: Self, progress: Double) -> Self {
            Self(x: x + (other.x - x) * progress, y: y + (other.y - y) * progress)
        }
    }

    struct Segment: Equatable, Sendable {
        let start: Point
        let end: Point
        let isRear: Bool
        let isCable: Bool

        fileprivate func interpolated(to other: Self, progress: Double) -> Self {
            Self(start: start.interpolated(to: other.start, progress: progress),
                 end: end.interpolated(to: other.end, progress: progress), isRear: isRear, isCable: isCable)
        }
    }

    struct Pose: Equatable, Sendable {
        let head: Point
        let segments: [Segment]
        let supports: [Segment]
        let joints: [Point]

        fileprivate func interpolated(to other: Self, progress: Double) -> Self {
            Self(head: head.interpolated(to: other.head, progress: progress),
                 segments: zip(segments, other.segments).map { $0.interpolated(to: $1, progress: progress) },
                 supports: zip(supports, other.supports).map { $0.interpolated(to: $1, progress: progress) },
                 joints: zip(joints, other.joints).map { $0.interpolated(to: $1, progress: progress) })
        }
    }

    struct Angle: Identifiable, Sendable {
        let id: String
        let title: String
        let frames: [Pose]
        let duration: Double
        let cues: [Int: String]
        let continuous: Bool

        var secondsPerFrame: Double { duration / Double(frames.count) }

        func holdDuration(at index: Int) -> Double {
            guard !continuous, cues[index] != nil else { return 0 }
            return min(0.25, secondsPerFrame * 0.25)
        }

        func frameIndex(at elapsed: Double) -> Int {
            guard duration > 0, elapsed > 0, elapsed.isFinite else { return 0 }
            return min(Int(cycleTime(at: elapsed) / secondsPerFrame), frames.count - 1)
        }

        func cue(at index: Int) -> String? {
            cues.keys.filter { $0 <= index }.max().flatMap { cues[$0] }
        }

        func pose(at elapsed: Double) -> Pose {
            guard duration > 0, elapsed > 0, elapsed.isFinite else { return frames[0] }
            let index = frameIndex(at: elapsed)
            let hold = holdDuration(at: index)
            let localTime = cycleTime(at: elapsed) - Double(index) * secondsPerFrame
            guard localTime > hold else { return frames[index] }
            let fraction = min((localTime - hold) / (secondsPerFrame - hold), 1)
            let progress = continuous ? fraction : fraction * fraction * (3 - 2 * fraction)
            let next = (index + 1) % frames.count
            return frames[index].interpolated(to: frames[next], progress: progress)
        }

        private func cycleTime(at elapsed: Double) -> Double {
            elapsed.truncatingRemainder(dividingBy: duration)
        }
    }

    let angles: [Angle]
    let breathing: String?

    static func demo(for exerciseID: String) -> Self? { catalog[exerciseID] }
}

private extension ExerciseDemonstration {
    typealias XY = (Double, Double)
    typealias Edge = (XY, XY)

    static let floor: [Edge] = [((8, 88), (92, 88))]
    static let sideTitle = "Side view"

    static func point(_ position: XY) -> Point {
        Point(x: position.0 / 100, y: position.1 / 100)
    }

    static func line(_ start: XY, _ end: XY, rear: Bool = false, cable: Bool = false) -> Segment {
        Segment(start: point(start), end: point(end), isRear: rear, isCable: cable)
    }

    /// Each arm specifies elbow and wrist. Each leg specifies knee, ankle and toe.
    /// Front views use separate shoulder and hip positions for the far limbs.
    static func pose(_ head: XY, _ shoulder: XY, _ hip: XY,
                     arm: (XY, XY), leg: (XY, XY, XY),
                     farArm: (XY, XY), farLeg: (XY, XY, XY),
                     farShoulder: XY? = nil, farHip: XY? = nil,
                     gear: [Edge] = [], cables: [Edge] = []) -> Pose {
        let backShoulder = farShoulder ?? shoulder
        let backHip = farHip ?? hip
        let torso = farShoulder == nil ? [line(shoulder, hip)] : [
            line(shoulder, backShoulder), line(backShoulder, backHip),
            line(backHip, hip), line(hip, shoulder)
        ]
        let neck: XY = ((shoulder.0 + backShoulder.0) / 2, (shoulder.1 + backShoulder.1) / 2)
        let segments = [
            line(backShoulder, farArm.0, rear: true), line(farArm.0, farArm.1, rear: true),
            line(backHip, farLeg.0, rear: true), line(farLeg.0, farLeg.1, rear: true),
            line(farLeg.1, farLeg.2, rear: true)
        ] + torso + [
            line(head, neck), line(shoulder, arm.0), line(arm.0, arm.1),
            line(hip, leg.0), line(leg.0, leg.1), line(leg.1, leg.2)
        ]
        return Pose(head: point(head), segments: segments,
                    supports: (floor + gear).map { line($0.0, $0.1) } + cables.map { line($0.0, $0.1, cable: true) },
                    joints: [shoulder, arm.0, hip, leg.0, leg.1].map(point))
    }

    static func angle(_ frames: [Pose], duration: Double = 3,
                      id: String = "side", title: String = sideTitle,
                      cues: [Int: String] = [:], continuous: Bool = false) -> Angle {
        Angle(id: id, title: title, frames: frames, duration: frames.count == 1 ? 0 : duration,
              cues: cues, continuous: continuous)
    }

    static func demo(_ first: Angle, _ second: Angle? = nil, breathing: String? = nil) -> Self {
        Self(angles: [first] + (second.map { [$0] } ?? []), breathing: breathing)
    }

    static func dumbbell(at hand: XY, vertical: Bool = false) -> [Edge] {
        let (x, y) = hand
        if vertical {
            return [((x, y - 5), (x, y + 5)), ((x - 3, y - 5), (x + 3, y - 5)),
                    ((x - 3, y + 5), (x + 3, y + 5))]
        }
        return [((x - 5, y), (x + 5, y)), ((x - 5, y - 3), (x - 5, y + 3)),
                ((x + 5, y - 3), (x + 5, y + 3))]
    }

    static func barbell(at hand: XY, halfWidth: Double = 22) -> [Edge] {
        let (x, y) = hand
        return [((x - halfWidth, y), (x + halfWidth, y)),
                ((x - halfWidth + 3, y - 6), (x - halfWidth + 3, y + 6)),
                ((x + halfWidth - 3, y - 6), (x + halfWidth - 3, y + 6))]
    }

    static func bench(from left: Double, to right: Double, top: Double) -> [Edge] {
        [((left, top), (right, top)), ((left, top + 3), (right, top + 3)),
         ((left, top), (left, top + 3)), ((right, top), (right, top + 3)),
         ((left + 4, top + 3), (left + 4, 88)), ((right - 4, top + 3), (right - 4, 88))]
    }
}

private extension ExerciseDemonstration {
    static let catalog: [String: Self] = [
        "air-squat": demo(squat(.bodyweight), frontSquat),
        "goblet-squat": demo(squat(.goblet), breathing: "Inhale as you lower. Exhale as you stand."),
        "barbell-back-squat": demo(squat(.barbell)),
        "push-up": demo(pushUp(incline: false)),
        "incline-push-up": demo(pushUp(incline: true)),
        "plank": demo(plank),
        "side-plank": demo(sidePlank, breathing: "Breathe steadily while holding your position."),
        "glute-bridge": demo(bridge),
        "reverse-lunge": demo(lunge(weighted: false), frontLunge, breathing: "Inhale as you lower. Exhale as you return to standing."),
        "db-split-squat": demo(lunge(weighted: true), breathing: "Inhale as you lower. Exhale as you rise."),
        "db-rdl": demo(hinge(barbell: false), breathing: "Inhale as you hinge back. Exhale as you stand."),
        "barbell-deadlift": demo(hinge(barbell: true)),
        "db-row": demo(dumbbellRow, breathing: "Exhale as you pull. Inhale as you lower the weight."),
        "db-floor-press": demo(chestPress(onBench: false), breathing: "Inhale as you lower. Exhale as you press."),
        "barbell-bench-press": demo(chestPress(onBench: true)),
        "db-shoulder-press": demo(overheadPress),
        "lat-pulldown": demo(pulldown, sidePulldown, breathing: "Exhale as you pull down. Inhale as you let the bar rise."),
        "seated-cable-row": demo(cableRow, breathing: "Exhale as you pull. Inhale as your arms extend."),
        "leg-press": demo(legPress, breathing: "Inhale as your knees bend. Exhale as you press the platform away."),
        "dead-bug": demo(deadBug),
        "jumping-jacks": demo(jumpingJacks, breathing: "Keep breathing rhythmically as you move."),
        "worlds-greatest-stretch": demo(lungeRotation, breathing: "Exhale as you turn your chest open. Inhale as you return."),
        "hip-flexor-stretch": demo(hipFlexorStretch, breathing: "Take slow, steady breaths while you hold the stretch."),
        "cat-cow": demo(catCow),
        "brisk-walk": demo(gait(running: false), breathing: "Breathe naturally and keep an even rhythm."),
        "easy-run": demo(gait(running: true)),
        "run-walk-12min": demo(gait(running: true, id: "run", title: "Running"),
                              gait(running: false, id: "walk", title: "Walking"))
    ]

    enum SquatLoad { case bodyweight, goblet, barbell }

    static func squat(_ load: SquatLoad) -> Angle {
        func frame(head: XY, shoulder: XY, hip: XY, knee: XY, backKnee: XY) -> Pose {
            let arm: (XY, XY)
            let farArm: (XY, XY)
            let gear: [Edge]
            switch load {
            case .bodyweight:
                arm = ((shoulder.0 + 13, shoulder.1 + 3), (shoulder.0 + 25, shoulder.1 + 2))
                farArm = ((arm.0.0 - 2, arm.0.1 + 3), (arm.1.0 - 2, arm.1.1 + 3))
                gear = []
            case .goblet:
                arm = ((shoulder.0 + 2, shoulder.1 + 15), (shoulder.0 + 9, shoulder.1 + 4))
                farArm = ((arm.0.0 + 2, arm.0.1 + 2), arm.1)
                gear = dumbbell(at: arm.1, vertical: true)
            case .barbell:
                let bar: XY = (shoulder.0 - 2, shoulder.1 - 3)
                arm = ((shoulder.0 - 11, shoulder.1 + 6), (bar.0 - 4, bar.1))
                farArm = ((shoulder.0 - 5, shoulder.1 + 5), (bar.0 + 3, bar.1))
                gear = barbell(at: bar, halfWidth: 9)
            }
            return pose(head, shoulder, hip, arm: arm, leg: (knee, (52, 84), (61, 87)),
                        farArm: farArm, farLeg: (backKnee, (47, 84), (56, 87)), gear: gear)
        }
        return angle([
            frame(head: (52, 17), shoulder: (49, 28), hip: (49, 47), knee: (52, 66), backKnee: (48, 66)),
            frame(head: (55, 22), shoulder: (50, 33), hip: (42, 51), knee: (58, 66), backKnee: (54, 66)),
            frame(head: (53, 34), shoulder: (48, 45), hip: (35, 62), knee: (59, 63), backKnee: (56, 63)),
            frame(head: (55, 22), shoulder: (50, 33), hip: (42, 51), knee: (58, 66), backKnee: (54, 66))
        ], cues: [0: "Stand tall with your feet planted.", 2: "Keep your heels down as you lower."])
    }

    static let frontSquat = angle([
        pose((50, 17), (42, 28), (44, 47), arm: ((39, 40), (43, 46)), leg: ((41, 65), (39, 84), (35, 87)),
             farArm: ((61, 40), (57, 46)), farLeg: ((59, 65), (61, 84), (65, 87)), farShoulder: (58, 28), farHip: (56, 47)),
        pose((50, 34), (42, 44), (44, 63), arm: ((39, 50), (44, 51)), leg: ((39, 67), (39, 84), (35, 87)),
             farArm: ((61, 50), (56, 51)), farLeg: ((61, 67), (61, 84), (65, 87)), farShoulder: (58, 44), farHip: (56, 63))
    ], id: "front", title: "Front view",
       cues: [0: "Set both feet firmly.", 1: "Let your knees follow the direction of your toes."])

    static func pushUp(incline: Bool) -> Angle {
        let wrist: XY = incline ? (70, 61) : (70, 86)
        let gear = incline ? bench(from: 64, to: 91, top: 62) : []
        func frame(shoulder: XY, elbow: XY) -> Pose {
            let ankle: XY = (19, 83)
            func bodyPoint(at x: Double) -> XY {
                (x, shoulder.1 + (x - shoulder.0) * (ankle.1 - shoulder.1) / (ankle.0 - shoulder.0))
            }
            return pose(bodyPoint(at: shoulder.0 + 10), shoulder, bodyPoint(at: 48),
                        arm: (elbow, wrist), leg: (bodyPoint(at: 33), ankle, (22, 87)),
                        farArm: ((elbow.0 - 2, elbow.1 - 1), (67, wrist.1)),
                        farLeg: (bodyPoint(at: 31), bodyPoint(at: 16), (19, 87)), gear: gear)
        }
        let high = frame(shoulder: incline ? (69, 39) : (69, 61), elbow: (69, wrist.1 - 11))
        let low = frame(shoulder: incline ? (75, 55) : (72, 75), elbow: (62, wrist.1 - 9))
        return angle([high, low], duration: 2.8,
                     cues: [0: "Keep your shoulders, hips, and ankles in one line.", 1: "Lower your chest with elbows angled back."])
    }

    static let plank = angle([
        pose((76, 67), (66, 70), (46, 75), arm: ((66, 86), (81, 86)), leg: ((32, 79), (18, 83), (21, 87)),
             farArm: ((63, 85), (77, 85)), farLeg: ((29, 79), (15, 83), (18, 87)))
    ], cues: [0: "Stack your elbows under your shoulders."])

    static let sidePlank = angle([
        pose((30, 53), (36, 65), (55, 73), arm: ((36, 86), (23, 86)), leg: ((69, 78), (82, 84), (82, 87)),
             farArm: ((40, 62), (53, 69)), farLeg: ((69, 75), (82, 81), (82, 84)), farShoulder: (37, 56), farHip: (55, 68))
    ], id: "front", title: "Front view",
       cues: [0: "Stack your hips and keep your supporting elbow under your shoulder."])

    static let bridge = angle([
        pose((25, 82), (34, 84), (57, 84), arm: ((45, 86), (54, 86)), leg: ((64, 65), (76, 84), (84, 87)),
             farArm: ((43, 83), (52, 84)), farLeg: ((61, 66), (73, 83), (81, 86))),
        pose((25, 82), (34, 84), (56, 66), arm: ((45, 86), (54, 86)), leg: ((68, 61), (76, 84), (84, 87)),
             farArm: ((43, 83), (52, 84)), farLeg: ((65, 61), (73, 83), (81, 86)))
    ], duration: 3.5, cues: [0: "Keep both feet flat.", 1: "Lift your hips and squeeze your glutes."])

    static func lunge(weighted: Bool) -> Angle {
        func frame(_ head: XY, _ shoulder: XY, _ hip: XY, _ knee: XY,
                   _ rear: (XY, XY, XY)) -> Pose {
            let hand: XY = (shoulder.0 + 2, shoulder.1 + 23)
            let backHand: XY = (shoulder.0 - 3, shoulder.1 + 22)
            return pose(head, shoulder, hip, arm: ((shoulder.0 - 1, shoulder.1 + 12), hand),
                        leg: (knee, (62, 84), (71, 87)), farArm: ((shoulder.0 - 5, shoulder.1 + 11), backHand),
                        farLeg: rear, gear: weighted ? dumbbell(at: hand) + dumbbell(at: backHand) : [])
        }
        let standing = frame((62, 17), (60, 28), (59, 47), (62, 65), ((57, 65), (56, 84), (64, 87)))
        let split = frame((57, 18), (54, 29), (52, 48), (61, 65), ((42, 65), (32, 82), (35, 87)))
        let low = frame((54, 33), (51, 44), (49, 65), (62, 66), ((44, 82), (32, 82), (35, 87)))
        return angle(weighted ? [split, low] : [standing, split, low, split],
                     duration: weighted ? 3 : 4,
                     cues: weighted ? [0: "Set your feet in a staggered stance.", 1: "Lower straight down."]
                         : [0: "Stand tall before stepping back.", 2: "Lower with your front foot planted.", 3: "Push through your front foot to stand."])
    }

    static let frontLunge: Angle = {
        func frame(_ height: Double, frontKnee: XY, backKnee: XY, backAnkle: XY) -> Pose {
            pose((50, 17 + height), (43, 28 + height), (46, 47 + height),
                 arm: ((40, 40 + height), (39, 52 + height)),
                 leg: (frontKnee, (43, 84), (40, 87)),
                 farArm: ((60, 40 + height), (61, 52 + height)),
                 farLeg: (backKnee, backAnkle, (backAnkle.0 + 3, backAnkle.1 + 3)),
                 farShoulder: (57, 28 + height), farHip: (54, 47 + height))
        }
        let standing = frame(0, frontKnee: (44, 65), backKnee: (56, 65), backAnkle: (57, 84))
        let split = frame(2, frontKnee: (44, 66), backKnee: (55, 63), backAnkle: (56, 75))
        let lowered = frame(15, frontKnee: (44, 69), backKnee: (55, 78), backAnkle: (56, 75))
        return angle([standing, split, lowered, split], duration: 4, id: "front", title: "Front view",
                     cues: [0: "Start with your feet about hip-width apart.", 2: "Keep your front knee in line with your toes.",
                            3: "Bring your back foot forward to stand."])
    }()

    static func hinge(barbell useBar: Bool) -> Angle {
        func frame(_ head: XY, _ shoulder: XY, _ hip: XY, _ knee: XY, _ hand: XY) -> Pose {
            let backHand: XY = (hand.0 - 3, hand.1 - 2)
            return pose(head, shoulder, hip,
                        arm: (((shoulder.0 + hand.0) / 2, (shoulder.1 + hand.1) / 2), hand),
                        leg: (knee, (50, 84), (60, 87)),
                        farArm: (((shoulder.0 + backHand.0) / 2, (shoulder.1 + backHand.1) / 2), backHand),
                        farLeg: ((knee.0 - 3, knee.1), (46, 84), (55, 87)),
                        gear: useBar ? barbell(at: hand, halfWidth: 9) : dumbbell(at: hand) + dumbbell(at: backHand))
        }
        let upright = frame((54, 17), (51, 28), (49, 49), (51, 66), (56, 53))
        let mid = frame((62, 24), (54, 34), (40, 49), (51, 65), (56, 61))
        let low = useBar ? frame((64, 35), (55, 45), (36, 57), (54, 67), (56, 81))
                         : frame((68, 38), (56, 44), (32, 52), (48, 67), (55, 69))
        return angle(useBar ? [low, mid, upright, mid] : [upright, mid, low, mid],
                     cues: useBar ? [0: "Set the bar close to your shins.", 2: "Stand tall with the bar close."]
                         : [0: "Start with soft knees.", 2: "Hinge at your hips and keep the weights close."])
    }

    static let dumbbellRow: Angle = {
        func frame(_ elbow: XY, _ hand: XY) -> Pose {
            pose((68, 40), (57, 48), (34, 53), arm: (elbow, hand),
                 leg: ((30, 67), (21, 84), (29, 87)), farArm: ((64, 56), (71, 63)),
                 farLeg: ((43, 67), (40, 84), (48, 87)),
                 gear: bench(from: 66, to: 91, top: 64) + dumbbell(at: hand))
        }
        return angle([frame((56, 60), (55, 72)), frame((42, 45), (47, 55))],
                     cues: [0: "Brace your supporting hand.", 1: "Draw your elbow back toward your hip."])
    }()

    static func chestPress(onBench: Bool) -> Angle {
        let shoulderY: Double = onBench ? 63 : 80
        let hipY: Double = onBench ? 64 : 83
        let surface = onBench ? bench(from: 18, to: 62, top: 68) : []
        func frame(_ elbow: XY, _ hand: XY) -> Pose {
            let backElbow: XY = (elbow.0 - 3, elbow.1 - 2)
            let backHand: XY = (hand.0 - 3, hand.1)
            let weight = onBench ? barbell(at: hand, halfWidth: 9) : dumbbell(at: hand) + dumbbell(at: backHand)
            return pose((24, shoulderY + 1), (34, shoulderY), (55, hipY),
                        arm: (elbow, hand), leg: ((68, hipY - (onBench ? 1 : 16)), (74, 84), (82, 87)),
                        farArm: (backElbow, backHand), farLeg: ((65, hipY - (onBench ? 2 : 17)), (71, 83), (79, 86)),
                        gear: surface + weight)
        }
        return angle([frame((34, shoulderY - 11), (34, shoulderY - 23)),
                      frame((46, shoulderY + 6), (46, shoulderY - 4))],
                     cues: [0: "Keep your wrists over your elbows.", 1: "Lower the weight under control."])
    }

    static let overheadPress: Angle = {
        func frame(_ elbow: XY, _ hand: XY) -> Pose {
            let otherHand: XY = (100 - hand.0, hand.1)
            return pose((50, 24), (42, 33), (45, 51), arm: (elbow, hand),
                        leg: ((43, 68), (41, 84), (38, 87)),
                        farArm: ((100 - elbow.0, elbow.1), otherHand), farLeg: ((57, 68), (59, 84), (62, 87)),
                        farShoulder: (58, 33), farHip: (55, 51),
                        gear: dumbbell(at: hand) + dumbbell(at: otherHand))
        }
        return angle([frame((32, 39), (31, 28)), frame((40, 23), (40, 13))],
                     id: "front", title: "Front view",
                     cues: [0: "Start with the weights near shoulder height.", 1: "Press overhead without arching your back."])
    }()

    static let pulldown: Angle = {
        func frame(_ elbow: XY, _ hand: XY) -> Pose {
            pose((50, 32), (42, 42), (45, 61), arm: (elbow, hand),
                        leg: ((38, 66), (36, 84), (31, 87)),
                        farArm: ((100 - elbow.0, elbow.1), (100 - hand.0, hand.1)), farLeg: ((62, 66), (64, 84), (69, 87)),
                        farShoulder: (58, 42), farHip: (55, 61),
                        gear: bench(from: 40, to: 60, top: 64)
                            + [((19, 88), (19, 7)), ((81, 88), (81, 7)), ((19, 7), (81, 7)),
                               ((35, 62), (43, 62)), ((57, 62), (65, 62)), ((31, hand.1), (69, hand.1))],
                        cables: [((50, 7), (50, hand.1))])
        }
        return angle([frame((34, 31), (32, 17)), frame((31, 52), (32, 42))],
                     id: "front", title: "Front view",
                     cues: [0: "Hold the bar just wider than your shoulders.", 1: "Pull the bar toward your upper chest."])
    }()

    static let sidePulldown: Angle = {
        func frame(_ elbow: XY, _ hand: XY) -> Pose {
            pose((53, 31), (50, 42), (48, 62), arm: (elbow, hand), leg: ((65, 64), (65, 84), (73, 87)),
                 farArm: ((elbow.0 - 3, elbow.1 + 1), (hand.0 - 2, hand.1)),
                 farLeg: ((62, 65), (61, 83), (68, 86)),
                 gear: bench(from: 34, to: 56, top: 65)
                    + [((78, 88), (78, 9)), ((59, 9), (78, 9)), ((57, 61), (70, 61)),
                       ((hand.0 - 4, hand.1), (hand.0 + 4, hand.1))],
                 cables: [((59, 9), hand)])
        }
        return angle([frame((54, 28), (59, 17)), frame((49, 55), (60, 43))],
                     cues: [0: "Sit tall with your thighs below the pad.", 1: "Drive your elbows down while keeping your torso steady."])
    }()

    static let cableRow: Angle = {
        func frame(_ elbow: XY, _ hand: XY) -> Pose {
            pose((36, 29), (36, 40), (39, 62), arm: (elbow, hand),
                 leg: ((57, 62), (73, 71), (74, 64)), farArm: ((elbow.0 - 2, elbow.1 + 2), (hand.0 - 2, hand.1 + 1)),
                 farLeg: ((55, 64), (70, 72), (71, 65)), gear: bench(from: 26, to: 49, top: 66)
                    + [((78, 54), (78, 88)), ((86, 54), (86, 88)), ((78, 54), (86, 54)),
                       ((70, 76), (77, 63)), ((73, 76), (80, 63)), ((70, 76), (73, 76))],
                 cables: [(hand, (78, 54))])
        }
        return angle([frame((47, 48), (59, 54)), frame((30, 53), (43, 55))],
                     cues: [0: "Sit tall with your feet braced.", 1: "Pull the handle toward your ribs without leaning back."])
    }()

    static let legPress: Angle = {
        func frame(_ knee: XY, _ ankle: XY, _ toe: XY) -> Pose {
            let (x, y) = ankle
            return pose((24, 43), (32, 52), (44, 69), arm: ((38, 65), (45, 72)),
                        leg: (knee, ankle, toe), farArm: ((36, 64), (42, 71)),
                        farLeg: ((knee.0 - 3, knee.1 - 2), (x - 3, y - 1), (toe.0 - 3, toe.1 - 1)),
                        gear: [((26, 49), (41, 73)), ((41, 73), (55, 73)), ((41, 73), (41, 88)),
                               ((x - 2, y + 4), (x + 8, y - 12)), ((x + 2, y + 6), (x + 12, y - 10)),
                               ((x + 8, y - 12), (x + 12, y - 10)), ((52, 69), (88, 33)),
                               ((47, 87), (90, 87)), ((88, 33), (88, 87))])
        }
        return angle([frame((53, 55), (63, 61), (68, 53)), frame((61, 55), (79, 45), (84, 37))],
                     cues: [0: "Keep your feet flat against the platform.", 1: "Press away without locking your knees."])
    }()

    static let deadBug: Angle = {
        let arm: (XY, XY) = ((38, 71), (39, 60))
        let reach: (XY, XY) = ((26, 78), (16, 79))
        let leg: (XY, XY, XY) = ((64, 65), (78, 65), (79, 69))
        let extend: (XY, XY, XY) = ((68, 78), (82, 76), (86, 79))
        func frame(_ nearArm: (XY, XY), _ nearLeg: (XY, XY, XY),
                   _ farArm: (XY, XY), _ farLeg: (XY, XY, XY)) -> Pose {
            pose((26, 81), (37, 84), (57, 84), arm: nearArm, leg: nearLeg,
                 farArm: ((farArm.0.0 - 2, farArm.0.1 - 1), (farArm.1.0 - 2, farArm.1.1 - 1)),
                 farLeg: ((farLeg.0.0 - 3, farLeg.0.1 - 2), (farLeg.1.0 - 3, farLeg.1.1 - 2),
                          (farLeg.2.0 - 3, farLeg.2.1 - 2)))
        }
        let start = frame(arm, leg, arm, leg)
        return angle([start, frame(reach, leg, arm, extend), start, frame(arm, extend, reach, leg)], duration: 6,
                     cues: [0: "Start with your hips and knees bent.", 1: "Reach with opposite arm and leg.", 2: "Return to center.",
                            3: "Reach to the other side."])
    }()

    static let jumpingJacks: Angle = {
        func frame(_ height: Double, elbow: XY, hand: XY, knee: XY, ankle: XY) -> Pose {
            pose((50, 19 - height), (42, 31 - height), (45, 49 - height),
                 arm: (elbow, hand), leg: (knee, ankle, (ankle.0 - 3, ankle.1 + 3)),
                 farArm: ((100 - elbow.0, elbow.1), (100 - hand.0, hand.1)),
                 farLeg: ((100 - knee.0, knee.1), (100 - ankle.0, ankle.1), (103 - ankle.0, ankle.1 + 3)),
                 farShoulder: (58, 31 - height), farHip: (55, 49 - height))
        }
        let closed = frame(0, elbow: (39, 43), hand: (39, 55), knee: (46, 67), ankle: (46, 84))
        let open = frame(0, elbow: (38, 20), hand: (43, 9), knee: (38, 67), ankle: (31, 84))
        let airborne = frame(4, elbow: (30, 29), hand: (19, 29), knee: (42, 63), ankle: (39, 78))
        return angle([closed, airborne, open, airborne], duration: 1.6, id: "front", title: "Front view",
                     cues: [0: "Land softly with your knees slightly bent."], continuous: true)
    }()

    static let hipFlexorStretch = angle([
        pose((55, 35), (52, 46), (51, 67), arm: ((56, 57), (66, 63)),
             leg: ((67, 65), (69, 84), (78, 87)), farArm: ((53, 57), (63, 62)),
             farLeg: ((46, 85), (32, 84), (28, 87)))
    ], cues: [0: "Stay tall and gently shift your hips forward."])

    static let lungeRotation = angle([
        pose((73, 49), (65, 57), (46, 65), arm: ((65, 72), (65, 86)),
             leg: ((70, 68), (72, 84), (80, 87)), farArm: ((61, 72), (61, 86)),
             farLeg: ((31, 76), (19, 83), (22, 87)), farShoulder: (62, 56), farHip: (44, 65)),
        pose((63, 43), (60, 60), (46, 65), arm: ((65, 72), (65, 86)),
             leg: ((70, 68), (72, 84), (80, 87)), farArm: ((58, 40), (54, 27)),
             farLeg: ((31, 76), (19, 83), (22, 87)), farShoulder: (60, 50), farHip: (44, 65))
    ], duration: 5, cues: [0: "Plant one hand beside your front foot.", 1: "Turn your chest toward the raised hand."])

    static let catCow: Angle = {
        func frame(_ head: XY, _ shoulder: XY, _ hip: XY, spine: XY) -> Pose {
            let base = pose(head, shoulder, hip, arm: ((65, 69), (66, 86)),
                            leg: ((37, 85), (23, 85), (19, 87)), farArm: ((62, 68), (63, 85)),
                            farLeg: ((34, 84), (20, 84), (16, 86)))
            return Pose(head: base.head, segments: base.segments.filter {
                $0.start != point(shoulder) || $0.end != point(hip)
            } + [line(shoulder, spine), line(spine, hip)], supports: base.supports, joints: base.joints)
        }
        return angle([frame((75, 49), (64, 56), (37, 56), spine: (49, 62)),
                      frame((72, 62), (63, 53), (38, 55), spine: (50, 46))], duration: 5,
                     cues: [0: "Lift your chest gently as you inhale.", 1: "Round your back as you exhale."])
    }()
}

private extension ExerciseDemonstration {
    static func gait(running: Bool, id: String = "side", title: String = sideTitle) -> Angle {
        typealias Arm = (XY, XY)
        typealias Leg = (XY, XY, XY)
        let forward: Leg = running ? ((63, 64), (62, 82), (69, 85)) : ((59, 66), (70, 84), (78, 85))
        let trailing: Leg = running ? ((41, 62), (30, 59), (29, 67)) : ((44, 66), (32, 81), (38, 87))
        let support: Leg = running ? ((50, 67), (47, 84), (55, 87)) : ((51, 67), (50, 84), (58, 87))
        let swing: Leg = running ? ((60, 61), (44, 68), (47, 75)) : ((56, 66), (45, 77), (51, 84))
        let forwardArm: Arm = running ? ((52, 42), (65, 36)) : ((56, 44), (62, 48))
        let trailingArm: Arm = running ? ((41, 39), (48, 47)) : ((47, 43), (42, 52))
        let middleArm: Arm = running ? ((48, 41), (58, 45)) : ((51, 43), (52, 53))
        func frame(_ nearArm: Arm, _ nearLeg: Leg, _ farArm: Arm, _ farLeg: Leg) -> Pose {
            pose((running ? 58 : 54, 19), (running ? 54 : 51, 30), (49, 50),
                 arm: nearArm, leg: nearLeg,
                 farArm: ((farArm.0.0 - 3, farArm.0.1), (farArm.1.0 - 3, farArm.1.1)),
                 farLeg: ((farLeg.0.0 - 3, farLeg.0.1 - 1), (farLeg.1.0 - 3, farLeg.1.1 - 1), (farLeg.2.0 - 3, farLeg.2.1 - 1)))
        }
        return angle([frame(trailingArm, forward, forwardArm, trailing),
                      frame(middleArm, support, middleArm, swing),
                      frame(forwardArm, trailing, trailingArm, forward),
                      frame(middleArm, swing, middleArm, support)],
                     duration: running ? 1.05 : 1.4, id: id, title: title,
                     cues: [0: running ? "Keep your shoulders relaxed." : "Let your arms swing naturally."], continuous: true)
    }
}
