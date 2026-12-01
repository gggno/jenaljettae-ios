//
//  ManagedItemNotificationSyncService.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import Foundation
import Combine

// MARK: - Notification Sync Service | 저장 완료된 항목과 로컬 알림 예약 동기화
@MainActor
final class ManagedItemNotificationSyncService: ObservableObject {
    static let shared = ManagedItemNotificationSyncService()

    @Published private(set) var lastErrorMessage: String?

    private let scheduler = LocalNotificationScheduler()
    private let settingsRepository: any NotificationSettingsRepository = UserDefaultsNotificationSettingsRepository()

    var isEnabled: Bool { settingsRepository.isEnabled }
    private var pendingOperation: Task<Void, Never>?
    private var recoveryRepository: (any ManagedItemRepository)?

    private init() {}

    // MARK: - Global Settings | 설정 저장 및 기존 예약 갱신
    func setEnabled(_ enabled: Bool, repository: any ManagedItemRepository) async {
        settingsRepository.setEnabled(enabled)
        lastErrorMessage = nil
        reconcile(repository: repository)
        await pendingOperation?.value
    }

    // MARK: - Save | 저장 성공 이후 알림을 등록·변경·취소
    func itemSaved(_ item: ManagedItem) {
        enqueue { [weak self] in
            guard let self else { return }
            do {
                // 등록·수정 후에는 전체 항목을 다시 읽어 동일 시각 알림을 즉시 통합한다.
                if let repository = self.recoveryRepository {
                    let items = try repository.fetchItems()
                    _ = try await self.scheduler.reconcile(items: items)
                } else {
                    // 홈 복구 Modifier 실행 전 저장된 경우 기존 개별 예약으로 안전하게 처리한다.
                    try await self.synchronize(item)
                }
            } catch {
                self.lastErrorMessage = "\(item.title): \(error.localizedDescription)"
                print("[LocalNotification] 알림 동기화 실패:", error)
            }
        }
    }

    // MARK: - Delete | 저장소 삭제 성공 이후 해당 알림 예약 취소
    func itemDeleted(id: UUID) {
        enqueue { [weak self] in
            guard let self else { return }
            if let repository = self.recoveryRepository {
                do {
                    let items = try repository.fetchItems()
                    _ = try await self.scheduler.reconcile(items: items)
                } catch {
                    self.lastErrorMessage = "삭제 후 알림을 갱신하지 못했어요. \(error.localizedDescription)"
                    print("[LocalNotification] 삭제 후 통합 예약 갱신 실패:", error)
                }
            } else {
                await self.scheduler.cancel(itemID: id.uuidString)
            }
        }
    }

    // MARK: - Recovery | 저장소를 다시 읽어 예약 누락·변경·삭제 복구
    func reconcile(repository: any ManagedItemRepository) {
        recoveryRepository = repository
        enqueue { [weak self] in
            guard let self else { return }
            do {
                // 조회에 실패하면 기존 시스템 알림을 절대로 삭제하지 않는다.
                let items = try repository.fetchItems()
                let result = try await self.scheduler.reconcile(items: items)
                print("[LocalNotification] 복구 완료: 유지/예약 \(result.scheduledCount)건, 신규/갱신 \(result.addedCount)건, 취소 \(result.removedCount)건, 보류 \(result.deferredCount)건")
            } catch LocalNotificationSchedulerError.authorizationRequired {
                // 최초 실행 권한 팝업 응답 전에는 다음 앱 활성화 시 재점검한다.
            } catch LocalNotificationSchedulerError.authorizationDenied {
                // 거부 상태에서는 예약을 건드리지 않고 앱은 정상 동작한다.
            } catch {
                self.lastErrorMessage = "알림 예약을 점검하지 못했어요. \(error.localizedDescription)"
                print("[LocalNotification] 예약 복구 실패:", error)
            }
        }
    }

    // MARK: - Error | 알림 예약 오류 안내 닫기
    func clearError() { lastErrorMessage = nil }

    // MARK: - Queue | 저장·수정·삭제가 겹쳐도 호출 순서대로 처리
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = pendingOperation
        pendingOperation = Task { @MainActor in
            await previous?.value
            guard self.isEnabled else {
                await self.scheduler.cancelAllManagedNotifications()
                return
            }
            await operation()
            if !self.isEnabled { await self.scheduler.cancelAllManagedNotifications() }
        }
    }

    // MARK: - Synchronize | 기존 도메인 값으로 예약 기준 만들기
    private func synchronize(_ item: ManagedItem) async throws {
        let itemID = item.id.uuidString

        // OFF인 항목은 권한 요청 없이 기존 예약만 제거한다.
        guard let reminder = item.reminders.first else {
            await scheduler.cancel(itemID: itemID)
            return
        }

        guard item.reminders.isValidReminderSelection else {
            throw LocalNotificationSchedulerError.invalidReminder
        }

        let target: ItemReminderTarget
        switch item.type {
        case .coupon, .pass:
            target = .deadline(item.endDate ?? item.startDate)
        case .schedule:
            target = .schedule(startDate: item.startDate, startTimeMinutes: item.scheduleTimeMinutes)
        case .subscription:
            guard let cycle = item.subscriptionCycle else {
                throw LocalNotificationSchedulerError.invalidReminder
            }
            target = .subscription(startDate: item.startDate, cycle: cycle)
        }

        _ = try await scheduler.schedule(
            itemID: itemID,
            type: item.type,
            title: item.title,
            reminder: reminder,
            target: target
        )
    }
}
