# État du projet : xfce4-docklike-installer

Dernière synchro : 08/12/2026 (version 2.0.0 prête, passage en
maintenance).
Branche de travail : `claude/repo-audit-refactor-wi8m52`, PR #1 ouverte
vers `main`, CI verte. Tag `v2.0.0` **pas encore posé** : la session cloud
n'a pas le droit de pousser des tags (refus 403), à faire par le
propriétaire.

## Statut

**Maintenance.** L'installateur est complet et passe ses tests
d'installation automatiques sur 10 versions de distributions. Il n'est plus
développé activement : le mainteneur ne l'utilise pas en ce moment. Aucun
test manuel sur une vraie installation n'est prévu, par choix (pas d'usage
actuel) ; c'est écrit dans le README et dans `REVIEW.md`.

## Ce qui a été fait

- Audit de la v1.0.0 : `docs/AUDIT-INITIAL.md` (script cassé en 2026,
  greffon installé hors du répertoire chargé par le panneau).
- Réécriture complète en 2.0.0 :
  - `install.sh` + `lib/` (un backend par gestionnaire de paquets :
    APT, pacman, DNF, zypper, urpmi, eopkg, moss) ;
  - ordre de décision : dépôts officiels, puis source tierce au choix
    (AUR, MLO, PPA), puis compilation d'une version épinglée (commit vérifié) ;
  - `script.sh` conservé comme simple redirection dépréciée.
- Durcissement après deux relectures par des agents sans contexte :
  - compilation : seuls les fichiers du greffon sont installés, en fichiers
    ordinaires, sans bit setuid ni écriture pour les autres ; listes
    vérifiées gardées en mémoire ; préfixe limité à `/usr` et `/usr/local` ;
    environnement de compilation nettoyé ; commit vérifié avant extraction ;
    état « incomplete » en cas d'interruption ;
  - une requête de dépôt en échec arrête l'installateur (APT, DNF, zypper) ;
    un rafraîchissement en échec aussi, avec la piste `--no-refresh` ;
  - options plus lues depuis l'environnement ; `DOCKLIKE_SOURCE_URL`
    vérifiée dès le départ ; retours arrière PPA et MLO plus sûrs ;
    désinstallation AUR corrigée.
- Tests : 140 tests unitaires bats, harnais d'intégration en conteneur
  (root ou utilisateur avec `sudo`), CI de 16 jobs sur 10 images, plus un
  passage hebdomadaire ; Dependabot.
- Docs : README réécrit pour la maintenance (qui en a besoin, ce qui est
  testé et ce qui ne l'est pas), `docs/DESIGN.md`, `SECURITY.md` (limites
  connues en anglais), `CONTRIBUTING.md`, CHANGELOG daté.
- `REVIEW.md` : auto-revue critique (en français), avec les constats des
  deux relectures, leurs statuts et la décision pour la maintenance.

## Vérifié pour de vrai

- CI (conteneurs) : Debian 12 et 13, Ubuntu 22.04, 24.04, 26.04, Arch
  (paquet, compilation, AUR en utilisateur), Fedora 45 (paquet, compilation
  en root et en utilisateur), openSUSE Tumbleweed et Leap 16.0, Mageia 10.
- En local : Ubuntu 24.04 en utilisateur avec `sudo` (compilation 0.4.2,
  relance sans effet, désinstallation propre).
- Mageia 10 : greffon présent en dépôt officiel (0.5.1), vérifié par `urpmq`.
- Commits épinglés 0.5.1 et 0.4.2 : identiques sur GitLab Xfce (via CI) et
  sur le miroir GitHub.
- `apt-get update --error-on=any` : existe et échoue bien sur APT 2.4 et 2.6.
- openSUSE Leap 15.6 : fin de vie le 30/04/2026 (annonce openSUSE).

## Non testé (assumé pour la maintenance)

- Aucune vraie installation de bureau (choix du mainteneur).
- MLO sur Mageia 9 (miroirs retirés, fin de vie le 30/09/2026).
- PPA `xubuntu-dev/extras` : installation réelle et retrait.
- Linux Mint réel (fichier os-release écrit à la main, Mint 22 seulement).
- Solus et aerynOS sur un vrai système.
- RHEL et dérivées avec EPEL ; openSUSE Leap 15.6.
- `--uninstall --yes` et les paquets qui dépendraient du greffon.

## Prochaines étapes

1. Fusionner la PR #1 dans `main` avec un **commit de fusion** (pas
   squash) : `REVIEW.md` cite des commits de la branche, qui doivent rester
   dans l'historique de `main`.
2. Poser le tag `v2.0.0` sur `main` après la fusion (par exemple en créant
   une release GitHub avec le nouveau tag `v2.0.0`, cible `main`).
3. Optionnel : deux messages de commit de la branche gardent l'ancien
   vocabulaire (`2246c37` et `a4ba5e0`, plus une phrase de `b336381`). Les
   reformuler demande de réécrire l'historique de la branche et de la
   pousser en force, ce qui a été refusé dans la session : à décider avant
   la fusion, sinon c'est définitif.
4. Réglages du dépôt (propriétaire) : description et sujets, signalement
   privé des vulnérabilités.
5. Surveiller l'exécution hebdomadaire de la CI ; GitHub la met en pause
   après 60 jours sans activité (relance depuis l'onglet Actions).
6. Si une distribution casse et que personne ne corrige : archiver le dépôt.
7. Si le projet repart : suivre l'ordre de « Décision pour la maintenance »
   dans `REVIEW.md` (tests Q6 et Q7 d'abord).
