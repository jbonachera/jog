# 0015 · Tracés allégés gardés sur l'appareil pour les segments

- **Statut** : Acceptée
- **Date** : 2026-12-22
- **Dépend de** : 0006, 0014 ; règle fonctionnelle [D-046](../design/decisions.md#d-046--segments-et-tours-de-piste)
- **Amende** : 0010 et 0014, qui excluaient toute écriture de coordonnées

## Contexte

Trouver les segments demande de comparer chaque sortie à toutes les autres. Sans tracé gardé, chaque nouvelle séance obligerait à relire dans Santé le flux de tout l'historique.

## Décision

- **Tracé allégé** : un point tous les 20 m (position au microdegré, instant, FC moyenne du pas). Rien d'autre du flux n'est écrit.
- **Fichiers** : `traces.json` (tracés par clé source) et `segments.json` (segments, noms, passages), dans le dossier de l'app : protection `completeUntilFirstUserAuthentication`, exclus des sauvegardes. Environ 5,5 Mo pour 398 sorties.
- **`SegmentEngine`**, un acteur à part du `Moteur` : la Vue ne porte aucune coordonnée, et la première relecture ne retarde ni la synchronisation ni les recalculs. L'import lui confie le tracé des séances qu'il vient de lire ; les tracés manquants sont relus dans Santé, par paquets persistés. La recherche elle-même tourne hors de l'acteur, pour ne retenir ni l'import, ni un renommage, ni la suppression.
- **Tracé en retard** : Santé peut livrer le tracé après la séance. Un tracé vide est relu pendant 7 jours, et « Recharger depuis Santé » (D-033) relit aussi le tracé.
- **Suppression** (D-016) : les deux fichiers sont effacés d'abord, et une mise à jour en cours n'écrit plus rien.
- **Aucune sortie réseau, aucun fond de carte, aucun géocodage** : un segment s'appelle « Segment 12 » tant que l'athlète ne le nomme pas.

## Options écartées

- **Relire Santé à chaque recherche** : plusieurs centaines de flux par séance.
- **Ne garder que les segments** : une nouvelle portion commune ne pourrait plus être trouvée.
- **Le flux complet** : inutile à 20 m de précision, et contraire à la règle « HealthKit reste la couche brute ».

## Conséquences

- L'appareil garde les lieux et les horaires de course hors de Santé. La protection est celle du système, comme pour les autres fichiers.
- Changer `lightTrace` impose d'incrémenter `VERSION_LIGHT_TRACE`, donc de relire tous les flux. Changer la découverte (`VERSION_SEGMENTS`) garde les segments nommés ou masqués et redécouvre les autres.
