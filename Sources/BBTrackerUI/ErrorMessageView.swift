import BBTrackerCore
import SwiftUI

/// Ошибка для человека: понятный текст красным, технические подробности — под «Подробнее»
/// (в компактном виде — во всплывающей подсказке на Mac).
public struct ErrorMessageView: View {
    let error: UserError
    let compact: Bool
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(_ error: UserError, compact: Bool = false) {
        self.error = error
        self.compact = compact
    }

    public var body: some View {
        if compact {
            Text(error.message)
                .font(.caption2)
                .foregroundStyle(Palette.negativeText)
                .lineLimit(3)
                .help(error.details ?? error.message)
                .accessibilityIdentifier("errorMessage")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(error.message).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .foregroundStyle(Palette.negativeText)
                .accessibilityIdentifier("errorMessage")
                if let details = error.details, !details.isEmpty {
                    DisclosureGroup(L.details) {
                        Text(details)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
    }
}
