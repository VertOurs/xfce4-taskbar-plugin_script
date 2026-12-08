# Audit initial du dépôt (avant réécriture)

> Objet audité : `main` au commit `baf423c` (tag distant `v1.0.0`, 18/09/2026).
> Date de l'audit : 08/12/2026.
> Ce document fige l'état **avant** la réécriture. La relecture finale du dépôt réécrit se trouve dans [`../REVIEW.md`](../REVIEW.md).

## 1. Résumé

Le dépôt contient un script Bash de 41 lignes qui compile et installe
[xfce4-docklike-plugin](https://docs.xfce.org/panel-plugins/xfce4-docklike-plugin/start)
sur les distributions Debian et dérivées.

Verdict en une phrase : **le script ne fonctionne plus en 2026**, et il
produisait déjà, avant cela, une installation que le panneau Xfce de Debian
et d'Ubuntu ne chargeait pas.

| Axe | Note | Commentaire court |
|---|---|---|
| Pertinence du besoin en 2026 | Partielle | Le paquet est désormais officiel presque partout ; le besoin subsiste sur les LTS (Debian 12, Ubuntu 22.04/24.04, Mint 21/22) et Mageia 9. |
| Fonctionnement | Cassé | `./autogen.sh` n'existe plus en amont depuis la version 0.5.1. |
| Sécurité | Faible | Code amont non épinglé compilé puis installé en root, chemin `/tmp` prévisible, aucun contrôle d'intégrité. |
| Qualité du code | Correcte en surface | `set -euo pipefail`, variables entre guillemets, ShellCheck propre ; mais logique métier fausse. |
| Infrastructure du dépôt | Minimale | Une CI ShellCheck, aucun test, actions non épinglées, pas de permissions minimales. |

## 2. Méthode

- Lecture intégrale des 6 fichiers suivis et de l'historique git (8 commits).
- Exécution réelle du script dans des conteneurs `ubuntu:24.04` (preuves en section 4).
- Lecture du code amont : `meson.build`, `configure.ac`, `NEWS` des versions
  0.4.0 à 0.5.1, et du chargeur de greffons de `xfce4-panel` 4.18.6 et 4.20.0
  (miroir officiel `github.com/xfce-mirror`).
- Vérification de la disponibilité du paquet par distribution (sources en section 8).

**Limites.** Depuis l'environnement d'audit, les miroirs Debian, Fedora,
openSUSE, Mageia, Solus et Arch n'étaient pas joignables. Ces informations
viennent donc de recherches web (pages de paquets, traqueurs, listes de
diffusion). Elles sont marquées « non vérifié » quand aucune source primaire
n'a pu être lue.

## 3. Raison d'être et actualité en 2026

### 3.1 Le problème d'origine (décembre 2023)

En 2023, xfce4-docklike-plugin n'était empaqueté ni par Debian ni par
Ubuntu. La seule voie était de compiler les sources, ce qui demande de
connaître une dizaine de paquets `-dev`. Le script automatisait cela.

### 3.2 Ce qui a changé depuis

| Distribution | Paquet officiel ? | Version constatée | Source |
|---|---|---|---|
| Debian 12 bookworm | Non | - | Premier envoi dans Debian le 09/03/2025 (0.4.3-1), après la sortie de bookworm |
| Debian 13 trixie | **Oui** | 0.4.3-1 | packages.debian.org |
| Debian forky / sid | **Oui** | 0.5.x | packages.debian.org |
| Ubuntu 22.04 / 24.04 LTS | Non (PPA `xubuntu-dev/extras` seulement) | - | Launchpad ; vérifié en conteneur 24.04 (`apt-cache policy` vide) |
| Ubuntu 25.04 et suivantes | **Oui** (universe) | 0.5.1-2 en 26.04 | Launchpad ; vérifié en conteneur 26.04 |
| Linux Mint 21 / 22 | Non (base Ubuntu 22.04 / 24.04) | - | Déduit de la base Ubuntu |
| Arch Linux | **Oui** (`extra`) | 0.5.1-1 | archlinux.org ; le paquet AUR homonyme a été supprimé, il reste `xfce4-docklike-plugin-git` |
| Fedora 43 / 44 / rawhide | **Oui** | 0.5.1 | packages.fedoraproject.org |
| openSUSE Tumbleweed | **Oui** (openSUSE:Factory) | 0.5.1 | build.opensuse.org |
| openSUSE Leap 15.6 | **Oui** (dépôt Backports / Package Hub) | 0.4.3 | packagehub.suse.com |
| Mageia cauldron (futur 10) | **Oui** | 0.5.1 | Repology |
| Mageia 9 | Non | - | Entré dans cauldron en 12/2023, après la sortie de Mageia 9. Présence dans le dépôt communautaire MLO : **non vérifiée** (hôte injoignable) |
| Solus | **Oui** | 0.5.0 | `getsolus/packages`, fichier `package.yml` |
| AerynOS | Non, et **aucun Xfce** | - | `AerynOS/recipes` : ni `xfce4-panel`, ni `libxfce4ui` |

### 3.3 Conclusion sur l'actualité

Le besoin **existe encore, mais il a changé de nature** :

- là où le paquet est officiel, compiler est une mauvaise pratique
  (fichiers hors gestionnaire de paquets, pas de mises à jour, conflits futurs) ;
- là où il ne l'est pas (Debian 12, Ubuntu LTS et dérivées, Mageia 9), ce sont
  justement des systèmes dont les bibliothèques Xfce sont trop anciennes pour
  les versions récentes du greffon (voir 4.2). Il faut choisir la bonne version
  amont, ce que le script ne fait pas.

Un outil utile en 2026 doit donc **d'abord chercher le paquet officiel**, puis
proposer une source tierce connue, et ne compiler qu'en dernier recours, avec
la version compatible.

## 4. Constats vérifiés par exécution

Toutes les commandes ont été lancées dans un conteneur `ubuntu:24.04` neuf.

### 4.1 Le test de connexion échoue alors qu'Internet fonctionne

```text
== 1) original script as-is (ping check)
Error: no internet connection.
exit=1
```

L'environnement d'audit passe par un proxy HTTPS : `apt` et `git` fonctionnent,
mais l'ICMP est filtré. C'est aussi le cas de nombreux réseaux d'entreprise,
de VPN et de conteneurs. Le test bloque donc des utilisateurs qui ont bien
accès au réseau.

### 4.2 Le script est cassé contre l'amont actuel

En retirant le test `ping` (et en clonant le miroir GitHub officiel, dont les
objets git sont identiques) :

```text
Cloning into '/tmp/xfce4-docklike-plugin'...
/tmp/orig_noping.sh: line 33: ./autogen.sh: No such file or directory
exit=127
```

Cause : le `NEWS` amont de la 0.5.1 (02/03/2026) indique « Remove autotools
build ». Le script clone la branche `master` sans version fixée et suppose
autotools.

Même avant cette suppression, le script était déjà incompatible avec les
versions 0.4.3 et 0.5.0 sur sa cible principale : ces versions exigent
`libxfce4windowing-0 >= 4.19.4`, absente de Debian 12 et présente en 4.19.3
seulement dans Ubuntu 24.04 (constaté : `apt-cache policy libxfce4windowing-0-dev`
donne `4.19.3-1build1`). La dernière version compilable sur ces systèmes est la
**0.4.2** (libwnck, autotools).

### 4.3 Même compilé, le greffon est installé au mauvais endroit

En forçant la version 0.4.2, la compilation réussit, mais :

```text
/usr/share/xfce4/panel/plugins/docklike.desktop
/usr/lib/xfce4/panel/plugins/libdocklike.so            <- installé ici
/usr/lib/x86_64-linux-gnu/xfce4/panel/plugins          <- le panneau cherche ici
```

`--prefix=/usr` sans `--libdir` place le module dans `/usr/lib`. Or Debian et
Ubuntu utilisent le multiarch, et `xfce4-panel` 4.18 ne cherche les modules que
dans son propre `LIBDIR` (`panel/panel-module-factory.c`, lignes 36-37 et 348
de la 4.18.6). Résultat : le greffon apparaît dans la liste « Ajouter des
éléments », mais son module est introuvable.

La bonne valeur se lit dans `pkg-config --variable=libdir libxfce4panel-2.0`.

### 4.4 Dépendances implicites

`intltool`, `autoconf`, `automake` et `libtool` ne sont installés que parce
qu'ils figurent dans les `Recommends` de `xfce4-dev-tools`. Sur un système
configuré avec `APT::Install-Recommends "false"`, la compilation casse.

## 5. Revue détaillée

### 5.1 Sécurité

| # | Gravité | Constat | Détail |
|---|---|---|---|
| S1 | Élevée | Code non épinglé exécuté en root | `git clone` de `master` puis `sudo make install` : le Makefile généré à partir de la tête de branche du moment s'exécute en root. Aucune version, aucun commit attendu, aucune vérification d'intégrité. |
| S2 | Moyenne | Chemin temporaire prévisible | `/tmp/xfce4-docklike-plugin` (CWE-377). Un autre utilisateur local peut créer ce répertoire en premier : au mieux déni de service (`rm -rf` refusé grâce au sticky bit), au pire contenu préparé si les protections du noyau sont désactivées. Il faut `mktemp -d`. |
| S3 | Moyenne | Installation massive sans consentement explicite | `apt install -y` de `xorg-dev` (métapaquet de plus de 100 paquets) sans afficher la liste. |
| S4 | Faible | Fuite de métadonnées | Le `ping 8.8.8.8` contacte Google sans raison fonctionnelle. |
| S5 | Faible | Fichiers hors gestionnaire de paquets | Écriture directe dans `/usr`, sans manifeste ni désinstallation : risque de conflit avec un futur paquet officiel. |
| S6 | Faible | CI : chaîne d'approvisionnement | `actions/checkout@v4` non épinglé par SHA, pas de bloc `permissions:` (jeton par défaut potentiellement en écriture). |

Points positifs : compilation sans privilèges (seul `make install` passe par
`sudo`), arrêt sur erreur (`set -euo pipefail`), aucun `curl | sh`.

### 5.2 Fonctionnement

| # | Gravité | Constat |
|---|---|---|
| F1 | Bloquante | `autogen.sh` absent en amont depuis 0.5.1 (section 4.2). |
| F2 | Bloquante | Module installé hors du `LIBDIR` du panneau sur Debian/Ubuntu (section 4.3). |
| F3 | Élevée | Aucune sélection de version : les versions 0.4.3 et plus exigent `libxfce4windowing >= 4.19.4`, absente des LTS. |
| F4 | Élevée | Ne vérifie pas si le paquet officiel existe (Debian 13, Ubuntu 25.04+). |
| F5 | Moyenne | Pas de `apt-get update` avant l'installation : échec 404 sur système neuf ou conteneur. |
| F6 | Moyenne | `apt` (interface non stable pour les scripts, selon sa propre page de manuel) au lieu de `apt-get`. `nala` n'apporte rien en mode non interactif. |
| F7 | Moyenne | Test `ping` faux négatif (section 4.1). |
| F8 | Moyenne | Liste de dépendances fausse : `libwnck-3-dev` (inutile depuis 0.4.3), `xorg-dev` (trop large), `intltool`/`meson` absents. |
| F9 | Faible | Aucune désinstallation, aucun `--help`, aucun mode simulation, aucune consigne post-installation (`xfce4-panel -r`). |
| F10 | Faible | En root sans `sudo` installé (conteneur, Debian installé avec mot de passe root), le script refuse de tourner alors qu'il a déjà les droits. |
| F11 | Faible | `make` sans `-j` : compilation inutilement lente. |

### 5.3 Qualité du code

Points forts :

- en-tête SPDX, shebang portable, `set -euo pipefail` ;
- variables entre guillemets, messages d'erreur sur `stderr` ;
- ShellCheck sans avertissement ;
- commentaires utiles et courts.

Points faibles :

- aucune fonction, aucune séparation entre détection, décision et action :
  impossible à tester unitairement ;
- valeurs en dur (URL, dossier, liste de paquets) sans possibilité de surcharge ;
- `cd "$PLUGIN_DIR" || exit 1` redondant avec `set -e` ;
- nom de fichier `script.sh` non descriptif ; le nom du dépôt
  (`xfce4-taskbar-plugin_script`) ne cite pas le greffon et mélange les
  conventions (`-` et `_`).

### 5.4 Infrastructure du dépôt

| Élément | État |
|---|---|
| Licence | GPL-3.0-or-later, cohérente avec l'amont. Bien. |
| README | Clair, mais deux affirmations sont fausses en 2026 (« not available in the official Debian or Ubuntu repositories ») ; `chmod +x` inutile (le fichier est déjà en 100755). |
| CHANGELOG | Format Keep a Changelog. Bien. |
| Tag / release | Tag `v1.0.0` sur le distant, aucune release GitHub. |
| CI | ShellCheck seul, sur un seul fichier ; ni `shfmt`, ni tests, ni essai d'installation. |
| Tests | Aucun. |
| Métadonnées GitHub | Ni description, ni topics : dépôt introuvable par recherche. |
| Fichiers communautaires | Pas de `SECURITY.md`, `CONTRIBUTING.md`, `.editorconfig`. |
| Historique | Messages hétérogènes (« script », « Readme brut », puis messages soignés en anglais). |

## 6. Regard d'un recruteur (profil senior exigeant)

### Ce qui joue en faveur

- Le problème choisi est réel et concret (outillage Linux de bureau).
- Les commits de septembre 2026 montrent une démarche de durcissement
  (`set -euo pipefail`, moindre privilège pour la compilation, CI, changelog).
- Le README explique le « pourquoi » avant le « comment ».

### Ce qui joue contre

1. **Le livrable ne marche pas**, et rien dans le dépôt ne permet de s'en
   apercevoir (pas de test d'intégration). C'est le premier point qu'un
   relecteur senior vérifie.
2. **Hypothèses non vérifiées** : le README affirme une indisponibilité qui
   n'est plus vraie depuis 2025 ; le chemin d'installation n'a jamais été
   validé sur Debian multiarch.
3. **Pas de modèle de menace** : compiler la tête de `master` en root sans
   épinglage est précisément ce qu'un profil senior doit savoir éviter.
4. **Périmètre trop étroit pour démontrer une conception** : 41 lignes
   séquentielles ne montrent ni architecture, ni testabilité, ni gestion de la
   variabilité entre distributions.
5. **Signaux de surface** : le durcissement de 2026 corrige la forme
   (guillemets, stderr) sans corriger le fond (version, chemin, intégrité).

### Verdict recruteur

En l'état, le dépôt dessert la candidature : il montre de bonnes habitudes de
forme, mais pas la rigueur de vérification attendue d'un profil senior. Pour
devenir une vitrine, il doit démontrer : une conception modulaire et testable,
une gestion explicite des sources de confiance, des tests automatisés sur de
vraies distributions, et une documentation exacte et sourcée.

## 7. Recommandations retenues pour la réécriture

1. Détecter la distribution via `/etc/os-release` (`ID`, `ID_LIKE`).
2. Ordre de décision : dépôts configurés, puis source tierce connue (AUR, MLO,
   PPA) au choix de l'utilisateur, puis compilation.
3. Compilation : version amont épinglée par commit, choisie selon la version
   de `libxfce4windowing` disponible (0.5.1 avec Meson, sinon 0.4.2 avec autotools).
4. `prefix` et `libdir` lus depuis `pkg-config libxfce4panel-2.0`.
5. Installation par répertoire de transit (`DESTDIR`) avec manifeste, pour une
   désinstallation propre et la détection de conflits.
6. Répertoire de travail via `mktemp -d`, nettoyage par `trap`.
7. Options `--dry-run`, `--yes`, `--method`, `--uninstall`, `--help`.
8. Tests unitaires (bats) avec gestionnaires de paquets simulés, tests
   d'intégration en conteneurs, CI avec actions épinglées et permissions minimales.

## 8. Sources

- Annonce 0.5.0 (Meson, autotools conservé temporairement) : <https://mail.xfce.org/pipermail/xfce-announce/2025-May/001576.html>
- Annonce 0.5.1 : <https://mail.xfce.org/pipermail/xfce-announce/2026-March/001653.html>
- Miroir amont (NEWS, meson.build, configure.ac) : <https://github.com/xfce-mirror/xfce4-docklike-plugin>
- Chargeur de greffons xfce4-panel : <https://github.com/xfce-mirror/xfce4-panel/blob/xfce4-panel-4.18.6/panel/panel-module-factory.c>
- Debian, traqueur et historique : <https://tracker.debian.org/pkg/xfce4-docklike-plugin/news/>
- Debian, fil RFS évoquant l'absence de libxfce4windowing : <https://lists.debian.org/debian-mentors/2025/03/msg00028.html>
- Ubuntu (Launchpad) : <https://launchpad.net/ubuntu/+source/xfce4-docklike-plugin>
- Arch Linux : <https://archlinux.org/packages/extra/x86_64/xfce4-docklike-plugin/>
- Suppression du paquet AUR homonyme : <https://lists.archlinux.org/archives/list/aur-requests@lists.archlinux.org/thread/ULB44RNTD5WXOZDZ53AOHS3BEZQH65QH>
- Fedora : <https://packages.fedoraproject.org/pkgs/xfce4-docklike-plugin/xfce4-docklike-plugin/>
- openSUSE Factory : <https://build.opensuse.org/package/show/openSUSE:Factory/xfce4-docklike-plugin>
- SUSE Package Hub : <https://packagehub.suse.com/packages/xfce4-docklike-plugin/>
- Mageia (via Repology) : <https://repology.org/project/xfce4-docklike-plugin/versions>
- Dépôt MLO (wiki) : <https://www.mageialinux-online.org/wiki/depots-supplementaires-pour-mageia-mlo-repository>
- Solus : <https://github.com/getsolus/packages/tree/main/packages/x/xfce4-docklike-plugin>
- AerynOS recipes : <https://github.com/AerynOS/recipes>
- Forum Xfce, échec sur Debian 12 : <https://forum.xfce.org/viewtopic.php?id=18081>
