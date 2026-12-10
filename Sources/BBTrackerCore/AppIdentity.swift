import Foundation

/// Идентификатор приложения.
public enum AppIdentity {
    /// Bundle id Mac и iPhone; от него же — имена записей Keychain и группы (`<id>.passwords`, `<id>.shared`…).
    public static let id = "com.turretlabs.bbtracker"
}
