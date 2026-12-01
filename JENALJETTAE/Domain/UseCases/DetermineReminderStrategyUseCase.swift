//
//  DetermineReminderStrategyUseCase.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import Foundation

// MARK: - Reminder Scheduling Strategy | 반복 예약 또는 개별 예약 결과
enum ReminderSchedulingStrategy {
    case repeating([DateComponents])
    case individual([Date])
}

// MARK: - Determine Reminder Strategy UseCase | 정기 구독 A/B 예약 방식 판단
struct DetermineReminderStrategyUseCase {
    private let dateCalculator = CalculateReminderDatesUseCase()
    private let reminderEditor = EditItemRemindersUseCase()

    func execute(
        reminder: ItemReminder,
        startDate: Date,
        cycle: SubscriptionCycle,
        referenceDate: Date = .now,
        individualCount: Int = 12
    ) -> ReminderSchedulingStrategy {
        let dates = dateCalculator.execute(
            reminder: reminder,
            target: .subscription(startDate: startDate, cycle: cycle),
            referenceDate: referenceDate,
            count: individualCount
        )

        // MARK: - B Strategy | 반복할 수 없는 설정은 개별 예약
        guard reminder.timing == .daysBefore,
              (0...EditItemRemindersUseCase.maximumLeadDays).contains(reminder.offset),
              (0..<1440).contains(reminder.timeOfDayMinutes),
              !dates.isEmpty,
              let components = repeatingComponents(reminder: reminder, startDate: startDate, cycle: cycle),
              isSafeToStartRepeating(components, futureDates: dates, referenceDate: referenceDate)
        else { return .individual(dates) }

        return .repeating(components)
    }

    // MARK: - Repeating Pattern | 윤년까지 포함해 월별 날짜 고정 여부 검증
    private func repeatingComponents(
        reminder: ItemReminder,
        startDate: Date,
        cycle: SubscriptionCycle
    ) -> [DateComponents]? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let anchorMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: startDate)) else { return nil }

        // 월말 보정이나 전월 이동이 불필요한 경우는 빠르게 확정할 수 있다.
        let anchorDay = calendar.component(.day, from: startDate)
        if anchorDay <= 28 && reminder.offset < anchorDay {
            let fireDay = anchorDay - reminder.offset
            let hour = reminder.timeOfDayMinutes / 60
            let minute = reminder.timeOfDayMinutes % 60
            if cycle == .monthly { return [DateComponents(day: fireDay, hour: hour, minute: minute)] }
            let anchorMonthNumber = calendar.component(.month, from: startDate)
            return (1...(12 / cycle.intervalMonths)).map { index in
                let month = (anchorMonthNumber - 1 + index * cycle.intervalMonths) % 12 + 1
                return DateComponents(month: month, day: fireDay, hour: hour, minute: minute)
            }
        }

        var patternDays: [Int: (month: Int, day: Int)] = [:]
        let repetitions = 400 * 12 / cycle.intervalMonths

        // Gregorian 달력은 400년마다 날짜 배치가 반복된다.
        for index in 1...repetitions {
            guard let targetMonth = calendar.date(byAdding: .month, value: index * cycle.intervalMonths, to: anchorMonth),
                  let billingDate = cycle.billingDate(from: startDate, in: targetMonth),
                  let fireDate = reminderEditor.reminderDate(for: reminder, targetDate: billingDate, calendar: calendar)
            else { return nil }

            let billingMonth = calendar.component(.month, from: billingDate)
            let fireMonth = calendar.component(.month, from: fireDate)
            let fireDay = calendar.component(.day, from: fireDate)

            if let existing = patternDays[billingMonth] {
                guard existing.month == fireMonth && existing.day == fireDay else { return nil }
            } else {
                patternDays[billingMonth] = (fireMonth, fireDay)
            }
        }

        let hour = reminder.timeOfDayMinutes / 60
        let minute = reminder.timeOfDayMinutes % 60

        // 매월 동일한 날짜면 월 지정이 없는 반복 트리거 1개만 사용한다.
        if cycle == .monthly,
           let first = patternDays[1],
           patternDays.count == 12,
           patternDays.values.allSatisfy({ $0.day == first.day && $0.month > 0 }) {
            return [DateComponents(day: first.day, hour: hour, minute: minute)]
        }

        // 2·3·6·12개월 주기는 실제 발송 월/일별 연간 반복 트리거를 사용한다.
        let patterns = patternDays.values.sorted { $0.month == $1.month ? $0.day < $1.day : $0.month < $1.month }
        guard Set(patterns.map { "\($0.month)-\($0.day)" }).count == patterns.count else { return nil }
        return patterns.map { DateComponents(month: $0.month, day: $0.day, hour: hour, minute: minute) }
    }

    // MARK: - First Trigger Safety | 첫 결제 전에 반복 알림이 울리는 경우 방지
    private func isSafeToStartRepeating(
        _ components: [DateComponents],
        futureDates: [Date],
        referenceDate: Date
    ) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current

        for component in components {
            guard let expected = futureDates.first(where: { date in
                let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
                return (component.month == nil || component.month == parts.month) &&
                    component.day == parts.day && component.hour == parts.hour && component.minute == parts.minute
            }),
                  let next = calendar.nextDate(after: referenceDate, matching: component, matchingPolicy: .strict),
                  abs(next.timeIntervalSince(expected)) < 1
            else { return false }
        }
        return true
    }
}
