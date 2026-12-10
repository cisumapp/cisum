import SwiftUI

/// Rechords is always dark navy and gold (see RechordsView), so its colours live here, not in the adaptive DesignTokens.
/// ponytail: DesignTokens is in the protected Aesthetics module; move these there if Aarav wants them shared.
enum RechordsPalette {
    static let gold = Color(red: 185 / 255, green: 152 / 255, blue: 90 / 255)
    static let card = Color(red: 40 / 255, green: 43 / 255, blue: 58 / 255)
    static let text = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.6)

    static func tint(_ tier: TenureTier) -> Color {
        switch tier {
        case .bronze: Color(red: 0.80, green: 0.50, blue: 0.20)
        case .silver: Color(red: 0.75, green: 0.77, blue: 0.80)
        case .gold: Color(red: 0.90, green: 0.72, blue: 0.30)
        case .platinum: Color(red: 0.60, green: 0.85, blue: 0.88)
        case .diamond: Color(red: 0.45, green: 0.80, blue: 1.00)
        }
    }
}
