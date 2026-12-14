# HDR Bracketing — module externe pour Lightroom Classic

Un module externe pour Lightroom Classic qui aide à traiter les séquences de bracketing
d'exposition :

- **Empiler les séquences** de bracketing, avec la vue centrée en haut de chaque pile.
- **Corriger les EXIF des DNG fusionnés** (Fusion HDR de Lightroom) pour qu'ils portent
  l'exposition de la vue centrée de leur séquence, et non celle de la première vue.
- **Sélectionner la séquence suivante**, pour enchaîner la fusion à la main.

L'interface est en anglais et en français.

## Installation

1. Télécharger l'archive `hdrBracketing-lrplugin-vX.Y.Z.zip` de la
   [dernière release](https://github.com/Gotcha26/lrc-hdr-bracketing/releases/latest) et la
   décompresser.
2. Dans Lightroom Classic : Fichier > Gestionnaire de modules externes > Ajouter, puis choisir
   le dossier `hdrBracketing.lrplugin`.
3. Installer [ExifTool](https://exiftool.org/) : le plugin utilise celui du système, ou le
   chemin indiqué dans ses réglages (Gestionnaire de modules externes).

Les commandes se trouvent dans Bibliothèque > Modules externes supplémentaires.

## Documentation

[docs/hdr-bracketing.md](docs/hdr-bracketing.md) rassemble les mesures, la conception et le
mode d'emploi.

## Développement

Les tests se lancent depuis la racine du dépôt, avec LuaJIT :

```
luajit tests/lua/test_hdr_bracket.lua
luajit tests/lua/test_hdr_exiftool.lua
luajit tests/lua/test_hdr_keys.lua
```

Ils couvrent le regroupement des séquences, les appels à ExifTool et la lecture de la réponse
d'`osascript` ; les commandes elles-mêmes ne se vérifient que dans Lightroom.

**Version** : la seule source est le tag de release `vX.Y.Z`. `Info.lua` porte `0.0.0` dans le
dépôt ; le flux `release.yml` y injecte le numéro du tag, lance les contrôles et joint l'archive
à la release.

## Origine

Ce plugin est né dans
[Gotcha26/PiwigoPublish-lrc-plugin](https://github.com/Gotcha26/PiwigoPublish-lrc-plugin),
d'où son historique a été extrait. Les références `Gotcha26/PiwigoPublish-lrc-plugin#NN` des
messages de commit renvoient aux issues et pull requests de ce dépôt ; les issues HDR ont depuis
été transférées ici, et leurs anciennes adresses redirigent vers les nouvelles.

## Licence

GPL v3, voir [license.md](license.md).
