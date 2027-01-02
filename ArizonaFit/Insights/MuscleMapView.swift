import SwiftUI

/// A front and back body map colored by weekly sets per muscle, with under-trained areas and imbalances.
struct MuscleMapView: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var weeks = 4
    @State private var selectedMuscle: Muscle?

    var body: some View {
        let balance = MuscleBalance(workouts: training.insightWorkouts)
        let now = Date()
        let average = balance.weeklyAverage(weeks: weeks, now: now)
        let under = balance.underTrained(weeks: weeks, now: now)
        let imbalances = balance.imbalances(weeks: weeks, now: now)
        List {
            if training.isShowingSampleData {
                Section { Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary) }
            }
            Section {
                MusclePeriodPicker(weeks: $weeks)
                MuscleHeatMap(sets: average) { selectedMuscle = $0 }
            } footer: {
                Text("Sets per week: an exercise's main muscles count a full set, helpers half. Around \(Int(Muscle.weeklyTarget)) or more a week keeps a muscle growing.")
            }

            if !under.isEmpty || !imbalances.isEmpty {
                Section("Needs attention") {
                    ForEach(under.prefix(5), id: \.self) { muscle in
                        Label("\(muscle.title): \(String(format: "%.1f", average[muscle] ?? 0)) sets a week", systemImage: "arrow.down.circle")
                    }
                    ForEach(imbalances, id: \.strong) { item in
                        Label("\(item.strong.title) gets \(item.ratio.isFinite ? String(format: "%.1f×", item.ratio) : "far more than") \(item.weak.title.lowercased())",
                              systemImage: "scalemass")
                    }
                }
            }

            Section("Sets per week") {
                ForEach(Muscle.allCases) { muscle in
                    Button {
                        selectedMuscle = muscle
                    } label: {
                        LabeledContent {
                            Text(average[muscle, default: 0], format: .number.precision(.fractionLength(0...1)))
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        } label: {
                            Text(LocalizedStringKey(muscle.title))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Muscle balance")
        .sheet(item: $selectedMuscle) { muscle in
            MuscleProgressView(muscle: muscle, weeks: weeks)
        }
    }
}

struct MusclePeriodPicker: View {
    @Binding var weeks: Int

    var body: some View {
        Picker("Period", selection: $weeks) {
            Text("1 week").tag(1)
            Text("4 weeks").tag(4)
            Text("12 weeks").tag(12)
        }
        .pickerStyle(.segmented)
    }
}

struct MuscleHeatMap: View {
    let sets: [Muscle: Double]
    let onSelect: (Muscle) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack(alignment: .top, spacing: DesignTokens.spaceLG) {
                BodyFigure(front: true, sets: sets, onSelectMuscle: onSelect)
                BodyFigure(front: false, sets: sets, onSelectMuscle: onSelect)
            }
            .frame(height: 248)
            .frame(maxWidth: .infinity)
            HeatLegend()
            Text("Tap a muscle to see its training stats.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct HeatLegend: View {
    var body: some View {
        HStack(spacing: DesignTokens.spaceXS) {
            Text("0").font(.caption2).foregroundStyle(.secondary)
            LinearGradient(colors: [0, 2, 4, 6, 8].map { BodyFigure.color(for: Double($0)) }, startPoint: .leading, endPoint: .trailing)
                .frame(height: 8)
                .clipShape(Capsule())
            Text("\(Int(Muscle.weeklyTarget))+ sets").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// A simple stylized figure: each muscle is a rounded shape placed on a 100 × 200 grid.
struct BodyFigure: View {
    let front: Bool
    let sets: [Muscle: Double]
    var volumeThreshold: Int? = nil
    var outlinedMuscles: Set<Muscle> = []
    var onSelectMuscle: ((Muscle) -> Void)? = nil

    static func color(for weeklySets: Double) -> Color {
        let heat = MuscleBalance.heat(weeklySets)
        if heat == 0 { return Color.secondary.opacity(0.18) }
        return Color(hue: 0.33 * heat, saturation: 0.75, brightness: 0.85)   // red (little) to green (enough)
    }

    static func plannedColor(for sets: Double, threshold: Int) -> Color {
        guard sets > 0 else { return .secondary.opacity(0.18) }
        return DesignTokens.accent.opacity(0.25 + 0.75 * min(sets / Double(threshold), 1))
    }

    private func fill(for muscle: Muscle?) -> Color {
        guard let muscle else { return .secondary.opacity(0.12) }
        let count = sets[muscle, default: 0]
        if let volumeThreshold { return Self.plannedColor(for: count, threshold: volumeThreshold) }
        return Self.color(for: count)
    }

    private struct Part {
        var muscle: Muscle?
        var rect: CGRect
        var corner: CGFloat = 8
    }

    private var parts: [Part] {
        // Shared outline: head, hands, feet (no muscle), and the neck.
        var list: [Part] = [
            Part(muscle: nil, rect: CGRect(x: 40, y: 0, width: 20, height: 22), corner: 10),
            Part(muscle: .neck, rect: CGRect(x: 44, y: 22, width: 12, height: 6), corner: 2),
            Part(muscle: nil, rect: CGRect(x: 6, y: 102, width: 10, height: 12), corner: 5),
            Part(muscle: nil, rect: CGRect(x: 84, y: 102, width: 10, height: 12), corner: 5),
            Part(muscle: nil, rect: CGRect(x: 30, y: 190, width: 16, height: 8), corner: 3),
            Part(muscle: nil, rect: CGRect(x: 54, y: 190, width: 16, height: 8), corner: 3),
        ]
        if front {
            list += [
                Part(muscle: .shoulders, rect: CGRect(x: 18, y: 28, width: 16, height: 14), corner: 7),
                Part(muscle: .shoulders, rect: CGRect(x: 66, y: 28, width: 16, height: 14), corner: 7),
                Part(muscle: .chest, rect: CGRect(x: 34, y: 30, width: 32, height: 20)),
                Part(muscle: .biceps, rect: CGRect(x: 14, y: 44, width: 12, height: 26), corner: 6),
                Part(muscle: .biceps, rect: CGRect(x: 74, y: 44, width: 12, height: 26), corner: 6),
                Part(muscle: .forearms, rect: CGRect(x: 9, y: 72, width: 11, height: 28), corner: 5),
                Part(muscle: .forearms, rect: CGRect(x: 80, y: 72, width: 11, height: 28), corner: 5),
                Part(muscle: .abs, rect: CGRect(x: 38, y: 52, width: 24, height: 38), corner: 6),
                Part(muscle: .obliques, rect: CGRect(x: 30, y: 54, width: 7, height: 34), corner: 3),
                Part(muscle: .obliques, rect: CGRect(x: 63, y: 54, width: 7, height: 34), corner: 3),
                Part(muscle: .hipFlexors, rect: CGRect(x: 32, y: 92, width: 36, height: 12), corner: 5),
                Part(muscle: .quads, rect: CGRect(x: 30, y: 106, width: 13, height: 46), corner: 6),
                Part(muscle: .quads, rect: CGRect(x: 57, y: 106, width: 13, height: 46), corner: 6),
                Part(muscle: .innerThighs, rect: CGRect(x: 44, y: 106, width: 5.5, height: 34), corner: 2.5),
                Part(muscle: .innerThighs, rect: CGRect(x: 50.5, y: 106, width: 5.5, height: 34), corner: 2.5),
                Part(muscle: nil, rect: CGRect(x: 32, y: 156, width: 14, height: 32), corner: 6),
                Part(muscle: nil, rect: CGRect(x: 54, y: 156, width: 14, height: 32), corner: 6),
            ]
        } else {
            list += [
                Part(muscle: .traps, rect: CGRect(x: 32, y: 28, width: 36, height: 9), corner: 4),
                Part(muscle: .upperBack, rect: CGRect(x: 26, y: 38, width: 48, height: 11), corner: 5),
                Part(muscle: .triceps, rect: CGRect(x: 14, y: 40, width: 12, height: 30), corner: 6),
                Part(muscle: .triceps, rect: CGRect(x: 74, y: 40, width: 12, height: 30), corner: 6),
                Part(muscle: .forearms, rect: CGRect(x: 9, y: 72, width: 11, height: 28), corner: 5),
                Part(muscle: .forearms, rect: CGRect(x: 80, y: 72, width: 11, height: 28), corner: 5),
                Part(muscle: .lats, rect: CGRect(x: 30, y: 50, width: 40, height: 22), corner: 10),
                Part(muscle: .lowerBack, rect: CGRect(x: 38, y: 74, width: 24, height: 18), corner: 6),
                Part(muscle: .glutes, rect: CGRect(x: 30, y: 92, width: 40, height: 20), corner: 10),
                Part(muscle: .hamstrings, rect: CGRect(x: 30, y: 114, width: 18, height: 40), corner: 8),
                Part(muscle: .hamstrings, rect: CGRect(x: 52, y: 114, width: 18, height: 40), corner: 8),
                Part(muscle: .calves, rect: CGRect(x: 32, y: 156, width: 14, height: 32), corner: 6),
                Part(muscle: .calves, rect: CGRect(x: 54, y: 156, width: 14, height: 32), corner: 6),
            ]
            if onSelectMuscle != nil {
                list += [
                    Part(muscle: .shoulders, rect: CGRect(x: 12, y: 26, width: 14, height: 14), corner: 7),
                    Part(muscle: .shoulders, rect: CGRect(x: 74, y: 26, width: 14, height: 14), corner: 7),
                ]
            }
        }
        return list
    }

    var body: some View {
        VStack(spacing: DesignTokens.spaceXXS) {
            GeometryReader { proxy in
                let parts = parts
                let scale = min(proxy.size.width / 100, proxy.size.height / 200)
                let offsetX = (proxy.size.width - 100 * scale) / 2
                ZStack(alignment: .topLeading) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        let shape = RoundedRectangle(cornerRadius: part.corner * scale)
                        let marker = shape.fill(fill(for: part.muscle))
                            .overlay {
                                if let muscle = part.muscle, outlinedMuscles.contains(muscle) {
                                    shape.strokeBorder(Color.primary, lineWidth: 2)
                                }
                            }
                        Group {
                            if let muscle = part.muscle, let onSelectMuscle {
                                Button {
                                    onSelectMuscle(muscle)
                                } label: {
                                    marker.contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(LocalizedStringKey(muscle.title)))
                                .accessibilityValue(Text(sets[muscle, default: 0],
                                                         format: .number.precision(.fractionLength(0...1))))
                                .accessibilityHidden(muscle.isFront != front || parts[..<index].contains { $0.muscle == muscle })
                            } else {
                                marker.allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(width: part.rect.width * scale, height: part.rect.height * scale)
                        .position(x: offsetX + part.rect.midX * scale, y: part.rect.midY * scale)
                    }
                }
            }
            Text(front ? "Front" : volumeThreshold == nil ? "Back" : "Rear")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
