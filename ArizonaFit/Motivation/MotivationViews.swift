import SwiftUI

// MARK: - Today: Just 5 minutes

/// For low-energy days: a five-minute workout that keeps the streak going. Shown until today has a workout.
struct JustFiveCard: View {
    let streak: Int
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text("NOT FEELING IT?")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Label("Just 5 minutes", systemImage: "timer")
                .font(.headline)
            Group {
                if streak > 0 {
                    Text("Five minutes still counts and keeps your \(streak)-day streak going. Once you start, you might keep going.")
                } else {
                    Text("Five minutes still counts and starts a new streak. Once you start, you might keep going.")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            HStack {
                Button("Start 5 minutes", action: onStart)
                    .buttonStyle(.bordered)
                Spacer()
                NavigationLink("See exercises") {
                    SessionDetailView(plan: QuickWorkouts.justFive, isDone: false, onStart: onStart)
                }
                .font(.subheadline)
            }
        }
        .fmCard()
    }
}

// MARK: - Today: level and trek

/// Level, XP to the next level and the next trek stop. Opens the full level, badges and trek screen.
struct LevelCard: View {
    let status: MotivationStatus

    var body: some View {
        NavigationLink {
            MotivationView()
        } label: {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                HStack {
                    LevelBadge(number: status.level.number)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedStringKey(status.level.title)).font(.headline)
                        Text("\(status.level.xpToNext) XP to level \(status.level.number + 1)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                XPBar(progress: status.level.progress)
                HStack(spacing: DesignTokens.spaceXS) {
                    Image(systemName: "map.fill").foregroundStyle(DesignTokens.partial)
                    Text(trekLine).font(.subheadline)
                    Spacer()
                    Label("\(status.badges.count)", systemImage: "rosette")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityLabel("\(status.badges.count) badges")
                }
                .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fmCard()
    }

    private var trekLine: String {
        let trek = status.trek
        return String(localized: "\(Int(trek.milesToNext.rounded(.up))) mi to \(trek.next.name)")
    }
}

/// A round level number.
struct LevelBadge: View {
    let number: Int
    var size: CGFloat = 40

    var body: some View {
        Text("\(number)")
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(DesignTokens.accent))
            .accessibilityLabel("Level \(number)")
    }
}

struct XPBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(DesignTokens.accent)
                    .frame(width: max(proxy.size.width * min(max(progress, 0), 1), 6))
            }
        }
        .frame(height: 8)
        .animation(.easeOut(duration: 0.8), value: progress)
        .accessibilityElement()
        .accessibilityLabel("Level progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

// MARK: - Level, badges and trek

/// Everything that rewards showing up: level and XP, streak shields, the Arizona trek and badges.
struct MotivationView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        let status = app.motivation()
        List {
            Section {
                HStack(spacing: DesignTokens.spaceMD) {
                    LevelBadge(number: status.level.number, size: 56)
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(LocalizedStringKey(status.level.title)).font(.title3.weight(.semibold))
                        Text("\(status.xp.formatted()) XP · \(status.level.xpToNext) to level \(status.level.number + 1)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        XPBar(progress: status.level.progress)
                    }
                }
                .padding(.vertical, DesignTokens.spaceXXS)
            } footer: {
                Text("Every workout earns XP: 10 plus 2 a minute. Hitting your daily goal adds 25, a personal record 30, a challenge day 20 and each badge 100.")
            }

            Section {
                LabeledContent {
                    Text("\(status.streak.days) days").monospacedDigit()
                } label: {
                    Label("Streak", systemImage: "flame.fill").foregroundStyle(DesignTokens.partial)
                }
                LabeledContent {
                    ShieldCount(count: status.streak.shields)
                } label: {
                    Label("Streak shields", systemImage: "shield.fill")
                }
                LabeledContent("Best streak") { Text("\(status.streak.best) days").monospacedDigit() }
            } header: {
                Text("Streak")
            } footer: {
                Text("Work out on 3 days in a week to earn a shield (you can keep 2). One rest day between workouts is always free; after that, each missed day uses a shield instead of ending your streak.")
            }

            Section {
                NavigationLink {
                    TrekView(position: status.trek)
                } label: {
                    TrekSummaryRow(position: status.trek)
                }
            } header: {
                Text("Arizona trek")
            } footer: {
                Text("Every workout minute, from any app, moves you a tenth of a mile from Tucson toward the Grand Canyon.")
            }

            Section("Badges · \(status.badges.count) of \(Badge.allCases.count)") {
                BadgeGrid(earned: status.badges)
                    .listRowInsets(EdgeInsets(top: DesignTokens.spaceSM, leading: DesignTokens.spaceSM,
                                              bottom: DesignTokens.spaceSM, trailing: DesignTokens.spaceSM))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Level & badges")
    }
}

struct ShieldCount: View {
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<StreakShields.maxBanked, id: \.self) { index in
                Image(systemName: index < count ? "shield.fill" : "shield")
                    .foregroundStyle(index < count ? DesignTokens.accent : .secondary)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(count) of \(StreakShields.maxBanked) shields")
    }
}

struct BadgeGrid: View {
    let earned: [Badge: Date]
    @State private var selected: Badge?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: DesignTokens.spaceSM)],
                  spacing: DesignTokens.spaceMD) {
            ForEach(Badge.allCases) { badge in
                Button { selected = badge } label: {
                    BadgeTile(badge: badge, earnedOn: earned[badge])
                }
                .buttonStyle(.plain)
            }
        }
        .alert(selected.map { LocalizedStringKey($0.title) } ?? "", isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { _ in
            Button("OK") { selected = nil }
        } message: { badge in
            if let date = earned[badge] {
                Text("\(Text(LocalizedStringKey(badge.detail))) Earned \(date.formatted(date: .abbreviated, time: .omitted)).")
            } else {
                Text(LocalizedStringKey(badge.detail))
            }
        }
    }
}

struct BadgeTile: View {
    let badge: Badge
    let earnedOn: Date?

    var body: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            Image(systemName: badge.symbol)
                .font(.title2)
                .foregroundStyle(earnedOn == nil ? Color.secondary : .white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(earnedOn == nil ? Color.secondary.opacity(0.15) : DesignTokens.partial))
                .overlay(alignment: .bottomTrailing) {
                    if earnedOn == nil {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            Text(LocalizedStringKey(badge.title))
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .foregroundStyle(earnedOn == nil ? .secondary : .primary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LocalizedStringKey(badge.title)))
        .accessibilityValue(earnedOn == nil ? Text("Not earned yet") : Text("Earned"))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Trek

struct TrekSummaryRow: View {
    let position: TrekPosition

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            HStack {
                Label(position.current.name, systemImage: position.current.symbol)
                    .font(.headline)
                Spacer()
                Text("\(Int(position.miles)) of \(Int(ArizonaTrek.length)) mi")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            XPBar(progress: position.progress)
            Text("\(Int(position.milesToNext.rounded(.up))) mi to \(position.next.name)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The trail from Tucson to the Grand Canyon: stops reached, where you are, and what's next.
struct TrekView: View {
    let position: TrekPosition

    var body: some View {
        List {
            Section {
                TrekSummaryRow(position: position)
                if position.completedTreks > 0 {
                    Label("Treks finished: \(position.completedTreks)", systemImage: "flag.checkered")
                }
            }
            Section("The trail") {
                ForEach(ArizonaTrek.stops) { stop in
                    TrekStopRow(stop: stop, reached: position.miles >= stop.mile,
                                isNext: stop.id == position.next.id && position.miles < stop.mile,
                                milesAway: stop.mile - position.miles)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Arizona trek")
    }
}

struct TrekStopRow: View {
    let stop: TrekStop
    let reached: Bool
    let isNext: Bool
    let milesAway: Double

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.spaceSM) {
            Image(systemName: reached ? stop.symbol : "mappin")
                .font(.headline)
                .foregroundStyle(reached ? Color.white : Color.secondary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(reached ? DesignTokens.partial : Color.secondary.opacity(0.15)))
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                HStack {
                    Text(stop.name).font(.headline)
                    Spacer()
                    Text("Mile \(Int(stop.mile))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                if reached {
                    Text(LocalizedStringKey(stop.fact)).font(.subheadline).foregroundStyle(.secondary)
                } else if isNext {
                    Text("Next stop · \(Int(milesAway.rounded(.up))) mi to go").font(.subheadline).foregroundStyle(DesignTokens.accent)
                } else {
                    Text("Locked").font(.subheadline).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, DesignTokens.spaceXXS)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Finish screen

/// What the workout earned: XP and level, new badges, trek stops, records and the streak.
struct CelebrationCard: View {
    let celebration: Celebration
    @State private var shownProgress: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceMD) {
            HStack(alignment: .firstTextBaseline) {
                Text("+\(celebration.xpGained) XP")
                    .font(.system(.title, design: .rounded).weight(.heavy))
                    .foregroundStyle(DesignTokens.accent)
                    .contentTransition(.numericText())
                Spacer()
                Label("\(celebration.streakDays)-day streak", systemImage: "flame.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DesignTokens.partial)
            }
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                HStack {
                    LevelBadge(number: celebration.level.number, size: 32)
                    if celebration.leveledUp {
                        Text("Level up! \(Text(LocalizedStringKey(celebration.level.title)))").font(.headline)
                    } else {
                        Text(LocalizedStringKey(celebration.level.title)).font(.headline)
                    }
                    Spacer()
                    Text("\(celebration.level.xpToNext) XP to go").font(.caption).foregroundStyle(.secondary)
                }
                XPBar(progress: shownProgress)
            }
            ForEach(celebration.newBadges) { badge in
                HStack(spacing: DesignTokens.spaceSM) {
                    Image(systemName: badge.symbol)
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(DesignTokens.partial))
                    VStack(alignment: .leading) {
                        Text("New badge: \(Text(LocalizedStringKey(badge.title)))").font(.subheadline.weight(.semibold))
                        Text(LocalizedStringKey(badge.detail)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(celebration.newRecords, id: \.self) { exerciseID in
                Label("New personal record: \(ExerciseLibrary.bundled.exercise(id: exerciseID)?.name ?? exerciseID)",
                      systemImage: "trophy.fill")
                    .font(.subheadline)
            }
            if let stop = celebration.newStops.last {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Label("You reached \(stop.name)!", systemImage: stop.symbol)
                        .font(.subheadline.weight(.semibold))
                    Text(LocalizedStringKey(stop.fact)).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Label("\(Int(celebration.trek.milesToNext.rounded(.up))) mi to \(celebration.trek.next.name) on your Arizona trek",
                      systemImage: "map.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .fmCard()
        .onAppear {
            shownProgress = celebration.leveledUp ? 0 : max(celebration.level.progress - progressGained, 0)
            withAnimation(.easeOut(duration: 1).delay(0.3)) { shownProgress = celebration.level.progress }
        }
    }

    /// The share of the bar this workout filled (fills from where it was before).
    private var progressGained: Double {
        guard celebration.level.xpForLevel > 0 else { return 0 }
        return Double(celebration.xpGained) / Double(celebration.level.xpForLevel)
    }

    /// Something worth confetti: a level, a badge, a stop or a record.
    static func isBig(_ celebration: Celebration) -> Bool {
        celebration.leveledUp || !celebration.newBadges.isEmpty || !celebration.newStops.isEmpty || !celebration.newRecords.isEmpty
    }
}

/// Flat confetti that falls once. Off with Reduce Motion.
struct ConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var done = false

    private struct Piece {
        var x: Double, delay: Double, speed: Double, spin: Double, drift: Double, size: Double, color: Color
    }

    /// Made once per confetti view (the finish screen redraws often).
    @State private var pieces: [Piece] = ConfettiView.makePieces()

    private static func makePieces() -> [Piece] {
        let colors: [Color] = [.orange, .red, .yellow, .green, .blue, Color(red: 0.15, green: 0.21, blue: 0.36)]
        return (0..<90).map { index in
            Piece(x: Double.random(in: 0...1), delay: Double.random(in: 0...0.8), speed: Double.random(in: 0.35...0.6),
                  spin: Double.random(in: 2...8), drift: Double.random(in: -30...30), size: Double.random(in: 6...11),
                  color: colors[index % colors.count])
        }
    }

    private let duration = 3.5

    var body: some View {
        if !reduceMotion, !done {
            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSince(start)
                Canvas { context, size in
                    guard elapsed < duration + 1 else { return }
                    for piece in pieces {
                        let t = elapsed - piece.delay
                        guard t > 0 else { continue }
                        let y = -20 + t * piece.speed * size.height
                        guard y < size.height + 20 else { continue }
                        let x = piece.x * size.width + sin(t * 3) * piece.drift
                        var copy = context
                        copy.translateBy(x: x, y: y)
                        copy.rotate(by: .radians(t * piece.spin))
                        copy.opacity = max(0, min(1, (duration - t) / 0.6))
                        copy.fill(Path(CGRect(x: -piece.size / 2, y: -piece.size / 4, width: piece.size, height: piece.size / 2)),
                                  with: .color(piece.color))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { start = Date() }
            .task {
                // Stop redrawing once every piece has fallen.
                try? await Task.sleep(for: .seconds(duration + 1))
                done = true
            }
        }
    }
}
