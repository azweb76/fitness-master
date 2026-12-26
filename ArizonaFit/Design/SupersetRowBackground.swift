import SwiftUI

extension View {
    func supersetRowBackground(start: Bool = false, end: Bool = false) -> some View {
        listRowBackground(SupersetRowBackground(start: start, end: end))
    }
}

private struct SupersetRowBackground: View {
    let start: Bool
    let end: Bool

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: start ? DesignTokens.spaceXS : 0,
            bottomLeadingRadius: end ? DesignTokens.spaceXS : 0,
            bottomTrailingRadius: end ? DesignTokens.spaceXS : 0,
            topTrailingRadius: start ? DesignTokens.spaceXS : 0
        )
        shape.fill(DesignTokens.accent.opacity(0.10))
            .overlay(alignment: .leading) {
                Rectangle().fill(DesignTokens.accent.opacity(0.55)).frame(width: 3)
            }
            .overlay(alignment: .bottom) {
                if end {
                    Rectangle().fill(DesignTokens.accent.opacity(0.55)).frame(height: 2)
                }
            }
            .clipShape(shape)
            .padding(.bottom, end ? DesignTokens.spaceXXS : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
