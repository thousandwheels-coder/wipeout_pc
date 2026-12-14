# Port Android ARM64 (nixport) — expérimental

Le code x86-64 du jeu tourne sous FEXCore, le moteur et le rendu Vulkan en ARM64 natif.
D'après les ports zFitness/gow3_android (branche `arm`). Jamais lancé sur un appareil pour l'instant.

## Construire
Pousser la branche `arm64` sur un fork : GitHub Actions produit l'artefact `wipeout-port`.
En local (Ubuntu 24.04) : `bash packaging/arm-linux/ci-deps.sh && bash packaging/arm-linux/build.sh`.

## Installer
1. Installer l'APK de nixport (github.com/zFitness/nixport, page Releases).
2. Importer `wipeout-port.zip` (dans le zip de l'artefact GitHub).
3. Copier le jeu dans `Download/wipeout/CUSA05670` et l'update dans `Download/wipeout/CUSA05670-patch`.
   Autres dossiers : éditer `paths.conf` (créé au premier lancement).
4. Lancer d'abord `check`, puis `game`.

Journal : `Download/wipeout/wipeout-launch.log` (copie de `home/wipeout/logs/launch.log`).
