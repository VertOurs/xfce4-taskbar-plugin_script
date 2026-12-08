# État du projet : xfce4-docklike-installer

Dernière synchro : 08/12/2026 (session de réécriture complète).
Branche de travail : `claude/repo-audit-refactor-wi8m52` (pas de PR ouverte).

## Ce qui a été fait

- Audit de la v1.0.0 : `docs/AUDIT-INITIAL.md` (script cassé en 2026,
  plugin installé hors du répertoire chargé par le panneau).
- Réécriture complète en 2.0.0 :
  - `install.sh` + `lib/` (un backend par gestionnaire de paquets :
    APT, pacman, DNF, zypper, urpmi, eopkg, moss) ;
  - ordre de décision : dépôts officiels, puis source tierce au choix
    (AUR, MLO, PPA), puis compilation d'une version épinglée (commit vérifié) ;
  - `script.sh` conservé comme simple redirection dépréciée.
- Tests : 104 tests unitaires bats, harnais d'intégration en conteneur,
  CI GitHub Actions (lint, unitaires, 14 images de distributions).
- Docs : README, `docs/DESIGN.md`, `SECURITY.md`, `CONTRIBUTING.md`,
  CHANGELOG 2.0.0.
- Relecture externe finale : `REVIEW.md` à la racine.

## Vérifié pour de vrai

- En conteneur (local et CI) : Ubuntu 22.04, 24.04, 26.04 ; openSUSE
  Tumbleweed et Leap 16.0 ; voir la CI pour Debian, Arch, Fedora, Mageia.
- Mageia 10 : plugin présent en dépôt officiel (0.5.1), vérifié par `urpmq`.
- Commits épinglés 0.5.1 et 0.4.2 : identiques sur GitLab Xfce (via CI) et
  sur le miroir GitHub.
- Migration depuis la v1 : conflit détecté avant compilation (code 5),
  `--uninstall` nettoie, réinstallation OK (Ubuntu 24.04).

## Reste à tester (non vérifié)

- MLO sur Mageia 9 : contenu et URL du dépôt non vérifiés (hôte injoignable).
- PPA `xubuntu-dev/extras` : installation réelle et `--remove` non testés.
- Linux Mint réel (fichier os-release écrit à la main).
- Solus et aerynOS : jamais exécutés sur un vrai système (parseurs testés
  sur sorties écrites d'après la doc et le code source de moss).
- Chemin AUR (nécessite un utilisateur non root).
- RHEL et dérivées avec EPEL.

## Prochaines étapes

1. Lire `REVIEW.md` et décider quels points corriger avant fusion.
2. Ouvrir une PR vers `main` quand la CI est entièrement verte.
3. Taguer `v2.0.0` après fusion (et fixer la date dans le CHANGELOG).
4. Tester à la main sur une Mageia 9 avec MLO et une Linux Mint 22.
5. Décider si ce dossier `claude/` doit rester dans le dépôt public.
