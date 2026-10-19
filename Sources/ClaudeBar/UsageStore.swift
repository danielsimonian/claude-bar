import Foundation

enum Period: String, CaseIterable, Identifiable {
    case today = "Hoje"
    case week = "7 dias"
    case month = "30 dias"

    var id: String { rawValue }

    var start: Date {
        let today = Calendar.current.startOfDay(for: Date())
        switch self {
        case .today: return today
        case .week: return Calendar.current.date(byAdding: .day, value: -6, to: today)!
        case .month: return Calendar.current.date(byAdding: .day, value: -29, to: today)!
        }
    }
}

struct ProjectTotal: Identifiable {
    let project: String
    let tokens: Int
    let cost: Double
    var id: String { project }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published var usage: PlanUsage?
    @Published var planUpdate: Date?
    @Published var error: String?
    @Published var lastUpdate: Date?
    @Published var isLoading = false
    @Published var records: [UsageRecord] = []
    @Published var period: Period = .today
    @Published var hasAdminKey = AdminKeyStore.load() != nil
    @Published var costDays: [CostDay] = []
    @Published var apiError: String?

    private var timer: Timer?
    private let scanner = LocalLogsScanner()
    private var lastApiFetch: Date?
    /// O endpoint de uso do plano devolve 429 se consultado demais.
    private var nextPlanFetch = Date.distantPast
    private var planBackoff: TimeInterval = 0

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var sessionPercent: Int? {
        usage?.fiveHour.map { Int($0.utilization.rounded()) }
    }

    var menuBarTitle: String {
        guard let pct = sessionPercent else { return "✳ –" }
        return pct >= 90 ? "✳ \(pct)%!" : "✳ \(pct)%"
    }

    var periodRecords: [UsageRecord] {
        let start = period.start
        return records.filter { $0.date >= start }
    }

    var periodTokens: Int { periodRecords.reduce(0) { $0 + $1.tokens } }
    var periodCost: Double { periodRecords.reduce(0) { $0 + $1.cost } }

    var projectTotals: [ProjectTotal] {
        Dictionary(grouping: periodRecords, by: \.project)
            .map { ProjectTotal(
                project: $0.key,
                tokens: $0.value.reduce(0) { $0 + $1.tokens },
                cost: $0.value.reduce(0) { $0 + $1.cost }
            ) }
            .sorted { $0.cost > $1.cost }
    }

    /// Os dias da API são em UTC, então o período é contado em dias UTC.
    var apiPeriodDays: [CostDay] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let back = switch period { case .today: 0; case .week: 6; case .month: 29 }
        let start = utc.date(byAdding: .day, value: -back, to: utc.startOfDay(for: Date()))!
        return costDays.filter { $0.start >= start }
    }

    var apiPeriodCost: Double { apiPeriodDays.reduce(0) { $0 + $1.total } }

    var apiModelTotals: [(model: String, cost: Double)] {
        var totals: [String: Double] = [:]
        for day in apiPeriodDays {
            for (model, cost) in day.byModel { totals[model, default: 0] += cost }
        }
        return totals.map { ($0.key, $0.value) }.filter { $0.cost >= 0.005 }.sorted { $0.cost > $1.cost }
    }

    func saveAdminKey(_ key: String) {
        AdminKeyStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines))
        hasAdminKey = AdminKeyStore.load() != nil
        lastApiFetch = nil
        refresh()
    }

    func removeAdminKey() {
        AdminKeyStore.delete()
        hasAdminKey = false
        costDays = []
        apiError = nil
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            records = await scanner.scan()
            await refreshPlanLimits()
            await refreshAPICost()
            lastUpdate = Date()
            isLoading = false
        }
    }

    private func refreshPlanLimits() async {
        guard Date() >= nextPlanFetch else { return }
        do {
            usage = try await PlanLimitsClient.fetch()
            planUpdate = Date()
            error = nil
            planBackoff = 0
            nextPlanFetch = Date().addingTimeInterval(3 * 60)
        } catch PlanLimitsError.rateLimited(let retryAfter) {
            // Espera cada vez mais (5, 10, 20… até 30 min) e mantém os últimos números na tela.
            planBackoff = min(max(planBackoff * 2, 5 * 60), 30 * 60)
            nextPlanFetch = Date().addingTimeInterval(max(retryAfter ?? 0, planBackoff))
            error = usage == nil ? PlanLimitsError.rateLimited(retryAfter: nil).localizedDescription : nil
        } catch {
            self.error = error.localizedDescription
            nextPlanFetch = Date().addingTimeInterval(60)
        }
    }

    /// O console atualiza com alguns minutos de atraso; 15 min entre consultas basta.
    private func refreshAPICost() async {
        guard let key = AdminKeyStore.load() else { return }
        if let last = lastApiFetch, Date().timeIntervalSince(last) < 15 * 60 { return }
        do {
            costDays = try await AdminCostClient.fetch(key: key)
            apiError = nil
            lastApiFetch = Date()
        } catch {
            apiError = error.localizedDescription
        }
    }
}
