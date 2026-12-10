import Testing
@testable import JogCore

// D-045 · Mesures de FC aberrantes ignorées. Tous les flux sont construits ici : aucune donnée réelle.

/// FC de `n` mesures à `base` bpm, avec des plages remplacées par une autre valeur.
private func fcAvec(_ n: Int, base: Float, _ plages: [(Range<Int>, Float)] = []) -> [Float] {
    var fc = [Float](repeating: base, count: n)
    for (plage, valeur) in plages {
        for i in plage { fc[i] = valeur }
    }
    return fc
}

/// Pivot construit par code (source fit), sans altitude : la FC est la seule entrée qui compte ici. La distance suit la
/// vitesse constante `vitesse` (m/s).
private func pivot(t: [Float], fc: [Float]?, vitesse: Float = 3) -> ActivitePivot {
    let flux = Flux(t_s: t, dist_m: t.map { $0 * vitesse }, fc_bpm: fc, alt_m: nil, vitesse_ms: nil)
    let duree = Double(t.last ?? 0)
    return ActivitePivot(
        cleSource: "test:d045", source: .fit, versionAdaptateur: "1.0.0", empreinteBrute: "test",
        debutUtc: 1_700_000_000_000, decalageLocal_min: 0, dateLocale: "2026-12-10",
        duree_s: duree, distance_m: duree * Double(vitesse), nom: "Séance fictive",
        competition: false, sousType: .route, pasFC_s: 1, flux: flux, tours: []
    )
}

/// Pas de 1 s sur [0 ; n[.
private func secondes(_ n: Int) -> [Double] {
    (0..<n).map(Double.init)
}

@Test func d045UnPlateauDe8SecondesAbERejeteEtLaFcLisseeReste() throws {
    // 175 bpm à 1 Hz, avec 8 s à 73 bpm au milieu : le décrochage est rejeté, et la FC lissée reste à 175.
    let fc = fcAvec(300, base: 175, [(140..<148, 73)])
    let r = filtrerFc(fc, secondes(300))
    #expect(r.rejetee_s == 8)
    let filtree = try #require(r.fc)
    #expect((140..<148).allSatisfy { filtree[$0].isNaN })
    #expect(filtree[139] == 175 && filtree[148] == 175)

    let g = try miseEnForme(pivot(t: secondes(300).map(Float.init), fc: fc))
    #expect(g.fcRejetee_s == 8)
    #expect(g.fcLissee_bpm.allSatisfy { abs($0 - 175) < 1e-9 })
}

@Test func d045UnPlateauAPasDe5SecondesEstRejeteUnOuDeuxPoints() {
    // Pas de 5 s : 8 s à 73 bpm tombent sur un échantillon (5 s de poids) ou deux (10 s).
    let t = (0..<60).map { Double($0 * 5) }
    let un = fcAvec(60, base: 175, [(28..<29, 73)])
    let deux = fcAvec(60, base: 175, [(28..<30, 73)])
    #expect(filtrerFc(un, t).rejetee_s == 5)
    #expect(filtrerFc(deux, t).rejetee_s == 10)
    #expect(filtrerFc(deux, t).fc?[29].isNaN == true)
}

@Test func d045UnPlateauDe20SecondesLaisseDesTrousDansLaGrille() throws {
    // 20 s à 73 bpm au milieu de 175 : rejet de bout en bout. Le prolongement de D-013 couvre 10 s ; les 10 s suivants
    // restent NaN dans fc_bpm. La FC lissée reste à 175, car la fenêtre de 30 s garde des mesures retenues.
    let fc = fcAvec(300, base: 175, [(140..<160, 73)])
    let g = try miseEnForme(pivot(t: secondes(300).map(Float.init), fc: fc))
    #expect(g.fcRejetee_s == 20)
    #expect((150..<160).allSatisfy { g.fc_bpm[$0].isNaN })
    #expect(g.fc_bpm[149] == 175 && g.fc_bpm[160] == 175)
    #expect(g.fcLissee_bpm.allSatisfy { abs($0 - 175) < 1e-9 })
}

@Test func d045UneMonteeReguliereDe140A180EnSoixanteSecondesEstConservee() {
    let fc = (0...60).map { 140 + Float(40 * $0) / 60 }
    let r = filtrerFc(fc, secondes(61))
    #expect(r.rejetee_s == 0)
    #expect(r.fc == fc)
}

@Test func d045UneDescenteReguliereDe180A140EnSoixanteSecondesEstConservee() {
    let fc = (0...60).map { 180 - Float(40 * $0) / 60 }
    let r = filtrerFc(fc, secondes(61))
    #expect(r.rejetee_s == 0)
    #expect(r.fc == fc)
}

@Test func d045UneRampeReelleDe20SecondesVers195EstConservee() throws {
    // Après 5 min à 140 : montée de 140 à 195 en 20 s, palier de 40 s à 195, retour à 140 en 20 s. Une vraie accélération,
    // pas un décrochage : rien n'est rejeté, et fcPic (pic soutenu de 15 s, D-019) voit le palier.
    let fc: [Float] = (0..<420).map { (t: Int) -> Float in
        if t < 300 { return 140 }
        if t <= 320 { return 140 + 55 * Float(t - 300) / 20 }
        if t <= 360 { return 195 }
        if t <= 380 { return 195 - 55 * Float(t - 360) / 20 }
        return 140
    }
    let r = filtrerFc(fc, secondes(420))
    #expect(r.rejetee_s == 0)
    #expect(r.fc == fc)

    let s = try calculerSeanceIntrinseque(pivot(t: secondes(420).map(Float.init), fc: fc), parametres)
    #expect(s.fcPic == 195)
}

@Test func d045UnPicIsoleAuDessusDe230OuEnDessousDe35EstRejete() {
    // Hors des bornes de D-045 : rejet sans même regarder la fenêtre.
    let fc = fcAvec(60, base: 150, [(30..<31, 240), (40..<41, 20)])
    let r = filtrerFc(fc, secondes(60))
    #expect(r.rejetee_s == 2)
    #expect(r.fc?[30].isNaN == true && r.fc?[40].isNaN == true)
    #expect(r.fc?[35] == 150)
}

@Test func d045UnPicALaCadenceDe10SecondesEstRejete() {
    // 172 bpm pendant 10 s au milieu de 140 bpm : écart de 32 bpm, supérieur au seuil de 20 bpm quand le MAD est nul.
    let fc = fcAvec(200, base: 140, [(100..<110, 172)])
    let r = filtrerFc(fc, secondes(200))
    #expect(r.rejetee_s == 10)
    #expect((100..<110).allSatisfy { r.fc?[$0].isNaN == true })
    #expect(r.fc?[99] == 140 && r.fc?[110] == 140)
}

@Test func d045LaBrancheMADElargitLeSeuilSurUnBruitFort() {
    // Bruit de ±12 bpm autour de 140 : MAD = 24, donc 3 × 1,4826 × 24 ≈ 107 bpm de seuil, au-dessus de 20 bpm. Un pic à
    // 180 (28 bpm au-dessus de la médiane) est donc conservé ; le seuil fixe de 20 bpm l'aurait rejeté.
    var fc = (0..<61).map { $0 % 2 == 0 ? Float(152) : Float(128) }
    fc[30] = 180
    let r = filtrerFc(fc, secondes(61))
    #expect(r.rejetee_s == 0)
    #expect(r.fc?[30] == 180)
}

@Test func d045LaFrontiereDeTrenteSecondesEstIncluse() {
    // Groupe de 4 mesures à 140 bpm (t = 10…13) et un pic à 200 bpm. À t = 40, le pic est à 30 s du premier point du
    // groupe : la borne est incluse, la fenêtre compte 5 mesures, et le pic est rejeté. À 40,1 s, la fenêtre n'en compte
    // que 4 : rien n'est rejeté.
    let groupe: [Double] = [10, 11, 12, 13]
    let fc: [Float] = [140, 140, 140, 140, 200]
    #expect(filtrerFc(fc, groupe + [40]).rejetee_s == 1)
    #expect(filtrerFc(fc, groupe + [40.1]).rejetee_s == 0)
}

@Test func d045UnTempsIrreguliereAvecPauseNeFaitPasDeFenetreParIndex() {
    // Deux blocs de 20 s séparés d'une pause de 80 s. La fenêtre est en temps : le bloc d'avant ne compte pas pour le
    // pic à 110 s. Le poids de la dernière mesure avant la pause est plafonné à 10 s (D-013).
    let t = (0..<20).map(Double.init) + (100..<120).map(Double.init)
    var fc = fcAvec(40, base: 150)
    fc[10 + 20] = 73  // t = 110
    fc[19] = 240      // t = 19, hors bornes, poids plafonné à 10 s
    let r = filtrerFc(fc, t)
    #expect(r.rejetee_s == 11)
    #expect(r.fc?[30].isNaN == true)
    #expect(r.fc?[19].isNaN == true)
}

@Test func d045LesMesuresNaNNEntrentDansLesFenetresNiDansLeTotal() {
    // NaN en entrée : ni rejet, ni compte dans la fenêtre. Seule la mesure à 73 bpm est rejetée.
    var fc = fcAvec(20, base: 150)
    for i in 5..<8 { fc[i] = .nan }
    fc[10] = 73
    let r = filtrerFc(fc, secondes(20))
    #expect(r.rejetee_s == 1)
    #expect((5..<8).allSatisfy { r.fc?[$0].isNaN == true })
    #expect(r.fc?[10].isNaN == true && r.fc?[11] == 150)
}

@Test func d045UnTableauVideNeRejetteRien() {
    let vide = filtrerFc([], [])
    #expect(vide.fc == [])
    #expect(vide.rejetee_s == 0)
    #expect(filtrerFc(nil, []).fc == nil)
}

@Test func d045UneFcPlusCourteQueLesTempsLaisseDesTrous() {
    // Cinq mesures pour dix échantillons : la sortie garde la longueur des temps, avec NaN après la dernière mesure.
    let r = filtrerFc([150, 150, 150, 150, 150], secondes(10))
    #expect(r.fc?.count == 10)
    #expect(r.fc?[4] == 150 && r.fc?[7].isNaN == true)
    #expect(r.rejetee_s == 0)
}

@Test func d045SansFcDonneNilEtZeroSeconde() throws {
    let t = secondes(100)
    let r = filtrerFc(nil, t)
    #expect(r.fc == nil)
    #expect(r.rejetee_s == 0)

    let g = try miseEnForme(pivot(t: t.map(Float.init), fc: nil))
    #expect(g.fcRejetee_s == 0)
    #expect(g.fcMesuree_bpm.allSatisfy { $0.isNaN })
}

@Test func d045UneFenetreDeMoinsDeCinqMesuresNeRejetteRien() {
    // Une mesure à 30 s d'intervalle : la fenêtre de ±30 s en contient trois, donc moins de cinq.
    let t30 = (0...10).map { Double($0 * 30) }
    let espacee = fcAvec(11, base: 175, [(5..<6, 73)])
    #expect(filtrerFc(espacee, t30).rejetee_s == 0)
    #expect(filtrerFc(espacee, t30).fc == espacee)

    // Quatre échantillons en tout : la fenêtre n'en a jamais cinq.
    let quatre = [175, 73, 175, 175] as [Float]
    #expect(filtrerFc(quatre, [0, 1, 2, 3]).rejetee_s == 0)
    #expect(filtrerFc(quatre, [0, 1, 2, 3]).fc == quatre)
}

@Test func d045FcRejeteeEstLaSommeDesPoidsDesMesuresEcartees() throws {
    // Plateau de 8 s à 73 bpm et un pic à 240 bpm : 9 s rejetées.
    let fc = fcAvec(300, base: 175, [(140..<148, 73), (200..<201, 240)])
    let g = try miseEnForme(pivot(t: secondes(300).map(Float.init), fc: fc))
    #expect(g.fcRejetee_s == 9)
}

@Test func d045LePoidsDUneMesureRejeteeEstPlafonneA10Secondes() {
    // Mesure aberrante à 0 s, suivie d'une pause de 60 s : son poids est plafonné à 10 s (D-013).
    let r = filtrerFc([240, 150, 150], [0, 60, 120])
    #expect(r.rejetee_s == 10)
}

// MARK: - Cas dorés recréés (D-045 : ces créneaux sont filtrés, leurs sorties changent)

@Test func d045LeCasDoreDesPicsDeFcSeFiltre() throws {
    // Entrée exacte du cas « FC bruitée, pics de FC » (seance-miseEnForme.json) : 190 bpm pendant 10 s (indices 30…39)
    // sur un fond de 140. Les 10 s rejetés sont prolongés à partir de la dernière mesure retenue (142 bpm à t = 29).
    let fc: [Float] = [
        137, 137, 143, 141, 140, 139, 140, 138, 140, 141, 139, 138, 142, 140, 138, 139, 139, 140, 139, 143,
        138, 142, 138, 138, 138, 139, 140, 142, 137, 142, 190, 190, 190, 190, 190, 190, 190, 190, 190, 190,
        140, 137, 138, 142, 139, 140, 140, 143, 141, 141, 139, 139, 138, 138, 142, 139, 138, 141, 139, 137,
        141, 143, 140, 142, 141, 143, 138, 140, 141, 142, 143, 142, 141, 143, 143, 140, 142, 137, 140, 139,
        141, 140, 142, 143, 140, 142, 140, 141, 141, 140, 139, 138, 137, 137, 143, 142, 141, 137, 141, 141,
        141, 143, 139, 143, 141, 142, 141, 142, 138, 143, 140, 140, 138, 139, 138, 142, 142, 141, 141, 143,
    ]
    let g = try miseEnForme(pivot(t: secondes(120).map(Float.init), fc: fc, vitesse: 10.0 / 3.0))
    #expect(g.fcRejetee_s == 10)
    #expect((30..<40).allSatisfy { g.fc_bpm[$0] == 142 && g.fcMesuree_bpm[$0] == 142 })
    #expect(g.fc_bpm[40] == 140)
}

@Test func d045LeCasDoreDuPicSoutenuDe20SecondesSeFiltre() throws {
    // Entrée exacte du cas « footing avec un pic de FC soutenu de 20 secondes » (seance-intrinseque.json) : 140 bpm sur
    // 15 min, avec 195 bpm pendant 20 s (indices 600…619). Le pic est rejeté : la FC de pointe redevient 140.
    let fc: [Float] = (0..<900).map { (600..<620).contains($0) ? 195 : 140 }
    let p = ParamsDates(
        hrMax: 188, hrRest: 46, z1: 68, z2: 78, z3: 85, z4: 92, lt2Hr: 172, lt2Pace: 238,
        easyCap: 140, subtHrLo: 160, subtHrHi: 168
    )
    let s = try calculerSeanceIntrinseque(pivot(t: secondes(900).map(Float.init), fc: fc, vitesse: 3.125), p)
    #expect(s.fcPic == 140)
    #expect(abs((s.fcMoy ?? -1) - 140) < 1e-9)
}

// Paramètres de test (même jeu que la séance de référence de D-045).
private let parametres = ParamsDates(
    hrMax: 190, hrRest: 50, z1: 60, z2: 78, z3: 85, z4: 92, lt2Hr: 172, lt2Pace: 240,
    easyCap: 140, subtHrLo: 160, subtHrHi: 168
)
