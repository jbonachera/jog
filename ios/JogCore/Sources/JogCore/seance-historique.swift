// Historique d'un exercice (D-039) : sur l'écran Séance, les séances du même exercice, jusqu'à la séance consultée, en
// nuage allure × FC. Fonction pure sur la Vue : rien n'est mémorisé.
//
// Même exercice :
//   - répétitions (sous-seuil, séance qualité) : même format (« 3×10′ ») ; allure moyenne des répétitions × FC de fin de
//     répétition moyenne (D-040, même valeur que la jauge de l'écran Séance) ;
//   - footing : distance à ±20 % de la séance consultée ; allure ajustée à la pente (GAP, D-029) × FC moyenne ;
//   - course et test : même distance de référence (D-038) ; allure de la portion × FC de la portion.
// La sortie longue n'a pas d'historique. Moins de 3 séances : pas d'historique.

import Foundation

/// Nombre minimal de séances (séance consultée comprise) pour afficher l'historique.
public let HISTORIQUE_MIN_SEANCES = 3
/// Nombre maximal de séances affichées : les plus récentes.
public let HISTORIQUE_MAX_SEANCES = 20
/// Écart relatif de distance admis entre deux footings comparés.
public let HISTORIQUE_ECART_FOOTING = 0.2
/// Température (°C) à partir de laquelle une séance est marquée « chaud ».
public let SEUIL_CHALEUR_C = 25.0

public enum ExerciceHistorique: Sendable, Equatable {
    /// Format des répétitions, tel qu'affiché (« 3×10′ »).
    case repetitions(format: String)
    case footing
    /// Distance de référence de la course, en km.
    case course(distance_km: Double)
    /// Passages sur un segment, ou séances sur piste (D-046) : construits par `passageHistory`, jamais par `historiqueExercice`.
    case segment, track
}

public struct PointHistorique: Sendable, Equatable {
    public var cleSource: String
    public var date: DateCivile
    /// Abscisse du nuage, en s/km : allure des répétitions, GAP du footing, allure de course.
    public var allure_skm: Double
    /// Ordonnée du nuage, en bpm : FC de fin de répétition moyenne (D-040), FC moyenne du footing ou de la course.
    public var fc: Double
    public var temperature_c: Double?
    /// Répétitions (allure, FC de fin), pour le détail.
    public var repetitions: [(allure_skm: Double, fcFin: Double)]
    public var km: Double
    /// Allure brute (durée ÷ distance parcourue), pour le détail d'un footing.
    public var allureBrute_skm: Double?
    /// Temps de la course.
    public var temps_s: Double?

    public var chaud: Bool { (temperature_c ?? -.infinity) >= SEUIL_CHALEUR_C }

    public init(
        cleSource: String, date: DateCivile, allure_skm: Double, fc: Double, temperature_c: Double?,
        repetitions: [(allure_skm: Double, fcFin: Double)], km: Double, allureBrute_skm: Double?, temps_s: Double?
    ) {
        self.cleSource = cleSource
        self.date = date
        self.allure_skm = allure_skm
        self.fc = fc
        self.temperature_c = temperature_c
        self.repetitions = repetitions
        self.km = km
        self.allureBrute_skm = allureBrute_skm
        self.temps_s = temps_s
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.cleSource == b.cleSource && a.allure_skm == b.allure_skm && a.fc == b.fc && a.temperature_c == b.temperature_c
            && a.repetitions.map(\.allure_skm) == b.repetitions.map(\.allure_skm)
            && a.repetitions.map(\.fcFin) == b.repetitions.map(\.fcFin)
    }
}

public struct HistoriqueExercice: Sendable, Equatable {
    public var exercice: ExerciceHistorique
    /// Du plus ancien au plus récent ; le dernier est la séance consultée.
    public var points: [PointHistorique]

    public init(exercice: ExerciceHistorique, points: [PointHistorique]) {
        self.exercice = exercice
        self.points = points
    }
}

/// Historique de l'exercice de la séance `cleSource`, ou nil (type sans historique, mesure manquante, trop peu de séances).
public func historiqueExercice(_ seances: [SeanceVue], cleSource: String) -> HistoriqueExercice? {
    guard let moi = seances.first(where: { $0.cleSource == cleSource }),
          let exercice = exercice(de: moi),
          point(moi, exercice) != nil else { return nil }
    let points = seances
        .filter { $0.debutUtc <= moi.debutUtc && memeExercice($0, exercice, moi) }
        .sorted { $0.debutUtc < $1.debutUtc }
        .compactMap { point($0, exercice) }
        .suffix(HISTORIQUE_MAX_SEANCES)
    guard points.count >= HISTORIQUE_MIN_SEANCES else { return nil }
    return HistoriqueExercice(exercice: exercice, points: Array(points))
}

private func exercice(de s: SeanceVue) -> ExerciceHistorique? {
    switch s.type {
    case .sousSeuil, .seanceQualite: s.format.map { .repetitions(format: $0) }
    case .footing, .footingLignesDroites: s.km > 0 ? .footing : nil
    case .course, .test: s.distanceRef_km.map { .course(distance_km: $0) }
    case .sortieLongue: nil
    }
}

private func memeExercice(_ s: SeanceVue, _ e: ExerciceHistorique, _ moi: SeanceVue) -> Bool {
    switch e {
    case .repetitions(let format):
        return (s.type == .sousSeuil || s.type == .seanceQualite) && s.format == format
    case .footing:
        return (s.type == .footing || s.type == .footingLignesDroites)
            && abs(s.km - moi.km) <= HISTORIQUE_ECART_FOOTING * moi.km
    case .course(let d):
        return (s.type == .course || s.type == .test) && s.distanceRef_km.map { abs($0 - d) < 0.01 } == true
    case .segment, .track:
        return false
    }
}

private func point(_ s: SeanceVue, _ e: ExerciceHistorique) -> PointHistorique? {
    let brute = s.km > 0 && s.duree_min > 0 ? s.duree_min * 60 / s.km : nil
    var p = PointHistorique(
        cleSource: s.cleSource, date: s.date, allure_skm: .nan, fc: .nan, temperature_c: s.temperature_c,
        repetitions: [], km: s.km, allureBrute_skm: brute, temps_s: nil
    )
    switch e {
    case .repetitions:
        let reps = s.repetitions.filter { $0.allure_skm.isFinite && $0.allure_skm > 0 && $0.fcFin.isFinite }
        guard !reps.isEmpty, let fcFin = moyenneDesFinies(reps.map { $0.fcFin }) else { return nil }
        p.repetitions = reps.map { ($0.allure_skm, $0.fcFin) }
        p.allure_skm = reps.reduce(0.0) { $0 + $1.allure_skm } / Double(reps.count)
        p.fc = fcFin
    case .footing:
        guard let allure = s.allureMoy_skm, let fc = s.fcMoy else { return nil }
        p.allure_skm = allure
        p.fc = fc
    case .course(let d):
        guard let temps = s.temps_s, let fc = s.fcCourse_bpm ?? s.fcMoy, d > 0 else { return nil }
        p.allure_skm = temps / d
        p.fc = fc
        p.temps_s = temps
    case .segment, .track:
        return nil
    }
    return p.allure_skm.isFinite && p.fc.isFinite ? p : nil
}
