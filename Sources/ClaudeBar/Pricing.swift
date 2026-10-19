import Foundation

/// Preços em US$ por milhão de tokens, de platform.claude.com/docs/en/about-claude/pricing (out/2026).
struct ModelPrice {
    let input: Double
    let output: Double
    /// Leitura de cache como fração do preço de entrada (0.1 na maioria; menor nos modelos mais novos).
    var cacheReadMultiplier = 0.1

    var cacheWrite5m: Double { input * 1.25 }
    var cacheWrite1h: Double { input * 2 }
    var cacheRead: Double { input * cacheReadMultiplier }
}

enum Pricing {
    /// Prefixos do ID do modelo, do mais específico para o mais genérico.
    private static let table: [(prefix: String, price: ModelPrice)] = [
        ("claude-fable-5-1", ModelPrice(input: 10, output: 50, cacheReadMultiplier: 0.025)),
        ("claude-mythos-5-1", ModelPrice(input: 10, output: 50, cacheReadMultiplier: 0.025)),
        ("claude-fable-5", ModelPrice(input: 10, output: 50)),
        ("claude-mythos-5", ModelPrice(input: 10, output: 50)),
        ("claude-opus-5-5", ModelPrice(input: 4, output: 20, cacheReadMultiplier: 0.05)),
        ("claude-opus-5", ModelPrice(input: 5, output: 25)),
        ("claude-opus-4-1", ModelPrice(input: 15, output: 75)),
        ("claude-opus-4-0", ModelPrice(input: 15, output: 75)),
        ("claude-opus-4-2025", ModelPrice(input: 15, output: 75)),
        ("claude-opus-4", ModelPrice(input: 5, output: 25)), // 4.5 a 4.8
        ("claude-sonnet-5-5", ModelPrice(input: 2, output: 10, cacheReadMultiplier: 0.05)),
        ("claude-sonnet-5", ModelPrice(input: 2, output: 10)),
        ("claude-sonnet-4", ModelPrice(input: 3, output: 15)),
        ("claude-haiku-5-5", ModelPrice(input: 0.10, output: 0.50)),
        ("claude-haiku-4", ModelPrice(input: 1, output: 5)),
        ("claude-3-5-haiku", ModelPrice(input: 0.80, output: 4)),
    ]

    private static let fastMode: [String: ModelPrice] = [
        "claude-opus-5-5": ModelPrice(input: 8, output: 40, cacheReadMultiplier: 0.05),
        "claude-opus-5": ModelPrice(input: 10, output: 50),
        "claude-opus-4-8": ModelPrice(input: 10, output: 50),
    ]

    /// `promptTokens` é o total de entrada do pedido (só muda o preço do Haiku 5.5 acima de 100k).
    static func price(for model: String, fast: Bool, promptTokens: Int) -> ModelPrice {
        let m = model.lowercased()
        if fast, let p = fastMode.first(where: { m.hasPrefix($0.key) })?.value { return p }
        if m.hasPrefix("claude-haiku-5-5"), promptTokens > 100_000 {
            return ModelPrice(input: 0.50, output: 2.50)
        }
        if let p = table.first(where: { m.hasPrefix($0.prefix) })?.price { return p }
        // Modelo desconhecido: usa a família.
        if m.contains("opus") { return ModelPrice(input: 5, output: 25) }
        if m.contains("haiku") { return ModelPrice(input: 1, output: 5) }
        return ModelPrice(input: 3, output: 15)
    }

    /// Inferência só nos EUA (`inference_geo: "us"`) custa 1.1x.
    static func geoMultiplier(_ geo: String?) -> Double {
        geo?.lowercased() == "us" ? 1.1 : 1
    }
}
