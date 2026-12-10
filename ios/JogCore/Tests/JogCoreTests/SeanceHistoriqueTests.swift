import Foundation
import Testing
@testable import JogCore

// D-039 : historique d'un exercice sur l'écran Séance. Séances écrites ici, sélection testée à la frontière publique
// `historiqueExercice` ; température lue par l'adaptateur HealthKit.

private func seance(
    _ cle: String, jour: Int, _ type: TypeSeance, km: Double = 10, duree_min: Double = 60, fcMoy: Double? = 140,
    allure: Double? = 340, format: String? = nil, repetitions: [Repetition] = [], distanceRef: Double? = nil,
    temps: Double? = nil, fcCourse: Double? = nil, temperature: Double? = nil
) -> SeanceVue {
    var i = SeanceIntrinseque(
        cleSource: cle, date: (try? ajouterJours("2026-11-01", jour)) ?? "2026-11-01", debutUtc: Double(jour) * 86_400_000,
        nom: nil, marquage: .aucun, duree_min: duree_min, km: km, fcMoy: fcMoy, allureMoy_skm: allure,
        minutes: Minutes(easy: 0, mp: 0, subt: 0, hard: 0), charge: 0, mp_min: 0, segmentsMp: [], repetitions: repetitions,
        format: format, recup_s: nil, ef: nil, fcPic: nil, decouplage: nil, lignesDroites: type == .footingLignesDroites,
        distanceRef_km: distanceRef, temps_s: temps
    )
    i.fcCourse_bpm = fcCourse
    i.temperature_c = temperature
    return SeanceVue(seance: Seance(intrinseque: i, type: type))
}

private func reps(_ allures: [Double], _ fc: [Double]) -> [Repetition] {
    zip(allures, fc).enumerated().map { Repetition(n: Double($0 + 1), debut_s: 0, duree_s: 600, allure_skm: $1.0, fcFin: $1.1) }
}

@Test func lesRepetitionsSeComparentAuMemeFormatEtJusquALaSeanceConsultee() throws {
    let s = [
        seance("a", jour: 0, .sousSeuil, format: "3×10′", repetitions: reps([280, 278, 276], [160, 163, 166])),
        seance("b", jour: 7, .sousSeuil, format: "4×8′", repetitions: reps([270, 270, 270, 270], [160, 161, 162, 163])),
        seance("c", jour: 14, .seanceQualite, format: "3×10′", repetitions: reps([275, 274, 273], [158, 161, 163])),
        seance("d", jour: 21, .footing),
        seance("e", jour: 28, .sousSeuil, format: "3×10′", repetitions: reps([270, 268, 266], [155, 157, 159])),
        seance("f", jour: 35, .sousSeuil, format: "3×10′", repetitions: reps([268, 267, 266], [154, 156, 158])),
    ]
    let h = try #require(historiqueExercice(s, cleSource: "e"))
    #expect(h.exercice == .repetitions(format: "3×10′"))
    #expect(h.points.map(\.cleSource) == ["a", "c", "e"])
    #expect(h.points[0].allure_skm == 278)
    #expect(h.points[0].fc == 163)  // moyenne des FC de fin (160, 163, 166), D-040
    #expect(h.points[2].repetitions.map(\.fcFin) == [155, 157, 159])
}

@Test func moinsDeTroisSeancesNeDonnentPasDHistorique() {
    let s = [
        seance("a", jour: 0, .sousSeuil, format: "3×10′", repetitions: reps([280], [160])),
        seance("b", jour: 7, .sousSeuil, format: "3×10′", repetitions: reps([278], [159])),
    ]
    #expect(historiqueExercice(s, cleSource: "b") == nil)
}

@Test func lesFootingsSeComparentADistanceVoisineEnGAP() throws {
    let s = [
        seance("a", jour: 0, .footing, km: 8.2, allure: 360, temperature: 28),
        seance("b", jour: 2, .footingLignesDroites, km: 8.5, allure: 355),
        seance("c", jour: 4, .footing, km: 12.5, allure: 350),
        seance("d", jour: 6, .footing, km: 10, duree_min: 58, allure: 345),
        seance("e", jour: 8, .sortieLongue, km: 10),
    ]
    let h = try #require(historiqueExercice(s, cleSource: "d"))
    #expect(h.exercice == .footing)
    #expect(h.points.map(\.cleSource) == ["a", "b", "d"])  // 12,5 km dépasse 10 km + 20 %
    #expect(h.points[2].allure_skm == 345)                // GAP
    #expect(h.points[2].allureBrute_skm == 348)           // 58 min ÷ 10 km
    #expect(h.points[0].chaud)
    #expect(!h.points[1].chaud)
}

@Test func lesCoursesSeComparentALaMemeDistanceAvecLaFCDeLaPortion() throws {
    let s = [
        seance("a", jour: 0, .course, fcMoy: 165, distanceRef: 10, temps: 2680, fcCourse: 172),
        seance("b", jour: 30, .test, fcMoy: 170, distanceRef: 5, temps: 1260),
        seance("c", jour: 60, .test, fcMoy: 171, distanceRef: 10, temps: 2620),
        seance("d", jour: 90, .course, fcMoy: 160, distanceRef: 10, temps: 2490, fcCourse: 171),
    ]
    let h = try #require(historiqueExercice(s, cleSource: "d"))
    #expect(h.exercice == .course(distance_km: 10))
    #expect(h.points.map(\.cleSource) == ["a", "c", "d"])
    #expect(h.points[0].fc == 172)   // portion de référence (D-038)
    #expect(h.points[1].fc == 171)   // à défaut, FC moyenne
    #expect(h.points[2].allure_skm == 249)
}

@Test func laSortieLongueNAPasDHistorique() {
    let s = (0..<4).map { seance("s\($0)", jour: $0 * 7, .sortieLongue, km: 20) }
    #expect(historiqueExercice(s, cleSource: "s3") == nil)
}

@Test func lHistoriqueGardeLesVingtSeancesLesPlusRecentes() throws {
    let s = (0..<25).map { seance("f\($0)", jour: $0, .footing) }
    let h = try #require(historiqueExercice(s, cleSource: "f24"))
    #expect(h.points.count == HISTORIQUE_MAX_SEANCES)
    #expect(h.points.first?.cleSource == "f5")
}

@Test func laTemperatureDeSanteEstLueEnCelsius() throws {
    var c = ConstructeurSeance()
    c.temperature = "68 degF"
    let f = try #require(try adapterSeance(c.brute(), decalageAppareil_min: 120))
    #expect(abs((f.flux.temperature_c ?? 0) - 20) < 1e-9)
    c.temperature = "21.5 degC"
    #expect(try adapterSeance(c.brute(), decalageAppareil_min: 120)?.flux.temperature_c == 21.5)
    c.temperature = nil
    #expect(try adapterSeance(c.brute(), decalageAppareil_min: 120)?.flux.temperature_c == nil)
}

@Test func uneSeanceSansTemperatureSeRelitSansLaCle() throws {
    let s = seance("a", jour: 0, .footing)
    let json = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
    #expect(!json.contains("temperature_c"))
    let chaude = seance("b", jour: 0, .footing, temperature: 27)
    #expect(try JSONDecoder().decode(SeanceVue.self, from: JSONEncoder().encode(chaude)).temperature_c == 27)
}

@Test func laFCDesRepetitionsEstLaMoyenneDesFCDeFinCommeLaJauge() throws {
    let s = [
        seance("a", jour: 0, .sousSeuil, format: "3×10′", repetitions: reps([280, 278, 276], [150, 160, 170])),
        seance("b", jour: 7, .sousSeuil, format: "3×10′", repetitions: reps([275, 274, 273], [158, 161, 164])),
        seance("c", jour: 14, .sousSeuil, format: "3×10′", repetitions: reps([270, 268, 266], [155, 157, 162])),
    ]
    let h = try #require(historiqueExercice(s, cleSource: "c"))
    #expect(h.points[0].fc == 160)  // et non 170, la FC de la dernière répétition
    #expect(h.points[2].fc == moyenneDesFinies(s[2].repetitions.map { $0.fcFin }))
}
