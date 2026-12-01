//
//  PassRegistrationViewModel.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/5/26.
//

import Foundation
import Combine

// MARK: - Pass Registration ViewModel | 이용권 입력 상태 및 저장 관리
@MainActor
final class PassRegistrationViewModel: ObservableObject, RegistrationReminderManaging {
    // MARK: - Input State | 이용권 입력값
    @Published var passTitle = ""
    @Published var place = ""
    @Published var startDate: Date?
    @Published var endDate: Date?
    @Published private(set) var reminders: [ItemReminder] = [ItemReminder.initial(for: .pass)]
    @Published var passNumber = ""
    @Published var memo = ""
    @Published private(set) var imageData: Data?

    // MARK: - Reminder Context | 등록 유형 및 공통 알림 상태 연결
    var reminderType: ManagedItemType { .pass }
    var reminderTarget: ItemReminderTarget { .deadline(endDate) }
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
            ? "알림 시간을 확인해 주세요" : "이용권 저장 실패"
    }

    // MARK: - Validation | 이름과 이용 기간 검증
    var isInvalidDateRange: Bool {
        guard let startDate, let endDate else { return false }
        return Calendar.current.compare(startDate, to: endDate, toGranularity: .day) == .orderedDescending
    }

    var canSave: Bool {
        !passTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        startDate != nil && endDate != nil && !isInvalidDateRange &&
        reminders.isValidReminderSelection && !isSaving && !hasSaved
    }

    // MARK: - Edit Item | 기존 이용권 정보 적용
    func apply(editingItem item: ManagedItem) {
        guard item.type == .pass else { return }
        passTitle = item.title
        place = item.detail
        startDate = item.startDate
        endDate = item.endDate ?? item.startDate
        passNumber = item.couponNumber ?? ""
        memo = item.memo ?? ""
        imageData = item.imageData
        reminders = item.reminders
    }

    // MARK: - Image | 이미지 선택·제거
    func setImage(_ data: Data) { imageData = data }
    func removeImage() { imageData = nil }

    // MARK: - Save | 입력값을 PassDraft로 변환하여 저장
    func savePass(using useCase: SavePassUseCase, editingItem: ManagedItem? = nil) -> ManagedItem? {
        guard canSave else { return nil }
        isSaving = true
        defer { isSaving = false }

        let draft = PassDraft(
            title: passTitle,
            place: place,
            startDate: startDate,
            endDate: endDate,
            passNumber: passNumber,
            memo: memo,
            imageData: imageData
        )

        do {
            try ValidateReminderBeforeSavingUseCase().execute(reminders: reminders, target: .deadline(endDate))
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
