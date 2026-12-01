//
//  JENALJETTAEApp.swift
//  JENALJETTAE
//
//  Created by 정근호 on 10/9/26.
//

import SwiftUI
import SwiftData

// MARK: - JENALJETTAE App | 앱 초기화 및 로컬 알림 권한 관리
@main
struct JENALJETTAEApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .task {
                    await requestNotificationPermissionIfNeeded()
                }
        }
        .modelContainer(for: ManagedItemEntity.self)
    }

    // MARK: - Notification Authorization | 앱 최초 실행 시 알림 권한 요청
    @MainActor
    private func requestNotificationPermissionIfNeeded() async {
        let scheduler = LocalNotificationScheduler()

        guard await scheduler.authorizationStatus() == .notDetermined else { return }

        do {
            let granted = try await scheduler.requestAuthorization()
            print("[LocalNotification] 알림 권한 허용:", granted)
        } catch {
            print("[LocalNotification] 알림 권한 요청 실패:", error)
        }
    }
}
