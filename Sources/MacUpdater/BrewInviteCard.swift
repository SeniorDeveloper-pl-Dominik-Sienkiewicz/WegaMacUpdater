import AppKit
import MacUpdaterCore
import SwiftUI

/// Homebrew unlocks the brew formula/cask sources. Its absence is an invitation, not an
/// error: Wega still checks the Mac App Store, Sparkle, the nine vendor feeds and npm, so
/// the app stays fully usable and this card sits above the working UI rather than in front
/// of it. On Apple Silicon it offers a terminal-free flow (Apple Command Line Tools + the
/// signed Homebrew `.pkg` in `Installer.app`); the Terminal command stays available as a
/// collapsible fallback (and primary option on Intel).
struct BrewInviteCard: View {
    @StateObject private var controller: HomebrewInstallController

    private let installCommand = AppEndpoints.shared.homebrewInstallCommand

    @State private var copied = false
    @State private var showsTerminalFallback = false

    init(onInstalled: @escaping @MainActor () -> Void) {
        _controller = StateObject(wrappedValue: HomebrewInstallController(onInstalled: onInstalled))
    }

    var body: some View {
        WegaCallout(
            .info,
            title: tr("Zainstaluj Homebrew, żeby odblokować więcej aktualizacji"),
            message: messageText,
            symbol: "shippingbox.fill"
        ) {
            detailContent
        } actions: {
            actionButtons
        }
        .padding(.horizontal, WegaLayout.listGutter)
        .padding(.top, 8)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshStatus()
        }
        .onDisappear {
            controller.cancelPolling()
        }
    }

    private var messageText: String {
        guard controller.supportsGraphicalInstaller else {
            return tr("Wega działa bez niego — sprawdza Mac App Store, Sparkle, feedy producentów i npm. Homebrew dokłada formuły i caski.")
        }
        switch controller.state {
        case .idle(cltInstalled: false):
            return tr("Wega działa bez niego — sprawdza Mac App Store, Sparkle, feedy producentów i npm. Instalacja w dwóch krokach bez Terminala: najpierw narzędzia Apple, potem podpisany pakiet Homebrew.")
        case .idle(cltInstalled: true):
            return tr("Wega działa bez niego — sprawdza Mac App Store, Sparkle, feedy producentów i npm. Narzędzia Apple są gotowe — możesz zainstalować podpisany pakiet Homebrew bez Terminala.")
        case .installingCLT:
            return tr("Dokończ instalację narzędzi Apple w oknie systemowym. Wega wykryje zakończenie automatycznie.")
        case .fetchingRelease, .downloading, .verifying:
            return tr("Przygotowuję zweryfikowany pakiet instalacyjny Homebrew…")
        case .waitingForInstaller(let version):
            return trf("Dokończ instalację Homebrew %@ w systemowym Instalatorze macOS. Wega wykryje go automatycznie.", version)
        case .installed:
            return tr("Homebrew jest już dostępny.")
        case .failed(let reason):
            return reason
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let statusLine {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(statusLine)
                        .font(.wega(.footnote))
                        .foregroundStyle(.secondary)
                }
            }

            if !controller.supportsGraphicalInstaller || showsTerminalFallback {
                Text(installCommand)
                    .font(.wega(.footnote, monospaced: true))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var statusLine: String? {
        switch controller.state {
        case .installingCLT:
            return tr("Czekam na zakończenie instalacji narzędzi Apple…")
        case .fetchingRelease:
            return tr("Sprawdzam najnowsze wydanie Homebrew na GitHubie…")
        case .downloading(let version):
            return trf("Pobieram Homebrew-%@.pkg…", version)
        case .verifying(let version):
            return trf("Weryfikuję podpis Apple pakietu Homebrew %@…", version)
        case .waitingForInstaller:
            return tr("Czekam na zakończenie pracy systemowego Instalatora…")
        case .idle, .installed, .failed:
            return nil
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if controller.supportsGraphicalInstaller {
            graphicalActions
        } else {
            copyCommandButton
            Button(tr("Sprawdź ponownie")) { controller.refreshStatus() }
        }
    }

    @ViewBuilder
    private var graphicalActions: some View {
        switch controller.state {
        case .idle(cltInstalled: false):
            Button(tr("Zainstaluj narzędzia Apple…")) {
                controller.installCommandLineTools()
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.wegaHoneyFill)
            .foregroundStyle(Color.wegaInk)
            terminalToggleButton
        case .idle(cltInstalled: true):
            Button(tr("Zainstaluj Homebrew…")) {
                Task { await controller.installHomebrew() }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.wegaHoneyFill)
            .foregroundStyle(Color.wegaInk)
            terminalToggleButton
        case .installingCLT, .waitingForInstaller:
            Button(tr("Sprawdź teraz")) { controller.refreshStatus() }
            terminalToggleButton
        case .fetchingRelease, .downloading, .verifying:
            terminalToggleButton
        case .failed:
            Button(tr("Spróbuj ponownie")) {
                Task { await controller.installHomebrew() }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.wegaHoneyFill)
            .foregroundStyle(Color.wegaInk)
            terminalToggleButton
        case .installed:
            EmptyView()
        }

        if showsTerminalFallback {
            copyCommandButton
        }
    }

    private var terminalToggleButton: some View {
        Button(showsTerminalFallback ? tr("Ukryj Terminal") : tr("Wolisz Terminal?")) {
            showsTerminalFallback.toggle()
        }
    }

    private var copyCommandButton: some View {
        Button(copied ? tr("Skopiowano") : tr("Kopiuj polecenie")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(installCommand, forType: .string)
            copied = true
        }
    }
}
