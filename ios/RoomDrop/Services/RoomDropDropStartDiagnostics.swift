import Foundation
import OSLog
import FirebaseAuth
import FirebaseCore

enum RoomDropDropStartDiagnostics {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "RoomDrop"
    private static let log = Logger(subsystem: subsystem, category: "DropStart")

    static func logBegin(deliveryBuildingLabel: String?) {
        let pid = FirebaseApp.app()?.options.projectID ?? "nil"
        let gid = FirebaseApp.app()?.options.googleAppID ?? "nil"
        let uid = Auth.auth().currentUser?.uid
        let uidShort = uid.map { String($0.prefix(8)) } ?? "nil"
        let anon = Auth.auth().currentUser?.isAnonymous ?? true
        let labelLen = deliveryBuildingLabel?.count ?? 0
        log.info("createOrderSession begin projectID=\(pid) googleAppID=\(gid) uidPrefix=\(uidShort) isAnonymous=\(anon) deliveryLabelLength=\(labelLen)")
    }

    static func logPrepareCallableAuthComplete(forcingRefresh: Bool) {
        log.info("prepareCallableAuth finished forcingRefresh=\(String(forcingRefresh))")
    }

    static func logCallableRequest() {
        let pid = FirebaseApp.app()?.options.projectID ?? "nil"
        let url = "https://us-central1-\(pid).cloudfunctions.net/createOrderSession"
        log.info("HTTPSCallable POST \(url)")
    }

    static func logRESTRequest(url: String, httpStatus: Int, idTokenLength: Int) {
        log.info("createOrderSession REST POST url=\(url) httpStatus=\(httpStatus) idTokenChars=\(idTokenLength)")
    }

    static func logSuccess(sessionId: String, orderId: String) {
        let sid = String(sessionId.prefix(12))
        let oid = String(orderId.prefix(12))
        log.info("createOrderSession OK sessionIdPrefix=\(sid) orderIdPrefix=\(oid)")
    }

    static func logError(_ error: Error, step: String) {
        log.error("createOrderSession FAILED step=\(step) — \(error.localizedDescription)")
        var current: NSError? = error as NSError
        var depth = 0
        while let c = current, depth < 14 {
            log.error("  err[\(String(depth))] domain=\(c.domain) code=\(c.code) \(c.localizedDescription)")
            let info = c.userInfo
            for key in ["NSUnderlyingError", "NSErrorFailingURLStringKey", "NSErrorFailingURLKey", "authURL", "NSDebugDescription"] {
                if let v = info[key] {
                    log.error("    \(key) = \(String(describing: v))")
                }
            }
            current = info[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
    }
}

enum RoomDropAPNsDiagnostics {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "RoomDrop", category: "APNsAuth")

    static func logDidRegister(byteCount: Int) {
        log.info("didRegisterForRemoteNotifications deviceToken bytes=\(String(byteCount))")
    }

    static func logDidFail(_ error: Error) {
        let ns = error as NSError
        log.error("didFailToRegisterForRemoteNotifications domain=\(ns.domain) code=\(ns.code) \(ns.localizedDescription)")
    }
}
