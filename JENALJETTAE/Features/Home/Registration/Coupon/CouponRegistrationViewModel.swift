//
//  CouponRegistrationViewModel.swift
//  JENALJETTAE
//
//  Created by 정근호 on 10/28/26.
//

import Foundation
import Combine

// MARK: - Coupon Registration ViewModel | 쿠폰 입력값과 이미지 및 저장 상태 관리
@MainActor
final class CouponRegistrationViewModel: ObservableObject, RegistrationReminderManaging {

    // MARK: - Coupon Information | 쿠폰 입력값 관리
    @Published var couponTitle = ""
    @Published var brand = ""
    @Published var couponNumber = ""
    @Published var memo = ""
    @Published var expiryDate: Date?
    @Published private(set) var reminders: [ItemReminder] = [ItemReminder.initial(for: .coupon)]

    // MARK: - Coupon Image | 선택한 쿠폰 이미지 데이터 관리
    @Published private(set) var imageData: Data?

    // MARK: - Reminder Context | 등록 유형 및 공통 알림 상태 연결
    var reminderType: ManagedItemType { .coupon }
    var reminderTarget: ItemReminderTarget { .deadline(expiryDate) }
    var hasScheduleTime: Bool { false }
    func replaceReminderSelection(with values: [ItemReminder]) { reminders = values }

    // MARK: - Save State | 쿠폰 저장 상태 및 오류 관리
    @Published private(set) var isSaving = false
    @Published private(set) var hasSaved = false
    @Published var showsSaveError = false
    @Published private(set) var saveErrorMessage = ""

    // MARK: - Save Alert Title | 지난 알림일 때 안내 제목 구분
    var saveErrorTitle: String {
        saveErrorMessage == ReminderSaveValidationError.pastFireDate.localizedDescription
            ? "알림 시간을 확인해 주세요" : "쿠폰 저장 실패"
    }

    // MARK: - Apply Draft | Gemini 추출 결과를 쿠폰 입력값에 적용
    func apply(draft: CouponDraft) {
        couponTitle = draft.title ?? ""
        brand = draft.brand ?? ""
        couponNumber = draft.couponNumber ?? ""
        expiryDate = draft.expiryDate
    }

    // MARK: - Edit Item | 수정할 쿠폰의 기존 데이터 적용
    func apply(editingItem item: ManagedItem) {
        guard item.type == .coupon else { return }
        couponTitle = item.title
        brand = item.detail
        couponNumber = item.couponNumber ?? ""
        memo = item.memo ?? ""
        expiryDate = item.endDate ?? item.startDate
        imageData = item.imageData
        reminders = item.reminders
    }

    // MARK: - Set Image | 쿠폰 이미지 추가 또는 변경
    func setImage(_ data: Data) { imageData = data }

    // MARK: - Remove Image | 쿠폰 이미지만 삭제하고 입력값 유지
    func removeImage() { imageData = nil }

    // MARK: - Save Validation | 필수값 및 중복 저장 여부 확인
    var canSave: Bool {
        !couponTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        expiryDate != nil && reminders.isValidReminderSelection && !isSaving && !hasSaved
    }

    // MARK: - Save Coupon | 최종 쿠폰 정보와 이미지 데이터를 UseCase로 전달
    func saveCoupon(using useCase: SaveCouponUseCase, editingItem: ManagedItem? = nil) -> ManagedItem? {
        guard canSave else { return nil }
        isSaving = true
        defer { isSaving = false }

        do {
            try ValidateReminderBeforeSavingUseCase().execute(reminders: reminders, target: .deadline(expiryDate))
            let item = try useCase.execute(
                title: couponTitle,
                brand: brand,
                expiryDate: expiryDate,
                couponNumber: couponNumber,
                memo: memo,
                imageData: imageData,
                reminders: reminders,
                editingItem: editingItem
            )
            hasSaved = true
            return item
        } catch {
            saveErrorMessage = error.localizedDescription
            showsSaveError = true
            return nil
        }
    }
}
