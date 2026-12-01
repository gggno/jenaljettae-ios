import Foundation

// MARK: - Notification Settings | 전체 알림 설정 저장
@MainActor
final class UserDefaultsNotificationSettingsRepository: NotificationSettingsRepository {
    private let defaults: UserDefaults
    private let storageKey = "jnt.notifications.enabled"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var isEnabled: Bool {
        defaults.object(forKey: storageKey) == nil || defaults.bool(forKey: storageKey)
    }

    func setEnabled(_ enabled: Bool) { defaults.set(enabled, forKey: storageKey) }
}
