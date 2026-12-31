[Consulter la version EN 🇬🇧](README.md)

# HDR Bracketing pour Lightroom Classic

Un module externe pour Lightroom Classic qui range vos séquences de bracketing en piles, la
bonne vue en haut, et qui redonne à vos DNG fusionnés l'exposition de la vue centrée, et non
celle de la vue la plus sombre. Au passage, il légende chaque HDR : nombre de vues, amplitude
et durée de la séquence, lisibles par tous jusqu'à l'export.

---

## Sommaire

- [Pour qui ?](#pour-qui-)
- [Ce que ça ne fait pas](#ce-que-ça-ne-fait-pas)
- [Le défi](#le-défi)
- [La solution](#la-solution)
- [Démarrage rapide](#démarrage-rapide)
- [Installation](#installation)
- [Réglages](#réglages)
- [Structure des fichiers](#structure-des-fichiers)
- [Pour aller plus loin](#pour-aller-plus-loin)
- [FAQ](#faq)
- [Crédits](#crédits)
- [Licence](#licence)

---

## Pour qui ?

Pour les photographes qui shootent en bracketing d'exposition (AEB) et fusionnent leurs
séquences avec la Fusion HDR de Lightroom Classic :

- vous voulez que la photo affichée en haut de chaque pile soit la vue « normale » de la
  séquence, pas la plus sombre ni la plus claire ;
- vous triez, filtrez ou exportez vos photos d'après leur vitesse ou leur correction
  d'exposition, et les DNG fusionnés faussent ces valeurs ;
- vous avez des dizaines de séquences par sortie et pas envie de les empiler une par une ;
- vous publiez vos HDR et voulez que chacun dise comment il a été fait, sans le taper à la
  main.

---

## Ce que ça ne fait pas

- **Pas de fusion automatique.** La Fusion HDR reste un geste manuel, parce que ses réglages
  (alignement, suppression des fantômes) se décident pile par pile. Le plugin prépare le
  terrain avant la fusion, puis remet les métadonnées en ordre après.
- **Pas de modification des fichiers bruts.** Seuls les DNG fusionnés sont réécrits, jamais
  les vues sources.
- **Pas de devinette.** Quand une séquence n'est pas délimitée avec certitude, le plugin
  s'abstient et le dit dans son bilan. Une mauvaise vue centrée serait pire qu'aucune
  correction.

Il ne fait pas non plus le café, mais il vous laisse le temps de le boire.

---

## Le défi

Lors d'une Fusion HDR, Lightroom Classic recopie dans le `-HDR.dng` la vitesse et la correction
d'exposition de **la vue la plus sombre** de la séquence. Exemple réel, séquence de 7 vues
d'un Canon EOS-1D X :

| | Vitesse | Correction d'exposition |
| --- | :---: | :---: |
| Vue centrée de la séquence | 1/640 s | 0 |
| Vue la plus sombre | 1/5000 s | −3 |
| DNG fusionné par Lightroom | **1/5000 s** | **−3** |

Le panneau Métadonnées affiche donc −3 IL pour une image qui représente la scène entière.
Rien dans la sélection ni dans la photo active ne permet d'orienter Lightroom vers la vue
centrée : la seule voie est de corriger le DNG après la fusion.

Ce comportement est constant : 12 fusions sur 12 mesurées, dans les trois ordres de prise de vue
du boîtier. La date de prise de vue du DNG est elle aussi décalée, sur la dernière seconde de la
rafale.

Côté piles, le SDK de Lightroom ne sait pas empiler des photos déjà au catalogue. Empiler à la
main 12 séquences de 7 vues, en choisissant chaque fois la bonne photo active, devient vite
fastidieux.

L'histoire complète, des premières mesures aux choix écartés, est racontée dans
[Pourquoi ce plugin](docs/pourquoi-ce-plugin.md).

---

## La solution

Trois commandes, dans le menu Bibliothèque > Modules externes supplémentaires > HDR Bracketing,
qui suivent l'ordre du travail :

```mermaid
flowchart LR
    A[Import] --> B["Empiler les<br/>séquences"]
    B --> C["Fusion HDR<br/>à la main"]
    C --> D["Corriger les EXIF<br/>→ vue centrée<br/>+ légende du HDR"]
    A -. ou, une par une .-> F["Sélectionner la<br/>séquence suivante<br/>+ Ctrl+G"]
    F -.-> C
```

| Commande | Ce qu'elle fait |
| --- | --- |
| **Empiler les séquences de bracketing** | Détecte les séquences des dossiers affichés et empile chacune, vue centrée en haut (ou le DNG fusionné s'il existe déjà). |
| **Corriger les EXIF des HDR** | Pour chaque DNG fusionné, retrouve sa séquence et y copie la vitesse, la correction d'exposition et, au choix, la date de la vue centrée. Ajoute à sa légende le nombre de vues, l'amplitude et la durée de la séquence. Sans sélection, va chercher lui-même les `-HDR.dng` affichés. |
| **Sélectionner la séquence de bracketing suivante** | Sélectionne la prochaine séquence non empilée, vue centrée active : il ne reste qu'à taper Ctrl+G (Cmd+G sous macOS). |

**La vue centrée**, c'est l'exposition médiane de la séquence, pas « la vue à 0 IL ». Avec une
correction de +1 réglée sur le boîtier, toute la séquence est décalée : le plugin retient alors
la vue du milieu, à +1, et écrit +1 dans le DNG.

**La légende du HDR.** Chaque DNG corrigé reçoit dans sa légende (la description IPTC, reprise
à l'export et par les galeries en ligne) une phrase qui le caractérise :

> Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 2 s environ.

La phrase s'ajoute après votre propre texte, sans y toucher, et se met à jour au lieu de se
répéter quand la commande est relancée. Une séquence dont le boîtier a plafonné un côté (pose
limitée à 30 s) garde son amplitude visée, marquée d'un astérisque : « +/- 2 IL* ». La durée
va de la première vue à la fin de la dernière : c'est un minimum, le traitement interne du
boîtier n'étant enregistré nulle part. La phrase suit la langue de Lightroom. Détails dans le
[mode d'emploi](docs/mode-emploi.md#corriger-les-exif-des-hdr).

---

## Démarrage rapide

1. [Installer](#installation) le plugin et ExifTool.
2. Dans la Bibliothèque, afficher le dossier qui contient les séquences.
3. Lancer **Empiler les séquences de bracketing**, confirmer, puis ne plus toucher au clavier
   ni à la souris jusqu'au bilan.
4. Fusionner les piles qui le méritent (Photo > Fusion de photos > HDR).
5. Lancer **Corriger les EXIF des HDR** sans sélectionner de DNG : le plugin trouve seul les
   `-HDR.dng` du dossier, même rangés dans une pile repliée, et demande confirmation (voir
   [Quels DNG sont corrigés ?](#quels-dng-sont-corrigés-)). Lightroom demande ensuite de
   confirmer la relecture des métadonnées : cocher « Ne plus afficher » évite une confirmation
   par photo.

##### Quels DNG sont corrigés ?

| Au lancement | DNG traités |
| --- | --- |
| **La sélection contient des DNG** | Les DNG de la sélection, quel que soit leur nom. C'est la voie pour un DNG fusionné que vous avez renommé. |
| **Rien n'est sélectionné, ou la sélection ne contient aucun DNG** | Les DNG dont le nom se termine par **`-HDR.dng`** (ou `-HDR-2.dng`, `-HDR-3.dng`… pour une photo fusionnée plusieurs fois), dans les dossiers ou collections affichés, piles repliées comprises. Le plugin annonce combien il en a trouvé et attend votre accord avant d'écrire quoi que ce soit. |

Le nom ne sert qu'à repérer les candidats : c'est le nom que Lightroom donne à toute fusion HDR,
et le filtrer évite de faire lire par ExifTool chaque DNG du dossier. La décision finale revient
toujours aux EXIF : un `-HDR.dng` qui n'est pas une fusion HDR est compté dans « Ignorés », et
un DNG déjà corrigé dans « Déjà corrects ». Le motif n'est donc pas un réglage : il suit
Lightroom, et un nom différent se traite par la sélection.

Le détail de chaque commande, de ses bilans et de ses messages est dans le
[mode d'emploi](docs/mode-emploi.md).

---

## Installation

##### Le plugin

1. Télécharger l'archive `hdrBracketing-lrplugin-vX.Y.Z.zip` de la
   [dernière release](https://github.com/Gotcha26/lrc-hdr-bracketing/releases/latest) et la
   décompresser où vous voulez la garder. Sans release publiée, cloner le dépôt fait aussi
   l'affaire.
2. Dans Lightroom Classic : Fichier > Gestionnaire de modules externes > Ajouter, puis choisir
   le dossier `hdrBracketing.lrplugin`.

##### ExifTool

Les trois commandes ont besoin d'[ExifTool](https://exiftool.org/), qui lit les données du
bracketing et réécrit les DNG. Il n'est pas livré avec le plugin : il s'installe à part.

- **Windows** : télécharger l'archive Windows, puis renommer `exiftool(-k).exe` en
  `exiftool.exe`. Le plugin refuse la version `(-k)`, qui attend l'appui d'une touche avant de
  se fermer et bloquerait Lightroom.
- **macOS** : l'installateur officiel ou Homebrew. Le plugin cherche ExifTool dans
  `/usr/local/bin`, `/opt/homebrew/bin` et `/opt/local/bin`, car Lightroom ne voit pas le
  `PATH` de votre terminal.

Si ExifTool n'est pas trouvé tout seul, indiquez son chemin dans les [réglages](#réglages).

---

## Réglages

Dans Fichier > Gestionnaire de modules externes > HDR Bracketing. La section **À propos**
résume ce que fait le plugin, donne sa version et ouvre le mode d'emploi, la page du projet ou
les issues. La section **Réglages** :

| Réglage | Par défaut | Rôle |
| --- | :---: | --- |
| **Chemin d'ExifTool** | vide | Vide : ExifTool installé sur le système. Sinon, le fichier choisi avec **Parcourir...** ; **Vérifier** indique s'il est trouvé. |
| **Corriger aussi la date de prise de vue** | coché | Copie aussi dans le DNG la date et l'heure de la vue centrée, au centième de seconde. Lightroom y met la dernière seconde de la rafale. |

---

## Structure des fichiers

```
lrc-hdr-bracketing/
├── hdrBracketing.lrplugin/        le plugin, à ajouter dans Lightroom
│   ├── Info.lua                   déclaration du plugin et de ses menus
│   ├── StackSequences.lua         commande « Empiler les séquences de bracketing »
│   ├── SelectNextSequence.lua     commande « Sélectionner la séquence de bracketing suivante »
│   ├── FixHdrExif.lua             commande « Corriger les EXIF des HDR »
│   ├── Bracket.lua                découpage des séquences et choix de la vue centrée
│   ├── Caption.lua                phrase de légende d'un HDR (vues, amplitude, durée)
│   ├── LogFile.lua                emplacement du fichier journal
│   ├── Sequences.lua              recherche des séquences à empiler dans les dossiers
│   ├── ExifTool.lua               appels à ExifTool
│   ├── Keys.lua                   envoi du raccourci d'empilement (Windows, macOS)
│   ├── StackShortcut.applescript  raccourci d'empilement sous macOS
│   ├── PluginInfoProvider.lua     page du Gestionnaire de modules externes (à propos, réglages)
│   └── TranslatedStrings_fr.txt   interface en français
├── docs/                          documentation, en français
│   ├── pourquoi-ce-plugin.md      le besoin, les mesures, les choix
│   ├── mode-emploi.md             mode d'emploi complet
│   └── hdr-bracketing.md          mesures et notes de conception
├── README.md                      cette page, en anglais
├── LISEZMOI.md                    cette page
└── tests/lua/                     tests LuaJIT de la logique pure
```

---

## Pour aller plus loin

- [Pourquoi ce plugin](docs/pourquoi-ce-plugin.md) : le besoin de départ, ce qui a été mesuré,
  pourquoi Lightroom ne peut pas être corrigé à la source, ce qui a été écarté.
- [Mode d'emploi](docs/mode-emploi.md) : chaque commande en détail, les bilans, les messages,
  le journal, macOS.
- [Mesures et conception](docs/hdr-bracketing.md) : ce que Lightroom écrit vraiment dans un DNG
  fusionné, les critères de reconnaissance d'une séquence, les limites du SDK.

##### Développement

Les tests se lancent depuis la racine du dépôt, avec LuaJIT :

```bash
luajit tests/lua/test_hdr_bracket.lua
luajit tests/lua/test_hdr_caption.lua
luajit tests/lua/test_hdr_exiftool.lua
luajit tests/lua/test_hdr_keys.lua
```

Ils couvrent le découpage des séquences, la légende, les appels à ExifTool et la lecture de la réponse
d'`osascript`. Les commandes elles-mêmes ne se vérifient que dans Lightroom.

Pour essayer le code du dépôt sans le recopier, un lien vers le dossier du plugin dans le
dossier des modules de Lightroom suffit (Windows, jonction, sans droits d'administrateur) :

```powershell
New-Item -ItemType Junction -Path "$env:APPDATA\Adobe\Lightroom\Modules\hdrBracketing.lrplugin" -Target "<dépôt>\hdrBracketing.lrplugin"
```

Après une modification du code Lua, **Recharger le module externe** (Gestionnaire de modules
externes) suffit. Mais ce rechargement fait perdre les traductions : l'interface du plugin
repasse en anglais jusqu'au prochain redémarrage de Lightroom. Après une modification de
`TranslatedStrings_fr.txt`, ou pour vérifier les textes, redémarrer Lightroom.

La seule source du numéro de version est le tag de release `vX.Y.Z` : `Info.lua` porte `0.0.0`
dans le dépôt, et `release.yml` y injecte le numéro du tag, lance les contrôles et joint
l'archive à la release.

---

## FAQ

**Quels boîtiers sont pris en charge ?**
La détection s'appuie sur l'EXIF standard (mode d'exposition « Auto bracket », vitesse,
ouverture, sensibilité, heure). Chez Canon, le nombre de vues et l'écart de chaque vue
fournis par le boîtier rendent le découpage plus sûr, et le bracketing est aussi reconnu en
mode Manuel (M), où l'EXIF standard indique « Manuel » au lieu de « Auto bracket ». Seul un Canon EOS-1D X a été mesuré,
dans ses trois ordres de séquence : les essais sur d'autres boîtiers sont
[les bienvenus](https://github.com/Gotcha26/lrc-hdr-bracketing/issues/7).

**Et sous macOS ?**
Le code existe (raccourci Cmd+G envoyé par AppleScript) mais n'a encore jamais tourné sur un
Mac. macOS demandera deux autorisations la première fois ; le
[mode d'emploi](docs/mode-emploi.md#sous-macos) les détaille.

**Une séquence n'a pas été empilée, pourquoi ?**
Elle était incomplète, ses vues ne formaient pas une séquence certaine, ou l'une d'elles était
déjà dans une pile avec d'autres photos : cette pile vous appartient, le plugin n'y touche
pas. Le bilan compte ces vues dans « Vues bracketées laissées telles quelles » et nomme chaque
série avec [sa raison](docs/mode-emploi.md#pourquoi-une-série-est-laissée-de-côté) ; la liste
complète des fichiers est dans le [journal](docs/mode-emploi.md#le-journal).

**Faut-il que les vues sources soient dans le même dossier que le DNG ?**
Non. La correction cherche d'abord dans le dossier du DNG, puis dans tout le catalogue autour
de la date de prise de vue, piles repliées comprises. Les vues doivent en revanche être au
catalogue.

**Puis-je relancer la correction sur des DNG déjà corrigés ?**
Oui : ils apparaissent dans « Déjà corrects » et ne sont pas réécrits. Seule leur légende est
complétée si besoin.

---

## Crédits

- Développement : Gotcha (Julien Moreau).
- [ExifTool](https://exiftool.org/), de Phil Harvey, fait tout le travail de lecture et
  d'écriture des métadonnées.
- Le plugin est né dans
  [Gotcha26/PiwigoPublish-lrc-plugin](https://github.com/Gotcha26/PiwigoPublish-lrc-plugin),
  d'où son historique a été extrait. Les références `Gotcha26/PiwigoPublish-lrc-plugin#NN` des
  messages de commit renvoient à ce dépôt ; les issues HDR ont été transférées ici.

---

## Licence

GPL v3, voir [license.md](license.md).

---

##### Liens rapides :
| Ressource | Lien |
|---|---|
| Projet | https://github.com/Gotcha26/lrc-hdr-bracketing |
| Mode d'emploi | https://github.com/Gotcha26/lrc-hdr-bracketing/blob/main/docs/mode-emploi.md |
| Releases | https://github.com/Gotcha26/lrc-hdr-bracketing/releases |
| ExifTool | https://exiftool.org/ |
| Auteur | Gotcha (Julien Moreau) — https://julien-moreau.fr |
