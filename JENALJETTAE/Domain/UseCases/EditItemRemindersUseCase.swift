//
//  EditItemRemindersUseCase.swift
//  JENALJETTAE
//

import Foundation

// MARK: - Reminder Target | 알림 날짜 계산에 필요한 도메인 입력값
enum ItemReminderTarget {
    case deadline(Date?)
    case schedule(startDate: Date?, startTimeMinutes: Int?)
    case subscription(startDate: Date?, cycle: SubscriptionCycle)
}

// MARK: - Reminder Edit Action | 알림 설정 변경 요청
enum ItemReminderEditAction {
    case setEnabled(Bool)
    case setOffset(id: UUID, value: Int)
    case setTime(id: UUID, minutes: Int)
    case scheduleTimeChanged
}

// MARK: - Edit Item Reminders UseCase | 알림 개수·설정 변경·예정 시각 규칙
struct EditItemRemindersUseCase {

    // MARK: - Reminder Limits | DatePicker에서 선택할 수 있는 최대 알림 범위
    static let maximumLeadDays = 30
    static let maximumLeadMinutes = 31 * 1440

    // MARK: - Execute | 알림 설정 변경
    func execute(
        reminders: [ItemReminder],
        type: ManagedItemType,
        hasScheduleTime: Bool,
        action: ItemReminderEditAction
    ) -> [ItemReminder] {
        // MARK: - Single Reminder | 과거에 두 개가 저장된 경우 첫 번째만 유지
        let current = Array(reminders.prefix(1))

        switch action {
        case .setEnabled(let enabled):
            if !enabled { return [] }
            return current.isEmpty
                ? [ItemReminder.initial(for: type, hasScheduleTime: hasScheduleTime)]
                : current

        case .setOffset(let id, let value):
            guard let index = current.firstIndex(where: { $0.id == id }) else { return current }
            let isAllowed: Bool
            switch current[index].timing {
            case .daysBefore: isAllowed = (0...Self.maximumLeadDays).contains(value)
            case .minutesBefore: isAllowed = (1...Self.maximumLeadMinutes).contains(value)
            }
            guard isAllowed else { return current }
            var updated = current
            updated[index].offset = value
            return updated

        case .setTime(let id, let minutes):
            guard (0..<1440).contains(minutes),
                  let index = current.firstIndex(where: { $0.id == id }),
                  current[index].timing == .daysBefore else { return current }
            var updated = current
            updated[index].timeOfDayMinutes = minutes
            return updated

        case .scheduleTimeChanged:
            guard type == .schedule else { return current }
            let expected: ItemReminderTiming = hasScheduleTime ? .minutesBefore : .daysBefore
            return current.map { reminder in
                guard reminder.timing != expected else { return reminder }
                var replacement = ItemReminder.initial(for: type, hasScheduleTime: hasScheduleTime)
                replacement.id = reminder.id
                return replacement
            }
        }
    }

    // MARK: - Reminder Date | 단일 기준 날짜에 대한 알림 예정 시각
    func reminderDate(
        for reminder: ItemReminder,
        targetDate: Date,
        startTimeMinutes: Int? = nil,
        calendar: Calendar = .current
    ) -> Date? {
        guard reminder.offset >= 0 else { return nil }
        let day = calendar.startOfDay(for: targetDate)

        switch reminder.timing {
        case .daysBefore:
            guard (0..<1440).contains(reminder.timeOfDayMinutes),
                  let reminderDay = calendar.date(byAdding: .day, value: -reminder.offset, to: day) else { return nil }
            return calendar.date(
                bySettingHour: reminder.timeOfDayMinutes / 60,
                minute: reminder.timeOfDayMinutes % 60,
                second: 0,
                of: reminderDay
            )

        case .minutesBefore:
            guard let startTimeMinutes, (0..<1440).contains(startTimeMinutes),
                  let start = calendar.date(
                    bySettingHour: startTimeMinutes / 60,
                    minute: startTimeMinutes % 60,
                    second: 0,
                    of: day
                  ) else { return nil }
            return calendar.date(byAdding: .minute, value: -reminder.offset, to: start)
        }
    }

    // MARK: - Editing Anchor | 유형별 편집 기준 날짜 및 시각
    func editingAnchor(
        for target: ItemReminderTarget,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Date? {
        switch target {
        case .deadline(let date):
            return date.map { calendar.startOfDay(for: $0) }
        case .schedule(let startDate, let startTimeMinutes):
            guard let startDate else { return nil }
            let day = calendar.startOfDay(for: startDate)
            guard let startTimeMinutes else { return day }
            return calendar.date(bySettingHour: startTimeMinutes / 60,
                                 minute: startTimeMinutes % 60, second: 0, of: day)
        case .subscription(let startDate, let cycle):
            guard let startDate else { return nil }
            return cycle.upcomingBillingDates(from: startDate, count: 1, referenceDate: now).first
        }
    }

    // MARK: - Date Picker Range | 기준일 이전 30일까지 날짜 선택 허용
    func editableDateRange(
        for target: ItemReminderTarget,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> ClosedRange<Date>? {
        guard let anchor = editingAnchor(for: target, now: now, calendar: calendar),
              let firstDay = calendar.date(byAdding: .day, value: -Self.maximumLeadDays,
                                           to: calendar.startOfDay(for: anchor)) else { return nil }
        guard let dayAfterAnchor = calendar.date(byAdding: .day, value: 1,
                                                 to: calendar.startOfDay(for: anchor)) else { return nil }
        return firstDay...dayAfterAnchor.addingTimeInterval(-1)
    }

    // MARK: - Selected Reminder Date | 저장된 상대 시점을 선택 날짜로 변환
    func editingReminderDate(
        for reminder: ItemReminder,
        target: ItemReminderTarget,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Date? {
        guard let anchor = editingAnchor(for: target, now: now, calendar: calendar) else { return nil }
        let startTime: Int?
        switch target {
        case .schedule(_, let minutes): startTime = minutes
        default: startTime = nil
        }
        return reminderDate(for: reminder, targetDate: anchor,
                            startTimeMinutes: startTime, calendar: calendar)
    }

    // MARK: - Selected Reminder Day | 달력에서 고른 날짜를 상대 시점으로 변환
    func offset(for reminder: ItemReminder,
                selectedDay: Date,
                target: ItemReminderTarget,
                now: Date = .now,
                calendar: Calendar = .current) -> Int? {
        guard let range = editableDateRange(for: target, now: now, calendar: calendar),
              let anchor = editingAnchor(for: target, now: now, calendar: calendar),
              let current = editingReminderDate(for: reminder, target: target, now: now, calendar: calendar) else { return nil }
        let day = calendar.startOfDay(for: selectedDay)
        guard range.contains(day) else { return nil }
        switch reminder.timing {
        case .daysBefore:
            return calendar.dateComponents([.day], from: day,
                                           to: calendar.startOfDay(for: anchor)).day
        case .minutesBefore:
            guard let selected = calendar.date(bySettingHour: calendar.component(.hour, from: current),
                                               minute: calendar.component(.minute, from: current),
                                               second: 0, of: day),
                  let offset = calendar.dateComponents([.minute], from: selected, to: anchor).minute,
                  (1...Self.maximumLeadMinutes).contains(offset) else { return nil }
            return offset
        }
    }

    // MARK: - Selected Reminder Time | 시간 선택을 일정 시작 기준 분 차이로 변환
    func offsetForSelectedTime(for reminder: ItemReminder,
                               selectedTime: Date,
                               target: ItemReminderTarget,
                               now: Date = .now,
                               calendar: Calendar = .current) -> Int? {
        guard reminder.timing == .minutesBefore,
              let anchor = editingAnchor(for: target, now: now, calendar: calendar),
              let current = editingReminderDate(for: reminder, target: target, now: now, calendar: calendar),
              let selected = calendar.date(bySettingHour: calendar.component(.hour, from: selectedTime),
                                           minute: calendar.component(.minute, from: selectedTime),
                                           second: 0, of: current),
              let offset = calendar.dateComponents([.minute], from: selected, to: anchor).minute,
              (1...Self.maximumLeadMinutes).contains(offset) else { return nil }
        return offset
    }

    // MARK: - Preview Date | 유형에 맞는 알림 예정 시각
    func previewDate(
        for reminder: ItemReminder,
        target: ItemReminderTarget,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Date? {
        switch target {
        case .deadline(let date):
            guard let date else { return nil }
            return reminderDate(for: reminder, targetDate: date, calendar: calendar)

        case .schedule(let startDate, let startTimeMinutes):
            guard let startDate else { return nil }
            return reminderDate(
                for: reminder,
                targetDate: startDate,
                startTimeMinutes: startTimeMinutes,
                calendar: calendar
            )

        case .subscription(let startDate, let cycle):
            guard reminder.timing == .daysBefore, let startDate,
                  let firstPossibleBill = calendar.date(
                    byAdding: .day,
                    value: reminder.offset,
                    to: calendar.startOfDay(for: now)
                  ) else { return nil }

            // 시작일은 최초 결제일이며, 이후 반복 결제 예정일부터 알림을 계산한다.
            let billingDates = cycle.upcomingBillingDates(
                from: startDate,
                count: 3,
                referenceDate: firstPossibleBill
            )
            return billingDates
                .compactMap { reminderDate(for: reminder, targetDate: $0, calendar: calendar) }
                .first { $0 >= now }
        }
    }
}
