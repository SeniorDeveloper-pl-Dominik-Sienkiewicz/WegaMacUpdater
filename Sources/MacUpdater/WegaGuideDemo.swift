import Observation

@MainActor
@Observable
final class WegaGuideDemo {
    enum Step: Int, CaseIterable {
        case welcome, sources, selection, backup, start

        var title: String {
            switch self {
            case .welcome: tr("Poznaj Wegę")
            case .sources: tr("Wszystko w jednym miejscu")
            case .selection: tr("Ty wybierasz")
            case .backup: tr("Powrót do poprzedniej wersji")
            case .start: tr("Zaczynamy")
            }
        }
    }

    private(set) var step: Step
    var showDetails = false
    var selected = false
    var hasBackup = true

    init(step: Step = .welcome) {
        self.step = step
    }

    var queueCount: Int { selected ? 1 : 0 }

    func next() {
        step = Step(rawValue: step.rawValue + 1) ?? step
    }

    func back() {
        step = Step(rawValue: step.rawValue - 1) ?? step
    }
}
