import Foundation

struct UsageWindow: Decodable {
    let utilization: Double
    let resetsAt: Date?

    enum CodingKeys: String, CodingKey {
        case utilization
        case resetsAt = "resets_at"
    }
}

struct PlanUsage: Decodable {
    let fiveHour: UsageWindow?
    let sevenDay: UsageWindow?
    let sevenDayOpus: UsageWindow?
    let sevenDaySonnet: UsageWindow?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
        case sevenDayOpus = "seven_day_opus"
        case sevenDaySonnet = "seven_day_sonnet"
    }
}

enum PlanLimitsError: LocalizedError {
    case noCredentials
    case tokenExpired
    case rateLimited(retryAfter: TimeInterval?)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .noCredentials: "Login do Claude Code não encontrado. Rode `claude` e faça login."
        case .tokenExpired: "Login expirado. Abra o Claude Code para renovar."
        case .rateLimited: "Muitas consultas seguidas; tentando de novo em alguns minutos."
        case .http(let code): "Erro \(code) ao consultar o uso."
        }
    }
}

/// Lê o uso do plano pelo mesmo endpoint (não oficial) que o `/usage` do Claude Code usa.
enum PlanLimitsClient {
    private struct Credentials: Decodable {
        struct OAuth: Decodable {
            let accessToken: String
            let expiresAt: Double?
        }
        let claudeAiOauth: OAuth
    }

    static func fetch() async throws -> PlanUsage {
        let oauth = try readCredentials()
        if let exp = oauth.expiresAt, Date(timeIntervalSince1970: exp / 1000) < Date() {
            throw PlanLimitsError.tokenExpired
        }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.setValue("Bearer \(oauth.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("claude-bar", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15

        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw PlanLimitsError.tokenExpired }
        if status == 429 {
            let retry = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw PlanLimitsError.rateLimited(retryAfter: retry)
        }
        guard status == 200 else { throw PlanLimitsError.http(status) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let s = try d.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime]
            if let date = f.date(from: s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: s))
        }
        return try decoder.decode(PlanUsage.self, from: data)
    }

    /// Usa o `security` do sistema, que o Claude Code já autorizou no Keychain,
    /// para não pedir permissão de novo a cada recompilação do app.
    private static func readCredentials() throws -> Credentials.OAuth {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let creds = try? JSONDecoder().decode(Credentials.self, from: data)
        else { throw PlanLimitsError.noCredentials }
        return creds.claudeAiOauth
    }
}
