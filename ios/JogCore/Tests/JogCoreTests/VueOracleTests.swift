import Testing
@testable import JogCore

/// Format des goldens `vue` : figé à 5 par le moteur TypeScript (D-019). Le moteur Swift produit FORMAT_VUE (7, lot 9) ;
/// la sortie est ramenée à ce format avant comparaison. Les JSON de l'oracle ne changent pas, et le format courant est
/// testé dans RecuperationVueTests.
private let FORMAT_VUE_DES_GOLDENS = 5

private func auFormatDesGoldens(_ valeur: JSONValue) -> JSONValue {
    guard case var .object(champs) = valeur, champs["formatVersion"] != nil else { return valeur }
    champs["formatVersion"] = .number(Double(FORMAT_VUE_DES_GOLDENS))
    return .object(champs)
}

/// Clés de séance apparues après la fabrication des goldens, qui ne les portent pas : `dPlus_m` (lot 5, D-025) et
/// `fcCourse_bpm` (D-038, vérifiée par les tests d038 de SeanceReglesSpecTests) et `fcFinRecup_bpm` (D-041, tests d041).
private let CLES_APRES_GOLDENS: Set<String> = ["dPlus_m", "fcCourse_bpm", "fcFinRecup_bpm"]

/// Adaptateur : la sortie comparée perd les clés de `CLES_APRES_GOLDENS`, et seulement celles-là, partout où une séance
/// est sérialisée (récursivement).
func sansDPlusDesGoldens(_ valeur: JSONValue) -> JSONValue {
    switch valeur {
    case let .object(champs):
        return .object(champs.filter { !CLES_APRES_GOLDENS.contains($0.key) }.mapValues(sansDPlusDesGoldens))
    case let .array(elements):
        return .array(elements.map(sansDPlusDesGoldens))
    default:
        return valeur
    }
}

/// Dispatch des cas `vue` de l'oracle : `calculerVue` et `calculerVueBrute` reçoivent un objet (EntreeVue).
private func executerVue(_ cas: CasOracle) throws -> JSONValue {
    let entree = try argDecode(cas.entree, EntreeVue.self)
    switch cas.fn {
    case "calculerVue":
        return auFormatDesGoldens(sansDPlusDesGoldens(try JSONValue(encodant: try calculerVue(entree))))
    case "calculerVueBrute":
        return auFormatDesGoldens(sansDPlusDesGoldens(try JSONValue(encodant: try calculerVueBrute(entree))))
    default:
        throw ErreurHarnais("fonction inconnue dans vue : \(cas.fn)")
    }
}

@Test func oracleVue() throws {
    let differences = rejouer(module: "vue", executer: executerVue)
    #expect(differences.isEmpty, messageDifferences(differences))
}

/// Répartition des cas de l'oracle vue par fonction (30 calculerVue, 4 calculerVueBrute) : le total est couvert
/// par HarnaisOracle.
@Test func harnaisLitLesCasDeVueParFonction() throws {
    let cas = try chargerCasOracle("vue").cas
    #expect(cas.filter { $0.fn == "calculerVue" }.count == 30)
    #expect(cas.filter { $0.fn == "calculerVueBrute" }.count == 4)
}

/// Le cas « maquette 14 mois » rejoué à part : c'est aussi l'entrée du test de performance.
@Test func oracleVueMaquette14Mois() throws {
    let cas = try chargerCasOracle("vue").cas.first { $0.nom == "maquette 14 mois" }
    let trouve = try #require(cas)
    let sortie = auFormatDesGoldens(sansDPlusDesGoldens(try JSONValue(encodant: try calculerVue(try argDecode(trouve.entree, EntreeVue.self)))))
    let differences = comparer(trouve.sortie ?? .null, sortie)
    #expect(differences.isEmpty, messageDifferences(differences))
}
