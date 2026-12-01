//
//  NotificationSyncAlertModifier.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import SwiftUI

// MARK: - Notification Sync Alert | 앱에 저장된 항목의 로컬 알림 예약 실패 안내
private struct NotificationSyncAlertModifier: ViewModifier {
    @ObservedObject private var syncService = ManagedItemNotificationSyncService.shared

    func body(content: Content) -> some View {
        content.alert(
            "알림을 예약하지 못했어요",
            isPresented: Binding(
                get: { syncService.lastErrorMessage != nil },
                set: { if !$0 { syncService.clearError() } }
            )
        ) {
            Button("확인", role: .cancel) { syncService.clearError() }
        } message: {
            Text(syncService.lastErrorMessage ?? "알림 설정을 확인해주세요.")
        }
    }
}

// MARK: - Notification Sync Alert View | 앱 루트 화면에서 한 번만 연결
extension View {
    func notificationSyncAlert() -> some View { modifier(NotificationSyncAlertModifier()) }
}
