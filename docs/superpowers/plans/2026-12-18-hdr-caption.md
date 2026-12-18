# Légende des HDR fusionnés — plan de mise en œuvre

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal :** la commande « Corriger les EXIF des HDR » ajoute à la légende de chaque DNG fusionné
une phrase comme « Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 2 s environ. »

**Architecture :** le calcul (nombre de vues, amplitude, asymétrie, durée) est une fonction pure
de `Bracket.lua`. La mise en phrase et la fusion avec la légende existante vivent dans un nouveau
module pur, `Caption.lua`, qui reçoit les gabarits de texte en paramètre : les tests n'ont donc
pas besoin de `LOC`. `FixHdrExif.lua` assemble le tout et écrit la légende par le SDK **avant**
`saveMetadata`.

**Tech Stack :** Lua 5.1 (SDK Lightroom Classic), tests `luajit` sans bouchon Lightroom.

**Spec :** [docs/superpowers/specs/2026-12-18-hdr-caption-design.md](../specs/2026-12-18-hdr-caption-design.md)

## Contraintes globales

- Travailler sur une branche `feat/hdr-caption`, créée depuis `main` avant la tâche 1.
- `Bracket.lua` et `Caption.lua` n'importent rien de Lightroom (pas d'`import`, pas de `LOC`).
- Textes : clé `$$$/HdrBracketing/Caption/...`, valeur anglaise dans le code, traduction dans
  `TranslatedStrings_fr.txt`. Phrase française exacte : `Fusion HDR de ^1 vues`,
  `amplitude de +/- ^1 IL`, `en ^1 environ`, `en moins d'une seconde`.
- Champ écrit : `caption`, par `photo:setRawMetadata`, dans `catalog:withWriteAccessDo`.
- Le texte de l'utilisateur n'est jamais modifié : seules les lignes commençant par le début de
  la phrase du plugin (« Fusion HDR de ») sont remplacées.
- Commentaires du code en anglais, comme le reste du plugin ; documentation en français.
- Tests : `luajit tests/lua/test_<nom>.lua` depuis la racine. Ils affichent `N/N passed` et
  sortent en code 1 en cas d'échec. La CI (`release.yml`) lance tous les `tests/lua/test_*.lua`
  et compile tous les `hdrBracketing.lrplugin/*.lua`.

## Points de vigilance

1. **Légende existante avec des fins de ligne `\r\n` ou des lignes vides en fin** : le texte de
   l'utilisateur est conservé tel quel (même séparateur), et la phrase est ajoutée sur une seule
   nouvelle ligne. → tests de la tâche 2.
2. **Relance de la commande** : pas de doublon, et pas d'écriture quand la légende est déjà la
   bonne. → test d'idempotence de la tâche 2, comparaison avant écriture dans la tâche 3.
3. **Vues sans heure ou sans vitesse** : la phrase perd sa durée ou son amplitude, sans plantage.
   → tests de la tâche 1.
4. **`LOC` sans argument dans Lightroom** : les gabarits doivent garder leurs `^1` intacts
   jusqu'à `Caption.sentence`. → vérification dans Lightroom, tâche 3.
5. **Échec de l'écriture de la légende** (délai d'accès au catalogue dépassé, par exemple) : il
   ne doit pas empêcher la correction EXIF. Il est consigné dans le journal. → `pcall`, tâche 3.

---

### Task 1: résumé d'une séquence dans `Bracket.lua`

**Fichiers :**
- Modifier : `hdrBracketing.lrplugin/Bracket.lua` (`Bracket.decide`, plus une nouvelle fonction)
- Tests : `tests/lua/test_hdr_bracket.lua` (ajouts avant la ligne `print(...passed)`)

**Interfaces :**
- Produit : `Bracket.summary(group, centre) -> { count = number, amplitude = number|nil, asymmetric = boolean, duration = number|nil }`.
  `amplitude` est en IL, non arrondie : le plus grand des deux écarts, côté sombre et côté
  clair (`Bracket.evDiff(f.shutter, centre.shutter)`). `nil` si une vitesse manque.
  `asymmetric` est vrai quand les deux côtés diffèrent de plus de `SYMMETRY_EV`.
  `duration` est en secondes : heure de la dernière vue − heure de la première + vitesse de la
  dernière, vues triées par heure. `nil` si une heure ou la vitesse de la dernière vue manque.
- Produit : les verdicts `fix` et `already_correct` de `Bracket.decide` portent en plus
  `group` (la liste des vues de la séquence).

- [ ] **Étape 1 : écrire les tests qui échouent**

```lua
-- Caption summary ---------------------------------------------------------------
local function summaryOf(seq)
    local v = decide(seq)
    return v.group and Bracket.summary(v.group, v.centre) or {}
end
-- round(x, 3): nearest third; round(x, 100): nearest hundredth (division keeps exact literals)
local function round(x, perUnit) return x and math.floor(x * perUnit + 0.5) / perUnit end

check("summary A: count", summaryOf(A).count, 7)
check("summary A: amplitude", round(summaryOf(A).amplitude, 3), 3)
check("summary A: symmetric", summaryOf(A).asymmetric, false)
check("summary A: duration", round(summaryOf(A).duration, 100), 1.98)
check("summary B: amplitude", round(summaryOf(B).amplitude, 3), 2)
check("summary B: 1/13 s is not an asymmetry", summaryOf(B).asymmetric, false)
check("summary D: shifted sequence", round(summaryOf(D).amplitude, 3), 2)
check("summary long exposure: duration", round(summaryOf(longExposure).duration, 1), 101)
check("summary already_correct carries the group",
    #(decide(withDng(A, { shutter = 0.0015625, bias = 0, time = 37.84 })).group or {}), 7)

local cappedVerdict = Bracket.decide(cappedDng(), cappedShoot(30), { fixDate = true })
local cappedSummary = Bracket.summary(cappedVerdict.group, cappedVerdict.centre)
check("summary capped: intended amplitude", round(cappedSummary.amplitude, 3), 2)
check("summary capped: asymmetric", cappedSummary.asymmetric, true)
check("summary capped: duration", round(cappedSummary.duration, 100), 97.25)

local noTime = copy(A)
noTime.frames[3].time = nil
check("summary: a missing time drops the duration",
    Bracket.summary(noTime.frames, noTime.frames[1]).duration, nil)
local noShutter = copy(A)
noShutter.frames[5].shutter = nil
check("summary: a missing shutter drops the amplitude",
    Bracket.summary(noShutter.frames, noShutter.frames[1]).amplitude, nil)
```

Les tests de la séquence plafonnée doivent venir **après** la définition de `cappedDng` et
`cappedShoot` dans le fichier.

- [ ] **Étape 2 : lancer les tests et constater l'échec**

Commande : `luajit tests/lua/test_hdr_bracket.lua`
Attendu : une erreur `attempt to call field 'summary'`, ou des `FAIL summary ...`.

- [ ] **Étape 3 : écrire `Bracket.summary` et ajouter `group = group` aux deux verdicts de `Bracket.decide`**

`Bracket.summary` ne doit pas supposer la liste triée : elle trie une copie par heure
(`sortedByTime` plante sur une heure `nil`, donc on vérifie d'abord que toutes les heures sont
là, et sinon la durée vaut `nil`). Mettre à jour le commentaire d'en-tête du fichier.

- [ ] **Étape 4 : lancer tous les tests**

Commande : `for t in tests/lua/test_*.lua; do luajit "$t" || break; done`
Attendu : chaque fichier affiche `N/N passed`.

- [ ] **Étape 5 : valider (commit)**

```bash
git add hdrBracketing.lrplugin/Bracket.lua tests/lua/test_hdr_bracket.lua
git commit -m "feat: summarise a bracket sequence: frames, range, duration"
```

---

### Task 2: module `Caption.lua` (mise en phrase et fusion)

**Fichiers :**
- Créer : `hdrBracketing.lrplugin/Caption.lua`
- Créer : `tests/lua/test_hdr_caption.lua` (même style que `test_hdr_bracket.lua` : `dofile`,
  `check`, ligne `N/N passed`, `os.exit(1)` en cas d'échec)

**Interfaces :**
- Consomme : le résumé produit par `Bracket.summary` (tâche 1).
- Produit, avec `words` = table de gabarits `{ lead, amplitude, duration, underOneSecond, seconds, minutes, minutesSeconds }` où `^1` et `^2` sont des emplacements :
  - `Caption.amplitudeText(ev) -> string` : arrondi au tiers d'IL le plus proche, `"3"`, `"1 1/3"`, `"2/3"`, `"2 2/3"`.
  - `Caption.durationText(seconds, words) -> string` : arrondi à la seconde. Si la valeur brute, avant arrondi, est sous 1 s,
    `words.underOneSecond` tel quel ; sous 60 s, `seconds` ; minutes rondes, `minutes` ;
    sinon `minutesSeconds`. Le résultat est passé dans `words.duration`, sauf pour
    `underOneSecond`, qui est une expression complète.
  - `Caption.sentence(summary, words) -> string` : `lead`, puis `", "` amplitude (avec `"*"`
    accolé si `asymmetric`), puis `", "` durée, puis `"."`. Chaque partie manque si sa
    valeur est `nil`.
  - `Caption.marker(words) -> string` : le texte de `words.lead` avant `^1` (`"Fusion HDR de "`).
  - `Caption.merge(existing, sentence, marker) -> string` : retire de `existing` toutes les
    lignes qui commencent par `marker` et les lignes vides en fin de texte, puis ajoute
    `sentence` sur une nouvelle ligne. Le séparateur est le premier trouvé dans `existing`
    (`\r\n`, `\r` ou `\n`, par défaut `\n`). Si `existing` est `nil` ou vide, rend `sentence`.

- [ ] **Étape 1 : écrire les tests qui échouent**

Gabarits français utilisés par les tests (les mêmes que la traduction) :

```lua
local FR = {
    lead = "Fusion HDR de ^1 vues", amplitude = "amplitude de +/- ^1 IL",
    duration = "en ^1 environ", underOneSecond = "en moins d'une seconde",
    seconds = "^1 s", minutes = "^1 min", minutesSeconds = "^1 min ^2 s",
}
local S = "Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 2 s environ."

check("amplitude whole", Caption.amplitudeText(2.966), "3")
check("amplitude thirds", Caption.amplitudeText(1.3333), "1 1/3")
check("amplitude two thirds", Caption.amplitudeText(0.6667), "2/3")
check("amplitude 2 2/3", Caption.amplitudeText(2.6667), "2 2/3")
check("duration under a second", Caption.durationText(0.77, FR), "en moins d'une seconde")
check("duration seconds", Caption.durationText(1.98, FR), "en 2 s environ")
check("duration minutes", Caption.durationText(97.25, FR), "en 1 min 37 s environ")
check("duration round minutes", Caption.durationText(120.2, FR), "en 2 min environ")
check("sentence full", Caption.sentence({ count = 7, amplitude = 2.966, asymmetric = false, duration = 1.98 }, FR), S)
check("sentence asymmetric",
    Caption.sentence({ count = 7, amplitude = 2, asymmetric = true, duration = 97.25 }, FR),
    "Fusion HDR de 7 vues, amplitude de +/- 2 IL*, en 1 min 37 s environ.")
check("sentence without amplitude nor duration",
    Caption.sentence({ count = 5, asymmetric = false }, FR), "Fusion HDR de 5 vues.")
check("marker", Caption.marker(FR), "Fusion HDR de ")

local M = "Fusion HDR de "
check("merge empty", Caption.merge("", S, M), S)
check("merge nil", Caption.merge(nil, S, M), S)
check("merge appends", Caption.merge("Le pont au matin", S, M), "Le pont au matin\n" .. S)
check("merge replaces its own line",
    Caption.merge("Le pont au matin\nFusion HDR de 5 vues.", S, M), "Le pont au matin\n" .. S)
check("merge is idempotent", Caption.merge(Caption.merge("Le pont", S, M), S, M), "Le pont\n" .. S)
check("merge keeps CRLF", Caption.merge("Ligne 1\r\nLigne 2\r\n\r\n", S, M), "Ligne 1\r\nLigne 2\r\n" .. S)
check("merge only its own lines",
    Caption.merge("Fusion HDR de 7 vues.\nUn HDR réussi", S, M), "Un HDR réussi\n" .. S)
```

- [ ] **Étape 2 : lancer les tests et constater l'échec**

Commande : `luajit tests/lua/test_hdr_caption.lua`
Attendu : une erreur `cannot open hdrBracketing.lrplugin/Caption.lua`.

- [ ] **Étape 3 : écrire `Caption.lua` avec les cinq fonctions ci-dessus**

Substitution des `^1`/`^2` par `gsub` avec une fonction (une valeur contenant `%` ne doit pas
être interprétée). Commentaire d'en-tête : module pur, gabarits fournis par l'appelant, couvert
par `tests/lua/test_hdr_caption.lua`.

- [ ] **Étape 4 : lancer tous les tests**

Commande : `for t in tests/lua/test_*.lua; do luajit "$t" || break; done`
Attendu : chaque fichier affiche `N/N passed`.

- [ ] **Étape 5 : valider (commit)**

```bash
git add hdrBracketing.lrplugin/Caption.lua tests/lua/test_hdr_caption.lua
git commit -m "feat: word the HDR caption and merge it with the user's own"
```

---

### Task 3: écriture de la légende dans la correction EXIF, textes et documentation

**Fichiers :**
- Modifier : `hdrBracketing.lrplugin/FixHdrExif.lua` (`processDng`, `report`, boucle principale)
- Modifier : `hdrBracketing.lrplugin/TranslatedStrings_fr.txt`
- Modifier : `docs/mode-emploi.md` (section « Corriger les EXIF des HDR » et tableau du bilan),
  `docs/hdr-bracketing.md` (sous « Le plugin HDR Bracketing »), `README.md` (seulement s'il
  décrit ce que fait la correction)

**Interfaces :**
- Consomme : `Bracket.summary(group, centre)`, `verdict.group` (tâche 1) ; `Caption.sentence`,
  `Caption.marker` et `Caption.merge` (tâche 2).

- [ ] **Étape 1 : gabarits localisés**

Dans `FixHdrExif.lua`, une fonction `captionWords()` qui rend la table `words` construite avec
`LOC` **sans argument**. Clés et valeurs anglaises :
`$$$/HdrBracketing/Caption/Lead=HDR merge of ^1 frames`,
`.../Caption/Amplitude=range of +/- ^1 EV`, `.../Caption/Duration=shot in about ^1`,
`.../Caption/UnderOneSecond=shot in under a second`, `.../Caption/Seconds=^1 s`,
`.../Caption/Minutes=^1 min`, `.../Caption/MinutesSeconds=^1 min ^2 s`.
Traductions françaises dans `TranslatedStrings_fr.txt` : celles des contraintes globales, plus
`^1 s`, `^1 min`, `^1 min ^2 s`. Ajouter aussi
`$$$/HdrBracketing/Report/Captioned=Captions written: ^1` → `Légendes écrites : ^1`.

- [ ] **Étape 2 : `writeCaption(catalog, photo, verdict) -> boolean` dans `FixHdrExif.lua`**

Elle construit la phrase (`Bracket.summary(verdict.group, verdict.centre)`, puis
`Caption.sentence`), lit `photo:getFormattedMetadata("caption")`, fusionne avec
`Caption.merge(existing, sentence, Caption.marker(words))`. Elle n'écrit que si le résultat
diffère de la légende existante (`nil` compte comme `""`), par
`catalog:withWriteAccessDo(TITLE, function() photo:setRawMetadata("caption", new) end, { timeout = 10 })`.
Tout le corps est sous `LrTasks.pcall`. Un échec est consigné (`log:info("    caption: " .. ...)`)
et la fonction rend `false`. Un succès consigne la phrase et rend `true`.

- [ ] **Étape 3 : appel dans `processDng`**

Juste après le journal du verdict, et avant le retour anticipé `if verdict.status ~= "fix"`,
appeler `writeCaption` quand le statut est `fix` ou `already_correct`. Le DNG « fix » reçoit
donc sa légende **avant** `saveMetadata`, qui l'écrit dans le fichier ; `readMetadata` la
ramène ensuite. `processDng` rend un 4e résultat, `captioned` (booléen), rangé dans le résultat
de la boucle principale (`captioned = captioned`).

- [ ] **Étape 4 : bilan**

`report` compte les résultats `captioned` et ajoute la ligne
`Légendes écrites : N` après « Déjà corrects » quand N > 0.

- [ ] **Étape 5 : vérification de syntaxe et tests**

Commandes :
`for f in hdrBracketing.lrplugin/*.lua; do luajit -b "$f" /dev/null || echo "ERREUR $f"; done`
`for t in tests/lua/test_*.lua; do luajit "$t" || break; done`
Attendu : aucune ligne `ERREUR`, et `N/N passed` pour chaque fichier.

- [ ] **Étape 6 : documentation**

`mode-emploi.md` : un paragraphe dans « Corriger les EXIF des HDR ». Il donne l'exemple de
phrase et précise : ajoutée à la fin de la légende, sur sa propre ligne ; remplacée à chaque
passage ; « IL* » pour une séquence plafonnée, avec l'amplitude visée ; durée minimale, qui
ne compte pas le traitement interne du boîtier. Ajouter une ligne « Légendes écrites : N » au
tableau du bilan. `hdr-bracketing.md` : une puce qui renvoie à la conception
(`docs/superpowers/specs/2026-12-18-hdr-caption-design.md`) et qui note pourquoi la légende
est écrite avant `saveMetadata`.

- [ ] **Étape 7 : valider (commit)**

```bash
git add hdrBracketing.lrplugin/FixHdrExif.lua hdrBracketing.lrplugin/TranslatedStrings_fr.txt docs README.md
git commit -m "feat: write the frame count, range and duration of a merged HDR in its caption"
```

- [ ] **Étape 8 : recette dans Lightroom Classic (par l'utilisateur)**

Sur des copies, vérifier les points suivants :
- un DNG à corriger, légende vide : phrase présente dans le catalogue après relecture, et dans
  le fichier (`exiftool -XMP-dc:Description fichier.dng`) ;
- un DNG avec une légende personnelle : le texte de l'utilisateur est conservé, suivi de la
  phrase sur une nouvelle ligne ;
- une relance : pas de doublon, « Légendes écrites » absent du bilan ;
- une séquence plafonnée à 30 s : « +/- 2 IL* » ;
- un export JPEG : la phrase figure dans la description ;
- `HdrBracketing.log` : la phrase écrite pour chaque DNG, sans `^1` resté tel quel ;
- avec « Écrire automatiquement les modifications dans XMP » **activé** (Paramètres du
  catalogue > Métadonnées) : quelques secondes après la fin, `exiftool -ExposureTime
  -ExposureCompensation fichier.dng` donne toujours les valeurs de la vue centrée. Une écriture
  automatique déclenchée par la légende ne doit pas avoir réécrit celles de la vue la plus
  sombre (relecture finale de la branche, point Important 3).
