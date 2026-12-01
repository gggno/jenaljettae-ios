//
//  ItemReminder.swift
//  JENALJETTAE
//

import Foundation

// MARK: - Reminder Timing | 날짜 기준 또는 시작 시각 기준 알림
enum ItemReminderTiming: String, Codable {
    case daysBefore
    case minutesBefore
}

// MARK: - Item Reminder | 항목별 알림 한 건의 설정
struct ItemReminder: Identifiable, Codable, Equatable {
    var id: UUID
    var timing: ItemReminderTiming
    var offset: Int
    var timeOfDayMinutes: Int

    init(id: UUID = UUID(), timing: ItemReminderTiming, offset: Int, timeOfDayMinutes: Int = 540) {
        self.id = id
        self.timing = timing
        self.offset = offset
        self.timeOfDayMinutes = timeOfDayMinutes
    }

    // MARK: - Reminder Defaults | 유형별 단일 알림 기본값
    static func initial(for type: ManagedItemType, hasScheduleTime: Bool = false) -> ItemReminder {
        switch type {
        case .coupon: return ItemReminder(timing: .daysBefore, offset: 3)
        case .pass, .subscription: return ItemReminder(timing: .daysBefore, offset: 1)
        case .schedule:
            return hasScheduleTime
                ? ItemReminder(timing: .minutesBefore, offset: 60)
                : ItemReminder(timing: .daysBefore, offset: 1)
        }
    }
}

// MARK: - Reminder Validation | 알림은 항목당 최대 한 개
extension Array where Element == ItemReminder {
    var isValidReminderSelection: Bool {
        count <= 1 && allSatisfy {
            $0.offset >= 0 && (0..<1440).contains($0.timeOfDayMinutes) &&
            ($0.timing == .daysBefore || $0.offset > 0)
        }
    }
}
