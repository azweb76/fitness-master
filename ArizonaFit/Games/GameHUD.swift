import SwiftUI

/// Live watts, the target, and the few numbers that matter in this game.
struct GameHUD: View {
    @ObservedObject var frame: GameFrame
    let heartRate: LiveHeartRate?
    let isRunning: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let game = frame.game
        let isShort = verticalSizeClass == .compact
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceXS) {
                Text("\(Int(frame.watts.rounded()))")
                    .font(.system(size: isShort ? 52 : 76, weight: .black, design: .rounded))
                    .monospacedDigit()
                Text("W").font(.title.weight(.heavy))
                if let heartRate { GameHeartRate(heartRate: heartRate) }
            }
            if isRunning {
                PowerBar(watts: frame.watts, target: game.targetWatts, tolerance: tolerance(game), limit: game.steadyWatts * 2.6)
                    .frame(maxWidth: isShort ? 320 : .infinity)
                stats(game)
                if let banner = banner(game) {
                    Text(banner.text)
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(banner.isUrgent ? Color.white : .black)
                        .padding(.horizontal, DesignTokens.spaceMD)
                        .padding(.vertical, DesignTokens.spaceXS)
                        .background(banner.isUrgent ? Color.red : .yellow, in: Capsule())
                        .frame(maxWidth: .infinity)
                }
            }
        }
        // Full width before a game starts too, so the shading behind the numbers reaches both edges.
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.top, DesignTokens.spaceXS)
        .padding(.bottom, DesignTokens.spaceXL)
        .background(alignment: .top) {
            // Stays dark behind every number, so white text reads over snow, sunsets and the moon.
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.42), location: 0.8),
                                   .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
        .accessibilityElement(children: .combine)
    }

    /// The rocket and the expedition's lanterns need a level, not just enough: this much either side counts.
    private func tolerance(_ game: any PowerGame) -> Double? {
        if let trip = game as? ExpeditionGame, trip.challenge?.kind == .lanterns { return ExpeditionGame.Challenge.tolerance * game.steadyWatts }
        return game is RocketLaunchGame ? RocketLaunchGame.tolerance * game.steadyWatts : nil
    }

    // MARK: Numbers

    @ViewBuilder
    private func stats(_ game: any PowerGame) -> some View {
        HStack(spacing: DesignTokens.spaceMD) {
            switch game {
            case let game as ExpeditionGame:
                stat("Distance", metres(game.distance))
                stat("To go", metres(max(game.course.length - game.distance, 0)))
                if game.machine == .rower { stat("Water", current(game.grade)) } else { stat("Slope", "\(Int((game.grade * 100).rounded()))%") }
                stat("Relics", "\(game.relics)/\(game.challenges.count)")
                Spacer(minLength: 0)
            case let game as GapJumperGame:
                Hearts(count: game.lives, of: GapJumperGame.startingLives)
                stat("Points", "\(game.points)")
                stat("Edge", "\(Int(game.distanceToEdge.rounded())) m")
                stat("Left", ActiveWorkoutView.clock(max(game.timeLimit - game.elapsed, 0)))
            case let game as HillClimbGame:
                stat("Slope", "\(Int((game.grade * 100).rounded()))%")
                stat("Time", ActiveWorkoutView.clock(game.elapsed))
                if let ghost = game.ghostDistance {
                    let lead = Int((game.distance - ghost).rounded())
                    stat("Ghost", lead >= 0 ? "+\(lead) m" : "−\(-lead) m")
                }
                Spacer(minLength: 0)
                CourseProfile(course: game.course, progress: game.progress).frame(width: 110, height: 34)
            case let game as RocketLaunchGame:
                stat("Altitude", String(localized: "\(Int(game.altitudeKilometers)) km"))
                if game.combo > 1 { stat("In a row", "\(game.combo)") }
                Spacer(minLength: 0)
                FuelGauge(fuel: game.fuel)
            case let game as ZombieChaseGame:
                Hearts(count: game.hearts, of: ZombieChaseGame.startingHearts)
                stat("Gap", "\(Int(max(game.gap, 0).rounded())) m")
                stat("Sunrise", ActiveWorkoutView.clock(max(game.timeLimit - game.elapsed, 0)))
            case let game as LongshipGame:
                stat("Place", GamePlace.text(game.place))
                stat("To go", "\(Int(max(game.raceDistance - game.distance, 0).rounded())) m")
                stat("Strokes", "\(Int(game.strokeRate.rounded()))")
                if game.isInRhythm { Image(systemName: "metronome.fill").foregroundStyle(.green).accessibilityLabel("In rhythm") }
            case let game as SlalomGame:
                stat("Points", "\(game.points)")
                stat("Multiplier", "×\(game.multiplier)")
                stat("Left", ActiveWorkoutView.clock(max(game.timeLimit - game.elapsed, 0)))
            default:
                EmptyView()
            }
        }
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption.weight(.semibold)).opacity(0.85)
            Text(value).font(.title3.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    // MARK: Banners

    private func banner(_ game: any PowerGame) -> (text: String, isUrgent: Bool)? {
        let target = Int(game.targetWatts.rounded())
        switch game {
        case let game as ExpeditionGame:
            return trip(game, target: target)
        case let game as GapJumperGame:
            guard game.motion == .riding, game.building.isBigJump, !game.isFastEnough else { return nil }
            return (String(localized: "Big jump: \(target) W"), true)
        case let game as HillClimbGame:
            return game.grade >= 0.09 ? (String(localized: "Kicker: \(target) W"), true) : nil
        case let game as RocketLaunchGame:
            if game.fuel < 0.25 { return (String(localized: "Low fuel"), true) }
            guard let ring = game.nextRing, ring.effort >= 1.6, ring.time - game.elapsed < 6 else { return nil }
            return (String(localized: "Sprint ring: \(target) W"), false)
        case let game as ZombieChaseGame:
            if let sprinter = game.sprinter {
                if sprinter.isShaken { return (String(localized: "Shook it off!"), false) }
                let seconds = Int(sprinter.secondsLeft.rounded(.up))
                return sprinter.isChasing ? (String(localized: "Sprint! \(target) W for \(seconds) s"), true) : (String(localized: "Sprinter coming!"), true)
            }
            return game.gap < 14 ? (String(localized: "They’re close!"), true) : nil
        default:
            return nil
        }
    }
}

private extension GameHUD {
    /// Short enough to sit beside three other numbers on the longest levels.
    func metres(_ distance: Double) -> String {
        let metres = Int(distance.rounded())
        return metres < 10_000 ? String(localized: "\(metres) m") : String(localized: "\((distance / 1000).formatted(.number.precision(.fractionLength(1)))) km")
    }

    func current(_ grade: Double) -> String {
        if grade > 0.012 { return String(localized: "Against") }
        return grade < -0.012 ? String(localized: "With you") : String(localized: "Calm")
    }

    /// What's next on an expedition, then how it's going.
    func trip(_ game: ExpeditionGame, target: Int) -> (text: String, isUrgent: Bool)? {
        if game.stumble > 0 { return (String(localized: "Caught! Keep going"), true) }
        guard let challenge = game.challenge else { return nil }
        let isActive = challenge.state == .active
        switch challenge.kind {
        case .sprint:
            return (isActive ? String(localized: "Sprint! \(min(challenge.litCount, ExpeditionGame.Challenge.needed)) of \(ExpeditionGame.Challenge.needed) flags") : String(localized: "Sprint ahead: \(target) W"), true)
        case .lanterns:
            return (isActive ? String(localized: "Hold \(target) W: \(min(challenge.litCount, ExpeditionGame.Challenge.needed)) of \(ExpeditionGame.Challenge.needed) lanterns") : String(localized: "Lanterns ahead: hold \(target) W"), false)
        case .chase:
            let metres = Int(max(challenge.end - game.distance, 0).rounded(.up))
            return (isActive ? String(localized: "Outrun it! \(target) W for \(metres) m") : "\(game.level.chaser)!", true)
        }
    }
}

/// Fills with your watts. The line is the target, and the bar turns green when you're there.
private struct PowerBar: View {
    let watts: Double
    let target: Double
    let tolerance: Double?
    let limit: Double

    private var isOnTarget: Bool {
        if let tolerance { return abs(watts - target) <= tolerance }
        return watts >= target
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let goal = width * min(target / limit, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.black.opacity(0.35)).frame(height: 12)
                    if let tolerance {
                        Capsule().fill(.white.opacity(0.35))
                            .frame(width: width * 2 * tolerance / limit, height: 12)
                            .offset(x: max(goal - width * tolerance / limit, 0))
                    }
                    Capsule().fill(isOnTarget ? Color.green : .orange)
                        .frame(width: max(width * min(watts / limit, 1), 0), height: 12)
                    Rectangle().fill(.white).frame(width: 3, height: 20).offset(x: min(goal, width - 3))
                }
            }
            .frame(height: 20)
            Text("Target \(Int(target.rounded())) W").font(.subheadline.weight(.bold)).monospacedDigit()
        }
    }
}

private struct Hearts: View {
    let count: Int
    let of: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<of, id: \.self) { index in
                Image(systemName: index < count ? "heart.fill" : "heart").foregroundStyle(index < count ? Color.red : .white.opacity(0.6))
            }
        }
        .font(.title3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) lives left")
    }
}

private struct FuelGauge: View {
    let fuel: Double

    var body: some View {
        HStack(spacing: DesignTokens.spaceXXS) {
            Image(systemName: "fuelpump.fill")
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.35))
                Capsule().fill(fuel < 0.25 ? Color.red : .cyan).frame(width: 90 * min(max(fuel, 0), 1))
            }
            .frame(width: 90, height: 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fuel \(Int((fuel * 100).rounded())) percent")
    }
}

private struct GameHeartRate: View {
    @ObservedObject var heartRate: LiveHeartRate

    var body: some View {
        if heartRate.isRunning, let bpm = heartRate.bpm {
            Label("\(Int(bpm.rounded()))", systemImage: "heart.fill")
                .font(.title2.weight(.heavy))
                .monospacedDigit()
                .padding(.leading, DesignTokens.spaceMD)
        }
    }
}
