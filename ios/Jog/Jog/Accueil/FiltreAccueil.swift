// Filtre par type de séance de l'accueil (S1 ; barre de puces au-dessus des semaines). Modèle pur, sans import SwiftUI :
// le mapping d'une séance vers un filtre, le filtrage des sections, les comptes et la bascule d'une puce se testent sans
// interface. Les sections et cartes viennent de `ModeleAccueil` ; les formats de répétitions viennent de JogCore.
import Foundation
import JogCore

extension ModeleAccueil {
    /// Un filtre de la barre : un type de séance, ou une durée de répétitions pour le sous-seuil (ST 3′, 6′ ou 10′).
    /// Les autres séances (qualité, test, autres durées de sous-seuil) n'appartiennent à aucun filtre.
    enum FiltreType: CaseIterable, Hashable {
        case jog, sortieLongue, course, st3, st6, st10

        /// Le texte de la puce et de son étiquette d'accessibilité.
        var libelle: String {
            switch self {
            case .jog: "Jog"
            case .sortieLongue: "SL"
            case .course: "Course"
            case .st3: "ST 3′"
            case .st6: "ST 6′"
            case .st10: "ST 10′"
            }
        }

        /// La couleur de la puce : celle de la zone du type de séance (la même que la barre de la carte).
        var zone: Zone {
            switch self {
            case .jog: .facile
            case .sortieLongue: .marathon
            case .course: .auDessus
            case .st3, .st6, .st10: .sousSeuil
            }
        }

        /// Le filtre d'une séance, nil si elle n'en appartient à aucun. Le sous-seuil se range par durée de répétition
        /// (« 5×8′ » → 8′) ; une pyramide (« 10′-8′-6′ ») ou une autre durée n'entre dans aucun filtre.
        static func de(_ seance: SeanceVue) -> FiltreType? {
            switch seance.type {
            case .footing, .footingLignesDroites: return .jog
            case .sortieLongue: return .sortieLongue
            case .course: return .course
            case .sousSeuil:
                guard let format = seance.format else { return nil }
                switch dureeDesRepetitions(format) {
                case "3′": return .st3
                case "6′": return .st6
                case "10′": return .st10
                default: return nil
                }
            case .seanceQualite, .test: return nil
            }
        }
    }

    /// Le filtre de chaque carte affichable, par `cleSource` (= `id` de la carte). Calculé une fois par Vue, dans
    /// `CacheAccueil` ; une séance sans filtre n'y figure pas. La première séance gagne en cas de doublon.
    static func filtresParCarte(_ seances: [SeanceVue]) -> [String: FiltreType] {
        Dictionary(
            seances.compactMap { seance in FiltreType.de(seance).map { (seance.cleSource, $0) } },
            uniquingKeysWith: { premier, _ in premier }
        )
    }

    /// Les sections à afficher pour une sélection : vide = toutes les sections telles quelles, sinon seules les cartes
    /// dont le filtre (dans `filtreParCarte`) est dans la sélection. Une carte absente du dictionnaire disparaît. Les
    /// sections qui ne gardent aucune carte sont retirées ; leur en-tête de semaine reste inchangé.
    static func filtrer(
        _ sections: [SectionSemaine], filtreParCarte: [String: FiltreType], selection: Set<FiltreType>
    ) -> [SectionSemaine] {
        guard !selection.isEmpty else { return sections }
        return sections.compactMap { section in
            let cartes = section.cartes.filter { carte in
                filtreParCarte[carte.id].map(selection.contains) ?? false
            }
            guard !cartes.isEmpty else { return nil }
            return SectionSemaine(id: section.id, entete: section.entete, cartes: cartes)
        }
    }

    /// Le nombre de cartes par filtre sur toutes les sections (sans tenir compte de la sélection), 0 pour un filtre absent.
    static func comptes(_ sections: [SectionSemaine], filtreParCarte: [String: FiltreType]) -> [FiltreType: Int] {
        var comptes = Dictionary(uniqueKeysWithValues: FiltreType.allCases.map { ($0, 0) })
        for carte in sections.flatMap(\.cartes) {
            if let filtre = filtreParCarte[carte.id] {
                comptes[filtre, default: 0] += 1
            }
        }
        return comptes
    }

    /// La sélection effective : les filtres sans séance sur la période en sont retirés (une sélection devenue vide
    /// redevient « Toutes »).
    static func elaguer(_ selection: Set<FiltreType>, comptes: [FiltreType: Int]) -> Set<FiltreType> {
        selection.filter { comptes[$0, default: 0] > 0 }
    }

    /// La sélection après un appui sur la puce `filtre` : elle s'ajoute ou se retire (multi-sélection).
    static func basculer(_ filtre: FiltreType, dans selection: Set<FiltreType>) -> Set<FiltreType> {
        var nouvelle = selection
        if nouvelle.contains(filtre) {
            nouvelle.remove(filtre)
        } else {
            nouvelle.insert(filtre)
        }
        return nouvelle
    }
}
