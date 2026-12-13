# Fusion HDR : EXIF de la vue centrée et empilement des séquences

État des connaissances au 2026-12-13. Ce document rassemble ce qui a été mesuré et décidé
avant toute écriture de code. Il sert de référence aux issues liées.

## Le besoin

Lors d'une fusion HDR, Lightroom Classic écrit dans le `-HDR.dng` des données d'exposition
qui ne sont pas celles de la vue centrée (0 EV) de la séquence. Deux objectifs, dans cet ordre :

1. **Corriger les EXIF du DNG fusionné** pour qu'ils reflètent la vue centrée : vitesse et
   compensation d'exposition. L'ouverture est identique sur toute la séquence par construction.
2. **Aider à empiler les séquences de bracketing**, avec la vue centrée en haut de la pile.
   La vue centrée peut être la première de la séquence ou se trouver au milieu.

Hors périmètre, par décision : **aucune fusion automatique**. La fusion reste un geste manuel,
parce que ses réglages s'ajustent pile par pile.

Le plugin est pensé pour être diffusé : le nombre de vues, les écarts et la position de la vue
centrée ne doivent pas être supposés fixes.

## Ce que Lightroom écrit dans le DNG fusionné

Mesuré avec ExifTool 13.33 sur 12 fusions faites avec Lightroom Classic 16.0 (Windows), à partir
de 12 séquences de 7 vues d'un Canon EOS-1D X (ordre 0, −, −, −, +, +, +).

| Champ du DNG | Valeur écrite par Lightroom | Constance |
|---|---|---|
| `ExifIFD:ExposureTime`, `ShutterSpeedValue` | vitesse de la vue la plus courte (la plus sombre) | 12 sur 12 |
| `ExifIFD:ExposureCompensation` | écart de bracketing de la vue la plus sombre (−2 ou −3) | 12 sur 12 |
| `ExifIFD:DateTimeOriginal`, `CreateDate`, `XMP-xmp:CreateDate` | dernière seconde de la rafale | 12 sur 12 |
| `SubSecTimeOriginal` | centièmes d'une des vues tombant dans cette dernière seconde, suivis d'un chiffre `1` | 12 sur 12 |
| `XMP-photoshop:DateCreated` | heure de la vue qui donne son nom au DNG | 12 sur 12 |
| Nom du fichier | celui de la photo active au moment de la fusion, suffixé `-HDR` | varie |
| `XMP-xmpMM:PreservedFileName` | nom d'origine boîtier de la première vue de la séquence | 12 sur 12 |
| `ExifIFD:ExposureMode` | `Auto bracket`, conservé | 12 sur 12 |
| `XMP-aux:IsMergedHDR` | `True` | 12 sur 12 |
| Données propriétaires Canon (MakerNotes) | absentes | 12 sur 12 |

Exemple, séquence 0000048 à 0000054 (f/4,5, 200 ISO) :

| | Vitesse | Compensation | Heure |
|---|---|---|---|
| Vue centrée (0000048) | 1/640 s | 0 | 15:39:37.84 |
| Vue la plus sombre (0000049) | 1/5000 s | 0 en EXIF standard, −3 dans les données Canon | 15:39:38.09 |
| DNG fusionné | 1/5000 s | −3 | 15:39:39.12 |

Conséquences :

- **Agir à la source est exclu.** La photo active change le nom du fichier et
  `photoshop:DateCreated`, mais pas la vitesse ni la compensation. Rien dans la sélection ne
  permet d'orienter Lightroom vers la vue centrée. Seule une correction après fusion est possible.
- La compensation du DNG est calculée par Lightroom : les CR2 portent tous `0` dans le champ
  EXIF standard, l'écart n'existe que dans les données Canon.
- Le nom du DNG ne désigne pas de façon fiable la vue centrée. Il ne faut pas s'en servir pour
  retrouver les sources.
- `PreservedFileName` désigne la première vue de la séquence dans l'ordre de prise de vue, pas
  la vue centrée ni la photo active. Il sert à retrouver la pile, pas à identifier la vue centrée.

### Contre-essai avec la vue centrée au milieu

Une treizième fusion, sur une séquence de 7 vues dans l'ordre −, 0, + (f/8, 2000 ISO, écarts de
2/3 EV), confirme les constats :

| | Vitesse | Compensation | Numéro boîtier |
|---|---|---|---|
| Première vue, la plus sombre (0000001) | 1/200 s | −2 dans les données Canon | 8310 |
| Vue centrée (0000004) | 1/50 s | 0 | 8313 |
| DNG fusionné | 1/200 s | −2 | `PreservedFileName` = `783_8310.CR2` |

- Lightroom prend encore la vue la plus sombre, que la vue centrée soit en tête ou au milieu.
- `PreservedFileName` vaut 8310, la première vue, et non 8313, la vue centrée. Croisé avec les
  fusions où la photo active était la dernière vue, cela écarte aussi « photo active » et « vue
  la plus sombre » : c'est bien la première vue.
- `AEBBracketValue` = 0 et la vitesse médiane désignent toutes deux la vue 0000004 : les deux
  critères de vue centrée tiennent avec cet ordre.
- Le numéro boîtier d'un CR2 se lit dans `Canon:FileIndex`, ce qui permet de rapprocher un CR2
  renommé du `PreservedFileName` du DNG sans passer par le catalogue.

## Critères pour reconnaître une séquence

Relevés sur 85 CR2 (1 photo isolée et 12 séquences de 7), découpage retrouvé sans erreur.

| Critère | Champ | Portée |
|---|---|---|
| La vue fait partie d'un bracketing | `ExifIFD:ExposureMode` = `Auto bracket` (valeur 2) | EXIF standard, toutes marques en principe |
| Idem, côté Canon | `Canon:BracketMode` = `AEB` (valeur 1) | Canon |
| Écart de la vue | `Canon:AEBBracketValue` (0, −3, −2, −1, +1, +2, +3) | Canon |
| Vue centrée | `AEBBracketValue` = 0 | Canon |
| Vue centrée, repli générique | vitesse médiane du groupe, à ouverture et ISO constants | toutes marques |

Règles de découpage envisagées :

- Une séquence est une suite de vues consécutives marquées « Auto bracket », de même ouverture
  et de même sensibilité.
- Chez Canon, une nouvelle séquence commence quand un écart déjà vu réapparaît. Cette règle
  fonctionne que la vue centrée soit en tête ou au milieu, et sans fixer le nombre de vues.
- Sans données propriétaires, on coupe sur la répétition d'une vitesse déjà vue ou sur un trou
  dans l'heure de prise de vue.

Le champ EXIF standard `ExposureCompensation` ne sert à rien pour cela chez Canon (toujours 0).
`BracketShotNumber` vaut 0 sur toutes les vues de ce boîtier.

À vérifier : ces critères n'ont été mesurés que sur un boîtier, avec deux ordres de séquence
(0, −, + et −, 0, +).

## Ce que le SDK Lightroom permet

| Action | Possible par plugin |
|---|---|
| Lire vitesse, ouverture, ISO, heure, appartenance à une pile | oui |
| Lire `ExposureMode` ou les données Canon | non directement ; il faut ExifTool |
| Sélectionner des photos et désigner la photo active | oui |
| Créer une pile sur des photos déjà au catalogue | non (seulement à l'import, d'après les retours de développeurs sur le forum Adobe) |
| Lancer ou paramétrer une fusion HDR | non |
| Modifier vitesse, compensation ou heure dans le catalogue | non ; ces champs viennent du fichier |
| Déclencher « Lire les métadonnées à partir du fichier » | non vérifié |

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

Risque connu : sur un DNG déjà développé, la relecture des métadonnées peut remplacer les
réglages du catalogue par ceux enregistrés dans le fichier. Un essai jetable sur une copie doit
précéder toute conception.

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

## Sources

- [Adobe : fusion HDR](https://helpx.adobe.com/lightroom-classic/help/hdr-photo-merge.html)
- [Forum Adobe : empiler par le SDK](https://community.adobe.com/t5/lightroom-classic-discussions/can-i-stack-existing-photos-in-the-with-the-lr-sdk/td-p/9538976)
- [Forum Adobe : demande d'opérations de pile dans le SDK](https://community.adobe.com/t5/lightroom-classic-ideas/lightroom-sdk-stack-ops/idi-p/12249578)
- [Forum Adobe : meilleur empilement automatique pour le bracketing](https://community.adobe.com/t5/lightroom-classic-ideas/p-better-auto-stacking-for-bracketing-hdr-focus-stacking-and-panoramas/idi-p/12250005)
