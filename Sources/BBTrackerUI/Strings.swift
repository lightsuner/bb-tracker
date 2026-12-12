import BBTrackerCore
import Foundation

// Тексты общего интерфейса Mac и iPhone. Английский — запасной язык.

extension L {
    // MARK: - Общее

    public static var refresh: String { tr(en: "Refresh", ru: "Обновить") }
    public static var refreshing: String { tr(en: "Refreshing…", ru: "Обновляю…") }
    public static var settings: String { tr(en: "Settings", ru: "Настройки") }
    public static var cancel: String { tr(en: "Cancel", ru: "Отмена") }
    public static var save: String { tr(en: "Save", ru: "Сохранить") }
    public static var details: String { tr(en: "Details", ru: "Подробнее") }
    public static var testData: String { tr(en: "test data", ru: "тестовые данные") }
    public static func updatedLower(_ time: String) -> String { tr(en: "updated \(time)", ru: "обновлено \(time)") }
    public static func updatedCapitalized(_ time: String) -> String { tr(en: "Updated \(time)", ru: "Обновлено \(time)") }

    // MARK: - Язык

    public static var language: String { tr(en: "Language", ru: "Язык") }
    public static func systemLanguage(_ name: String) -> String { tr(en: "System (\(name))", ru: "Как в системе (\(name))") }

    // MARK: - Итог и точки

    public static var allPointsNow: String { tr(en: "all points, as of now", ru: "по всем точкам, на сейчас") }
    public static var noPointsYet: String { tr(en: "No points yet.", ru: "Точек пока нет.") }
    public static var addPoint: String { tr(en: "Add point", ru: "Добавить точку") }
    public static var addPointEllipsis: String { tr(en: "Add point…", ru: "Добавить точку…") }
    public static var formulaFootnote: String {
        tr(en: "Point profit = (card revenue for the month − threshold) × point coefficient; your profit = point profit × your %.",
           ru: "Прибыль точки = (выручка по картам за месяц − порог) × коэффициент точки; ваша прибыль = прибыль точки × ваш %.")
    }
    public static var cupsFootnote: String { tr(en: " Cups are the number of card sales.", ru: " Чашки — число продаж по картам.") }

    // MARK: - Настройки точек

    public static var coffeePoints: String { tr(en: "Coffee points", ru: "Кофе-точки") }
    public static func thresholdShort(_ amount: String) -> String { tr(en: "threshold \(amount)", ru: "порог \(amount)") }
    public static func shareAndCoefficient(_ percent: String, _ coefficient: String) -> String {
        tr(en: "yours \(percent) · coef. \(coefficient)", ru: "ваши \(percent) · коэф. \(coefficient)")
    }
    public static func deletePointQuestion(_ name: String) -> String {
        tr(en: "Delete point “\(name)”?", ru: "Удалить точку «\(name)»?")
    }
    public static var deleteWithPassword: String { tr(en: "Delete with password", ru: "Удалить вместе с паролем") }
    public static var passwordWillBeDeleted: String {
        tr(en: "The password will be removed from the Keychain.", ru: "Пароль будет удалён из Keychain.")
    }

    // MARK: - Форма точки

    public static var newPoint: String { tr(en: "New point", ru: "Новая точка") }
    public static var pointName: String { tr(en: "Name", ru: "Название") }
    public static var moMaLogin: String { tr(en: "MoMa login", ru: "Логин MoMa") }
    public static var moMaPassword: String { tr(en: "MoMa password", ru: "Пароль MoMa") }
    public static var keepCurrentPassword: String { tr(en: "keep current", ru: "оставить прежний") }
    public static var thresholdField: String { tr(en: "Threshold, € per month", ru: "Порог, € в месяц") }
    public static var shareField: String { tr(en: "Your % of the point's profit", ru: "Ваш % от прибыли точки") }
    public static var coefficientField: String { tr(en: "Profit coefficient", ru: "Коэффициент прибыли") }
    public static func formNote(defaultCoefficient: String) -> String {
        tr(en: "Threshold — monthly revenue at which the point breaks even. Coefficient — profit per €1 of revenue above the threshold (default \(defaultCoefficient)).",
           ru: "Порог — выручка за месяц, при которой точка в нуле. Коэффициент — прибыль с €1 выручки сверх порога (по умолчанию \(defaultCoefficient)).")
    }

    // MARK: - Полоса порога, вход, периоды

    public static func revenueOfThreshold(_ revenue: String, _ threshold: String) -> String {
        tr(en: "Revenue \(revenue) of threshold \(threshold)", ru: "Выручка \(revenue) из порога \(threshold)")
    }
    public static var authOK: String { tr(en: "Signed in to MoMa", ru: "Вход в MoMa прошёл") }
    public static var authNoCredentials: String { tr(en: "No login or password", ru: "Нет логина или пароля") }
    public static var authUnknown: String { tr(en: "Sign-in not checked yet", ru: "Вход ещё не проверялся") }

    public static func period(_ period: SalesPeriod) -> String {
        switch period {
        case .today: return tr(en: "Today", ru: "Сегодня")
        case .yesterday: return tr(en: "Yesterday", ru: "Вчера")
        case .thisWeek: return tr(en: "This week", ru: "Эта неделя")
        case .lastWeek: return tr(en: "Last week", ru: "Прошлая неделя")
        case .thisMonth: return tr(en: "This month", ru: "Этот месяц")
        case .lastMonth: return tr(en: "Last month", ru: "Прошлый месяц")
        }
    }

    // MARK: - Карточка и подробности точки

    /// После текста вид рисует значок чашки (SF Symbol): эмодзи ☕ на iPhone может не отрисоваться.
    public static func todaySummary(_ revenue: String, _ cups: String) -> String {
        tr(en: "today \(revenue) · \(cups)", ru: "сегодня \(revenue) · \(cups)")
    }
    public static func yourShareHelp(_ percent: String) -> String {
        tr(en: "Your \(percent) of the point's profit for the month", ru: "Ваши \(percent) от прибыли точки за месяц")
    }
    public static func silentHelp(_ short: Int, _ long: Int) -> String {
        tr(en: "Silent: 1–24 h — \(short), over 24 h — \(long)", ru: "Молчат: 1–24 ч — \(short), больше 24 ч — \(long)")
    }
    public static func convertedAtECB(_ currencies: String) -> String {
        tr(en: "\(currencies) → € at the ECB rate", ru: "\(currencies) → € по курсу ЕЦБ")
    }
    public static func aboveThreshold(_ amount: String) -> String {
        tr(en: "\(amount) above threshold", ru: "порог пройден на \(amount)")
    }
    public static func toThreshold(_ amount: String) -> String { tr(en: "\(amount) to threshold", ru: "до порога \(amount)") }
    public static func pointProfitLine(_ profit: String, _ percent: String, _ share: String) -> String {
        tr(en: "point profit \(profit) × \(percent) = \(share)", ru: "прибыль точки \(profit) × \(percent) = \(share)")
    }
    public static func lastMonthByFormula(_ amount: String) -> String {
        tr(en: "last month by the formula: \(amount)", ru: "прошлый месяц по формуле: \(amount)")
    }
    public static var compareWithPayout: String {
        tr(en: "Compare with the actual payout for last month", ru: "Сравните с фактической выплатой за прошлый месяц")
    }
    public static var revenueColumn: String { tr(en: "Revenue", ru: "Выручка") }
    public static var cupsColumn: String { tr(en: "Cups", ru: "Чашек") }
    public static var averageColumn: String { tr(en: "Avg. sale", ru: "Чек") }
    public static var machinesTotal: String { tr(en: "Machines in total", ru: "Всего автоматов") }
    public static var machinesOnline: String { tr(en: "Online in the last hour", ru: "На связи за последний час") }
    public static var machinesSilentShort: String { tr(en: "Silent 1–24 h", ru: "Молчат 1–24 ч") }
    public static var machinesSilentLong: String { tr(en: "Silent over 24 h", ru: "Молчат больше 24 ч") }

    // MARK: - Как посчитать порог и коэффициент

    public enum Help {
        public static var thresholdTitle: String { tr(en: "Threshold", ru: "Порог") }
        public static var thresholdText: String {
            tr(en: "Monthly revenue (incl. VAT) at which the point breaks even: everything above is profit, below is a loss.",
               ru: "Выручка за месяц (с НДС), при которой точка работает в ноль: всё, что выше, — прибыль, ниже — убыток.")
        }
        public static var thresholdFormula: String {
            tr(en: "threshold = fixed costs per month ÷ coefficient", ru: "порог = постоянные расходы в месяц ÷ коэффициент")
        }
        public static var fixedCostsWhere: String {
            tr(en: "Fixed costs are in Best Barista, at bestbarista.net:", ru: "Постоянные расходы — в Best Barista, сайт bestbarista.net:")
        }
        public static var poolExpenses: String {
            tr(en: "investment group → expenses: Pool expenses — service, accountant, fuel, warehouse, car, logistics;",
               ru: "инвест-группа → расходы: Pool expenses — сервис, бухгалтер, топливо, склад, машина, логистика;")
        }
        public static var pointExpenses: String {
            tr(en: "the page of each coffee point in the group: Rent, Internet, Subscription PT — add them up across all points.",
               ru: "страница каждой кофейни группы: Rent, Internet, Subscription PT — сложите по всем кофейням.")
        }
        public static func thresholdExample(_ fixed: String, _ coefficient: String, _ threshold: String) -> String {
            tr(en: "Example: fixed \(fixed) ÷ \(coefficient) = threshold \(threshold).",
               ru: "Пример: постоянные \(fixed) ÷ \(coefficient) = порог \(threshold).")
        }
        public static var coefficientTitle: String { tr(en: "Coefficient", ru: "Коэффициент") }
        public static var coefficientText: String {
            tr(en: "How much profit €1 of revenue above the threshold brings: revenue without VAT minus variable costs.",
               ru: "Сколько прибыли приносит €1 выручки сверх порога: выручка без НДС минус переменные расходы.")
        }
        public static var coefficientFormula: String {
            tr(en: "coefficient = 1 ÷ (1 + VAT) − variable costs", ru: "коэффициент = 1 ÷ (1 + НДС) − переменные расходы")
        }
        public static func vatExamples(_ vatSK: String, _ coefSK: String, _ vatCZ: String, _ coefCZ: String) -> String {
            tr(en: "VAT \(vatSK) (Slovakia) → \(coefSK), \(vatCZ) (Czechia) → \(coefCZ);",
               ru: "НДС \(vatSK) (Словакия) → \(coefSK), \(vatCZ) (Чехия) → \(coefCZ);")
        }
        public static func variableCosts(_ acquiring: String, _ low: String, _ high: String) -> String {
            tr(en: "variable — coffee, milk, cups, card acquiring \(acquiring): usually \(low)–\(high) of revenue.",
               ru: "переменные — кофе, молоко, стаканы, эквайринг \(acquiring): обычно \(low)–\(high) выручки.")
        }
        public static func usualCoefficient(_ low: String, _ high: String, _ fallback: String) -> String {
            tr(en: "It usually comes to \(low)–\(high). If unsure, keep \(fallback).",
               ru: "Обычно выходит \(low)–\(high). Не знаете — оставьте \(fallback).")
        }
        public static var checkTitle: String { tr(en: "Check against reports", ru: "Проверка по отчётам") }
        public static var checkText: String {
            tr(en: "Take two ordinary months from the Best Barista report (no one-off expenses and no loss carried over from the previous month): the revenue and profit of the whole point, not your part.",
               ru: "Возьмите из отчёта Best Barista два обычных месяца (без разовых расходов и без убытка прошлого месяца): выручку и прибыль точки целиком, не вашу часть.")
        }
        public static var checkFormula: String {
            tr(en: "coefficient = profit difference ÷ revenue difference\nthreshold = revenue₁ − profit₁ ÷ coefficient",
               ru: "коэффициент = разница прибыли ÷ разница выручки\nпорог = выручка₁ − прибыль₁ ÷ коэффициент")
        }
        public static var checkCaveat: String {
            tr(en: "The app counts card revenue from MoMa and knows nothing about one-off expenses or carried-over losses — in such months the payout will be lower.",
               ru: "Приложение считает выручку по картам из MoMa и не знает о разовых расходах и переносе убытка — в такие месяцы выплата будет ниже.")
        }
    }

    // MARK: - Виджет iPhone

    public enum Widget {
        public static var name: String { tr(en: "Your profit", ru: "Ваша прибыль") }
        public static var description: String {
            tr(en: "Profit for the current month across all points. Refreshes on its own about every 30 minutes.",
               ru: "Прибыль за текущий месяц по всем точкам. Обновляется сам примерно раз в 30 минут.")
        }
        public static var openApp: String {
            tr(en: "Open BB Tracker to load the data", ru: "Откройте BB Tracker, чтобы загрузить данные")
        }
        public static var yourProfit: String { tr(en: "your profit", ru: "ваша прибыль") }
        public static func outdated(_ time: String) -> String { tr(en: "outdated, \(time)", ru: "устарело, \(time)") }
        public static var noPointData: String { tr(en: "No point data", ru: "Нет данных по точкам") }
        public static func more(_ count: String) -> String { tr(en: "\(count) more", ru: "ещё \(count)") }
        /// Подпись дроби `7/11` для VoiceOver: «7 из 11 в плюсе».
        public static func inProfit(_ count: String, of total: String) -> String {
            tr(en: "\(count) of \(total) in profit", ru: "\(count) из \(total) в плюсе")
        }
    }
}
