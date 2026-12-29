import SwiftUI

/// Train > Games > Expedition: the map, with every level you've opened a tap away.
struct ExpeditionMapView: View {
    @ObservedObject var store: GameStore

    /// The map keeps its shape on an iPad, with sea on both sides.
    private static let widest: CGFloat = 620
    private static let stopSize: CGFloat = 150

    private var machine: RogueEchoMachine { store.book.machineOnExpedition }

    private var stars: [Int: Set<ExpeditionGame.Star>] {
        var stars: [Int: Set<ExpeditionGame.Star>] = [:]
        for level in ExpeditionLevel.all { stars[level.number] = store.book.record(level: level.number, on: machine)?.stars }
        return stars
    }

    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width, Self.widest)
            ScrollViewReader { scroll in
                ScrollView {
                    ZStack(alignment: .top) {
                        let art = ExpeditionMapArt(openLevel: store.book.openLevel, stars: stars, machine: machine)
                        Canvas { context, size in art.draw(in: context, size: size) }
                            .accessibilityHidden(true)
                        VStack(spacing: 0) {
                            ForEach(ExpeditionLevel.all.reversed()) { level in
                                stop(level, width: width).id(level.number)
                            }
                        }
                        .padding(.top, CGFloat(ExpeditionMapArt.margin))
                    }
                    .frame(width: width, height: CGFloat(ExpeditionMapArt.height))
                    .frame(maxWidth: .infinity)
                }
                .onAppear { scroll.scrollTo(store.book.openLevel, anchor: .center) }
                .onChange(of: store.book.openLevel) { _, level in
                    withAnimation { scroll.scrollTo(level, anchor: .center) }
                }
            }
        }
        .background(Tone(0x1FA6C4).color)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .navigationTitle("Expedition")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            ExpeditionMachinePicker(store: store)
            HStack {
                Label("\(store.book.stars(on: machine)) of \(ExpeditionLevel.all.count * ExpeditionGame.Star.allCases.count) stars", systemImage: "star.fill")
                Spacer()
                Text("Level \(store.book.openLevel) of \(ExpeditionLevel.all.count)")
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, DesignTokens.spaceXS)
        .background(.bar)
    }

    /// The place to tap over a level drawn on the map.
    private func stop(_ level: ExpeditionLevel, width: CGFloat) -> some View {
        let isOpen = level.number <= store.book.openLevel
        let leading = width * CGFloat(ExpeditionMapArt.across(level.number)) - Self.stopSize / 2
        return HStack(spacing: 0) {
            NavigationLink {
                ExpeditionLevelView(level: level, store: store)
            } label: {
                Color.clear
                    .frame(width: Self.stopSize, height: Self.stopSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isOpen)
            .accessibilityLabel("Level \(level.number), \(level.title), \(level.minutes) minutes")
            .accessibilityValue(isOpen ? Text("\(stars[level.number]?.count ?? 0) of 3 stars") : Text("Locked"))
            Spacer(minLength: 0)
        }
        .padding(.leading, max(leading, 0))
        .frame(height: CGFloat(ExpeditionMapArt.rowHeight))
    }
}

/// Bike, rower or ski: the same map for all three, with stars of its own on each.
private struct ExpeditionMachinePicker: View {
    @ObservedObject var store: GameStore

    var body: some View {
        Picker("Machine", selection: Binding(get: { store.book.machineOnExpedition }, set: { machine in store.update { $0.machineOnExpedition = machine } })) {
            Text("Bike").tag(RogueEchoMachine.bike)
            Text("Rower").tag(RogueEchoMachine.rower)
            Text("Ski").tag(RogueEchoMachine.ski)
        }
        .pickerStyle(.segmented)
    }
}

/// One level: its landscape, its course, what's on the way, and its stars.
private struct ExpeditionLevelView: View {
    let level: ExpeditionLevel
    @ObservedObject var store: GameStore
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var household: HouseholdStore
    @State private var session: GameSession?
    @State private var pairing = false
    /// The level a little way in, for the picture at the top.
    @State private var still: ExpeditionGame?

    private var machine: RogueEchoMachine { store.book.machineOnExpedition }
    private var monitor: RogueEchoPairing { .forGames(on: machine, profile: training.profile, memberID: household.active.id) }
    private var record: ExpeditionRecord? { store.book.record(level: level.number, on: machine) }

    private var configuration: GameConfiguration {
        GameConfiguration(kind: .expedition, minutes: level.minutes, steadyWatts: store.book.steadyWatts(for: machine), seed: UInt64(level.number),
                          level: level.number, chosenMachine: machine)
    }

    var body: some View {
        List {
            Section {
                Canvas { context, size in
                    if let still { ExpeditionScene(game: still).draw(in: context, size: size) }
                }
                .frame(height: 230)
                .listRowInsets(EdgeInsets())
                .accessibilityHidden(true)
            }
            Section {
                Text(level.summary)
                CourseMap(level: level, machine: machine).frame(height: 64)
                LabeledContent("Length", value: String(localized: "About \(level.minutes) min"))
                if let record { LabeledContent("Best time", value: ActiveWorkoutView.clock(TimeInterval(record.bestSeconds))) }
            }
            Section("Stars") {
                ForEach(ExpeditionGame.Star.allCases, id: \.self) { star in
                    let isEarned = record?.stars.contains(star) ?? false
                    Label {
                        Text(star.goal(on: level))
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
                ExpeditionMachinePicker(store: store)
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
            Button {
                session = GameSession(configuration: configuration, ghost: nil)
            } label: {
                Text("Start level \(level.number)").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .onAppear { drawStill() }
        .onChange(of: machine) { drawStill() }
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

/// The course from start to finish, with its challenges marked.
private struct CourseMap: View {
    let level: ExpeditionLevel
    let machine: RogueEchoMachine

    var body: some View {
        let course = level.course(for: machine)
        Canvas { context, size in CourseMapArt(level: level, course: course, isRiver: machine == .rower).draw(in: context, size: size) }
            .accessibilityHidden(true)
    }
}
