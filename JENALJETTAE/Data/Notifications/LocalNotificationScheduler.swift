//
//  LocalNotificationScheduler.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/23/26.
//

import Foundation
import UserNotifications

// MARK: - Notification Schedule Kind | 실제 등록된 알림 방식
enum LocalNotificationScheduleKind {
    case disabled
    case oneTime
    case repeating
    case individual
}

// MARK: - Notification Schedule Result | 등록 결과와 가장 가까운 발송 예정일
struct LocalNotificationScheduleResult {
    let kind: LocalNotificationScheduleKind
    let requestCount: Int
    let nextFireDate: Date?
}

// MARK: - Local Notification Error | 권한·날짜·예약 공간 오류
enum LocalNotificationSchedulerError: LocalizedError {
    case authorizationRequired
    case authorizationDenied
    case invalidReminder
    case noUpcomingDate
    case insufficientCapacity(required: Int, available: Int)

    var errorDescription: String? {
        switch self {
        case .authorizationRequired: return "알림 권한을 먼저 요청해 주세요."
        case .authorizationDenied: return "설정에서 제날제때의 알림 권한을 허용해 주세요."
        case .invalidReminder: return "알림 설정과 항목 유형이 올바르지 않아요."
        case .noUpcomingDate: return "앞으로 예약할 수 있는 알림 시각이 없어요."
        case .insufficientCapacity(let required, let available):
            return "알림 예약 공간이 부족해요. 필요한 개수: \(required), 남은 개수: \(available)"
        }
    }
}

// MARK: - Local Notification Scheduler | iOS 로컬 알림 권한·예약·취소·조회
@MainActor
final class LocalNotificationScheduler {
    private let center: UNUserNotificationCenter
    private let dateCalculator = CalculateReminderDatesUseCase()
    private let strategyUseCase = DetermineReminderStrategyUseCase()

    // iOS의 대기 알림 수는 제한이 있으므로 보수적인 운영 상한을 둔다.
    // 여러 항목에 예약 공간을 배분하는 전역 최적화는 다음 단계에서 처리한다.
    private let maximumPendingCount = 60
    private let individualCount = 12
    private let itemPrefix = "jnt.item."
    private let groupPrefix = "jnt.group."
    private let lastIndividualNotice = "이후 구독 알림도 이어서 받으려면 제날제때 앱을 다시 열어 주세요."

    init(center: UNUserNotificationCenter = .current()) { self.center = center }

    // MARK: - Authorization | 사용자가 알림을 켤 때 호출
    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    // MARK: - Schedule | 단일 알림 설정을 iOS 예약 요청으로 변환
    func schedule(
        itemID: String,
        type: ManagedItemType,
        title: String,
        reminder: ItemReminder?,
        target: ItemReminderTarget,
        referenceDate: Date = .now
    ) async throws -> LocalNotificationScheduleResult {
        guard !itemID.isEmpty else { throw LocalNotificationSchedulerError.invalidReminder }

        // 알림 OFF라면 이 항목의 기존 예약만 취소한다.
        guard let reminder else {
            await cancel(itemID: itemID)
            return LocalNotificationScheduleResult(kind: .disabled, requestCount: 0, nextFireDate: nil)
        }

        guard [reminder].isValidReminderSelection, matches(type: type, target: target) else {
            throw LocalNotificationSchedulerError.invalidReminder
        }

        switch await authorizationStatus() {
        case .notDetermined: throw LocalNotificationSchedulerError.authorizationRequired
        case .denied: throw LocalNotificationSchedulerError.authorizationDenied
        case .authorized, .provisional, .ephemeral: break
        @unknown default: throw LocalNotificationSchedulerError.authorizationDenied
        }

        let proposal = try makeRequests(
            itemID: itemID, type: type, title: title, reminder: reminder,
            target: target, referenceDate: referenceDate
        )

        // MARK: - Last B Notice | 실제 예약할 B 방식의 마지막 회차에만 안내 추가
        let plannedRequests: [UNNotificationRequest]
        if case .individual = proposal.kind {
            plannedRequests = markLastIndividualRequests(proposal.requests, subscriptionIDs: [itemID])
        } else {
            plannedRequests = proposal.requests
        }

        // 기존 항목의 예약은 교체할 것이므로 전체 개수 계산에서 제외한다.
        let allPending = await center.pendingNotificationRequests()
        let oldRequests = allPending.filter { $0.identifier.hasPrefix(identifierPrefix(for: itemID)) }
        let otherCount = allPending.count - oldRequests.count
        let available = max(0, maximumPendingCount - otherCount)
        guard plannedRequests.count <= available else {
            throw LocalNotificationSchedulerError.insufficientCapacity(
                required: plannedRequests.count, available: available
            )
        }

        // 사전 검증을 끝낸 뒤 기존 예약을 교체한다.
        center.removePendingNotificationRequests(withIdentifiers: oldRequests.map(\.identifier))
        do {
            for request in plannedRequests { try await center.add(request) }
        } catch {
            // 등록 중 오류가 나면 새 예약을 제거하고 기존 예약 복원을 시도한다.
            center.removePendingNotificationRequests(withIdentifiers: plannedRequests.map(\.identifier))
            for request in oldRequests { try? await center.add(request) }
            throw error
        }

        return LocalNotificationScheduleResult(
            kind: proposal.kind,
            requestCount: plannedRequests.count,
            nextFireDate: plannedRequests.compactMap {
                ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            }.min()
        )
    }

    // MARK: - Cancellation | 공유 알림은 다른 항목이 포함되므로 전체 복구에서 갱신
    func cancel(itemID: String) async {
        let requests = await pendingRequests(itemID: itemID)
        let owned = requests.filter { $0.identifier.hasPrefix(identifierPrefix(for: itemID)) }
        center.removePendingNotificationRequests(withIdentifiers: owned.map(\.identifier))
        // 통합 알림을 여기서 삭제하면 다른 항목까지 취소되므로 reconcile(items:)에서 처리한다.
    }

    // MARK: - Global Cancellation | 제날제때 예약 전체 취소
    func cancelAllManagedNotifications() async {
        let requests = await center.pendingNotificationRequests()
        let managed = requests.filter {
            $0.identifier.hasPrefix(itemPrefix) || $0.identifier.hasPrefix(groupPrefix) || $0.identifier.hasPrefix("jnt.test.")
        }
        center.removePendingNotificationRequests(withIdentifiers: managed.map(\.identifier))
    }

    // MARK: - Pending Requests | 통합 알림에 포함된 항목도 조회 가능
    func pendingRequests(itemID: String? = nil) async -> [UNNotificationRequest] {
        let requests = await center.pendingNotificationRequests()
        guard let itemID else { return requests }
        return requests.filter { request in
            request.identifier.hasPrefix(identifierPrefix(for: itemID)) ||
                (request.content.userInfo["managedItemIDs"] as? [String])?.contains(itemID) == true
        }
    }

    // MARK: - Test Notification | 알림 연결 전 실기기 확인용
    func scheduleTestNotification(after seconds: TimeInterval = 10) async throws -> String {
        guard seconds >= 1 else { throw LocalNotificationSchedulerError.invalidReminder }
        switch await authorizationStatus() {
        case .notDetermined: throw LocalNotificationSchedulerError.authorizationRequired
        case .denied: throw LocalNotificationSchedulerError.authorizationDenied
        case .authorized, .provisional, .ephemeral: break
        @unknown default: throw LocalNotificationSchedulerError.authorizationDenied
        }

        let content = UNMutableNotificationContent()
        content.title = "제날제때 테스트 알림"
        content.body = "로컬 알림이 정상적으로 작동하고 있어요."
        content.sound = .default

        let identifier = "jnt.test.\(UUID().uuidString)"
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        )
        try await center.add(request)
        return identifier
    }

    // MARK: - Request Builder | 기존 날짜 계산·A/B 판별 UseCase 재사용
    private func makeRequests(
        itemID: String,
        type: ManagedItemType,
        title: String,
        reminder: ItemReminder,
        target: ItemReminderTarget,
        referenceDate: Date
    ) throws -> (kind: LocalNotificationScheduleKind, requests: [UNNotificationRequest]) {
        let content = notificationContent(itemID: itemID, type: type, title: title)
        let prefix = identifierPrefix(for: itemID)

        if case .subscription(let startDate, let cycle) = target {
            guard let startDate else { throw LocalNotificationSchedulerError.noUpcomingDate }
            let strategy = strategyUseCase.execute(
                reminder: reminder, startDate: startDate, cycle: cycle,
                referenceDate: referenceDate, individualCount: individualCount
            )
            switch strategy {
            case .repeating(let patterns):
                let recurring = patterns.enumerated().map { index, pattern in
                    var components = pattern
                    components.second = 0
                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                    return UNNotificationRequest(
                        identifier: "\(prefix)repeat.\(index)", content: content, trigger: trigger
                    )
                }

                // 시스템이 예측한 실제 다음 반복일이 계산된 결제 알림일과 다른 경우 B로 대체한다.
                let expected = dateCalculator.execute(
                    reminder: reminder, target: target,
                    referenceDate: referenceDate, count: individualCount
                )
                if !recurring.isEmpty && hasMatchingFirstTriggers(recurring, expectedDates: expected, referenceDate: referenceDate) {
                    return (.repeating, recurring)
                }

                return try individualRequests(dates: expected, prefix: prefix, content: content, kind: .individual)

            case .individual(let dates):
                return try individualRequests(dates: dates, prefix: prefix, content: content, kind: .individual)
            }
        }

        let dates = dateCalculator.execute(
            reminder: reminder, target: target, referenceDate: referenceDate, count: 1
        )
        return try individualRequests(dates: dates, prefix: prefix, content: content, kind: .oneTime)
    }

    // MARK: - Calendar Requests | 지정 시각에 정확히 한 번 발생하는 예약
    private func individualRequests(
        dates: [Date],
        prefix: String,
        content: UNNotificationContent,
        kind: LocalNotificationScheduleKind
    ) throws -> (kind: LocalNotificationScheduleKind, requests: [UNNotificationRequest]) {
        guard !dates.isEmpty else { throw LocalNotificationSchedulerError.noUpcomingDate }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let requests = dates.map { fireDate in
            var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            components.calendar = calendar
            components.timeZone = calendar.timeZone
            components.second = 0
            return UNNotificationRequest(
                identifier: "\(prefix)once.\(Int64(fireDate.timeIntervalSince1970 / 60))",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
        }
        return (kind, requests)
    }

    // MARK: - Last Individual Notice | 구독의 연속 예약이 끝나는 회차에 안내 표시
    private func markLastIndividualRequests(
        _ requests: [UNNotificationRequest],
        subscriptionIDs: Set<String>,
        supplementalIDs: Set<String> = []
    ) -> [UNNotificationRequest] {
        var lastByItem: [String: (index: Int, date: Date)] = [:]

        for (index, request) in requests.enumerated() {
            guard !supplementalIDs.contains(request.identifier),
                  let itemID = request.content.userInfo["managedItemID"] as? String,
                  subscriptionIDs.contains(itemID),
                  request.identifier.hasPrefix("\(identifierPrefix(for: itemID))once."),
                  let date = fireDate(for: request) else { continue }

            if let previous = lastByItem[itemID], previous.date >= date { continue }
            lastByItem[itemID] = (index, date)
        }

        let lastIndices = Set(lastByItem.values.map(\.index))
        return requests.enumerated().map { index, request in
            guard lastIndices.contains(index),
                  let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return request }
            content.body += "\n\n\(lastIndividualNotice)"
            return UNNotificationRequest(identifier: request.identifier, content: content, trigger: request.trigger)
        }
    }

    // MARK: - Repeating Safety | 실제 iOS 반복 트리거의 첫 발송 시각 재검증
    private func hasMatchingFirstTriggers(
        _ requests: [UNNotificationRequest],
        expectedDates: [Date],
        referenceDate: Date
    ) -> Bool {
        let calendar = Calendar.current
        return requests.allSatisfy { request in
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger,
                  let next = trigger.nextTriggerDate(), next > referenceDate,
                  expectedDates.contains(where: { abs($0.timeIntervalSince(next)) < 60 })
            else { return false }
            // 각 반복 패턴의 첫 발송이 실제 계산한 알림 시각과 같아야 한다.
            let parts = calendar.dateComponents([.hour, .minute], from: next)
            return parts.hour == trigger.dateComponents.hour && parts.minute == trigger.dateComponents.minute
        }
    }

    // MARK: - Message | 종류별 로컬 알림 메시지
    private func notificationContent(itemID: String, type: ManagedItemType, title: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        switch type {
        case .coupon:
            content.title = "쿠폰 만료 알림"
            content.body = "\(title) 쿠폰의 만료일이 다가오고 있어요."
        case .pass:
            content.title = "이용권 종료 알림"
            content.body = "\(title) 이용권의 종료일이 다가오고 있어요."
        case .subscription:
            content.title = "정기 구독 결제 알림"
            content.body = "\(title) 구독의 다음 결제일을 확인해 주세요."
        case .schedule:
            content.title = "일정 알림"
            content.body = "\(title) 일정이 다가오고 있어요."
        }
        content.sound = .default
        content.userInfo = ["managedItemID": itemID]
        content.threadIdentifier = "jnt.reminders"
        return content
    }

    // MARK: - Identifier | 항목별 고유한 예약 ID
    private func identifierPrefix(for itemID: String) -> String { "\(itemPrefix)\(itemID)." }

    // MARK: - Target Validation | 알림 유형과 기준 데이터 불일치 방지
    private func matches(type: ManagedItemType, target: ItemReminderTarget) -> Bool {
        switch (type, target) {
        case (.coupon, .deadline), (.pass, .deadline), (.schedule, .schedule), (.subscription, .subscription): return true
        default: return false
        }
    }
}

// MARK: - Notification Reconciliation Result | 전체 예약 복구 통계
struct LocalNotificationReconciliationResult {
    let scheduledCount: Int
    let addedCount: Int
    let removedCount: Int
    let deferredCount: Int
}

// MARK: - Notification Recovery | 같은 시각의 알림을 통합하고 전체 예약을 복구
extension LocalNotificationScheduler {

    private struct ItemPlan {
        let item: ManagedItem
        let reminder: ItemReminder
        let target: ItemReminderTarget
        let kind: LocalNotificationScheduleKind
        let requests: [UNNotificationRequest]
        let futureDates: [Date]
    }

    private struct RecoveryCandidate {
        let date: Date
        let request: UNNotificationRequest
        let isRepeating: Bool
    }

    // MARK: - Reconcile | 저장 항목을 전체 조회한 뒤 시간별로 통합·예약
    func reconcile(items: [ManagedItem], referenceDate: Date = .now) async throws -> LocalNotificationReconciliationResult {
        switch await authorizationStatus() {
        case .notDetermined: throw LocalNotificationSchedulerError.authorizationRequired
        case .denied: throw LocalNotificationSchedulerError.authorizationDenied
        case .authorized, .provisional, .ephemeral: break
        @unknown default: throw LocalNotificationSchedulerError.authorizationDenied
        }

        let pending = await center.pendingNotificationRequests()
        let managed = pending.filter { $0.identifier.hasPrefix(itemPrefix) || $0.identifier.hasPrefix(groupPrefix) }
        let available = max(0, maximumPendingCount - (pending.count - managed.count))
        var plans: [ItemPlan] = []
        var ignoredCount = 0

        // MARK: - Plans | 모든 항목의 향후 발송일과 예약 방식을 계산
        for item in items {
            guard let reminder = item.reminders.first else { continue }
            guard item.reminders.isValidReminderSelection else {
                ignoredCount += 1
                print("[LocalNotification] 잘못된 알림 설정 제외:", item.title)
                continue
            }

            let target: ItemReminderTarget
            switch item.type {
            case .coupon, .pass:
                target = .deadline(item.endDate ?? item.startDate)
            case .schedule:
                target = .schedule(startDate: item.startDate, startTimeMinutes: item.scheduleTimeMinutes)
            case .subscription:
                guard let cycle = item.subscriptionCycle else { ignoredCount += 1; continue }
                target = .subscription(startDate: item.startDate, cycle: cycle)
            }

            do {
                let proposal = try makeRequests(
                    itemID: item.id.uuidString, type: item.type, title: item.title,
                    reminder: reminder, target: target, referenceDate: referenceDate
                )
                let dates = dateCalculator.execute(
                    reminder: reminder, target: target, referenceDate: referenceDate,
                    count: item.type == .subscription ? individualCount : 1
                )
                plans.append(ItemPlan(item: item, reminder: reminder, target: target,
                                      kind: proposal.kind, requests: proposal.requests, futureDates: dates))
            } catch LocalNotificationSchedulerError.noUpcomingDate {
                // 과거 단발성 알림은 더 이상 예약하지 않는다.
                continue
            }
        }

        // MARK: - Overlap Detection | 변환된 예약의 날짜까지 포함해 반복 예약 충돌을 다시 검사
        let overlap = resolveOverlappingPlans(plans)
        let supplementaryDates = Array(overlap.individualDates.sorted().prefix(available))

        // MARK: - Candidates | 반복 패턴은 같은 패턴끼리 하나로 합치고 개별 알림은 발송일별로 모은다.
        var repeated: [String: [UNNotificationRequest]] = [:]
        var singles: [UNNotificationRequest] = []
        var supplementalIDs: Set<String> = []
        for (index, plan) in plans.enumerated() {
            if case .repeating = plan.kind, !overlap.converted.contains(index) {
                for request in plan.requests {
                    guard let key = repeatingKey(for: request) else { continue }
                    repeated[key, default: []].append(request)
                }
            } else if plan.kind == .repeating || plan.kind == .individual {
                guard let firstRequest = plan.requests.first, let lastDate = plan.futureDates.last else { continue }
                let extraDates = supplementaryDates.filter { date in
                    minuteKey(date) > minuteKey(lastDate) && hasOccurrence(for: plan, at: date)
                }
                let individual = try individualRequests(
                    dates: plan.futureDates + extraDates,
                    prefix: identifierPrefix(for: plan.item.id.uuidString),
                    content: firstRequest.content,
                    kind: .individual
                )
                singles.append(contentsOf: individual.requests)
                supplementalIDs.formUnion(individual.requests.dropFirst(plan.futureDates.count).map(\.identifier))
            } else {
                singles.append(contentsOf: plan.requests)
            }
        }

        let titles = Dictionary(uniqueKeysWithValues: items.map { ($0.id.uuidString, $0.title) })
        var candidates: [RecoveryCandidate] = []
        for (key, group) in repeated {
            guard let first = group.first, let fire = fireDate(for: first) else { continue }
            let request: UNNotificationRequest
            if group.count > 1 {
                request = groupedRequest(group, date: fire, titles: titles,
                                         identifier: "\(groupPrefix)repeat.\(key)")
            } else {
                request = first
            }
            candidates.append(RecoveryCandidate(date: fire, request: request, isRepeating: true))
        }
        for request in singles {
            guard let fire = fireDate(for: request) else { continue }
            candidates.append(RecoveryCandidate(date: fire, request: request, isRepeating: false))
        }
        candidates.sort { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.request.identifier < b.request.identifier
        }

        // MARK: - Capacity | 동일 분(minute)의 개별 알림은 예약 슬롯 1개만 사용
        var selected: [UNNotificationRequest] = []
        var singleSlots: Set<Int64> = []
        var occupied = 0
        var deferred = ignoredCount
        for candidate in candidates {
            if candidate.isRepeating {
                guard occupied < available else { deferred += 1; continue }
                selected.append(candidate.request)
                occupied += 1
            } else {
                let key = minuteKey(candidate.date)
                if singleSlots.contains(key) {
                    selected.append(candidate.request)
                } else if occupied < available {
                    selected.append(candidate.request)
                    singleSlots.insert(key)
                    occupied += 1
                } else {
                    deferred += 1
                }
            }
        }

        // MARK: - Finalize | B 마지막 회차 안내를 유지하면서 같은 시각의 예약을 통합
        let subscriptionIDs = Set(items.filter { $0.type == .subscription }.map { $0.id.uuidString })
        let withLastNotice = markLastIndividualRequests(selected, subscriptionIDs: subscriptionIDs, supplementalIDs: supplementalIDs)
        let singlesSelected = withLastNotice.filter { ($0.trigger as? UNCalendarNotificationTrigger)?.repeats != true }
        let repeatsSelected = withLastNotice.filter { ($0.trigger as? UNCalendarNotificationTrigger)?.repeats == true }
        let groupedSingles = Dictionary(grouping: singlesSelected) { minuteKey(fireDate(for: $0) ?? .distantFuture) }
        var finalized = repeatsSelected
        for (key, requests) in groupedSingles {
            if requests.count > 1, let fire = requests.compactMap({ fireDate(for: $0) }).min() {
                finalized.append(groupedRequest(requests, date: fire, titles: titles,
                                                identifier: "\(groupPrefix)once.\(key)"))
            } else {
                finalized.append(contentsOf: requests)
            }
        }

        // MARK: - Diff | 같은 알림은 유지하고 내용·일정이 바뀐 것만 교체
        let desired = Dictionary(uniqueKeysWithValues: finalized.map { ($0.identifier, $0) })
        let existing = Dictionary(uniqueKeysWithValues: managed.map { ($0.identifier, $0) })
        let obsolete = managed.filter { old in
            guard let proposed = desired[old.identifier] else { return true }
            return !isEquivalent(old, proposed)
        }
        center.removePendingNotificationRequests(withIdentifiers: obsolete.map(\.identifier))

        var added = 0
        for request in finalized {
            if let old = existing[request.identifier], isEquivalent(old, request) { continue }
            try await center.add(request)
            added += 1
        }
        return LocalNotificationReconciliationResult(
            scheduledCount: finalized.count, addedCount: added,
            removedCount: obsolete.count, deferredCount: deferred
        )
    }

    // MARK: - Resolve Overlaps | 단발 날짜와 겹치는 반복 계획을 새 충돌이 없을 때까지 변환
    private func resolveOverlappingPlans(_ plans: [ItemPlan]) -> (converted: Set<Int>, individualDates: Set<Date>) {
        let repeatingIndices = plans.indices.filter { plans[$0].kind == .repeating }
        var converted: Set<Int> = []

        for (offset, index) in repeatingIndices.enumerated() {
            for otherIndex in repeatingIndices.dropFirst(offset + 1) {
                let hasDifferentOverlap = plans[index].requests.contains { first in
                    plans[otherIndex].requests.contains { second in
                        repeatingPatternsOverlap(first, second) && repeatingKey(for: first) != repeatingKey(for: second)
                    }
                }
                if hasDifferentOverlap {
                    converted.insert(index)
                    converted.insert(otherIndex)
                }
            }
        }

        var individualDates: Set<Date> = []
        for (index, plan) in plans.enumerated() where plan.kind != .repeating || converted.contains(index) {
            individualDates.formUnion(plan.futureDates)
        }

        while let index = repeatingIndices.first(where: { index in
            !converted.contains(index) && individualDates.contains { date in
                plans[index].requests.contains { repeatingMatches($0, date: date) }
            }
        }) {
            converted.insert(index)
            individualDates.formUnion(plans[index].futureDates)
        }

        return (converted, individualDates)
    }

    // MARK: - Supplement Occurrences | 구독 회차 한도 밖도 이미 예약할 날짜에 겹치면 함께 포함
    private func hasOccurrence(for plan: ItemPlan, at date: Date) -> Bool {
        if plan.kind == .repeating {
            return plan.requests.contains { repeatingMatches($0, date: date) }
        }
        let nextDate = dateCalculator.execute(
            reminder: plan.reminder, target: plan.target, referenceDate: date.addingTimeInterval(-1), count: 1
        ).first
        return nextDate.map { minuteKey($0) == minuteKey(date) } ?? false
    }

    // MARK: - Grouped Request | 2개 이상의 항목을 한 개의 알림 메시지로 변환
    private func groupedRequest(
        _ requests: [UNNotificationRequest], date: Date,
        titles: [String: String], identifier: String
    ) -> UNNotificationRequest {
        let ids = Array(Set(requests.flatMap { request -> [String] in
            if let itemIDs = request.content.userInfo["managedItemIDs"] as? [String] { return itemIDs }
            if let id = request.content.userInfo["managedItemID"] as? String { return [id] }
            return []
        })).sorted()
        let content = UNMutableNotificationContent()
        content.title = "제날제때 알림"
        content.body = "오늘 확인할 항목이 \(ids.count)개 있어요."
        let nameList = ids.compactMap { titles[$0] }.sorted()
        if !nameList.isEmpty {
            let shown = nameList.prefix(3).joined(separator: " · ")
            content.body += "\n\(shown)"
            if nameList.count > 3 { content.body += " 외 \(nameList.count - 3)개" }
        }
        if requests.contains(where: { $0.content.body.contains(lastIndividualNotice) }) {
            content.body += "\n\n이후 정기 구독 알림도 이어서 받으려면 앱을 다시 열어 주세요."
        }
        content.sound = .default
        content.userInfo = ["managedItemIDs": ids]
        content.threadIdentifier = "jnt.reminders"
        return UNNotificationRequest(identifier: identifier, content: content, trigger: requests[0].trigger)
    }

    // MARK: - Repeat Pattern | 동일 반복 날짜 및 시각 판별용 안정적인 키
    private func repeatingKey(for request: UNNotificationRequest) -> String? {
        guard let trigger = request.trigger as? UNCalendarNotificationTrigger, trigger.repeats else { return nil }
        let c = trigger.dateComponents
        return "m\(c.month ?? 0).d\(c.day ?? 0).h\(c.hour ?? 0).n\(c.minute ?? 0)"
    }

    private func repeatingMatches(_ request: UNNotificationRequest, date: Date) -> Bool {
        guard let trigger = request.trigger as? UNCalendarNotificationTrigger, trigger.repeats else { return false }
        let actual = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
        let pattern = trigger.dateComponents
        return (pattern.month == nil || pattern.month == actual.month) &&
            pattern.day == actual.day && pattern.hour == actual.hour && pattern.minute == actual.minute
    }

    // MARK: - Repeat Overlap | 두 반복 패턴이 언젠가 같은 월·일·시각에 울리는지 판별
    private func repeatingPatternsOverlap(_ lhs: UNNotificationRequest, _ rhs: UNNotificationRequest) -> Bool {
        guard let l = (lhs.trigger as? UNCalendarNotificationTrigger)?.dateComponents,
              let r = (rhs.trigger as? UNCalendarNotificationTrigger)?.dateComponents else { return false }
        return l.day == r.day && l.hour == r.hour && l.minute == r.minute &&
            (l.month == nil || r.month == nil || l.month == r.month)
    }

    // MARK: - Minute Key | 같은 절대 시각의 분 단위로 묶음
    private func minuteKey(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 / 60) }

    // MARK: - Fire Date | 트리거의 다음 발송 시각
    private func fireDate(for request: UNNotificationRequest) -> Date? {
        (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
    }

    // MARK: - Equivalence | 예약 내용이 변경된 경우에만 교체
    private func isEquivalent(_ old: UNNotificationRequest, _ planned: UNNotificationRequest) -> Bool {
        guard let lhs = old.trigger as? UNCalendarNotificationTrigger,
              let rhs = planned.trigger as? UNCalendarNotificationTrigger else { return false }
        return lhs.repeats == rhs.repeats &&
            lhs.dateComponents == rhs.dateComponents &&
            old.content.title == planned.content.title &&
            old.content.body == planned.content.body &&
            old.content.threadIdentifier == planned.content.threadIdentifier &&
            (old.content.userInfo["managedItemID"] as? String) == (planned.content.userInfo["managedItemID"] as? String) &&
            (old.content.userInfo["managedItemIDs"] as? [String]) == (planned.content.userInfo["managedItemIDs"] as? [String])
    }
}
