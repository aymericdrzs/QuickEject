# QuickEject

Mini application macOS pour la barre des menus : éjecte les disques externes en un clic, et les disques **X9** (ex. « X9 ExFAT » + « X9 Pro ») d'un seul coup.

- Natif Objective-C + DiskArbitration : aucun processus externe (`diskutil` n'est pas appelé)
- ~13 Mo de RAM (le minimum pour une icône de barre des menus), 0 % CPU et 0 réveil au repos
- Binaire universel Apple Silicon + Intel, macOS 14 ou plus récent, ~500 Ko, icône comprise

## Menu

| Élément | Raccourci (menu ouvert) |
|---|---|
| Éjecter les X9 | ⌘X |
| Tout éjecter | ⌘A |
| Éjecter un disque précis | ⌘1 … ⌘9 |
| Ouvrir au démarrage | — |

Les volumes sont démontés en parallèle, puis le disque physique est éjecté (y compris à travers un conteneur APFS). Si un volume est utilisé, une fenêtre propose **Forcer l'éjection**.

## Installation

Double-cliquez sur `install.command`. Il installe `QuickEject.app` dans `~/Applications` et le lance. S'il n'y a pas d'app compilée à côté, il la compile depuis les sources (nécessite `xcode-select --install`).

Ou en ligne de commande :

```bash
git clone https://github.com/aymericdrzs/QuickEject.git && cd QuickEject && ./install.command
```

## Réglage

Le groupe éjecté ensemble correspond aux volumes dont le nom commence par `X9`. Pour changer :

```bash
defaults write local.quickeject groupPrefix "MonPrefixe"
```

## Fichiers

- `main.m` : tout le code source
- `build.sh` : compile `build/QuickEject.app`
- `install.command` : installe et lance l'app
- `AppIcon.icns` : icône de l'app, générée par `icon.swift` (`swift icon.swift`)
