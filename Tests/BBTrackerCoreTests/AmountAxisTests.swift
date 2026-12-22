import BBTrackerCore
import Testing

@Suite("Ось сумм")
struct AmountAxisTests {
    @Test("Круглые границы, ноль на оси", arguments: [
        ([44.2, 76.8], 0.0...80),
        ([-1_708.0, -327], -2_000.0...0),
        ([-327.0, 527], -500.0...750),
        ([0.0, 0], 0.0...1),
        ([], 0.0...1),
        ([.nan, 10], 0.0...10),
    ])
    func domain(values: [Double], expected: ClosedRange<Double>) {
        #expect(AmountAxis.domain(for: values) == expected)
    }

    @Test("Данные всегда внутри оси", arguments: [0.3, 1, 7.7, 99.99, 1_250, 48_000])
    func contains(value: Double) {
        #expect(AmountAxis.domain(for: [value]).contains(value))
        #expect(AmountAxis.domain(for: [-value]).contains(-value))
    }
}
