// Barre de puces de filtre par type de séance, au-dessus des semaines de l'accueil (S1 ; FiltreAccueil.swift). Puces
// horizontales : « Toutes », puis les six filtres, en multi-sélection. Un filtre sans séance est grisé et désactivé. Aucun
// calcul ici : les comptes viennent de `CacheAccueil`, la bascule de `ModeleAccueil.basculer`.
import SwiftUI

struct BarreFiltreAccueilView: View {
    /// Les filtres cochés (sélection effective, sans filtre sans séance) ; vide = toutes les séances.
    let selection: Set<ModeleAccueil.FiltreType>
    /// Appelé avec la nouvelle sélection à chaque appui sur une puce.
    let choisir: (Set<ModeleAccueil.FiltreType>) -> Void
    /// Le nombre de cartes par filtre, sur toutes les semaines (indépendant de la sélection).
    let comptes: [ModeleAccueil.FiltreType: Int]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                PuceFiltre(
                    titre: "Toutes", couleur: nil, nombre: nil, active: selection.isEmpty,
                    libelleAccessible: "Toutes les séances"
                ) {
                    choisir([])
                }
                ForEach(ModeleAccueil.FiltreType.allCases, id: \.self) { filtre in
                    let nombre = comptes[filtre, default: 0]
                    PuceFiltre(
                        titre: filtre.libelle, couleur: filtre.zone.couleur, nombre: nombre,
                        active: selection.contains(filtre),
                        libelleAccessible: "\(filtre.libelle), \(ModeleApercu.pluriel(nombre, "séance", "séances"))"
                    ) {
                        choisir(ModeleAccueil.basculer(filtre, dans: selection))
                    }
                    .disabled(nombre == 0 && !selection.contains(filtre))
                }
            }
            .padding(.vertical, 2)
        }
    }
}

/// Une puce de filtre : carré de couleur (sauf « Toutes »), titre, compte. Active : fond encre ; inactive : surface bordée.
private struct PuceFiltre: View {
    let titre: String
    /// La couleur de la zone du type ; nil pour « Toutes ».
    let couleur: Color?
    /// Le nombre de séances ; nil pour « Toutes ».
    let nombre: Int?
    let active: Bool
    /// Ce que VoiceOver lit : le titre et le nombre de séances, sans le compte affiché seul.
    let libelleAccessible: String
    let action: () -> Void

    @Environment(\.isEnabled) private var actif

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let couleur {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(couleur)
                        .frame(width: 9, height: 9)
                }
                Text(titre)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                if let nombre {
                    Text("\(nombre)")
                        .font(.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(active ? .fond : .encre2)
                }
            }
            .foregroundStyle(active ? .fond : .encre)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(active ? .encre : .surface))
            .overlay {
                if !active {
                    Capsule().stroke(.ligne, lineWidth: 1)
                }
            }
            .opacity(actif ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(libelleAccessible)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }
}

#Preview("Barre de filtres") {
    @Previewable @State var selection: Set<ModeleAccueil.FiltreType> = [.st6]
    BarreFiltreAccueilView(
        selection: selection, choisir: { selection = $0 },
        comptes: [.jog: 14, .sortieLongue: 3, .course: 1, .st3: 0, .st6: 4, .st10: 2]
    )
    .padding(16)
}
