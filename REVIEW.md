# Revue critique de xfce4-docklike-installer

Relecture sans complaisance de la version 2.0.0, du point de vue d'un
mainteneur open source, sur trois axes : sécurité, qualité du code,
infrastructure du dépôt.

- **Date :** 8 décembre 2026.
- **État relu :** la version taguée `v2.0.0`. Les statuts « corrigé »
  renvoient au commit qui corrige.
- **Audit de la version 1.0.0 :** voir [docs/AUDIT-INITIAL.md](docs/AUDIT-INITIAL.md).
  Ce document-ci porte sur la réécriture 2.0.0.

> **Transparence : c'est une auto-revue.** Elle a été rédigée par
> l'assistant qui a aussi réécrit le code. Pour limiter ce biais, deux
> relectures ont été confiées à des agents sans contexte (ils n'avaient que
> le dépôt), la seconde juste avant la version 2.0.0, et chacun de leurs
> constats a été vérifié avant d'être repris ici. Cela ne remplace pas la
> relecture d'un humain extérieur. Une dernière relecture, sans contexte
> elle aussi, a porté sur la documentation seule.

## Méthode

- Lecture du code (environ 2 400 lignes de Bash), des tests (environ 1 550
  lignes de tests unitaires, 225 pour le harnais d'intégration) et de la CI.
- `make check` : ShellCheck et shfmt propres, **140 tests bats** qui passent.
- CI GitHub Actions : 16 jobs d'intégration sur 10 images (Debian 12 et 13,
  Ubuntu 22.04, 24.04 et 26.04, Arch, Fedora 45, openSUSE Tumbleweed et
  Leap 16.0, Mageia 10), dont 3 en utilisateur ordinaire avec `sudo`.
- Scénarios réels en conteneur : compilation 0.4.2 en utilisateur avec
  `sudo` (Ubuntu 24.04) ; compilation 0.4.2 puis mise à niveau en 0.5.1,
  interruption forcée puis désinstallation, passage au paquet de la
  distribution (Ubuntu 26.04, par le premier relecteur sans contexte).
- Expériences ciblées : comportement de `tar` lancé en root (bits setuid,
  modes), résolution des noms « provides » par `pacman -Q`, code de sortie
  de `apt-get update` avec et sans `--error-on=any` (APT 2.4 et 2.6),
  modification du manifeste après sa vérification, réutilisation du cache
  de `sudo` par un processus lancé pendant la compilation (sudo 1.9.15).
- **Non joignable** depuis l'environnement de relecture : miroirs Fedora (en
  local ; la CI les atteint), dépôt MLO, PPA Xubuntu, Solus, aerynOS.

Sévérités : critique, élevée, moyenne, faible, détail. Statuts : **corrigé**
(avec le commit), **accepté** (limite assumée et documentée dans le README
ou SECURITY.md), **ouvert** (non traité ; voir « Décision pour la
maintenance »).

## Tests sur de vrais systèmes : non faits, par choix

Aucun test n'a été fait à la main sur une vraie installation (bureau Xfce,
panneau lancé, greffon ajouté et utilisé). Ce n'est pas un oubli : le
mainteneur n'utilise pas l'installateur en ce moment et n'en a pas l'usage,
donc il n'a pas prévu de le faire.

Ce qui est vérifié pour de vrai l'est en conteneur, par la CI, à chaque
changement : installation réelle, module placé dans le dossier des greffons
du panneau, bibliothèques résolues, seconde exécution qui détecte
l'installation, désinstallation sans reste. Ce qui ne l'est pas est listé
plus bas (« Ce qui n'a pas été vérifié ») et dans le tableau des
distributions du README.

## Verdict en bref

Ce qui tient : logique de décision claire, commit amont vérifié avant toute
compilation, état d'installation résistant aux interruptions, mode
`--dry-run` qui affiche chaque commande, CI multi-distributions qui
installe vraiment.

Les deux relectures ont trouvé le même défaut de fond : la promesse
centrale (« seule la copie finale tourne en root, et seulement des
fichiers autorisés ») allait plus loin que le code. La première version
gardait les bits setuid et acceptait tout `/usr/share` (S1, S2) ; la
seconde relisait la liste vérifiée depuis un dossier appartenant à
l'utilisateur (S18). C'est corrigé, avec des tests qui échouent sur
l'ancien code. Ce qui reste est assumé et écrit noir sur blanc : compiler en
utilisateur protège des erreurs, pas d'une compilation hostile (S19).

Restent ouverts des points moyens et faibles, surtout côté tests (options
shell réelles, nettoyage 1.x non testé), acceptés pour la maintenance.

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
| S9 | moyenne | Course résiduelle : un processus de l'utilisateur peut remplacer un fichier vérifié de l'étape de staging par un lien entre la vérification et la copie. C'est **détecté** après coup (arrêt, `--uninstall` nettoie) mais pas **empêché**. Un tel processus peut de toute façon modifier le contenu du module avant la copie, ce qu'aucune vérification ne peut empêcher (voir S19). | **accepté**, documenté dans SECURITY.md ; correctif possible : copier l'étape dans un dossier appartenant à root, la vérifier, puis installer cette copie |
| S10 | moyenne | Le paquet AUR `-git` n'est pas épinglé (il compile la branche de développement amont du moment). Avec `--yes` ou un assistant AUR (`paru`, `yay`), l'installateur n'affiche rien lui-même. Lister les fichiers n'est pas une revue. | **accepté** : proposé seulement si `[extra]` n'a pas le greffon, jamais choisi par `--yes` seul, documenté dans SECURITY.md |
| S11 | faible | La description d'une source tierce part sur la sortie d'erreur, la question sur `/dev/tty` : avec `./install.sh 2>journal`, on répond sans avoir lu la description. | **accepté**, documenté |
| S12 | faible | Lancé en root (`sudo ./install.sh`), la compilation tourne en root ; un avertissement s'affiche depuis `b336381`, mais rien de plus. | **ouvert**, documenté ; correctif possible : compiler via `runuser -u "$SUDO_USER"` |
| S13 | faible | Identifiants d'objets git en SHA-1 (atténué par le SHA-1 à détection de collision de git). | **accepté**, documenté |
| S14 | faible | Les dépendances de compilation restent installées (surface élargie). | **accepté**, signalé à l'utilisateur |
| S15 | faible | Aucun verrou contre deux exécutions simultanées. | **ouvert**, documenté |
| S16 | faible | Solus (eopkg) et aerynOS (moss) n'ont pas de `pm_owns` : la garantie « ne supprime jamais un fichier appartenant à un paquet » n'y vaut pas. | **ouvert**, documenté |
| S17 | détail | `--uninstall --yes` passe `-y` au gestionnaire de paquets, qui pourrait retirer des paquets dépendant du greffon. **Non vérifié.** | **ouvert**, documenté |
| S18 | élevée | La liste des fichiers vérifiés était écrite dans le dossier de travail, qui appartient à l'utilisateur, puis **relue** pour la copie en root, le contrôle après copie et l'état d'installation. Un processus laissé par une compilation hostile pouvait y ajouter `/etc/sudoers.d/...` après la vérification. Vérifié par le second relecteur : le fichier ajouté était installé et le contrôle après copie passait. | **corrigé** `e65d897` : listes gardées en mémoire, fichiers d'état écrits par root ; test qui échoue sur l'ancien code |
| S19 | moyenne | La compilation tourne dans la session de l'utilisateur juste après un `sudo` : un processus qu'elle lance peut réutiliser le cache de `sudo` (par terminal, vérifié avec sudo 1.9.15 sur Ubuntu 24.04) ou une règle `NOPASSWD`, et devenir root sans passer par l'installateur. Compiler en utilisateur protège donc des erreurs, pas d'une compilation hostile. | **accepté**, documenté (README, SECURITY.md) : la protection contre un amont hostile reste l'épinglage du commit ; piste : lancer la compilation sous `setsid -w`, ce qui ferme le cache par terminal mais pas une règle `NOPASSWD` |
| S20 | faible | `DOCKLIKE_SOURCE_URL` n'était vérifiée qu'au téléchargement : une URL avec identifiants était affichée dans le plan, les dépendances installées, puis l'installateur sortait avec le code 2. | **corrigé** `78358da` : vérifiée juste après les options |
| S21 | faible | SECURITY.md demande d'ouvrir une issue publique (sans détails) pour obtenir un contact privé : le signalement privé de GitHub n'est pas activé. | **ouvert** : réglage du dépôt, à activer par son propriétaire |

Bons points de sécurité : `/etc/os-release` lu sans jamais être sourcé (et
testé), dossier de travail en `mktemp -d` supprimé seulement s'il a été créé
par l'exécution, compilation en utilisateur, `meson --wrap-mode nodownload`,
aucune source tierce choisie par `--yes`, AUR refusé en root, jamais de
`pacman -Sy` seul.

## 2. Qualité du code et justesse

| # | Sév. | Constat | Statut |
|---|---|---|---|
| Q1 | élevée | Désinstallation cassée après installation depuis l'AUR : `pacman -Q xfce4-docklike-plugin` réussit aussi quand seul `xfce4-docklike-plugin-git` (qui « fournit » ce nom) est installé, puis `pacman -R` échoue (« target not found »). Le paquet `-debug` installé par makepkg restait aussi en place. Trouvé par le nouveau job CI « AUR en utilisateur ». Le bouchon de test ne simulait pas les « provides ». | **corrigé** `e6c72fc` |
| Q2 | moyenne | Une requête en échec (dépôt injoignable) était prise pour « le paquet n'existe pas » : sur Debian 13 hors ligne, l'installateur concluait que le greffon n'était pas empaqueté et prenait le chemin de la compilation. Si seul le dépôt qui porte le greffon échoue, la compilation peut aller au bout. `apt-get update` sort avec 0 même quand un dépôt échoue. | **corrigé** `bd8318b`, `fe803c9` pour APT (`--error-on=any`), DNF et zypper ; **accepté** pour pacman, urpmi, eopkg et moss (codes de sortie non vérifiés), documenté |
| Q3 | moyenne | Exécution interrompue indiscernable d'une installation terminée ; `--uninstall` pouvait ignorer des fichiers déjà copiés. | **corrigé** `331a191` : état `incomplete` écrit avant toute modification, avec l'union des deux listes |
| Q4 | faible | Une compilation enregistrée dont le module a disparu (paquet installé par-dessus puis retiré) était déclarée « déjà installée ». | **corrigé** `fe803c9` |
| Q5 | faible | `choose` refusait `01`, `--plugin-version` et `--source-url` étaient ignorés hors méthode `source`, `--yes=no` donnait un message trompeur. | **corrigé** `df10419`, `55bbe0d` |
| Q6 | moyenne | Les tests sourcent les bibliothèques **sans** les options shell de `install.sh` (`set -Eeuo pipefail`, `inherit_errexit`) : le comportement de `set -e` autour duquel le code est écrit n'est couvert que par quelques tests de bout en bout. | **ouvert** |
| Q7 | moyenne | Aucun test pour la détection et la suppression des fichiers de la version 1.x, alors que ce code lance `rm` en root. | **ouvert** |
| Q8 | faible | Passage de la compilation au paquet sans retour arrière : la compilation est retirée, puis le paquet installé ; si l'installation échoue (réseau), il ne reste rien jusqu'à la prochaine exécution réussie. | **ouvert**, documenté |
| Q9 | faible | pacman : si les bases de synchronisation sont plus récentes que le système, installer les dépendances de compilation revient à une mise à jour partielle, ce que le README dit éviter. | **ouvert**, documenté ; correctif possible : refuser quand `pacman -Qu` liste des mises à jour |
| Q10 | faible | `--force` a plusieurs sens (recompiler, écraser des fichiers en conflit y compris appartenant à un paquet, ignorer les restes 1.x, essayer 0.5.1 sans libxfce4windowing). | **ouvert**, documenté ; correctif possible : séparer les options, ne jamais écraser un fichier appartenant à un paquet |
| Q11 | faible | L'URL source enregistrée n'est pas réutilisée lors d'une reprise ; une URL relative est résolue dans le dossier de travail. | **ouvert** |
| Q12 | détail | Une exécution sans effet demande quand même `sudo` et rafraîchit les métadonnées ; fichiers d'état écrits sans renommage atomique ; le harnais d'intégration sourçait `/etc/os-release` (sans risque dans un conteneur, mais contraire à la règle du projet). | **corrigé** `0ebb223` pour le harnais ; **ouvert** pour le reste |
| Q13 | faible | Backends Solus et aerynOS jamais exécutés sur un vrai système : analyseurs testés sur des sorties reconstituées d'après la documentation et le code source de moss. | **accepté**, indiqué dans le tableau du README |
| Q14 | faible | Un rafraîchissement en échec (une seule source APT cassée suffit, par exemple un vieux PPA) arrêtait l'installateur avec un message générique (« a command failed with exit status 100 »), sans piste. | **corrigé** `78358da` : message qui propose de réparer la source ou `--no-refresh`, entrée dans le dépannage du README |
| Q15 | faible | Après une installation depuis l'AUR, le message disait que le paquet « suit les mises à jour du système », ce qui est faux pour un paquet AUR. | **corrigé** `78358da` |
| Q16 | détail | Sur aerynOS, ou sur RHEL sans EPEL, le conseil du backend s'affichait deux fois, et une version amont était annoncée comme choisie avant le refus. | **corrigé** `324bb9b` |
| Q17 | faible | Le harnais d'intégration sautait sans échouer la vérification d'emplacement du module quand il ne trouvait pas les greffons du panneau. Aucun job CI ne la sautait (vérifié dans les journaux). | **corrigé** `eb34aff` : c'est maintenant un échec |
| Q18 | détail | Restes 1.x : le seul conseil donné est `--uninstall`, qui retire aussi le paquet ou la compilation installés. | **ouvert** |

Bons points : Bash propre et cohérent (pas de `local x=$(...)`, `inherit_errexit`,
sorties capturées avant `grep -q` pour éviter SIGPIPE, `LC_ALL=C`), interface
de backend documentée et vérifiée par un test, codes de sortie documentés,
chaque commande qui modifie le système passe par `run_cmd`/`run_root` (un
test vérifie qu'un `--dry-run` ne lance aucune commande qui modifie le
système et ne crée rien dans le dossier temporaire), messages
d'erreur qui disent quoi faire. Les correctifs issus des relectures ajoutent
des tests qui échouent sur l'ancien code (vérifié pour `e6c72fc`, `b336381`,
`bd8318b`, `fe803c9`, `e65d897`, `78358da` et `324bb9b`), et chaque commit
passe `make check` seul depuis l'ajout du `Makefile` (les deux premiers
commits de la réécriture n'en ont pas).

## 3. Infrastructure du dépôt

| # | Sév. | Constat | Statut |
|---|---|---|---|
| I1 | moyenne | Intégration uniquement en root : le chemin réel (utilisateur + `sudo`) n'était pas testé, et l'AUR (refusé en root) jamais. | **corrigé** `9b8f13d` (3 jobs en utilisateur), qui a trouvé Q1 |
| I2 | moyenne | CI non reproductible : images à étiquette mobile (`archlinux:latest`, `opensuse/tumbleweed`), job AUR qui compile la branche amont du jour, miroirs de distributions dans la boucle. Exemple observé : l'image `mageia:10` pointe vers un seul miroir, qui a cessé de répondre depuis les runners. | **partiellement corrigé** `85e1f74` (repli sur la liste officielle des miroirs Mageia, vérifié en CI) ; **accepté** pour les étiquettes mobiles : épingler les images par empreinte empêcherait l'exécution hebdomadaire de voir les distributions changer, ce qui est son but |
| I3 | faible | Bash 4.4 est le minimum annoncé mais aucun job ne le teste. Le premier relecteur a lancé une version antérieure de la suite (123 tests) sous bash 4.4.23 : 118 passaient, les 5 échecs venant des outils busybox de l'image, pas de bash. | **ouvert** |
| I4 | faible | Pas de release : seul le tag `v1.0.0` existait, le CHANGELOG disait « Unreleased » sans liens de comparaison. | **corrigé** : CHANGELOG daté avec liens de comparaison, tag `v2.0.0` |
| I5 | faible | CI sur `push` et `pull_request` : chaque PR interne tournait deux fois. | **corrigé** `4646200` : `push` limité à `main` |
| I6 | faible | Nom du dépôt (`xfce4-taskbar-plugin_script`) différent du nom du projet (`xfce4-docklike-installer`) ; ni description ni sujets sur GitHub. | **accepté** pour le nom, expliqué dans le README ; **ouvert** pour la description et les sujets (réglages du dépôt) |
| I7 | info | Dossier `claude/` (notes de travail en français) dans un dépôt public ; documentation mêlant français (audit, revue) et anglais (le reste). | **accepté** : décision du mainteneur, qui garde ces notes de suivi ; les limites utiles aux utilisateurs sont reprises en anglais dans SECURITY.md |
| I8 | info | Historique majoritairement produit par un assistant (commits signés « Claude », avec mention de co-auteur). C'est transparent, et DESIGN.md documente le pourquoi de chaque choix. | **accepté** |
| I9 | info | Mageia 9, en fin de vie depuis le 30 septembre 2026, est sorti de la CI : ses miroirs ne répondent plus. Le chemin MLO n'a donc jamais été exécuté pour de vrai, seulement en `--dry-run` avant le retrait des miroirs. | **accepté**, documenté dans le README |
| I10 | moyenne | La documentation promettait plus que les tests : CI qui « vérifie que le panneau peut charger le greffon » (elle vérifie l'emplacement et les bibliothèques), tableau des distributions présenté comme « exactement ce qui est couvert » (Mint 21 sans test, RHEL sans EPEL qui s'arrête au lieu de compiler, Leap 15.6 en fin de vie non signalée), arrêt sur dépôt illisible annoncé pour tous les gestionnaires, revue présentée comme « externe ». | **corrigé** `f21a317`, `0ebb223` |
| I11 | détail | L'exécution hebdomadaire et un `push` sur `main` partageaient le même groupe de concurrence : l'un annulait l'autre. En-têtes SPDX absents du `Makefile` et des fichiers de `.github/`. | **corrigé** `eb34aff` |

Bons points : jeton en lecture seule (`contents: read`),
`persist-credentials: false`, `actions/checkout` épinglé par SHA (vérifié
sur le tag v7.0.1), Dependabot pour le tenir à jour, exécution hebdomadaire
pour voir les distributions changer, valeurs de matrice passées par `env`
(pas d'injection dans `run:`), `Makefile` qui donne les mêmes commandes en
local et en CI, SECURITY.md avec un vrai modèle de confiance et ses limites.

## Ce qui n'a pas été vérifié

- Une vraie installation de bureau, sur aucune distribution (voir « Tests
  sur de vrais systèmes : non faits, par choix »).
- MLO sur une vraie Mageia 9 (contenu du dépôt et noms des médias ajoutés).
- PPA `xubuntu-dev/extras` : ajout, installation et retrait réels.
- Linux Mint réel (le fichier os-release des tests est écrit à la main, et
  seulement pour Mint 22).
- Solus et aerynOS sur un vrai système.
- RHEL et dérivées avec EPEL.
- openSUSE Leap 15.6 (en fin de vie depuis le 30 avril 2026) : jamais
  exécuté.
- Comportement de `--uninstall --yes` vis-à-vis des paquets dépendants (S17).

## Décision pour la maintenance

La version 2.0.0 est publiée et le projet passe en maintenance avec les
points **ouverts** ci-dessus. Aucun n'est un défaut connu sur les
distributions couvertes par la CI : ce sont des renforcements (S12, S15,
Q9, Q10), des garanties plus faibles sur des systèmes jamais testés ou des
cas non vérifiés (S16, S17), des cas rares (Q8, Q11, Q12, Q18) ou de la
couverture de tests (Q6, Q7, I3). Les limites qui touchent les utilisateurs sont écrites en
anglais dans SECURITY.md.

Si le projet repart, l'ordre conseillé :

1. les tests avec les options shell réelles et des tests du nettoyage 1.x
   (Q6, Q7) ;
2. la compilation sous `runuser` quand l'installateur est lancé en root, et
   sous `setsid -w` dans tous les cas (S12, S19) ;
3. un job CI sous bash 4.4 (I3) ;
4. le refus d'une mise à jour partielle avec pacman (Q9) et la séparation
   des sens de `--force` (Q10).

Côté réglages du dépôt, à faire par son propriétaire : activer le
signalement privé des vulnérabilités (S21), renseigner la description et
les sujets (I6).

## Verdict

**Utilisable sur les distributions couvertes par la CI** (Debian, Ubuntu,
Arch, Fedora, openSUSE, Mageia 10), en commençant par `--dry-run`. Les
chemins Solus, aerynOS, MLO et PPA sont à traiter comme non testés, et rien
n'a été essayé sur un vrai bureau.
