import BBTrackerCore
import SwiftUI

/// Поле для числа, которое передаёт значение сразу при вводе каждой цифры.
///
/// Обычный `TextField(value:format:)` обновляет значение только при потере фокуса или Return.
/// На цифровой клавиатуре iPhone Return нет, и при нажатии «Сохранить» последнее введённое
/// число терялось. Здесь значение обновляется на каждое нажатие; внешние изменения (степпер)
/// тоже показываются в поле.
public struct DecimalField: View {
    private let title: String
    @Binding private var value: Double?
    private let maxFractionDigits: Int
    @State private var text: String?

    public init(_ title: String = "", value: Binding<Double?>, maxFractionDigits: Int = 3) {
        self.title = title
        self._value = value
        self.maxFractionDigits = maxFractionDigits
    }

    /// Для обязательных чисел (порог): пустое поле не меняет значение.
    public init(_ title: String = "", value: Binding<Double>, maxFractionDigits: Int = 3) {
        self.init(title, value: Binding<Double?>(
            get: { value.wrappedValue },
            set: { if let new = $0 { value.wrappedValue = new } }
        ), maxFractionDigits: maxFractionDigits)
    }

    public var body: some View {
        TextField(title, text: Binding(
            get: {
                // Пока введённый текст означает текущее значение — показываем его как есть
                // (например, «0,» в процессе ввода). Иначе значение поменяли снаружи.
                if let text, DecimalInput.parse(text) == value || (text.isEmpty && value == nil) { return text }
                return DecimalInput.format(value, maxFractionDigits: maxFractionDigits)
            },
            set: { new in
                text = new
                value = DecimalInput.parse(new)
            }
        ))
    }
}
