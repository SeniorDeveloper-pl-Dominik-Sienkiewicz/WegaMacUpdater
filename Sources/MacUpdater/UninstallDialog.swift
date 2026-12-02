import SwiftUI
import AppKit
import MacUpdaterCore

// MARK: - Native uninstall sheet

struct UninstallDialog: View {
    let targets: [ApplicationInfo]
    let duplicateReview: Bool
    let keptCopies: [String: [URL]]
    /// REL-14: the scan behind these targets failed to read one or more sources, so the
    /// list may be missing installations. The dialog warns before the destructive action.
    var scanIncomplete: Bool = false
    /// UX-13: the home-folder leftovers planned for the non-brew targets, presented as
    /// checkboxes so the user reviews exactly what "app + leftovers" removes.
    var leftoverGroups: [LeftoverGroup] = []
    /// No Homebrew zap list could be read, so the leftover section says what it is missing.
    var leftoverCatalogUnavailable: Bool = false
    /// The app scan was incomplete, so no leftover is ticked by default and the section says why.
    var applicationsIncomplete: Bool = false
    /// Sizes a leftover once the sheet is open.
    var measureLeftover: @Sendable (URL) async -> LeftoverSize = { _ in .unknown }
    /// Which targets are running right now, so the sheet can say Wega will ask them to quit.
    var runningStates: [String: RunningApplicationResolution] = [:]
    /// What will happen to each non-brew target: Trash, or why it cannot be removed.
    var routes: [String: UninstallRouteDecision] = [:]
    /// The list is being rescanned; confirming has to wait until it finishes.
    var isRefreshing: Bool = false
    /// UX-13: the leftover paths the user has ticked for the Trash. Bound to the caller so
    /// the confirmed selection survives the sheet dismissal.
    @Binding var selectedLeftovers: Set<String>
    let onCancel:   () -> Void
    let onConfirm:  (Bool) -> Void

    init(
        targets: [ApplicationInfo],
        duplicateReview: Bool = false,
        keptCopies: [String: [URL]] = [:],
        scanIncomplete: Bool = false,
        leftoverGroups: [LeftoverGroup] = [],
        leftoverCatalogUnavailable: Bool = false,
        applicationsIncomplete: Bool = false,
        measureLeftover: @escaping @Sendable (URL) async -> LeftoverSize = { _ in .unknown },
        runningStates: [String: RunningApplicationResolution] = [:],
        routes: [String: UninstallRouteDecision] = [:],
        isRefreshing: Bool = false,
        selectedLeftovers: Binding<Set<String>> = .constant([]),
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (Bool) -> Void
    ) {
        self.targets = targets
        self.duplicateReview = duplicateReview
        self.keptCopies = keptCopies
        self.scanIncomplete = scanIncomplete
        self.leftoverGroups = leftoverGroups
        self.leftoverCatalogUnavailable = leftoverCatalogUnavailable
        self.applicationsIncomplete = applicationsIncomplete
        self.measureLeftover = measureLeftover
        self.runningStates = runningStates
        self.routes = routes
        self.isRefreshing = isRefreshing
        self._selectedLeftovers = selectedLeftovers
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    /// M3(e) — the irreversible option is never the default. `--zap` also deletes
    /// preferences, caches and Application Support; the user opts into that deliberately.
    @State private var zapMode: Bool = false

    /// Why the confirm button is unavailable, or `nil` when it can be pressed. A refresh holds
    /// the coordinator, and confirming then would do nothing.
    static func confirmUnavailableNote(isRefreshing: Bool) -> String? {
        isRefreshing ? tr("Lista aplikacji się odświeża — poczekaj, aż skończy.") : nil
    }

    /// A blocked target is never asked to quit, so it gets no running note.
    static func runningNote(for state: RunningApplicationResolution?, route: UninstallRouteDecision?) -> String? {
        if case .blocked = route { return nil }
        return switch state {
        case .running: tr("Uruchomiona — Wega poprosi o jej zamknięcie")
        case .ambiguousBundleIdentifier: tr("Nie da się wskazać jej procesu — zostanie pominięta")
        case .notRunning, nil: nil
        }
    }

    static func routeNote(for route: UninstallRouteDecision?) -> String? {
        switch route {
        case .userTrash: tr("trafi do Kosza")
        case .helper: tr("pomocnik Wegi usunie ją bez hasła")
        case .blocked(let block): UninstallResultPresentation.blockReason(block)
        case nil: nil
        }
    }

    private var counts: UninstallDialogCounts { UninstallDialogCounts(targets: targets, routes: routes) }
    private var brewCount: Int { counts.brew }
    private var trashCount: Int { counts.trash }
    private var blockedCount: Int { counts.blocked }
    private var totalCount: Int { targets.count }
    var brewOptionsTargets: [ApplicationInfo] {
        guard !duplicateReview else { return [] }
        return targets.filter { app in
            if case .blocked = routes[app.id] { return false }
            return app.isManagedByBrew && keptCopies[app.id] == nil
        }
    }
    private var hasMixed: Bool { brewCount > 0 && trashCount > 0 }
    private var hasNonBrew: Bool { trashCount > 0 }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.wegaDanger.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: "trash")
                        .foregroundStyle(Color.wegaDanger)
                        .font(.wega(.title2))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(trp("Odinstalować %@ aplikacji?", totalCount))
                        .font(.wega(.title3, weight: .semibold))
                    if hasMixed {
                        Text(trf("%@ przez brew · %@ do Kosza", "\(brewCount)", "\(trashCount)"))
                            .font(.wega(.callout))
                            .foregroundStyle(.secondary)
                    } else if hasNonBrew {
                        Text(tr("Aplikacje trafią do Kosza"))
                            .font(.wega(.callout))
                            .foregroundStyle(.secondary)
                    } else if blockedCount == 0 {
                        Text(tr("Wybierz, co zostawić"))
                            .font(.wega(.callout))
                            .foregroundStyle(.secondary)
                    }
                    if blockedCount > 0 {
                        Text(trf("%@ nie da się usunąć — szczegóły poniżej", "\(blockedCount)"))
                            .font(.wega(.callout))
                            .foregroundStyle(Color.wegaDanger)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 16)

            ScrollView {
                VStack(spacing: 0) {
                    if scanIncomplete {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.wegaDanger)
                                .font(.wega(.body))
                            Text(tr("Skan aplikacji był niekompletny — lista celów może nie zawierać wszystkich instalacji. Zweryfikuj przed usunięciem."))
                                .font(.wega(.subheadline))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(
                            Color.wegaDanger.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.wegaDanger.opacity(0.28), lineWidth: 1)
                        )
                        .padding(.horizontal, 22)
                        .padding(.bottom, 12)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("Dokładne cele"))
                            .font(.wega(.callout, weight: .semibold))
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(targets) { app in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name).font(.wega(.callout, weight: .medium))
                                    if let kept = keptCopies[app.id], !kept.isEmpty {
                                        Text(tr("Usuniesz")).font(.wega(.footnote, weight: .semibold))
                                        copyPath(app.path)
                                        Text(tr("Zachowasz")).font(.wega(.footnote, weight: .semibold))
                                        ForEach(kept, id: \.self) { path in copyPath(path) }
                                    } else {
                                        copyPath(app.path)
                                    }
                                    if let routeNote = Self.routeNote(for: routes[app.id]) {
                                        Text(routeNote)
                                            .font(.wega(.footnote))
                                            .foregroundStyle(.secondary)
                                    }
                                    if let note = Self.runningNote(for: runningStates[app.id], route: routes[app.id]) {
                                        Text(note)
                                            .font(.wega(.footnote))
                                            .foregroundStyle(Color.wegaDanger)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(12)
                    .background(
                        Color(NSColor.controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .padding(.horizontal, 22)
                    .padding(.bottom, 12)

                    // Options — only shown when brew casks are selected
                    if !brewOptionsTargets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("Czyszczenie danych przez Homebrew"))
                                .font(.wega(.callout, weight: .semibold))
                            Text(brewOptionsTargets.map(\.name).joined(separator: ", "))
                                .font(.wega(.footnote))
                                .foregroundStyle(.secondary)
                            UninstallOption(
                                title:       tr("Tylko aplikacja"),
                                subtitle:    tr("Usuwa plik .app. Preferencje i cache zostają w ~/Library."),
                                command:     "brew uninstall",
                                recommended: true,
                                isSelected:  !zapMode,
                                onSelect:    { zapMode = false }
                            )
                            UninstallOption(
                                title:       tr("Aplikacja + resztki"),
                                subtitle:    tr("Zabiera też pliki w ~/Library/Preferences, Caches i Application Support. Tego nie da się cofnąć."),
                                command:     "brew uninstall --zap",
                                recommended: false,
                                isSelected:  zapMode,
                                onSelect:    { zapMode = true }
                            )
                        }
                        .padding(.horizontal, 22)
                    }

                    if !counts.removesNothing {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(UninstallScopeSummary.text(
                                counts: counts, leftovers: selectedLeftovers.count, zapMode: zapMode))
                        }
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 22)
                        .padding(.top, 10)
                    }

                    if hasNonBrew {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                                .foregroundStyle(Color.wegaInfo)
                                .font(.wega(.body))
                            Text(trp("%@ aplikacji nie jest zarządzanych przez Homebrew — trafią do Kosza.", trashCount))
                                .font(.wega(.callout))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, brewCount > 0 ? 10 : 0)
                    }

                    // UX-13: "app + leftovers" for non-brew apps — what the app left in the
                    // home folder, presented so the user reviews and consents before it goes
                    // to the (recoverable) Trash.
                    if UninstallLeftoverPresentation.showsSection(
                        groups: leftoverGroups, catalogUnavailable: leftoverCatalogUnavailable
                    ) {
                        UninstallLeftoverSelection(
                            groups: leftoverGroups,
                            selected: $selectedLeftovers,
                            catalogUnavailable: leftoverCatalogUnavailable,
                            applicationsIncomplete: applicationsIncomplete,
                            measure: measureLeftover
                        )
                        .padding(.horizontal, 22)
                        .padding(.top, 12)
                    }
                }
            }
            .frame(minHeight: 240, idealHeight: 480, maxHeight: 560)

            // Footer buttons
            HStack(spacing: 8) {
                if let note = Self.confirmUnavailableNote(isRefreshing: isRefreshing) {
                    Text(note)
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(tr("Anuluj"), role: .cancel) {
                    UninstallDialogKeyboardBehavior.perform(
                        .cancel,
                        zapMode: zapMode,
                        onCancel: onCancel,
                        onConfirm: onConfirm
                    )
                }
                .keyboardShortcut(.cancelAction)
                if counts.removesNothing {
                    // Every target is blocked: confirming removes and quits nothing, it only
                    // reports why, so the button is not dressed as destructive.
                    Button(confirmLabel) { confirm() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(isRefreshing)
                } else {
                    Button(confirmLabel, role: .destructive) { confirm() }
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .keyboardShortcut(.delete, modifiers: .command)
                        .buttonStyle(.borderedProminent)
                        .tint(Color.wegaDanger)
                        .disabled(isRefreshing)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 18)
            .background(Color.wegaRecessedSurface)
            .overlay(alignment: .top) { Divider().opacity(0.5) }
        }
        .background(Color(NSColor.windowBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.wegaHairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 40, y: 12)
        .frame(width: 480)
    }

    private func copyPath(_ url: URL) -> some View {
        Text(url.path)
            .font(.wega(.footnote, monospaced: true))
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }

    private func confirm() {
        UninstallDialogKeyboardBehavior.perform(.confirm, zapMode: zapMode, onCancel: onCancel, onConfirm: onConfirm)
    }

    var confirmLabel: String {
        UninstallScopeSummary.headline(
            counts: counts, leftovers: selectedLeftovers.count, permanentCleanupCount: zapMode ? brewOptionsTargets.count : 0
        )
    }
}

struct UninstallOption: View {
    let title:       String
    let subtitle:    String
    let command:     String
    let recommended: Bool
    let isSelected:  Bool
    let onSelect:    () -> Void

    var body: some View {
        let semantics = UninstallOptionAccessibilitySemantics(
            title: title,
            isSelected: isSelected
        )
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(isSelected ? Color.wegaHoneyFill : Color(NSColor.controlBackgroundColor))
                        .frame(width: 16, height: 16)
                    if isSelected {
                        Circle().fill(Color.wegaInk).frame(width: 6, height: 6)
                    }
                }
                .overlay(Circle().stroke(isSelected ? Color.wegaHoney : Color.wegaHairline, lineWidth: 1))
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(.wega(.headline))
                        if recommended {
                            Text(tr("zalecane"))
                                .font(.wega(.footnote, weight: .medium, monospaced: true))
                                .foregroundStyle(Color.wegaHoney)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.wegaHoney.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.wegaHoney.opacity(0.25), lineWidth: 1))
                        }
                    }
                    Text(subtitle)
                        .font(.wega(.subheadline))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                    Text("$ \(command)")
                        .font(.wega(.footnote, monospaced: true))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }
                Spacer()
            }
            .padding(14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(semantics.label)
        .accessibilityValue(semantics.value)
        .accessibilityAddTraits(semantics.isSelected ? .isSelected : [])
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color.wegaHoney.opacity(0.06) : Color(NSColor.controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.wegaHoney.opacity(0.32) : Color.wegaHairline, lineWidth: 1))
        )
    }
}
