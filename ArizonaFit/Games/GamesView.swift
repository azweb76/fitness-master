import SwiftUI

/// Train > Games: games played with your effort on an Echo Bike, Echo Rower or Echo Ski.
struct GamesView: View {
    @EnvironmentObject private var household: HouseholdStore

    var body: some View {
        GamesList(member: household.active).id(household.active.id)
    }
}

private struct GamesList: View {
    @StateObject private var store: GameStore

    init(member: HouseholdMember) {
        _store = StateObject(wrappedValue: GameStore(member: member))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignTokens.spaceLG) {
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    Text("All three machines").font(DesignTokens.TypeStyle.title)
                    NavigationLink {
                        ExpeditionMapView(store: store)
                    } label: {
                        GameCard(kind: .expedition)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(RogueEchoMachine.allCases.sorted { order($0) < order($1) }) { machine in
                    VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                        Text(LocalizedStringKey(machine.equipment.displayName)).font(DesignTokens.TypeStyle.title)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: DesignTokens.spaceMD)], spacing: DesignTokens.spaceMD) {
                            ForEach(GameKind.allCases.filter { $0.machine == machine }) { kind in
                                NavigationLink {
                                    GameSetupView(kind: kind, store: store)
                                } label: {
                                    GameCard(kind: kind)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Text("Every target is based on your steady power, so a hard sprint is hard for you, not for someone else.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(DesignTokens.spaceMD)
        }
        .background(DesignTokens.groupedBackground)
        .navigationTitle("Games")
    }

    private func order(_ machine: RogueEchoMachine) -> Int {
        switch machine {
        case .bike: 0
        case .rower: 1
        case .ski: 2
        }
    }
}

private struct GameCard: View {
    let kind: GameKind

    var body: some View {
        GamePoster(kind: kind)
            .frame(height: 190)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(kind.title).font(.title2.weight(.bold))
                    Text(kind.tagline).font(.subheadline)
                }
                .foregroundStyle(.white)
                .padding(DesignTokens.spaceMD)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

/// A still from the middle of a game.
struct GamePoster: View {
    let kind: GameKind

    var body: some View {
        let still = Self.stills[kind]
        Canvas { context, size in
            if let still { GameScene.draw(still, in: context, size: size) }
        }
        .accessibilityHidden(true)
    }

    /// Each game played for a while by a rider who does what it asks.
    private static let stills: [GameKind: any PowerGame] = {
        let moments: [GameKind: TimeInterval] = [.expedition: 26, .gapJumper: 28, .hillClimb: 52, .rocketLaunch: 58, .zombieChase: 20, .longship: 22, .slalom: 21]
        return Dictionary(uniqueKeysWithValues: moments.map { kind, moment in
            var game = GameFactory.make(GameConfiguration(kind: kind, minutes: 3, steadyWatts: 150, seed: 11))
            while game.elapsed < moment, !game.isOver {
                game.advance(1.0 / 30, input: GameInput(watts: game.targetWatts * 1.08, strokeRate: 26))
            }
            return (kind, game)
        })
    }()
}

extension RogueEchoPairing {
    /// The monitor at the place that has this machine, or at the default place.
    static func forGames(on machine: RogueEchoMachine, profile: TrainingProfile, memberID: UUID) -> RogueEchoPairing {
        let places = [profile.defaultEquipmentLocation] + profile.equipmentLocations
        let place = places.first { $0.equipment.contains(machine.equipment) } ?? profile.defaultEquipmentLocation
        return RogueEchoPairing(profileID: memberID, locationID: place.id, machine: machine)
    }
}

/// Watts you can hold for a whole game, which every target is based on.
struct SteadyPowerStepper: View {
    let machine: RogueEchoMachine
    @ObservedObject var store: GameStore

    var body: some View {
        Stepper(value: Binding(get: { store.book.steadyWatts(for: machine) }, set: { watts in store.update { $0.setSteadyWatts(watts, for: machine) } }),
                in: GameConfiguration.steadyWattsRange, step: 10) {
            LabeledContent("Steady power", value: "\(store.book.steadyWatts(for: machine)) W")
        }
    }
}

/// Length, power and course for one game. The expedition has a map instead.
struct GameSetupView: View {
    let kind: GameKind
    @ObservedObject var store: GameStore
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var household: HouseholdStore
    @State private var session: GameSession?
    @State private var pairing = false

    private var machine: RogueEchoMachine { configuration.machine }
    private var monitor: RogueEchoPairing { .forGames(on: machine, profile: training.profile, memberID: household.active.id) }

    private var configuration: GameConfiguration {
        GameConfiguration(kind: kind, minutes: store.book.minutes, steadyWatts: store.book.steadyWatts(for: kind.machine ?? .bike),
                          seed: .random(in: .min ... .max))
    }

    var body: some View {
        List {
            Section {
                GamePoster(kind: kind)
                    .frame(height: 230)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                ForEach(kind.rules, id: \.self) { Text($0) }
            }
            Section {
                Picker("Length", selection: Binding(get: { store.book.minutes }, set: { minutes in store.update { $0.minutes = minutes } })) {
                    ForEach(GameConfiguration.minuteOptions, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
                SteadyPowerStepper(machine: machine, store: store)
                if let best = store.book.best(for: configuration) {
                    LabeledContent(kind.isRace ? "Best time" : "Best score", value: kind.describe(best))
                }
            } footer: {
                Text(kind.isRace ? "Steady power is what you can hold for the whole game. At that effort a race takes about the length you pick."
                     : "Steady power is what you can hold for the whole game. If a game feels too hard or too easy, change it here.")
            }
            if kind == .hillClimb, !store.book.courses.isEmpty {
                Section("Ride a course again") {
                    ForEach(store.book.courses) { course in
                        Button { session = GameSession(configuration: course.configuration, ghost: course.ghost) } label: {
                            CourseRow(course: course)
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { store.book.courses[$0].id }
                        store.update { book in ids.forEach { book.removeCourse($0) } }
                    }
                }
            }
            Section {
                Button(monitor.device() == nil ? "Connect the monitor" : "Monitor settings", systemImage: "antenna.radiowaves.left.and.right") { pairing = true }
            } footer: {
                if let error = store.saveError { Text(error) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                session = GameSession(configuration: configuration, ghost: nil)
            } label: {
                Text(kind == .hillClimb ? "Ride a new course" : "Play").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .sheet(isPresented: $pairing) { RogueEchoPairingSettings(pairing: monitor) }
        .fullScreenCover(item: $session) { session in
            GamePlayView(session: session, pairing: monitor, store: store) { self.session = nil }
        }
    }
}

struct GameSession: Identifiable {
    let id = UUID()
    let configuration: GameConfiguration
    let ghost: GhostRide?
}

/// A saved course: its shape, length and your best time.
private struct CourseRow: View {
    let course: SavedHillCourse

    var body: some View {
        HStack(spacing: DesignTokens.spaceMD) {
            CourseProfile(course: HillClimbGame(configuration: course.configuration).course)
                .frame(width: 96, height: 40)
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(course.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.primary)
                Text("\(course.configuration.minutes) min · \(course.configuration.steadyWatts) W steady").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(ActiveWorkoutView.clock(TimeInterval(course.bestSeconds))).font(.headline.monospacedDigit()).foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct CourseProfile: View {
    let course: HillCourse
    var progress: Double?

    var body: some View {
        Canvas { context, size in
            let steps = 60
            let heights = (0...steps).map { course.height(at: course.length * Double($0) / Double(steps)) }
            let low = heights.min() ?? 0, span = max((heights.max() ?? 1) - low, 1)
            let line = heights.enumerated().map { index, height in
                CGPoint(x: size.width * Double(index) / Double(steps), y: size.height * (0.94 - 0.84 * (height - low) / span))
            }
            let shape = GameArt.polygon(line + [CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)])
            context.fill(shape, with: .linearGradient(Gradient(colors: [Tone(0xF08A4B).color, Tone(0xA9442F).color]),
                                                      startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            if let progress {
                let spot = line[min(Int(progress * Double(steps)), steps)]
                GameArt.disc(context, spot, 5, .white)
                GameArt.disc(context, spot, 3, Tone(0x1E7FE0).color)
            }
        }
        .accessibilityHidden(true)
    }
}
