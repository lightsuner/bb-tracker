# AGENTS.md — BBTracker

Инструкции для ИИ-агентов (Claude Code, Codex и др.), которые работают с этим репозиторием.

## Что это

BBTracker — приложение для macOS в строке меню: выручка кофе-точек из MoMa и доля владельца в прибыли за месяц. Swift 6 + SwiftUI, macOS 13+, Universal (arm64 + x86_64), без сторонних зависимостей. Есть версия для iPhone (iOS 17+): `iOS/BBTracker.xcodeproj`, общие `BBTrackerCore` и `BBTrackerUI`; план и статус — [docs/ios-plan.md](docs/ios-plan.md).

**Название на экране — «BB Tracker»** (Mac и iPhone: Dock, окна, меню, `CFBundleName`, на диске — «BB Tracker.app»). Исполняемый файл в «BB Tracker.app» тоже «BB Tracker» (его имя macOS показывает в запросе доступа к Keychain), запись в Keychain — «BB Tracker». BBTracker — внутреннее имя проекта (модули, цели, продукт пакета, скрипты, переменные `BBTRACKER_*`); старое имя BBBar в коде и документах не использовать. Исключения: старое название локального сертификата «BBBar Local Signing» в `build-app.sh` (запасной вариант, если нового нет) и шаблон `pkill` в `install.sh`.

Как приложение должно работать — [docs/spec.md](docs/spec.md).

`docs/spec.md`, `docs/ios-plan.md`, `docs/moma/`, `docs/README.md` — только локально (в `.gitignore`, из истории git удалены): читать и обновлять можно, в репозиторий не добавлять. В репозитории из `docs/` — только `profit-model.md` (+ `profit-model.ru.md`), `development.md` и `images/`. Откуда формула — [docs/profit-model.ru.md](docs/profit-model.ru.md). Протокол MoMa — [docs/moma/tui-spec.md](docs/moma/tui-spec.md), раздел 6.

`knowledge/` — локальная база знаний владельца: решения и их причины (`decisions.md`), открытые вопросы (`open.md`), факты (`facts.md`), запросы по перепискам (`requests/`). В репозиторий не добавлять (скрыта своим `.gitignore`, поэтому поиск с учётом `.gitignore` её пропускает). Перед тем как менять принятое решение — посмотреть в `decisions.md`, почему так. Новое решение владельца записывать туда же, правила записи — в `knowledge/README.md`. Без паролей, логинов и токенов.

## Команды

```bash
swift build                      # отладочная сборка
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test   # тесты логики (Swift Testing, нужен Xcode)
./scripts/test-all.sh            # все тесты: macOS, пакет в симуляторе iOS, приложение iPhone (mac | ios | phone — по отдельности)
./scripts/install-ios.sh         # сборка и установка на подключённый iPhone (нужен Apple ID в Xcode → Settings → Accounts)
./scripts/build-app.sh           # «build/BB Tracker.app»: Universal, подпись «BBTracker Local Signing»
./scripts/install.sh             # сборка + установка в /Applications + запуск (рабочая копия пользователя)
./scripts/make-dmg.sh            # «build/BB-Tracker-<версия>.dmg» из собранного приложения (для релиза)
./scripts/make-dmg-layout.sh     # оформление окна DMG (Resources/dmg: фон, DS_Store) — только при его изменении, нужен Finder
./scripts/screenshots.sh         # картинки для README в docs/images: Mac и симулятор iPhone (тестовые данные, нужна «Запись экрана»)
```

Рабочая копия пользователя — `/Applications/BB Tracker.app` (раньше `/Applications/BBBar.app`; `install.sh` убирает старую копию), автозапуск указывает на неё. Обновлять её через `./scripts/install.sh`, а не запускать `build/BB Tracker.app` параллельно.

Проверка без реальных логинов:

```bash
BBTRACKER_MOCK=1 BBTRACKER_MOCK_COUNT=4 .build/debug/BBTracker                                   # тестовые точки
BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT=/tmp/menu.png .build/debug/BBTracker                         # панель меню в PNG
BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT_VIEW=main BBTRACKER_SNAPSHOT=/tmp/main.png .build/debug/BBTracker  # окно приложения в PNG
BBTRACKER_MOCK=1 BBTRACKER_MOCK_COUNT=4 BBTRACKER_SNAPSHOT_VIEW=menubar BBTRACKER_SNAPSHOT=/tmp/menubar.png .build/debug/BBTracker  # подпись в строке меню (тёмная и светлая)
BBTRACKER_MOCK=1 BBTRACKER_OPEN_WINDOW=main "build/BB Tracker.app/Contents/MacOS/BB Tracker"     # открыть окно при запуске
BBTRACKER_MOCK=1 BBTRACKER_LANGUAGE=en BBTRACKER_SNAPSHOT=/tmp/menu-en.png .build/debug/BBTracker     # язык en|ru (только тестовые режимы)
BBTRACKER_MOCK=1 BBTRACKER_MOCK_DAY=31 BBTRACKER_SNAPSHOT=/tmp/menu.png .build/debug/BBTracker       # тестовые данные на заданный день месяца
BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT_VIEW=analytics BBTRACKER_ANALYTICS_PERIOD=thisYear BBTRACKER_SNAPSHOT=/tmp/analytics.png .build/debug/BBTracker  # окно аналитики (история за 14 месяцев)
# iPhone: BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT_VIEW=widgets — виджеты на фоне домашнего экрана (WidgetGalleryView, для снимков)
```

Нагрузочная проверка (утечки, память, скорость) на локальном тестовом сервере MoMa, без Keychain и настоящих логинов:

```bash
python3 -I scripts/fake-moma-server.py 8765 &
BBTRACKER_LOG_TIMING=1 BBTRACKER_BASE_URL=http://127.0.0.1:8765 BBTRACKER_MOCK_COUNT=10 BBTRACKER_REFRESH_SECONDS=1 BBTRACKER_OPEN_WINDOW=main .build/release/BBTracker
leaks <pid>; footprint <pid>     # ожидаемо: 0 leaks, куча ~20 МБ без роста, обновление ~0,07 с
```

`ImageRenderer` не рисует системные контролы (кнопки, `ProgressView`) — на PNG они жёлтые заглушки, это нормально. Тесты — `Tests/BBTrackerCoreTests` (Swift Testing): сеть подменяется `StubServer` (свой хост на тест, можно параллельно), настройки — отдельный `UserDefaults` suite, Keychain — отдельная запись `tests-<uuid>`, которая удаляется. Пароли и настройки пользователя тесты не трогают.

## Структура

| Путь | Что там |
|---|---|
| `Sources/BBTrackerCore` | Вся логика без UI: `Localization` (языки, `L`, `Phrase`, `LanguageSettings`) и `Strings` (тексты ошибок), `ProfitFormula`, `MoneyScale`, `ThresholdBarLayout`, `DivergingBarLayout` (столбцы по точкам), `AmountAxis` (ось сумм графиков), `Formats`, `MoMaClient`, `WidgetParsing`, `ExchangeRates`, `KeychainStore`, `CoffeePoint`, `PointStore` (UserDefaults + Keychain), `Dashboard` (обновление, состояния, `PointSnapshot` с приростом за сегодня, тестовые данные), `History` (`ProfitHistory`, `HistoryStore` — история по дням и месяцам), `HistoryDatabase` (SQLite: `history.sqlite`, таблицы `points`, `days`, `months`, `hours`, `month_cups`), `HourlySales` (продажи по часам, `DayCurve` — ход дня для прогноза), `HistoryRepair` (пропущенные дни), `Seasons` (учебный год: `SchoolPhase`, доли точки `SeasonShares`), `Analytics` (периоды, столбцы, накопленная прибыль, разбивка по точкам), `Forecast` (прогноз на конец месяца: `ForecastModel` — обычный день по дням недели, темп последних дней, рождественские каникулы, `ProfitForecast` с диапазоном), `Holidays` (праздники Чехии и Словакии для прогноза, страна — по валюте), `MockHistory` (тестовая история), `PointsInProfit` (сколько точек в плюсе: дробь в строке меню и малом виджете) |
| `Sources/BBTrackerUI` | Общий интерфейс macOS и iOS: `Strings` (общие тексты), `LanguageViews` (`\.appLanguage`, `LanguagePicker`), `Formatting` (`Money`, `Palette`, `Color(hex:)`), `Components` (`ThresholdBar`, `AuthDot`, подписи периодов, `TodayGainLabel`, `ForecastLabel`, `SummaryStats`), `PointCardView`, `AnalyticsView` (графики Swift Charts), `ChartScrubber` (iPhone: подсказка идёт за пальцем по графику) |
| `Sources/BBTracker` | Только интерфейс, только macOS (файлы в `#if os(macOS)`, `NotMacOS.swift` — пустая точка входа для сборки схемы под iOS): `BBTrackerApp`, `LaunchAtLogin`, `DockVisibility` (Dock и вывод окон вперёд), `Views/*` (меню, окно, настройки) |
| `Tests/BBTrackerCoreTests` | Тесты логики + JSON виджетов из APK (`Fixtures/`) |
| `iOS/` | Приложение для iPhone: `BBTracker.xcodeproj` (цель `BBTrackerPhone`, общая схема, папки синхронизируются с диском — новые файлы подхватываются сами), `BBTracker/` (экраны), `BBTrackerPhoneTests/` (Keychain внутри приложения), `BBTrackerPhoneUITests/` (UI-тесты в тестовом режиме) |
| `Tests/BBTrackerUITests` | Тесты общего интерфейса: цвета, формат сумм, отрисовка карточки |
| `scripts/` | `build-app.sh` (сборка, иконка, подпись), `make-icon.swift`, `make-dmg.sh` (образ диска) + `make-dmg-layout.sh` и `make-dmg-background.swift` (оформление окна), `screenshots.sh` + `screenshot-tools.swift` (картинки для README) |
| `Resources/` | `AppIcon.icns`, `dmg/` — фон окна DMG (`background.tiff`, 1x + 2x) и раскладка (`DS_Store`; ссылка на фон привязана к имени тома «BB Tracker») |
| `docs/` | В репозитории: `profit-model.md` (английский) и `profit-model.ru.md`, `development.md` (на английском: сборка, проверки, релизы), `images/` (картинки для README). Локально: спецификации (см. выше) |
| `README.md`, `README.ru.md` | Страница продукта для пользователей: английская (основная) и русская |
| `.github/workflows/release.yml` | Релиз по тегу `v*`: сборка, DMG (`scripts/make-dmg.sh`) в GitHub Releases, обновление cask |
| `Casks/bb-tracker.rb` | Cask Homebrew (репозиторий — tap): версию и `sha256` обновляет workflow релиза |

## Правила

- **Язык.** Комментарии и документация — на русском. Вывод скриптов (`echo`, ошибки, `print`) — только на английском: логи релиза публичные. Исключения — на английском: `README.md` (о продукте, без технических деталей; `README.ru.md` — его русская копия, менять оба вместе) `docs/development.md` и `docs/profit-model.md` (`profit-model.ru.md` — его русская копия). В README, cask, описаниях релизов и текстах коммитов не упоминать сеть кофеен и платёжный сервис (только в коде). Интерфейс — английский и русский (по умолчанию язык системы, запасной — английский; выбор в настройках, `LanguageSettings`). Любой текст интерфейса — только через каталоги `Strings.swift` своего модуля (`L.tr(en:ru:)`, для ошибок — `Phrase`), с обоими переводами; строки с кириллицей в другом коде ломают тест. Вид с текстами объявляет `@Environment(\.appLanguage)`, иначе не перерисуется при смене языка. Хранимые тексты (ошибки, отказ во входе) — как `Phrase`/`UserError`, не готовой строкой.
- **Без зависимостей.** Только системные фреймворки.
- **Формула** живёт в `BBTrackerCore/ProfitFormula.swift`: `(выручка за месяц − порог) × коэффициент × ваш %`, полный месячный порог, без прогноза и без деления порога по дням. Коэффициент — у каждой точки свой (`CoffeePoint.coefficient`, поле в форме точки), по умолчанию 0,56 (`ProfitFormula.defaultProfitPerEuro`); общего коэффициента нет. Меняете формулу — обновите `docs/spec.md`, `docs/profit-model.md` и `docs/profit-model.ru.md` и проверки.
- **Без предустановок.** В коде нет данных конкретных точек (названий, порогов, долей). Реальные названия точек и таблицы в git не попадают ни в код, ни в тесты, ни в документы — только условные (Riverside-1, Riverside-2, Hilltop-1). Единственное значение по умолчанию — порог 10.600 для новой точки.
- **Секреты.** Пароли — только в Keychain, одной записью, читаются один раз за запуск (`PointStore`). Не логировать, не писать в файлы, не выводить в ошибках. Токены — только в памяти. Не менять `KeychainStore.service`, иначе пароли пользователя потеряются.
- **Вход в MoMa.** Не добавлять повторных попыток входа: после отказа автообновление точки останавливается, чтобы аккаунт не заблокировали. Отказ хранится между запусками (`PointStore.rejectedSignIn`); снимает его только ручное обновление (`refresh(manual: true)` — кнопка «Обновить», потянуть вниз) и новый пароль или логин. Всё остальное — `manual: false`: таймер, запуск, пробуждение, возврат на экран iPhone, правка точек. 5xx при входе — не отказ. Рабочий вариант входа запоминается (`SignInRouteMemory`): при известном варианте 401/403 — одна попытка и стоп; 429 — стоп; вход один за раз (`MoMaClient.reauthenticate`). Не добавлять перебор или повторы поверх этого.
- **Ответы сервера** в ошибках — только через `redactedSnippet` (без логина и пароля). Числа из JSON — только через `WidgetParsing.int/double` (отсекают NaN и мусор).
- **Тестовые переменные** окружения — только через `Dashboard.Configuration.fromEnvironment`/`testServerURL`: сервер — только локальный.
- **Форма точки** — `PointDraft` (`BBTrackerCore`): проверка полей, нужен ли вход, сохранение. Mac и iPhone рисуют только поля. Числовые поля — только `DecimalField` (`BBTrackerUI`, значение обновляется на каждое нажатие): `TextField(value:format:)` теряет число при «Сохранить» на цифровой клавиатуре iPhone (нет Return).
- **Окна** из панели открывать через `WindowPresenter.present`, чтобы панель закрывалась и окно выходило вперёд. Новые окна помечать `.tracksDockVisibility()`.
- **История** (`HistoryStore`) пишется только из удачных ответов текущего обновления (`Dashboard.refreshOnce`), без новых запросов к MoMa. Исключения (`Dashboard.collectDetails`): продажи по часам (виджет 23) — раз в 3 часа, для прогноза; продажи по дням (виджет 193) — при запуске и раз в день, дописать пропуски (`HistoryRepair`); итоги месяцев за два года (он же) — раз в месяц, для сезонов (`SeasonShares`); чаще не делать; в базу SQLite — только изменившиеся строки. Меняете таблицы — поднимите `HistoryDatabase.schemaVersion` и добавьте миграцию, старые данные не терять. Тестовые режимы и тесты — только в памяти или во временной папке, не в файл пользователя. Прирост за день = выручка за сегодня × коэффициент × ваш % (`ProfitFormula.dayGain`), порог в нём не участвует.
- **Обновления** публиковать одним изменением на всё обновление и только если данные изменились (как в `Dashboard.refreshOnce`) — иначе интерфейс перерисовывается лишний раз. Курсы ЕЦБ запрашивать только при выручке не в евро. Сеть — через `Dashboard.makeSession()` (без кэша). Автообновление на паузе во сне (`SleepObserver`).
- **Строка меню** берёт из подписи одну картинку и красит её в один цвет; цветная сумма рисуется вместе с иконкой в одну картинку (`MenuBarAmount`).
- **Формулировки.** Сумма пользователя — «ваша прибыль» / «your profit» (не «доля»); итог — «Ваша прибыль за [Ноябрь 2026]» / «Your profit for [November 2026]» (`ProfitTitleView`). «Ваш %» — только про процент. Ошибки — только через `UserError` / `ErrorMessageView`: понятный текст и что делать, коды и ответ сервера — в «Подробнее».
- **Числа** выводить только через `Money` (обёртка над `BBTrackerCore/Formats`): формат берётся из региона системы. Не собирать числа вручную через `String(format:)` или `"\(value)"`.
- **Цвета** брать из `Palette` (пастельные). Деньги (доли, итог, сумма в строке меню) красить только через `Money.color(value, scale:)` со шкалой `MoneyScale.point(point)` или `dashboard.totalScale` — 15 ступеней, свой набор цветов для светлой и тёмной темы (`Palette.moneyLevels` выбирает сам), см. `docs/spec.md`. Карточки — компактные: пользователь хочет видеть все точки без прокрутки и растягивания окна.
- **Подпись.** `build-app.sh` подписывает локальным сертификатом «BBTracker Local Signing» (или созданным раньше «BBBar Local Signing»), если он есть в Keychain. Без Team ID Keychain привязывает запись с паролями к cdhash сборки, поэтому после каждой пересборки macOS один раз спрашивает доступ — это ожидаемо. Не пересобирайте и не перезапускайте рабочее приложение пользователя без нужды. Полностью убрать запросы можно только подписью Apple Development (Team ID).
- **Bundle id** `com.turretlabs.bbtracker` (`AppIdentity.id`) — и Mac, и iPhone; от него же имена записей Keychain (`<id>.passwords`…) и общая группа iPhone (`<id>.shared`). Не менять: на нём настройки, объект входа и доступ к Keychain. Переноса данных с прежних bundle id в коде нет (перенос уже выполнен, код удалён).
- **Фон на iPhone** — только через `BackgroundRefresher` и `Dashboard.refreshAndWait` (автоматическое обновление). Идентификатор задачи — `BackgroundRefresh.taskIdentifier`, он же в `iOS/BBTracker-Info.plist`. Пароли на iPhone — `KeychainStore.passwordAccessibility` (после первой разблокировки), не менять на `WhenUnlocked`: фон перестанет работать при заблокированном экране.
- **Виджет iPhone** (`iOS/BBTrackerWidget`, виды — `SummaryWidgetView` в `BBTrackerUI`) раз в ~30 минут сам обновляет данные: `WidgetUpdater` → `WidgetRefresh.refresh` (`BBTrackerCore`) → тот же `Dashboard`, автоматическое обновление. Всё общее — записи Keychain в группе `SharedKeychain.group` (`…com.turretlabs.bbtracker.shared`): пароли (`PointStore` с `accessGroup`), отказы во входе (`SharedKeychain.rejections`, перечитываются перед каждым обновлением), `WidgetSettings` (точки, вариант входа, язык приложения; пишет `WidgetBridge`, смена языка перерисовывает виджет), `SharedSummary`. App Group не использовать — бесплатный Apple ID её не даёт. Не добавлять виджету повторов входа и не сохранять токены на диск; сводку заменять только если обновились все точки.
- **iPhone.** На экране приложение называется «BB Tracker», как и на Mac. Цель и схема — `BBTrackerPhone` (не `BBTracker`: так называется цель пакета). `DEVELOPMENT_TEAM` в проект не записывать — его передаёт `install-ios.sh`. Если Xcode после выбора команды в Signing & Capabilities записал её в `project.pbxproj`, не коммитить это изменение.

## Как проверять изменения

1. `swift build` и `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` — без ошибок, все тесты проходят. Новую логику класть в `BBTrackerCore` и покрывать тестами.
2. Для UI — отрисовать PNG в тестовом режиме и посмотреть.
3. `./scripts/build-app.sh`, перезапустить приложение.
4. Если меняется поведение — обновить `docs/spec.md`.

## Git

- Работать и коммитить в текущей ветке (`main`), новых веток не создавать без просьбы.
- Коммитить и пушить только по просьбе пользователя.
- `build/` и `.build/` не коммитить.
- **Релизы** — только тегом `vX.Y.Z` (собирает `.github/workflows/release.yml`), версию и `sha256` в `Casks/bb-tracker.rb` руками не менять. Репозиторий в формате SHA-256, поэтому workflow клонирует его обычным `git` (`gh auth setup-git`), а не `actions/checkout`: его поддержка SHA-256 не проверена. Коммиты workflow — от имени владельца, как и все остальные.
- Не добавлять в коммиты и PR строки `Co-Authored-By` и другие подписи ИИ-агентов (Claude, Codex и т. п.). Автор коммитов — владелец репозитория.
