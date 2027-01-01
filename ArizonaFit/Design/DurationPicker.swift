import SwiftUI

/// One way to set a length of time: the current value, − and + beside it, and a row of quick picks.
/// VoiceOver reads the value and can swipe up or down to change it. An optional "none" pick (such as
/// Full workout) stands for no value, above the longest one.
struct DurationPicker: View {
    enum Unit {
        /// The value is in seconds and shows as 1:30.
        case clock
        /// The value is in minutes and shows as 10 min.
        case minutes
    }

    let title: LocalizedStringKey
    @Binding var value: Int?
    let steps: DurationSteps
    var unit: Unit = .clock
    /// Shown for a nil value, and offered as the last quick pick.
    var noneTitle: LocalizedStringKey?
    /// Opens a way to type an exact value, offered after the quick picks.
    var onExactEntry: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                    titleAndValue
                    HStack(spacing: DesignTokens.spaceMD) { minusButton; plusButton }
                }
            } else {
                HStack(spacing: DesignTokens.spaceXS) {
                    titleAndValue
                    minusButton
                    plusButton
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignTokens.spaceXS) {
                    ForEach(steps.quickPicks, id: \.self) { pick in
                        chip(text: Text(Self.text(for: pick, unit: unit)), spoken: Self.spoken(pick, unit: unit),
                             selected: value == pick) { value = pick }
                    }
                    if let noneTitle {
                        chip(text: Text(noneTitle), spoken: nil, selected: value == nil) { value = nil }
                    }
                    if let onExactEntry {
                        Button(action: onExactEntry) {
                            Label("Exact time", systemImage: "keyboard").font(.subheadline)
                                .padding(.horizontal, DesignTokens.spaceSM).padding(.vertical, DesignTokens.spaceXS)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var titleAndValue: some View {
        // The value goes under a title too long to share its line, so neither breaks mid-word.
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                Spacer(minLength: DesignTokens.spaceXS)
                valueText.font(.body.weight(.semibold)).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(title)
                valueText.font(.body.weight(.semibold)).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(spokenValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: increase()
            case .decrement: decrease()
            @unknown default: break
            }
        }
    }

    private var valueText: Text {
        if let value { return Text(Self.text(for: value, unit: unit)) }
        return Text(noneTitle ?? "—")
    }

    private var spokenValue: Text {
        if let value { return Text(Self.spoken(value, unit: unit)) }
        return Text(noneTitle ?? "—")
    }

    private var minusButton: some View {
        Button(action: decrease) {
            Image(systemName: "minus.circle.fill").font(.title2)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(Self.decreased(value, steps: steps, hasNone: noneTitle != nil) == .unchanged)
        // Named after its picker, since a screen can have more than one.
        .accessibilityLabel(Text("\(Text(title)), \(Text("Shorter"))"))
        .accessibilityValue(spokenValue)
    }

    private var plusButton: some View {
        Button(action: increase) {
            Image(systemName: "plus.circle.fill").font(.title2)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(Self.increased(value, steps: steps, hasNone: noneTitle != nil) == .unchanged)
        // Named after its picker, since a screen can have more than one.
        .accessibilityLabel(Text("\(Text(title)), \(Text("Longer"))"))
        .accessibilityValue(spokenValue)
    }

    private func chip(text: Text, spoken: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            text.font(.subheadline.weight(selected ? .semibold : .regular)).monospacedDigit()
                .padding(.horizontal, DesignTokens.spaceSM).padding(.vertical, DesignTokens.spaceXS)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? DesignTokens.accent : Color.secondary.opacity(0.15), in: Capsule())
                .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(spoken.map { Text($0) } ?? text)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func increase() {
        if case .changed(let next) = Self.increased(value, steps: steps, hasNone: noneTitle != nil) { value = next }
    }

    private func decrease() {
        if case .changed(let next) = Self.decreased(value, steps: steps, hasNone: noneTitle != nil) { value = next }
    }

    enum Move: Equatable {
        case unchanged
        case changed(Int?)
    }

    /// + goes one step up; past the longest value it reaches the "none" pick, when there is one.
    static func increased(_ value: Int?, steps: DurationSteps, hasNone: Bool) -> Move {
        guard let value else { return .unchanged }
        if let next = steps.increased(from: value) { return .changed(next) }
        return hasNone ? .changed(nil) : .unchanged
    }

    /// − goes one step down; from the "none" pick it goes to the longest value.
    static func decreased(_ value: Int?, steps: DurationSteps, hasNone: Bool) -> Move {
        guard let value else {
            guard hasNone, let longest = steps.longestValue else { return .unchanged }
            return .changed(longest)
        }
        return steps.decreased(from: value).map { .changed($0) } ?? .unchanged
    }

    static func text(for value: Int, unit: Unit) -> String {
        switch unit {
        case .clock: return ActiveWorkoutView.clock(TimeInterval(value))
        case .minutes: return String(localized: "\(value) min")
        }
    }

    /// What VoiceOver says, such as "1 minute, 30 seconds", in the phone's language.
    static func spoken(_ value: Int, unit: Unit) -> String {
        let seconds = unit == .clock ? value : value * 60
        return Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}

extension DurationSteps {
    /// The top of a fixed list, or nil for an open-ended grid.
    var longestValue: Int? {
        if case .values(let values) = grid { return values.max() }
        return nil
    }
}

extension DurationPicker {
    /// For a value that always has a length.
    init(_ title: LocalizedStringKey, seconds: Binding<Int>, steps: DurationSteps,
         onExactEntry: (() -> Void)? = nil) {
        self.init(title: title,
                  value: Binding(get: { seconds.wrappedValue }, set: { if let new = $0 { seconds.wrappedValue = new } }),
                  steps: steps, unit: .clock, noneTitle: nil, onExactEntry: onExactEntry)
    }
}
