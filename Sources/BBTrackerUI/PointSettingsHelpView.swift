import BBTrackerCore
import SwiftUI

/// Как посчитать порог и коэффициент точки и где взять цифры. Форма точки на Mac (всплывающее окно)
/// и на iPhone (отдельный экран). Без данных конкретных точек: пример — круглые числа.
public struct PointSettingsHelpView: View {
    public init() {}

    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    private let exampleFixed = 6_000.0
    private var coefficient: Double { ProfitFormula.defaultProfitPerEuro }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section(L.Help.thresholdTitle) {
                Text(L.Help.thresholdText)
                formula(L.Help.thresholdFormula)
                Text(L.Help.fixedCostsWhere)
                bullet(L.Help.poolExpenses)
                bullet(L.Help.pointExpenses)
                Text(L.Help.thresholdExample(Money.eur(exampleFixed), Money.coefficient(coefficient), Money.eur(exampleFixed / coefficient)))
                    .foregroundStyle(.secondary)
            }

            section(L.Help.coefficientTitle) {
                Text(L.Help.coefficientText)
                formula(L.Help.coefficientFormula)
                bullet(L.Help.vatExamples(Money.percent(23), Money.coefficient(ProfitFormula.cents(1 / 1.23)),
                                          Money.percent(21), Money.coefficient(ProfitFormula.cents(1 / 1.21))))
                bullet(L.Help.variableCosts(Money.percent(3.5), Money.percent(24), Money.percent(26)))
                Text(L.Help.usualCoefficient(Money.coefficient(0.55), Money.coefficient(0.58), Money.coefficient(coefficient)))
                    .foregroundStyle(.secondary)
            }

            section(L.Help.checkTitle) {
                Text(L.Help.checkText)
                formula(L.Help.checkFormula)
                Text(L.Help.checkCaveat)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            content()
        }
    }

    private func formula(_ text: String) -> some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•")
            Text(text)
        }
    }
}
