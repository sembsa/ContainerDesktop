import SwiftUI

struct SystemView: View {
    @Environment(AppModel.self) private var model

    private var store: SystemStore { model.system }
    private let columns = [GridItem(.adaptive(minimum: 220), spacing: 12)]

    @State private var showAddDNS = false
    @State private var newDomain = ""
    @State private var pendingDNSDelete: String?
    @State private var logsWindow: String = "5m"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                serviceCard
                autostartCard
                environmentSection
                builderCard
                diskSection
                dnsSection
                propertiesSection
                logsSection
            }
            .padding(16)
        }
        .navigationTitle("System")
        .toolbar {
            Button {
                Task { await refreshAll() }
            } label: {
                Label("Odśwież", systemImage: "arrow.clockwise")
            }
        }
        .task { await refreshAll() }
        .alert("Nowa domena DNS", isPresented: $showAddDNS) {
            TextField("np. test", text: $newDomain)
            Button("Utwórz") {
                let domain = newDomain
                newDomain = ""
                Task {
                    do { try await store.createDNS(domain) } catch { model.present(error) }
                }
            }
            Button("Anuluj", role: .cancel) { newDomain = "" }
        } message: {
            Text("Tworzenie domeny DNS wymaga uprawnień administratora.")
        }
        .itemConfirmationDialog(
            Text("Usunąć domenę DNS?"),
            item: $pendingDNSDelete
        ) { domain in
            Button("Usuń", role: .destructive) {
                Task {
                    do { try await store.deleteDNS(domain) } catch { model.present(error) }
                }
            }
            Button("Anuluj", role: .cancel) {}
        }
    }

    private func refreshAll() async {
        await store.refreshState()
        store.refreshAutostart()
        store.refreshContainerAutostart()
        await store.refreshDiskUsage()
        await store.refreshBuilder()
        await store.refreshProperties()
        await store.refreshDNS()
        await store.refreshSystemLogs(last: logsWindow)
    }

    // MARK: - Cards

    private var serviceCard: some View {
        let serviceStatusText: String = {
            switch store.serviceState {
            case .running: return String(localized: "Działa")
            case .stopped: return String(localized: "Zatrzymana")
            case .starting: return String(localized: "Uruchamianie…")
            case .stopping:
                if let detail = store.transitionDetail {
                    return String(format: String(localized: "Zatrzymywanie… (%@)"), detail)
                }
                return String(localized: "Zatrzymywanie…")
            case .unknown: return String(localized: "Sprawdzanie…")
            }
        }()
        let serviceDotColor: Color = {
            switch store.serviceState {
            case .running: return .green
            case .stopped: return .red
            case .starting, .stopping: return .orange
            case .unknown: return .gray
            }
        }()
        return statusCard(
            title: String(localized: "Usługa container"),
            headerIcon: "gearshape.2.fill",
            headerTint: .blue,
            dotColor: serviceDotColor,
            statusText: serviceStatusText,
            caption: String(localized: "Usługa w tle (apiserver) zarządza kontenerami, obrazami i siecią. Bez niej żadna operacja nie działa."),
            busy: store.serviceState.isTransitioning
        ) {
            if !store.serviceState.isTransitioning {
                if store.serviceState.isRunning {
                    Button("Zatrzymaj") { Task { await model.stopService() } }
                        .buttonStyle(.glass)
                } else {
                    Button("Uruchom") { Task { await model.startService() } }
                        .buttonStyle(.glassProminent)
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.serviceState)
    }

    /// Letting launchd start the service at login.
    ///
    /// Worth its own row rather than a settings checkbox: it changes who owns
    /// the service, which is the difference between it surviving a quit and
    /// not.
    @ViewBuilder
    private var autostartCard: some View {
        if store.autostart != .unavailable {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { store.autostart == .on },
                    set: { store.setAutostart($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Uruchamiaj usługę przy logowaniu")
                            .font(.headline)
                        Text("Usługa uruchomiona z aplikacji gaśnie po jej zamknięciu. Gdy uruchamia ją system przy logowaniu, zostaje włączona niezależnie od aplikacji.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .disabled(store.autostart == .foreign)

                if store.autostart == .on {
                    Label("Zadziała od następnego zalogowania.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider().padding(.vertical, 2)

                    Toggle(isOn: Binding(
                        get: { store.containerAutostart == .on },
                        set: { store.setContainerAutostart($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Uruchamiaj też kontenery")
                                .font(.subheadline.weight(.medium))
                            Text("container nie ma własnej polityki restartu, więc robi to osobny wpis systemowy: czeka aż usługa wstanie, potem uruchamia kontenery z listy.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .disabled(store.containerAutostart == .foreign)

                    if store.containerAutostart == .on {
                        Picker(selection: Binding(
                            get: { store.containerAutostartMode },
                            set: { store.setContainerAutostartMode($0, running: runningContainerIDs) }
                        )) {
                            Text("Te, które działały").tag(ContainerAutostart.Mode.running)
                            Text("Wybrane ręcznie").tag(ContainerAutostart.Mode.selected)
                        } label: {
                            Text("Które kontenery")
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()

                        switch store.containerAutostartMode {
                        case .running:
                            Text("Wracają te, które działały, kiedy aplikacja patrzyła ostatni raz — nic nie zaznaczasz. Kontener zatrzymany świadomie po prostu nie wraca.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        case .selected:
                            HStack(spacing: 8) {
                                Text(autostartSelectionText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                                Button("Zaznacz te, które teraz działają") {
                                    store.setAutostartContainers(
                                        Set(runningContainerIDs),
                                        existing: model.containers.items.map(\.id)
                                    )
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                if store.autostart == .foreign {
                    Label("W ~/Library/LaunchAgents jest już własny wpis o tej nazwie — aplikacja go nie rusza.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Padding.card)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
        }
    }

    /// What `container system status` reports since 1.4.1.
    ///
    /// The release restructured this output and grew it considerably — the host,
    /// both sides' versions, the install and data roots, and how many containers
    /// and images exist. None of it was visible anywhere in the app before, and
    /// the two version rows are the ones that matter: when they disagree, almost
    /// everything else misbehaves in ways that never mention versions.
    @ViewBuilder
    private var environmentSection: some View {
        if let status = store.status {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.teal.gradient)
                    Text("Środowisko").font(.headline)
                }

                if let skew = store.versionSkew {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(
                            String(
                                format: String(localized: "Wiersz poleceń (%@) i usługa w tle (%@) to różne wersje. Zrestartuj usługę — inaczej kopiowanie plików, „Zwolnij miejsce” i wtyczka k8s będą zawodzić."),
                                skew.cli, skew.service
                            )
                        )
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Uruchom ponownie usługę") {
                            Task { await model.restartService() }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(store.serviceState.isTransitioning)
                    }
                    .padding(Padding.card)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.card))
                }

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    infoRow(String(localized: "Wiersz poleceń"), status.clientVersionNumber)
                    infoRow(String(localized: "Usługa w tle"), status.serverVersionNumber)
                    infoRow(String(localized: "System operacyjny"), status.host?.operatingSystem)
                    infoRow(String(localized: "Architektura"), status.host?.architecture)
                    infoRow(String(localized: "Rosetta"), rosettaText)
                    infoRow(String(localized: "Rdzenie procesora"), status.host?.cpus.map(String.init))
                    infoRow(String(localized: "Kontenery"), containerCountText(status.resources))
                    infoRow(String(localized: "Obrazy"), status.resources?.images.map(String.init))
                    infoRow(String(localized: "Katalog danych"), status.paths?.appRoot)
                    infoRow(String(localized: "Katalog instalacji"), status.paths?.installRoot)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Padding.card)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
        }
    }

    private var runningContainerIDs: [String] {
        model.containers.items.filter(\.isRunning).map(\.id)
    }

    private var autostartSelectionText: String {
        let ids = store.autostartContainerIDs
        if ids.isEmpty { return String(localized: "Nie zaznaczono żadnego kontenera.") }
        return String(format: String(localized: "Zaznaczone: %@"), ids.joined(separator: ", "))
    }

    /// Only on Apple silicon — elsewhere the row would be noise.
    private var rosettaText: String? {
        switch store.rosetta {
        case .notApplicable: nil
        case .installed: String(localized: "zainstalowana")
        case .missing: String(localized: "brak — obrazy amd64 nie wystartują")
        }
    }

    /// Running out of total, because "2" alone says nothing useful.
    private func containerCountText(_ resources: SystemStatus.Resources?) -> String? {
        guard let total = resources?.containersTotal else { return nil }
        guard let running = resources?.containersRunning else { return String(total) }
        return String(format: String(localized: "%1$d z %2$d działa"), running, total)
    }

    @ViewBuilder
    private func infoRow(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            GridRow {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .gridColumnAlignment(.leading)
                Text(value)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var builderCard: some View {
        statusCard(
            title: String(localized: "Builder obrazów"),
            headerIcon: "hammer.fill",
            headerTint: .purple,
            dotColor: store.builderRunning ? .green : .gray,
            statusText: store.builderRunning ? String(localized: "Działa") : String(localized: "Nieaktywny"),
            caption: String(localized: "Pomocnicza maszyna wirtualna (BuildKit) używana przez \u{201E}Buduj obraz\u{201D}. Startuje automatycznie przy pierwszym budowaniu \u{2014} nie musisz jej w\u{142}\u{105}cza\u{107} r\u{119}cznie. Zatrzymaj lub usu\u{144}, by zwolni\u{107} zasoby."),
            busy: store.isBusy
        ) {
            if store.builderRunning {
                Button("Zatrzymaj") { Task { await store.stopBuilder() } }
                Button("Usuń") { Task { await store.deleteBuilder() } }
            } else {
                Button("Uruchom") { Task { await store.startBuilder() } }
                    .buttonStyle(.glassProminent)
            }
        }
    }

    @ViewBuilder
    private var diskSection: some View {
        if let usage = store.diskUsage {
            HStack(spacing: 4) {
                Image(systemName: "internaldrive.fill")
                    .foregroundStyle(Color.orange.gradient)
                Text("Zużycie dysku").font(.headline)
                InfoTip(text: String(localized: "Miejsce zajmowane przez kontenery, obrazy i wolumeny. «Do odzysku» — dane usuwalne przez czyszczenie (prune): zatrzymane kontenery i nieużywane obrazy."))
            }
            LazyVGrid(columns: columns, spacing: 12) {
                usageCard(String(localized: "Kontenery"), entry: usage.containers, tint: .blue)
                usageCard(String(localized: "Obrazy"), entry: usage.images, tint: .purple)
                usageCard(String(localized: "Wolumeny"), entry: usage.volumes, tint: .orange)
            }
        }
    }

    private var dnsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "globe")
                    .foregroundStyle(Color.teal.gradient)
                Text("Lokalne domeny DNS").font(.headline)
                InfoTip(text: String(localized: "Pozwala odwoływać się do kontenerów po nazwie hosta, np. http://web.test zamiast adresu IP. Zmiany wymagają uprawnień administratora."))
                Spacer()
                Button("Dodaj…", systemImage: "plus") { showAddDNS = true }
                    .buttonStyle(.borderless)
            }
            if store.dnsDomains.isEmpty {
                Text("Brak skonfigurowanych domen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.dnsDomains, id: \.self) { domain in
                    HStack {
                        Image(systemName: "globe")
                        Text(domain)
                        Spacer()
                        Button(role: .destructive) {
                            pendingDNSDelete = domain
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(Padding.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
    }

    @ViewBuilder
    private var propertiesSection: some View {
        if let properties = store.properties, case .object(let sections) = properties {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(Color.indigo.gradient)
                    Text("Właściwości systemu").font(.headline)
                    InfoTip(text: String(localized: "Domyślne ustawienia CLI: zasoby nowych kontenerów i maszyn, rejestr, jądro. Zmienisz je poleceniem container system property set."))
                }
                ForEach(sections.keys.sorted(), id: \.self) { key in
                    if let sectionValue = sections[key],
                       case .object(let fields) = sectionValue,
                       !fields.isEmpty {
                        propertySectionCard(key: key, fields: fields)
                    }
                }
            }
        }
    }

    private func propertySectionCard(key: String, fields: [String: JSONValue]) -> some View {
        let friendlyNames: [String: String] = [
            "build": String(localized: "builder obrazów"),
            "container": String(localized: "domyślne zasoby kontenerów"),
            "machine": String(localized: "domyślne zasoby maszyn"),
            "kernel": String(localized: "jądro Linux dla VM"),
            "registry": String(localized: "domyślny rejestr"),
            "vminit": String(localized: "obraz init VM")
        ]
        let headerTitle: String = {
            if let friendly = friendlyNames[key] {
                return "\(key) (\(friendly))"
            }
            return key.prefix(1).uppercased() + key.dropFirst()
        }()

        return VStack(alignment: .leading, spacing: 8) {
            Text(headerTitle)
                .font(.subheadline.weight(.semibold))
            ForEach(propertyRows(from: fields), id: \.key) { row in
                HStack(alignment: .top, spacing: 8) {
                    Text(row.key)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 120, alignment: .leading)
                    if row.isLong {
                        Text(row.value)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(row.value)
                    } else {
                        Text(row.value)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                }
                .font(.subheadline)
            }
        }
        .padding(Padding.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
    }

    private struct PropertyRow {
        let key: String
        let value: String
        let isLong: Bool
    }

    private func propertyRows(from fields: [String: JSONValue]) -> [PropertyRow] {
        var rows: [PropertyRow] = []
        for key in fields.keys.sorted() {
            guard let val = fields[key] else { continue }
            switch val {
            case .object(let nested):
                for subKey in nested.keys.sorted() {
                    if let subVal = nested[subKey], let scalar = subVal.scalarDescription {
                        let displayKey = "\(key).\(subKey)"
                        rows.append(PropertyRow(key: displayKey, value: scalar, isLong: scalar.count > 60))
                    }
                }
            case .array(let items):
                let text = items.compactMap(\.scalarDescription).joined(separator: ", ")
                rows.append(PropertyRow(key: key, value: text.isEmpty ? "—" : text, isLong: text.count > 60))
            default:
                if let scalar = val.scalarDescription {
                    rows.append(PropertyRow(key: key, value: scalar, isLong: scalar.count > 60))
                }
            }
        }
        return rows
    }

    @ViewBuilder
    private var logsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "doc.text.fill")
                    .foregroundStyle(Color.secondary.gradient)
                Text("Logi usługi").font(.headline)
                InfoTip(text: String(localized: "Logi wewnętrzne usługi container (apiserver) — tu szukaj przyczyn, gdy operacje zawodzą."))
                Spacer()
                Picker("Okno", selection: $logsWindow) {
                    Text("5 min").tag("5m")
                    Text("30 min").tag("30m")
                    Text("1 h").tag("1h")
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                .onChange(of: logsWindow) { _, newValue in
                    Task { await store.refreshSystemLogs(last: newValue) }
                }
                Button {
                    Task { await store.refreshSystemLogs(last: logsWindow) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .iconHelp(String(localized: "Odśwież logi"))
            }

            if store.isLoadingLogs && store.systemLogs == nil {
                HStack {
                    ProgressView()
                    Text("Wczytywanie logów…")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(16)
            } else if let logs = store.systemLogs, !logs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ScrollView {
                    Text(logs)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Padding.card)
                }
                .frame(maxHeight: 260)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: Radius.card))
            } else {
                Text("Brak logów w wybranym oknie.")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                    .padding(8)
            }
        }
        .padding(Padding.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
    }

    // MARK: - Building blocks

    private func statusCard<Controls: View>(
        title: String,
        headerIcon: String? = nil,
        headerTint: Color = .secondary,
        dotColor: Color,
        statusText: String,
        caption: String? = nil,
        busy: Bool,
        @ViewBuilder controls: () -> Controls
    ) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(dotColor)
                .frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if let icon = headerIcon {
                        Image(systemName: icon)
                            .foregroundStyle(headerTint.gradient)
                    }
                    Text(title).font(.headline)
                }
                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if busy {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                controls()
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: busy)
        .padding(Padding.card)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
    }

    private func usageCard(_ title: String, entry: DiskUsage.Entry?, tint: Color = .secondary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium))
            Text(Format.bytes(entry?.sizeInBytes))
                .font(.title2.monospacedDigit())
            ProgressView(value: min(1.0, Double(entry?.active ?? 0) / Double(max(entry?.total ?? 1, 1))))
                .tint(tint)
            HStack {
                Text("Aktywne: \(entry?.active ?? 0)/\(entry?.total ?? 0)")
                Spacer()
                Text("Do odzysku: \(Format.bytes(entry?.reclaimable))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Padding.card)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
    }
}
