import SwiftUI
import AppKit
import Sparkle

/// The menu bar popover: a glanceable dashboard rather than a list of buttons.
///
/// Everything it shows comes from data the app already collects — `ContainerStore`
/// runs one `container stats --no-stream` per three-second tick for every
/// container, whatever section is on screen, and now keeps a short history of
/// it. So the graphs cost no extra process.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appearsActive) private var appearsActive

    let updater: SPUUpdater

    /// `nil` until clicked: open when nothing runs, folded away otherwise.
    @State private var stoppedExpanded: Bool?

    /// Most containers a popover shows before it gets taller than it is useful.
    private static let visibleContainers = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if let skew = model.system.versionSkew, model.system.serviceState.isRunning {
                skewWarning(skew)
            }
            if model.system.serviceState.isRunning {
                activityCard
                if !running.isEmpty { containerList }
                if !stopped.isEmpty { stoppedList }
            }
            if !runningMachines.isEmpty { machineList }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 330)
        .task { await keepFresh() }
        // The window style stays open when another window, ours or not, takes over.
        .onChange(of: appearsActive) { _, isActive in
            if !isActive { dismiss() }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor.gradient)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text("Container Desktop").font(.headline)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if model.system.serviceState.isTransitioning {
                ProgressView().controlSize(.small)
            } else if model.system.serviceState.isRunning {
                // Behind a menu: stopping the service stops every container.
                Menu {
                    Button("Zatrzymaj wszystkie kontenery", systemImage: "stop.circle") {
                        perform { try await model.containers.stopAll() }
                    }
                    .disabled(running.isEmpty)
                    Button("Zatrzymaj usługę", systemImage: "power") {
                        Task { await model.stopService() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
                .iconHelp(String(localized: "Więcej działań"))
            } else {
                Button("Uruchom") { Task { await model.startService() } }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
            }
        }
    }

    private func skewWarning(_ skew: SystemStatus.VersionSkew) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Usługa container wymaga restartu").font(.callout.weight(.medium))
                Text(verbatim: "\(skew.service) → \(skew.cli)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Restart") { Task { await model.restartService() } }
                .buttonStyle(.glass)
                .controlSize(.small)
        }
        .padding(Padding.card)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.card))
    }

    // MARK: - Aggregate activity

    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            // With nothing running there is nothing to chart, only the counts.
            if !running.isEmpty {
                Sparkline(values: model.containers.usageHistory.total.normalised(), tint: .accentColor)
                    .frame(height: 34)

                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    reading("cpu", String(localized: "CPU"), Format.cpu(model.containers.usageHistory.total.latest))
                    reading("memorychip", String(localized: "RAM"), Format.memory(totalMemoryBytes))
                }
            }
            // Its own line: beside the readings it wrapped onto two at this width.
            Text(countsText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Padding.card)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Radius.card))
    }

    private func reading(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit().weight(.medium))
        }
    }

    // MARK: - Containers

    private var containerList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(running.prefix(Self.visibleContainers)) { container in
                MenuBarContainerRow(
                    container: container,
                    cpuPercent: model.containers.liveStats[container.id]?.cpuPercent,
                    memoryUsedBytes: model.containers.liveStats[container.id]?.memoryUsedBytes,
                    history: model.containers.usageHistory[container: container.id],
                    isPending: model.containers.pendingIDs.contains(container.id),
                    onStop: { perform { try await model.containers.stop(container) } }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            moreLink(beyond: running.count)
        }
        .animation(.easeInOut(duration: 0.25), value: running.map(\.id))
    }

    private var stoppedList: some View {
        let isExpanded = stoppedExpanded ?? running.isEmpty
        return VStack(alignment: .leading, spacing: 2) {
            Button { stoppedExpanded = !isExpanded } label: {
                Label("Zatrzymane (\(stopped.count))", systemImage: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.medium))
                    .menuBarRow()
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(stopped.prefix(Self.visibleContainers)) { container in
                    simpleRow(container.id, symbol: "shippingbox") {
                        if model.containers.pendingIDs.contains(container.id) {
                            ProgressView().controlSize(.mini)
                        } else {
                            IconButton(symbol: "play.fill", description: String(localized: "Uruchom")) {
                                perform { try await model.containers.start(container) }
                            }
                        }
                    }
                }
                moreLink(beyond: stopped.count)
            }
        }
    }

    // MARK: - Virtual machines

    private var machineList: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Wirtualne maszyny")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
            ForEach(runningMachines) { vm in
                simpleRow(vm.name, symbol: AppModel.Section.virtualMachines.symbol) {
                    IconButton(symbol: "play.display", description: String(localized: "Podgląd na żywo")) {
                        openWindow(id: VMPreviewWindow.windowID, value: vm.id)
                        NSApp.activate()
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: - Shared pieces

    private func simpleRow(_ name: String, symbol: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(name)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            control()
        }
        .padding(.leading, 7)
        .frame(height: 24)
    }

    @ViewBuilder
    private func moreLink(beyond count: Int) -> some View {
        if count > Self.visibleContainers {
            Button {
                model.selection = .containers
                openMainWindow()
            } label: {
                Text("…i \(count - Self.visibleContainers) więcej")
                    .font(.caption)
            }
            .buttonStyle(.link)
            .padding(.leading, 7)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("Otwórz okno", systemImage: "macwindow") { openMainWindow() }
                .buttonStyle(.glass)
            Spacer()
            Group {
                CheckForUpdatesView(updater: updater, systemImage: "arrow.down.circle")
                SettingsLink { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .iconHelp(String(localized: "Ustawienia…"))
                IconButton(symbol: "power", description: String(localized: "Zakończ"), size: .large) {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            }
            .controlSize(.large)
        }
    }

    // MARK: - Actions

    /// A failure has nowhere to show in here, so it opens the main window's alert.
    private func perform(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() }
            catch {
                model.present(error)
                openMainWindow()
            }
        }
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        dismiss()
    }

    // MARK: - Data

    private var running: [ContainerInfo] { model.containers.items.filter(\.isRunning) }

    private var stopped: [ContainerInfo] { model.containers.items.filter { !$0.isRunning } }

    private var runningMachines: [VirtualMachine] { model.virtualMachines.items.filter(\.isRunning) }

    private var totalMemoryBytes: Int64? {
        let used = running.compactMap { model.containers.liveStats[$0.id]?.memoryUsedBytes }
        return used.isEmpty ? nil : used.reduce(0, +)
    }

    private var countsText: String {
        String(
            format: String(localized: "%1$d działa · %2$d zatrzymanych"),
            running.count, stopped.count
        )
    }

    /// Keeps the graphs moving while the popover is open.
    ///
    /// The app's own polling stops when it goes to the background, and a CPU
    /// percentage only exists from the *second* sample onwards — without this the
    /// popover would open showing dashes and never fill in.
    private func keepFresh() async {
        while !Task.isCancelled {
            await model.system.refreshState()
            if model.system.serviceState.isRunning { await model.containers.refresh() }
            model.virtualMachines.refresh()
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private var statusColor: Color {
        switch model.system.serviceState {
        case .running: .green
        case .stopped: .red
        case .starting, .stopping: .orange
        case .unknown: .gray
        }
    }

    private var statusText: String {
        switch model.system.serviceState {
        case .running: String(localized: "Usługa działa")
        case .stopped: String(localized: "Usługa zatrzymana")
        case .starting: String(localized: "Uruchamianie…")
        case .stopping: String(localized: "Zatrzymywanie…")
        case .unknown: String(localized: "Sprawdzanie…")
        }
    }
}
