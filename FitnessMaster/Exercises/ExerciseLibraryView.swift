import SwiftUI

/// Browse the bundled exercises, grouped by kind.
struct ExerciseLibraryView: View {
    let library: ExerciseLibrary
    @State private var showDumbbells = true

    private var visible: [Exercise] {
        library.available(with: showDumbbells ? [.dumbbells] : [])
    }

    var body: some View {
        List {
            Section {
                Toggle("Include dumbbell exercises", isOn: $showDumbbells)
            }
            ForEach(ExerciseKind.allCases, id: \.self) { kind in
                let items = visible.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section(kind.title) {
                        ForEach(items) { exercise in
                            // Destination link, like the rest of the app: a value link here (pushed by a
                            // view-destination link) reset the stack and showed this list again.
                            NavigationLink {
                                ExerciseDetailView(exercise: exercise)
                            } label: {
                                ExerciseRow(exercise: exercise)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Exercises")
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(exercise.name)
                Text(exercise.subtitle)
                    .font(DesignTokens.TypeStyle.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: exercise.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
        }
    }
}

struct ExerciseDetailView: View {
    let exercise: Exercise

    var body: some View {
        List {
            Section {
                VStack(spacing: DesignTokens.spaceSM) {
                    Image(systemName: exercise.symbol)
                        .font(.system(size: 56))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(DesignTokens.accent)
                        .accessibilityHidden(true)
                    Text(exercise.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignTokens.spaceSM)
            }
            Section("How to") {
                ForEach(Array(exercise.cues.enumerated()), id: \.offset) { index, cue in
                    Label(cue, systemImage: "\(index + 1).circle")
                }
            }
            if let guide = FormGuides.guide(for: exercise.id) {
                Section("Form notes") {
                    LabeledContent("Works", value: guide.works)
                    if let breathing = guide.breathing {
                        Label(breathing, systemImage: "wind")
                    }
                }
                Section("Common mistakes") {
                    ForEach(guide.mistakes, id: \.self) { mistake in
                        Label(mistake, systemImage: "exclamationmark.triangle")
                            .symbolRenderingMode(.multicolor)
                    }
                }
                if guide.easier != nil || guide.harder != nil {
                    Section("Variations") {
                        if let easier = guide.easier { LabeledContent("Easier", value: easier) }
                        if let harder = guide.harder { LabeledContent("Harder", value: harder) }
                    }
                }
            }
            Section {
                if exercise.defaultRestSeconds > 0 {
                    LabeledContent("Default rest", value: "\(exercise.defaultRestSeconds) s")
                }
                if let url = FormGuides.demoSearchURL(for: exercise) {
                    Link(destination: url) {
                        Label("Find a demo video", systemImage: "play.rectangle")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension ExerciseKind {
    var title: String {
        switch self {
        case .strength: return "Strength"
        case .cardio: return "Cardio"
        case .mobility: return "Mobility"
        }
    }
}

extension Exercise {
    var subtitle: String {
        let gear = isBodyweight ? "Bodyweight" : equipment.map(\.displayName).sorted().joined(separator: ", ")
        let measure = metric == .reps ? "Reps" : "Timed"
        return "\(gear) · \(measure)"
    }
}
