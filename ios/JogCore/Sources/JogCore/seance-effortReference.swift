// Distance et temps de référence d'une course ou d'un test (07, règle 1 ; D-038). L'échauffement et le retour au calme
// ne comptent pas : sans cela, un test 5 km encadré de 3,6 km de footing devient un 10 km lent.

/// Distance standard (km) et temps (s) d'une course ou d'un test.
struct EffortReference: Equatable {
    let distance_km: Double
    let temps_s: Double
}

/// Effort de référence d'une course ou d'un test (D-038) :
/// 1. portion de course : les tours de travail, quand les tours déclarent un échauffement ou un retour au calme
///    (étapes d'un entraînement structuré) ; sinon toute la séance ;
/// 2. portion à 3 % près d'une distance standard → cette distance, au temps de la portion ;
/// 3. portion plus longue → la plus grande distance standard qu'elle couvre, au temps du passage le plus rapide sur
///    cette distance (échauffement ou retour au calme non déclarés) ;
/// 4. portion plus courte que 5 km → la distance standard la plus proche, au temps de la portion.
/// Nil sans distance mesurée.
func effortDeReference(_ g: GrilleSeance, _ tours: [Tour]) -> EffortReference? {
    guard g.n > 0 else { return nil }
    let (a, b) = portionDeCourse(g, tours)
    let entiere = a == 0 && b == g.n - 1
    // Séance entière : distance finale et durée totale, comme le résumé (04).
    let km = entiere ? g.distance_m[g.n - 1] / 1000 : (distanceFin(g, b) - g.distance_m[a]) / 1000
    let temps = (a...b).reduce(0.0) { $0 + g.dt_s[$1] }
    guard km > 0 else { return nil }

    if case .autre = distanceCourse(km) {
        if let couverte = DISTANCES_STANDARD_KM.last(where: { $0 < km }),
           let meilleur = meilleurPassage(g, a, b, couverte * 1000) {
            return EffortReference(distance_km: couverte, temps_s: meilleur)
        }
        return EffortReference(distance_km: distanceStandardProche(km), temps_s: temps)
    }
    return EffortReference(distance_km: distanceStandardProche(km), temps_s: temps)
}

/// Bornes incluses de la portion de course. Les tours ne la bornent que s'ils déclarent un échauffement ou un retour au
/// calme : un tour automatique ou manuel ne dit pas ce qu'il contient.
private func portionDeCourse(_ g: GrilleSeance, _ tours: [Tour]) -> (Int, Int) {
    let entiere = (0, g.n - 1)
    let encadrement: Set<IntensiteTour> = [.echauffement, .retour]
    guard tours.contains(where: { $0.intensite.map(encadrement.contains) == true }) else { return entiere }
    let travail = tours.filter { !($0.intensite.map(encadrement.contains) ?? false) }
    guard let debut = travail.map(\.iDebut).min(), let fin = travail.map(\.iFin).max() else { return entiere }
    let a = max(0, debut)
    let b = min(g.n - 1, fin)
    return a <= b ? (a, b) : entiere
}

/// Distance cumulée à la fin de l'échantillon i (début du suivant ; la distance finale pour le dernier).
private func distanceFin(_ g: GrilleSeance, _ i: Int) -> Double {
    g.distance_m[min(i + 1, g.n - 1)]
}

/// Temps (s) du passage le plus rapide sur `distance_m` dans les échantillons a...b, ou nil si la portion est plus
/// courte. Fenêtre glissante sur les bornes d'échantillons ; le temps de la fenêtre est ramené à la distance exacte au
/// prorata, la fenêtre dépassant la distance d'au plus un échantillon.
private func meilleurPassage(_ g: GrilleSeance, _ a: Int, _ b: Int, _ distance_m: Double) -> Double? {
    // Bornes k = 0...m : début de l'échantillon a + k, la dernière étant la fin de b.
    var position: [Double] = []
    var temps: [Double] = []
    var t = 0.0
    for i in a...b {
        position.append(g.distance_m[i])
        temps.append(t)
        t += g.dt_s[i]
    }
    position.append(distanceFin(g, b))
    temps.append(t)

    var meilleur: Double?
    var i = 0
    for j in 1..<position.count {
        while i + 1 < j && position[j] - position[i + 1] >= distance_m { i += 1 }
        let parcourue = position[j] - position[i]
        guard parcourue >= distance_m, parcourue > 0 else { continue }
        let duree = (temps[j] - temps[i]) * distance_m / parcourue
        if meilleur.map({ duree < $0 }) ?? true { meilleur = duree }
    }
    return meilleur
}
