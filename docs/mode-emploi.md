# Mode d'emploi de HDR Bracketing

Ce guide décrit chaque commande du plugin, ce qu'elle attend, ce qu'elle fait et comment lire
son bilan. Pour l'installation, voir le [LISEZMOI](../LISEZMOI.md#installation).

---

## Sommaire

- [Le flux de travail](#le-flux-de-travail)
- [Ce que le plugin appelle une séquence](#ce-que-le-plugin-appelle-une-séquence)
- [Empiler les séquences de bracketing](#empiler-les-séquences-de-bracketing)
- [Sélectionner la séquence de bracketing suivante](#sélectionner-la-séquence-de-bracketing-suivante)
- [Corriger les EXIF des HDR](#corriger-les-exif-des-hdr)
- [Sous macOS](#sous-macos)
- [Réglages](#réglages)
- [Le journal](#le-journal)
- [Messages et solutions](#messages-et-solutions)

---

## Le flux de travail

Les trois commandes se trouvent dans Bibliothèque > Modules externes supplémentaires >
HDR Bracketing, dans l'ordre où on s'en sert :

```
┌──────────────────────────────┐
│ Import des séquences (RAW)   │
└──────────────────────────────┘
               │
               ▼
┌──────────────────────────────┐     ou, une par une :
│ Empiler les séquences        │ ◄── Sélectionner la séquence
│ de bracketing                │     de bracketing suivante + Ctrl+G
└──────────────────────────────┘
               │  une pile par séquence, vue centrée en haut
               ▼
┌──────────────────────────────┐
│ Fusion HDR, à la main        │
│ (Photo > Fusion de photos)   │
└──────────────────────────────┘
               │  Lightroom crée un -HDR.dng aux EXIF de la vue la plus sombre
               ▼
┌──────────────────────────────┐
│ Corriger les EXIF des HDR    │
└──────────────────────────────┘
               │
               ▼
   DNG à la vitesse, à la correction d'exposition
   et (au choix) à la date de la vue centrée
```

L'ordre n'est pas imposé. Empiler après la fusion fonctionne aussi : le DNG fusionné rejoint
alors la pile de sa séquence, en haut. Et la correction des EXIF ne dépend pas des piles.

---

## Ce que le plugin appelle une séquence

Une séquence de bracketing, pour le plugin, c'est :

- des vues marquées « Auto bracket » par le boîtier (mode d'exposition de l'EXIF standard), ou,
  chez Canon, prises avec le bracketing automatique (AEB) actif, y compris en mode Manuel (M),
  où l'EXIF standard indique « Manuel » ;
- de même ouverture et de même sensibilité ;
- prises à la suite, sans pause plus longue que deux fois le temps de pose plus 5 secondes ;
- en nombre impair, de 3 à 15 ;
- aux expositions symétriques autour de la vue médiane, sans exposition répétée ;
- dans un ordre de prise de vue connu : du plus sombre au plus clair, l'inverse, ou la vue
  centrée d'abord puis les autres dans l'ordre. Quand le boîtier enregistre l'ordre réglé
  (Canon), seul celui-là est accepté : une séquence amputée de sa première vue ne peut plus se
  confondre avec la fin de la précédente et le début de la suivante.

**La vue centrée** est la vue d'exposition médiane. Ce n'est pas forcément la vue à 0 IL : avec
une correction d'exposition réglée sur le boîtier, toute la séquence est décalée, et la vue
centrée porte cette correction.

**Le nombre de vues.** Les boîtiers Canon indiquent combien de vues compte une séquence. Le
plugin découpe alors exactement à cette taille, même quand deux séquences s'enchaînent sans
pause. Sans cette information, il ne retient qu'une rafale entière qui forme à elle seule une
séquence valide : une rafale plus longue pourrait être une séquence amputée d'une vue, ou deux
séquences collées.

**Une séquence incomplète n'est jamais traitée.** Une vue supprimée, et la séquence entière est
laissée de côté. Mieux vaut ne rien faire que de choisir la mauvaise vue centrée.

---

## Empiler les séquences de bracketing

Empile chaque séquence trouvée dans les dossiers affichés, avec en haut de la pile :

- le DNG fusionné de la séquence, s'il existe déjà, comme Lightroom le fait après une fusion ;
- sinon, la vue centrée.

##### Avant de lancer

- Être dans le module **Bibliothèque**.
- Afficher **un ou plusieurs dossiers**, pas une collection : une pile appartient à un dossier.
  Les sous-dossiers sont lus aussi, chaque dossier à part : une pile ne mélange jamais deux
  dossiers.
- Aucun filtre de la Bibliothèque ne doit masquer des vues, et les piles concernées ne doivent
  pas être réduites : Lightroom ne sélectionne pas une photo qu'il n'affiche pas.
- ExifTool doit être trouvé (voir [Réglages](#réglages)).

##### Déroulement

1. Le plugin lit les vues des dossiers affichés et cherche les séquences qui ne sont pas encore
   empilées.
2. Il annonce le nombre de séquences trouvées et demande confirmation : bouton **Empiler**.
3. Pour chaque séquence, il sélectionne ses vues, la future photo du haut étant la photo
   active, et vérifie que Lightroom a bien tout sélectionné. Il tape alors à votre place le
   raccourci d'empilement de Lightroom (Ctrl+G, Cmd+G sous macOS). Lightroom place la photo
   active en haut de la pile.
4. Il vérifie que la pile s'est bien formée, la bonne photo en haut, avant de passer à la
   suivante.

**⚠️ Pendant le traitement, ne touchez ni au clavier ni à la souris.** Le plugin pilote
Lightroom comme vous le feriez : une frappe ou un clic au mauvais moment peut détourner le
raccourci. La barre de progression de Lightroom permet d'annuler entre deux séquences : le
bilan l'indique, et le plugin ne propose alors pas d'empiler les séries laissées de côté.

##### Bilan

| Ligne | Sens |
| --- | --- |
| **Empilées : X sur Y** | X piles formées sur les Y séquences trouvées. |
| **Vues bracketées laissées telles quelles : N** | Vues bracketées qui n'ont pas trouvé place dans une séquence certaine, ou qui sont déjà empilées avec des photos étrangères à leur séquence. Le bilan les regroupe par série, avec [sa raison](#pourquoi-une-série-est-laissée-de-côté) ; au-delà de 12 séries, la suite est dans le [journal](#le-journal). |
| **Arrêt à *fichier* : la pile ne s'est pas formée** | Le plugin s'arrête à la première pile manquée, pour ne pas répéter une frappe égarée. Vérifier cette photo, puis relancer : les séquences déjà empilées sont ignorées. |
| **Arrêt à *fichier* : Lightroom n'a pas sélectionné toutes les photos de la séquence** | Aucun raccourci n'a été envoyé. Retirer le filtre, développer les piles (Photo > Empilement > Développer toutes les piles) ou afficher les sous-dossiers (Bibliothèque > Afficher les photos dans les sous-dossiers), puis relancer. |
| **Arrêt à *fichier* : la pile s'est formée, mais *photo* n'est pas en haut** | Lightroom a gardé le haut d'une pile existante, par exemple en y ajoutant un DNG fusionné. Sélectionner la photo citée, Photo > Empilement > Déplacer en haut de la pile, puis relancer. |
| **Annulé** | La barre de progression a été annulée : les séquences restantes n'ont pas été empilées. |
| **ExifTool n'a pas pu lire les photos de *dossier*** | Ce dossier n'a pas été examiné. Lire le message, puis vérifier ExifTool dans les [réglages](#réglages). |
| **Fusions HDR rattachées à aucune séquence : N** | DNG fusionnés non empilés dont les vues sources sont introuvables ou ambiguës. Leurs noms sont dans le [journal](#le-journal). |

##### Pourquoi une série est laissée de côté

Chaque ligne du bilan nomme la première et la dernière vue de la série, puis la première cause
rencontrée. Des vues séparées de plus d'une minute forment des séries distinctes.

| Raison | Sens |
| --- | --- |
| expositions non symétriques, pose plafonnée à 30 s | Le boîtier ne dépasse pas 30 s hors mode Bulb : la vue la plus claire a reçu moins que demandé. Raccourcir la pose centrale (8 s au plus pour ±2 EV). |
| expositions non symétriques autour de la vue centrale | Les vues sombres et claires ne s'écartent pas autant de la vue centrale. |
| N vue(s), le boîtier est réglé sur M | Une vue manque, ou il y en a en trop. |
| N vue(s), pas une séquence complète | Le boîtier ne dit pas combien de vues attendre, et leur nombre ne forme pas une séquence. |
| même exposition présente deux fois | Deux séquences se chevauchent, ou un réglage n'a pas varié. |
| pause trop longue entre deux vues | La rafale a été interrompue. |
| ouverture ou ISO modifiés en cours de série | Seule la vitesse doit varier. |
| la vue centrale n'est pas à 0 EV | L'exposition médiane n'est pas celle que le boîtier donne pour centrale. |
| ordre de prise de vue inconnu | Ni −,0,+, ni +,0,−, ni la vue centrale d'abord. |
| déjà empilée avec d'autres photos | Cette pile est la vôtre. Les copies virtuelles des vues, que Lightroom empile avec leur original, ne comptent pas comme d'autres photos. |
| empilée, mais *photo* n'est pas en haut de la pile | La séquence forme bien une pile, mais pas avec la vue centrée (ou le DNG fusionné) en haut. Grouper à nouveau n'y changerait rien : sélectionner la photo citée, puis Photo > Empilement > Déplacer en haut de la pile. |
| pas de séquence complète et certaine | Aucune des causes ci-dessus n'a été identifiée. |

##### Empiler quand même

Après le bilan, la commande « Empiler » propose d'empiler chaque série laissée de côté, une
question par série : **Empiler quand même**, **Série suivante** ou **Fermer**. La vue que le
boîtier donne pour centrée (sinon l'exposition médiane) passe en haut, et le DNG fusionné par
dessus s'il existe. Une série empilée ainsi n'est plus signalée ensuite.

La question n'est pas posée pour une vue isolée, ni pour une série dont une vue est empilée avec
d'autres photos.

La correction des EXIF accepte aussi la série dont le seul défaut est la limite de 30 s, quand
le boîtier indique le nombre de vues et que la série est complète. Les autres séries
asymétriques restent telles quelles.

##### Les piles existantes

- Une séquence **déjà empilée au complet**, la bonne photo en haut, est ignorée.
- Une séquence **empilée au complet avec une autre photo en haut** est signalée dans le bilan,
  sans être touchée.
- Une séquence **empilée sans son DNG fusionné** est complétée : le DNG rejoint la pile.
- Une séquence dont une vue est **empilée avec d'autres photos** est laissée telle quelle :
  cette pile est la vôtre. Les copies virtuelles de ses propres vues ne comptent pas.

Le DNG fusionné est rattaché à sa séquence par le nom d'origine qu'il conserve (extension
comprise ou non : une vue convertie en DNG à l'import garde le nom de son fichier brut), sinon
par l'heure de prise de vue, quand une seule séquence correspond. Un DNG qui ne trouve aucune
séquence est compté dans le bilan.

---

## Sélectionner la séquence de bracketing suivante

L'alternative manuelle, et la plus sûre : la commande sélectionne la première séquence non
empilée des dossiers affichés, la future photo du haut étant active, et n'envoie rien à
Lightroom. Un message rappelle combien de séquences il reste et le raccourci à taper :

> Séquence sélectionnée, 11 restante(s) : empilez avec Ctrl+G

On tape Ctrl+G (Cmd+G sous macOS), on relance la commande, et ainsi de suite. Mêmes conditions
que l'empilement automatique : module Bibliothèque, dossiers affichés, ExifTool trouvé. Si
Lightroom n'a pas pu sélectionner toute la séquence (filtre, pile réduite, sous-dossiers
masqués), un message le dit : n'empilez pas cette sélection.

Utile quand l'empilement automatique échoue, sous macOS en cas de souci d'autorisations, ou
simplement pour garder la main.

---

## Corriger les EXIF des HDR

Réécrit chaque DNG fusionné, sélectionné ou trouvé par son nom, avec les valeurs de la vue centrée de sa séquence :

| Champ | Ce que Lightroom y met | Après correction |
| --- | --- | --- |
| Vitesse | celle de la vue la plus sombre | celle de la vue centrée |
| Correction d'exposition | celle de la vue la plus sombre | celle de la vue centrée |
| Date et heure de prise de vue | la dernière seconde de la rafale | celle de la vue centrée, au centième (réglage « Corriger aussi la date de prise de vue ») |

L'ouverture et la sensibilité sont les mêmes sur toute la séquence : rien à corriger.

**La légende.** Le plugin ajoute aussi à la légende du DNG (champ « Légende », la description
IPTC, qui part à l'export) une phrase qui caractérise le HDR :

> Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 2 s environ.

- La phrase s'ajoute **à la fin** de la légende, sur sa propre ligne : votre texte reste en
  tête et n'est jamais modifié. Elle est remplacée à chaque passage, jamais dupliquée : le
  plugin reconnaît sa ligne à son début, « Fusion HDR de ».
- L'**amplitude** est l'écart d'exposition entre la vue centrée et la vue la plus éloignée, au
  tiers d'IL. Quand le boîtier a plafonné un côté de la séquence (pose limitée à 30 s), la
  phrase donne l'amplitude visée, suivie d'un astérisque : « +/- 2 IL* ».
- La **durée** va de la première vue à la fin de la dernière. C'est un minimum : le traitement
  interne du boîtier après la dernière vue (réduction du bruit des poses longues, par exemple)
  n'est enregistré nulle part.
- La légende est écrite dès que la séquence du DNG est reconnue : pour les DNG corrigés, pour
  ceux qui étaient déjà corrects, et pour ceux dont la correction échoue ensuite (la phrase
  reste exacte). Un DNG dont la séquence n'est pas reconnue ne reçoit rien.
- Sur un DNG déjà correct, la légende n'est écrite que dans le catalogue : Lightroom signale des
  métadonnées à enregistrer. Les enregistrer dans le fichier (Ctrl+S, Cmd+S sous macOS) évite
  de perdre la légende lors d'une future relecture du fichier. L'export, lui, la prend déjà en
  compte.
- La phrase suit la langue de Lightroom. Après un changement de langue, la phrase de l'ancienne
  langue n'est plus reconnue : supprimez-la à la main.

##### Avant de lancer

- Dans la Bibliothèque, choisir les DNG à corriger, de l'une de ces deux façons :
  - **sans sélectionner de DNG** (rien de sélectionné, ou seulement des vues brutes) : le
    plugin cherche lui-même les fichiers dont le nom se termine par `-HDR.dng` (ou
    `-HDR-2.dng`, `-HDR-3.dng`…) dans les dossiers ou collections affichés, piles repliées
    comprises. Il annonce le nombre trouvé et attend votre accord ;
  - **en sélectionnant les DNG** : la sélection est prise telle quelle, quel que soit le nom des
    fichiers. C'est la voie pour un DNG fusionné renommé. Les autres photos de la sélection
    sont ignorées sans gêne.

  Dans les deux cas, seules les fusions HDR sont traitées : le nom ne sert qu'à repérer les
  candidats, les EXIF tranchent. Une copie virtuelle compte pour son original.
- Les vues sources doivent être au catalogue. Elles peuvent être dans un autre dossier que le
  DNG, et même dans une pile repliée.
- ExifTool doit être trouvé.

##### Déroulement, pour chaque DNG

```
0. Le plugin ajoute la phrase du HDR à la légende du catalogue
        │
        ▼
1. Lightroom enregistre ses métadonnées dans le DNG, légende comprise
        │   (rien ne doit rester dans le seul catalogue)
        ▼
2. ExifTool copie dans le DNG les valeurs de la vue centrée,
   puis les relit pour vérifier
        │
        ▼
3. Lightroom relit les métadonnées du DNG
        │   (une confirmation de Lightroom s'affiche)
        ▼
   Le catalogue affiche les valeurs corrigées
```

Cet ordre est indispensable : corriger le fichier sans ces deux étapes de Lightroom
provoquerait un « conflit de métadonnées ». Les réglages de développement, l'historique et les
champs de crédits survivent à la relecture.

**La confirmation de Lightroom.** À l'étape 3, Lightroom demande de confirmer la lecture des
métadonnées, à chaque fichier. Cocher sa case **« Ne plus afficher »** évite une confirmation
par photo. Le plugin le rappelle à la première utilisation.

Le catalogue se met à jour en quelques secondes après la relecture : pas d'inquiétude si le
panneau Métadonnées affiche encore les anciennes valeurs un court instant.

##### Où le plugin cherche les vues sources

D'abord dans le dossier du DNG, puis dans tout le catalogue, sur la période qui va de la veille
au lendemain de sa date de prise de vue, piles repliées comprises. Seuls les fichiers bruts (ou
DNG non fusionnés) pris à moins de deux minutes du DNG sont candidats. Une vue présente deux
fois au catalogue ne compte qu'une fois.

Parmi ces candidates, la vue la plus sombre est reconnue au nom d'origine que le DNG conserve.
Il arrive que Lightroom y écrive le nom du HDR lui-même : le plugin l'ignore alors et la
reconnaît à son exposition et à son heure. Le nom du fichier désigne alors la séquence : pour
`Pont-HDR.dng`, seule la séquence qui contient la vue `Pont` est acceptée. Si aucune vue ne porte
plus ce nom (fichiers renommés), l'exposition et l'heure décident seules.

##### Bilan

| Ligne | Sens |
| --- | --- |
| **Corrigés : N** | DNG réécrits et relus par Lightroom. |
| **Déjà corrects : N** | DNG qui portent déjà les valeurs de la vue centrée : rien n'est écrit dans le fichier, seule la légende est complétée si besoin. Relancer la commande est donc sans risque. |
| **Légendes écrites : N** | Légendes complétées ou mises à jour. La ligne n'apparaît pas quand toutes étaient déjà à jour. |
| **Laissés tels quels : N** | DNG que le plugin n'a pas touchés, chacun listé avec sa raison (voir ci-dessous). |
| **Ignorés, pas des fusions HDR : N** | DNG ordinaires présents dans la sélection. |

| Raison affichée | Ce qu'il se passe | Que faire |
| --- | --- | --- |
| vues sources introuvables dans le catalogue | Aucune vue ne correspond au DNG. Quand les vues voisines portent leur nom d'origine et qu'aucune n'est celle que le DNG désigne, le plugin ne cherche pas plus loin : une séquence identique prise juste avant ou après lui donnerait sinon sa date. | Importer les vues sources, ou vérifier qu'elles n'ont pas été supprimées. |
| plusieurs séquences possibles | Le DNG pourrait venir de plus d'une séquence. | Aucun réglage n'y change rien : le plugin préfère s'abstenir. |
| séquence incomplète (nombre de vues différent du réglage du boîtier) | Il manque des vues à la séquence. | Réimporter la vue manquante si elle existe encore. |
| la vue médiane n'est pas la vue centrée selon le boîtier | Les données Canon contredisent le calcul. | Signaler le cas dans une issue, journal à l'appui. |
| les EXIF du DNG ne correspondent pas à cette séquence | Le DNG ne porte ni l'exposition de la vue la plus sombre ni celle de la vue centrée. | Vérifier que ce DNG vient bien de cette séquence. |
| Lightroom n'a pas enregistré les métadonnées dans le fichier à temps | L'étape 1 n'a pas abouti en 15 secondes. | Relancer la commande sur ce DNG. |
| échec d'ExifTool : … | ExifTool a renvoyé une erreur, ou les valeurs relues ne sont pas celles attendues. Si le fichier a tout de même été modifié, Lightroom en relit les métadonnées et le bilan l'indique entre parenthèses. | Lire le message et le [journal](#le-journal). Si le bilan dit que Lightroom n'a pas pu relire le fichier : **Métadonnées > Lire les métadonnées à partir du fichier** sur ce DNG. |

---

## Sous macOS

**⚠️ La partie macOS n'a encore jamais été essayée sur un Mac.** Elle est écrite d'après la
documentation d'Adobe et d'Apple et d'après les retours d'autres développeurs. Les retours
sont attendus dans [l'issue #5](https://github.com/Gotcha26/lrc-hdr-bracketing/issues/5).

Seul l'empilement automatique pilote Lightroom, avec le raccourci Cmd+G envoyé par AppleScript
via System Events. La première fois, macOS demande deux autorisations pour Adobe Lightroom
Classic :

| Autorisation | Où la donner | Si elle est refusée |
| --- | --- | --- |
| Contrôler System Events | Réglages Système > Confidentialité et sécurité > **Automatisation** : activer System Events sous Adobe Lightroom Classic | Aucun raccourci n'est envoyé, aucune pile n'est formée. |
| Piloter l'ordinateur | Réglages Système > Confidentialité et sécurité > **Accessibilité** : activer Adobe Lightroom Classic (l'ajouter avec + s'il n'y figure pas) | Même chose ; si l'échec persiste après l'autorisation, redémarrer Lightroom. |

Dans les deux cas, le bilan indique le réglage à activer. En attendant, **Sélectionner la
séquence de bracketing suivante** fonctionne sans aucune autorisation.

---

## Réglages

Fichier > Gestionnaire de modules externes > HDR Bracketing, section **Réglages** :

- **Chemin d'ExifTool** : vide pour utiliser l'ExifTool du système. Sinon, choisir le fichier
  avec **Parcourir...**. La ligne du dessous indique « ExifTool trouvé : … » ou « ExifTool
  introuvable » ; **Vérifier** refait le test.
- **Corriger aussi la date de prise de vue** : coché par défaut. Décoché, la correction ne
  touche qu'à la vitesse et à la correction d'exposition.
- **Afficher le fichier journal** : montre [`HdrBracketing.log`](#le-journal) dans
  l'Explorateur ou le Finder. Tant que rien n'y a été écrit, c'est son dossier qui s'ouvre.

Sous Windows, le fichier téléchargé s'appelle `exiftool(-k).exe` : il faut le renommer en
`exiftool.exe`. La version `(-k)` attend l'appui d'une touche avant de se fermer, et le plugin
la refuse pour ne pas bloquer Lightroom.

---

## Le journal

Le plugin écrit `HdrBracketing.log` dans le dossier des journaux de Lightroom. Le bouton
**Afficher le fichier journal** des [réglages](#réglages) y mène directement.

- Windows : `%USERPROFILE%\AppData\Local\Adobe\Lightroom\Logs\LrClassicLogs\` (Lightroom
  Classic 14 et suivants) ou `%USERPROFILE%\Documents\LrClassicLogs\` (versions antérieures) ;
- macOS : `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/` (Lightroom Classic 14 et suivants)
  ou `~/Documents/LrClassicLogs/` (versions antérieures).

Pour chaque DNG, il liste les vues candidates avec leur vitesse, leur correction d'exposition
et leur heure, puis le verdict. Pour l'empilement, il note le nombre de séquences trouvées,
chaque série de vues laissée telle quelle avec sa raison et tous ses fichiers (lignes `left alone:`, sans limite de
nombre, contrairement au bilan) et, en cas d'arrêt, la réponse du système. Pour la recherche
des `-HDR.dng`, il note ce que Lightroom considérait comme sélectionné et combien de fichiers
ont été trouvés (lignes `fix:`). C'est la pièce à joindre à une issue.

---

## Messages et solutions

| Message | Solution |
| --- | --- |
| ExifTool est introuvable. | Installer ExifTool, ou indiquer son chemin dans les [réglages](#réglages). Sous Windows, vérifier qu'il ne s'appelle plus `exiftool(-k).exe`. |
| Le module ne peut pas écrire ses fichiers de travail dans le dossier temporaire… (« Dossier temp. inaccessible » dans les réglages) | ExifTool n'est pas en cause : le plugin n'a pas pu écrire dans le dossier temporaire de Lightroom. Une lettre accentuée dans ce chemin (nom d'utilisateur Windows) est la cause supposée, pas encore vérifiée. Signaler le cas dans une issue, avec le chemin affiché. |
| Aucun DNG dans la sélection, et aucune fusion HDR (fichier terminé par -HDR.dng) dans les dossiers affichés. | Afficher le dossier des DNG fusionnés, ou les sélectionner s'ils ont été renommés. |
| L'empilement ne fonctionne que dans le module Bibliothèque. | Passer dans la Bibliothèque. |
| Les piles appartiennent à un dossier… | Afficher un ou plusieurs dossiers dans le panneau Dossiers, pas une collection. |
| Aucune séquence de bracketing à empiler. | Tout est déjà empilé, ou aucune séquence certaine n'a été trouvée : le nombre de vues laissées de côté est indiqué. |
| Cette version de Lightroom ne permet pas à un module d'enregistrer ni de relire les métadonnées… | La correction s'appuie sur deux fonctions de Lightroom vérifiées sur Lightroom Classic 16. Rien n'a été modifié. |
| Arrêt à … : la pile ne s'est pas formée. | Lightroom a sans doute perdu le clavier (une autre fenêtre est passée devant). Vérifier la photo citée, puis relancer. |
| Arrêt à … : Lightroom n'a pas sélectionné toutes les photos de la séquence… | Retirer le filtre de la Bibliothèque, développer les piles ou afficher les sous-dossiers, puis relancer. Aucun raccourci n'a été envoyé. |
| Arrêt à … : la pile s'est formée, mais … n'est pas en haut. | Sélectionner la photo citée, Photo > Empilement > Déplacer en haut de la pile, puis relancer. |
| Windows n'a pas laissé le module taper le raccourci d'empilement : PowerShell est restreint… | Le poste est verrouillé par son administrateur. Empiler avec « Sélectionner la séquence de bracketing suivante » et Ctrl+G. |
| ExifTool n'a pas pu lire les photos de … | Le dossier cité n'a pas été examiné. Vérifier ExifTool dans les [réglages](#réglages) et lire le [journal](#le-journal). |
