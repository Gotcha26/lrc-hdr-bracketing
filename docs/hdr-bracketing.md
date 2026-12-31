# Fusion HDR : mesures et notes de conception

Ce document rassemble ce qui a été mesuré et décidé pour concevoir le plugin : ce que
Lightroom écrit dans un DNG fusionné, comment reconnaître une séquence, ce que le SDK permet.
Il sert de référence aux issues. Pour se servir du plugin, voir le
[mode d'emploi](mode-emploi.md).

## Le besoin

Lors d'une fusion HDR, Lightroom Classic écrit dans le `-HDR.dng` des données d'exposition
qui ne sont pas celles de la vue centrée (0 EV) de la séquence. Deux objectifs, dans cet ordre :

1. **Corriger les EXIF du DNG fusionné** pour qu'ils reflètent la vue centrée (voir sa
   définition plus bas) : vitesse et
   compensation d'exposition. L'ouverture est identique sur toute la séquence par construction.
2. **Aider à empiler les séquences de bracketing**, avec la vue centrée en haut de la pile.
   La vue centrée peut être la première de la séquence ou se trouver au milieu.

Hors périmètre, par décision : **aucune fusion automatique**. La fusion reste un geste manuel,
parce que ses réglages s'ajustent pile par pile.

Le plugin est pensé pour être diffusé : le nombre de vues, les écarts et la position de la vue
centrée ne doivent pas être supposés fixes.

## Définition de la vue centrée

La vue centrée est le **milieu arithmétique de la séquence** : la vue dont l'exposition est la
médiane du groupe. Elle n'est **pas** « la vue à 0 EV ». Si une correction d'exposition est réglée
sur le boîtier au moment de la prise de vue, toute la séquence est décalée et son centre ne vaut
plus 0. C'est souvent 0, ce n'est jamais garanti.

Conséquences :

- Le critère de référence pour identifier la vue centrée est la médiane des expositions du
  groupe. Le nombre de vues d'un bracketing étant impair, elle désigne une vue unique.
- La compensation à écrire dans le DNG corrigé est celle de la vue centrée, quelle qu'elle soit,
  et non un 0 forcé.
- `Canon:AEBBracketValue` est un écart **relatif au centre** de la séquence : il vaut 0 sur la
  vue centrée même quand la séquence est décalée (mesuré, voir ci-dessous). Chez Canon,
  `AEBBracketValue` = 0 désigne donc bien la vue centrée, et non « la vue à 0 EV ».

Dans la suite, « 0 EV » décrit les jeux d'essai sans correction d'exposition, pas une règle.

### Essai avec une correction d'exposition de +1

Séquence de 7 vues, ordre 0, −, +, écarts de 2/3 EV, correction de +1 réglée sur le boîtier
(f/8, 8000 ISO).

| Vue | Vitesse | `ExifIFD:ExposureCompensation` | `Canon:ExposureCompensation` | `AEBBracketValue` |
|---|---|---|---|---|
| 1, centrée | 1/50 s | +1 | +1 | 0 |
| 2, la plus sombre | 1/200 s | −1 | +1 | −2 |
| 3 | 1/125 s | −1/3 | +1 | −1,33 |
| 4 | 1/80 s | +1/3 | +1 | −0,67 |
| 5 | 1/30 s | +1,67 | +1 | +0,67 |
| 6 | 1/20 s | +2,33 | +1 | +1,33 |
| 7 | 1/13 s | +3 | +1 | +2 |
| DNG fusionné | 1/200 s | −1 | absent | absent |

Trois champs distincts portent donc trois informations :

- `ExifIFD:ExposureCompensation` (EXIF standard) : compensation **absolue** de la vue, réglage
  du boîtier et écart de bracketing cumulés.
- `Canon:ExposureCompensation` : réglage du boîtier, identique sur toute la séquence. C'est la
  valeur du centre.
- `Canon:AEBBracketValue` : écart relatif au centre.

Lightroom ne calcule rien : il recopie dans le DNG la vitesse et la compensation standard de la
vue la plus sombre (ici −1, soit +1 de réglage et −2 d'écart). La valeur correcte à écrire est
celle de la vue centrée, ici +1.

## Ce que Lightroom écrit dans le DNG fusionné

Mesuré avec ExifTool 13.33 sur 12 fusions faites avec Lightroom Classic 16.0 (Windows), à partir
de 12 séquences de 7 vues d'un Canon EOS-1D X (ordre 0, −, −, −, +, +, +).

| Champ du DNG | Valeur écrite par Lightroom | Constance |
|---|---|---|
| `ExifIFD:ExposureTime`, `ShutterSpeedValue` | vitesse de la vue la plus courte (la plus sombre) | 12 sur 12 |
| `ExifIFD:ExposureCompensation` | compensation de la vue la plus sombre (−2 ou −3 dans ces essais) | 12 sur 12 |
| `ExifIFD:DateTimeOriginal`, `CreateDate`, `XMP-xmp:CreateDate` | dernière seconde de la rafale | 12 sur 12 |
| `SubSecTimeOriginal` | centièmes d'une des vues tombant dans cette dernière seconde, suivis d'un chiffre `1` | 12 sur 12 |
| `XMP-photoshop:DateCreated` | heure de la vue qui donne son nom au DNG | 12 sur 12 |
| Nom du fichier | celui de la photo active au moment de la fusion, suffixé `-HDR` | varie |
| `XMP-xmpMM:PreservedFileName` | nom d'origine boîtier de la vue la plus sombre | vérifié sur 4 fusions |
| `ExifIFD:ExposureMode` | `Auto bracket`, conservé | 12 sur 12 |
| `XMP-aux:IsMergedHDR` | `True` | 12 sur 12 |
| Données propriétaires Canon (MakerNotes) | absentes | 12 sur 12 |

Exemple, séquence 0000048 à 0000054 (f/4,5, 200 ISO) :

| | Vitesse | Compensation | Heure |
|---|---|---|---|
| Vue centrée (0000048) | 1/640 s | 0 | 15:39:37.84 |
| Vue la plus sombre (0000049) | 1/5000 s | −3 | 15:39:38.09 |
| DNG fusionné | 1/5000 s | −3 | 15:39:39.12 |

Conséquences :

- **Agir à la source est exclu.** La photo active change le nom du fichier et
  `photoshop:DateCreated`, mais pas la vitesse ni la compensation. Rien dans la sélection ne
  permet d'orienter Lightroom vers la vue centrée. Seule une correction après fusion est possible.
- La compensation du DNG est recopiée du champ EXIF standard de la vue la plus sombre. Erreur
  corrigée : une version précédente affirmait que les CR2 portaient tous `0` dans ce champ ; la
  lecture avait pris `Canon:ExposureCompensation` (réglage du boîtier) pour le champ standard.
- Le nom du DNG ne désigne pas de façon fiable la vue centrée. Il ne faut pas s'en servir pour
  retrouver les sources.
- `PreservedFileName` désigne la vue la plus sombre, comme la vitesse et la compensation. Il sert
  à retrouver la pile, pas à identifier la vue centrée.
- Exception constatée le 2026-12-31 : un DNG fusionné avec Lightroom 16.1 porte son propre nom
  (`…-HDR.dng`) dans `PreservedFileName`. Sur 253 HDR examinés, c'est le seul, et le seul dont
  la vue source a un XMP sans ce champ. La cause n'est pas établie (le XMP ou la version). Un
  tel nom ne désigne aucune source : il est ignoré au profit de l'exposition et de l'heure.
- Le nom du fichier DNG sert alors d'indice pour la séquence, pas pour la place de la vue : sur
  253 HDR, 250 ont dans leur dossier une vue `<nom>` prise à moins de 60 s du `<nom>-HDR.dng`.
- Le panneau Métadonnées de Lightroom affiche exactement les valeurs du fichier (vitesse,
  correction d'exposition, date d'origine), constaté sur une capture d'écran.

### Contre-essais avec les trois ordres de séquence

Deux fusions supplémentaires, sur des séquences de 7 vues à f/8, 2000 ISO, écarts de 2/3 EV. Le
nom d'origine boîtier de chaque vue est lu dans le catalogue (`AgLibraryFile.originalFilename`).

| Ordre | Vue la plus sombre | Vue centrée | Photo active | DNG : vitesse, compensation | DNG : `PreservedFileName` |
|---|---|---|---|---|---|
| 0, −, + | 2e (0000041, `783_8233`) | 1re (0000040) | 7e (0000046) | 1/200 s, −2 | `783_8233.CR2` |
| −, 0, + | 1re (0000001, `783_8310`) | 4e, 1/50 s | 1re | 1/200 s, −2 | `783_8310.CR2` |
| +, 0, − | 7e (0000007, `783_8323`) | 4e, 1/50 s | 1re | 1/200 s, −2 | `783_8323.CR2` |

- Dans les trois ordres, Lightroom prend la vue la plus sombre, où qu'elle soit dans la séquence
  et quelle que soit la photo active.
- `AEBBracketValue` = 0 et la vitesse médiane désignent la même vue centrée dans les trois ordres.
- `Canon:FileIndex` n'est pas fiable pour retrouver le numéro boîtier d'une vue : il reste figé
  sur toute une rafale dans deux jeux d'essai sur trois. Le nom d'origine se lit dans le catalogue.
- Erreur corrigée : une version précédente de ce document attribuait `PreservedFileName` à la
  première vue, à cause d'une correspondance de numéros décalée d'un cran.

## Critères pour reconnaître une séquence

Relevés sur 85 CR2 (1 photo isolée et 12 séquences de 7), découpage retrouvé sans erreur.

| Critère | Champ | Portée |
|---|---|---|
| La vue fait partie d'un bracketing | `ExifIFD:ExposureMode` = `Auto bracket` (valeur 2) | EXIF standard, toutes marques en principe |
| Idem, côté Canon | `Canon:BracketMode` = `AEB` (valeur 1) | Canon |
| Écart de la vue | `Canon:AEBBracketValue` (0, −3, −2, −1, +1, +2, +3) | Canon |
| Vue centrée, critère de référence | exposition médiane du groupe (vitesse médiane, à ouverture et ISO constants) | toutes marques |
| Vue centrée, côté Canon | `AEBBracketValue` = 0, vérifié avec une correction d'exposition de +1 | Canon |
| Compensation absolue de la vue | `ExifIFD:ExposureCompensation` | EXIF standard |
| Valeur du centre de la séquence | `Canon:ExposureCompensation` | Canon |
| Ordre réglé sur le boîtier | `CanonCustom:AEBSequence` (`0,-,+`, `-,0,+`, `+,0,-`) | Canon |
| Nombre de vues réglé sur le boîtier | `CanonCustom:AEBShotCount` (`7 shots`) | Canon |

En mode Manuel (M), un Canon écrit `ExposureMode` = `Manual` (valeur 1) même pendant une
séquence AEB : seul `Canon:BracketMode` = `AEB` distingue alors une vue bracketée d'une vue
isolée (`BracketMode` = `Off`, valeur 0). Mesuré le 15/12/2026 sur deux séquences de 7 vues
prises en M ; le plugin retient une vue quand l'un ou l'autre des deux champs l'indique.

`AEBSequence` et `AEBShotCount` sont des réglages du boîtier : ils figurent aussi sur les photos
isolées. Ils donnent la taille attendue d'une séquence et la position de la vue centrée, mais
ne disent pas si une vue appartient à un bracketing.

Règles de découpage envisagées :

- Une séquence est une suite de vues consécutives marquées « Auto bracket », de même ouverture
  et de même sensibilité.
- Chez Canon, une nouvelle séquence commence quand un écart déjà vu réapparaît. Cette règle
  fonctionne que la vue centrée soit en tête ou au milieu, et sans fixer le nombre de vues.
- Sans données propriétaires, on coupe sur la répétition d'une vitesse déjà vue ou sur un trou
  dans l'heure de prise de vue.

Le champ EXIF standard `ExposureCompensation` porte la compensation absolue de chaque vue. Comme
la vitesse, il est accessible au SDK sans ExifTool : la médiane du groupe peut donc en principe
se calculer avec le SDK seul. À confirmer en lisant ces valeurs depuis un plugin.
`BracketShotNumber` vaut 0 sur toutes les vues de ce boîtier.

À vérifier : ces critères n'ont été mesurés que sur un boîtier, avec ses trois ordres de
séquence (0, −, + ; −, 0, + ; +, 0, −).

## Ce que le SDK Lightroom permet

| Action | Possible par plugin |
|---|---|
| Lire vitesse, ouverture, ISO, heure, appartenance à une pile | oui |
| Lire `ExposureMode` ou les données Canon | non directement ; il faut ExifTool |
| Sélectionner des photos et désigner la photo active | oui |
| Chercher des photos par date (`catalog:findPhotos`, critère `captureTime`) | oui, mais seule la photo du haut d'une pile repliée revient : il faut ajouter soi-même les membres (`stackInFolderMembers`). Constaté : 19 photos renvoyées pour un jour qui en compte 125 |
| Créer une pile sur des photos déjà au catalogue | non (seulement à l'import, d'après les retours de développeurs sur le forum Adobe) |
| Lancer ou paramétrer une fusion HDR | non |
| Modifier vitesse, compensation ou heure dans le catalogue | non ; ces champs viennent du fichier |
| Déclencher l'enregistrement et la relecture des métadonnées | oui, par deux méthodes non documentées, vérifiées en version 16 |

Ces limites viennent de témoignages du forum Adobe, pas d'une lecture de la référence du SDK
pour la version 16. À confirmer dans la référence avant de bâtir dessus.

## Pistes

### Correction des EXIF

1. Repérer les DNG fusionnés (`IsMergedHDR`, ou suffixe `-HDR`).
2. Retrouver les sources : même pile dans le catalogue si elle existe, sinon `PreservedFileName`
   et fenêtre d'heure de prise de vue, avec même ouverture et même sensibilité.
3. Identifier la vue centrée (critères ci-dessus).
4. Réécrire dans le DNG, avec ExifTool : `ExposureTime`, `ShutterSpeedValue`,
   `ExposureCompensation`, et les dates (`DateTimeOriginal`, `CreateDate`, `SubSecTime*`,
   `XMP-xmp:CreateDate`). La liste exacte reste à arrêter.
5. Faire relire les métadonnées par Lightroom.

Essai du 2026-12-13 sur des copies (détail dans l'issue #3) :

- Un DNG corrigé avant import est lu correctement : vitesse, compensation et heure de la vue
  centrée s'affichent.
- Un DNG déjà au catalogue avec des réglages non enregistrés, puis corrigé sur le disque, passe
  en « Conflit détecté ». Lightroom ne relit rien de lui-même.
- L'ordre qui fonctionne : **enregistrer les métadonnées dans le fichier, corriger avec ExifTool,
  relire les métadonnées**. Le catalogue affiche alors les valeurs corrigées, date comprise.
- À l'enregistrement, Lightroom réécrit dans le fichier la date du catalogue, mais laisse la
  vitesse et la compensation. La correction de date doit donc venir après l'enregistrement.

- Les réglages de développement (un passage en noir et blanc), l'historique et les champs de
  crédits survivent à la relecture.

Déclenchement par le plugin, vérifié par un plugin d'essai dans Lightroom Classic 16.0 :

- `LrPhoto` offre deux méthodes non documentées, `photo:saveMetadata()` et
  `photo:readMetadata()`. Elles s'appellent depuis une tâche asynchrone, sans accès en écriture
  au catalogue.
- `saveMetadata` écrit bien le fichier. D'après des retours de développeurs, elle rend la main
  avant la fin de l'écriture : il faut attendre avant de lancer ExifTool.
- `readMetadata` affiche une confirmation avec une case « Ne plus afficher ». Le catalogue se
  met ensuite à jour progressivement, sur quelques secondes : ne pas vérifier le résultat
  immédiatement.
- Sans ExifTool, le SDK lit `shutterSpeed`, `exposureBias`, `aperture`, `isoSpeedRating`,
  `dateTimeOriginal` (au centième), l'appartenance à une pile et `preservedFileName`. La vue
  centrée se détermine donc avec le SDK seul ; ExifTool ne sert qu'à écrire dans le DNG.

### Aide à l'empilement

La détection est acquise ; le blocage est le geste d'empiler, absent du SDK. Options :

- Le plugin sélectionne la séquence suivante avec la vue centrée comme photo active, et
  l'utilisateur tape Ctrl+G. À vérifier : la photo active devient-elle bien le haut de la pile ?
- Le plugin envoie lui-même le raccourci à Lightroom par un script système. Plus confortable,
  mais fragile (focus de fenêtre, langue de l'interface, versions) et à écrire par système.
- Regarder comment le plugin Any Source de John R. Ellis réalise son empilement automatique.

## Où vit le code

Décision du 2026-12-13 : commencer dans ce dépôt plutôt que dans un dépôt vierge.

Mise en œuvre, validée le même jour : un dossier `.lrplugin` distinct, à côté de
`piwigoPublish.lrplugin`, sans dépendance de code vers le service de publication. Le sujet n'a
aucun lien fonctionnel avec Piwigo, et un dossier autonome pourra être extrait vers son propre
dépôt le jour de la diffusion. Le flux de release actuel ne produit qu'une archive ; il faudra
décider si ce plugin est livré avec ou à part.

Décision du 2026-12-14 : le plugin part dans son propre dépôt, `Gotcha26/lrc-hdr-bracketing`,
historique compris. Il a sa propre numérotation, tirée du tag de release, et sa propre archive.

Décision du 2026-12-14 : ExifTool n'est pas livré avec le plugin. L'utilisateur l'installe à
part, et le plugin le trouve sur le système ou au chemin indiqué dans ses réglages.

### Le plugin HDR Bracketing

Le dossier `hdrBracketing.lrplugin`, à la racine du dépôt, contient les trois commandes.
Installation, réglages et usage : voir le [LISEZMOI](../LISEZMOI.md) et le
[mode d'emploi](mode-emploi.md). Ce qui suit consigne les choix de mise en œuvre.

- **Livraison** : chaque release `vX.Y.Z` de ce dépôt porte l'archive
  `hdrBracketing-lrplugin-vX.Y.Z.zip`, construite par `release.yml`.
- **Tests** : `luajit tests/lua/test_hdr_bracket.lua`, `luajit tests/lua/test_hdr_caption.lua`, `luajit tests/lua/test_hdr_exiftool.lua`
  et `luajit tests/lua/test_hdr_keys.lua`, depuis la racine du dépôt. Ils couvrent le
  regroupement, les appels ExifTool et la lecture de la réponse d'`osascript` ; la commande
  elle-même ne se vérifie que dans Lightroom.

- **Recherche des sources** : dans le dossier du DNG, puis dans tout le catalogue autour de la
  date de prise de vue, piles repliées comprises. Les sources n'ont pas à être dans le même
  dossier que le DNG.
- **Journal** : `HdrBracketing.log`, dans le dossier des journaux de Lightroom, liste les vues
  trouvées et le verdict de chaque DNG.
- **Légende** (2026-12-18, conception :
  [2026-12-18-hdr-caption-design.md](superpowers/specs/2026-12-18-hdr-caption-design.md)) : la
  correction ajoute à la légende une phrase « Fusion HDR de N vues, amplitude de +/- X IL, en
  T environ ». Elle est écrite par le SDK **avant** `saveMetadata` : Lightroom la met alors
  lui-même dans le fichier, ExifTool n'y touche pas, et `readMetadata` la ramène telle quelle.
  Écrite après `readMetadata`, elle risquerait d'être écrasée par la mise à jour différée du
  catalogue. Calcul dans `Bracket.summary`, mise en phrase dans `Caption.lua`, testée par
  `tests/lua/test_hdr_caption.lua`.

Première recette dans Lightroom Classic 16.0 (2026-12-13), sur trois copies de DNG dont les
sources étaient dans d'autres dossiers et en piles repliées : trois DNG corrigés, valeurs de la
vue centrée vérifiées dans les fichiers (dont la séquence décalée de +1 : 1/50 s, +1 EV), aucun
fichier source modifié.

#### Empiler les séquences

Deux commandes, toutes deux limitées aux dossiers affichés dans la Bibliothèque (une pile
appartient à un dossier) et aux vues qui ne sont pas encore dans une pile :

- **« Empiler les séquences de bracketing »** : détecte toutes les séquences, puis pour chacune
  sélectionne ses vues avec la vue centrée comme photo active et envoie à Lightroom son
  raccourci Ctrl+G (Cmd+G sous macOS). La vue centrée se retrouve en haut de la pile. Chaque
  pile est vérifiée avant de passer à la suivante, et la commande s'arrête à la première qui
  ne s'est pas formée. Il ne faut toucher ni au clavier ni à la souris pendant le traitement.
- **« Sélectionner la séquence de bracketing suivante »** : sélectionne la prochaine séquence
  non empilée, vue centrée active ; l'utilisateur empile lui-même avec Ctrl+G (Cmd+G). Rien
  n'est envoyé à Lightroom : c'est le socle sûr, valable sur tous les systèmes.

Envoi du raccourci selon le système :

- **Windows** : PowerShell active la fenêtre de Lightroom puis tape Ctrl+G.
- **macOS** (issue #5) : `osascript` exécute `StackShortcut.applescript`, livré dans le
  dossier du plugin. Le script passe par System Events : il met au premier plan le processus
  dont l'identifiant commence par `com.adobe.LightroomClassic`, puis tape Cmd+G. La première
  fois, macOS demande deux autorisations pour Lightroom : contrôler System Events
  (Confidentialité et sécurité > Automatisation) et piloter l'ordinateur (> Accessibilité).
  Un refus arrête la commande avant toute pile, avec un message qui indique le réglage à
  activer. Le journal note la réponse brute d'`osascript`.

Écrit sous Windows sans accès à un Mac : rien de la partie macOS n'a été essayé.

Établi par des sources (recherche du 2026-12-14) :

- Cmd+G est le raccourci documenté par Adobe pour « Associer dans une pile » sous macOS.
- La photo active prend le haut de la pile : c'est la règle documentée par Adobe, sur tous
  les systèmes.
- L'identifiant de Lightroom Classic est `com.adobe.LightroomClassicCC7` (Info.plist, rapports
  de plantage de la version 12.3) ; le script cherche le préfixe `com.adobe.LightroomClassic`.
- Le plugin Any Menu de John R. Ellis pilote Lightroom de la même façon : macOS demande alors
  que « Adobe Lightroom Classic » puisse contrôler System Events, puis l'autorisation
  d'Accessibilité pour Lightroom. Son auteur juge ce pilotage « un peu capricieux ».
- -1743 signale un refus d'Automatisation. -1719, -25211 et 1002 signalent un refus
  d'Accessibilité : ces trois codes viennent de forums, pas d'une documentation d'Apple.
- Mettre une application au premier plan via System Events peut déjà exiger l'Accessibilité :
  le refus survient alors à cette étape, avec les mêmes codes, et reçoit le même message.

Points à vérifier sur une vraie machine :

- Cmd+G empile-t-il dans chaque langue d'interface ? En 2018, la version allemande de
  Lightroom 7.4 ouvrait les Préférences avec Cmd+G, à cause d'une erreur de traduction.
  La disposition du clavier ne devrait pas compter : le script tape le caractère « g », pas
  une touche physique.
- L'autorisation donnée à Lightroom suffit-elle ? Des forums rapportent des cas où macOS
  bloque `osascript` lui-même malgré l'autorisation de l'application parente, et des
  autorisations qui « expirent ».
- Des plantages de Lightroom pendant `LrTasks.execute` sont signalés sous macOS récent
  (Lightroom 14.5, macOS 26). Le correctif EXIF appelle déjà ExifTool de cette façon : la
  fonction n'apporte pas de risque nouveau, mais l'empilement l'appelle une fois par
  séquence.
- ExifTool est-il trouvé sans réglage ? Lightroom n'hérite pas du `PATH` du shell : le plugin
  essaie `/usr/local/bin`, `/opt/homebrew/bin` et `/opt/local/bin`.
- Le fichier d'arguments d'ExifTool, écrit dans le dossier temporaire, est-il bien lu ?

Un DNG fusionné présent dans le dossier rejoint la pile de sa séquence et en prend le haut,
comme Lightroom le fait après une fusion ; sans DNG, c'est la vue centrée qui est en haut. Le
rattachement se fait par le nom d'origine conservé dans le DNG, sinon par l'heure de prise de
vue quand une seule séquence convient. Une séquence déjà empilée sans son DNG est complétée.
Une séquence dont une vue est empilée avec des photos étrangères est laissée telle quelle :
cette pile appartient à l'utilisateur.

Le SDK ne sachant pas empiler, le pilotage par raccourci est la seule voie. Un raccourci est
préféré à un nom de menu, qui change avec la langue de l'interface.

Découpage : avec le nombre de vues donné par le boîtier (`AEBShotCount`), chaque séquence est
prise à cette taille exacte ; sans lui, seule une rafale entière formant une séquence valide
est retenue. Une séquence incomplète n'est jamais empilée. Simulé sur deux dossiers réels :
12 séquences sur 12 et 3 sur 3, toutes avec la bonne vue centrée.

Un DNG est laissé tel quel, avec la raison dans le bilan, quand ses vues sources sont
introuvables, quand la séquence est incomplète ou quand plusieurs séquences sont possibles.

L'ordre réglé sur le boîtier (`AEBSequence`) est lu depuis la relecture de l'empilement : une
fenêtre doit le suivre. Sans lui, une séquence amputée de sa première vue (ordre 0, −, +)
laissait sa dernière vue, plus les deux premières de la séquence suivante, passer pour une
séquence +, 0, −. Avec lui, cette fenêtre est refusée. Sans ce champ (autres marques), les
trois ordres restent acceptés.

Limite connue, sans le nombre de vues du boîtier : cinq vues à 1 IL d'écart (−2 à +2) suivies,
dans la même rafale et aux mêmes réglages, de deux vues à +3 et +4 forment exactement une
séquence de sept vues régulière. Aucun champ EXIF standard ne les distingue, et exiger un pas
régulier n'y change rien. Toute autre paire de vues plus claires rompt la symétrie autour de la
médiane et la série est refusée (vérifié par les tests). Seul le nombre de vues donné par le
boîtier lève l'ambiguïté : voir l'issue sur les autres boîtiers.

## Sources

- [Adobe : fusion HDR](https://helpx.adobe.com/lightroom-classic/help/hdr-photo-merge.html)
- [Forum Adobe : empiler par le SDK](https://community.adobe.com/t5/lightroom-classic-discussions/can-i-stack-existing-photos-in-the-with-the-lr-sdk/td-p/9538976)
- [Forum Adobe : demande d'opérations de pile dans le SDK](https://community.adobe.com/t5/lightroom-classic-ideas/lightroom-sdk-stack-ops/idi-p/12249578)
- [Forum Adobe : meilleur empilement automatique pour le bracketing](https://community.adobe.com/t5/lightroom-classic-ideas/p-better-auto-stacking-for-bracketing-hdr-focus-stacking-and-panoramas/idi-p/12250005)
