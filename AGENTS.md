# AGENTS.md — BBBar

Инструкции для ИИ-агентов (Claude Code, Codex и др.), которые работают с этим репозиторием.

## Что это

BBBar — приложение для macOS в строке меню: выручка кофе-точек из MoMa и доля владельца в прибыли за месяц. Swift 6 + SwiftUI, macOS 13+, Universal (arm64 + x86_64), без сторонних зависимостей.

Как приложение должно работать — [docs/spec.md](docs/spec.md). Откуда формула — [docs/profit-model.md](docs/profit-model.md). Протокол MoMa — [docs/moma/tui-spec.md](docs/moma/tui-spec.md), раздел 6.

## Команды

```bash
swift build                      # отладочная сборка
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test   # тесты логики (Swift Testing, нужен Xcode)
./scripts/build-app.sh           # build/BBBar.app: Universal, подпись «BBBar Local Signing»
./scripts/install.sh             # сборка + установка в /Applications + запуск (рабочая копия пользователя)
```

Рабочая копия пользователя — `/Applications/BBBar.app`, автозапуск указывает на неё. Обновлять её через `./scripts/install.sh`, а не запускать `build/BBBar.app` параллельно.

Проверка без реальных логинов:

```bash
BBBAR_MOCK=1 BBBAR_MOCK_COUNT=4 .build/debug/BBBar                                   # тестовые точки
BBBAR_MOCK=1 BBBAR_SNAPSHOT=/tmp/menu.png .build/debug/BBBar                         # панель меню в PNG
BBBAR_MOCK=1 BBBAR_SNAPSHOT_VIEW=main BBBAR_SNAPSHOT=/tmp/main.png .build/debug/BBBar  # окно приложения в PNG
BBBAR_MOCK=1 BBBAR_OPEN_WINDOW=main build/BBBar.app/Contents/MacOS/BBBar             # открыть окно при запуске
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
| `Sources/BBBarCore` | Вся логика без UI: `ProfitFormula`, `MoneyScale`, `ThresholdBarLayout`, `Formats`, `MoMaClient`, `WidgetParsing`, `ExchangeRates`, `KeychainStore`, `CoffeePoint`, `PointStore` (UserDefaults + Keychain), `Dashboard` (обновление, состояния, `PointSnapshot`, тестовые данные) |
| `Sources/BBBar` | Только интерфейс: `BBBarApp`, `LaunchAtLogin`, `DockVisibility` (Dock и вывод окон вперёд), `Formatting` (`Money`, `Palette`), `Views/*` |
| `Tests/BBBarCoreTests` | Тесты логики + JSON виджетов из APK (`Fixtures/`) |
| `scripts/` | `build-app.sh` (сборка, иконка, подпись), `make-icon.swift` |
| `docs/` | Спецификации |

## Правила

- **Язык.** Интерфейс, комментарии и документация — на русском.
- **Без зависимостей.** Только системные фреймворки.
- **Формула** живёт в `BBBarCore/ProfitFormula.swift`: `(выручка за месяц − порог) × коэффициент × ваш %`, полный месячный порог, без прогноза и без деления порога по дням. Коэффициент по умолчанию 0,52, пользователь меняет его в настройках. Меняете формулу — обновите `docs/spec.md`, `docs/profit-model.md` и проверки.
- **Без предустановок.** В коде нет данных конкретных точек (названий, порогов, долей). Единственное значение по умолчанию — порог 10.600 для новой точки.
- **Секреты.** Пароли — только в Keychain, одной записью, читаются один раз за запуск (`PointStore`). Не логировать, не писать в файлы, не выводить в ошибках. Токены — только в памяти. Не менять `KeychainStore.service`, иначе пароли пользователя потеряются.
- **Вход в MoMa.** Не добавлять повторных попыток входа: после отказа автообновление точки останавливается, чтобы аккаунт не заблокировали.
- **Окна** из панели открывать через `WindowPresenter.present`, чтобы панель закрывалась и окно выходило вперёд. Новые окна помечать `.tracksDockVisibility()`.
- **Обновления** публиковать одним изменением на всё обновление и только если данные изменились (как в `Dashboard.refreshOnce`) — иначе интерфейс перерисовывается лишний раз. Курсы ЕЦБ запрашивать только при выручке не в евро. Сеть — через `Dashboard.makeSession()` (без кэша). Автообновление на паузе во сне (`SleepObserver`).
- **Строка меню** берёт из подписи одну картинку и красит её в один цвет; цветная сумма рисуется вместе с иконкой в одну картинку (`MenuBarAmount`).
- **Числа** выводить только через `Money` (обёртка над `BBBarCore/Formats`): формат берётся из региона системы. Не собирать числа вручную через `String(format:)` или `"\(value)"`.
- **Цвета** брать из `Palette` (пастельные). Деньги (доли, итог, сумма в строке меню) красить только через `Money.color(value, scale:)` со шкалой `MoneyScale.point(point)` или `dashboard.totalScale` — 11 ступеней, см. `docs/spec.md`. Карточки — компактные: пользователь хочет видеть все точки без прокрутки и растягивания окна.
- **Подпись.** `build-app.sh` подписывает локальным сертификатом «BBBar Local Signing», если он есть в Keychain. Без Team ID Keychain привязывает запись с паролями к cdhash сборки, поэтому после каждой пересборки macOS один раз спрашивает доступ — это ожидаемо. Не пересобирайте и не перезапускайте рабочее приложение пользователя без нужды. Полностью убрать запросы можно только подписью Apple Development (Team ID).
- **Bundle id** Mac-приложения не менять: на нём настройки, объект входа и доступ к Keychain.

## Как проверять изменения

1. `swift build` и `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` — без ошибок, все тесты проходят. Новую логику класть в `BBBarCore` и покрывать тестами.
2. Для UI — отрисовать PNG в тестовом режиме и посмотреть.
3. `./scripts/build-app.sh`, перезапустить приложение.
4. Если меняется поведение — обновить `docs/spec.md`.

## Git

- Работать и коммитить в текущей ветке (`main`), новых веток не создавать без просьбы.
- Коммитить и пушить только по просьбе пользователя.
- `build/` и `.build/` не коммитить.
