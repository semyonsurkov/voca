#!/usr/bin/env bash
# Публикация собранного образа в GitHub Releases.
#
#   ./scripts/release.sh
#
# Берёт dist/Voca-<версия>.dmg, собранный scripts/make-dmg.sh, показывает, что
# будет опубликовано, и ждёт ввода yes. Без подтверждения ничего не уходит.
# Примечания к выпуску читаются из docs/releases/<версия>.md.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
REPO="semyonsurkov/voca"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[33mВнимание:\033[0m %s\n' "$1" >&2; }

command -v gh >/dev/null 2>&1 || fail "не найден gh. Установите: brew install gh, затем gh auth login"

VERSION="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\{0,1\}\([0-9][0-9.]*\)"\{0,1\}.*/\1/p' "$APP_DIR/project.yml" | head -1)"
[ -n "$VERSION" ] || fail "не нашёл MARKETING_VERSION в apps/macos/project.yml"
TAG="v$VERSION"
DMG="$REPO_ROOT/dist/Voca-$VERSION.dmg"
NOTES="$REPO_ROOT/docs/releases/$VERSION.md"

cd "$REPO_ROOT"
# Тег ставится на HEAD, поэтому несохранённые правки не попали бы ни в
# образ, ни в историю, и выпуск нельзя было бы воспроизвести из тега.
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "в рабочем дереве есть незакоммиченные изменения"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && fail "тег $TAG уже существует локально"
git ls-remote --exit-code --tags github "refs/tags/$TAG" >/dev/null 2>&1 && fail "тег $TAG уже есть в github"
[ -f "$DMG" ] || fail "нет $DMG, соберите его: ./scripts/make-dmg.sh"
[ -f "$NOTES" ] || fail "нет примечаний к выпуску $NOTES"
# Выпуск ссылается на коммит в GitHub, поэтому он должен быть там раньше тега.
git fetch -q github main
git merge-base --is-ancestor HEAD github/main || fail "коммит $(git rev-parse --short HEAD) ещё не в github/main, сначала запушьте main"
# Образ старше последнего коммита собран не из того, что будет помечено тегом.
[ "$(stat -f %m "$DMG")" -ge "$(git log -1 --format=%ct)" ] || fail "образ собран до последнего коммита, пересоберите: ./scripts/make-dmg.sh"

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
BODY="$(mktemp)"
trap 'rm -f "$BODY"' EXIT
{
  cat "$NOTES"
  printf '\n---\n\nSHA-256 `Voca-%s.dmg`: `%s`\n' "$VERSION" "$SHA"
} > "$BODY"

printf '\n'
info "репозиторий: $REPO"
info "тег: $TAG на $(git rev-parse --short HEAD)"
info "файл: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
info "SHA-256: $SHA"
printf '\n--- примечания ---\n'
cat "$BODY"
printf -- '------------------\n\n'

read -r -p "Опубликовать выпуск $TAG? Введите yes: " answer
[ "$answer" = "yes" ] || { info "отменено, ничего не опубликовано"; exit 0; }

git tag -a "$TAG" -m "Voca $VERSION"
# Сначала GitHub и выпуск, зеркала последними: сбой зеркала не должен
# оставлять тег без выпуска, на котором повторный запуск упёрся бы в проверку.
git push github "$TAG"
gh release create "$TAG" "$DMG" --repo "$REPO" --title "Voca $VERSION" --notes-file "$BODY" --verify-tag
for remote in $(git remote); do
  [ "$remote" = "github" ] && continue
  git push "$remote" "$TAG" || warn "тег не ушёл в $remote, допушьте вручную: git push $remote $TAG"
done
info "готово: https://github.com/$REPO/releases/tag/$TAG"
