# Pourquoi ce plugin : la Fusion HDR de Lightroom Classic écrit l'exposition de la vue la plus sombre

Après une Fusion HDR, Lightroom Classic affiche pour le DNG fusionné une vitesse et une
correction d'exposition qui ne correspondent pas à l'image obtenue. Ce document raconte comment
le problème a été constaté, mesuré, puis contourné, et pourquoi l'empilement des séquences de
bracketing s'est ajouté en chemin.

---

## Questions auxquelles ce document répond

- Pourquoi mon DNG fusionné en HDR affiche-t-il −2 ou −3 IL de correction d'exposition dans
  Lightroom ?
- Pourquoi la vitesse d'obturation d'une Fusion HDR est-elle celle de la photo la plus sombre ?
- Quelle date de prise de vue Lightroom donne-t-il à un `-HDR.dng` ?
- Peut-on choisir la photo dont Lightroom reprend les EXIF lors d'une Fusion HDR ?
- Comment empiler automatiquement des séquences de bracketing dans Lightroom Classic, avec la
  bonne vue en haut de la pile ?
- Pourquoi un plugin Lightroom ne peut-il pas créer de pile lui-même ?

---

## Le constat

Le point de départ est une habitude de photographe : shooter en bracketing d'exposition
automatique (AEB), ici des séquences de 7 vues d'un Canon EOS-1D X, puis les fusionner avec
Photo > Fusion de photos > HDR.

L'image fusionnée est belle. Ses métadonnées, elles, sont fausses. Dans le panneau Métadonnées,
le DNG affiche par exemple 1/5000 s et −3 IL de correction d'exposition, alors que la scène a
été mesurée à 1/640 s et 0. Résultat :

- un tri, un filtre ou une recherche sur la vitesse ou la correction d'exposition range les
  HDR parmi les photos sous-exposées ;
- les EXIF publiés avec la photo, sur une galerie ou un réseau, annoncent une exposition qui
  n'a rien à voir avec l'image ;
- la date de prise de vue du DNG ne correspond à aucune des vues de la séquence.

On attendait que le DNG porte les valeurs de la **vue centrée** de la séquence, celle que
le boîtier a exposée comme la vue « normale ».

---

## Ce qui a été mesuré

Pour ne pas bâtir sur une impression, 12 fusions ont été faites avec Lightroom Classic 16.0
sous Windows, à partir de 12 séquences de 7 vues, puis lues avec ExifTool. Le verdict est
constant, 12 fois sur 12 :

| Champ du DNG fusionné | Ce que Lightroom y écrit |
| --- | --- |
| Vitesse d'obturation | celle de la vue la plus sombre |
| Correction d'exposition | celle de la vue la plus sombre |
| Date et heure de prise de vue | la dernière seconde de la rafale |
| Nom d'origine conservé | celui de la vue la plus sombre |
| Nom du fichier | celui de la photo active au moment de la fusion, suffixé `-HDR` |
| Données propriétaires du boîtier | absentes |

Exemple, une séquence à f/4,5 et 200 ISO :

| | Vitesse | Correction | Heure |
| --- | :---: | :---: | :---: |
| Vue centrée | 1/640 s | 0 | 15:39:37,84 |
| Vue la plus sombre | 1/5000 s | −3 | 15:39:38,09 |
| DNG fusionné | 1/5000 s | −3 | 15:39:39,12 |

Lightroom ne calcule rien : il recopie la vue la plus sombre, où qu'elle soit dans la séquence.
Des contre-essais dans les trois ordres de prise de vue du boîtier (0, −, + ; −, 0, + ; +, 0, −)
donnent le même résultat.

Le détail complet des mesures est dans [mesures et conception](hdr-bracketing.md).

---

## Pourquoi on ne peut pas corriger à la source

La première idée était d'orienter Lightroom au moment de la fusion. Peine perdue :

- **La photo active ne change rien.** Elle donne son nom au DNG, mais pas sa vitesse ni sa
  correction d'exposition.
- **La sélection non plus.** Rien dans la façon de choisir les vues ne mène Lightroom vers la
  vue centrée.
- **Le catalogue est verrouillé sur ces champs.** Ni l'utilisateur ni un plugin ne peuvent y
  modifier la vitesse ou la correction d'exposition : elles viennent du fichier.

Il reste une seule voie : **corriger le DNG après la fusion**, puis faire relire ses
métadonnées par Lightroom. Encore faut-il le faire dans le bon ordre. Corrigé directement sur
le disque, un DNG déjà au catalogue passe en « Conflit de métadonnées » ; l'ordre qui
fonctionne est : Lightroom enregistre ses métadonnées dans le fichier, ExifTool corrige,
Lightroom relit. Le plugin applique exactement cette séquence.

---

## Qu'est-ce que la vue centrée ?

Une précision s'est imposée en route : la vue centrée n'est **pas** « la vue à 0 IL ». Avec une
correction de +1 réglée sur le boîtier, toute la séquence est décalée : sa vue du milieu est à
+1, et c'est +1 qu'il faut écrire dans le DNG, pas 0.

Le plugin retient donc la vue d'**exposition médiane** de la séquence. Chez Canon, il vérifie en
plus que le boîtier la désigne bien comme le centre de la séquence ; en cas de désaccord, il
s'abstient.

---

## Le second irritant : empiler les séquences

Retrouver les vues sources d'un DNG suppose de savoir découper les séquences. Une fois ce
découpage acquis, un autre besoin est apparu : **ranger chaque séquence dans une pile, la vue
centrée en haut**, pour que la Bibliothèque montre une vue lisible par séquence au lieu de sept.

L'empilement automatique de Lightroom se règle sur un simple écart de temps entre les photos :
il ne reconnaît pas une séquence de bracketing et ne choisit pas la vue du haut. À la main, il faut sélectionner chaque séquence, choisir la bonne
photo active, puis taper Ctrl+G : fastidieux dès quelques dizaines de séquences.

Le SDK de Lightroom ne permet pas à un plugin d'empiler des photos déjà au catalogue, une
limite discutée de longue date sur les forums d'Adobe. Le plugin fait donc ce que ferait
l'utilisateur : il sélectionne la séquence, met la vue centrée en photo active et envoie le
raccourci d'empilement à Lightroom. Un raccourci plutôt qu'un nom de menu, parce que les menus
changent avec la langue de l'interface. Et pour qui préfère garder la main, une commande se
contente de sélectionner la séquence suivante.

---

## Ce qui a été écarté

- **La fusion automatique.** Les réglages d'une Fusion HDR (alignement, suppression des
  fantômes) se décident pile par pile : le plugin prépare la fusion et nettoie après, sans
  jamais la faire à votre place.
- **Les approximations.** Une séquence incomplète, ambiguë ou contredite par le boîtier n'est
  ni empilée ni utilisée pour corriger un DNG. Une mauvaise vue centrée serait pire qu'aucune
  correction.
- **Livrer ExifTool avec le plugin.** ExifTool s'installe à part, depuis
  [son site officiel](https://exiftool.org/).

---

## Le résultat

Trois commandes, dans l'ordre du travail : empiler les séquences, fusionner à la main, corriger
les EXIF des DNG fusionnés. Le [LISEZMOI](../LISEZMOI.md) les présente, le
[mode d'emploi](mode-emploi.md) les détaille.

---

##### Sources :
| Ressource | Lien |
|---|---|
| Adobe : Fusion HDR dans Lightroom Classic | https://helpx.adobe.com/lightroom-classic/help/hdr-photo-merge.html |
| Forum Adobe : empiler par le SDK | https://community.adobe.com/t5/lightroom-classic-discussions/can-i-stack-existing-photos-in-the-with-the-lr-sdk/td-p/9538976 |
| Forum Adobe : opérations de pile dans le SDK | https://community.adobe.com/t5/lightroom-classic-ideas/lightroom-sdk-stack-ops/idi-p/12249578 |
| Forum Adobe : meilleur empilement automatique pour le bracketing | https://community.adobe.com/t5/lightroom-classic-ideas/p-better-auto-stacking-for-bracketing-hdr-focus-stacking-and-panoramas/idi-p/12250005 |
