import Foundation

struct UsageRecord {
    let date: Date
    let project: String
    let model: String
    let tokens: Int
    let cost: Double
}

/// Lê os logs do Claude Code em ~/.claude/projects. Depois da primeira varredura,
/// só lê o que foi acrescentado no fim de cada arquivo.
actor LocalLogsScanner {
    private struct FileState {
        var offset: UInt64 = 0
        var records: [UsageRecord] = []
        /// Pasta onde a sessão começou; subpastas visitadas depois contam para o mesmo projeto.
        var project: String?
    }

    private let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects")
    private var files: [String: FileState] = [:]
    private var seen = Set<String>()

    private let isoFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()

    func scan() -> [UsageRecord] {
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.fileSizeKey]
        ) else { return [] }

        for case let url as URL in walker where url.pathExtension == "jsonl" {
            let size = UInt64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            var state = files[url.path] ?? FileState()
            if size < state.offset { state = FileState() } // arquivo foi reescrito
            if size > state.offset { read(url, into: &state) }
            files[url.path] = state
        }
        return files.values.flatMap(\.records)
    }

    private func read(_ url: URL, into state: inout FileState) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        try? handle.seek(toOffset: state.offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }

        // Só processa até a última linha completa; o resto fica para a próxima leitura.
        guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return }
        let chunk = data[data.startIndex...lastNewline]
        state.offset += UInt64(chunk.count)

        for line in chunk.split(separator: UInt8(ascii: "\n")) {
            if let r = parse(Data(line), state: &state) { state.records.append(r) }
        }
    }

    private func parse(_ line: Data, state: inout FileState) -> UsageRecord? {
        if state.project == nil,
           let cwd = (try? JSONSerialization.jsonObject(with: line) as? [String: Any])?["cwd"] as? String,
           !cwd.isEmpty {
            state.project = URL(fileURLWithPath: cwd).lastPathComponent
        }

        guard line.range(of: Data("\"usage\"".utf8)) != nil,
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let msg = obj["message"] as? [String: Any],
              let usage = msg["usage"] as? [String: Any],
              let model = msg["model"] as? String, model != "<synthetic>",
              let ts = obj["timestamp"] as? String,
              let date = isoFull.date(from: ts) ?? isoPlain.date(from: ts)
        else { return nil }

        // A mesma resposta pode aparecer em várias linhas; conta só uma vez.
        let key = "\(msg["id"] as? String ?? ""):\(obj["requestId"] as? String ?? "")"
        guard seen.insert(key).inserted else { return nil }

        func int(_ k: String, _ d: [String: Any] = usage) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }
        let input = int("input_tokens")
        let output = int("output_tokens")
        let cacheRead = int("cache_read_input_tokens")
        let cacheCreate = int("cache_creation_input_tokens")
        let breakdown = usage["cache_creation"] as? [String: Any] ?? [:]
        let write1h = int("ephemeral_1h_input_tokens", breakdown)
        let write5m = breakdown.isEmpty ? cacheCreate : int("ephemeral_5m_input_tokens", breakdown)

        let p = Pricing.price(
            for: model,
            fast: (usage["speed"] as? String) == "fast",
            promptTokens: input + cacheRead + cacheCreate
        )
        let cost = (Double(input) * p.input
            + Double(output) * p.output
            + Double(write5m) * p.cacheWrite5m
            + Double(write1h) * p.cacheWrite1h
            + Double(cacheRead) * p.cacheRead) / 1_000_000
            * Pricing.geoMultiplier(usage["inference_geo"] as? String)

        return UsageRecord(
            date: date, project: state.project ?? "?", model: model,
            tokens: input + output + cacheRead + cacheCreate, cost: cost
        )
    }
}
