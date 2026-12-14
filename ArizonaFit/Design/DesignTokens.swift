import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// HIG-aligned design tokens — Music / Fitness restraint, system materials, SF Pro.
enum DesignTokens {
    static let accent = Color.accentColor

    static let spaceXXS: CGFloat = 4
    static let spaceXS: CGFloat = 8
    static let spaceSM: CGFloat = 12
    static let spaceMD: CGFloat = 16
    static let spaceLG: CGFloat = 24
    static let spaceXL: CGFloat = 32

    /// Continuous corner radius matching system grouped cards.
    static let cornerRadius: CGFloat = 12

    // Semantic feedback — system hues, not neon.
    static let complete = Color.green
    static let missed = Color.red
    static let partial = Color.orange
    static let planned = Color.accentColor.opacity(0.35)

    enum TypeStyle {
        static let hero = Font.largeTitle.weight(.bold)
        static let title = Font.title2.weight(.semibold)
        static let body = Font.body
        static let caption = Font.caption
    }

    static var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color.gray.opacity(0.08)
        #endif
    }

    static var secondaryGroupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color.gray.opacity(0.12)
        #endif
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(DesignTokens.spaceMD)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignTokens.secondaryGroupedBackground, in: RoundedRectangle(cornerRadius: DesignTokens.cornerRadius, style: .continuous))
    }
}

extension View {
    func fmCard() -> some View {
        modifier(CardBackground())
    }
}

