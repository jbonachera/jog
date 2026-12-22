# Journal des décisions · Jog

> **Note (2026-10-28)** : le stockage décrit ici (IndexedDB, sauvegarde par fichier, messages « navigateur ») est remplacé par des fichiers JSON sur l'appareil (ADR 0014).

Décisions prises sur les questions ouvertes de la spécification. Chaque entrée renvoie aux fichiers où la règle est écrite de façon définitive.

## D-001 · Classement des minutes par intensité

- **Date** : 2026-10-20
- **Question** : Comment classer chaque minute de course dans les 4 catégories d'intensité (Facile, Allure marathon, Sous-seuil, Au-dessus du seuil) ?
- **Décision** : règle mixte.
  - Pendant une répétition détectée, toute sa durée prend une seule catégorie : `r.hr > lt2Hr → hard`, sinon `subt` (`r.hr` = FC de fin de répétition).
  - Hors répétition (échauffement, récupérations, retour au calme, footings, sorties longues, courses), on lit la FC lissée (moyenne glissante sur les 30 s précédentes), échantillon par échantillon :
    - `FC > lt2Hr` → `hard` ;
    - échantillon appartenant à un segment continu ≥ 10 min où `z2 × hrMax ≤ FC ≤ lt2Hr` → `mp` ;
    - reste → `easy`.
- **Options écartées** :
  - FC point par point partout : le retard de la FC en début de répétition retire environ 1 min par répétition, soit −2,4 points de part de sous-seuil sur l'exemple, jusqu'à un tiers des minutes d'un 10×3' ;
  - FC moyenne par tour : la FC moyenne d'une répétition courte passe sous la borne, et le résultat dépend de la façon dont l'athlète déclenche ses tours ;
  - correspondance directe avec les zones de FC max : ignore `lt2Hr` et garde le problème du retard de la FC.
- **Raison** : c'est la seule règle où les minutes de sous-seuil correspondent au temps de répétition, l'unité suivie par la NSA, que suppose la cible de 20–25 %.
- **Impacts** : minutes par intensité, charge de séance, CTL / ATL / TSB (signal Fraîcheur, simulateur), part et minutes de sous-seuil (C2, C3, journal, comparateur), barres de répartition (A3, H1, H2), segments à allure marathon des sorties longues. Paramètres branchés : `lt2Hr`, `hrMax`, `z2`.
- **Fichiers modifiés** : `04-metriques.md`, `06-parametres.md`, `07-donnees.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : la fiabilité de la détection des répétitions, dont tout dépend ; la part de dérive cardiaque de fin de sortie longue comptée à tort en allure marathon ; la pertinence du lissage sur 30 s.

## D-002 · Initialisation du modèle de charge

- **Date** : 2026-10-20
- **Question** : Quelles valeurs donner à la forme de fond (CTL) et à la fatigue (ATL) au premier jour de l'historique ?
- **Décision** : `jour 1` = date de la première activité importée ; `n = min(28, nb de jours d'historique)` ; `CTL₀ = ATL₀ = Σ charge(jour 1 … jour n) ÷ n`, jours de repos inclus (charge 0). La fraîcheur vaut donc 0 au jour 1. Les courbes sont tracées dès le jour 1. Si des activités plus anciennes sont importées, le jour 1 change et toute la série est recalculée.
- **Options écartées** :
  - partir de 0 et masquer 42 jours : au jour 43, la forme de fond vaut encore 39 au lieu d'environ 62, les séries ne se rejoignent qu'au jour 144, et sans masquage on aurait 32 jours d'alerte « Fraîcheur » à tort ;
  - valeurs fixes (38 / 40) : elles ne correspondent à aucun athlète, et la série ne converge qu'au jour 105 ;
  - partir de 0 et masquer 126 jours : le résultat est juste, mais rien ne s'affiche pendant 4 mois.
- **Raison** : c'est la seule option où la fraîcheur est juste dès les premières semaines (entre −7 et +5 sur les 42 premiers jours de l'exemple), sans fausse alerte ni long masquage.
- **Impacts** : CTL, ATL, TSB sur tout le début de l'historique ; A4 Forme et fatigue ; signal 2 Fraîcheur ; simulateur ; comparateur (forme de fond moyenne et maximale). Aucun effet sur les valeurs actuelles de l'exemple (CTL 78,6, TSB −18,3 au 19 oct.).
- **Fichiers modifiés** : `04-metriques.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : le cas d'un historique qui commence par une reprise après coupure, où la moyenne sur 28 jours sous-estime la charge habituelle.

## D-003 · Ratio de progressivité en km

- **Date** : 2026-10-20
- **Question** : Le ratio de progressivité 7 j / 30 j se calcule-t-il en km ou en charge ?
- **Décision** : en km, de façon définitive. `r(d) = Σ km(d−6 … d) ÷ (Σ km(d−29 … d) ÷ 30 × 7)`. Aucun ratio en charge n'est calculé ni affiché.
- **Options écartées** :
  - charge : l'intensité serait comptée deux fois avec la fraîcheur, la fourchette en km ne découlerait plus du ratio, et une course suffit à passer en « à surveiller » ;
  - pire des deux états : deux chiffres pour un seul signal, et l'état ne change que 3 % des jours ;
  - km avec le ratio en charge en information secondaire : un chiffre de plus à expliquer pour une différence rare, et un second indicateur de progressivité.
- **Raison** : l'intensité est déjà portée par le signal Fraîcheur, qui est calculé sur la charge. Un ratio en km reste dans la même unité que la fourchette qu'il justifie. Sur l'exemple, les deux ratios donnent le même état 373 jours sur 385.
- **Impacts** : aucun changement de calcul. Signal 1, C1, journal H2, infobulle H1, comparateur et simulateur restent en km.
- **Fichiers modifiés** : `04-metriques.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : les semaines où l'intensité change fortement à volume égal (ajout d'une séance sous-seuil, semaine de course). Vérifier que la fraîcheur les capte bien.

## D-004 · Coefficient allure ↔ FC

- **Date** : 2026-10-20
- **Question** : Quel coefficient (s/km par bpm) utiliser pour ramener l'allure des répétitions à la FC de référence ?
- **Décision** : nouveau paramètre `paceHrK`, défaut 1,1 s/km par bpm, borné de 0,6 à 3. `allureNorm(r) = r.pace + (r.hr − refHr) × paceHrK`. L'onglet Paramètres affiche à côté une **valeur suggérée**, que l'athlète n'applique qu'en l'enregistrant :
  ```
  fenêtre : 12 semaines terminant à J−1
  vE, hrE = vitesse moyenne (km/h) et FC moyenne des footings
  vR, hrR = vitesse moyenne et FC de fin moyenne des répétitions
  k = (vR − vE) ÷ (hrR − hrE) × 3600 ÷ vR²    # pente linéaire en vitesse, convertie en s/km à l'allure des répétitions
  suggestion = k arrondi à 0,1, ramené dans [0,6 ; 3]
  ```
  Pas de suggestion s'il y a moins de 5 footings ou moins de 3 séances sous-seuil dans la fenêtre, ou si `hrR − hrE < 10` bpm. Le champ affiche alors « pas assez de données pour suggérer une valeur ».
- **Options écartées** :
  - constante fixe 1,1 : le même coefficient pour tous, alors que l'estimation à deux points donne presque le double pour l'athlète d'exemple ;
  - régression automatique sur 12 semaines : R² ≤ 0,007, car les répétitions NSA sont courues à allure stable. La pente reste collée à la borne basse, et la courbe est réécrite chaque jour ;
  - deux points appliqués automatiquement : la courbe est réécrite chaque jour, et le signal 3 bouge sans nouvelle séance sous-seuil.
- **Raison** : le coefficient est propre à l'athlète, mais le calcul ne change que sur une action explicite. Le verdict reste reproductible et explicable.
- **Impacts** : allure normalisée (séances, semaines), tendance P2, note du nuage P3, signal 3 Réponse à l'effort, comparateur (allure à FC réf.). Nouveau champ dans le groupe Seuil des Paramètres.
- **Fichiers modifiés** : `04-metriques.md`, `05-decision-volume.md`, `06-parametres.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : l'écart entre la valeur suggérée et une pente mesurée lors d'un test progressif ; le biais introduit par le mélange FC moyenne (footings) et FC de fin (répétitions) ; la stabilité de la suggestion d'un mois sur l'autre.

## D-005 · Découplage des sorties longues avec allure marathon

- **Date** : 2026-10-20
- **Question** : Comment calculer le découplage d’une sortie longue qui contient des segments à allure marathon ?
- **Décision** : on le calcule sur les portions faciles seulement, pour toutes les sorties longues :
  ```
  portions retenues = échantillons hors segments mp, et hors 5 min qui suivent la fin de chaque segment mp
  si durée retenue < 60 min → séance non utilisable pour le découplage
  sinon : portions retenues mises bout à bout, coupées en deux moitiés de même durée
          découplage = (1 − EF₂ ÷ EF₁) × 100 %
  ```
  Sans segment à allure marathon, la durée retenue est la séance entière. Le signal 6 porte sur la **dernière sortie longue utilisable**. Quand des minutes ont été retirées, sa phrase précise « portions faciles : {retenu} min sur {total} ». En P2, ces sorties sont tracées avec un losange au lieu d'un rond.
- **Options écartées** :
  - exclure ces sorties : sur l'exemple, plus aucune sortie utilisable depuis le 20 sept., et le verdict perd un signal décisif pendant toute une période de travail à allure marathon ;
  - séance entière avec une mention : la 2e moitié, plus rapide et à FC plus haute, fausse le découplage dans un sens imprévisible ;
  - portions faciles, mais signal non décisif pour ces sorties : la règle du verdict changerait selon le type de sortie.
- **Raison** : le signal décisif reste alimenté, et il est toujours mesuré sur un effort stable, sans changer la règle du verdict.
- **Impacts** : découplage par sortie longue, signal 6, tendance P2 (forme des points), comparateur (découplage moyen), entité Séance (minutes retenues).
- **Fichiers modifiés** : `03-composants.md`, `04-metriques.md`, `05-decision-volume.md`, `07-donnees.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : la durée de 5 min de retour de la FC après un segment ; l'écart de découplage entre les sorties avec et sans allure marathon, à volume égal (si les premières sont systématiquement plus hautes, il faudra le dire dans la phrase du signal).

## D-006 · Paramètres datés ou globaux

- **Date** : 2026-10-20
- **Question** : Un changement de paramètre s'applique-t-il à tout l'historique, ou à partir d'une date d'effet ?
- **Décision** : cela dépend de la nature du paramètre.
  - **Datés** (mesures de l'athlète) : `hrMax`, `hrRest`, `z1`…`z4`, `lt2Hr`, `lt2Pace`, `easyCap`, `subtHrLo`, `subtHrHi`. Chaque modification porte une date d'effet, aujourd'hui par défaut, qui peut être passée mais jamais future. Une séance du jour `d` est calculée avec la valeur de la dernière modification dont la date d'effet est ≤ `d`. Avant la première modification, c'est la première valeur enregistrée qui s'applique. Deux modifications à la même date : la dernière enregistrée remplace l'autre.
  - **Globaux** (références de comparaison et constantes du modèle) : `refHr`, `paceHrK`, `ctlDays`, `atlDays`, `subtPctLo`, `subtPctHi`. Une modification s'applique à tout l'historique.
  - Les libellés qui citent un paramètre daté (« FC moyenne ≤ {easyCap} bpm », ligne de seuil de P4…) affichent la valeur en vigueur à la date concernée. Pour un signal, c'est la valeur à J−1.
- **Options écartées** :
  - tout daté : changer la FC de référence crée un saut artificiel dans P2 (2 s/km sur l'exemple, plus que le seuil OK du signal 3), et un `ctlDays` daté rend la forme de fond incohérente ;
  - tout global : relever le plafond réécrit la discipline passée (85 % → 89 % sur sept.–fév. dans l'exemple), et changer `lt2Hr` réécrit la charge passée ;
  - tout daté, sans rétroactivité : les mêmes sauts, et un test passé ne peut pas être reporté à sa date.
- **Raison** : le passé est jugé avec les repères qui étaient vrais à l'époque, et les comparaisons gardent une référence unique.
- **Impacts** : stockage des paramètres (historique des modifications), formulaire Paramètres (champ « à partir du », liste des modifications), recalcul rétrospectif de tout ce qui dépend des paramètres datés, entité Paramètres.
- **Fichiers modifiés** : `04-metriques.md`, `06-parametres.md`, `07-donnees.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : le temps du recalcul complet après une modification rétroactive sur plusieurs années d'historique.

## D-007 · Données insuffisantes

- **Date** : 2026-10-20
- **Question** : À partir de quand un signal a-t-il assez de données, et que devient le verdict quand ce n'est pas le cas ?
- **Décision** :
  - Minimum requis par signal (fenêtres jusqu'à J−1) :

    | Signal | Minimum |
    |---|---|
    | 1 Progressivité | 30 jours d'historique |
    | 2 Fraîcheur | 28 jours d'historique |
    | 3 Réponse à l'effort | 9 séances sous-seuil au total, dont les 3 dernières entre J−21 et J−1 |
    | 4 Hors sous-seuil | 3 séances sous-seuil entre J−21 et J−1 |
    | 5 Footings | 3 footings entre J−14 et J−1 |
    | 6 Découplage | une sortie longue utilisable (D-005) entre J−14 et J−1 |
    | 7 Palier | 2 semaines terminées |

  - Un signal sous son minimum prend l'état **Données insuffisantes** : pastille neutre, valeur « – », phrase qui dit ce qui manque.
  - Verdict :
    ```
    si Progressivité est insuffisante → pas de verdict (« Pas encore de verdict »), ni fourchette ni simulateur
    sinon : on applique la règle habituelle aux seuls signaux qui ont assez de données,
            (ALLÉGER si un décisif est en Alerte, MAINTENIR si un signal est À surveiller ou en Alerte),
            puis, si un signal décisif est insuffisant, AUGMENTER devient MAINTENIR
    ```
- **Options écartées** :
  - neutre et sans effet : sans aucune donnée, le verdict serait « Augmenter » (6 jours au début de l'exemple) ;
  - un signal insuffisant supprime le verdict : 45 jours sans verdict sur l'exemple, et deux semaines sans sortie longue suffisent à le supprimer ;
  - insuffisant compté comme « à surveiller » : la pastille orange présente un manque de données comme un problème, et peu de footings suffirait à bloquer à « Maintenir ».
- **Raison** : on ne conseille jamais d'augmenter sans avoir vu tous les signaux décisifs, et il y a un verdict dès que l'essentiel est disponible.
- **Impacts** : les 7 signaux (état, valeur, phrase), règle et phrases du verdict, fourchette, simulateur, carte A1. Sur l'exemple (414 jours) : 29 jours sans verdict, 33 « Augmenter », 330 « Maintenir », 22 « Alléger ». Aucun changement au 19 oct.
- **Fichiers modifiés** : `03-composants.md`, `05-decision-volume.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : la fenêtre de 21 jours pour les séances sous-seuil, après une coupure ou une période sans sous-seuil ; le nombre de jours où « Maintenir » vient seulement d'un manque de données.

## D-008 · Seuils du verdict fixes et publiés

- **Date** : 2026-10-20
- **Question** : Les seuils du verdict sont-ils réglables dans les Paramètres, ou fixes ?
- **Décision** : les seuils des 7 signaux, les coefficients de la fourchette et les bornes du simulateur sont des **constantes du produit**. Ils sont publiés dans un tableau unique de `05-decision-volume.md` (« Seuils du verdict ») et ne sont pas exposés dans les Paramètres. Une modification passe par une nouvelle entrée de ce journal, après retour d'usage. Le principe 5 de `01-vision.md` est reformulé : les repères de l'athlète sont réglables, les seuils du verdict sont fixes et publiés.
- **Options écartées** :
  - réglables : 11 champs de plus, un verdict qui n'est plus comparable dans le temps, et la possibilité d'ajuster jusqu'à obtenir du vert (tout assoupli d'un cran : « Augmenter » passe de 33 à 85 jours sur l'exemple) ;
  - trois profils prédéfinis : trois tableaux à calibrer sans données réelles, et le profil « souple » a le même effet que des seuils réglables ;
  - percentiles de l'historique de l'athlète : les seuils bougent chaque jour, ce qui va contre la contrainte d'un verdict déterministe et explicable.
- **Raison** : le verdict est le cœur du produit. Ses seuils doivent garder le même sens, et leur calibrage doit être tracé.
- **Impacts** : aucun changement de calcul. Tableau de référence ajouté dans `05`, principe 5 reformulé dans `01`.
- **Fichiers modifiés** : `01-vision.md`, `05-decision-volume.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : la répartition des verdicts. Sur l'exemple, « Maintenir » représente 86 % des jours avec verdict, surtout à cause des footings au-dessus du plafond et des répétitions trop rapides. Si ce chiffre se confirme, il faudra revoir en priorité les seuils des signaux 4 et 5, et le découplage (le seuil le plus sensible).

## D-009 · Bornes des axes calculées sur les données

- **Date** : 2026-10-20
- **Question** : Comment fixer les bornes des axes que la maquette code en dur (nuage allure × FC, tendances, forme de fond, fraîcheur, ratio, part de sous-seuil) ?
- **Décision** :
  ```
  domaine = [min ; max] des valeurs affichées (brutes et lissées)
            ∪ repères du graphique (bandes, lignes d'alerte, zéro)
            ∪ plage minimale du graphique
  élargi de 5 % de l'étendue de chaque côté, puis arrondi au pas de graduation (vers l'extérieur)
  ```
  | Graphique | Pas | Plage minimale |
  |---|---|---|
  | FC de fin (nuage P3) | 2 bpm | 10 bpm, bande `subtHrLo`–`subtHrHi` incluse |
  | Allure (nuage P3, tendance P2) | 5 s/km | 20 s/km |
  | Efficacité en footing (P2) | 0,05 | 0,10 |
  | Découplage (P2) | 1 %, plancher à 0 | 0 à 10 % |
  | Forme de fond et fatigue (A4) | 10 | étendue de 30 |
  | Fraîcheur (A4) | 10 | −30 à +30 |
  | Ratio (C1) | 0,2 | 0,4 à 1,8 |
  | Part de sous-seuil (C3) | 5 % | 0 à 35 % |
- **Options écartées** : bornes fixes, comme dans la maquette : elles coupent les athlètes hors des valeurs de l'exemple (forme de fond > 110, ratio > 1,8 après une coupure, découplage > 10 %).
- **Raison** : les repères restent toujours visibles, aucune valeur n'est coupée, et la plage minimale évite de grossir du bruit.
- **Impacts** : A4, C1, C3, P2, P3.
- **Fichiers modifiés** : `03-composants.md`, `08-systeme-visuel.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : les plages minimales, en particulier celle de l'allure (20 s/km) sur un historique court.

## D-010 · Recalcul sans rechargement

- **Date** : 2026-10-20
- **Question** : Que se passe-t-il après l'enregistrement des paramètres, en production ?
- **Décision** : après un enregistrement valide, toutes les données dérivées sont recalculées en mémoire, à partir de la date d'effet pour un paramètre daté, sur tout l'historique sinon (D-006). La page n'est pas rechargée. On reste sur l'onglet Paramètres, à la même position de défilement. Les sélecteurs locaux sont conservés et l'infobulle est fermée. La zone `role="status"` annonce « Enregistré. Tableau de bord recalculé. » Si le recalcul échoue, les paramètres précédents restent en vigueur, et la zone annonce « Le recalcul a échoué : les paramètres précédents sont conservés. »
- **Options écartées** : recharger la page, comme la maquette : perte de la position et du contexte, et annonce impossible pour les lecteurs d'écran.
- **Raison** : la règle de `06` le demandait déjà ; cette décision en fixe le comportement observable.
- **Impacts** : onglet Paramètres, tous les composants.
- **Fichiers modifiés** : `06-parametres.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : la durée du recalcul complet sur plusieurs années (voir aussi D-006).

## D-011 · Vue tableau des graphiques

> **Remplacée par [D-035](#d-035--graphiques-sans-vue-tableau).**

- **Date** : 2026-10-20
- **Question** : Quelle forme donner à la vue tableau alternative aux graphiques ?
- **Décision** : chaque graphique porte un bouton segmenté **Graphique · Tableau**. « Tableau » remplace le graphique par un tableau des mêmes séries sur la même période, avec une ligne par point (date ou semaine) et une colonne par série, des en-têtes réels et les formats de `08`. Le tableau défile dans son propre conteneur. Le choix n'est pas mémorisé.
- **Options écartées** : un tableau toujours visible sous chaque graphique, qui double la hauteur des onglets (contre le principe « un à deux écrans ») ; le seul `aria-label`, qui ne donne pas les valeurs.
- **Raison** : toutes les valeurs sont accessibles sans alourdir l'affichage par défaut.
- **Impacts** : tous les graphiques (A2, A4, C1, C2, C3, P2, P3, P4, H1).
- **Fichiers modifiés** : `02-navigation.md`, `03-composants.md`, `08-systeme-visuel.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : rien.

## D-012 · Stockage local dans le navigateur

- **Date** : 2026-10-20
- **Question** : Où sont stockés les activités importées, les paramètres et l'historique de leurs modifications, alors que Jog est une application sans serveur, pour un seul athlète ([ADR 0001](../adr/0001-perimetre-deploiement.md)) ?
- **Décision** :
  - Les activités importées (flux et tours compris), les données dérivées, les paramètres et l'historique des modifications datées sont stockés dans **IndexedDB, sur l'appareil**. Ils sont rattachés au seul athlète connecté.
  - Au premier lancement, Jog demande au navigateur un stockage persistant (`navigator.storage.persist()`).
  - L'onglet Paramètres propose **« Exporter mes données »** et **« Importer une sauvegarde »**. Le fichier JSON contient tout ce qui ne peut pas être retéléchargé, c'est-à-dire au minimum les paramètres et l'historique de leurs modifications, et tout ce qui est nécessaire pour restaurer la base (le contenu exact est fixé par l'ADR de stockage).
  - La barre supérieure affiche la date de la dernière synchronisation (inchangé).
  - Le message de validation n° 5 de `06` (« Impossible d'enregistrer dans ce navigateur (stockage bloqué). ») s'applique tel quel.
- **Options écartées** :
  - stockage côté serveur : il demande un serveur à administrer, que l'athlète refuse (ADR 0001) ;
  - stockage local sans sauvegarde : si le navigateur efface ses données, les paramètres datés et leur historique sont perdus, et ils ne peuvent pas être retéléchargés.
- **Raison** : sans serveur, le navigateur est le seul stockage possible. La sauvegarde par fichier protège ce qui ne vient pas de la plateforme.
- **Impacts** : persistance (`02`), stockage des paramètres (`06`), entité Paramètres (`07`), onglet Paramètres (deux actions de plus). Chaque appareil a sa propre base, sans synchronisation entre appareils.
- **Fichiers modifiés** : `02-navigation.md`, `06-parametres.md`, `07-donnees.md`, `README.md`.
- **À valider sur données réelles** : la taille de la base et du fichier de sauvegarde pour plusieurs années de flux ; la tenue du stockage persistant sur le navigateur du téléphone.

## D-013 · FC échantillonnée

- **Date** : 2026-10-21
- **Question** : La spécification parle de « FC battement par battement ». Que fournissent réellement la montre et la ceinture, et comment les calculs traitent-ils un pas de FC variable ?
- **Constat** (export réel de l'athlète, archive Strava, 2026-10-21) : sur 406 fichiers FIT de course, la FC est enregistrée toutes les **5 s** dans 290 fichiers (convertis par Strava depuis Apple Santé) et toutes les **1 s** dans 108 fichiers. Aucun fichier ne contient d'intervalles R-R. Les autres flux (temps, distance, vitesse, altitude) sont à 1 s.
- **Décision** :
  - `01` (principe 2) et `07` disent « FC échantillonnée par la ceinture (1 à 5 s selon l'appareil) ». Aucun calcul n'utilise d'intervalles R-R.
  - Avant tout calcul, la FC est rééchantillonnée à 1 s, sur la grille des autres flux. Chaque valeur mesurée est prolongée jusqu'à la suivante, sur **10 s au plus**. Au-delà, l'échantillon est manquant (NaN) et il est exclu des moyennes et du lissage.
  - La FC de fin d'une répétition ou d'un tour est la dernière valeur mesurée à son dernier échantillon ou avant.
- **Options écartées** :
  - interpolation linéaire : elle invente des valeurs entre deux mesures, et la FC de fin de répétition dépendrait de la mesure suivante, prise pendant la récupération ;
  - garder les deux résolutions sans rééchantillonner : les moyennes pondérées par échantillon donneraient des poids différents selon l'appareil ;
  - exiger une FC à 1 s : 71 % de l'historique réel serait exclu.
- **Raison** : les règles restent calculables à 5 s. Le lissage sur 30 s de D-001 couvre 6 mesures. La FC de fin de répétition a au plus 5 s de retard. Le rééchantillonnage donne le même traitement aux deux pas de FC.
- **Impacts** : classement des minutes (D-001), FC de fin des répétitions (signal 4, nuage P3), EF, découplage (D-005), FC moyenne des footings (signal 5). Aucune règle de seuil ne change.
- **Fichiers modifiés** : `01-vision.md`, `04-metriques.md`, `07-donnees.md`.
- **À valider sur données réelles** : l'écart de FC de fin de répétition entre un fichier à 1 s et le même fichier ramené à 5 s ; la part des minutes `mp` et `hard` qui change entre les deux pas de FC.

## D-014 · Marquage course ou test

- **Date** : 2026-10-21
- **Question** : Comment reconnaître une course ou un test (`07`, règle 1) quand la plateforme ne marque rien ?
- **Constat** (export réel, archive Strava, 2026-10-21) : la colonne « Compétition » est vide pour les 407 courses à pied, et l'athlète confirme n'avoir jamais rien marqué. Les noms par défaut de Strava (« Course à pied le midi »…) contiennent tous le mot « course », et ils couvrent 310 activités. Les courses portent un nom personnalisé (« Semi De Porto Vecchio », « 10k adidas »).
- **Décision** :
  ```
  si la plateforme marque l'activité comme compétition       → course
  sinon si le nom est un nom par défaut de la plateforme      → aucun
  sinon si /\b(test|tt|chrono)\b/i                           → test
  sinon si /(semi|marathon|\d+ ?k\b|10 ?000|corrida|cross|trail|course)/i → course
  sinon                                                       → aucun

  noms par défaut (Strava, fr) = /^Course à pied (le matin|le midi|dans l'après-midi|en soirée|de nuit)$/
  ```
  - Les noms par défaut et les motifs sont des **constantes versionnées**, comme les seuils du verdict (D-008). Chaque adaptateur fournit ses propres noms par défaut, par langue.
  - Le marquage se fait **sur la plateforme** (case « Compétition », ou nom de l'activité), jamais dans Jog. Un renommage à la source est repris à la synchronisation suivante.
- **Options écartées** :
  - détection par l'effort (distance standard, FC moyenne haute, allure stable) : elle confond les courses avec les séances au seuil et les longs continus, et ses seuils n'ont pas de référence pour être calibrés ;
  - case à cocher dans Jog : c'est une saisie manuelle, que `01` (principe 2) et `07` excluent ;
  - motif `\d+ ?km` : sur l'export, il classe en course « Paris / Pantin • 11km endurance », un entraînement.
- **Raison** : la règle de `07` reste « marquage ou nom ». Elle est seulement rendue précise et vérifiable. Sur l'export, elle détecte 8 courses, sans faux positif connu.
- **Impacts** : classification des séances (course et test), records, niveau estimé (P5), exclusion des courses dans les autres types de séance.
- **Fichiers modifiés** : `07-donnees.md`, `09-questions-ouvertes.md`.
- **À valider sur données réelles** : les courses gardées sous leur nom par défaut (non détectées) ; l'absence de tests nommés dans l'export, alors que le niveau estimé repose sur le dernier test 5 km (`04`, Équivalences). Si aucun test ni aucune course de 5 km n'existe, le niveau estimé n'a pas de source.

## D-015 · Arrondi avant comparaison aux seuils

- **Date** : 2026-10-21
- **Question** : Un signal compare-t-il aux seuils la valeur brute, ou la valeur affichée ?
- **Décision** : chaque mesure est **arrondie à sa précision d'affichage**, puis comparée aux seuils de `05`. « à » est inclusif ; `>`, `<`, `≥` et `≤` s'appliquent tels qu'écrits. On arrondit au plus proche, et une valeur à mi-chemin s'éloigne de zéro. Précisions : ratio 0,01 ; fraîcheur 1 ; réponse à l'effort 1 s/km ; hors sous-seuil et palier entiers ; footings 1 % ; découplage 0,1 % ; écart du palier 0,1 point de %. Le tableau de référence est dans `05`, « Seuils du verdict ».
- **Options écartées** : comparer les valeurs brutes. Une progressivité de 1,3004 s'afficherait « 1,30 » avec l'état « À surveiller », alors que `05` place 1,3 dans la bande OK. Ce serait contraire au principe 4 de `01`, « Toujours expliquer ».
- **Raison** : ce que l'athlète lit est exactement ce qui a été jugé. Les tests de bornes portent sur des valeurs affichables.
- **Impacts** : les 7 signaux, le verdict, les pastilles du simulateur, les tests de bornes (`05`, critères d'acceptation). Aucun seuil ne change.
- **Fichiers modifiés** : `05-decision-volume.md`.
- **À valider sur données réelles** : rien.

## D-019 · FC max observée

- **Date** : 2026-10-22
- **Question** : Quand l'historique montre une FC plus haute que `hrMax`, Jog doit-il le dire, et changer le réglage ?
- **Décision** : Jog **propose**, l'athlète **décide**.
  - Pic d'une séance : la plus haute FC tenue au moins 15 s d'affilée, hors des 5 premières minutes.
  - Séances examinées : de J−365 à J−1, et pas avant la date d'effet de la dernière modification de `hrMax`.
  - Proposition si le plus haut pic, arrondi au bpm, est ≥ `hrMax` en vigueur à J−1 + 3 bpm. À égalité, la séance la plus récente.
  - Encart dans Paramètres, groupe « Données », sous l'import :
    - titre « FC max observée » ;
    - phrase « {bpm} bpm tenus 15 s le {date} (« {nom} », {km} km), au-dessus de votre réglage de {hrMax} bpm. » ; sans nom : « ({km} km) » ;
    - si l'écart dépasse 15 bpm, phrase ajoutée : « Écart important : vérifiez qu’il ne s’agit pas d’un artefact du capteur. » ;
    - boutons « Utiliser {bpm} bpm à partir du {date} » et « Ignorer ».
  - « Utiliser » enregistre une modification datée de `hrMax` à la date de la séance (D-006), avec le recalcul et l'annonce de D-010. « Ignorer » masque cette proposition sur cet appareil ; un autre pic la remplace.
- **Options écartées** : mise à jour automatique (contraire au principe 5 de `01`) ; maximum brut (pointes de capteur).
- **Raison** : un pic soutenu est une borne basse fiable de la FC max ; l'athlète reste maître de ses repères et peut écarter un artefact.
- **Impacts** : séance ②a (`fcPic`), Vue (`suggestionHrMax`), onglet Paramètres. Architecture : ADR 0013.
- **Fichiers modifiés** : `06-parametres.md`.
- **À valider sur données réelles** : le pic retenu sur l'export et la séance citée.

## D-022 · Les séances du jour comptent aussitôt

- **Date** : 2026-10-28
- **Question** : Une séance enregistrée aujourd'hui doit-elle attendre minuit pour entrer dans la Vue ?
- **Décision** : non. Les séances du jour **comptent immédiatement**, partout (Vue, listes, tous les calculs). Les calculs s'arrêtent à **J inclus** au lieu de J−1. Le cœur du moteur garde sa règle (« il calcule jusqu'à la veille de sa coupure ») ; l'app lui passe le **lendemain** de J comme coupure. Les notations `J−1`, `J−n…J−1` de `04`, `05` et `06` désignent donc, pour l'app, aujourd'hui et les jours qui le précèdent.
- **Options écartées** : attendre minuit (la séance du matin reste invisible toute la journée).
- **Raison** : l'athlète veut voir sa séance juste après l'avoir courue.
- **Impacts** : `jourDeCoupure` (moteur, synchro, recalcul de l'app) ; surtitre de l'Aperçu (« données jusqu'au … ») ; « 7 derniers jours » et fenêtres 7/30 jours qui se terminent aujourd'hui ; semaine en cours = celle qui contient aujourd'hui. Une journée en cours est moins complète qu'une journée terminée : ses km et sa charge peuvent encore croître. Les autres règles ne changent pas.
- **Fichiers modifiés** : `04-metriques.md`.
- **À valider sur données réelles** : le ratio et la fraîcheur lus en cours de journée.

## D-023 · Récupération nocturne

- **Date** : 2026-10-29
- **Question** : Jog doit-il lire ce que l'Apple Watch mesure pendant le sommeil, et comment le faire entrer dans la décision volume ?
- **Décision** : oui. Jog lit la nuit, compare chaque valeur à **la norme de l'athlète**, et n'en tire **aucun score**.
  - **Données** (Santé) : VFC (SDNN), FC et fréquence respiratoire pendant le sommeil ; phases du sommeil (léger, profond, paradoxal, éveillé). Une nuit sans montre est **ignorée, jamais comptée à zéro**.
  - **Nuit** : les échantillons de sommeil d'une même source, séparés de 60 min au plus, forment une session. La session est datée du jour civil de son réveil. Pour chaque date, on garde la session la plus longue, si elle compte au moins 3 h endormi : les siestes sont ignorées. Quand plusieurs sources se recouvrent, on garde celle qui donne des phases (l'Apple Watch). Les échantillons « au lit » sont ignorés.
  - **VFC de la nuit** : exp(moyenne des ln(SDNN)) des mesures prises pendant la session. **FC de repos de la nuit** : FC moyenne pendant la session, et non la « FC au repos » du jour donnée par Santé.
  - **Moyenne 7 nuits** : la nuit du jour et les 6 précédentes, s'il y a au moins **4 nuits mesurées** (moyenne des ln pour la VFC).
  - **Norme** : les **60 nuits** qui précèdent ces 7 nuits, s'il y a au moins **21 nuits mesurées** ; sinon, « Norme en cours de calcul ». Bande = moyenne ± **0,95 écart-type** (écart-type de population ; en logarithme pour la VFC).
  - **État**, comparé sur les valeurs arrondies (D-015 : VFC à 1 ms, FC à 1 bpm) :
    - **Dans ta norme** : VFC sur 7 nuits ≥ bas de sa bande ;
    - **Sous ta norme** : VFC sur 7 nuits < bas de sa bande, FC de repos sur 7 nuits ≤ haut de sa bande ;
    - **Récupération basse** : VFC sur 7 nuits < bas de sa bande **et** FC de repos sur 7 nuits > haut de sa bande.
  - **Figé au réveil** : l'état ne dépend que des nuits terminées ; il ne change plus avant la nuit suivante.
  - **Sommeil** : c'est un contexte, pas une entrée de l'état. Le repère est le besoin de sommeil, réglable, 7 h 30 par défaut.
  - **8ᵉ signal « Récupération »** de la décision volume, **non décisif** : il peut faire passer Augmenter à Maintenir, jamais déclencher Alléger seul.
- **Seuils publiés** (constantes du produit, comme D-008) :

  | Constante | Valeur |
  |---|---|
  | Fenêtre courte / minimum mesuré | 7 nuits / 4 nuits |
  | Norme / minimum mesuré | 60 nuits précédant la fenêtre / 21 nuits |
  | Largeur de la bande | ± 0,95 écart-type |
  | Nuit retenue | ≥ 3 h endormi ; sessions séparées au-delà de 60 min |
  | Nuit basse (phrase seulement) | VFC de la nuit < 0,9 × bas de la bande |
  | Sommeil, à surveiller | moyenne 7 nuits ≥ 45 min sous le besoin |
  | Régularité du coucher, à surveiller | écart-type de l'heure d'endormissement > 45 min |
  | Écart hebdomadaire de la VFC, marqué | < −8 % de la norme |
  | Besoin de sommeil | 7 h 30 par défaut, de 4 h à 12 h, au pas de 15 min |

- **Options écartées** :
  - score de récupération de 0 à 100 % (Athlytic, Whoop) : opaque, contraire au principe 4 ;
  - score composite et anneaux (Bevel) ;
  - RMSSD : Santé ne le fournit pas ;
  - « FC au repos » quotidienne de Santé : elle mêle la journée ;
  - sommeil dans l'état : une mauvaise nuit isolée ne dit rien de la charge ;
  - signal décisif : la VFC bouge avec la chaleur, l'alcool, la maladie, pas seulement avec l'entraînement.
- **Raison** : la tendance de la VFC et de la FC nocturnes, face à une norme personnelle, est le repère le plus documenté de l'absorption de la charge (statut VFC de Garmin, HRV4Training). La garder secondaire respecte « le réalisé d'abord ».
- **Impacts** :
  - `01` (principe 2, non-objectifs) ;
  - onglet Aperçu renommé **Aujourd'hui** ; Forme et fatigue passe dans Charge › Entraînement ;
  - Charge scindé en Entraînement · Récupération ;
  - 8ᵉ signal (`05`) ;
  - autorisations HealthKit ;
  - Paramètres (besoin de sommeil).
- **Fichiers modifiés** : `01-vision.md`, `02-navigation.md`, `03-composants.md`, `04-metriques.md`, `05-decision-volume.md`, `06-parametres.md`, `07-donnees.md`.
- **À valider sur données réelles** :
  - le nombre de mesures de VFC par nuit (souvent 1 à 5) ;
  - la part de nuits sans VFC ;
  - les sources tierces de sommeil (AutoSleep, Pillow) qui doublent la Watch ;
  - les nuits coupées en deux sessions ;
  - la largeur réelle de la bande (0,95 σ) ;
  - la répartition des états sur 6 mois.

## D-024 · Accueil unique et deux onglets

- **Date** : 2026-10-30
- **Question** : La navigation empile des niveaux (onglet Charge, puis sélecteur Entraînement · Récupération) et chaque onglet demande trop de défilement. Comment restructurer sans perdre d'information ?
- **Décision** :
  - **Deux onglets** : **Aujourd'hui** et **Progrès**. Les Paramètres passent en bouton dans la barre de titre.
  - **Aujourd'hui fusionne l'ancien Aujourd'hui et l'Historique**. De haut en bas, dans un ordre fixe : Niveau (N1), Récupération (A5), Volume (A2), puis toutes les séances, de la plus récente à la plus ancienne, groupées par semaine (S1). Descendre, c'est remonter le temps.
  - **L'onglet Charge disparaît**, ainsi que le sélecteur Entraînement · Récupération. Ses graphiques deviennent des **écrans de détail**, ouverts depuis le bloc qui les cite : Récupération → R1 à R7 ; pastille du verdict → Décision (A1, signaux, simulateur) → graphique de chaque signal (C1, A4, C2-C3, P2).
  - **Saisons (H1)** passe dans Progrès. Le **journal hebdomadaire (H2)** est remplacé par les en-têtes de semaine de S1. Les compteurs A2 historiques et la liste « 7 derniers jours » (A3) sont supprimés.
  - **Une métrique s'affiche une fois en résumé, une fois en détail.** Les sélecteurs segmentés ne servent qu'aux fenêtres de temps d'un graphique, jamais à changer de contenu.
  - **Retraits** : monotonie et contrainte de Foster (élevées par construction en NSA, sans action possible) ; charge hebdomadaire brute ; colonnes ratio, footings, monotonie, contrainte et charge du journal.
- **Options écartées** :
  - feu « séance intense aujourd'hui ? » en tête d'accueil : la place est réservée aux séances déjà faites ;
  - radar des 8 signaux de la décision : redondant avec la Décision, illisible en valeurs ;
  - trajectoire fraîcheur × VFC en accueil : trop abstraite ;
  - bande de 4 semaines charge et nuits : riche, mais n'explique ni le niveau ni le verdict.
- **Raison** : chaque écran répond à une question. Le défilement prend un sens (le passé), au lieu de servir à atteindre un autre sujet.
- **Impacts** : `01` (questions), `02` (navigation), `03` (composants A, H, Charge), maquette `maquette/accueil.html`.
- **Fichiers modifiés** : `01-vision.md`, `02-navigation.md`, `03-composants.md`.

## D-025 · Carte de séance par type et normes par type

- **Date** : 2026-10-30
- **Question** : Comment analyser chaque séance sans écran supplémentaire, alors qu'on ne regarde pas la même chose sur un footing, un seuil, une sortie longue ou une course ?
- **Décision** :
  - **Une seule carte de séance** (S2), identique pour la séance du jour et pour toutes les séances passées. En-tête (type, date, distance, durée, allure), puis **« Verdict »** et une réponse en un mot, puis **2 ou 3 jauges** sur une ligne chacune. Rien de ce que dit l'en-tête (répétitions, durée) n'est répété en jauge.
  - **Jauges et verdict par type** : voir `04`, « Carte de séance ».
  - **Normes par type** : chaque jauge compare la séance aux **séances du même type** (footing face aux footings…). Fenêtre : les 56 jours qui précèdent la séance (les 6 séances sous-seuil précédentes pour le sous-seuil). Minimum 4 séances, sinon « Norme en cours (n sur 4) » sans bande.
  - **D+** : nouvelle mesure, dénivelé positif cumulé, calculé depuis l'altitude du tracé.
- **Options écartées** : une question par type en titre (« Était-il vraiment facile ? ») ; une ligne par séance avec un seul repère ; tuiles « dernière séance de chaque type » ; jauge du nombre de répétitions, de la durée, de l'allure marathon et du record.
- **Raison** : un seul gabarit à apprendre ; chaque séance se lit face à ses semblables.
- **Fichiers modifiés** : `03-composants.md`, `04-metriques.md`.
- **À valider sur données réelles** : le seuil « Un peu rapide » (plafond + 5 bpm), le bruit du D+ barométrique, la bande « Conforme » de la course (±0,5 VDOT).

## D-026 · Lignes de jauge et volume au même jour

- **Date** : 2026-10-30
- **Question** : Comment lire volume, récupération et séances avec la même grammaire, sans texte sous les barres ?
- **Décision** :
  - **Ligne de jauge** : libellé, barre (bande de norme, trait de référence, point de la valeur), valeur, **écart du point au trait**. Le point et l'écart passent en orange quand le point sort de la bande. La phrase de référence (« à jeudi soir, d'habitude 32–40 km ») s'affiche au toucher de la ligne.
  - **Écarts** : en % pour le volume ; dans l'unité de la mesure pour la récupération (ms, bpm, minutes) et les séances.
  - **Volume** : trois lignes, Semaine, 30 jours, Année. La **semaine en cours est comparée à tes semaines habituelles au même jour** de la semaine, pour qu'un milieu de semaine ne paraisse jamais en retard. Le verdict et la fourchette des 7 prochains jours sont dans la pastille d'en-tête de la carte.
  - **Récupération** : le trait du sommeil est le besoin de sommeil (plus la moyenne de la norme).
- **Options écartées** : ligne « 7 prochains jours » dans la carte (doublon de la pastille) ; « reste X km d'ici dimanche » (la fourchette est glissante, pas calendaire).
- **Fichiers modifiés** : `03-composants.md`, `04-metriques.md`.

## D-027 · Niveau VDOT

- **Date** : 2026-10-30
- **Question** : Quel nombre unique donne le niveau du coureur, en tête de l'accueil ?
- **Décision** :
  - **VDOT de Daniels**, calculé pour chaque course ou test marqué (D-014) depuis sa distance et son temps (formule dans `04`).
  - **Niveau** = le meilleur VDOT des 365 derniers jours. Affiché sans unité sous le titre « Niveau (VDOT) », avec sa valeur il y a un an et l'écart.
  - Écran **Courses** (N2) : toutes les courses et tous les tests, du plus récent au plus ancien, avec le VDOT de chacun et sa courbe.
  - Sur la carte d'une course, la jauge VDOT compare la perf au niveau **la veille** de la course.
  - Sans course ni test : « Niveau en cours : cours un test 5 km ».
- **Options écartées** : barre de progression vers le palier suivant (projection, contraire aux non-objectifs) ; équivalence 10 km Riegel en titre (moins universelle). P5 (Riegel) reste dans Progrès.
- **Fichiers modifiés** : `03-composants.md`, `04-metriques.md`.

## D-028 · Six qualités face à il y a un an

- **Date** : 2026-10-30
- **Question** : Que montrer sous le niveau, sans redonder la récupération, le volume ou les séances ?
- **Décision** :
  - **Radar de six qualités**, chacune mesurée sur les 12 dernières semaines et comparée aux **mêmes 12 semaines il y a un an** : Volume, Seuil, Efficacité, Endurance, Régularité, Résilience (définitions dans `04`).
  - **Échelle** : l'anneau du milieu est l'an dernier ; au-delà tu as progressé, en deçà tu as reculé. Chaque axe affiche son écart dans son unité. Aucun score composite.
  - **Régularité** : nouvelle mesure, part des semaines terminées avec au moins 4 séances.
  - Toucher une qualité ouvre une bulle qui explique sa mesure ; toucher la carte ouvre Courses.
  - Moins d'un an d'historique : comparaison au premier bloc de 12 semaines, signalée sous le titre.
- **Options écartées** : rayon entre le plus bas et le meilleur bloc de l'historique (P1) ; radar des 8 signaux.
- **Fichiers modifiés** : `03-composants.md`, `04-metriques.md`.
- **À valider sur données réelles** : l'amplitude de référence de chaque axe (plus grand écart à un an observé), la stabilité de la Résilience.

## D-029 · Allure ajustée à la pente (GAP)

- **Date** : 2026-11-03
- **Question** : Comment comparer les allures de séances courues sur des terrains différents ?
- **Décision** : l'allure moyenne, l'EF et l'allure des répétitions sont calculées sur une **distance ajustée à la pente** : chaque pas Δd pèse C(pente)/C(0), coût énergétique de Minetti (2002), pente tirée de l'altitude lissée sur 30 s (D-025) et bornée à ±45 %. La distance affichée reste la distance parcourue. Sans altitude, rien ne change.
- **Options écartées** : allure brute de la montre (dépend du terrain) ; modèle Strava empirique (non publié).
- **Fichiers modifiés** : `seance-denivele.swift`, `seance-intrinseque.swift`, `seance-repetitions.swift`, `constantes.swift` (`VERSION_DENIVELE` = 2, les Vues en cache sont recalculées).
- **À valider sur données réelles** : le coût des descentes raides, que Minetti surestime pour la course sur route.

## D-030 · Progression dans l'accessoire de la barre d'onglets

- **Date** : 2026-11-03
- **Question** : Comment montrer l'avancement des travaux longs (import, synchronisation, recalcul, rechargement d'une séance), y compris quand on navigue ailleurs ?
- **Décision** : un seul composant, l'**accessoire de la barre d'onglets** (`tabViewBottomAccessory`, Liquid Glass). Il est visible sur les deux onglets et dans les écrans empilés tant qu'un travail tourne : anneau d'avancement, libellé du travail, compte et temps restant. Touché, il s'agrandit en feuille de détail (frise depuis la date d'effet, mois par mois). À la fin, « Historique à jour » pendant 3 s puis il se rétracte ; en cas d'échec, il reste affiché en orange avec « Réessayer ». Une synchronisation ne l'affiche que si elle dure plus de 1 s. Les valeurs pas encore recalculées sont estompées. **iOS 26 minimum.**
- **Options écartées** : bandeau sous la barre de titre (masqué dans les écrans empilés) ; toast flottant sans place fixe ; grille d'une case par séance (peu dense au-delà de 500 séances) ; progression dans la feuille Paramètres (bloque la feuille).
- **Fichiers modifiés** : [02-navigation.md](02-navigation.md), [03-composants.md](03-composants.md) (A7), [06-parametres.md](06-parametres.md). Maquette : [`maquette/chargement.html`](maquette/chargement.html).

## D-031 · Verrou des Paramètres et du marquage pendant un recalcul

- **Date** : 2026-11-03
- **Question** : Que peut-on modifier pendant qu'un recalcul de l'historique tourne ?
- **Décision** : rien qui en déclenche un autre. Pendant un import, un recalcul (réglage, marquage) ou le rechargement d'une séance, le bouton des Paramètres et les actions du menu de la séance (marquage, rechargement) sont **grisés mais visibles** ; les toucher dit pourquoi (« Paramètres disponibles dans 4 s », ligne « Disponible à la fin du recalcul » dans le menu) avec un retour haptique d'avertissement. La validation des Paramètres passe par une confirmation qui annonce le nombre de séances et le verrou, puis **ferme la feuille**. Le verrou tombe à la fin du travail, succès ou échec. Un seul travail à la fois (file de `ModeleApp`).
- **Options écartées** : feuille Paramètres ouverte et bloquée pendant le recalcul ; file d'attente des modifications (résultats intermédiaires incohérents, annulation difficile à expliquer) ; contrôles masqués (on ne sait plus où ils sont).
- **Fichiers modifiés** : [02-navigation.md](02-navigation.md), [06-parametres.md](06-parametres.md).

## D-032 · Calcul en parallèle, publié du plus récent au plus ancien

- **Date** : 2026-11-03
- **Question** : Comment rendre l'import et le recalcul plus rapides, et l'app utilisable avant leur fin ?
- **Décision** : les séances sont lues dans Santé et calculées **en parallèle** (4 à la fois par défaut), mais publiées **de la plus récente à la plus ancienne**. Le premier import garde son écran plein ; « Voir l'accueil » apparaît dès que les **6 dernières semaines** sont prêtes, la suite passe dans l'accessoire (D-030). Les blocs qui demandent tout l'historique (Niveau, Progrès) restent estompés jusqu'à la fin. Le recalcul d'un paramètre daté part de sa date d'effet ; les indicateurs cumulés (charge, forme, tendances) sont recalculés à la fin.
- **Options écartées** : ordre de lecture HealthKit (l'accueil reste vide longtemps) ; publication dans le désordre (l'accueil change sous les yeux).
- **Fichiers modifiés** : [07-donnees.md](07-donnees.md).

## D-033 · Recharger une séance

- **Date** : 2026-11-03
- **Question** : Comment refaire le calcul d'une seule séance (tracé corrigé dans Santé, nouvelle version du calcul GAP) ?
- **Décision** : le bouton « Marquage » de l'écran Séance (S3) devient un **menu ⋯** : marquage actuel, Course, Test, puis « Recharger depuis Santé ». Le rechargement relit la séance dans Santé et recalcule distance, GAP, zones, charge, puis les indicateurs cumulés ; il passe par l'accessoire (D-030). Une section **Source** en bas de S3 dit quand la séance a été lue et avec quelle FC max elle a été calculée.
- **Options écartées** : bouton de rechargement seul dans la barre (deux boutons pour des actions rares) ; feuille d'étapes dédiée (redondante avec l'accessoire).
- **Fichiers modifiés** : [03-composants.md](03-composants.md), [07-donnees.md](07-donnees.md).

## D-034 · Résumé de séance éditorial, par type

- **Date** : 2026-11-03
- **Question** : Comment présenter le résumé complet d'une séance (graphiques, carte si GPS, métriques du type) sur l'écran Séance (S3) ?
- **Décision** : une mise en page **éditoriale** à lire de haut en bas : surtitre et verdict, chiffre héros, phrase, tracé coloré par l'allure, puis des blocs ouverts par un filet. Le héros et les blocs dépendent du type : distance et plafond facile pour le footing ; structure (« 5×8′ ») et FC de fin par répétition pour le sous-seuil ; temps, VDOT et gestion de course pour la course ; distance, découplage et profil pour la sortie longue. Pour la sortie longue, le découplage est montré par une **courbe d'efficacité** lissée sur 5 min, avec les paliers EF1 et EF2. Pas de synthèse rédigée, pas de commande flottante entre résumé, carte et tours.
- **Options écartées** : carte plein écran sous une feuille de verre (la carte prend la place des métriques du type) ; mosaïque de tuiles avec anneaux (chaque chiffre isolé, pas de lecture par type) ; courbe d'EF pour les autres types (bruit, retard de la FC, dérive attendue en course).
- **Ajouts** : temps sous le plafond (footing), cadence, moitiés de course, équivalences calculées depuis la course affichée.
- **Maquettes** : [`maquette/seance.html`](maquette/seance.html) (retenue, les 4 types) ; pistes explorées supprimées (historique git, `maquettes/resume-seance.html`).
- **Fichiers modifiés** : [03-composants.md](03-composants.md), [04-metriques.md](04-metriques.md), [README.md](README.md).

## D-035 · Graphiques sans vue tableau

- **Date** : 2026-11-03
- **Question** : Faut-il garder le bouton segmenté **Graphique · Tableau** sur chaque graphique (D-011) ?
- **Décision** : non. Les graphiques s'affichent seuls, sans sélecteur. L'accès aux valeurs passe par la description VoiceOver de chaque graphique (`accessibilityChartDescriptor`, 08) et par la lecture au doigt. Les vrais tableaux de contenu (tours, répétitions, comparateur) restent.
- **Options écartées** : garder le sélecteur (un contrôle de plus au-dessus de chaque graphique, peu utilisé) ; un tableau toujours visible (double la hauteur des écrans).
- **Fichiers modifiés** : [03-composants.md](03-composants.md), [08-systeme-visuel.md](08-systeme-visuel.md), [09-questions-ouvertes.md](09-questions-ouvertes.md).

## D-036 · FC de fin de répétition lissée sur 30 s

- **Date** : 2026-11-14
- **Question** : La FC de fin d'une répétition (`r.hr`) est la dernière mesure, un seul échantillon. Faut-il la lisser ?
- **Décision** : `r.hr` est la **FC lissée de D-001** au dernier échantillon de la répétition, c'est-à-dire la moyenne pondérée des 30 s qui le précèdent, lui inclus. Une répétition dure au moins 2 min : la fenêtre reste dans la répétition. Le libellé « FC de fin » ne change pas.
- **Options écartées** :
  - garder la mesure isolée : un pic ou un décrochage de la ceinture (3 à 5 bpm) suffit à sortir une répétition de la bande de 8 bpm ; à 5 s (D-013), un seul échantillon pèse encore plus ; une fin de plage décalée de quelques secondes tombe dans la récupération ;
  - moyenne de la dernière minute : la FC dérive en fin de répétition, la moyenne sur 60 s descend de 1 à 3 bpm sous la fin, surtout sur des répétitions de 2 à 3 min ; elle mesure autre chose que la fin.
- **Raison** : une seule définition de la FC lissée dans le projet (D-001). Sur un plateau, l'écart avec l'ancienne valeur est faible (0,4 à 0,8 bpm dans les cas dorés) ; il ne joue qu'en présence de bruit.
- **Impacts** : classement `hard` / `subt` des répétitions (D-001), filtre de FC de fin des candidats (07, règle 2), répétition hors sous-seuil (signal 4), `allureNorm`, nuage P3, jauge « FC fin » de l'accueil. Les seuils (`lt2Hr`, `subtHrLo`, `subtHrHi`, `refHr`) ne changent pas.
- **Oracle** : les cas dorés `seance-intrinseque` portent l'ancienne valeur ; le test d'oracle reprend leur `repetitions[].fcFin` (adaptateur, comme pour `dPlus_m` en D-025) et des tests dédiés vérifient la nouvelle.
- **À valider sur données réelles** : la part de répétitions qui change de catégorie (`hard` / `subt`, hors bande) sur l'historique.
- **Fichiers modifiés** : [04-metriques.md](04-metriques.md).

## D-037 · Répétitions déclarées par un entraînement structuré

- **Date** : 2026-11-17
- **Question** : Un entraînement personnalisé de la montre (« 3 × 10′ ») dont les répétitions finissent sous `subtHrLo − 5` est classé footing. Faut-il garder le filtre de FC de fin pour des répétitions que l'athlète a déclarées ?
- **Constat** (séance du 2026-11-17, Exercice, 3 × 10′ récupération 2′) : répétitions à 162–164 bpm de moyenne, sans répétition retenue. Les deux replis ne rattrapent pas la séance : le flux applique le même filtre, et l'estimation (D-021) ne tourne pas sur une séance qui a des tours de travail. La séance devient un footing, et le signal 4 (répétitions hors sous-seuil) ne voit jamais des répétitions trop lentes.
- **Décision** :
  - Chemin par les tours : un tour d'intensité `actif` (étape de travail d'un entraînement structuré) est un candidat dès qu'il dure au moins 2 min. Le filtre de FC de fin ne s'applique plus à lui. Il reste pour les tours manuels ou sans intensité, et pour le flux.
  - Classement des minutes (D-001) : une répétition détectée dont la FC de fin est sous `subtHrLo − 5` ne prend pas sa catégorie d'un seul tenant. Ses échantillons sont classés un à un, comme hors répétition. Les répétitions estimées (D-021) gardent la règle mixte.
- **Options écartées** :
  - marquage manuel « séance qualité » (extension de D-020) : il donne le type sans les répétitions (ni format, ni signal 4, ni nuage P3), et il élargit une exception au principe 2 ;
  - lancer l'estimation quand les tours ne donnent rien : elle applique sa propre confirmation par la FC, et elle ignorerait les bornes exactes que la montre fournit ;
  - abaisser le seuil pour tous les tours : il protège des accélérations courtes sur les tours manuels et le flux.
- **Raison** : le filtre de FC sert à distinguer une répétition d'une accélération quand rien ne la déclare. Une étape de travail programmée n'a rien à deviner. La séance reste sous-seuil, et une répétition trop lente apparaît hors bande (signal 4) au lieu de disparaître. Le classement échantillon par échantillon évite qu'une répétition trop lente gonfle les minutes de sous-seuil (C2) et la charge.
- **Impacts** : type de séance (07, règle 2), format, répétitions hors sous-seuil (signal 4), réponse à l'effort (signal 3), nuage P3, minutes par intensité et charge des seules répétitions concernées. Les cas dorés n'ont pas de tour `actif` sous le filtre : ils ne changent pas.
- **À valider sur données réelles** : la part de séances structurées qui passent de footing à sous-seuil sur l'historique.
- **Fichiers modifiés** : [04-metriques.md](04-metriques.md), [07-donnees.md](07-donnees.md), [contrats.md](../implementation/contrats.md).

## D-038 · Échauffement et retour au calme d'une course ou d'un test

- **Date** : 2026-11-28
- **Question** : La distance de référence d'une course ou d'un test est la distance standard la plus proche de toute la séance (07, règle 1). Que faire de l'échauffement et du retour au calme ?
- **Constat** (séance du 2026-11-28, « 5K Race », marquée test) : 1,70 km d'échauffement, 5,03 km en 1266 s, 1,88 km de retour au calme. Les 8,61 km tombent plus près de 10 km que de 5 km : la séance devient un 10 km en 45 min, et le VDOT, le niveau et les records sont faux.
- **Décision** :
  ```
  portion = les tours de travail, si des tours déclarent un échauffement ou un retour (entraînement structuré)
            sinon toute la séance
  si la portion est à 3 % d'une distance standard D   → D, temps de la portion
  sinon si elle dépasse une distance standard         → la plus grande D couverte, temps du passage le plus rapide sur D
  sinon (moins de 5 km)                               → distance standard la plus proche, temps de la portion
  ```
  - Le passage le plus rapide est une fenêtre glissante sur la distance cumulée de la grille, dans la portion ; son temps est ramené au prorata à la distance exacte.
  - Une séance à la distance standard garde son temps entier, comme avant.
  - Les métriques de la course portent sur la même portion : allure = temps ÷ distance de référence ; FC moyenne de la portion (`fcCourse_bpm`, jauge FC face aux courses de même distance) ; tours au km et moitiés de la gestion de course. La courbe de FC garde toute la séance et surligne la portion. Les métriques de séance (distance, durée, charge, minutes) restent sur toute la séance.
- **Options écartées** :
  - exclure le premier et le dernier tour, comme pour les répétitions (07, règle 2) : sur une course aux tours manuels ou automatiques, on retirerait un vrai kilomètre de course ;
  - n'utiliser que les étapes déclarées : un test lancé sans entraînement structuré resterait faux ;
  - prendre le meilleur passage même avec des étapes : la montre donne déjà les bornes exactes du test.
- **Raison** : un test sur 5 km se court presque toujours encadré d'un footing. Le passage le plus rapide sur la plus grande distance couverte retrouve l'effort sans rien demander à l'athlète (principe 2).
- **Impacts** : `distanceRef_km` et `temps_s` des courses et tests, donc VDOT, niveau (D-027), records, niveau estimé (P5) et équivalences de l'écran Séance. Une course plus longue qu'une distance standard et hors tolérance (15 km, 30 km) prend désormais le meilleur passage sur 10 km ou sur le semi, au lieu de la distance la plus proche au temps total. Les séances recalculées après rechargement (D-033) ou resynchronisation changent ; les cas dorés n'ont pas de course hors tolérance.
- **À valider sur données réelles** : un 10 km dont le GPS mesure moins de 9,7 km tombe sur le meilleur 5 km ; si cela arrive, élargir la tolérance basse.
- **Fichiers modifiés** : [07-donnees.md](07-donnees.md).

## D-039 · Historique d'un exercice sur l'écran Séance

- **Date** : 2026-12-01
- **Question** : Depuis une séance structurée (3×10′), comment voir la progression sur les séances du même exercice, en allure et en FC, sans quitter l'écran Séance ?
- **Décision** :
  - Une section « Historique des &lt;exercice&gt; » (« Historique des 3×10′ », « des footings », « des 10 km ») en bas de l'écran Séance, avant la source. Pas d'onglet ni de feuille.
  - Un nuage allure × FC, une séance par point, plus rapide à droite, jusqu'à la séance consultée :

    | Famille | Même exercice | Allure | FC |
    |---|---|---|---|
    | répétitions (sous-seuil, séance qualité) | même format | moyenne des répétitions | FC de fin de répétition moyenne (D-040) |
    | footing | distance à ±20 % | GAP (`allureMoy_skm`, D-029) | FC moyenne |
    | course, test | même distance de référence (D-038) | temps ÷ distance | FC de la portion (`fcCourse_bpm`), à défaut FC moyenne |

    La sortie longue n'a pas d'historique. Au moins 3 séances, au plus les 20 plus récentes.
  - Toucher ou glisser sélectionne la séance la plus proche (aimantée). La sélection est pleine, la précédente et la suivante à 50 %, reliées à elle par un pointillé, les autres à 15 %. Pas de ligne entre toutes les séances. Réticule en pointillés fins, valeurs en accent sur les bords. Par défaut, la séance précédente est sélectionnée.
  - Le détail s'écrit sous le graphe, pas en infobulle : date, allure, FC, répétitions (ou allure brute et distance, ou temps), écart de la séance consultée face à la sélection.
  - Chaleur : un soleil (couleur d'attention) à côté du point quand la température au départ atteint 25 °C. La température vient de la métadonnée `HKWeatherTemperature` de la séance Santé, portée par le flux relu (`Flux.temperature_c`) puis par la séance (`temperature_c`).
- **Options écartées** :
  - courbes séparées allure et FC dans le temps, superposition par répétition, lignes d'iso-efficacité, bandeau et feuille (maquette, variantes A à E) : plus de place ou un geste de plus pour la même lecture ;
  - relier toutes les séances : la trajectoire se brouille dès 7 points ;
  - cercle creux pour la chaleur : se confond avec la sélection estompée.
- **Raison** : le couple allure × FC se lit d'un coup d'œil (plus vite, ou moins de bpm, ou les deux), et le même composant sert aux trois familles.
- **Impacts** : `FORMAT_SEANCE` passe à 4 et entre dans l'empreinte de la Vue : toutes les séances sont recalculées une fois (flux relus dans Santé) pour porter la température.
- **À valider sur données réelles** : le seuil de 25 °C ; la dispersion des footings à ±20 % ; la présence de `HKWeatherTemperature` sur les séances d'autres apps que Exercice.
- **Maquette** : [seance-historique.html](maquette/seance-historique.html).

## D-040 · FC de l'historique des répétitions : moyenne des FC de fin

- **Date** : 2026-12-10
- **Question** : Dans l'historique d'un exercice à répétitions (D-039), quelle FC placer en ordonnée ?
- **Constat** : l'historique prenait la FC de fin de la dernière répétition, alors que la jauge « FC de fin de répétition » de l'écran Séance, juste au-dessus, est la moyenne des FC de fin des répétitions (lissées sur 30 s, D-036). Les deux chiffres d'une même séance différaient, et la dernière répétition porte la dérive cardiaque, pas le niveau de la séance.
- **Décision** : l'ordonnée est la moyenne des FC de fin de toutes les répétitions (`moyenneDesFinies`, la fonction de la jauge). Le détail sous le graphe garde la FC de fin de chaque répétition. Les autres familles ne changent pas.
- **Options écartées** : changer la jauge pour la dernière répétition (perd la comparaison à la bande de sous-seuil sur toute la séance).
- **Raison** : une même séance affiche une seule FC de fin, et le point du nuage se lit face à la jauge.
- **Impacts** : `point` de `seance-historique.swift`, libellé « allure × FC de fin de répétition » de l'historique.
- **Maquette** : [seance-historique.html](maquette/seance-historique.html).

## D-041 · Jauges des séances à répétitions

- **Date** : 2026-12-10
- **Question** : Sur l'écran Séance d'une séance qualité, les jauges (FC moyenne, charge) moyennent toute la séance, échauffement et récupérations compris. Que comparer, et à quoi ?
- **Décision** :
  - Les séances à répétitions (sous-seuil et séance qualité) portent les mêmes trois jauges, dans cet ordre : FC de fin de répétition (D-036, D-040) · allure des répétitions (`allureNorm`, D-004, moyenne des répétitions seules) · **FC de fin de récupération**.
  - FC de fin de récupération : pour chaque récupération entre deux répétitions d'une même série, la FC lissée sur 30 s (D-036) à l'échantillon qui précède la répétition suivante ; moyenne sur la séance. Pas de récupération après la dernière répétition (c'est le retour au calme, D-038). Une récupération de moins de 30 s n'est pas mesurée (la fenêtre mordrait sur la répétition). Plus bas est meilleur, comme la FC de fin.
  - Échantillon de comparaison : les 6 séances précédentes de **même format** (« 3×10′ »), quelle que soit leur ancienneté, sous-seuil et qualité mélangées. Un 3×10′ ne se compare plus à un 6×3′. Les répétitions estimées (D-021, séances qualité) portent un format approximatif, écrit comme celui des répétitions détectées : « n×d′ » si les durées des blocs sont à ±15 % de leur médiane (d arrondie à la minute), sinon « 10′-8′-6′ ». Un 6×3′ estimé se compare donc aux 6×3′ précédents. Même minimum (4) que D-025.
  - Le verdict ne change pas (sous-seuil : répétitions hors bande ; qualité : « Répétitions estimées »). Les jauges « FC moy. » et « Charge » de la séance qualité disparaissent.
  - La FC de fin de répétition, déjà présente, reste. Seule la tendance (le trait et la bande) change d'échantillon.
- **Options écartées** :
  - garder la fenêtre de 56 jours pour la séance qualité : à format égal, trop peu de séances pour atteindre 4 ;
  - allure brute pour la séance qualité : mélangée au sous-seuil de même format, elle perdrait la correction par la FC de fin que le sous-seuil applique déjà ;
  - FC de récupération à un instant fixe (60 s après la répétition) : dépend de la durée de la récupération, qui varie.
- **Raison** : la forme d'une séance de qualité se lit dans l'allure tenue sur les répétitions et dans la façon dont la FC redescend entre elles, pas dans une moyenne diluée par l'échauffement.
- **Impacts** : `FORMAT_SEANCE` passe à 6 et `VERSION_ESTIMATION` à 3 (les répétitions estimées portent un format ; D-041 avait mis `FORMAT_SEANCE` à 5 ; toutes les séances sont recalculées une fois pour porter `fcFinRecup_bpm`) ; nouvelle clé de séance `fcFinRecup_bpm` (absente du JSON quand elle est nil, relue nil pour les séances mémorisées avant) ; `CleJauge.fcFinRecuperation` (« FC récup. »). La phrase d'échantillon dit « séances de même format précédentes ». [04](04-metriques.md), « Carte de séance ».
- **À valider sur données réelles** : la fiabilité de la FC lissée en fin de récupération courte (30 à 60 s) ; le nombre de séances atteignant le minimum de 4 à même format.

## D-042 · Échantillon des répétitions : même durée de répétition

- **Date** : 2026-12-10
- **Question** : D-041 compare une séance à répétitions aux séances de même format ; faut-il séparer 3×10′ et 4×10′ ?
- **Décision** : l'échantillon des jauges réunit les 6 séances précédentes (sous-seuil et qualité) de même durée de répétition : le format sans le nombre (`dureeDesRepetitions` : « 3×10′ » → « 10′ »). Un format non uniforme (« 10′-8′-6′ ») reste entier. L'écran Séance titre les jauges « face à tes répétitions de 10′ ».
- **Raison** : l'allure et les FC de fin d'une répétition dépendent de sa durée, peu du nombre de répétitions ; on garde assez de séances pour une norme.
- **Impacts** : `echantillon(de:)` de `accueil-seance.swift`, phrase d'échantillon et contexte des jauges de l'app. L'historique de l'exercice (D-039) garde le format entier.

## D-043 · Jauge d'allure des répétitions : allure courue

- **Date** : 2026-12-10
- **Question** : la jauge « Allure » des séances à répétitions (D-041) montrait l'allure normalisée à la FC de référence, qui n'est pas une allure courue. Laquelle afficher ?
- **Décision** : la moyenne des allures des répétitions (`Repetition.allure_skm`) : temps ÷ distance de la grille (GPS lissé), ajustée à la pente (GAP, D-029). Clé `allureRepetitions` (ex-`allureNorm`). La FC reste lue par les jauges de FC de fin.
- **Raison** : l'athlète compare le chiffre à ce qu'il a couru ; la normalisation mélangeait allure et FC dans une même jauge.
- **Impacts** : `accueil-seance.swift`, libellé de l'app inchangé (« Allure »). L'allure normalisée reste dans Progression.

## D-044 · Échantillon des répétitions sur 56 jours et bande minimale en bpm

- **Date** : 2026-12-10
- **Question** : D-041 et D-042 comparent une séance à répétitions aux 6 précédentes de même durée de répétition, quelle que soit leur ancienneté. Le 2026-12-03, un 6×6′ sous-seuil avait dans son échantillon une séance du 2024-12-16 et une bande de 173–174 bpm (σ < 1) : trop ancien, trop étroit.
- **Décision** :
  - l'échantillon est formé des séances de même durée de répétition (sous-seuil et qualité) datées de `s − 56` à `s − 1`, comme les autres familles (D-025) ; on en garde au plus les 6 plus récentes. Minimum inchangé (4) : en dessous, « Norme en cours » ;
  - les jauges en bpm de la carte de séance (FC moyenne du footing, de la course ; FC de fin de répétition ; FC de fin de récupération) ont une demi-largeur de bande minimale de 3 bpm autour du trait : bande = moyenne ± max(k·σ, 3). Le hors-bande se juge sur la bande élargie. Les autres jauges (allure, EF, découplage, D+, charge, VDOT) sont inchangées.
- **Options écartées** : limiter la demi-largeur par un pourcentage de la FC : 3 bpm correspond à la précision d'une FC lissée sur 30 s.
- **Raison** : une séance d'il y a deux ans ne dit rien de la forme actuelle ; et sur un échantillon très régulier, un écart d'un bpm ou deux n'est pas un signal.
- **Impacts** : `echantillon(de:)` et `jaugeSeance` de `accueil-seance.swift` ; `ACCUEIL.demiBandeMinFc_bpm` ; phrase d'échantillon de l'app : « séances de même durée de répétition des 8 dernières semaines ». [04](04-metriques.md), « Carte de séance ».

## D-045 · Mesures de FC aberrantes ignorées

- **Date** : 2026-12-10
- **Question** : le 2026-12-05 (12 × 3′), la FC est tombée à 73 bpm pendant plusieurs secondes à 4:30 /km : un décrochage du capteur. Comment écarter automatiquement ces mesures ?
- **Décision** : dans `miseEnForme`, avant le rééchantillonnage de D-013, chaque mesure de FC est rejetée (NaN) si :
  - elle sort de [35 ; 230] bpm ;
  - ou elle s'écarte de plus de max(20 bpm ; 3 × 1,4826 × MAD) de la médiane des mesures de [t − 30 s ; t + 30 s] (filtre de Hampel ; MAD = écart absolu médian de la fenêtre ; la mesure testée est incluse). Une fenêtre de moins de 5 mesures ne rejette rien.
  - Une mesure rejetée suit ensuite D-013 : la dernière valeur valide est prolongée sur 10 s au plus, puis l'échantillon manque et sort des moyennes, du lissage, de la FC de fin, de l'EF et du découplage.
  - La grille compte les secondes de FC rejetées (`fcRejetee_s`).
- **Options écartées** : seuil sur la variation en bpm/s (seule la première mesure d'un plateau aberrant est rejetée) ; règle croisée FC × allure (fausse en côte, à l'arrêt, sur GPS faux) ; interpolation (D-013) ; lissage plus long (dilue sans retirer).
- **Raison** : sur une montée ou une descente régulière (début de répétition, récupération), la médiane centrée suit la valeur ; seul un écart isolé de moins de 30 s est rejeté, dans les deux sens (décrochage, accrochage à la cadence).
- **Limites** : un écart tenu plus de 30 s devient la médiane et n'est plus rejeté (à 5 s, 7 mesures de suite) ; un vrai pic de moins de 30 s à plus de 20 bpm au-dessus de ses voisines perd son sommet, alors qu'une vraie FC monte en rampe et reste conservée.
- **À suivre** : au-delà de 20 % de la durée rejetée, sortir la séance des échantillons de FC (D-042, D-044) et l'indiquer sur la carte.
- **Impacts** : `seance-miseEnForme.swift`, `GrilleSeance` ; par la grille : `fcMoy`, `fcPic` (D-019), EF, découplage, minutes par zone, charge, FC de fin. `VERSION_ESTIMATION` passe à 4 pour recalculer les séances mémorisées. Deux cas des goldens d'oracle (créneaux de FC de 10 et 20 s) sont exclus du rejeu et repris dans `SeanceFiltreFcTests`.

## D-046 · Segments et tours de piste

- **Date** : 2026-12-22
- **Question** : Comment suivre la progression sur un même morceau de chemin (« 140 bpm à 6:50 il y a deux mois, 138 à 6:30 hier »), et sur piste ?
- **Décision** :
  - **Segment** : une portion de 800 à 1 500 m courue par au moins 5 sorties dans le même sens. Les segments sont trouvés automatiquement : pour chaque sortie, la portion qui maximise longueur × nombre d'autres sorties qui la suivent en entier, dans un couloir de 25 m. L'athlète peut les renommer et les masquer.
  - **Stabilité** : un segment trouvé ne bouge plus. Une nouvelle sortie s'y rattache ; de nouveaux segments ne se cherchent que sur ses portions encore libres. Un segment sans nom qui passe sous 5 sorties (séances supprimées) disparaît.
  - **Passage** : chronométré entre les projections du départ et de l'arrivée sur le tracé. Un pas de 20 m en plus de 25 s est un arrêt, même s'il ne fait que chevaucher une porte : le passage est listé, mais pas comparé.
  - **Effort** : `facile` avant la première répétition ou sans répétition ; `soutenu` si 80 % du passage est en répétition, ou en course et test ; sinon `mixte`, non comparé (la FC reste haute après une répétition). Seuls les passages du même effort que le dernier se comparent.
  - **Tendance** : FC à allure égale, voir [04](04-metriques.md#segments). Une variation dans le bruit s'affiche « Stable ».
  - **Piste** : le tracé repasse au même point 340 à 480 m plus loin, dans le même sens, et le tour mesure 135 à 190 m sur 65 à 125 m. Les tours pleins se comptent par l'angle autour du centre, depuis le début de chaque répétition, ou du bloc si aucune répétition n'est courue sur la piste ; l'échauffement sur piste d'une séance à répétitions ne compte pas, ni un tour avec un arrêt. L'allure se calcule sur 400 m (couloir 1). Ces portions ne donnent pas de segment.
- **Options écartées** :
  - regrouper les points GPS par clustering : l'ordre et le sens se perdent ;
  - segments jusqu'à 3 km : moins morcelés, mais plus rarement courus en entier ;
  - tours de piste à la distance GPS : elle donne 420 à 440 m par tour ;
  - comparer deux passages isolés : à allure égale, la FC varie d'environ 3 bpm d'un passage à l'autre.
- **Mesures** : prototype sur 398 sorties (novembre 2024 à octobre 2026) : 141 segments, 57 % de la distance couverte, 22 séances de piste reconnues. Pente de 0,6 à 1,5 bpm par 10 s/km selon le segment, écart type résiduel de 2,7 à 3,8 bpm.
- **À valider sur données réelles** : la pente de 1,2 bpm par 10 s/km hors des allures de footing ; la part des passages avec arrêt ; le couloir 1.
- **Impacts** : [ADR 0015](../adr/0015-traces-alleges.md) ; `segments-*.swift` dans JogCore ; `Segments/` dans l'app. La Vue ne change pas.
