import Foundation

struct HTTPResponseData {
    let data: Data
    let statusCode: Int
    let finalURL: String
    let headers: [AnyHashable: Any]

    var text: String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }
}

enum NetworkError: LocalizedError {
    case invalidURL(String)
    case httpStatus(Int, String)
    case emptyBody
    case message(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url): return "URL không hợp lệ: \(url)"
        case .httpStatus(let code, let hint):
            if !hint.isEmpty { return hint }
            return "Lỗi máy chủ (HTTP \(code))."
        case .emptyBody: return "Phản hồi từ máy chủ rỗng."
        case .message(let msg): return msg
        }
    }
}

final class HTTPClient {
    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 15_8_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Mobile/15E148 Safari/604.1"
    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    let session: URLSession

    init(timeout: TimeInterval = 22) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 8
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = 8
        self.session = URLSession(configuration: config)
    }

    func get(
        _ urlString: String,
        referer: String? = nil,
        headers: [String: String] = [:],
        userAgent: String = HTTPClient.mobileUserAgent
    ) async throws -> HTTPResponseData {
        guard let url = URL(string: urlString) else {
            throw NetworkError.invalidURL(urlString)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        if let referer = referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        return try await execute(req)
    }

    func postForm(
        _ urlString: String,
        fields: [(String, String)],
        referer: String? = nil,
        headers: [String: String] = [:],
        userAgent: String = HTTPClient.mobileUserAgent
    ) async throws -> HTTPResponseData {
        guard let url = URL(string: urlString) else {
            throw NetworkError.invalidURL(urlString)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let body = fields.map { key, value in
            "\(StringUtils.urlEncode(key))=\(StringUtils.urlEncode(value))"
        }.joined(separator: "&")
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        if let referer = referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        return try await execute(req)
    }

    private func execute(_ request: URLRequest) async throws -> HTTPResponseData {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NetworkError.message("Phản hồi không hợp lệ.")
        }
        let finalURL = http.url?.absoluteString ?? request.url?.absoluteString ?? ""
        return HTTPResponseData(
            data: data,
            statusCode: http.statusCode,
            finalURL: finalURL,
            headers: http.allHeaderFields
        )
    }
}
