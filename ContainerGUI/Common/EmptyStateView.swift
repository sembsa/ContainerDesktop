import SwiftUI

/// Reusable empty-state placeholder for list sections.
struct EmptyStateView<Actions: View>: View {
    let symbol: String
    let title: String
    var message: String? = nil
    var tint: Color = .secondary
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 44))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint.gradient)
            Text(title)
                .font(.title3.weight(.medium))
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            actions
                .buttonStyle(.glassProminent)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

extension EmptyStateView where Actions == Button<Text>? {
    init(
        symbol: String,
        title: String,
        message: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
        tint: Color = .secondary
    ) {
        self.init(symbol: symbol, title: title, message: message, tint: tint) {
            if let actionTitle, let action { Button(actionTitle, action: action) }
        }
    }
}

/// Placeholder for sections not yet implemented in this build stage.
struct PlaceholderSectionView: View {
    let section: AppModel.Section

    var body: some View {
        EmptyStateView(
            symbol: section.symbol,
            title: section.title,
            message: String(localized: "Ta sekcja zostanie udostępniona w kolejnym etapie.")
        )
        .navigationTitle(section.title)
    }
}
