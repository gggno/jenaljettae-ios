//
//  RegistrationReminderPermission.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/26/26.
//

import Combine

// MARK: - Registration Reminder Permission | 등록·수정 화면의 알림 권한 관리
@MainActor
final class RegistrationReminderPermission: ObservableObject {
    @Published private(set) var status: NotificationPermissionStatus?
    @Published private(set) var isChecking = false
    @Published var showsPermissionAlert = false

    private let repository = SystemNotificationPermissionRepository()
    private var permissionTask: Task<Void, Never>?

    var isAuthorized: Bool { status == .authorized }
    var canToggle: Bool { !isChecking && (isAuthorized || status == .notDetermined) }

    var permissionMessage: String {
        if status == .denied {
            return "알림 권한이 꺼져 있어요. 알림을 저장하려면 설정에서 알림을 허용해 주세요."
        }
        return "알림을 저장하려면 제날제때의 알림 권한을 허용해 주세요."
    }

    // MARK: - Refresh | 앱 설정에서 돌아오면 현재 권한을 다시 확인
    func refresh() async {
        guard !isChecking else { return }
        let current = await repository.authorizationStatus()
        guard !Task.isCancelled, !isChecking else { return }
        status = current
    }

    // MARK: - Save | 알림이 있는 항목만 저장 직전에 권한 확인
    func save(hasReminder: Bool, perform action: @escaping @MainActor () -> Void) {
        guard !isChecking else { return }
        if hasReminder {
            performWhenAuthorized(action)
        } else {
            action()
        }
    }

    // MARK: - Authorize | 아직 권한을 요청하지 않았다면 시스템 팝업 표시
    func performWhenAuthorized(_ action: @escaping @MainActor () -> Void) {
        guard !isChecking else { return }
        isChecking = true
        permissionTask = Task {
            defer {
                isChecking = false
                permissionTask = nil
            }

            var current = await repository.authorizationStatus()
            guard !Task.isCancelled else { return }
            if current == .notDetermined {
                do {
                    _ = try await LocalNotificationScheduler().requestAuthorization()
                } catch {
                    print("[LocalNotification] 알림 권한 요청 실패:", error)
                }
                current = await repository.authorizationStatus()
            }

            guard !Task.isCancelled else { return }
            status = current
            guard isAuthorized else {
                showsPermissionAlert = true
                return
            }
            action()
        }
    }

    func cancelPendingCheck() { permissionTask?.cancel() }
}
