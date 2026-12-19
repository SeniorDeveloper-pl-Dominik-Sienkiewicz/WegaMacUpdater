import SwiftUI
import AppKit
import MacUpdaterCore

// MARK: - Review sheet

/// The Odinstaluj review: the frozen targets in the shared destructive confirmation sheet. Every
/// selected app is listed, hidden by search or by the pill or not, and each can be taken out again.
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
    /// Each target's measured size, by app id; an app without one shows none.
    var sizes: [String: String] = [:]
    /// "zostaje — używa jej też …" for a leftover an app taken out of the review also uses.
    var keptNote: (LeftoverItem) -> String? = { _ in nil }
    /// Takes an app out of the review; `nil` hides the control.
    var onRemove: ((String) -> Void)?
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
        sizes: [String: String] = [:],
        keptNote: @escaping (LeftoverItem) -> String? = { _ in nil },
        onRemove: ((String) -> Void)? = nil,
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
        self.sizes = sizes
        self.keptNote = keptNote
        self.onRemove = onRemove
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

    /// Every target is blocked: confirming removes and quits nothing, it only reports why, so the
    /// button is not dressed as destructive.
    var confirmRole: WegaConfirmationRole { counts.removesNothing ? .standard : .destructive }

    private var blockedLine: String { trf("%@ nie da się usunąć — szczegóły poniżej", "\(blockedCount)") }

    private var explanation: String {
        if hasMixed { return trf("%@ przez brew · %@ do Kosza", "\(brewCount)", "\(trashCount)") }
        if hasNonBrew { return tr("Aplikacje trafią do Kosza") }
        if blockedCount > 0, counts.removesNothing { return blockedLine }
        return tr("Wybierz, co zostawić")
    }

    var body: some View {
        WegaConfirmationSheet(
            title: trp("Odinstalować %@ aplikacji?", totalCount),
            explanation: explanation,
            confirmTitle: confirmLabel,
            role: confirmRole,
            dangerNote: scanIncomplete
                ? tr("Skan aplikacji był niekompletny — lista celów może nie zawierać wszystkich instalacji. Zweryfikuj przed usunięciem.")
                : nil,
            isConfirmEnabled: !isRefreshing && !targets.isEmpty,
            onCancel: {
                UninstallDialogKeyboardBehavior.perform(.cancel, zapMode: zapMode, onCancel: onCancel, onConfirm: onConfirm)
            },
            onConfirm: confirm,
            content: { content }
        )
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if blockedCount > 0, !counts.removesNothing {
                    Text(blockedLine)
                        .font(.wega(.callout))
                        .foregroundStyle(Color.wegaDanger)
                }
                targetRows
                if !brewOptionsTargets.isEmpty { brewOptions }
                if !counts.removesNothing {
                    Text(UninstallScopeSummary.text(counts: counts, leftovers: selectedLeftovers.count, zapMode: zapMode))
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if hasNonBrew {
                    Label {
                        Text(trp("%@ aplikacji nie jest zarządzanych przez Homebrew — trafią do Kosza.", trashCount))
                    } icon: {
                        Image(systemName: "info.circle").foregroundStyle(Color.wegaInfo)
                    }
                    .font(.wega(.callout))
                    .foregroundStyle(.secondary)
                }
                // UX-13: "app + leftovers" for non-brew apps — what the app left in the home folder,
                // presented so the user reviews and consents before it goes to the (recoverable) Trash.
                if UninstallLeftoverPresentation.showsSection(
                    groups: leftoverGroups, catalogUnavailable: leftoverCatalogUnavailable
                ) {
                    Divider()
                    UninstallLeftoverSelection(
                        groups: leftoverGroups,
                        selected: $selectedLeftovers,
                        catalogUnavailable: leftoverCatalogUnavailable,
                        applicationsIncomplete: applicationsIncomplete,
                        measure: measureLeftover,
                        keptNote: keptNote
                    )
                }
                if let note = Self.confirmUnavailableNote(isRefreshing: isRefreshing) {
                    Text(note)
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
        }
        .frame(minHeight: 200, idealHeight: 420, maxHeight: 480)
    }

    private var targetRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Dokładne cele"))
                .font(.wega(.callout, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(targets) { app in
                if app.id != targets.first?.id { Divider().opacity(0.5) }
                targetRow(app)
            }
        }
    }

    private func targetRow(_ app: ApplicationInfo) -> some View {
        HStack(alignment: .top, spacing: 10) {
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
                if let group = leftoverGroups.first(where: { $0.id == app.id }), !group.items.isEmpty {
                    let scope = UninstallFileScope(items: group.items, selection: selectedLeftovers,
                                                   targets: Set(targets.map(\.id)))
                    Text(scope.summary)
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(sizes[app.id] ?? tr("rozmiar nieznany"))
                .font(.wega(.footnote, monospaced: true))
                .foregroundStyle(.secondary)
            if let onRemove {
                Button { onRemove(app.id) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.wega(.body))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(trf("Usuń z wyboru: %@", app.name))
                .help(trf("Usuń z wyboru: %@", app.name))
            }
        }
    }

    private var brewOptions: some View {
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

extension UninstallReviewList {
    /// This review, as it opened, with `ticked` as the leftover selection and `removed` taken out in
    /// order. The view keeps the opened review and replays the removals, so a tick changed since the
    /// sheet opened is kept and `keptNote(for:)` still names every app taken out.
    func replaying(_ removed: [String], ticked: Set<String>) -> UninstallReviewList {
        var review = UninstallReviewList(
            installed: targets, selected: selected, protections: [:], routes: routes, runningStates: runningStates,
            copies: copies, leftoverGroups: leftoverGroups, selectedLeftovers: ticked
        )
        removed.forEach { review.remove($0) }
        return review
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
                        .fill(isSelected ? Color.wegaHoneyFill : Color.wegaCardSurface)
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
                .fill(isSelected ? Color.wegaHoney.opacity(0.06) : Color.wegaCardSurface)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.wegaHoney.opacity(0.32) : Color.wegaHairline, lineWidth: 1))
        )
    }
}
