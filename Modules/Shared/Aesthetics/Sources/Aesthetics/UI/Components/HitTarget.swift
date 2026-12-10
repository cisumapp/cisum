import SwiftUI

/// The system's plain button, with its whole frame tappable.
///
/// `.plain` only hit-tests the pixels a label draws, so a transparent gap, the padding around a
/// glyph or the space between a row's texts was dead. A button takes taps over the rectangle it
/// lays out, whatever it draws inside it.
public struct CisumPlainButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            #if os(iOS)
            .opacity(configuration.isPressed ? 0.6 : 1)
            #endif
    }
}

public extension ButtonStyle where Self == CisumPlainButtonStyle {
    /// `.plain` with the whole frame tappable.
    static var cisumPlain: CisumPlainButtonStyle { CisumPlainButtonStyle() }
}

public extension View {
    /// A tappable frame for an icon-only control: at least 44 pt square on a phone (Apple's
    /// minimum for a touch target), the whole rectangle rather than just the glyph. The Mac's
    /// pointer is precise, so it only takes the rectangle.
    ///
    /// Put it on the label's content, inside the `Button` or `Menu`.
    func tapTarget() -> some View {
        #if os(iOS)
        frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        #else
        contentShape(.rect)
        #endif
    }
}
