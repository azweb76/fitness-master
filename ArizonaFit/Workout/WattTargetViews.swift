import SwiftUI

/// Sets the watts to hold: where they start and where they end. The same number in both is a steady target.
struct WattTargetFields: View {
    @Binding var target: WattTarget?
    /// The watts a new target starts with.
    let start: Int

    var body: some View {
        Toggle("Target watts", isOn: Binding(get: { target != nil }, set: { target = $0 ? WattTarget(start) : nil }))
        if let shown = target {
            NumberField("Start watts", value: Binding(get: { target?.start ?? shown.start }, set: { target?.setStart($0) }),
                        unit: "W", step: WattTarget.step, range: WattTarget.range)
            NumberField("End watts", value: Binding(get: { (target ?? shown).end ?? (target ?? shown).start }, set: { target?.setEnd($0) }),
                        unit: "W", step: WattTarget.step, range: WattTarget.range)
        }
    }
}

extension WattTargetFields {
    init(target: Binding<WattTarget?>, machine: RogueEchoMachine) {
        self.init(target: target, start: GameConfiguration.defaultSteadyWatts(for: machine))
    }
}

/// The target during a set, with − and +, and how the live watts compare. A ramp moves as a whole.
struct WattTargetCard: View {
    @Binding var target: WattTarget?
    let machine: RogueEchoMachine
    /// Where a ramp is right now.
    let targetNow: Double?
    /// Nil without a reading.
    let watts: Int?

    var body: some View {
        if let target {
            let now = targetNow ?? Double(target.start)
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                HStack(spacing: DesignTokens.spaceXS) {
                    Stepper {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Target \("\(Int(now.rounded())) W")").font(.headline).monospacedDigit()
                            if target.isRamp { Text(target.text).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                        }
                        .accessibilityElement(children: .combine)
                    } onIncrement: {
                        self.target?.shift(up: true)
                    } onDecrement: {
                        self.target?.shift(up: false)
                    }
                    Button { self.target = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove target")
                }
                if let watts {
                    bar(Double(watts), now)
                    status(WattTarget.status(watts: Double(watts), target: now)).font(.subheadline.weight(.semibold))
                }
            }
            .fmCard()
        } else {
            Button("Target watts", systemImage: "bolt") { target = WattTarget(GameConfiguration.defaultSteadyWatts(for: machine)) }
                .font(.subheadline)
        }
    }

    /// Fills with your watts. The line is the target.
    private func bar(_ watts: Double, _ target: Double) -> some View {
        let isHeld = WattTarget.status(watts: watts, target: target) == .onTarget
        return GeometryReader { proxy in
            let width = proxy.size.width, limit = target * 2
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2)).frame(height: 12)
                Capsule().fill(isHeld ? Color.green : .orange).frame(width: width * min(watts / limit, 1), height: 12)
                Rectangle().fill(Color.primary).frame(width: 3, height: 20).offset(x: width / 2 - 1.5)
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func status(_ status: WattTarget.Status) -> some View {
        switch status {
        case .onTarget: Label("On target", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .above: Label("Ease off", systemImage: "arrow.down.circle.fill").foregroundStyle(.orange)
        case .below: Label("Pick it up", systemImage: "arrow.up.circle.fill").foregroundStyle(.blue)
        }
    }
}
