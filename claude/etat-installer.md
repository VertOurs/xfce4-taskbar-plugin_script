# État du projet : xfce4-docklike-installer

Dernière synchro : 08/12/2026 (réécriture complète, relecture externe et
correctifs).
Branche de travail : `claude/repo-audit-refactor-wi8m52` (pas de PR ouverte).

## Ce qui a été fait

- Audit de la v1.0.0 : `docs/AUDIT-INITIAL.md` (script cassé en 2026,
  greffon installé hors du répertoire chargé par le panneau).
- Réécriture complète en 2.0.0 :
  - `install.sh` + `lib/` (un backend par gestionnaire de paquets :
    APT, pacman, DNF, zypper, urpmi, eopkg, moss) ;
  - ordre de décision : dépôts officiels, puis source tierce au choix
    (AUR, MLO, PPA), puis compilation d'une version épinglée (commit vérifié) ;
  - `script.sh` conservé comme simple redirection dépréciée.
- Durcissement après deux relectures indépendantes :
  - compilation : seuls les fichiers du greffon sont installés, en fichiers
    ordinaires, sans bit setuid ni écriture pour les autres ; préfixe limité
    à `/usr` et `/usr/local` ; environnement de compilation nettoyé ; commit
    vérifié avant extraction ; état « incomplete » en cas d'interruption ;
  - une requête de dépôt en échec arrête l'installateur au lieu de
    compiler (APT, DNF, zypper) ;
  - options plus lues depuis l'environnement ; retours arrière PPA et MLO
    plus sûrs ; désinstallation AUR corrigée.
- Tests : 135 tests unitaires bats, harnais d'intégration en conteneur
  (root ou utilisateur avec `sudo`), CI de 16 jobs sur 10 images, plus un
  passage hebdomadaire ; Dependabot.
- Docs : README, `docs/DESIGN.md`, `SECURITY.md`, `CONTRIBUTING.md`,
  CHANGELOG.
- Relecture externe finale : `REVIEW.md` à la racine (en français).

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

## Reste à tester (non vérifié)

- MLO sur Mageia 9 : jamais exécuté pour de vrai (miroirs Mageia 9 retirés,
  fin de vie le 30/09/2026).
- PPA `xubuntu-dev/extras` : installation réelle et retrait non testés.
- Linux Mint réel (fichier os-release écrit à la main).
- Solus et aerynOS : jamais exécutés sur un vrai système.
- RHEL et dérivées avec EPEL.
- `--uninstall --yes` et les paquets qui dépendraient du greffon.

## Prochaines étapes

1. Lire `REVIEW.md` : les points « ouvert » sont classés par gravité.
2. Priorités avant fusion : tests avec les vraies options shell et tests du
   nettoyage 1.x (Q6, Q7), copie de l'archive dans un dossier root (S9),
   images CI épinglées et job bash 4.4 (I2, I3).
3. Ouvrir une PR vers `main` quand la CI est verte, puis taguer `v2.0.0`
   (et dater le CHANGELOG).
4. Tester à la main : Mageia 9 avec MLO (ou l'abandonner), Linux Mint 22,
   une Solus.
5. Décider si ce dossier `claude/` reste dans le dépôt public.
