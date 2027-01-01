import SwiftUI

struct WorkoutBrowserView: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var creatingWorkout = false
    @State private var creatingAIDraft = false
    @State private var search = ""
    @State private var pendingDeletion: ListDeletion<UUID>?
    @State private var blockedDeletion: BlockedWorkoutDeletion?
    /// The day tapped in "This week".
    @State private var openWeekDay: TrainingDay?

    var showsTrainingLinks = false

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let workouts = training.data.customWorkouts.filter { workout in
            query.isEmpty || workout.name.localizedStandardContains(query) || workout.items.contains { item in
                ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.name.localizedStandardContains(query) == true
            } || training.data.plans(containing: workout.id).contains { $0.name.localizedStandardContains(query) }
        }
        let exercises = showsTrainingLinks && !query.isEmpty
            ? ExerciseFilter(search: query, myEquipmentOnly: true).results(equipment: training.profile.equipment)
            : []
        List {
            if showsTrainingLinks && query.isEmpty {
                TrainingWeekOverview(now: Date(), openDay: $openWeekDay)
                Section {
                    NavigationLink {
                        PlansView()
                    } label: {
                        Label("Plans", systemImage: "calendar")
                    }
                    NavigationLink {
                        ExerciseLibraryView(library: .bundled)
                    } label: {
                        Label("Exercises", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        GamesView()
                    } label: {
                        Label("Games", systemImage: "gamecontroller")
                    }
                    NavigationLink {
                        BikeRidesView()
                    } label: {
                        Label("Bike rides", systemImage: "bicycle")
                    }
                }
            }
            if !exercises.isEmpty {
                Section("Exercises") {
                    ForEach(exercises) { exercise in
                        NavigationLink {
                            ExerciseDetailView(exercise: exercise, showsWeightFinder: true, showsReplacementSettings: true,
                                               ownedEquipment: training.profile.equipment, showsWorkoutCreation: true)
                        } label: {
                            ExerciseRow(exercise: exercise)
                                .labeledForMovement(training.profile.movementFlags(forExercise: exercise.id))
                        }
                    }
                }
            }
            if query.isEmpty || !workouts.isEmpty {
                Section("Workouts") {
                    if query.isEmpty {
                        Button("New workout", systemImage: "plus") { creatingWorkout = true }
                    }
                    ForEach(workouts) { workout in
                        NavigationLink {
                            CustomWorkoutDetailView(workout: workout)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text(workout.name)
                                    Text(training.profile.workoutEquipmentLocation(workout.equipmentLocationID)?.displayName
                                         ?? String(localized: "Location unavailable"))
                                        .font(.caption).foregroundStyle(.secondary)
                                    WorkoutPlansLine(plans: training.data.plans(containing: workout.id).map(\.name))
                                }
                                Spacer()
                                if training.data.favoriteWorkoutIDs.contains(.custom(workout.id)) {
                                    Image(systemName: "star.fill")
                                        .foregroundStyle(DesignTokens.accent)
                                        .accessibilityLabel("Favorite")
                                }
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            let plans = training.data.plans(containing: workout.id).map(\.name)
                            // A destructive swipe takes the row out of the list at once, so only a workout that can go has the role.
                            Button("Delete", role: plans.isEmpty ? .destructive : nil) {
                                if plans.isEmpty {
                                    pendingDeletion = .init(item: workout.id, name: workout.name, generation: training.generation)
                                } else {
                                    blockedDeletion = BlockedWorkoutDeletion(name: workout.name, plans: plans)
                                }
                            }
                            .tint(.red)
                        }
                    }
                }
            }
            if !query.isEmpty && workouts.isEmpty && exercises.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .weekDayDestination($openWeekDay, in: training.data)
        .navigationTitle(showsTrainingLinks ? "Train" : "Workouts")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Workout or exercise")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Create with AI", systemImage: "sparkles") { creatingAIDraft = true }
                    .labelStyle(.iconOnly)
            }
        }
        .sheet(isPresented: $creatingWorkout) { CustomWorkoutEditor() }
        .sheet(isPresented: $creatingAIDraft) { AITrainingDraftView(mode: .workout) }
        .confirmListDeletion($pendingDeletion, training: training,
                             message: "Workouts you already did with it stay in your history.") { id in
            // A plan may have started using it since the swipe.
            let plans = training.data.plans(containing: id).map(\.name)
            let name = training.data.customWorkouts.first { $0.id == id }?.name ?? ""
            if !training.deleteCustom(id: id), !plans.isEmpty {
                blockedDeletion = BlockedWorkoutDeletion(name: name, plans: plans)
            }
        }
        .workoutInPlansAlert($blockedDeletion)
    }
}

/// A workout that can't be deleted because plans use it, and which ones.
struct BlockedWorkoutDeletion: Identifiable {
    let name: String
    let plans: [String]
    var id: String { name + plans.joined() }

    var title: String { String(localized: "Can’t delete \(name)") }

    /// Names the plans, so the person knows where to remove it first.
    var message: String {
        let names = plans.formatted(.list(type: .and))
        return plans.count == 1
            ? String(localized: "It’s part of \(names). Remove it from that plan first, then delete it.")
            : String(localized: "It’s part of \(names). Remove it from those plans first, then delete it.")
    }
}

extension View {
    /// Tells the person why a workout in a plan can't be deleted.
    func workoutInPlansAlert(_ blocked: Binding<BlockedWorkoutDeletion?>) -> some View {
        alert(blocked.wrappedValue?.title ?? "", isPresented: Binding(
            get: { blocked.wrappedValue != nil },
            set: { if !$0 { blocked.wrappedValue = nil } }
        ), presenting: blocked.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
    }
}

/// The plans a workout is part of, under its name in the workouts list, or that it's in none.
struct WorkoutPlansLine: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let plans: [String]

    var body: some View {
        Label {
            Text(Self.text(for: plans))
                // With very large text, three lines can't hold even one long plan name.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                .multilineTextAlignment(.leading)
        } icon: {
            Image(systemName: plans.isEmpty ? "calendar.badge.minus" : "calendar")
                .accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }

    /// "Part of Push pull and Winter strength", or "Not part of a plan".
    static func text(for plans: [String]) -> String {
        plans.isEmpty
            ? String(localized: "Not part of a plan")
            : String(localized: "Part of \(plans.formatted(.list(type: .and)))")
    }
}

struct WorkoutFavoriteButton: View {
    @EnvironmentObject private var training: TrainingStore
    let id: WorkoutCatalogID

    var body: some View {
        let favorite = training.data.favoriteWorkoutIDs.contains(id)
        Button(favorite ? "Remove favorite" : "Add favorite", systemImage: favorite ? "star.fill" : "star") {
            Task { await training.setWorkoutFavoriteInBackground(id, isFavorite: !favorite) }
        }
        .labelStyle(.iconOnly)
    }
}
