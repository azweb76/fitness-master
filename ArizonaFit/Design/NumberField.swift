import SwiftUI

/// A number you can type, with − and + beside it. The text is the caller's, which decides what it means.
struct SteppedTextField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var unit: String?
    var step = 1.0
    let range: ClosedRange<Double>
    /// What the first tap on an empty field gives.
    let start: Double
    var fractionDigits = 0
    var placeholder: LocalizedStringKey = "—"
    var onFocus: ((Bool) -> Void)?

    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Very large text leaves no room beside the name.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.spaceXS))
            : AnyLayout(HStackLayout(spacing: DesignTokens.spaceXS))
        layout {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            HStack(spacing: DesignTokens.spaceXS) {
                TextField(placeholder, text: $text)
                    .keyboardType(fractionDigits == 0 ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(minWidth: 44, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 96)
                    .accessibilityLabel(Text(title))
                    .focused($isFocused)
                    .onChange(of: isFocused) { _, focused in onFocus?(focused) }
                    .toolbar {
                        // Number pads have no return key. Only the field being typed in adds the button, so there's one.
                        if isFocused {
                            ToolbarItemGroup(placement: .keyboard) {
                                Spacer()
                                Button("Done") { isFocused = false }
                            }
                        }
                    }
                if let unit { Text(unit).foregroundStyle(.secondary).fixedSize() }
                button(up: false)
                button(up: true)
            }
        }
    }

    private func button(up: Bool) -> some View {
        let value = NumberStep.value(text)
        return Button {
            text = NumberStep.text(NumberStep.stepped(NumberStep.value(text), up: up, by: step, in: range, startingAt: start),
                                   fractionDigits: fractionDigits)
        } label: {
            Image(systemName: up ? "plus.circle.fill" : "minus.circle.fill").font(.title2)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        // Borderless, so a tap in a list row reaches only this button.
        .buttonStyle(.borderless)
        .buttonRepeatBehavior(.enabled)
        .disabled(value.map { up ? $0 >= range.upperBound : $0 <= range.lowerBound } ?? false)
        // Named after its field, since a screen can have more than one.
        .accessibilityLabel(Text("\(Text(title)), \(Text(up ? "More" : "Less"))"))
        .accessibilityValue(Text(text))
    }
}

/// The same for a number. It's saved as it's typed. Nil is an empty field.
struct NumberField: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    var unit: String?
    var step = 1.0
    let range: ClosedRange<Double>
    let start: Double
    var fractionDigits = 0
    var placeholder: LocalizedStringKey = "—"

    @State private var typed: String?
    @State private var isFocused = false
    /// The saved number after the last edit here, which can be held to a range.
    @State private var settled: Double?

    private var formatted: String { value.map { NumberStep.text($0, fractionDigits: fractionDigits) } ?? "" }

    var body: some View {
        SteppedTextField(title: title, text: Binding(get: { typed ?? formatted }, set: { text in
            // SwiftUI can write back what it was given. That isn't an edit, and it would round the saved number.
            guard text != (typed ?? formatted) else { return }
            typed = text
            value = NumberStep.value(text)
            settled = value
            if !isFocused { typed = nil }
        }), unit: unit, step: step, range: range, start: start, fractionDigits: fractionDigits, placeholder: placeholder) { focused in
            // What was typed stays as it is until the field lets go. Then it shows what was saved.
            isFocused = focused
            if !focused { typed = nil }
        }
        // Changed from somewhere else, such as a quick pick.
        .onChange(of: value) { _, new in
            if let typed, new != settled, new != NumberStep.value(typed) { self.typed = nil }
        }
    }
}

extension NumberField {
    /// For a number that's always there. An empty field keeps the last one.
    init(_ title: LocalizedStringKey, value: Binding<Int>, unit: String? = nil, step: Double = 1, range: ClosedRange<Int>) {
        self.init(title: title,
                  value: Binding(get: { Double(value.wrappedValue) }, set: { new in
                      if let new { value.wrappedValue = Int(new.clamped(to: Double(range.lowerBound)...Double(range.upperBound))) }
                  }),
                  unit: unit, step: step, range: Double(range.lowerBound)...Double(range.upperBound), start: Double(value.wrappedValue))
    }

    /// For a whole number that can be empty.
    init(_ title: LocalizedStringKey, whole value: Binding<Int?>, unit: String? = nil, step: Double = 1,
         range: ClosedRange<Int>, start: Int) {
        self.init(title: title,
                  value: Binding(get: { value.wrappedValue.map(Double.init) },
                                 // Typed numbers outside the range stay, and the screen's own check says so.
                                 set: { new in value.wrappedValue = new.flatMap { Int(exactly: $0.rounded()) } }),
                  unit: unit, step: step, range: Double(range.lowerBound)...Double(range.upperBound), start: Double(start))
    }
}
