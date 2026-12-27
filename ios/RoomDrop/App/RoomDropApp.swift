import SwiftUI
import Combine
import UIKit
import UserNotifications
import FirebaseAuth
import FirebaseCore
import FirebaseMessaging

final class RoomDropAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        FirebaseApp.configure()
        RoomDropPushCoordinator.shared.configure()
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        if let remote = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
            if let orderId = RoomDropPushUserInfo.orderChatTapOrderId(from: remote) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    NotificationCenter.default.post(
                        name: .roomDropOpenOrderChat,
                        object: nil,
                        userInfo: ["orderId": orderId]
                    )
                }
            } else if let eng = RoomDropPushUserInfo.engagementAnnouncementFromUserInfo(remote) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    var info: [AnyHashable: Any] = [:]
                    if let w = eng.whatsNewId { info["whatsNewId"] = w }
                    NotificationCenter.default.post(
                        name: .roomDropOpenWhatsNewArticle,
                        object: nil,
                        userInfo: info
                    )
                }
            } else if let orderId = RoomDropPushUserInfo.newDropOrderId(from: remote) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    RoomDropAppDelegate.postOpenRunnerOrder(orderId: orderId)
                }
            }
        }
        return true
    }

    private static func postOpenRunnerOrder(orderId: String) {
        NotificationCenter.default.post(
            name: .roomDropOpenRunnerOrder,
            object: nil,
            userInfo: ["orderId": orderId]
        )
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        if let type = userInfo["type"] as? String, (type == "order_chat" || type == "staff_chat"),
           let oid = userInfo["orderId"] as? String {
            DispatchQueue.main.async {
                if RoomDropChatPresence.shared.activeOrderChatOrderId == oid {
                    completionHandler([])
                    return
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                completionHandler([])
            }
            return
        }
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        let userInfo = response.notification.request.content.userInfo
        if Auth.auth().canHandleNotification(userInfo) { return }
        if let ratingOrderId = RoomDropPushUserInfo.ratingReminderOrderId(from: userInfo) {
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .roomDropOpenRunnerRating,
                    object: nil,
                    userInfo: ["orderId": ratingOrderId]
                )
            }
            return
        }
        if let interceptedOrderId = RoomDropPushUserInfo.interceptedCheckOrderId(from: userInfo) {
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .roomDropOpenInterceptedCheck,
                    object: nil,
                    userInfo: ["orderId": interceptedOrderId]
                )
            }
            return
        }
        if let chatOrderId = RoomDropPushUserInfo.orderChatTapOrderId(from: userInfo) {
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .roomDropOpenOrderChat,
                    object: nil,
                    userInfo: ["orderId": chatOrderId]
                )
            }
            return
        }
        if let eng = RoomDropPushUserInfo.engagementAnnouncementFromUserInfo(userInfo) {
            DispatchQueue.main.async {
                var info: [AnyHashable: Any] = [:]
                if let w = eng.whatsNewId { info["whatsNewId"] = w }
                NotificationCenter.default.post(
                    name: .roomDropOpenWhatsNewArticle,
                    object: nil,
                    userInfo: info
                )
            }
            return
        }
        guard let orderId = RoomDropPushUserInfo.newDropOrderId(from: userInfo) else { return }
        DispatchQueue.main.async {
            Self.postOpenRunnerOrder(orderId: orderId)
        }
    }

    static func requestPushNotificationPermission(application: UIApplication = .shared) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async {
                application.registerForRemoteNotifications()
            }
        }
    }

    static func schedulePushPermissionRequestAfterConfirmationAppears() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            requestPushNotificationPermission(application: .shared)
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
#if DEBUG
        Auth.auth().setAPNSToken(deviceToken, type: .sandbox)
#else
        Auth.auth().setAPNSToken(deviceToken, type: .prod)
#endif
        RoomDropAPNsDiagnostics.logDidRegister(byteCount: deviceToken.count)
        Messaging.messaging().apnsToken = deviceToken
        RoomDropPushCoordinator.shared.syncTokenIfNeeded()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        RoomDropAPNsDiagnostics.logDidFail(error)
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) {
        if Auth.auth().canHandleNotification(userInfo) { return }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        if Auth.auth().canHandleNotification(userInfo) {
            completionHandler(.noData)
            return
        }
        completionHandler(.noData)
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        if RoomDropStripeConnectDeepLink.matches(url) {
            RoomDropStripeConnectDeepLink.handleIncomingURL(url)
            return true
        }
        return Auth.auth().canHandle(url)
    }

    func application(_ application: UIApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
        if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
           let url = userActivity.webpageURL,
           RoomDropStripeConnectDeepLink.matches(url) {
            RoomDropStripeConnectDeepLink.handleIncomingURL(url)
            return true
        }
        if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
           let url = userActivity.webpageURL {
            return Auth.auth().canHandle(url)
        }
        return false
    }
}

@main
struct RoomDropApp: App {
    @UIApplicationDelegateAdaptor(RoomDropAppDelegate.self) private var appDelegate
    @StateObject private var authState = AuthState()
    @StateObject private var router = RoomDropRouter()
    @StateObject private var courierCapability = CourierCapability()
    @StateObject private var runnerNotificationRouter = RoomDropRunnerNotificationRouter()
    @StateObject private var customerRatingRouter = RoomDropCustomerRatingRouter()
    @StateObject private var activeDropMonitor = HomeActiveDropMonitor()
    @State private var guestSignInError: String?

    var body: some Scene {
        WindowGroup {
            Group {
                ZStack {
                    if !authState.loading {
                        if authState.user == nil || router.onboardingActive {
                            NavigationStack {
                                if authState.user != nil, router.onboardingActive {
                                    RoomDropOnboardingContainer(
                                        mode: router.onboardingMode,
                                        onExit: {
                                            router.cancelOnboardingSigningOut()
                                        },
                                        onFinished: {
                                            router.finishOnboarding()
                                        }
                                    )
                                } else {
                                    RoomDropWelcomeView(
                                        onContinueAsGuest: {
                                            Task {
                                                await MainActor.run { guestSignInError = nil }
                                                do {
                                                    try await RoomDropService.signInAnonymously()
                                                } catch {
                                                    await MainActor.run {
                                                        guestSignInError = error.localizedDescription
                                                    }
                                                    return
                                                }
                                                try? await RoomDropService.recordAnonymousSession()
                                            }
                                        },
                                        onSignUp: { router.beginOnboardingFromWelcome(signUp: true) }
                                    )
                                    .navigationBarBackButtonHidden(true)
                                    .toolbar(.hidden, for: .navigationBar)
                                    .navigationDestination(isPresented: $router.onboardingActive) {
                                        RoomDropOnboardingContainer(
                                            mode: router.onboardingMode,
                                            onExit: {
                                                router.cancelOnboardingSigningOut()
                                            },
                                            onFinished: {
                                                router.finishOnboarding()
                                            }
                                        )
                                    }
                                }
                            }
                        } else {
                            MainTabView()
                                .preferredColorScheme(.light)
                                .sheet(item: $customerRatingRouter.pendingPayload) { payload in
                                    PostDeliveryRunnerRatingSheet(
                                        orderId: payload.id,
                                        firstName: payload.firstName,
                                        selfieUrl: payload.selfieUrl,
                                        initialStars: payload.initialStars,
                                        onFinished: { customerRatingRouter.clearPending() }
                                    )
                                }
                        }
                    }

                    if router.splashActive {
                        RoomDropSplashView()
                    }
                }
            }
            .environmentObject(authState)
            .environmentObject(router)
            .environmentObject(courierCapability)
            .environmentObject(runnerNotificationRouter)
            .environmentObject(customerRatingRouter)
            .environmentObject(activeDropMonitor)
            .onReceive(NotificationCenter.default.publisher(for: .roomDropOpenRunnerOrder)) { note in
                runnerNotificationRouter.consumePostedNotification(note)
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropOpenOrderChat)) { note in
                if let orderId = note.userInfo?["orderId"] as? String, !orderId.isEmpty {
                    runnerNotificationRouter.pendingOrderChatOrderId = orderId
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropOpenInterceptedCheck)) { note in
                if let orderId = note.userInfo?["orderId"] as? String, !orderId.isEmpty {
                    runnerNotificationRouter.pendingInterceptedCheckOrderId = orderId
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropOpenRunnerRating)) { note in
                guard let oid = note.userInfo?["orderId"] as? String, !oid.isEmpty else { return }
                Task { await customerRatingRouter.presentFromNotification(orderId: oid) }
            }
            .alert("Couldn’t continue as guest", isPresented: Binding(
                get: { guestSignInError != nil },
                set: { if !$0 { guestSignInError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(guestSignInError ?? "")
            }
            .onOpenURL { url in
                if RoomDropStripeConnectDeepLink.matches(url) {
                    RoomDropStripeConnectDeepLink.handleIncomingURL(url)
                    return
                }
                _ = Auth.auth().canHandle(url)
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropStripeConnectOnboardingReturned)) { _ in
                router.stripeConnectOnboardingReturnPending = true
            }
            .onChange(of: authState.user) { _, user in
                if user?.isAnonymous == true {
                    guestSignInError = nil
                }
                if user == nil {
                    activeDropMonitor.stop()
                    RoomDropProfileImageCache.shared.clearSession()
                    courierCapability.stop()
                } else if let uid = user?.uid {
                    activeDropMonitor.start(uid: uid)
                    courierCapability.start(uid: uid)
                }
                Task { await router.reconcileAfterAuth(user: user) }
            }
            .task {
                await router.reconcileAfterAuth(user: authState.user)
                if let uid = authState.user?.uid {
                    courierCapability.start(uid: uid)
                    activeDropMonitor.start(uid: uid)
                }
            }
        }
    }
}

final class AuthState: ObservableObject {
    @Published var user: User?
    @Published var loading = true
    private var listener: AuthStateDidChangeListenerHandle?

    var isGuest: Bool { user?.isAnonymous == true }

    init() {
        listener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let resolved = user ?? Auth.auth().currentUser
            Task { @MainActor in
                self?.user = resolved
                self?.loading = false
            }
        }
    }

    deinit {
        if let listener {
            Auth.auth().removeStateDidChangeListener(listener)
        }
    }

    func signOut() {
        Task {
            await RoomDropService.deleteAnonymousSessionDataIfNeeded()
            await MainActor.run {
                try? Auth.auth().signOut()
            }
        }
    }
}
