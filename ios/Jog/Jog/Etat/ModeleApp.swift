// Chef d'orchestre de l'app (migration-ios, « Calcul » et « Écran de première ouverture »). Possède le stockage, le
// moteur et la synchronisation ; décide quand synchroniser et recalculer ; traduit les résultats en `EtatApp` via
// `TransitionsApp`. Aucune logique HealthKit ici : elle reste dans `LecteurHealthKit` et `Synchroniseur` (JogCore).
// Synchronisations et recalculs de jour passent par une même file : jamais deux à la fois.
import Foundation
import Observation
import JogCore

/// Préférence « autorisation HealthKit demandée » : sans elle, l'app montre l'écran d'accueil.
private let CLE_AUTORISATION_DEMANDEE = "autorisationDemandee"
/// Préférence « autorisation des derniers types lus demandée » : récupération (sommeil, VFC, respiration), puis pas
/// (D-034). Absente des installations antérieures : la demande est refaite une fois (iOS ne présente que les types
/// nouveaux). Changer la clé à chaque ajout de type.
private let CLE_AUTORISATION_RECUPERATION = "autorisationPasDemandee"

/// Retire les préférences de l'app (D-016, « Supprimer toutes mes données ») : autorisations, « Ignorer » et besoin de sommeil.
func retirerPreferences(_ defaults: UserDefaults) {
    for cle in [CLE_AUTORISATION_DEMANDEE, CLE_AUTORISATION_RECUPERATION, CLE_HRMAX_IGNOREE, CLE_BESOIN_SOMMEIL] {
        defaults.removeObject(forKey: cle)
    }
}

@MainActor
@Observable
final class ModeleApp {
    private(set) var etat: EtatApp = .chargement
    /// Travail long en cours, ou tout juste fini ou échoué (D-030) ; nil hors travail.
    private(set) var travail: Travail?
    /// Vrai pendant un travail long : Paramètres et marquage sont verrouillés (D-031).
    var verrouille: Bool { travail?.enCours == true }
    /// Cartes de séance de l'app (lot 16) : une seule construction par Vue, lue par l'écran Séance et l'accueil.
    let cartes = CacheCartes()
    /// Carte Niveau (lot 17) : niveau VDOT et six qualités, calculés une fois par Vue.
    let niveau = CacheNiveau()
    /// Accueil (lot 18) : volume, récupération, semaines et leurs cartes, calculés une fois par Vue.
    let accueil = CacheAccueil()
    /// Segments et piste (D-046), hors de la Vue : calculés à part, après elle.
    private(set) var segments = SegmentsOverview()
    private(set) var searchingSegments = false

    #if DEBUG
    /// Affiche la maquette à la place des données réelles (Paramètres > Développement). Non persisté.
    var maquetteActive = false {
        didSet { actualiserMaquette() }
    }
    /// Scénario de récupération de la maquette (Paramètres > Développement). Non persisté.
    var scenarioMaquette: ScenarioRecuperation = .normal {
        didSet { actualiserMaquette() }
    }
    private(set) var maquette: Vue?

    private func actualiserMaquette() {
        maquette = maquetteActive ? (try? maquetteAvecRecuperation(scenarioMaquette)) : nil
    }
    #endif

    /// Les services sont absents si le stockage n'a pas pu s'ouvrir (l'app affiche alors une erreur) ou dans un aperçu.
    private let services: Services?
    @ObservationIgnored private var derniereSynchro: String?
    @ObservationIgnored private var tacheJour: Task<Void, Never>?
    /// Dernière tâche de la file : synchronisations et recalculs s'exécutent l'un après l'autre, dans l'ordre.
    @ObservationIgnored private var fileTravail: Task<Void, Never>?
    /// Synchronisation en file ou en cours. Une demande pendant ce temps la relance une fois, à la fin.
    @ObservationIgnored private var synchroTache: Task<Void, Never>?
    @ObservationIgnored private var aRelancer = false
    /// Dernier nombre de séances traitées affiché pendant l'import : la progression ne recule jamais.
    @ObservationIgnored private var progressionRecue = 0
    /// Début de la synchronisation en cours : elle n'apparaît dans l'accessoire qu'au-delà de 1 s (D-030).
    @ObservationIgnored private var debutSynchro = Date()
    @ObservationIgnored private var segmentsTask: Task<Void, Never>?
    @ObservationIgnored private var segmentsOutdated = false
    /// « Réessayer » de l'accessoire après un échec.
    @ObservationIgnored private var relance: (() async -> Void)?

    private struct Services: Sendable {
        let lecteur: LecteurHealthKit
        let moteur: Moteur
        let synchro: Synchroniseur
        let synchroNuits: SynchroniseurNuits
        let segments: SegmentEngine
    }

    init() {
        do {
            let stockage = try Stockage.parDefaut()
            let lecteur = LecteurHealthKit()
            let lireFlux = Synchronisation.lectureFlux(lecteur: lecteur)
            let moteur = Moteur(stockage: stockage, lireFlux: lireFlux)
            let segments = SegmentEngine(storage: stockage, engine: moteur, readFlux: lireFlux)
            let synchro = Synchroniseur(source: lecteur, stockage: stockage, moteur: moteur, segments: segments)
            let synchroNuits = SynchroniseurNuits(source: lecteur, moteur: moteur)
            services = Services(
                lecteur: lecteur, moteur: moteur, synchro: synchro, synchroNuits: synchroNuits, segments: segments
            )
        } catch {
            services = nil
            etat = .erreur(message: "Les données de l’app n’ont pas pu être ouvertes.", vue: nil)
        }
    }

    /// Seam de test : stockage dans `racine`, flux lus par `lireFlux` au lieu de HealthKit.
    init(racine: URL, lireFlux: @escaping Moteur.LectureFlux) {
        let stockage = Stockage(racine: racine)
        let lecteur = LecteurHealthKit()
        let moteur = Moteur(stockage: stockage, lireFlux: lireFlux)
        let segments = SegmentEngine(storage: stockage, engine: moteur, readFlux: lireFlux)
        let synchro = Synchroniseur(source: lecteur, stockage: stockage, moteur: moteur, segments: segments)
        let synchroNuits = SynchroniseurNuits(source: lecteur, moteur: moteur)
        services = Services(
            lecteur: lecteur, moteur: moteur, synchro: synchro, synchroNuits: synchroNuits, segments: segments
        )
    }

    /// Aperçus (Xcode) : pas de stockage ni de HealthKit, l'état est donné tel quel.
    private init(apercu etat: EtatApp) {
        services = nil
        self.etat = etat
    }

    static func apercu(_ etat: EtatApp) -> ModeleApp {
        ModeleApp(apercu: etat)
    }

    private var autorisationDemandee: Bool {
        UserDefaults.standard.bool(forKey: CLE_AUTORISATION_DEMANDEE)
    }

    private var autorisationRecuperationDemandee: Bool {
        UserDefaults.standard.bool(forKey: CLE_AUTORISATION_RECUPERATION)
    }

    // MARK: - Cycle de vie

    /// Au lancement de l'interface : affiche la dernière Vue tout de suite, puis synchronise et recalcule.
    func demarrer() async {
        guard let services else { return }
        let vue = await services.moteur.charger()
        derniereSynchro = vue?.derniereSynchro
        let autorisee = autorisationDemandee
        etat = TransitionsApp.suivant(etat, .lancement(autorisationDemandee: autorisee, vue: vue))
        armerChangementDeJour()
        if autorisee {
            await demanderAutorisationRecuperation()
            await synchroniser()
        }
    }

    /// Armé dès l'init de l'app, avant toute interface : iOS peut relancer l'app en arrière-plan pour une nouvelle séance.
    func armerLivraisonEnArrierePlan() {
        guard autorisationDemandee, let services else { return }
        // Capture forte : le modèle vit toute la durée de l'app.
        Task {
            // L'échec n'a pas de quoi être montré : la synchronisation reste possible à chaque ouverture.
            try? await services.lecteur.activerLivraisonEnArrierePlan {
                await self.synchroniser()
            }
        }
    }

    /// Au retour au premier plan : synchronisation incrémentale et recalcul.
    func auPremierPlan() async {
        guard autorisationDemandee else { return }
        await synchroniser()
    }

    // MARK: - Actions de l'interface

    /// Demande l'accès à HealthKit depuis l'écran d'accueil, puis lance le premier import.
    func autoriserSante() async {
        guard let services else { return }
        do {
            try await services.lecteur.demanderAutorisation()
        } catch {
            etat = TransitionsApp.suivant(etat, .autorisationEchouee(message(pour: error)))
            return
        }
        UserDefaults.standard.set(true, forKey: CLE_AUTORISATION_DEMANDEE)
        UserDefaults.standard.set(true, forKey: CLE_AUTORISATION_RECUPERATION)
        etat = TransitionsApp.suivant(etat, .autorisationAccordee)
        armerLivraisonEnArrierePlan()
        await synchroniser()
    }

    /// Installations déjà autorisées avant la récupération : redemande l'accès, qui ajoute Sommeil, VFC et respiration.
    /// Un échec n'est pas montré et n'arrête pas la synchronisation ; la demande est refaite au lancement suivant.
    private func demanderAutorisationRecuperation() async {
        guard let services, !autorisationRecuperationDemandee else { return }
        do {
            try await services.lecteur.demanderAutorisation()
        } catch {
            return
        }
        UserDefaults.standard.set(true, forKey: CLE_AUTORISATION_RECUPERATION)
    }

    /// « Réessayer » : relance la demande d'autorisation si elle n'a pas abouti, sinon la synchronisation.
    func reessayer() async {
        guard services != nil else { return }
        guard autorisationDemandee else {
            await autoriserSante()
            return
        }
        etat = TransitionsApp.suivant(etat, .reessayer)
        await synchroniser()
    }

    /// Marque la séance « Course » ou « Test » (D-020), ou retire le marquage saisi (nil), puis recalcule la Vue.
    func marquer(cleSource: String, comme marquage: MarquageUtilisateur?) async {
        guard let services else { return }
        do {
            try await services.moteur.marquer(cleSource: cleSource, comme: marquage)
        } catch {
            etat = TransitionsApp.suivant(etat, .echec(message(pour: error)))
            return
        }
        await recalculerJour(titre: "Recalcul · marquage")
    }

    /// « Recharger depuis Santé » (D-033) : oublie la séance calculée, puis la relit et recalcule la Vue.
    func recharger(cleSource: String, titre: String) async {
        guard let services else { return }
        do {
            try await services.moteur.oublier(cleSource: cleSource)
            try await services.segments.forget(cleSource)
        } catch {
            travail = Travail(titre: titre, issue: .echec("Séance non rechargée"))
            return
        }
        await recalculerJour(titre: titre)
    }

    /// Détail de l'écran Séance (D-034) : flux relu dans Santé à la demande ; nil s'il manque.
    func detail(cleSource: String, type: TypeSeance) async -> DetailSeance? {
        try? await services?.moteur.detail(cleSource: cleSource, type: type)
    }

    /// Nomme ou masque un segment (D-046). Un échec d'écriture laisse le segment tel qu'il était.
    func editSegment(id: Int, name: String?, hidden: Bool) async {
        guard let edited = try? await services?.segments.edit(id: id, name: name, hidden: hidden) else { return }
        segments = edited
    }

    /// Met les segments à jour hors de la file : la première relecture des tracés est longue et ne doit verrouiller ni les
    /// Paramètres ni le marquage. Une demande pendant ce temps la relance une fois. Un échec se rattrape à la suivante.
    func updateSegments() {
        guard let services else { return }
        guard segmentsTask == nil else {
            segmentsOutdated = true
            return
        }
        searchingSegments = segments.segments.isEmpty
        segmentsTask = Task {
            repeat {
                segmentsOutdated = false
                if let updated = try? await services.segments.update(), !Task.isCancelled { segments = updated }
            } while segmentsOutdated && !Task.isCancelled
            searchingSegments = false
            segmentsTask = nil
        }
    }

    /// « Réessayer » de l'accessoire (A7) : relance le travail qui a échoué.
    func reessayerTravail() async {
        guard let relance else { return }
        self.relance = nil
        await relance()
    }

    // MARK: - Paramètres et données (06, D-016, D-017)

    /// Les paramètres stockés, avec leur historique, pour la feuille Paramètres.
    func lireParametres() async throws -> Parametres {
        guard let services else { throw ErreurParametres.indisponible }
        return try await services.moteur.lireParametres()
    }

    /// Enregistre l'ensemble des paramètres, puis recalcule. Le calcul se fait hors du fil principal, dans la file.
    /// Si le recalcul échoue, les paramètres précédents sont rétablis et l'erreur est levée.
    func enregistrerParametres(_ nouveaux: Parametres) async throws {
        _ = try await enregistrer { _ in nouveaux }
    }

    /// « Utiliser » (D-019, ADR 0013) : ajoute une modification de FC max, datée de la séance, aux paramètres stockés,
    /// puis recalcule. Le formulaire en cours n'est pas repris. Rend les paramètres enregistrés.
    func utiliserFCMax(_ suggestion: SuggestionHrMax) async throws -> Parametres {
        let instant = Date().formatted(Date.ISO8601FormatStyle())
        return try await enregistrer { base in
            ajouterFCMaxObservee(suggestion, base: base, enregistreLe: instant)
        }
    }

    /// Lit les paramètres stockés DANS la file (et non avant : une autre écriture peut précéder), leur applique
    /// `modifier`, les valide, les enregistre puis recalcule. Si le recalcul échoue, les paramètres lus sont rétablis ;
    /// si ce rétablissement échoue aussi, son erreur est levée à la place de « précédents conservés ». L'avancement du
    /// recalcul est publié pendant qu'il dure, et retombe à nil à la sortie, succès ou échec.
    private func enregistrer(_ modifier: @escaping (Parametres) -> Parametres) async throws -> Parametres {
        guard let services else { throw ErreurParametres.indisponible }
        var issue: Result<Parametres, ErreurParametres> = .failure(.indisponible)
        await enfiler { [self] in
            commencer("Recalcul · réglages")
            do {
                let anciens = try await services.moteur.lireParametres()
                let nouveaux = modifier(anciens)
                let J = services.moteur.jourDeCoupure(maintenant: Date(), fuseau: .current)
                let aujourdhui = services.moteur.jourCourant(maintenant: Date(), fuseau: .current)
                if case let .echec(_, message) = validerParametres(nouveaux, aujourdhui) {
                    throw ErreurParametres.ecriture(message)
                }
                let fcAvant = try? parametresAuJour(anciens, aujourdhui).hrMax
                let fcApres = try? parametresAuJour(nouveaux, aujourdhui).hrMax
                if let fcApres, fcApres != fcAvant { travail?.titre = "Recalcul · FC max \(Int(fcApres))" }
                try await services.moteur.modifierParametres(nouveaux)
                do {
                    let vue = try await services.moteur.recalculer(
                        J: J, derniereSynchro: derniereSynchro,
                        progression: { traitees, total in await self.avancer(traitees, sur: total) }
                    )
                    if case .erreur(let message, _) = etat {
                        etat = .erreur(message: message, vue: vue)
                    } else {
                        recevoir(vue)
                    }
                    issue = .success(nouveaux)
                    terminer()
                } catch {
                    echouer(fcAvant.map { "FC max \(Int($0)) rétablie" } ?? "Réglages précédents rétablis") {
                        _ = try? await self.enregistrer(modifier)
                    }
                    do {
                        try await services.moteur.modifierParametres(anciens)
                    } catch {
                        throw ErreurParametres.ecriture(
                            "les paramètres précédents n’ont pas pu être rétablis (\(error.localizedDescription))"
                        )
                    }
                    throw ErreurParametres.recalcul
                }
            } catch let erreur as ErreurParametres {
                issue = .failure(erreur)
            } catch {
                issue = .failure(.ecriture(error.localizedDescription))
            }
            // Échec avant le recalcul (validation, écriture) : la feuille l'affiche, l'accessoire se retire.
            if travail?.enCours == true { travail = nil }
        }.value
        return try issue.get()
    }

    /// Compteurs de l'état des données (D-017, adapté) : versions, séances importées, écartées, ignorées, synchro. Les
    /// doublons du moteur comptent parmi les ignorées ; ils ne sont pas des séances importées.
    func etatDonnees() async -> EtatDonnees? {
        guard let services else { return nil }
        let stockees = (try? await services.moteur.nombreActivites()) ?? 0
        let doublons = await services.moteur.doublons
        let ecartees = await services.moteur.ecartees.count
        let ignorees = await services.synchro.ignorees.values.map(\.raison)
        let echecs = await services.synchro.echecs.count
        return EtatDonnees(
            reglesVersion: REGLES_VERSION, seancesImportees: max(0, stockees - doublons.count), ecartees: ecartees,
            raisonsIgnorees: ignorees + doublons.map(\.raison), echecs: echecs, derniereSynchro: derniereSynchro
        )
    }

    /// « Supprimer toutes mes données » (D-016) : efface le stockage (paramètres, séances, marquages, ancre, Vue), arrête
    /// la livraison en arrière-plan, oublie les séances écartées en mémoire, retire les préférences de l'app, puis
    /// ramène à l'écran d'accueil. Les données Santé d'Apple ne sont pas touchées. En cas d'échec, la Vue est recalculée
    /// à partir de ce qui reste sur le disque, et l'erreur est levée.
    func supprimerToutesLesDonnees() async throws {
        guard let services else { throw ErreurParametres.indisponible }
        var erreur: Error?
        await enfiler { [self] in
            do {
                segmentsTask?.cancel()
                try await services.segments.clear()
                await segmentsTask?.value
                segments = SegmentsOverview()
                try await services.moteur.supprimerTout()
            } catch {
                erreur = error
                return
            }
            // Un échec d'arrêt n'empêche pas la suppression : sans autorisation, la synchronisation ne réimporte rien.
            try? await services.lecteur.arreterLivraisonEnArrierePlan()
            await services.synchro.reinitialiser()
            retirerPreferences(.standard)
            derniereSynchro = nil
            etat = .premiereOuverture
        }.value
        if let erreur {
            await recalculerJour()
            throw ErreurParametres.suppression(erreur.localizedDescription)
        }
    }

    // MARK: - Synchronisation et recalcul

    /// Une seule synchronisation à la fois, dans la file. Une demande reçue pendant qu'une synchronisation est en file ou
    /// en cours la relance une fois à la fin, et attend cette fin : l'appelant (la livraison en arrière-plan) ne rend
    /// la main à iOS qu'une fois toutes les séances traitées.
    private func synchroniser() async {
        guard let services, autorisationDemandee else { return }
        if let tache = synchroTache {
            aRelancer = true
            await tache.value
            return
        }
        let tache = enfiler { [self] in
            defer { synchroTache = nil }
            repeat {
                // Revérifié dans la file : une suppression survenue entre-temps a retiré l'autorisation.
                guard autorisationDemandee else { return }
                aRelancer = false
                progressionRecue = 0
                debutSynchro = Date()
                do {
                    // Secondaire : son échec ne bloque jamais les séances.
                    _ = try? await services.synchroNuits.synchroniser()
                    let vue = try await services.synchro.synchroniser { traitees, total in
                        await self.progression(traitees, total)
                    }
                    recevoir(vue)
                    terminer()
                } catch {
                    etat = TransitionsApp.suivant(etat, .echec(message(pour: error)))
                    echouer("Synchronisation interrompue") { await self.synchroniser() }
                }
            } while aRelancer
        }
        synchroTache = tache
        await tache.value
    }

    /// Recalcul au changement de jour (ADR 0007) : J change, les données non. Sans synchronisation, mais dans la même file.
    /// Avec un `titre` (marquage, rechargement), le recalcul passe par l'accessoire (D-030).
    private func recalculerJour(titre: String? = nil) async {
        guard autorisationDemandee, services != nil else { return }
        await enfiler { [self] in
            guard let services else { return }
            if let titre { commencer(titre) }
            do {
                let J = services.moteur.jourDeCoupure(maintenant: Date(), fuseau: .current)
                // Sans titre (minuit), pas d'accessoire : aucun passage par le fil principal par séance.
                var progression: @Sendable (Int, Int) async -> Void = { _, _ in }
                if titre != nil { progression = { traitees, total in await self.avancer(traitees, sur: total) } }
                let vue = try await services.moteur.recalculer(
                    J: J, derniereSynchro: derniereSynchro, progression: progression
                )
                terminer()
                // Un bandeau d'erreur déjà affiché reste : seule la Vue dessous est mise à jour.
                if case .erreur(let message, _) = etat {
                    etat = .erreur(message: message, vue: vue)
                } else {
                    recevoir(vue)
                }
            } catch {
                echouer("Historique inchangé") { await self.recalculerJour(titre: titre) }
                // Un état d'erreur déjà affiché n'est pas remplacé par celui-ci.
                if case .erreur = etat { return }
                etat = TransitionsApp.suivant(etat, .echec(message(pour: error)))
            }
        }.value
    }

    /// Ajoute une tâche à la file : elle démarre quand la précédente est finie.
    private func enfiler(_ travail: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let precedent = fileTravail
        let tache = Task { @MainActor in
            await precedent?.value
            await travail()
        }
        fileTravail = tache
        return tache
    }

    /// Tâche qui dort jusqu'à minuit (heure du lieu), recalcule, et se réarme. Remplacée à chaque appel.
    private func armerChangementDeJour() {
        tacheJour?.cancel()
        guard let services else { return }
        let moteur = services.moteur
        tacheJour = Task {
            while !Task.isCancelled {
                let maintenant = Date()
                let prochain = moteur.prochainChangementDeJour(après: maintenant, fuseau: .current)
                try? await Task.sleep(for: .seconds(max(prochain.timeIntervalSince(maintenant), 1)))
                guard !Task.isCancelled else { return }
                await self.recalculerJour()
            }
        }
    }

    /// Progression de la synchronisation : l'écran d'import au premier import, sinon l'accessoire au-delà de 1 s (D-030).
    private func progression(_ traitees: Int, _ total: Int) {
        guard traitees >= progressionRecue else { return }
        progressionRecue = traitees
        etat = TransitionsApp.suivant(etat, .progression(traitees: traitees, total: total))
        if case .importEnCours = etat { return }
        if travail?.enCours != true {
            guard Date().timeIntervalSince(debutSynchro) > 1 else { return }
            commencer("Import")
            travail?.debut = debutSynchro
        }
        avancer(traitees, sur: total)
    }

    // MARK: - Travail long (D-030)

    private func commencer(_ titre: String) {
        travail = Travail(titre: titre)
        relance = nil
    }

    private func avancer(_ traitees: Int, sur total: Int) {
        guard travail?.enCours == true else { return }
        travail?.traitees = traitees
        travail?.total = total
    }

    /// « Historique à jour » pendant 3 s, puis l'accessoire se rétracte.
    private func terminer() {
        guard var fini = travail, fini.enCours else { return }
        fini.issue = .termine
        fini.traitees = fini.total
        travail = fini
        Task {
            try? await Task.sleep(for: .seconds(3))
            if travail == fini { travail = nil }
        }
    }

    /// L'accessoire reste affiché en orange, avec « Réessayer ».
    private func echouer(_ message: String, relance: @escaping () async -> Void) {
        guard travail?.enCours == true else { return }
        travail?.issue = .echec(message)
        self.relance = relance
    }

    private func recevoir(_ vue: Vue) {
        derniereSynchro = vue.derniereSynchro
        etat = TransitionsApp.suivant(etat, .vueCalculee(vue))
        updateSegments()
    }

    private func message(pour erreur: Error) -> String {
        if let erreurLecteur = erreur as? ErreurLecteur {
            switch erreurLecteur {
            case .nonAutorise:
                return "L’accès à Santé n’est pas accordé. Vérifiez : Réglages > Santé > Accès aux données > Jog."
            case .indisponible:
                return erreurLecteur.localizedDescription
            }
        }
        return "La synchronisation a échoué : \(erreur.localizedDescription)"
    }
}
