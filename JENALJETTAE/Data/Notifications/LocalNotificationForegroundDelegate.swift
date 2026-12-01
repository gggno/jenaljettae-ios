//
//  LocalNotificationForegroundDelegate.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import Foundation
import UserNotifications

// MARK: - Local Notification Foreground Delegate | 알림 표시 및 터치 처리
@MainActor
final class LocalNotificationForegroundDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalNotificationForegroundDelegate()

    // MARK: - Will Present | 앱 사용 중 배너·소리 표시
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let enabled = await MainActor.run { ManagedItemNotificationSyncService.shared.isEnabled }
        return enabled ? [.banner, .list, .sound] : []
    }

    // MARK: - Did Receive | 알림 터치 시 메인 스레드에서 화면 이동 요청
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        // 사용자가 알림을 직접 터치했는지 확인
        let isDefaultAction = response.actionIdentifier == UNNotificationDefaultActionIdentifier

        // 알림 생성 시 저장한 항목 ID 조회
        let userInfo = response.notification.request.content.userInfo

        // 단일 알림과 통합 알림의 ID를 배열 형태로 통일
        let itemIDs = userInfo["managedItemIDs"] as? [String]
            ?? (userInfo["managedItemID"] as? String).map { [$0] }
            ?? []

        // 문자열로 저장된 ID를 UUID로 변환
        let ids = itemIDs.compactMap { UUID(uuidString: $0) }

        // 화면 이동 요청과 알림 응답 완료 처리를 메인 스레드에서 실행
        DispatchQueue.main.async {
            defer { completionHandler() }

            guard isDefaultAction, !ids.isEmpty else { return }

            print("[LocalNotification] 알림 터치:", ids)
            print("[LocalNotification] 메인 스레드:", Thread.isMainThread)

            NotificationNavigationRouter.shared.open(itemIDs: ids)
        }
    }
}
