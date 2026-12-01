import Foundation

// MARK: - Notification Settings Repository | 전체 알림 설정
@MainActor
protocol NotificationSettingsRepository {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool)
}
