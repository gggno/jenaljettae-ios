//
//  CalculateReminderDatesUseCase.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import Foundation

// MARK: - Calculate Reminder Dates UseCase | 알림 유형별 미래 발송 시각 계산
struct CalculateReminderDatesUseCase {
    private let editor = EditItemRemindersUseCase()

    func execute(
        reminder: ItemReminder,
        target: ItemReminderTarget,
        referenceDate: Date = .now,
        count: Int = 12,
        calendar: Calendar = .current
    ) -> [Date] {
        guard count > 0 else { return [] }

        switch target {
        case .deadline(let date):
            guard let date, let fireDate = editor.reminderDate(
                for: reminder, targetDate: date, calendar: calendar
            ), fireDate > referenceDate else { return [] }
            return [fireDate]

        case .schedule(let startDate, let startTimeMinutes):
            guard let startDate, let fireDate = editor.reminderDate(
                for: reminder, targetDate: startDate,
                startTimeMinutes: startTimeMinutes, calendar: calendar
            ), fireDate > referenceDate else { return [] }
            return [fireDate]

        case .subscription(let startDate, let cycle):
            guard let startDate,
                  reminder.timing == .daysBefore,
                  (0...EditItemRemindersUseCase.maximumLeadDays).contains(reminder.offset),
                  (0..<1440).contains(reminder.timeOfDayMinutes),
                  let firstPossibleBillingDay = calendar.date(
                    byAdding: .day, value: reminder.offset,
                    to: calendar.startOfDay(for: referenceDate)
                  ) else { return [] }

            // 기존 SubscriptionCycle 정책 유지: 구독 시작일 다음 결제부터 알림 계산
            let billingDates = cycle.upcomingBillingDates(
                from: startDate,
                count: count + 2,
                referenceDate: firstPossibleBillingDay
            )

            return Array(billingDates.compactMap {
                editor.reminderDate(for: reminder, targetDate: $0, calendar: calendar)
            }.filter { $0 > referenceDate }.prefix(count))
        }
    }
}
