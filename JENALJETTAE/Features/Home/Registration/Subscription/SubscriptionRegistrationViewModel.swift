//
//  SubscriptionRegistrationViewModel.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/6/26.
//

import Foundation
import Combine

// MARK: - Subscription Registration ViewModel | 입력 상태·검증·저장 관리
@MainActor
final class SubscriptionRegistrationViewModel: ObservableObject, RegistrationReminderManaging {
    // MARK: - Input State | 구독 입력값
    @Published var title = ""
    @Published var cycle: SubscriptionCycle = .monthly
    @Published var subscriptionStartDate: Date?
    @Published private(set) var reminders: [ItemReminder] = [ItemReminder.initial(for: .subscription)]
    @Published var amountText = ""
    @Published var memo = ""
    @Published private(set) var imageData: Data?

    // MARK: - Reminder Context | 등록 유형 및 공통 알림 상태 연결
    var reminderType: ManagedItemType { .subscription }
    var reminderTarget: ItemReminderTarget { .subscription(startDate: subscriptionStartDate, cycle: cycle) }
    var hasScheduleTime: Bool { false }
    func replaceReminderSelection(with values: [ItemReminder]) { reminders = values }

    // MARK: - Save State | 저장 진행·완료·오류 상태
    @Published private(set) var isSaving = false
    @Published private(set) var hasSaved = false
    @Published var showsSaveError = false
    @Published private(set) var saveErrorMessage = ""

    // MARK: - Save Alert Title | 지난 알림일 때 안내 제목 구분
    var saveErrorTitle: String {
        saveErrorMessage == ReminderSaveValidationError.pastFireDate.localizedDescription
            ? "알림 시간을 확인해 주세요" : "정기 구독 저장 실패"
    }

    private var normalizedAmount: String {
        amountText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
    }

    var isInvalidAmount: Bool {
        !normalizedAmount.isEmpty && (Int(normalizedAmount).map { $0 >= 0 } != true)
    }

    var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        subscriptionStartDate != nil && !isInvalidAmount &&
        reminders.isValidReminderSelection && !isSaving && !hasSaved
    }

    // MARK: - Edit Item | 기존 구독 시작일·주기·금액 복원
    func apply(editingItem item: ManagedItem) {
        guard item.type == .subscription else { return }
        title = item.title
        cycle = item.subscriptionCycle ?? .monthly
        subscriptionStartDate = item.startDate
        amountText = item.subscriptionAmount.map(String.init) ?? ""
        memo = item.memo ?? ""
        imageData = item.imageData
        reminders = item.reminders
    }

    // MARK: - Image | 공통 이미지 컴포넌트와 연결
    func setImage(_ data: Data) { imageData = data }
    func removeImage() { imageData = nil }

    // MARK: - Save | Draft 생성 후 UseCase에 위임
    func save(using useCase: SaveSubscriptionUseCase, editingItem: ManagedItem? = nil) -> ManagedItem? {
        guard canSave else { return nil }
        isSaving = true
        defer { isSaving = false }

        let draft = SubscriptionDraft(
            title: title,
            cycle: cycle,
            subscriptionStartDate: subscriptionStartDate,
            amount: Int(normalizedAmount),
            memo: memo,
            imageData: imageData
        )

        do {
            try ValidateReminderBeforeSavingUseCase().execute(reminders: reminders, target: .subscription(startDate: subscriptionStartDate, cycle: cycle))
            let item = try useCase.execute(draft: draft, editingItem: editingItem, reminders: reminders)
            hasSaved = true
            return item
        } catch {
            saveErrorMessage = error.localizedDescription
            showsSaveError = true
            return nil
        }
    }
}
