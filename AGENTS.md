# AGENTS.md — BBBar

Инструкции для ИИ-агентов (Claude Code, Codex и др.), которые работают с этим репозиторием.

## Что это

BBBar — приложение для macOS в строке меню: выручка кофе-точек из MoMa и доля владельца в прибыли за месяц. Swift 6 + SwiftUI, macOS 13+, Universal (arm64 + x86_64), без сторонних зависимостей. Есть версия для iPhone (iOS 17+): `iOS/BBBar.xcodeproj`, общие `BBBarCore` и `BBBarUI`; план и статус — [docs/ios-plan.md](docs/ios-plan.md).

**Название на экране — «BB Tracker»** (Mac и iPhone: Dock, окна, меню, `CFBundleName`, на диске — «BB Tracker.app»). BBBar — внутреннее имя проекта: модули, цели, исполняемый файл, скрипты, bundle id не переименовывать.

Как приложение должно работать — [docs/spec.md](docs/spec.md).

`docs/spec.md`, `docs/ios-plan.md`, `docs/moma/`, `docs/README.md` — только локально (в `.gitignore`, из истории git удалены): читать и обновлять можно, в репозиторий не добавлять. В репозитории из `docs/` — только `profit-model.md` (+ `profit-model.ru.md`), `development.md` и `images/`. Откуда формула — [docs/profit-model.ru.md](docs/profit-model.ru.md). Протокол MoMa — [docs/moma/tui-spec.md](docs/moma/tui-spec.md), раздел 6.

## Команды

```bash
swift build                      # отладочная сборка
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test   # тесты логики (Swift Testing, нужен Xcode)
./scripts/test-all.sh            # все тесты: macOS, пакет в симуляторе iOS, приложение iPhone (mac | ios | phone — по отдельности)
./scripts/install-ios.sh         # сборка и установка на подключённый iPhone (нужен Apple ID в Xcode → Settings → Accounts)
./scripts/build-app.sh           # «build/BB Tracker.app»: Universal, подпись «BBBar Local Signing»
./scripts/install.sh             # сборка + установка в /Applications + запуск (рабочая копия пользователя)
./scripts/screenshots.sh         # картинки для README в docs/images: Mac и симулятор iPhone (тестовые данные, нужна «Запись экрана»)
```

Рабочая копия пользователя — `/Applications/BB Tracker.app` (раньше `/Applications/BBBar.app`; `install.sh` убирает старую копию), автозапуск указывает на неё. Обновлять её через `./scripts/install.sh`, а не запускать `build/BB Tracker.app` параллельно.

Проверка без реальных логинов:

```bash
BBBAR_MOCK=1 BBBAR_MOCK_COUNT=4 .build/debug/BBBar                                   # тестовые точки
BBBAR_MOCK=1 BBBAR_SNAPSHOT=/tmp/menu.png .build/debug/BBBar                         # панель меню в PNG
BBBAR_MOCK=1 BBBAR_SNAPSHOT_VIEW=main BBBAR_SNAPSHOT=/tmp/main.png .build/debug/BBBar  # окно приложения в PNG
BBBAR_MOCK=1 BBBAR_OPEN_WINDOW=main "build/BB Tracker.app/Contents/MacOS/BBBar"      # открыть окно при запуске
BBBAR_MOCK=1 BBBAR_LANGUAGE=en BBBAR_SNAPSHOT=/tmp/menu-en.png .build/debug/BBBar     # язык en|ru (только тестовые режимы)
BBBAR_MOCK=1 BBBAR_MOCK_DAY=31 BBBAR_SNAPSHOT=/tmp/menu.png .build/debug/BBBar       # тестовые данные на заданный день месяца
# iPhone: BBBAR_MOCK=1 BBBAR_SNAPSHOT_VIEW=widgets — виджеты на фоне домашнего экрана (WidgetGalleryView, для снимков)
```

Нагрузочная проверка (утечки, память, скорость) на локальном тестовом сервере MoMa, без Keychain и настоящих логинов:

```bash
python3 -I scripts/fake-moma-server.py 8765 &
BBBAR_LOG_TIMING=1 BBBAR_BASE_URL=http://127.0.0.1:8765 BBBAR_MOCK_COUNT=10 BBBAR_REFRESH_SECONDS=1 BBBAR_OPEN_WINDOW=main .build/release/BBBar
leaks <pid>; footprint <pid>     # ожидаемо: 0 leaks, куча ~20 МБ без роста, обновление ~0,07 с
```

`ImageRenderer` не рисует системные контролы (кнопки, `ProgressView`) — на PNG они жёлтые заглушки, это нормально. Тесты — `Tests/BBBarCoreTests` (Swift Testing): сеть подменяется `StubServer` (свой хост на тест, можно параллельно), настройки — отдельный `UserDefaults` suite, Keychain — отдельная запись `tests-<uuid>`, которая удаляется. Пароли и настройки пользователя тесты не трогают.

## Структура

| Путь | Что там |
|---|---|
| `Sources/BBBarCore` | Вся логика без UI: `Localization` (языки, `L`, `Phrase`, `LanguageSettings`) и `Strings` (тексты ошибок), `ProfitFormula`, `MoneyScale`, `ThresholdBarLayout`, `Formats`, `MoMaClient`, `WidgetParsing`, `ExchangeRates`, `KeychainStore`, `CoffeePoint`, `PointStore` (UserDefaults + Keychain), `Dashboard` (обновление, состояния, `PointSnapshot`, тестовые данные) |
| `Sources/BBBarUI` | Общий интерфейс macOS и iOS: `Strings` (общие тексты), `LanguageViews` (`\.appLanguage`, `LanguagePicker`), `Formatting` (`Money`, `Palette`, `Color(hex:)`), `Components` (`ThresholdBar`, `AuthDot`, подписи периодов), `PointCardView` |
| `Sources/BBBar` | Только интерфейс, только macOS (файлы в `#if os(macOS)`, `NotMacOS.swift` — пустая точка входа для сборки схемы под iOS): `BBBarApp`, `LaunchAtLogin`, `DockVisibility` (Dock и вывод окон вперёд), `Views/*` (меню, окно, настройки) |
| `Tests/BBBarCoreTests` | Тесты логики + JSON виджетов из APK (`Fixtures/`) |
| `iOS/` | Приложение для iPhone: `BBBar.xcodeproj` (цель `BBBarPhone`, общая схема, папки синхронизируются с диском — новые файлы подхватываются сами), `BBBar/` (экраны), `BBBarPhoneTests/` (Keychain внутри приложения), `BBBarPhoneUITests/` (UI-тесты в тестовом режиме) |
| `Tests/BBBarUITests` | Тесты общего интерфейса: цвета, формат сумм, отрисовка карточки |
| `scripts/` | `build-app.sh` (сборка, иконка, подпись), `make-icon.swift`, `screenshots.sh` + `screenshot-tools.swift` (картинки для README) |
| `docs/` | В репозитории: `profit-model.md` (английский) и `profit-model.ru.md`, `development.md` (на английском: сборка, проверки, релизы), `images/` (картинки для README). Локально: спецификации (см. выше) |
| `README.md`, `README.ru.md` | Страница продукта для пользователей: английская (основная) и русская |
| `.github/workflows/release.yml` | Релиз по тегу `v*`: сборка, zip в GitHub Releases, обновление cask |
| `Casks/bb-tracker.rb` | Cask Homebrew (репозиторий — tap): версию и `sha256` обновляет workflow релиза |

## Правила

- **Язык.** Комментарии и документация — на русском. Исключения — на английском: `README.md` (о продукте, без технических деталей; `README.ru.md` — его русская копия, менять оба вместе) `docs/development.md` и `docs/profit-model.md` (`profit-model.ru.md` — его русская копия). В README, cask, описаниях релизов и текстах коммитов не упоминать сеть кофеен и платёжный сервис (только в коде). Интерфейс — английский и русский (по умолчанию язык системы, запасной — английский; выбор в настройках, `LanguageSettings`). Любой текст интерфейса — только через каталоги `Strings.swift` своего модуля (`L.tr(en:ru:)`, для ошибок — `Phrase`), с обоими переводами; строки с кириллицей в другом коде ломают тест. Вид с текстами объявляет `@Environment(\.appLanguage)`, иначе не перерисуется при смене языка. Хранимые тексты (ошибки, отказ во входе) — как `Phrase`/`UserError`, не готовой строкой.
- **Без зависимостей.** Только системные фреймворки.
- **Формула** живёт в `BBBarCore/ProfitFormula.swift`: `(выручка за месяц − порог) × коэффициент × ваш %`, полный месячный порог, без прогноза и без деления порога по дням. Коэффициент — у каждой точки свой (`CoffeePoint.coefficient`, поле в форме точки), по умолчанию 0,56 (`ProfitFormula.defaultProfitPerEuro`); общего коэффициента нет. Меняете формулу — обновите `docs/spec.md`, `docs/profit-model.md` и `docs/profit-model.ru.md` и проверки.
- **Без предустановок.** В коде нет данных конкретных точек (названий, порогов, долей). Реальные названия точек и таблицы в git не попадают ни в код, ни в тесты, ни в документы — только условные (Riverside-1, Riverside-2, Hilltop-1). Единственное значение по умолчанию — порог 10.600 для новой точки.
- **Секреты.** Пароли — только в Keychain, одной записью, читаются один раз за запуск (`PointStore`). Не логировать, не писать в файлы, не выводить в ошибках. Токены — только в памяти. Не менять `KeychainStore.service`, иначе пароли пользователя потеряются.
- **Вход в MoMa.** Не добавлять повторных попыток входа: после отказа автообновление точки останавливается, чтобы аккаунт не заблокировали. Отказ хранится между запусками (`PointStore.rejectedSignIn`); снимает его только ручное обновление (`refresh(manual: true)` — кнопка «Обновить», потянуть вниз) и новый пароль или логин. Всё остальное — `manual: false`: таймер, запуск, пробуждение, возврат на экран iPhone, правка точек. 5xx при входе — не отказ. Рабочий вариант входа запоминается (`SignInRouteMemory`): при известном варианте 401/403 — одна попытка и стоп; 429 — стоп; вход один за раз (`MoMaClient.reauthenticate`). Не добавлять перебор или повторы поверх этого.
- **Ответы сервера** в ошибках — только через `redactedSnippet` (без логина и пароля). Числа из JSON — только через `WidgetParsing.int/double` (отсекают NaN и мусор).
- **Тестовые переменные** окружения — только через `Dashboard.Configuration.fromEnvironment`/`testServerURL`: сервер — только локальный.
- **Форма точки** — `PointDraft` (`BBBarCore`): проверка полей, нужен ли вход, сохранение. Mac и iPhone рисуют только поля. Числовые поля — только `DecimalField` (`BBBarUI`, значение обновляется на каждое нажатие): `TextField(value:format:)` теряет число при «Сохранить» на цифровой клавиатуре iPhone (нет Return).
- **Окна** из панели открывать через `WindowPresenter.present`, чтобы панель закрывалась и окно выходило вперёд. Новые окна помечать `.tracksDockVisibility()`.
- **Обновления** публиковать одним изменением на всё обновление и только если данные изменились (как в `Dashboard.refreshOnce`) — иначе интерфейс перерисовывается лишний раз. Курсы ЕЦБ запрашивать только при выручке не в евро. Сеть — через `Dashboard.makeSession()` (без кэша). Автообновление на паузе во сне (`SleepObserver`).
- **Строка меню** берёт из подписи одну картинку и красит её в один цвет; цветная сумма рисуется вместе с иконкой в одну картинку (`MenuBarAmount`).
- **Формулировки.** Сумма пользователя — «ваша прибыль» / «your profit» (не «доля»); итог — «Ваша прибыль за [Ноябрь 2026]» / «Your profit for [November 2026]» (`ProfitTitleView`). «Ваш %» — только про процент. Ошибки — только через `UserError` / `ErrorMessageView`: понятный текст и что делать, коды и ответ сервера — в «Подробнее».
- **Числа** выводить только через `Money` (обёртка над `BBBarCore/Formats`): формат берётся из региона системы. Не собирать числа вручную через `String(format:)` или `"\(value)"`.
- **Цвета** брать из `Palette` (пастельные). Деньги (доли, итог, сумма в строке меню) красить только через `Money.color(value, scale:)` со шкалой `MoneyScale.point(point)` или `dashboard.totalScale` — 11 ступеней, см. `docs/spec.md`. Карточки — компактные: пользователь хочет видеть все точки без прокрутки и растягивания окна.
- **Подпись.** `build-app.sh` подписывает локальным сертификатом «BBBar Local Signing», если он есть в Keychain. Без Team ID Keychain привязывает запись с паролями к cdhash сборки, поэтому после каждой пересборки macOS один раз спрашивает доступ — это ожидаемо. Не пересобирайте и не перезапускайте рабочее приложение пользователя без нужды. Полностью убрать запросы можно только подписью Apple Development (Team ID).
- **Bundle id** `com.turretlabs.bbbar` — и Mac, и iPhone. Не менять: на нём настройки, объект входа и доступ к Keychain. Mac раньше был на другом bundle id (см. `SettingsMigration`): настройки оттуда один раз копирует `SettingsMigration` (старые не удаляются, автозапуск регистрируется заново).
- **Фон на iPhone** — только через `BackgroundRefresher` и `Dashboard.refreshAndWait` (автоматическое обновление). Идентификатор задачи — `BackgroundRefresh.taskIdentifier`, он же в `iOS/BBBar-Info.plist`. Пароли на iPhone — `KeychainStore.passwordAccessibility` (после первой разблокировки), не менять на `WhenUnlocked`: фон перестанет работать при заблокированном экране.
- **Виджет iPhone** (`iOS/BBBarWidget`, виды — `SummaryWidgetView` в `BBBarUI`) раз в ~30 минут сам обновляет данные: `WidgetUpdater` → `WidgetRefresh.refresh` (`BBBarCore`) → тот же `Dashboard`, автоматическое обновление. Всё общее — записи Keychain в группе `SharedKeychain.group` (`…com.turretlabs.bbbar.shared`): пароли (`PointStore` с `accessGroup`), отказы во входе (`SharedKeychain.rejections`, перечитываются перед каждым обновлением), `WidgetSettings` (точки, вариант входа, язык приложения; пишет `WidgetBridge`, смена языка перерисовывает виджет), `SharedSummary`. App Group не использовать — бесплатный Apple ID её не даёт. Не добавлять виджету повторов входа и не сохранять токены на диск; сводку заменять только если обновились все точки.
- **iPhone.** На экране приложение называется «BB Tracker», как и на Mac. Цель и схема — `BBBarPhone` (не `BBBar`: так называется цель пакета). `DEVELOPMENT_TEAM` в проект не записывать — его передаёт `install-ios.sh`. Если Xcode после выбора команды в Signing & Capabilities записал её в `project.pbxproj`, не коммитить это изменение.

## Как проверять изменения

1. `swift build` и `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` — без ошибок, все тесты проходят. Новую логику класть в `BBBarCore` и покрывать тестами.
2. Для UI — отрисовать PNG в тестовом режиме и посмотреть.
3. `./scripts/build-app.sh`, перезапустить приложение.
4. Если меняется поведение — обновить `docs/spec.md`.

## Git

- Работать и коммитить в текущей ветке (`main`), новых веток не создавать без просьбы.
- Коммитить и пушить только по просьбе пользователя.
- `build/` и `.build/` не коммитить.
- **Релизы** — только тегом `vX.Y.Z` (собирает `.github/workflows/release.yml`), версию и `sha256` в `Casks/bb-tracker.rb` руками не менять. Репозиторий в формате SHA-256, поэтому workflow клонирует его обычным `git` (`gh auth setup-git`), а не `actions/checkout`: его поддержка SHA-256 не проверена. Коммиты workflow — от имени владельца, как и все остальные.
- Не добавлять в коммиты и PR строки `Co-Authored-By` и другие подписи ИИ-агентов (Claude, Codex и т. п.). Автор коммитов — владелец репозитория.
