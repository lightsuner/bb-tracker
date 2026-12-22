import BBTrackerCore
import Testing

@Suite("Столбцы по точкам")
struct DivergingBarTests {
    @Test("Минус и плюс — в разные стороны от общего нуля")
    func mixed() {
        let values = [-100.0, 300]
        let minus = DivergingBarLayout(value: -100, in: values)
        #expect(minus.zero == 0.25 && minus.start == 0 && minus.length == 0.25)
        let plus = DivergingBarLayout(value: 300, in: values)
        #expect(plus.zero == 0.25 && plus.start == 0.25 && plus.length == 0.75)
    }

    @Test("Все в плюсе — ноль слева, все в минусе — ноль справа")
    func oneSided() {
        #expect(DivergingBarLayout(value: 50, in: [50, 100]) == DivergingBarLayout(value: 50, in: [100]))
        #expect(DivergingBarLayout(value: 50, in: [50, 100]).zero == 0)
        let minus = DivergingBarLayout(value: -50, in: [-50, -200])
        #expect(minus.zero == 1 && minus.start == 0.75 && minus.length == 0.25)
    }

    @Test("Одни нули и пустой список — столбца нет", arguments: [[], [0.0, 0]])
    func empty(values: [Double]) {
        #expect(DivergingBarLayout(value: 0, in: values).length == 0)
    }
}
