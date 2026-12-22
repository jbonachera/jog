import Foundation

/// À allure plus rapide, une FC plus haute est attendue : 1,2 bpm par 10 s/km, mesuré sur deux ans de sorties (D-046).
let HR_PER_PACE = 0.12
/// Écart type de la FC d'un passage à allure égale, mesuré sur les mêmes sorties (D-046).
let PASSAGE_HR_NOISE_BPM = 3.0
let TREND_RECENT_DAYS = 28.0
let TREND_REFERENCE_DAYS = 120.0
let TREND_MIN_PASSAGES = 3

public struct SegmentTrend: Sendable, Equatable {
    public var reference: (pace_skm: Double, hr: Double)
    public var recent: (pace_skm: Double, hr: Double)
    /// Variation de la FC à allure égale ; négative = progrès.
    public var hrChange_bpm: Double
    /// Vrai si la variation dépasse deux fois l'erreur attendue du bruit.
    public var significant: Bool

    public static func == (a: Self, b: Self) -> Bool {
        a.reference == b.reference && a.recent == b.recent && a.hrChange_bpm == b.hrChange_bpm && a.significant == b.significant
    }
}

/// Effort d'un passage selon les répétitions de sa séance. Après la première répétition, la FC reste haute : un passage
/// hors répétition n'y est plus un passage facile.
func passageEffort(_ window: ClosedRange<Double>, repetitions: [ClosedRange<Double>], race: Bool) -> PassageEffort {
    if race { return .hard }
    guard let first = repetitions.map(\.lowerBound).min(), window.upperBound > first else { return .easy }
    let inside = repetitions.filter { $0.overlaps(window) }.reduce(0.0) {
        let r = $1.clamped(to: window)
        return $0 + r.upperBound - r.lowerBound
    }
    return inside >= 0.8 * (window.upperBound - window.lowerBound) ? .hard : .mixed
}

private func usable(_ p: MeasuredPassage) -> Bool { p.hr != nil && !p.stopped && p.effort != .mixed }

/// Variation de la FC, moins celle qu'explique le changement d'allure, quand l'allure passe de `from` à `to` : les deux FC se comparent alors à allure égale.
private func hrChange(from: (pace_skm: Double, hr: Double), to: (pace_skm: Double, hr: Double)) -> Double {
    to.hr - from.hr - HR_PER_PACE * (from.pace_skm - to.pace_skm)
}

private func exceedsNoise(_ change: Double, _ n1: Double, _ n2: Double) -> Bool {
    abs(change) > 2 * PASSAGE_HR_NOISE_BPM * (1 / n1 + 1 / n2).squareRoot()
}

private func meanOf(_ group: [MeasuredPassage]) -> (pace_skm: Double, hr: Double)? {
    guard group.count >= TREND_MIN_PASSAGES else { return nil }
    let n = Double(group.count)
    return (group.reduce(0) { $0 + $1.pace_skm } / n, group.reduce(0) { $0 + ($1.hr ?? 0) } / n)
}

/// Passages comparables au dernier : même effort, FC mesurée, sans arrêt. Du plus ancien au plus récent.
public func comparable(_ passages: [MeasuredPassage]) -> [MeasuredPassage] {
    let usable = passages.filter(usable).sorted { $0.startUtc_ms < $1.startUtc_ms }
    return usable.filter { $0.effort == usable.last?.effort }
}

/// Tendance : les passages des 28 derniers jours face à ceux des 28 à 120 jours d'avant, comptés depuis le dernier passage.
/// nil sous trois passages d'un côté ou de l'autre.
public func segmentTrend(_ passages: [MeasuredPassage]) -> SegmentTrend? {
    let kept = comparable(passages)
    guard let last = kept.last else { return nil }
    func group(_ days: Range<Double>) -> [MeasuredPassage] {
        kept.filter { days.contains((last.startUtc_ms - $0.startUtc_ms) / 86_400_000) }
    }
    let now = group(0..<TREND_RECENT_DAYS), before = group(TREND_RECENT_DAYS..<TREND_REFERENCE_DAYS)
    guard let recent = meanOf(now), let reference = meanOf(before) else { return nil }
    let change = hrChange(from: reference, to: recent)
    return SegmentTrend(
        reference: reference, recent: recent, hrChange_bpm: change,
        significant: exceedsNoise(change, Double(now.count), Double(before.count))
    )
}

/// Écart de FC d'un passage à allure égale, face aux passages comparables des 120 jours d'avant. nil sous trois passages.
public func changeFromHabit(_ passage: MeasuredPassage, among passages: [MeasuredPassage]) -> (bpm: Double, significant: Bool)? {
    guard usable(passage), let hr = passage.hr else { return nil }
    let before = passages.filter {
        let days = (passage.startUtc_ms - $0.startUtc_ms) / 86_400_000
        return usable($0) && $0.effort == passage.effort && days > 0 && days < TREND_REFERENCE_DAYS
    }
    guard let habit = meanOf(before) else { return nil }
    let change = hrChange(from: habit, to: (passage.pace_skm, hr))
    return (change, exceedsNoise(change, 1, Double(before.count)))
}

/// Nuage des passages comparables au dernier, les vingt plus récents, dans la forme de l'historique d'un exercice (D-039).
public func passageHistory(_ passages: [MeasuredPassage], exercise: ExerciceHistorique) -> HistoriqueExercice? {
    let points = comparable(passages).suffix(HISTORIQUE_MAX_SEANCES).compactMap { p in
        p.hr.map {
            PointHistorique(
                cleSource: p.key, date: p.date, allure_skm: p.pace_skm, fc: $0, temperature_c: p.temperature_c, repetitions: [],
                km: 0, allureBrute_skm: nil, temps_s: p.duration_s
            )
        }
    }
    return points.count >= HISTORIQUE_MIN_SEANCES ? HistoriqueExercice(exercice: exercise, points: points) : nil
}
