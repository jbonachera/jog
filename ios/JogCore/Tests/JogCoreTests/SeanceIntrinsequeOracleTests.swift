import Testing
@testable import JogCore

/// Adaptateur D-036 : la FC de fin de répétition est désormais lissée sur 30 s, les goldens portent l'ancienne mesure
/// isolée. On reprend la valeur du golden pour `repetitions[].fcFin`, et seulement ce champ. Le reste de la sortie
/// (classement des minutes, charge…) reste comparé. La nouvelle valeur est vérifiée par les tests d036 de
/// SeanceReglesSpecTests.
private func avecFcFinDesGoldens(_ obtenu: JSONValue, _ attendu: JSONValue?) -> JSONValue {
    guard case var .object(champs) = obtenu, case let .object(sortie)? = attendu,
          case var .array(liste)? = champs["repetitions"], case let .array(listeAttendue)? = sortie["repetitions"]
    else { return obtenu }
    for i in liste.indices where i < listeAttendue.count {
        guard case var .object(rep) = liste[i], case let .object(repAttendue) = listeAttendue[i],
              let fcFin = repAttendue["fcFin"] else { continue }
        rep["fcFin"] = fcFin
        liste[i] = .object(rep)
    }
    champs["repetitions"] = .array(liste)
    return .object(champs)
}

/// Dispatch des cas `seance-intrinseque` : `calculerSeanceIntrinseque(pivot, parametres)`.
private func executerSeanceIntrinseque(_ cas: CasOracle) throws -> JSONValue {
    let args = try cas.arguments()
    switch cas.fn {
    case "calculerSeanceIntrinseque":
        let pivot = try argDecode(try arg(args, 0), ActivitePivot.self)
        let p = try argDecode(try arg(args, 1), ParamsDates.self)
        return avecFcFinDesGoldens(sansDPlusDesGoldens(try JSONValue(encodant: try calculerSeanceIntrinseque(pivot, p))), cas.sortie)
    default:
        throw ErreurHarnais("fonction inconnue dans seance-intrinseque : \(cas.fn)")
    }
}

@Test func oracleSeanceIntrinseque() throws {
    // D-045 : le créneau est filtré
    let differences = rejouer(
        module: "seance-intrinseque", exclus: ["footing avec un pic de FC soutenu de 20 secondes"],
        executer: executerSeanceIntrinseque
    )
    #expect(differences.isEmpty, messageDifferences(differences))
}
