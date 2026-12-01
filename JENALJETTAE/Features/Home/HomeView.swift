//
//  HomeView.swift
//  JENALJETTAE
//
//  Created by 정근호 on 10/14/26.
//

import SwiftUI

// MARK: - Home View | 홈 달력 표시 및 일정 관리
struct HomeView: View {
    @StateObject private var viewModel: HomeViewModel
    private let repository: any ManagedItemRepository

    // MARK: - Navigation State | 메인 화면에서 전달받은 이동 및 등록 상태
    @Binding private var navigationPath: [HomeNavigationRoute]
    @Binding private var showsRegistrationTypeSelection: Bool

    private let onRegistrationDismiss: () -> Void

    // MARK: - Dependency Injection | Repository 및 화면 이동 상태 연결
    init(
        repository: any ManagedItemRepository,
        navigationPath: Binding<[HomeNavigationRoute]>,
        showsRegistrationTypeSelection: Binding<Bool>,
        onRegistrationDismiss: @escaping () -> Void
    ) {
        self.repository = repository
        self._navigationPath = navigationPath
        self._showsRegistrationTypeSelection = showsRegistrationTypeSelection
        self.onRegistrationDismiss = onRegistrationDismiss
        _viewModel = StateObject(wrappedValue: HomeViewModel(repository: repository))
    }

    var body: some View {
        VStack(spacing: 0) {
            // MARK: - Type Filter | 선택 유형에 맞게 달력 및 목록 갱신
            TypeFilter(selectedType: viewModel.selectedType, onSelect: { viewModel.selectedType = $0 })

            ScrollView {
                VStack(spacing: AppSpacing.sectionSpacing) {
                    // MARK: - Month Calendar | 월 이동 및 날짜 선택 연결
                    MonthCalendar(
                        visibleMonth: viewModel.visibleMonth,
                        selectedDate: viewModel.selectedDate,
                        today: Date(),
                        events: viewModel.calendarEvents,
                        onDateSelect: { viewModel.selectDate($0) },
                        onMonthChange: { viewModel.changeMonth(to: $0) },
                        onToday: { viewModel.moveToToday() },
                        onDatePicked: { viewModel.pickDate($0) }
                    )
                    .padding(.horizontal, AppSpacing.screenHorizontal)

                    // MARK: - Selected Date Events | 선택 날짜의 일정 목록 표시
                    SelectedDateEventsView(
                        selectedDate: viewModel.selectedDate,
                        events: viewModel.filteredEvents,
                        onEventTap: { id in
                            navigationPath.append(.detail(id))
                        }
                    )
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                }
                .padding(.top, AppSpacing.small)
                .padding(.bottom, AppSpacing.xLarge)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background)
        .modifier(HomeScrollEdgeStyle())
        .navigationTitle("홈")
        .modifier(HomeNavigationTitleStyle())

        // MARK: - Add Toolbar | 기존 버튼 위치 유지
        .toolbar {
            if #available(iOS 27.1, *) {
                ToolbarItem(placement: .topBarPinnedTrailing) { addToolbarButton }
                    .axisBehavior(.verticalPreferred)
                    .visibilityPriority(.high)
            } else {
                ToolbarItem(placement: .topBarTrailing) { addToolbarButton }
            }
        }

        // MARK: - Registration | 쿠폰·이용권·구독·일정 등록 유지
        .fullScreenCover(isPresented: $showsRegistrationTypeSelection, onDismiss: onRegistrationDismiss) {
            NavigationStack { RegistrationTypeSelectionView() }
                .environment(\.saveCouponUseCase, SaveCouponUseCase(repository: repository))
                .environment(\.onCouponSaved, { savedItem in
                    ManagedItemNotificationSyncService.shared.itemSaved(savedItem)

                    viewModel.reload()
                    if let expiryDate = savedItem.endDate { viewModel.pickDate(expiryDate) }

                    showsRegistrationTypeSelection = false
                })

                .environment(\.savePassUseCase, SavePassUseCase(repository: repository))
                .environment(\.onPassSaved, { savedItem in
                    ManagedItemNotificationSyncService.shared.itemSaved(savedItem)

                    viewModel.reload()
                    if let endDate = savedItem.endDate { viewModel.pickDate(endDate) }

                    showsRegistrationTypeSelection = false
                })

                .environment(\.saveSubscriptionUseCase, SaveSubscriptionUseCase(repository: repository))
                .environment(\.onSubscriptionSaved, { savedItem in
                    ManagedItemNotificationSyncService.shared.itemSaved(savedItem)

                    viewModel.reload()

                    // MARK: - Subscription Navigation | 시작일 또는 다음 예정 결제일
                    let today = Calendar.current.startOfDay(for: Date())
                    let startDate = Calendar.current.startOfDay(for: savedItem.startDate)

                    if startDate >= today {
                        viewModel.pickDate(startDate)
                    } else if let nextBillingDate = savedItem.subscriptionCycle?
                        .upcomingBillingDates(from: startDate, count: 1).first {
                        viewModel.pickDate(nextBillingDate)
                    } else {
                        viewModel.pickDate(startDate)
                    }

                    showsRegistrationTypeSelection = false
                })

                .environment(\.saveScheduleUseCase, SaveScheduleUseCase(repository: repository))
                .environment(\.onScheduleSaved, { savedItem in
                    ManagedItemNotificationSyncService.shared.itemSaved(savedItem)

                    viewModel.reload()
                    viewModel.pickDate(savedItem.startDate)

                    showsRegistrationTypeSelection = false
                })
        }

        // MARK: - Navigation Destination | 상세 화면 및 통합 알림 항목 목록 이동
        .navigationDestination(for: HomeNavigationRoute.self) { route in
            switch route {
            case .detail(let id):
                ManagedItemDetailView(itemID: id, repository: repository, onItemChanged: { viewModel.reload() })
                    .id(id)
                    .toolbar(.hidden, for: .tabBar)

            case .notificationItems(let ids):
                NotificationItemListView(itemIDs: ids, repository: repository)
                    .toolbar(.hidden, for: .tabBar)
            }
        }

        // MARK: - Tab Bar Visibility | 화면 이동 경로에 따라 하단 탭바 표시
        .toolbar(navigationPath.isEmpty ? .visible : .hidden, for: .tabBar)

        // MARK: - Notification Recovery | 앱 실행 및 복귀 시 알림 예약 점검
        .modifier(HomeNotificationRecoveryModifier(repository: repository))
    }

    // MARK: - Add Toolbar Button | 등록 유형 선택 화면 열기
    private var addToolbarButton: some View {
        Button { showsRegistrationTypeSelection = true } label: { Label("항목 추가", image: AppIcon.add) }
            .tint(AppColor.textPrimary)
    }
}

// MARK: - Navigation Title Style | iOS 버전에 맞는 제목 표시 방식
private struct HomeNavigationTitleStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.toolbarTitleDisplayMode(.inlineLarge) }
        else { content.navigationBarTitleDisplayMode(.large) }
    }
}

// MARK: - Scroll Edge Style | iOS 26 이상 상단 스크롤 효과 제거
private struct HomeScrollEdgeStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.scrollEdgeEffectHidden(true, for: .top) }
        else { content }
    }
}

// MARK: - Preview | 홈 화면 미리보기
#Preview {
    @Previewable @State var path: [HomeNavigationRoute] = []
    @Previewable @State var showsRegistration = false

    NavigationStack(path: $path) {
        HomeView(
            repository: SampleManagedItemRepository(),
            navigationPath: $path,
            showsRegistrationTypeSelection: $showsRegistration,
            onRegistrationDismiss: {}
        )
    }
}
