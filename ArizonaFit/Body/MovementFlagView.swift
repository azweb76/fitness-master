import SwiftUI

extension View {
    func labeledForMovement(_ flags: MovementFlags) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            self.opacity(flags.isEmpty ? 1 : 0.55)
            if !flags.isEmpty {
                HStack(spacing: DesignTokens.spaceXS) {
                    ForEach(flags.labels, id: \.self) { label in
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }
            }
        }
    }
}
