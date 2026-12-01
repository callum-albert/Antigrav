#!/usr/bin/env bash
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: bash ./release.sh v0.1.0"
  exit 1
fi

TAG="$1"
VERSION="${TAG#v}"
ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "🚀 Building local macOS native Antigrav ${TAG}..."
VERSION="$VERSION" bash "$ROOT_DIR/build_dmg.sh"

cd "$ROOT_DIR"
if ! git rev-parse "$TAG" >/dev/null 2>&1; then
  git tag -a "$TAG" -m "Release $TAG"
  git push origin "$TAG"
fi

if gh release view "$TAG" >/dev/null 2>&1; then
  echo "♻️ Updating existing release ${TAG} with local macOS native DMG..."
  gh release upload "$TAG" "$ROOT_DIR/dist/Antigrav.dmg" --clobber
else
  echo "📦 Publishing GitHub Release ${TAG}..."
  gh release create "$TAG" "$ROOT_DIR/dist/Antigrav.dmg" --title "$TAG" --generate-notes
fi

echo "✅ Published ${TAG}: https://github.com/callum-albert/Antigrav/releases/tag/${TAG}"
