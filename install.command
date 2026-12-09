#!/bin/zsh
# Double-cliquez sur ce fichier pour installer QuickEject dans ~/Applications et le lancer.
# Utilise QuickEject.app s'il est à côté de ce fichier, sinon le compile depuis les sources.
set -e
cd "${0:A:h}"
if [[ -d QuickEject.app ]]; then
  SRC=QuickEject.app
else
  echo "Compilation…"
  ./build.sh
  SRC=build/QuickEject.app
fi
mkdir -p ~/Applications
pkill -x QuickEject 2>/dev/null || true
rm -rf ~/Applications/QuickEject.app
cp -R "$SRC" ~/Applications/
xattr -dr com.apple.quarantine ~/Applications/QuickEject.app 2>/dev/null || true
open ~/Applications/QuickEject.app
echo "QuickEject installé dans ~/Applications et lancé (icône ⏏ en haut à droite)."
echo "Pensez à cocher « Ouvrir au démarrage » dans son menu."
