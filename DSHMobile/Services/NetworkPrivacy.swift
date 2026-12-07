import Foundation

// MARK: - 网络请求隐私
// 工程当前未接入任何遥测/埋点（APIService 仅请求用户配置的端点），因此“禁用遥测”= 不引入。
// 这里只做两件事：统一 UA 不暴露系统细节；关闭本地缓存与 Cookie 持久化。
enum NetworkPrivacy {
    static let userAgent = "DSHMobile/1.0 (privacy-mode)"

    static func apply(to request: inout URLRequest) {
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
    }
}
