// BBTracker в строке меню — только для macOS. Остальные файлы цели обёрнуты в `#if os(macOS)`,
// а эта пустая точка входа нужна, чтобы схема пакета собиралась под iOS
// (`scripts/test-all.sh ios` гоняет там тесты ядра). Приложение для iPhone — в `iOS/`.
#if !os(macOS)
@main
enum NotMacOS {
    static func main() {}
}
#endif
