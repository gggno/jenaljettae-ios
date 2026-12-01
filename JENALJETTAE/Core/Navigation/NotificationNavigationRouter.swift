//
//  NotificationNavigationRouter.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/24/26.
//

import Foundation
import Combine

// MARK: - Home Navigation Route | 홈 화면에서 이동할 화면 정의
enum HomeNavigationRoute: Hashable {
    case detail(UUID)
    case notificationItems([UUID])
}

// MARK: - Notification Navigation Request | 알림을 통한 화면 이동 요청
struct NotificationNavigationRequest: Equatable {
    let id = UUID()
    let itemIDs: [UUID]
}

// MARK: - Notification Navigation Router | 알림 화면 이동 요청 관리
@MainActor
final class NotificationNavigationRouter: ObservableObject {
    static let shared = NotificationNavigationRouter()

    // 화면에서 처리할 알림 이동 요청
    @Published private(set) var pendingRequest: NotificationNavigationRequest?

    private init() {}

    // MARK: - Open | 알림에서 전달받은 항목 ID 저장
    func open(itemIDs: [UUID]) {
        var seen = Set<UUID>()
        let uniqueIDs = itemIDs.filter { seen.insert($0).inserted }

        guard !uniqueIDs.isEmpty else { return }
        pendingRequest = NotificationNavigationRequest(itemIDs: uniqueIDs)
    }

    // MARK: - Consume | 처리 완료된 화면 이동 요청 제거
    func consume(_ request: NotificationNavigationRequest) {
        guard pendingRequest?.id == request.id else { return }
        pendingRequest = nil
    }
}
