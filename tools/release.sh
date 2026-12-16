#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

REPO="${RELEASE_REPO:-andrew4opensource/mynotch}"
BUMP="${1:-patch}"
SPEC="project.yml"
DMG="dist/MyNotch.dmg"

usage() {
  echo "usage: tools/release.sh [patch|minor|major|current|X.Y.Z]" >&2
  echo "  patch|minor|major  bump the version, then build, notarize, tag and publish" >&2
  echo "  current            publish the version already in $SPEC without bumping" >&2
  echo "  X.Y.Z              publish this exact version" >&2
  exit 1
}

die() {
  echo "error: $*" >&2
  exit 1
}

for cmd in git gh xcodegen xcrun; do
  command -v "$cmd" >/dev/null || die "$cmd is not installed"
done

gh auth status >/dev/null 2>&1 || die "gh is not logged in (run: gh auth login)"

[[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || die "release from the main branch"
[[ -z "$(git status --porcelain)" ]] || die "working tree is not clean; commit or stash first"

git fetch --quiet origin main --tags
[[ "$(git rev-list --count HEAD..origin/main)" == "0" ]] || die "main is behind origin/main; pull first"

CURRENT="$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' "$SPEC")"
BUILD="$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' "$SPEC")"
[[ "$CURRENT" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "cannot read MARKETING_VERSION from $SPEC"
[[ "$BUILD" =~ ^[0-9]+$ ]] || die "cannot read CURRENT_PROJECT_VERSION from $SPEC"

IFS=. read -r MAJOR MINOR PATCH <<<"$CURRENT"
BUMPED=1
case "$BUMP" in
  patch) NEXT="$MAJOR.$MINOR.$((PATCH + 1))" ;;
  minor) NEXT="$MAJOR.$((MINOR + 1)).0" ;;
  major) NEXT="$((MAJOR + 1)).0.0" ;;
  current) NEXT="$CURRENT"; BUMPED=0 ;;
  [0-9]*.[0-9]*.[0-9]*) NEXT="$BUMP" ;;
  *) usage ;;
esac
[[ "$NEXT" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage

TAG="v$NEXT"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 && die "release $TAG already exists on $REPO"

if [[ "$NEXT" != "$CURRENT" ]]; then
  NEXT_BUILD=$((BUILD + 1))
  sed -i '' \
    -e "s/^\( *MARKETING_VERSION: \)\".*\"/\1\"$NEXT\"/" \
    -e "s/^\( *CURRENT_PROJECT_VERSION: \)\".*\"/\1\"$NEXT_BUILD\"/" \
    "$SPEC"
  trap 'git checkout -- "$SPEC"' ERR
fi

echo "Releasing $TAG (was $CURRENT)"

tools/notarize.sh

[[ -f "$DMG" ]] || die "$DMG was not produced"
xcrun stapler validate "$DMG"

if [[ "$NEXT" != "$CURRENT" ]]; then
  git add "$SPEC"
  git commit -m "Release $TAG"
  trap - ERR
fi

git tag -a "$TAG" -m "mynotch $NEXT"
git push origin main "$TAG"

gh release create "$TAG" "$DMG" \
  -R "$REPO" \
  --title "mynotch $NEXT" \
  --generate-notes \
  --verify-tag \
  --latest

echo "Published: https://github.com/$REPO/releases/tag/$TAG"
echo "Download:  https://github.com/$REPO/releases/latest/download/MyNotch.dmg"
