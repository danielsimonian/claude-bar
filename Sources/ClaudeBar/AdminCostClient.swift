import Foundation

struct CostDay {
    let start: Date
    /// Custo em US$ por modelo (ou descrição, para custos que não são de tokens).
    let byModel: [String: Double]
    var total: Double { byModel.values.reduce(0, +) }
}

enum AdminCostError: LocalizedError {
    case unauthorized
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            "Chave recusada. Use uma Admin API key (sk-ant-admin01-…) de uma organização; contas individuais não têm Admin API."
        case .http(let code): "Erro \(code) ao consultar o console."
        }
    }
}

/// Lê o gasto da API pelo Cost API oficial (/v1/organizations/cost_report).
enum AdminCostClient {
    private struct Report: Decodable {
        struct Bucket: Decodable {
            let startingAt: String
            let results: [Item]
            enum CodingKeys: String, CodingKey { case startingAt = "starting_at", results }
        }
        struct Item: Decodable {
            let amount: String
            let model: String?
            let description: String?
        }
        let data: [Bucket]
        let hasMore: Bool
        let nextPage: String?
        enum CodingKeys: String, CodingKey { case data, hasMore = "has_more", nextPage = "next_page" }
    }

    /// Últimos 30 dias, em dias UTC (é assim que a API agrupa).
    static func fetch(key: String) async throws -> [CostDay] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let start = utc.date(byAdding: .day, value: -29, to: utc.startOfDay(for: Date()))!

        var days: [CostDay] = []
        var page: String?
        repeat {
            var comps = URLComponents(string: "https://api.anthropic.com/v1/organizations/cost_report")!
            comps.queryItems = [
                URLQueryItem(name: "starting_at", value: ISO8601DateFormatter().string(from: start)),
                URLQueryItem(name: "bucket_width", value: "1d"),
                URLQueryItem(name: "group_by[]", value: "description"),
                URLQueryItem(name: "limit", value: "31"),
            ]
            if let page { comps.queryItems?.append(URLQueryItem(name: "page", value: page)) }

            var req = URLRequest(url: comps.url!)
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            req.setValue("ClaudeBar/1.0", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 20

            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 || status == 403 { throw AdminCostError.unauthorized }
            guard status == 200 else { throw AdminCostError.http(status) }

            let report = try JSONDecoder().decode(Report.self, from: data)
            let iso = ISO8601DateFormatter()
            for bucket in report.data {
                guard let date = iso.date(from: bucket.startingAt) else { continue }
                var byModel: [String: Double] = [:]
                for item in bucket.results {
                    // amount vem em centavos, como string decimal.
                    let dollars = (Double(item.amount) ?? 0) / 100
                    byModel[item.model ?? item.description ?? "Outros", default: 0] += dollars
                }
                days.append(CostDay(start: date, byModel: byModel))
            }
            page = report.hasMore ? report.nextPage : nil
        } while page != nil

        return days
    }
}

/// Guarda a Admin key no Keychain pelo `security` do sistema, para não pedir
/// permissão de novo a cada recompilação do app.
enum AdminKeyStore {
    private static let service = "ClaudeBar-admin-key"

    static func load() -> String? {
        let out = run(["find-generic-password", "-s", service, "-w"])
        let key = out?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    static func save(_ key: String) {
        _ = run(["add-generic-password", "-U", "-s", service, "-a", "admin", "-w", key])
    }

    static func delete() {
        _ = run(["delete-generic-password", "-s", service])
    }

    private static func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }
}
