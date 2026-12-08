# Revue externe de xfce4-docklike-installer

Relecture sans complaisance, du point de vue d'un mainteneur open source
extérieur au projet, sur trois axes : sécurité, qualité du code,
infrastructure du dépôt.

- **Date :** 8 décembre 2026.
- **État relu :** branche `claude/repo-audit-refactor-wi8m52`. Les statuts
  « corrigé » renvoient au commit qui corrige.
- **Audit de la version 1.0.0 :** voir [docs/AUDIT-INITIAL.md](docs/AUDIT-INITIAL.md).
  Ce document-ci porte sur la réécriture 2.0.0.

> **Transparence.** Cette revue a été rédigée par l'assistant qui a aussi
> réécrit le code. Pour limiter ce biais, une relecture a été confiée à un
> agent sans contexte (il n'avait que le code), et chacun de ses constats a
> été vérifié avant d'être repris ici. Cela ne remplace pas la relecture d'un
> humain extérieur.

## Méthode

- Lecture du code (environ 2 240 lignes de Bash), des tests (environ 1 570
  lignes) et de la CI.
- `make check` : ShellCheck et shfmt propres, **135 tests bats** qui passent.
- CI GitHub Actions : 16 jobs d'intégration sur 10 images (Debian 12 et 13,
  Ubuntu 22.04, 24.04 et 26.04, Arch, Fedora 45, openSUSE Tumbleweed et
  Leap 16.0, Mageia 10), dont 3 en utilisateur ordinaire avec `sudo`.
- Scénarios réels en conteneur : compilation 0.4.2 en utilisateur avec
  `sudo` (Ubuntu 24.04) ; compilation 0.4.2 puis mise à niveau en 0.5.1,
  interruption forcée puis désinstallation, passage au paquet de la
  distribution (Ubuntu 26.04, par le relecteur indépendant).
- Expériences ciblées : comportement de `tar` lancé en root (bits setuid,
  modes), résolution des noms « provides » par `pacman -Q`, code de sortie
  de `apt-get update` avec et sans `--error-on=any` (APT 2.4 et 2.6).
- **Non joignable** depuis l'environnement de relecture : miroirs Fedora (en
  local ; la CI les atteint), dépôt MLO, PPA Xubuntu, Solus, aerynOS.

Sévérités : critique, élevée, moyenne, faible, détail. Statuts : **corrigé**
(avec le commit), **ouvert**, **accepté** (limite assumée et documentée).

## Verdict en bref

Le projet est nettement au-dessus de la moyenne des scripts d'installation
pour distributions : logique de décision claire, commit amont vérifié avant
toute compilation, état d'installation résistant aux interruptions, mode
`--dry-run` honnête, CI multi-distributions qui installe vraiment.

Mais la première version relue de la réécriture **promettait plus qu'elle ne
tenait** sur son point central : « seule la copie finale tourne en root,
et seulement des fichiers autorisés ». La copie en root conservait les bits
setuid et les modes inscriptibles par tous, et la liste blanche acceptait
tout `/usr/share`, y compris des règles polkit qui donnent root. C'est
corrigé (S1, S2), avec des tests qui échouent sur l'ancien code.

Restent ouverts des points moyens et faibles, surtout côté tests (options
shell réelles, nettoyage 1.x non testé) et reproductibilité de la CI.

## 1. Sécurité

| # | Sév. | Constat | Statut |
|---|---|---|---|
| S1 | élevée | La copie en root (`tar` côté root) gardait les modes de l'étape de staging, qui appartient à l'utilisateur : un fichier setuid root, un module inscriptible par tous ou un lien symbolique vers `/home/...` étaient installés tels quels. Vérifié : `tar` lancé en root restaure le bit setuid par défaut. | **corrigé** `b336381` : entrées non régulières refusées, archive créée avec `--mode=go-w,a-st`, extraction avec `--no-same-permissions`, contrôle après copie que chaque entrée installée est un fichier régulier |
| S2 | élevée | La liste blanche acceptait tout `<prefix>/share/`, donc `/usr/share/polkit-1/rules.d/` ou `/usr/share/dbus-1/system-services/` : une compilation hostile obtenait root. La doc disait « ne peut rien déposer dans `/usr/bin` », vrai mais trompeur. | **corrigé** `b336381` : seuls les fichiers du greffon sont acceptés (`libdocklike.so` et `.la`, `docklike.desktop`, traductions `xfce4-docklike-plugin.mo`), liste vérifiée dans les fichiers de compilation de 0.4.2 et 0.5.1 |
| S3 | moyenne | La compilation héritait de `CFLAGS`, `LDFLAGS`, `CC`, `PKG_CONFIG_PATH`, `LD_*` de l'appelant, alors que le résultat est installé pour tous (rpath vers un dossier personnel, Xfce privé). | **corrigé** `b336381` |
| S4 | moyenne | Si la première liste des médias urpmi échouait, le retour arrière de MLO supprimait **tous** les médias, officiels compris (vérifié avec des bouchons). | **corrigé** `bd8318b` : MLO n'est pas ajouté sans liste initiale fiable |
| S5 | moyenne | Options lues depuis l'environnement : un `DRY_RUN=0` ou `ASSUME_YES=1` exporté changeait le comportement. | **corrigé** `df10419` |
| S6 | moyenne | Le commit amont était vérifié après `git checkout`, donc après écriture de fichiers non vérifiés. Préfixe d'installation accepté hors `/usr` ; `pkg-config` influençable par `PKG_CONFIG_PATH` ; URL avec identifiants enregistrée dans les journaux et l'état. | **corrigé** `331a191` |
| S7 | faible | PPA ajouté sans retour arrière si l'étape suivante échouait. Description de l'AUR muette sur ce que `--yes` et les assistants AUR changent. | **corrigé** `50bbcf1` |
| S8 | faible | PKGBUILD affiché brut : des séquences d'échappement terminal pouvaient masquer des lignes au lecteur. | **corrigé** `bd8318b` (`cat -v`, noms de fichiers en `%q`) |
| S9 | moyenne | Course résiduelle : un processus de l'utilisateur peut remplacer un fichier vérifié par un lien entre la vérification et la copie. C'est **détecté** après coup (arrêt, `--uninstall` nettoie) mais pas **empêché** : le lien existe brièvement dans `/usr`. Un tel processus peut de toute façon modifier le module, chargé par tous. | **ouvert** : copier l'archive dans un dossier appartenant à root, la vérifier, puis extraire cette copie |
| S10 | moyenne | Le paquet AUR `-git` n'est pas épinglé (il compile la branche de développement amont du moment). Avec `--yes` ou un assistant AUR (`paru`, `yay`), l'installateur n'affiche rien lui-même. Lister les fichiers n'est pas une revue. | **accepté** : proposé seulement si `[extra]` n'a pas le greffon, jamais choisi par `--yes` seul, documenté dans SECURITY.md |
| S11 | faible | La description d'une source tierce part sur la sortie d'erreur, la question sur `/dev/tty` : avec `./install.sh 2>journal`, on répond sans avoir lu la description. | **ouvert** |
| S12 | faible | Lancé en root (`sudo ./install.sh`), la compilation tourne en root ; un avertissement s'affiche depuis `b336381`, mais rien de plus. | **ouvert** : compiler via `runuser -u "$SUDO_USER"` |
| S13 | faible | Identifiants d'objets git en SHA-1 (atténué par le SHA-1 à détection de collision de git). | **accepté**, documenté |
| S14 | faible | Les dépendances de compilation restent installées (surface élargie). | **accepté**, signalé à l'utilisateur |
| S15 | faible | Aucun verrou contre deux exécutions simultanées. | **ouvert**, documenté |
| S16 | faible | Solus (eopkg) et aerynOS (moss) n'ont pas de `pm_owns` : la garantie « ne supprime jamais un fichier appartenant à un paquet » n'y vaut pas. | **ouvert**, documenté |
| S17 | détail | `--uninstall --yes` passe `-y` au gestionnaire de paquets, qui pourrait retirer des paquets dépendant du greffon. **Non vérifié.** | **ouvert** |

Bons points de sécurité : `/etc/os-release` lu sans jamais être sourcé (et
testé), dossier de travail en `mktemp -d` supprimé seulement s'il a été créé
par l'exécution, compilation en utilisateur, `meson --wrap-mode nodownload`,
aucune source tierce choisie par `--yes`, AUR refusé en root, jamais de
`pacman -Sy` seul.

## 2. Qualité du code et justesse

| # | Sév. | Constat | Statut |
|---|---|---|---|
| Q1 | élevée | Désinstallation cassée après installation depuis l'AUR : `pacman -Q xfce4-docklike-plugin` réussit aussi quand seul `xfce4-docklike-plugin-git` (qui « fournit » ce nom) est installé, puis `pacman -R` échoue (« target not found »). Le paquet `-debug` installé par makepkg restait aussi en place. Trouvé par le nouveau job CI « AUR en utilisateur ». Le bouchon de test ne simulait pas les « provides ». | **corrigé** `e6c72fc` |
| Q2 | moyenne | Une requête en échec (dépôt injoignable) était prise pour « le paquet n'existe pas » : sur Debian 13 hors ligne, l'installateur concluait que le greffon n'était pas empaqueté et prenait le chemin de la compilation (puis s'arrêtait faute de dépendances, code 3), alors que Debian l'empaquette. Si seul le dépôt qui porte le greffon échoue, la compilation peut aller au bout. `apt-get update` sort avec 0 même quand un dépôt échoue. | **corrigé** `bd8318b`, `fe803c9` pour APT (`--error-on=any`), DNF et zypper ; **ouvert** pour pacman, urpmi, eopkg et moss (codes de sortie non vérifiés) |
| Q3 | moyenne | Exécution interrompue indiscernable d'une installation terminée ; `--uninstall` pouvait ignorer des fichiers déjà copiés. | **corrigé** `331a191` : état `incomplete` écrit avant toute modification, avec l'union des deux listes |
| Q4 | faible | Une compilation enregistrée dont le module a disparu (paquet installé par-dessus puis retiré) était déclarée « déjà installée ». | **corrigé** `fe803c9` |
| Q5 | faible | `choose` refusait `01`, `--plugin-version` et `--source-url` étaient ignorés hors méthode `source`, `--yes=no` donnait un message trompeur. | **corrigé** `df10419`, `55bbe0d` |
| Q6 | moyenne | Les tests sourcent les bibliothèques **sans** les options shell de `install.sh` (`set -Eeuo pipefail`, `inherit_errexit`) : le comportement de `set -e` autour duquel le code est écrit n'est couvert que par quelques tests de bout en bout. | **ouvert** |
| Q7 | moyenne | Aucun test pour la détection et la suppression des fichiers de la version 1.x, alors que ce code lance `rm` en root. | **ouvert** |
| Q8 | faible | Passage de la compilation au paquet sans retour arrière : la compilation est retirée, puis le paquet installé ; si l'installation échoue (réseau), il ne reste rien. | **ouvert** |
| Q9 | faible | pacman : si les bases de synchronisation sont plus récentes que le système, installer les dépendances de compilation revient à une mise à jour partielle, ce que le README dit éviter. | **ouvert** : refuser quand `pacman -Qu` liste des mises à jour |
| Q10 | faible | `--force` a quatre sens (recompiler, écraser des fichiers en conflit y compris appartenant à un paquet, ignorer les restes 1.x, forcer 0.5.1 sans libxfce4windowing). | **ouvert** : séparer les options, ne jamais écraser un fichier appartenant à un paquet |
| Q11 | faible | L'URL source enregistrée n'est pas réutilisée lors d'une reprise ; une URL relative est résolue dans le dossier de travail. | **ouvert** |
| Q12 | détail | Une exécution sans effet demande quand même `sudo` et rafraîchit les métadonnées ; fichiers d'état écrits sans renommage atomique ; le harnais d'intégration source `/etc/os-release` (sans risque dans un conteneur, mais contraire à la règle du projet). | **ouvert** |
| Q13 | faible | Backends Solus et aerynOS jamais exécutés sur un vrai système : analyseurs testés sur des sorties reconstituées d'après la documentation et le code source de moss. | **ouvert** |

Bons points : Bash propre et cohérent (pas de `local x=$(...)`, `inherit_errexit`,
sorties capturées avant `grep -q` pour éviter SIGPIPE, `LC_ALL=C`), interface
de backend documentée et vérifiée par un test, codes de sortie documentés,
chaque commande qui modifie le système passe par `run_cmd`/`run_root` (un
test vérifie qu'un `--dry-run` ne change rien sur le disque), messages
d'erreur qui disent quoi faire. Les correctifs issus de cette revue ajoutent
des tests qui échouent sur l'ancien code (vérifié pour `e6c72fc`, `b336381`,
`bd8318b` et `fe803c9`), et chaque commit récent passe `make check` seul.

## 3. Infrastructure du dépôt

| # | Sév. | Constat | Statut |
|---|---|---|---|
| I1 | moyenne | Intégration uniquement en root : le chemin réel (utilisateur + `sudo`) n'était pas testé, et l'AUR (refusé en root) jamais. | **corrigé** `9b8f13d` (3 jobs en utilisateur), qui a trouvé Q1 |
| I2 | moyenne | CI non reproductible : images à étiquette mobile (`archlinux:latest`, `opensuse/tumbleweed`), job AUR qui compile la branche amont du jour, miroirs de distributions dans la boucle. Exemple observé : l'image `mageia:10` pointe vers un seul miroir, qui a cessé de répondre depuis les runners (trois échecs avant même le lancement de l'installateur). | **partiellement corrigé** `85e1f74` (repli sur la liste officielle des miroirs Mageia, vérifié en CI) ; **ouvert** : épingler les images par digest, isoler les jobs dépendant du réseau |
| I3 | faible | Bash 4.4 est le minimum annoncé mais aucun job ne le teste. Le relecteur indépendant a lancé la suite sous bash 4.4.23 : 118 tests sur 123 passent, les 5 échecs venant des outils busybox de l'image, pas de bash. | **ouvert** |
| I4 | faible | Pas de release GitHub ; seul le tag `v1.0.0` existe. `install.sh --version` affiche 2.0.0 alors que le CHANGELOG dit « Unreleased » ; pas de liens de comparaison. | **ouvert** : taguer `v2.0.0` après fusion |
| I5 | faible | CI sur `push` et `pull_request` : chaque PR interne tourne deux fois. | **ouvert** |
| I6 | faible | Nom du dépôt (`xfce4-taskbar-plugin_script`) différent du nom du projet (`xfce4-docklike-installer`) ; ni description ni sujets sur GitHub. | **ouvert** |
| I7 | info | Dossier `claude/` (notes de travail en français) dans un dépôt public ; documentation mêlant français (audit, revue) et anglais (le reste). | **ouvert** : décision du mainteneur |
| I8 | info | Historique majoritairement produit par un assistant (commits signés « Claude », avec mention de co-auteur). C'est transparent ; un recruteur attendra que le mainteneur sache expliquer chaque choix (DESIGN.md aide). | **accepté** |
| I9 | info | Mageia 9, en fin de vie depuis le 30 septembre 2026, est sorti de la CI : ses miroirs ne répondent plus. Le chemin MLO n'a donc jamais été exécuté pour de vrai, seulement en `--dry-run` avant le retrait des miroirs. | **accepté**, documenté dans le README |

Bons points : jeton en lecture seule (`contents: read`),
`persist-credentials: false`, `actions/checkout` épinglé par SHA (vérifié
sur le tag v7.0.1), Dependabot pour le tenir à jour, exécution hebdomadaire
pour voir les distributions changer, valeurs de matrice passées par `env`
(pas d'injection dans `run:`), `Makefile` qui donne les mêmes commandes en
local et en CI, SECURITY.md avec un vrai modèle de confiance et ses limites.

## Ce qui n'a pas été vérifié

- MLO sur une vraie Mageia 9 (contenu du dépôt et noms des médias ajoutés).
- PPA `xubuntu-dev/extras` : ajout, installation et retrait réels.
- Linux Mint réel (le fichier os-release des tests est écrit à la main).
- Solus et aerynOS sur un vrai système.
- RHEL et dérivées avec EPEL.
- Comportement de `--uninstall --yes` vis-à-vis des paquets dépendants (S17).

## Verdict

**En l'état, je l'utiliserais sur les distributions couvertes par la CI**
(Debian, Ubuntu, Arch, Fedora, openSUSE, Mageia 10), en commençant par
`--dry-run`. Je traiterais les chemins Solus, aerynOS, MLO et PPA comme non
testés.

**Pour une fusion amont**, je demanderais d'abord :

1. les tests avec les options shell réelles et des tests du nettoyage 1.x
   (Q6, Q7) ;
2. la copie de l'archive dans un dossier root avant vérification (S9) ;
3. des images CI épinglées et un job bash 4.4 (I2, I3) ;
4. une release `v2.0.0` taguée (I4).

Vue de recruteur : le dépôt montre une vraie maîtrise des pièges de Bash,
de la sécurité d'un outil privilégié et de l'outillage d'un projet
open source. Le point qui ferait la différence en entretien : que le
mainteneur sache défendre chacun des choix de DESIGN.md et de cette revue,
y compris les points laissés ouverts.
