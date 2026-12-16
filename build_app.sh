#!/bin/bash
# Construit « VHS Organizer.app » dans build/ (Command Line Tools suffisent, Xcode inutile).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
# Contournement d'un défaut des Command Line Tools 16.x : module.modulemap en double
# (« redefinition of module 'SwiftBridging' »). On le masque par une surcouche de fichiers.
: > build/empty.modulemap
cat > build/vfs.yaml <<VFS
{ "version": 0, "case-sensitive": false, "roots": [ { "type": "directory",
  "name": "/Library/Developer/CommandLineTools/usr/include/swift",
  "contents": [ { "type": "file", "name": "module.modulemap", "external-contents": "$PWD/build/empty.modulemap" } ] } ] }
VFS
FLAGS=(-vfsoverlay build/vfs.yaml -Xcc -ivfsoverlay -Xcc build/vfs.yaml -parse-as-library -target arm64-apple-macosx14.0 -swift-version 5)
# swiftc direct : évite SwiftPM (son manifeste ne se lie pas avec certaines installations des Command Line Tools).
swiftc -O "${FLAGS[@]}" Sources/VHSOrganizer/*.swift -o build/VHSOrganizer
APP="build/VHS Organizer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/VHSOrganizer "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp Icon/AppIcon.icns "$APP/Contents/Resources/"
# Traductions : fr (source), en (aussi langue de repli), es, it, de.
cp -R Resources/*.lproj "$APP/Contents/Resources/"
codesign --force -s - "$APP"
echo "OK : $APP"
