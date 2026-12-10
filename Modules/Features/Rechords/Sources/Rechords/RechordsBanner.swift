import SwiftUI

/// Entry point card for Home: a record sleeve with the Rechords name.
public struct RechordsBanner: View {
    let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Record().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("cisum Rechords").font(.headline)
                    Text("Your listening recap").font(.subheadline).foregroundStyle(RechordsPalette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(RechordsPalette.textSecondary)
            }
            .foregroundStyle(RechordsPalette.gold)
            .padding(16)
            .background(RechordsPalette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }
}

private struct Record: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.85))
            ForEach([0.9, 0.75, 0.6], id: \.self) { scale in
                Circle().stroke(RechordsPalette.gold.opacity(0.25), lineWidth: 1).scaleEffect(scale)
            }
            Circle().fill(RechordsPalette.gold).scaleEffect(0.3)
            Circle().fill(Color.black).scaleEffect(0.06)
        }
    }
}
