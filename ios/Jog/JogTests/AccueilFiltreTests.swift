// Tests du filtre par type de séance de l'accueil (S1 ; FiltreAccueil.swift) : mapping d'une séance vers son filtre
// (ST 3′, 6′, 10′ selon la durée des répétitions), filtrage des sections, comptes par filtre et bascule des puces.
// Fixtures construites par code, sans donnée réelle.
import Foundation
import Testing
@testable import JogCore
@testable import Jog

/// Séance de la Vue pour le filtre : seul le type et le format comptent ici.
private func seanceFiltre(_ cle: String, _ type: TypeSeance, format: String? = nil) -> SeanceVue {
    SeanceVue(seance: Seance(
        intrinseque: SeanceIntrinseque(
            cleSource: cle, date: "2026-10-20", debutUtc: 0, nom: nil, marquage: .aucun, duree_min: 58, km: 10,
            fcMoy: nil, allureMoy_skm: nil, minutes: Minutes(easy: 0, mp: 0, subt: 0, hard: 0), charge: 0, mp_min: 0,
            segmentsMp: [], repetitions: [], format: format, recup_s: nil, ef: nil, fcPic: nil, decouplage: nil,
            lignesDroites: false, distanceRef_km: nil, temps_s: nil
        ),
        type: type
    ))
}

/// Carte affichée de la séance `cle`, de type `zone` (le texte n'entre pas dans le filtre).
private func carteFiltre(_ cle: String, zone: Zone = .facile) -> ModeleSeances.Carte {
    ModeleSeances.Carte(
        id: cle, couleurType: zone, titre: cle, quand: "", meta: "", verdict: "", ton: .neutre, jauges: [], estDuJour: false
    )
}

/// Section d'une semaine portant ces cartes, dans l'ordre reçu.
private func sectionFiltre(_ lundi: DateCivile, _ cles: [String]) -> ModeleAccueil.SectionSemaine {
    ModeleAccueil.SectionSemaine(
        id: lundi,
        entete: ModeleSeances.EnTete(
            id: lundi, titre: "Sem. du \(lundi)", kmDuree: "0 km", repartition: [0, 0, 0, 0], resume: "aucune séance"
        ),
        cartes: cles.map { carteFiltre($0) }
    )
}

// Filtre de chaque séance de test, par cleSource.
private let filtresFiltre = ModeleAccueil.filtresParCarte(seancesFiltre)

// Séances de test : une par cas du mapping, dans le même ordre que les cartes des sections ci-dessous.
private let seancesFiltre: [SeanceVue] = [
    seanceFiltre("f1", .footing),
    seanceFiltre("f2", .footingLignesDroites),
    seanceFiltre("sl", .sortieLongue),
    seanceFiltre("co", .course),
    seanceFiltre("st3", .sousSeuil, format: "6×3′"),
    seanceFiltre("st6", .sousSeuil, format: "5×6′"),
    seanceFiltre("st10", .sousSeuil, format: "4×10′"),
    seanceFiltre("st8", .sousSeuil, format: "5×8′"),
    seanceFiltre("pyr", .sousSeuil, format: "10′-8′-6′"),
    seanceFiltre("q", .seanceQualite, format: "6×6′"),
    seanceFiltre("te", .test),
]

/// Deux semaines : la première a un footing, une SL et un ST 6′ ; la seconde un footing, un ST 8′ et une qualité.
private let sectionsFiltre: [ModeleAccueil.SectionSemaine] = [
    sectionFiltre("2026-10-26", ["f1", "sl", "st6"]),
    sectionFiltre("2026-10-19", ["f2", "st8", "q"]),
]

// MARK: - Mapping

@Test func chaqueTypeDeSeanceAUnFiltreOuAucun() {
    let attendus: [String: ModeleAccueil.FiltreType?] = [
        "f1": .jog, "f2": .jog, "sl": .sortieLongue, "co": .course,
        "st3": .st3, "st6": .st6, "st10": .st10,
        "st8": nil, "pyr": nil, "q": nil, "te": nil,
    ]
    for seance in seancesFiltre {
        #expect(ModeleAccueil.FiltreType.de(seance) == attendus[seance.cleSource], "\(seance.cleSource)")
    }
}

@Test func sousSeuilSansFormatNAPasDeFiltre() {
    #expect(ModeleAccueil.FiltreType.de(seanceFiltre("s", .sousSeuil)) == nil)
}

@Test func libellesDansLOrdreDeLaBarre() {
    #expect(ModeleAccueil.FiltreType.allCases.map(\.libelle) == ["Jog", "SL", "Course", "ST 3′", "ST 6′", "ST 10′"])
}

@Test func leFiltreUtiliseLeCaracterePrimeDesFormats() {
    // Le format réel écrit la durée avec le prime U+2032 (′), comme le libellé du filtre.
    #expect(dureeDesRepetitions("5×6′") == "6′")
    #expect(ModeleAccueil.FiltreType.de(seanceFiltre("s", .sousSeuil, format: "5×6′")) == .st6)
}

// MARK: - Filtrage

@Test func selectionVideLaisseLesSectionsInchangees() {
    #expect(ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: []) == sectionsFiltre)
}

@Test func selectionUniqueNeGardeQueLeTypeChoisi() {
    let filtrees = ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: [.jog])
    #expect(filtrees.map { $0.cartes.map(\.id) } == [["f1"], ["f2"]])
}

@Test func selectionMultipleGardeLesDeuxTypes() {
    let filtrees = ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: [.sortieLongue, .st6])
    #expect(filtrees.map { $0.cartes.map(\.id) } == [["sl", "st6"]])
}

@Test func sectionDevenueVideEstRetireeEtSonEnTeteGarde() {
    let filtrees = ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: [.sortieLongue])
    #expect(filtrees.count == 1)
    #expect(filtrees.first?.id == "2026-10-26")
    #expect(filtrees.first?.entete == sectionsFiltre[0].entete)
}

@Test func selectionSansCarteNeLaisseAucuneSection() {
    #expect(ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: [.course]).isEmpty)
}

@Test func seanceSansFiltreDisparaitAvecUneSelection() {
    // La qualité (q) et le ST 8′ (st8) n'ont pas de filtre : ils ne restent que sans sélection.
    let tousLesFiltres = Set(ModeleAccueil.FiltreType.allCases)
    let filtrees = ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: tousLesFiltres)
    #expect(filtrees.map { $0.cartes.map(\.id) } == [["f1", "sl", "st6"], ["f2"]])
}

// MARK: - Comptes

@Test func lesComptesCompteChaqueTypeSurToutesLesSections() {
    let comptes = ModeleAccueil.comptes(sectionsFiltre, filtreParCarte: filtresFiltre)
    #expect(comptes[.jog] == 2)
    #expect(comptes[.sortieLongue] == 1)
    #expect(comptes[.course] == 0)
    #expect(comptes[.st3] == 0)
    #expect(comptes[.st6] == 1)
    #expect(comptes[.st10] == 0)
    #expect(comptes.count == ModeleAccueil.FiltreType.allCases.count)
}

@Test func lesComptesNeDependentPasDeLaSelection() {
    let filtrees = ModeleAccueil.filtrer(sectionsFiltre, filtreParCarte: filtresFiltre, selection: [.jog])
    #expect(ModeleAccueil.comptes(filtrees, filtreParCarte: filtresFiltre)[.sortieLongue] == 0)
    #expect(ModeleAccueil.comptes(sectionsFiltre, filtreParCarte: filtresFiltre)[.sortieLongue] == 1)
}

// MARK: - Bascule

@Test func lesPucesSAjoutentEtSeRetirent() {
    let deux = ModeleAccueil.basculer(.st6, dans: ModeleAccueil.basculer(.jog, dans: []))
    #expect(deux == [.jog, .st6])
    #expect(ModeleAccueil.basculer(.jog, dans: deux) == [.st6])
}

// MARK: - Sélection effective et cas limites

@Test func uneCarteSansSeanceCorrespondanteDisparaitSousFiltre() {
    let fantome = ModeleAccueil.SectionSemaine(
        id: "2026-10-26", entete: sectionsFiltre[0].entete, cartes: [carteFiltre("fantome"), carteFiltre("f1")]
    )
    let filtrees = ModeleAccueil.filtrer([fantome], filtreParCarte: filtresFiltre, selection: [.jog])
    #expect(filtrees.map { $0.cartes.map(\.id) } == [["f1"]])
}

@Test func elaguerRetireLesFiltresSansSeance() {
    let comptes = ModeleAccueil.comptes(sectionsFiltre, filtreParCarte: filtresFiltre)
    #expect(ModeleAccueil.elaguer([.course, .st3], comptes: comptes).isEmpty)
    #expect(ModeleAccueil.elaguer([.jog, .course], comptes: comptes) == [.jog])
    #expect(ModeleAccueil.elaguer([], comptes: comptes).isEmpty)
}

@Test func lesMoisFiltresNeGardentQueLesMoisAvecUneCarte() {
    let septembre = sectionFiltre("2026-09-28", ["f3"])
    let sections = sectionsFiltre + [septembre]
    let filtres = filtresFiltre.merging(["f3": .jog]) { premier, _ in premier }
    let mois = ModeleAccueil.mois(ModeleAccueil.filtrer(sections, filtreParCarte: filtres, selection: [.sortieLongue]))
    #expect(mois.map(\.id) == ["2026-10"])
    let sectionsAffichees = ModeleAccueil.filtrer(sections, filtreParCarte: filtres, selection: [.sortieLongue])
    #expect(mois.allSatisfy { cible in sectionsAffichees.contains { $0.id == cible.cible } })
}
