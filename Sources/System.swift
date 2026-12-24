import AppKit
import ServiceManagement
import UserNotifications

@MainActor final class SystemServices: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var permission = NoticePermission.notDetermined
    @Published private(set) var loginEnabled = false
    @Published private(set) var loginNeedsApproval = false
    @Published private(set) var loginFailed = false
    var preferences: Preferences
    private let store: LocalStore?
    private let effects: Bool
    var open: ((String) -> Void)?
    var mute: ((String) -> Void)?
    private var delivered = [String:String]()
    private var categories = [String:UNNotificationCategory]()
    init(store: LocalStore?, effects: Bool = true) {
        self.effects = effects
        self.store = store
        preferences = store?.read("preferences.plist",as:Preferences.self) ?? Preferences()
        super.init()
        if store != nil && effects { UNUserNotificationCenter.current().delegate = self }
    }
    func save() { try? store?.write(preferences,to:"preferences.plist") }
    func refreshPermission() {
        guard store != nil, effects else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async { self.permission = Self.permission(settings.authorizationStatus) }
        }
    }
    private nonisolated static func permission(_ status: UNAuthorizationStatus) -> NoticePermission {
        status == .authorized || status == .provisional ? .authorized : status == .denied ? .denied : .notDetermined
    }
    private var loginStatus: LoginState {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notRegistered
        case .notFound: return .notFound
        @unknown default: return .requiresApproval
        }
    }
    func refreshLogin(userClick: Bool = false) {
        guard store != nil, effects else { return }
        let status = loginStatus
        loginEnabled = status == .enabled
        loginNeedsApproval = status == .requiresApproval
        switch LoginPolicy.action(wanted:preferences.login,status:status,userClick:userClick) {
        case .none: break
        case .settings: SMAppService.openSystemSettingsLoginItems()
        case .register:
            do { try SMAppService.mainApp.register(); loginFailed = false }
            catch { loginFailed = true }
            loginEnabled = loginStatus == .enabled
            loginNeedsApproval = loginStatus == .requiresApproval
        }
    }
    func setLogin(_ enabled: Bool) {
        preferences.login = enabled
        save()
        guard store != nil, effects else { loginEnabled = enabled; return }
        if enabled { refreshLogin(userClick:true) }
        else {
            SMAppService.mainApp.unregister { error in
                DispatchQueue.main.async {
                    self.loginFailed = error != nil
                    self.loginEnabled = self.loginStatus == .enabled
                }
            }
        }
    }
    func firstExpectation() {
        guard !preferences.askedNotifications else { return }
        preferences.askedNotifications = true; save()
        setLogin(true)
        guard store != nil, effects else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard NoticePolicy.request(firstSetting:true,status:Self.permission(settings.authorizationStatus)) else {
                DispatchQueue.main.async { self.refreshPermission() }; return
            }
            center.requestAuthorization(options:[.alert,.sound]) { _,_ in
                DispatchQueue.main.async { self.refreshPermission() }
            }
        }
    }
    func openNotificationSettings() {
        guard effects else { return }
        if let url = URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension?cn.arbin.ClashPulse") { NSWorkspace.shared.open(url) }
    }
    #if INTERACTION
    func fixture(permission: NoticePermission, login: Bool) { self.permission = permission; loginEnabled = login }
    #endif
    func send(_ notices: [RouteNotice]) {
        guard !notices.isEmpty, store != nil, effects else { return }
        let center = UNUserNotificationCenter.current()
        // Never trust a cached answer, including a request that has not called back.
        center.getNotificationSettings { settings in
            let permission = Self.permission(settings.authorizationStatus)
            DispatchQueue.main.async {
                self.permission = permission
                guard NoticePolicy.send(status:permission) else { return }
                self.post(notices)
            }
        }
    }
    private func post(_ notices: [RouteNotice]) {
        let content = UNMutableNotificationContent(), first = notices[0]
        let text = NoticeText(notices)
        content.title = text.title; content.body = text.body
        let identifier = "routes-"+first.token
        content.userInfo = ["watch":first.token,"watches":notices.map(\.token)]
        let actions = notices.prefix(3).map {
            UNNotificationAction(identifier:"mute:"+$0.token,title:(notices.count > 1 ? $0.name+"：" : "")+"今天不提醒",options:[])
        }
        let category = UNNotificationCategory(identifier:identifier,actions:actions,intentIdentifiers:[],options:[])
        content.categoryIdentifier = identifier
        categories[identifier] = category
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories.values))
        for notice in notices { delivered[notice.token] = identifier }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:identifier,content:content,trigger:nil)) { _ in }
    }
    func withdraw(_ tokens: [String]) {
        guard !tokens.isEmpty, store != nil, effects else { return }
        let identifiers = tokens.map { "routes-"+$0 }+tokens.compactMap { delivered.removeValue(forKey:$0) }
        for identifier in identifiers { categories[identifier] = nil }
        delivered = delivered.filter { !identifiers.contains($0.value) }
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories(Set(categories.values))
        center.removeDeliveredNotifications(withIdentifiers:identifiers)
        center.removePendingNotificationRequests(withIdentifiers:identifiers)
        // Delivered notifications can outlive this process, including a merged
        // notification whose first group differs from the one that recovered.
        center.getDeliveredNotifications { notices in
            let matching = notices.filter {
                let info = $0.request.content.userInfo
                let members = info["watches"] as? [String] ?? (info["watch"] as? String).map { [$0] } ?? []
                return !Set(tokens).isDisjoint(with:members)
            }.map(\.request.identifier)
            center.removeDeliveredNotifications(withIdentifiers:matching)
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                           withCompletionHandler completion: @escaping () -> Void) {
        let action = response.actionIdentifier
        let token = response.notification.request.content.userInfo["watch"] as? String
        DispatchQueue.main.async {
            if action.hasPrefix("mute:") { self.mute?(String(action.dropFirst(5))) }
            else if action != UNNotificationDismissActionIdentifier, let token { self.open?(token) }
            completion()
        }
    }
}

struct NoticeText {
    var title = "", body = ""
    init(_ notices: [RouteNotice]) {
        guard let first = notices.first else { return }
        if notices.count > 1 {
            let allWrong = notices.allSatisfy { $0.result.status == .wrong }
            title = "\(notices.count) 组"+(allWrong ? "走错出口" : "出口需要确认")
            body = notices.map(\.name).joined(separator:"、")+(allWrong ? " 的出口均与基准不符" : " 的出口状态需要确认")
        } else if first.result.status == .missing {
            title = first.name+" 基准节点已不存在"
            body = "请打开看板重新选择基准节点。"
        } else if first.result.status == .unverified {
            title = first.name+" 出口未核实"
            body = "节点已变化，暂时测不到出口 IP。"
        } else if first.result.wrong.contains(where:{$0.node == direct}) {
            title = first.name+" 没走代理"
            body = "基准 \(first.expected.label)，现在是直连，用的是本机网络"
        } else {
            title = first.name+" 走错出口"
            let actual = first.result.wrong.first
            body = "基准 \(first.expected.label)，现在走 \(actual?.node ?? "不确定")" +
                (actual?.location.map { "\n出口 IP "+$0.ip } ?? "")
        }
    }
}
