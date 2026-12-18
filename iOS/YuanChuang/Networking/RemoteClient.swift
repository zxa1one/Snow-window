import Foundation

enum RemoteClientError: LocalizedError, Equatable {
    case unauthorized(String)
    case forbidden(String)
    case conflict(String)
    case busy
    case server(Int, String)
    case network(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized(let msg): return msg
        case .forbidden(let msg): return msg
        case .conflict(let msg): return msg
        case .busy: return "画面刷新中，请稍候"
        case .server(_, let msg): return msg
        case .network(let msg): return msg
        case .invalidResponse: return "主机返回了无法识别的数据"
        }
    }
}

protocol RemoteTransport: Sendable {
    func list(target: PairingTarget) async throws -> ListResponse
    func frame(target: PairingTarget, windowId: String) async throws -> (FrameResponse, Int)
    func action(target: PairingTarget, payload: [String: Any]) async throws -> ActionResponse
}

/// 基于 URLSession 的主机客户端。
/// 安全约束：
/// - 禁用磁盘缓存、Cookie 和自动重试（写操作超时后绝不自动重发）
/// - 日志不打印 token 或完整配对链接
final class RemoteClient: RemoteTransport, @unchecked Sendable {
    private let session: URLSession

    init(timeout: TimeInterval = 8.0) {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 2
        self.session = URLSession(configuration: config)
    }

    func list(target: PairingTarget) async throws -> ListResponse {
        let (data, _) = try await send(target: target, path: "list", body: nil)
        guard let decoded = try? JSONDecoder().decode(ListResponse.self, from: data) else {
            throw RemoteClientError.invalidResponse
        }
        return decoded
    }

    func frame(target: PairingTarget, windowId: String) async throws -> (FrameResponse, Int) {
        let body = try JSONSerialization.data(withJSONObject: ["id": windowId])
        let (data, _) = try await send(target: target, path: "frame", body: body)
        guard let decoded = try? JSONDecoder().decode(FrameResponse.self, from: data) else {
            throw RemoteClientError.invalidResponse
        }
        return (decoded, data.count)
    }

    func action(target: PairingTarget, payload: [String: Any]) async throws -> ActionResponse {
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await send(target: target, path: "action", body: body)
        guard let decoded = try? JSONDecoder().decode(ActionResponse.self, from: data) else {
            throw RemoteClientError.invalidResponse
        }
        return decoded
    }

    private func send(target: PairingTarget, path: String, body: Data?) async throws -> (Data, HTTPURLResponse) {
        let url = target.baseURL.appendingPathComponent(path)
        var req = URLRequest(url: url)
        req.httpMethod = body == nil ? "GET" : "POST"
        req.setValue("Bearer \(target.token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let err as URLError {
            if err.code == .cancelled { throw CancellationError() }
            if err.code == .timedOut {
                throw RemoteClientError.network("请求超时，未自动重试。请检查 Mac 连接状态后再操作。")
            }
            throw RemoteClientError.network("连接中断，请检查 Mac 远窗是否仍在共享以及私网状态。")
        } catch {
            throw RemoteClientError.network("网络异常，请检查连接后重试。")
        }

        guard let http = response as? HTTPURLResponse else {
            throw RemoteClientError.invalidResponse
        }

        if (200...299).contains(http.statusCode) {
            return (data, http)
        }

        let serverMessage = (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error
        switch http.statusCode {
        case 401:
            throw RemoteClientError.unauthorized(serverMessage ?? "本次共享已失效，请重新扫描 Mac 上的二维码")
        case 403:
            throw RemoteClientError.forbidden(serverMessage ?? "当前仅允许查看或未共享该窗口")
        case 409:
            throw RemoteClientError.conflict(serverMessage ?? "画面已过期或目标窗口不在前台，请刷新后再试")
        case 429:
            throw RemoteClientError.busy
        default:
            throw RemoteClientError.server(http.statusCode, serverMessage ?? "主机返回错误（\(http.statusCode)）")
        }
    }
}
