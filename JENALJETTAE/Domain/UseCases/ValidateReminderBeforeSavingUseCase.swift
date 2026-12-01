//
//  ValidateReminderBeforeSavingUseCase.swift
//  JENALJETTAE
//

import Foundation

// MARK: - Reminder Save Validation Error | 저장 전 알림 시각 검증 오류
enum ReminderSaveValidationError: LocalizedError, Equatable {
    case invalidReminder
    case missingTargetDate
    case pastFireDate
    case noUpcomingSubscriptionDate

    var errorDescription: String? {
        switch self {
        case .invalidReminder:
            return "알림 설정을 확인해 주세요."
        case .missingTargetDate:
            return "알림의 기준 날짜를 먼저 선택해 주세요."
        case .pastFireDate:
            return "설정한 알림 시간이 이미 지났어요. 알림 시간을 변경하거나 알림을 끄고 저장해 주세요."
        case .noUpcomingSubscriptionDate:
            return "앞으로 예약할 수 있는 구독 알림이 없어요. 알림 설정을 확인해 주세요."
        }
    }
}

// MARK: - Validate Reminder Before Saving UseCase | 지난 단발성 알림 저장 차단
struct ValidateReminderBeforeSavingUseCase {
    private let editor = EditItemRemindersUseCase()
    private let calculator = CalculateReminderDatesUseCase()

    func execute(
        reminders: [ItemReminder],
        target: ItemReminderTarget,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) throws {
        guard reminders.isValidReminderSelection else {
            throw ReminderSaveValidationError.invalidReminder
        }

        // MARK: - Reminder Disabled | 알림 OFF는 날짜와 관계없이 저장 가능
        guard let reminder = reminders.first else { return }

        switch target {
        case .deadline(let deadline):
            guard reminder.timing == .daysBefore else {
                throw ReminderSaveValidationError.invalidReminder
            }
            guard let deadline else { throw ReminderSaveValidationError.missingTargetDate }
            guard let fireDate = editor.reminderDate(for: reminder, targetDate: deadline, calendar: calendar) else {
                throw ReminderSaveValidationError.invalidReminder
            }
            guard fireDate > referenceDate else { throw ReminderSaveValidationError.pastFireDate }

        case .schedule(let startDate, let startTimeMinutes):
            guard let startDate else { throw ReminderSaveValidationError.missingTargetDate }
            guard reminder.timing == .daysBefore || startTimeMinutes != nil else {
                throw ReminderSaveValidationError.invalidReminder
            }
            guard let fireDate = editor.reminderDate(
                for: reminder,
                targetDate: startDate,
                startTimeMinutes: startTimeMinutes,
                calendar: calendar
            ) else { throw ReminderSaveValidationError.invalidReminder }
            guard fireDate > referenceDate else { throw ReminderSaveValidationError.pastFireDate }

        case .subscription(let startDate, let cycle):
            guard reminder.timing == .daysBefore else {
                throw ReminderSaveValidationError.invalidReminder
            }
            guard let startDate else { throw ReminderSaveValidationError.missingTargetDate }

            // MARK: - Next Billing Cycle | 지난 회차는 건너뛰고 다음 유효 회차 검색
            let upcoming = calculator.execute(
                reminder: reminder,
                target: .subscription(startDate: startDate, cycle: cycle),
                referenceDate: referenceDate,
                count: 1,
                calendar: calendar
            )
            guard !upcoming.isEmpty else {
                throw ReminderSaveValidationError.noUpcomingSubscriptionDate
            }
        }
    }
}
