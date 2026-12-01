//
//  HomeNotificationRecoveryModifier.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import SwiftUI

// MARK: - Home Notification Recovery | 앱 진입·복귀 시 저장 항목 알림 재점검
struct HomeNotificationRecoveryModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let repository: any ManagedItemRepository

    func body(content: Content) -> some View {
        content
            .task {
                ManagedItemNotificationSyncService.shared.reconcile(repository: repository)
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                ManagedItemNotificationSyncService.shared.reconcile(repository: repository)
            }
    }
}
