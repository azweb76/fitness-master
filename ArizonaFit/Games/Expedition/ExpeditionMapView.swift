import SwiftUI

/// Train > Games > Expedition: the map, with every level you've opened a tap away.
struct ExpeditionMapView: View {
    @ObservedObject var store: GameStore
    /// The map stays put behind an open level, and catches up when you come back to it.
    @State private var isShowing = false
    @State private var hasMoved = false

    /// The map keeps its shape on an iPad, with sea on both sides.
    private static let widest: CGFloat = 620
    private static let stopSize: CGFloat = 150

    private var openLevel: Int { store.book.openLevel(on: store.book.difficulty) }

    private var stars: [Int: Set<ExpeditionGame.Star>] {
        var stars: [Int: Set<ExpeditionGame.Star>] = [:]
        for level in ExpeditionLevel.all { stars[level.number] = store.book.record(level: level.number, on: store.book.difficulty)?.stars }
        return stars
    }

    var body: some View {
        GeometryReader { proxy in
            // The first layout pass can have no height yet, and the starting position is only read once.
            if proxy.size.height > 0 { map(in: proxy.size) }
        }
        .background(Tone(0x1FA6C4).color)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .navigationTitle("Expedition")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func map(in size: CGSize) -> some View {
        let width = min(size.width, Self.widest), openLevel = openLevel
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    strip(ExpeditionMapArt.topMargin, width: width)
                    // Lazy, so only the lands near the screen are drawn.
                    LazyVStack(spacing: 0) {
                        ForEach((0..<ExpeditionMapArt.landCount).reversed(), id: \.self) { land in
                            section(land, width: width)
                        }
                    }
                    strip(ExpeditionMapArt.bottomMargin, width: width)
                }
                .frame(width: width)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(anchor(showing: openLevel, in: size.height))
            .onChange(of: openLevel) { _, level in
                guard isShowing else { return hasMoved = true }
                withAnimation { scroll.scrollTo(ExpeditionMapArt.land(of: level), anchor: .center) }
            }
            .onAppear {
                isShowing = true
                if hasMoved { scroll.scrollTo(ExpeditionMapArt.land(of: openLevel), anchor: .center) }
                hasMoved = false
            }
            .onDisappear { isShowing = false }
        }
    }

    /// The point of the map to line up with the same point of the screen, so that a level opens in the middle.
    private func anchor(showing level: Int, in height: CGFloat) -> UnitPoint {
        let map = CGFloat(ExpeditionMapArt.height), middle = CGFloat(ExpeditionMapArt.center(level, width: 0).y)
        guard map > height else { return .top }
        return UnitPoint(x: 0.5, y: min(max((middle - height / 2) / (map - height), 0), 1))
    }

    private func section(_ land: Int, width: CGFloat) -> some View {
        ZStack {
            strip(ExpeditionMapArt.strip(of: land), width: width)
            VStack(spacing: 0) {
                ForEach(ExpeditionMapArt.levels(in: land).reversed(), id: \.self) { number in
                    stop(.level(number, store.book.difficulty), width: width)
                }
            }
        }
    }

    private func strip(_ strip: ClosedRange<Double>, width: CGFloat) -> some View {
        let art = ExpeditionMapArt(openLevel: openLevel, stars: stars, difficulty: store.book.difficulty)
        return Canvas { context, size in art.draw(in: context, width: Double(size.width), strip: strip) }
            .frame(width: width, height: CGFloat(strip.upperBound - strip.lowerBound))
            .accessibilityHidden(true)
    }

    private var header: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            DifficultyPicker(store: store).pickerStyle(.segmented)
            Text(store.book.difficulty.summary).font(.caption).foregroundStyle(.secondary)
            progress
        }
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, DesignTokens.spaceXS)
        .background(.bar)
    }

    private var progress: some View {
        HStack {
            Label("\(store.book.stars(on: store.book.difficulty)) of \(ExpeditionLevel.all.count * ExpeditionGame.Star.allCases.count) stars", systemImage: "star.fill")
            Spacer()
            Text("Level \(openLevel) of \(ExpeditionLevel.all.count)")
        }
        .font(.subheadline.weight(.semibold))
    }

    /// The place to tap over a level drawn on the map.
    private func stop(_ level: ExpeditionLevel, width: CGFloat) -> some View {
        let isOpen = store.book.isOpen(level: level.number, on: store.book.difficulty)
        let leading = width * CGFloat(ExpeditionMapArt.across(level.number)) - Self.stopSize / 2
        return HStack(spacing: 0) {
            NavigationLink {
                ExpeditionLevelView(number: level.number, store: store)
            } label: {
                Color.clear
                    .frame(width: Self.stopSize, height: Self.stopSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isOpen)
            .accessibilityLabel("Level \(level.number), \(level.title), \(level.requirement)")
            .accessibilityValue(isOpen ? Text("\(stars[level.number]?.count ?? 0) of 3 stars") : Text("Locked"))
            Spacer(minLength: 0)
        }
        .padding(.leading, max(leading, 0))
        .frame(height: CGFloat(ExpeditionMapArt.rowHeight))
    }
}

/// Sets the length of every level. Each difficulty has its own progress.
private struct DifficultyPicker: View {
    @ObservedObject var store: GameStore

    var body: some View {
        Picker("Difficulty", selection: Binding(get: { store.book.difficulty }, set: { difficulty in store.update { $0.difficulty = difficulty } })) {
            ForEach(ExpeditionDifficulty.allCases) { Text($0.title).tag($0) }
        }
    }
}

/// One level: its landscape, its course, what's on the way, and its stars.
private struct ExpeditionLevelView: View {
    let number: Int
    @ObservedObject var store: GameStore
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var household: HouseholdStore
    @State private var session: GameSession?
    @State private var pairing = false
    /// The level a little way in, for the picture at the top.
    @State private var still: ExpeditionGame?

    private var level: ExpeditionLevel { .level(number, store.book.difficulty) }
    private var machine: RogueEchoMachine { level.machine }
    private var monitor: RogueEchoPairing { .forGames(on: machine, profile: training.profile, memberID: household.active.id) }
    /// Changing the difficulty here can land on one where this level isn't open yet.
    private var isOpen: Bool { store.book.isOpen(level: number, on: store.book.difficulty) }
    private var record: ExpeditionRecord? { store.book.record(level: number, on: store.book.difficulty) }

    private var configuration: GameConfiguration {
        GameConfiguration(kind: .expedition, steadyWatts: store.book.steadyWatts(for: machine), seed: UInt64(number), level: number, difficulty: store.book.difficulty)
    }

    var body: some View {
        List {
            Section {
                // Captured, so the canvas is drawn again once the picture is ready.
                Canvas { [still] context, size in
                    if let still { ExpeditionScene(game: still).draw(in: context, size: size) }
                }
                .frame(height: 230)
                .listRowInsets(EdgeInsets())
                .accessibilityHidden(true)
            }
            Section {
                Text(level.summary)
                CourseMap(level: level).frame(height: 64)
                LabeledContent("Machine", value: machine.shortName)
                DifficultyPicker(store: store)
                LabeledContent("Distance", value: level.distance)
                if level.laps > 1 { LabeledContent("Laps", value: level.laps.formatted()) }
                if let record { LabeledContent("Best average", value: GameKind.expedition.describe(record.bestWatts)) }
            }
            Section("Stars") {
                ForEach(ExpeditionGame.Star.allCases, id: \.self) { star in
                    let isEarned = record?.stars.contains(star) ?? false
                    Label {
                        Text(star.goal(on: level, steadyWatts: store.book.steadyWatts(for: machine)))
                    } icon: {
                        Image(systemName: isEarned ? "star.fill" : "star").foregroundStyle(isEarned ? Color.yellow : .secondary)
                    }
                    .accessibilityValue(isEarned ? Text("Earned") : Text("Not earned yet"))
                }
            }
            Section("On the way") {
                ForEach(challenges, id: \.self) { Text($0) }
            }
            Section {
                SteadyPowerStepper(machine: machine, store: store)
            } footer: {
                Text("Steady power is what you can hold for the whole level. If a level feels too hard or too easy, change it here.")
            }
            Section {
                Button(monitor.device() == nil ? "Connect the monitor" : "Monitor settings", systemImage: "antenna.radiowaves.left.and.right") { pairing = true }
            } footer: {
                if let error = store.saveError { Text(error) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(level.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: DesignTokens.spaceXS) {
                if !isOpen {
                    Label("Locked on \(store.book.difficulty.title). You’re on level \(store.book.openLevel(on: store.book.difficulty)) there.", systemImage: "lock.fill").font(.subheadline)
                }
                Button {
                    session = GameSession(configuration: configuration, ghost: nil)
                } label: {
                    Text("Start level \(level.number)").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!isOpen)
            }
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .onAppear { drawStill() }
        .sheet(isPresented: $pairing) { RogueEchoPairingSettings(pairing: monitor) }
        .fullScreenCover(item: $session) { session in
            GamePlayView(session: session, pairing: monitor, store: store) { self.session = nil }
        }
    }

    /// One line for each kind of challenge on this level, with the watts it takes.
    private var challenges: [String] {
        let steady = Double(store.book.steadyWatts(for: machine)), marks = ExpeditionGame.Challenge.marks, needed = ExpeditionGame.Challenge.needed
        func watts(_ kind: ChallengeKind) -> Int? {
            level.stops.filter { $0.kind == kind }.map(\.effort).max().map { Int(($0 * steady).rounded()) }
        }
        var lines = [machine == .rower ? String(localized: "The current runs against you on some stretches and carries you on others.")
                     : String(localized: "The steeper the trail, the more watts hold your speed. Nobody slides back.")]
        if let watts = watts(.sprint) { lines.append(String(localized: "Sprints: go hard past the flags, up to \(watts) W. Win \(needed) of \(marks).")) }
        if watts(.lanterns) != nil { lines.append(String(localized: "Lanterns: hold the watts on the sign, not more, to light \(needed) of \(marks).")) }
        if let watts = watts(.chase) { lines.append(String(localized: "\(level.chaser) comes after you. Stay above \(watts) W until it gives up.")) }
        return lines
    }

    private func drawStill() {
        var game = ExpeditionGame(configuration: configuration)
        while game.elapsed < 26, !game.isOver {
            game.advance(1.0 / 30, input: GameInput(watts: game.targetWatts, strokeRate: game.feel.rhythm?.lowerBound))
        }
        still = game
    }
}

/// One lap of the course, with its challenges marked.
private struct CourseMap: View {
    let level: ExpeditionLevel

    var body: some View {
        let course = level.course
        Canvas { context, size in CourseMapArt(level: level, course: course, isRiver: level.machine == .rower).draw(in: context, size: size) }
            .accessibilityHidden(true)
    }
}
