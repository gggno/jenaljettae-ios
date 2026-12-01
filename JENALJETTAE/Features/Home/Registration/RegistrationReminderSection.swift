//
//  RegistrationReminderSection.swift
//  JENALJETTAE
//

import SwiftUI
import UIKit

// MARK: - Registration Reminder Section | 항목별 알림 입력 UI
struct RegistrationReminderSection<ViewModel: ObservableObject & RegistrationReminderManaging>: View {
    @ObservedObject var viewModel: ViewModel
    @ObservedObject var permission: RegistrationReminderPermission
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var reminderInputRowHeight: CGFloat = 44
    @ScaledMetric(relativeTo: .caption) private var reminderPreviewRowHeight: CGFloat = 38

    private var showsPermissionNotice: Bool { permission.status == .denied || permission.status == .unknown }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.small) {
            header

            if permission.isAuthorized, let reminder = viewModel.reminders.first {
                reminderEditor(reminder)
                    .disabled(permission.isChecking)
            } else if showsPermissionNotice, !viewModel.reminders.isEmpty {
                Button("이 항목의 알림 끄기") { viewModel.setReminderEnabled(false) }
                    .buttonStyle(.plain)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColor.textSecondary)
                    .disabled(permission.isChecking)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: normalizeRemindersIfNeeded)
        .onChange(of: viewModel.reminders.count) { _, _ in normalizeRemindersIfNeeded() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await permission.refresh()
        }
        .onDisappear { permission.cancelPendingCheck() }
        .alert("알림 권한이 필요해요", isPresented: $permission.showsPermissionAlert) {
            Button("설정 열기", action: openNotificationSettings)
            Button("닫기", role: .cancel) {}
        } message: {
            Text(permission.permissionMessage)
        }
    }

    // MARK: - Normalize Reminders | 이전에 저장된 두 개의 알림은 첫 번째만 유지
    private func normalizeRemindersIfNeeded() {
        guard viewModel.reminders.count > 1 else { return }
        viewModel.replaceReminderSelection(with: Array(viewModel.reminders.prefix(1)))
    }

    // MARK: - Header | 알림 사용 여부
    private var header: some View {
        HStack(spacing: AppSpacing.xSmall) {
            Text("알림")
                .font(AppTypography.sectionTitle)
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: true, vertical: false)

            if showsPermissionNotice {
                permissionNotice
            }

            Spacer(minLength: 0)

            Toggle("알림 사용", isOn: Binding(
                get: { permission.isAuthorized && !viewModel.reminders.isEmpty },
                set: { enabled in
                    if enabled {
                        permission.performWhenAuthorized { viewModel.setReminderEnabled(true) }
                    } else {
                        viewModel.setReminderEnabled(false)
                    }
                }
            ))
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)
            .tint(AppColor.primary)
            .disabled(!permission.canToggle)
        }
        .frame(minHeight: 52)
    }

    // MARK: - Permission Notice | 제목과 토글 사이에 권한 안내와 설정 링크 표시
    private var permissionNotice: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.xxSmall) {
                permissionNoticeText
                notificationSettingsButton
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 0) {
                permissionNoticeText
                notificationSettingsButton
            }
        }
    }

    private var permissionNoticeText: some View {
        Text(permission.status == .denied ? "알림 권한이 꺼져 있어요." : "알림 권한을 확인해 주세요.")
            .font(AppTypography.caption)
            .foregroundStyle(AppColor.textSecondary)
            .multilineTextAlignment(.leading)
    }

    private var notificationSettingsButton: some View {
        Button(action: openNotificationSettings) {
            Text("알림 설정 열기")
                .font(AppTypography.caption.weight(.semibold))
                .foregroundStyle(AppColor.primaryForeground)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }

    // MARK: - Reminder Editor | 날짜 선택 전후 DatePicker 위치 고정
    private func reminderEditor(_ reminder: ItemReminder) -> some View {
        let selectedDate = viewModel.reminderPickerDate(for: reminder)
        let dateRange = viewModel.reminderPickerDateRange()
        let hasTargetDate = selectedDate != nil && dateRange != nil

        return VStack(alignment: .leading, spacing: AppSpacing.small) {
            HStack(spacing: AppSpacing.small) {
                Text("알림 시점")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColor.textSecondary)

                Spacer(minLength: AppSpacing.xSmall)

                // MARK: - Stable Date Picker | 날짜 미입력 상태에도 동일한 View 유지
                ZStack(alignment: .trailing) {
                    DatePicker(
                        "알림 날짜",
                        selection: Binding(
                            get: { viewModel.reminderPickerDate(for: reminder) ?? .now },
                            set: { if hasTargetDate { viewModel.updateReminderDate(id: reminder.id, date: $0) } }
                        ),
                        in: dateRange ?? (Date.distantPast...Date.distantFuture),
                        displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .tint(AppColor.primaryForeground)
                    .fixedSize(horizontal: true, vertical: false)
                    .opacity(hasTargetDate ? 1 : 0)
                    .disabled(!hasTargetDate)
                    .accessibilityHidden(!hasTargetDate)

                    Text(viewModel.reminderPickerMissingDateHint)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .opacity(hasTargetDate ? 0 : 1)
                        .accessibilityHidden(hasTargetDate)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: reminderInputRowHeight)

            HStack(spacing: AppSpacing.small) {
                Text("알림 시간")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColor.textSecondary)

                Spacer(minLength: AppSpacing.xSmall)

                if reminder.timing == .daysBefore || viewModel.reminderPickerDate(for: reminder) != nil {
                    DatePicker(
                        "알림 시간",
                        selection: Binding(
                            get: { viewModel.reminderPickerTime(for: reminder) },
                            set: { viewModel.updateReminderTime(id: reminder.id, date: $0) }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .tint(AppColor.primaryForeground)
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text("일정 시작일과 시간을 먼저 선택해 주세요")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .frame(height: reminderInputRowHeight)

            // MARK: - Reminder Preview | 날짜 선택 전후 같은 공간 사용
            let preview = viewModel.reminderPreviewTitle(for: reminder)
            HStack(alignment: .center, spacing: AppSpacing.xSmall) {
                Image(AppIcon.calendar)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 17, height: 17)
                    .opacity(preview == nil ? 0 : 1)

                Text(preview ?? viewModel.reminderMissingDateHint)
                    .font(AppTypography.caption)
                    .foregroundStyle(preview == nil ? AppColor.textSecondary : AppColor.primaryForeground)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .frame(height: reminderPreviewRowHeight, alignment: .leading)
        }
        .padding(AppSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.inputSurface, in: RoundedRectangle(cornerRadius: AppRadius.card))
    }

}
