//
//  RegistrationReminderManaging.swift
//  JENALJETTAE
//

import Foundation

// MARK: - Registration Reminder Managing | 네 등록 ViewModel의 공통 알림 관리 계약
@MainActor
protocol RegistrationReminderManaging: AnyObject {
    var reminders: [ItemReminder] { get }                           // 현재 ViewModel에 설정된 알림 목록
    var reminderType: ManagedItemType { get }                       // 알림을 설정하는 항목 유형 (쿠폰, 이용권, 정기 구독, 일정)
    var hasScheduleTime: Bool { get }                               // 일정의 시작 시간 설정 여부
    var reminderTarget: ItemReminderTarget { get }                  // 알림 날짜 계산에 필요한 기준 날짜 및 시간 정보
    func replaceReminderSelection(with reminders: [ItemReminder])   // 변경된 알림 목록을 ViewModel에 반영
}

// MARK: - Reminder Actions | UseCase 결과를 ViewModel 상태에 반영
@MainActor
extension RegistrationReminderManaging {
    var isReminderSelectionValid: Bool { reminders.count <= 1 && reminders.isValidReminderSelection }       // 알림 개수 및 설정값의 유효성 확인
    func setReminderEnabled(_ enabled: Bool) { changeReminders(.setEnabled(enabled)) }                      // 알림 활성화 시 기본 알림 생성, 비활성화 시 기존 알림 제거
    func updateReminderOffset(id: UUID, value: Int) { changeReminders(.setOffset(id: id, value: value)) }   // 기준 날짜 또는 시간으로부터의 상대적인 알림 시점 변경
    func synchronizeReminderTiming() { changeReminders(.scheduleTimeChanged) }                              // 일정 시작 시간 설정 여부에 따라 일 단위 또는 분 단위 알림으로 전환

    // 알림 변경 요청을 UseCase에서 처리한 후 결과를 ViewModel에 반영
    private func changeReminders(_ action: ItemReminderEditAction) {
        let updated = EditItemRemindersUseCase().execute(
            reminders: reminders,
            type: reminderType,
            hasScheduleTime: hasScheduleTime,
            action: action
        )
        replaceReminderSelection(with: updated)
    }

    // MARK: - Reminder Display | 시점·시각 표시용 문자열

    // 상대적인 알림 시점을 사용자가 이해할 수 있는 문자열로 변환
    func reminderOffsetTitle(timing: ItemReminderTiming, value: Int) -> String {
        if timing == .daysBefore { return value == 0 ? "당일" : "\(value)일 전" }
        if value % 1440 == 0 { return "\(value / 1440)일 전" }
        if value < 60 { return "\(value)분 전" }
        if value % 60 == 0 { return "\(value / 60)시간 전" }
        return "\(value / 60)시간 \(value % 60)분 전"
    }

    // 항목 유형과 알림 시점을 조합하여 요약 문자열 생성 (예: 만료 3일 전)
    func reminderSummaryTitle(for reminder: ItemReminder) -> String {
        // 항목 유형에 따라 사용할 알림 기준 문구
        let prefix: String
        switch reminderType {
        case .coupon: prefix = "만료"
        case .pass: prefix = "종료"
        case .subscription: prefix = "결제"
        case .schedule: prefix = "시작"
        }
        return "\(prefix) \(reminderOffsetTitle(timing: reminder.timing, value: reminder.offset))"
    }

    // 자정부터의 누적 분을 오전·오후 시간 문자열로 변환 (예: 540 → 오전 9:00)
    func reminderTimeTitle(minutes: Int) -> String {
        // 정오(720분)를 기준으로 오전과 오후 구분
        let period = minutes < 720 ? "오전" : "오후"

        // 24시간제 시간을 12시간제 시간으로 변환
        let hour = (minutes / 60) % 12

        return String(format: "%@ %d:%02d", period, hour == 0 ? 12 : hour, minutes % 60)
    }

    // MARK: - Reminder Date Picker | 알림 날짜와 시간 편집용 표시값

    // 저장된 상대적 알림 시점을 DatePicker에 표시할 실제 날짜로 변환
    func reminderPickerDate(for reminder: ItemReminder) -> Date? {
        EditItemRemindersUseCase().editingReminderDate(for: reminder, target: reminderTarget)
    }

    // DatePicker에서 선택 가능한 알림 날짜 범위 조회
    func reminderPickerDateRange() -> ClosedRange<Date>? {
        EditItemRemindersUseCase().editableDateRange(for: reminderTarget)
    }

    // 저장된 알림 설정을 시간 DatePicker에 표시할 Date 값으로 변환
    func reminderPickerTime(for reminder: ItemReminder) -> Date {
        let calendar = Calendar.current

        // 분 단위 알림은 일정 시작 시각에서 계산된 실제 알림 시각 사용
        if reminder.timing == .minutesBefore,
           let value = reminderPickerDate(for: reminder) { return value }

        // 일 단위 알림은 저장된 누적 분을 시·분으로 변환
        return calendar.date(bySettingHour: reminder.timeOfDayMinutes / 60,
                             minute: reminder.timeOfDayMinutes % 60,
                             second: 0, of: .now) ?? .now
    }

    // MARK: - Reminder Date Change | 선택한 날짜를 상대 일수·분으로 저장

    // 사용자가 선택한 알림 날짜를 기준일로부터의 상대적인 값으로 변경
    func updateReminderDate(id: UUID, date: Date) {
        // 변경할 알림을 찾고 선택 날짜를 기준으로 상대 일수 또는 분 계산
        guard let reminder = reminders.first(where: { $0.id == id }),
              let value = EditItemRemindersUseCase().offset(
                for: reminder, selectedDay: date, target: reminderTarget
              ) else { return }

        updateReminderOffset(id: id, value: value)
    }

    // MARK: - Reminder Time Change | 알림 시각을 기존 데이터 모델에 반영

    // 사용자가 선택한 알림 시간을 알림 방식에 맞게 변경
    func updateReminderTime(id: UUID, date: Date) {
        // ID를 기준으로 변경할 알림 조회
        guard let reminder = reminders.first(where: { $0.id == id }) else { return }

        if reminder.timing == .daysBefore {
            // 선택한 시간에서 시와 분 추출
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)

            // 선택한 시간을 자정부터의 누적 분으로 변환
            let minutes = (components.hour ?? 9) * 60 + (components.minute ?? 0)

            changeReminders(.setTime(id: id, minutes: minutes))
        } else if let offset = EditItemRemindersUseCase().offsetForSelectedTime(
            for: reminder, selectedTime: date, target: reminderTarget
        ) {
            // 일정 시작 시각과 선택한 알림 시각 사이의 분 차이 반영
            updateReminderOffset(id: id, value: offset)
        }
    }

    // MARK: - Reminder Preview | UseCase에서 계산한 일시를 표시용 문자열로 변환

    // 현재 알림 설정을 기준으로 미리보기에 표시할 알림 예정일 계산
    func reminderPreviewDate(for reminder: ItemReminder, now: Date = .now) -> Date? {
        EditItemRemindersUseCase().previewDate(for: reminder, target: reminderTarget, now: now)
    }

    // 알림 예정 시각을 오전·오후 시간 문자열로 변환
    func reminderPreviewTime(for reminder: ItemReminder) -> String? {
        // 계산된 알림 예정일이 있으면 해당 날짜의 시간 사용
        if let date = reminderPreviewDate(for: reminder) {
            let calendar = Calendar.current

            // 알림 예정 시각을 자정부터의 누적 분으로 변환
            let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)

            return reminderTimeTitle(minutes: minutes)
        }

        // 예정일을 계산할 수 없으면 일 단위 알림의 저장된 시간 사용
        return reminder.timing == .daysBefore
            ? reminderTimeTitle(minutes: reminder.timeOfDayMinutes)
            : nil
    }

    // 알림 예정일 및 과거 시각 여부를 포함한 미리보기 문구 생성
    func reminderPreviewTitle(for reminder: ItemReminder, now: Date = .now) -> String? {
        // 알림 예정일을 계산할 수 없으면 미리보기 문구 반환하지 않음
        guard let date = reminderPreviewDate(for: reminder, now: now) else { return nil }

        // 알림 예정일을 한국어 날짜 및 시간 형식으로 변환
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 (E) a h:mm"

        // 현재 시각과 비교하여 지난 시각 또는 알림 예정 문구 표시
        return "\(formatter.string(from: date))\(date < now ? " · 지난 시각" : "에 알림")"
    }

    // MARK: - Reminder Picker Hint | 유형별 기준 날짜 입력 안내

    // 기준 날짜가 없을 때 DatePicker 대신 표시할 안내 문구
    var reminderPickerMissingDateHint: String {
        switch reminderType {
        case .coupon: return "만료일을 먼저 선택해 주세요"
        case .pass: return "종료일을 먼저 선택해 주세요"
        case .subscription: return "구독 시작일을 먼저 선택해 주세요"
        case .schedule: return "일정 시작일을 먼저 선택해 주세요"
        }
    }

    // 기준 날짜가 없을 때 알림 미리보기 영역에 표시할 안내 문구
    var reminderMissingDateHint: String {
        switch reminderType {
        case .coupon: return "만료일을 선택하면 알림 예정일을 확인할 수 있어요."
        case .pass: return "종료일을 선택하면 알림 예정일을 확인할 수 있어요."
        case .subscription: return "구독 시작일을 선택하면 다음 결제 알림을 확인할 수 있어요."
        case .schedule: return "일정 시작일을 선택하면 알림 예정일을 확인할 수 있어요."
        }
    }
}
