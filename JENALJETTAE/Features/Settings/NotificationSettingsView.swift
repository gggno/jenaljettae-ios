import SwiftUI
import UIKit

// MARK: - Notification Settings View | 전체 알림 허용 및 해제
struct NotificationSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.small) {
                HStack(spacing: AppSpacing.small) {
                    Image(AppIcon.bell)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(AppColor.textPrimary)

                    Toggle("전체 알림", isOn: Binding(
                        get: { viewModel.isNotificationOn },
                        set: { enabled in Task { await viewModel.setNotificationsEnabled(enabled) } }
                    ))
                    .font(AppTypography.body)
                    .foregroundStyle(AppColor.textPrimary)
                    .tint(AppColor.primary)
                    .disabled(viewModel.isUpdatingNotifications || viewModel.notificationStatus == nil)
                }
                .padding(AppSpacing.small)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(AppColor.textPrimary.opacity(0.045), in: RoundedRectangle(cornerRadius: AppRadius.largeCard))

                Text(viewModel.isNotificationOn ? "등록한 쿠폰, 이용권, 정기 구독 및 일정의 알림을 받아요." : "전체 알림이 발송되지 않아요. 등록한 항목의 알림 설정은 유지돼요.")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColor.textSecondary)

                if viewModel.notificationStatus == .denied || viewModel.notificationStatus == .unknown {
                    Text("알림 권한이 꺼져 있어요.")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColor.textSecondary)
                    Button("알림 설정 열기", action: openNotificationSettings)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColor.primaryForeground)
                }
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.top, AppSpacing.large)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle("알림 설정")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await viewModel.refreshNotificationStatus()
        }
        .alert("알림 권한이 필요해요", isPresented: $viewModel.showsNotificationPermissionAlert) {
            Button("설정 열기", action: openNotificationSettings)
            Button("닫기", role: .cancel) {}
        } message: {
            Text("알림을 받으려면 시스템 설정에서 알림 권한을 허용해 주세요.")
        }
    }

    private func openNotificationSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
    }
}
