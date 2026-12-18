# Légende des HDR fusionnés : nombre de vues, amplitude, durée

Conception courte, validée en conversation le 2026-12-18.

## Intention

Un HDR se caractérise par son nombre de vues, son amplitude et le temps qu'a pris la séquence.
Le plugin inscrit ces informations dans la légende du DNG fusionné, en une phrase lisible par
tous, qui part à l'export (Piwigo, notamment) :

> Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 4 s environ.

## Décisions

- **Champ** : la légende (`caption`, IPTC « Description »), écrite par le SDK
  (`photo:setRawMetadata("caption", …)`).
- **Moment** : dans la commande de correction EXIF, **avant** `saveMetadata`. Lightroom écrit
  alors lui-même la légende dans le DNG, ExifTool n'y touche pas (il ne réécrit que
  l'exposition et la date), et `readMetadata` la ramène telle quelle : aucune course avec la
  mise à jour différée du catalogue. Écrite après `readMetadata`, elle risquerait d'être
  écrasée par cette mise à jour, qui recopie la légende du fichier. (Révisé le 2026-12-18 à
  la rédaction du plan ; la première version disait « après ».) Aussi pour les DNG « déjà
  corrects », dont la séquence est connue. Pas pour les DNG laissés tels quels avant
  l'écriture ; un DNG dont l'enregistrement échoue ensuite garde sa légende, qui reste vraie.
- **Légende existante** : la phrase s'ajoute à la fin, sur une nouvelle ligne. Le texte de
  l'utilisateur n'est jamais modifié.
- **Relance** : une ligne commençant par la phrase du plugin (« Fusion HDR de ») est remplacée,
  jamais dupliquée.
- **Amplitude** : écart d'exposition de chaque vue à la vue centrée (par la vitesse,
  `Bracket.evDiff`). On écrit le plus grand des deux côtés.
- **Séquence asymétrique** (vues plafonnées à 30 s, par exemple −3/+2) : on respecte
  l'intention en écrivant l'amplitude visée, le plus grand côté, suivie d'un astérisque sans
  explication : « +/- 3 IL* ».
- **Durée** : minimale et indicative : heure de la dernière vue − heure de la première + temps
  de pose de la dernière. Le traitement interne du boîtier n'est pas mesurable. Si une heure
  manque, la durée est omise.
- **Langue** : la phrase passe par `LOC` comme les autres textes du plugin (français dans un
  Lightroom en français).

## Approches envisagées

1. **SDK, en fin de correction EXIF** (retenue) : le plus court et le plus sûr ; Lightroom
   gère lui-même IPTC et XMP. La légende n'atteint le fichier qu'au prochain enregistrement
   des métadonnées, sans effet sur l'export.
2. ExifTool, dans la même écriture que la correction : une écriture de moins, mais il faut
   viser `XMP-dc:Description`, IPTC et `ImageDescription`, que Lightroom concilie selon des
   règles mal connues. Écartée : fragile pour un gain faible.
3. Commande séparée « Décrire les HDR » : relançable seule, mais refait la recherche des
   sources (la partie lente) et ajoute un menu. Écartée.

## Découpage

- `Bracket.lua` : fonction pure qui, d'une séquence (`group`, `centre`), rend le nombre de
  vues, l'amplitude, l'asymétrie et la durée ; `Bracket.decide` expose la séquence (`group`)
  dans son verdict. Couverte par `tests/lua/test_hdr_bracket.lua`.
- Fonction pure de fusion de légende (retirer l'ancienne ligne du plugin, ajouter la
  nouvelle), testée elle aussi.
- `FixHdrExif.lua` : avant `saveMetadata` (ou sur un DNG déjà correct), écriture dans
  `catalog:withWriteAccessDo`. Le bilan et le journal mentionnent les légendes écrites.

## Laissé au développeur (mes choix, à revoir à la lecture)

- Amplitude arrondie au tiers d'IL, en notation photo : « +/- 2 IL », « +/- 1 1/3 IL ».
- Durée arrondie à la seconde : « en 4 s environ », « en 1 min 12 s environ » ; sous la
  seconde : « en moins d'une seconde ».
- Asymétrie : côtés différents de plus de `SYMMETRY_EV` (0,34 IL), la tolérance que
  `Bracket.lua` applique déjà à la symétrie d'une séquence. Les vitesses nominales
  (1/13 s pour 1/12,7 s) créent des écarts de quelques centièmes d'IL qui ne doivent pas
  produire d'astérisque.
- À constater dans Lightroom : la légende écrite avant `saveMetadata` survit bien à la
  correction (présente dans le fichier et dans le catalogue après relecture).
- Une ligne « Fusion HDR de » écrite à la main par l'utilisateur serait prise pour celle du
  plugin. Risque accepté.

## Hors périmètre

- Une option pour désactiver la légende (à ajouter si le besoin apparaît).
- Les DNG laissés tels quels et les séquences seulement empilées.
