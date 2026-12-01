//
//  NotificationItemListView.swift
//  JENALJETTAE
//
//  Created by 정근호 on 11/24/26.
//

import SwiftUI

// MARK: - Notification Item List View | 통합 알림에 포함된 항목 목록
struct NotificationItemListView: View {
    let itemIDs: [UUID]
    let repository: any ManagedItemRepository

    @State private var items: [ManagedItem] = []
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.medium) {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView(
                        "알림 항목을 불러올 수 없어요",
                        systemImage: "exclamationmark.circle",
                        description: Text(errorMessage)
                    )
                } else if items.isEmpty {
                    ContentUnavailableView(
                        "확인할 항목이 없어요",
                        systemImage: "bell.slash",
                        description: Text("이미 삭제된 항목일 수 있어요.")
                    )
                } else {
                    Text("확인할 항목을 선택해 주세요.")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColor.textSecondary)

                    ForEach(items) { item in
                        NavigationLink(value: HomeNavigationRoute.detail(item.id)) {
                            itemRow(item)
                        }
                        .buttonStyle(.plain)
                    }

                    if items.count < itemIDs.count {
                        Text("일부 항목은 이미 삭제되었어요.")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
            }
            .padding(AppSpacing.screenHorizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background)
        .navigationTitle("알림 항목")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { loadItems() }
    }

    // MARK: - Load Items | 알림에 포함된 항목만 저장소에서 조회
    private func loadItems() {
        isLoading = true
        defer { isLoading = false }

        do {
            let allItems = try repository.fetchItems()
            items = itemIDs.compactMap { id in allItems.first { $0.id == id } }
            errorMessage = nil
        } catch {
            items = []
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Item Row | 알림 항목 선택 카드
    private func itemRow(_ item: ManagedItem) -> some View {
        HStack(spacing: AppSpacing.medium) {
            Image(systemName: typeIcon(item.type))
                .font(.title2)
                .foregroundStyle(AppColor.primaryForeground)
                .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: AppSpacing.xSmall) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)

                Text(typeTitle(item.type))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColor.textSecondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(AppColor.textSecondary)
        }
        .padding(AppSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.inputSurface, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .contentShape(Rectangle())
    }

    // MARK: - Type Title | 항목 유형별 표시 이름
    private func typeTitle(_ type: ManagedItemType) -> String {
        switch type {
        case .coupon: return "쿠폰"
        case .pass: return "이용권"
        case .subscription: return "정기 구독"
        case .schedule: return "일정"
        }
    }

    // MARK: - Type Icon | 항목 유형별 아이콘
    private func typeIcon(_ type: ManagedItemType) -> String {
        switch type {
        case .coupon: return "ticket"
        case .pass: return "creditcard"
        case .subscription: return "arrow.triangle.2.circlepath"
        case .schedule: return "calendar"
        }
    }
}
