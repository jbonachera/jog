// Textes et tri des écrans de segments (D-046). Les calculs viennent de JogCore ; ici, seulement la mise en mots.
import Foundation
import JogCore

enum SegmentModel {
    /// Au-delà, un segment sans passage passe dans « Anciens ».
    static let activeDays = 90.0

    struct Trend: Equatable {
        let title: String
        let detail: String
        let tone: Ton
    }

    struct Row: Identifiable {
        let id: String
        let segment: SegmentOverview
        let value: String
        let change: String?
        let tone: Ton
    }

    static func title(_ s: SegmentOverview) -> String { s.name ?? "Segment \(s.id)" }

    static func length(_ metres: Double) -> String { "\(ModeleApercu.nombre(metres / 1000, 1)) km" }

    static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n > 1 ? "s" : "")" }

    static func value(_ p: MeasuredPassage) -> String {
        "\(formatAllure(p.pace_skm)) /km" + (p.hr.map { " · \(ModeleApercu.nombre($0)) bpm" } ?? "")
    }

    static func signed(_ bpm: Double) -> String {
        let v = bpm.rounded()
        return (v > 0 ? "+" : v < 0 ? "−" : "±") + ModeleApercu.nombre(abs(v)) + " bpm"
    }

    static func trend(_ passages: [MeasuredPassage]) -> Trend {
        guard let t = segmentTrend(passages) else {
            return Trend(
                title: "Pas encore de tendance",
                detail: "Il faut 3 passages comparables sur 28 jours, et 3 dans les trois mois d’avant.", tone: .neutre
            )
        }
        func side(_ s: (pace_skm: Double, hr: Double)) -> String { "\(formatAllure(s.pace_skm)) /km à \(ModeleApercu.nombre(s.hr)) bpm" }
        let detail = "\(side(t.reference)) avant, \(side(t.recent)) sur les 28 derniers jours."
        guard t.significant else {
            return Trend(title: "Stable", detail: detail + " L’écart ne dépasse pas la variation normale d’un passage à l’autre.", tone: .neutre)
        }
        let progress = t.hrChange_bpm < 0
        return Trend(
            title: "\(progress ? "En progrès" : "En recul") : \(signed(t.hrChange_bpm)) à allure égale", detail: detail,
            tone: progress ? .bon : .attention
        )
    }

    /// Segments visibles courus par la séance `run`, dans l'ordre de la sortie. Un segment couru deux fois a deux lignes.
    static func rows(_ overview: SegmentsOverview, run: String) -> [Row] {
        overview.segments.filter { !$0.hidden }
            .flatMap { s in s.passages.filter { $0.key == run }.map { (s, $0) } }
            .sorted { $0.1.startUtc_ms < $1.1.startUtc_ms }
            .map { s, p in
                let habit = changeFromHabit(p, among: s.passages)
                return Row(
                    id: "\(s.id)-\(p.startUtc_ms)", segment: s, value: value(p),
                    change: p.stopped ? "avec arrêt" : habit.map { signed($0.bpm) },
                    tone: habit.map { !$0.significant ? .neutre : $0.bpm < 0 ? .bon : .attention } ?? .neutre
                )
            }
    }

    /// L'activité se compte depuis la dernière sortie connue, pas depuis aujourd'hui : une coupure ne vide pas la liste.
    static func groups(_ segments: [SegmentOverview], track: [TrackSession]) -> (active: [SegmentOverview], old: [SegmentOverview], hidden: [SegmentOverview]) {
        let last = (segments.compactMap(\.passages.last?.startUtc_ms) + track.map(\.mean.startUtc_ms)).max() ?? 0
        let visible = segments.filter { !$0.hidden }
        func active(_ s: SegmentOverview) -> Bool { last - (s.passages.last?.startUtc_ms ?? 0) <= activeDays * 86_400_000 }
        return (visible.filter(active), visible.filter { !active($0) }, segments.filter(\.hidden))
    }
}
