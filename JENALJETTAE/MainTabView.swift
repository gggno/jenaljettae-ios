//
//  MainTabView.swift
//  JENALJETTAE
//
//  Created by 정근호 on 10/14/26.
//

import SwiftUI
import SwiftData

// MARK: - Main Tab | 앱에서 사용할 탭 유형
private enum MainTab: Hashable {
    case home
    case library
    case settings
}

// MARK: - Main Tab View | Repository 주입 및 앱 전체 내비게이션 관리
struct MainTabView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsThemeRepository.storageKey) private var selectedTheme = AppThemeMode.system.rawValue

    @State private var selectedTab: MainTab = .home

    // MARK: - Notification Navigation | 홈 이동 경로 및 알림 이동 요청 관리
    @ObservedObject private var notificationRouter = NotificationNavigationRouter.shared
    @State private var homePath: [HomeNavigationRoute] = []

    // MARK: - Registration Presentation | 등록 화면 표시 및 닫힘 상태 관리
    @State private var showsHomeRegistration = false
    @State private var isHomeRegistrationPresented = false

    private var appColorScheme: ColorScheme? {
        (AppThemeMode(rawValue: selectedTheme) ?? .system).colorScheme
    }

    // MARK: - Registration Binding | 등록 화면이 완전히 닫힐 때까지 상태 유지
    private var homeRegistrationBinding: Binding<Bool> {
        Binding(
            get: { showsHomeRegistration },
            set: { value in
                if value { isHomeRegistrationPresented = true }
                showsHomeRegistration = value
            }
        )
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            // MARK: - Home | 홈 화면 및 상세 이동 경로 연결
            NavigationStack(path: $homePath) {
                HomeView(
                    repository: SwiftDataManagedItemRepository(modelContext: modelContext),
                    navigationPath: $homePath,
                    showsRegistrationTypeSelection: homeRegistrationBinding,
                    onRegistrationDismiss: {
                        isHomeRegistrationPresented = false
                        handlePendingNotification()
                    }
                )
            }
            .tabItem {
                Image(AppIcon.home).renderingMode(.template)
                Text("홈")
            }
            .tag(MainTab.home)

            // MARK: - Library | Repository 및 상세 화면 이동
            NavigationStack {
                LibraryView(repository: SwiftDataManagedItemRepository(modelContext: modelContext))
            }
            .tabItem {
                Image(AppIcon.vault).renderingMode(.template)
                Text("보관함")
            }
            .tag(MainTab.library)

            // MARK: - Settings | Repository로 설정 화면 생성
            NavigationStack {
                SettingsView(
                    themeRepository: UserDefaultsThemeRepository(),
                    notificationPermissionRepository: SystemNotificationPermissionRepository(),
                    managedItemRepository: SwiftDataManagedItemRepository(modelContext: modelContext)
                )
            }
            .tabItem {
                Image(AppIcon.settings).renderingMode(.template)
                Text("설정")
            }
            .tag(MainTab.settings)
        }
        .tint(AppColor.primaryForeground)
        .preferredColorScheme(appColorScheme)
        .modifier(HomeNotificationRecoveryModifier(repository: SwiftDataManagedItemRepository(modelContext: modelContext)))

        // MARK: - Notification Navigation | 최초 실행 및 알림 이동 요청 감지
        .onChange(of: notificationRouter.pendingRequest, initial: true) { _, _ in
            handlePendingNotification()
        }
    }

    // MARK: - Handle Notification | 알림 항목 수에 따라 이동 화면 결정
    private func handlePendingNotification() {
        guard let request = notificationRouter.pendingRequest else { return }

        // 알림을 누르면 홈 탭으로 전환
        selectedTab = .home

        // 등록 화면이 열려 있다면 완전히 닫힌 후 이동
        if isHomeRegistrationPresented {
            showsHomeRegistration = false
            return
        }

        // 단일 알림은 상세 화면, 통합 알림은 항목 목록으로 이동
        if request.itemIDs.count == 1, let id = request.itemIDs.first {
            homePath = [.detail(id)]
        } else {
            homePath = [.notificationItems(request.itemIDs)]
        }

        // 처리 완료된 이동 요청 제거
        notificationRouter.consume(request)
    }
}

// MARK: - Preview | 앱 메인 화면 미리보기
#Preview {
    MainTabView()
        .modelContainer(for: ManagedItemEntity.self, inMemory: true)
}
