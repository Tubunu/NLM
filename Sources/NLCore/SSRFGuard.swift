import Foundation

enum SSRFError: LocalizedError {
    case invalidURL
    case nonHTTPSDisallowed
    case privateOrLocalHostBlocked(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "无效的网络地址"
        case .nonHTTPSDisallowed:
            return "地址格式或安全策略拒绝：第三方脚本必须使用 HTTPS"
        case .privateOrLocalHostBlocked(let host):
            return "已拦截第三方脚本访问本机或内网地址：\(host)"
        }
    }
}

enum SSRFGuard {
    static func validateExternalScriptURL(_ raw: String, strictHTTPS: Bool = true) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            throw SSRFError.invalidURL
        }
        if strictHTTPS && scheme != "https" {
            throw SSRFError.nonHTTPSDisallowed
        }
        guard scheme == "https" || scheme == "http" else {
            throw SSRFError.nonHTTPSDisallowed
        }
        if isPrivateOrLoopbackHost(host) {
            throw SSRFError.privateOrLocalHostBlocked(host)
        }
        return url
    }

    static func isPrivateOrLoopbackHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".internal") || host == "::1" || host == "0.0.0.0" {
            return true
        }
        if host.hasPrefix("fc") || host.hasPrefix("fd") || host.hasPrefix("fe80:") {
            return true
        }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) {
            let (a, b) = (parts[0], parts[1])
            if a == 127 || a == 10 || a == 0 { return true }
            if a == 169 && b == 254 { return true }
            if a == 172 && (16...31).contains(b) { return true }
            if a == 192 && b == 168 { return true }
            if a == 100 && (64...127).contains(b) { return true }
        }
        return false
    }
}
