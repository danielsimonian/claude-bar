import SwiftUI
import ServiceManagement

struct PanelView: View {
    @ObservedObject var store: UsageStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Claude").font(.headline)
                Spacer()
                if store.isLoading { ProgressView().controlSize(.small) }
            }

            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let u = store.usage {
                if let w = u.fiveHour { LimitRow(title: "Sessão (5h)", window: w) }
                if let w = u.sevenDay { LimitRow(title: "Semana", window: w) }
                if let w = u.sevenDayOpus { LimitRow(title: "Semana · Opus", window: w) }
                if let w = u.sevenDaySonnet { LimitRow(title: "Semana · Sonnet", window: w) }
                if let t = store.planUpdate, Date().timeIntervalSince(t) > 5 * 60 {
                    Text("Limites de \(t.formatted(date: .omitted, time: .shortened)) (aguardando a Anthropic liberar nova consulta)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            LocalUsageSection(store: store)

            Divider()

            APICostSection(store: store)

            Divider()

            Toggle("Abrir ao iniciar o Mac", isOn: $launchAtLogin)
                .font(.callout)
                .onChange(of: launchAtLogin) { _, on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }

            HStack {
                if let t = store.lastUpdate {
                    Text("Atualizado \(t.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Atualizar") { store.refresh() }
                Button("Sair") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(16)
        .frame(width: 320)
    }
}

private struct LimitRow: View {
    let title: String
    let window: UsageWindow

    private var color: Color {
        switch window.utilization {
        case ..<70: .accentColor
        case ..<90: .orange
        default: .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text("\(Int(window.utilization.rounded()))%")
                    .font(.callout.monospacedDigit().weight(.semibold))
            }
            ProgressView(value: min(window.utilization, 100), total: 100)
                .tint(color)
            if let r = window.resetsAt {
                Text("Reseta \(r.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct LocalUsageSection: View {
    @ObservedObject var store: UsageStore
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Claude Code").font(.callout.weight(.semibold))
                Spacer()
                Picker("", selection: $store.period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 160)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(formatCost(store.periodCost))
                    .font(.title2.monospacedDigit().weight(.semibold))
                Text("\(formatTokens(store.periodTokens)) tokens")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            let projects = store.projectTotals
            if projects.isEmpty {
                Text("Sem uso nesse período.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(showAll ? projects : Array(projects.prefix(5))) { p in
                        HStack {
                            Text(p.project)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(formatTokens(p.tokens))
                                .foregroundStyle(.secondary)
                            Text(formatCost(p.cost))
                                .frame(width: 60, alignment: .trailing)
                        }
                        .font(.caption.monospacedDigit())
                    }
                }
                if projects.count > 5 {
                    Button(showAll ? "Mostrar menos" : "Ver todos (\(projects.count))") {
                        showAll.toggle()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            Text("Custo estimado pelo preço da API; no plano você não paga por token.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func formatCost(_ v: Double) -> String {
        v.formatted(.currency(code: "USD").precision(.fractionLength(2)))
    }

    private func formatTokens(_ n: Int) -> String {
        switch n {
        case 1_000_000...: String(format: "%.1fM", Double(n) / 1_000_000)
        case 1_000...: String(format: "%.0fk", Double(n) / 1_000)
        default: "\(n)"
        }
    }
}

private struct APICostSection: View {
    @ObservedObject var store: UsageStore
    @State private var editing = false
    @State private var keyInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("API (console)").font(.callout.weight(.semibold))
                Spacer()
                if store.hasAdminKey {
                    Menu {
                        Button("Trocar chave") { editing = true }
                        Button("Remover chave", role: .destructive) { store.removeAdminKey() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }

            if !store.hasAdminKey || editing {
                keyForm
            } else {
                if let error = store.apiError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(store.apiPeriodCost.formatted(.currency(code: "USD").precision(.fractionLength(2))))
                    .font(.title2.monospacedDigit().weight(.semibold))
                ForEach(store.apiModelTotals.prefix(5), id: \.model) { item in
                    HStack {
                        Text(item.model).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(item.cost.formatted(.currency(code: "USD").precision(.fractionLength(2))))
                    }
                    .font(.caption.monospacedDigit())
                }
                Text("Gasto real cobrado, em dias UTC; atualiza a cada 15 min.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var keyForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Cole uma Admin API key (sk-ant-admin01-…) para ver o gasto real da API.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("sk-ant-admin01-…", text: $keyInput)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            HStack {
                Link("Criar chave", destination: URL(string: "https://platform.claude.com/settings/admin-keys")!)
                    .font(.caption)
                Spacer()
                if editing {
                    Button("Cancelar") { editing = false; keyInput = "" }
                }
                Button("Salvar") {
                    store.saveAdminKey(keyInput)
                    keyInput = ""
                    editing = false
                }
                .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.small)
        }
    }
}
