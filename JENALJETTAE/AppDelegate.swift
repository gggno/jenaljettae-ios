//
//  AppDelegate.swift
//  JENALJETTAE
//
//  Created by 정근호 on 10/30/26.
//

import UIKit
import DeviceCheck
import FirebaseCore
import FirebaseAppCheck
import UserNotifications

// MARK: - App Check Provider | 개발 환경과 배포 환경에 따라 인증 방식 구분
final class JenalAppCheckProviderFactory: NSObject, AppCheckProviderFactory {

    func createProvider(with app: FirebaseApp) -> FirebaseAppCheck.AppCheckProvider? {
        #if DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        if DCAppAttestService.shared.isSupported {
            return AppAttestProvider(app: app)
        }
        return DeviceCheckProvider(app: app)
        #endif
    }
}

// MARK: - App Delegate | Firebase 초기화 및 로컬 알림 설정
final class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {

        // MARK: - Firebase | App Check 및 Firebase 초기화
        AppCheck.setAppCheckProviderFactory(JenalAppCheckProviderFactory())
        FirebaseApp.configure()

        // MARK: - Local Notification | 앱 실행 중 알림 표시 처리
        UNUserNotificationCenter.current().delegate = LocalNotificationForegroundDelegate.shared

        return true
    }
}
