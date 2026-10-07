#!/usr/bin/env bash
# Публикация собранного образа в релизы GitHub, GitLab и GitVerse.
#
#   ./scripts/release.sh
#   GITVERSE_TOKEN=<токен> ./scripts/release.sh
#
# Берёт dist/Voca-<версия>.dmg, собранный scripts/make-dmg.sh, показывает, что
# будет опубликовано, и ждёт ввода yes. Без подтверждения ничего не уходит.
# Примечания к выпуску читаются из docs/releases/<версия>.md.
#
# GitHub публикуется через gh, GitLab через glab, GitVerse через публичный API
# с токеном из GITVERSE_TOKEN (создаётся в настройках профиля GitVerse). Без
# glab или токена соответствующий релиз пропускается с подсказкой, тег туда
# всё равно уходит.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
REPO="semyonsurkov/voca"
GITVERSE_API="https://api.gitverse.ru"
# Без этого заголовка API GitVerse отвечает 415 на любой запрос.
GITVERSE_ACCEPT="application/vnd.gitverse.object+json;version=1"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[33mВнимание:\033[0m %s\n' "$1" >&2; }

command -v gh >/dev/null 2>&1 || fail "не найден gh. Установите: brew install gh, затем gh auth login"

VERSION="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\{0,1\}\([0-9][0-9.]*\)"\{0,1\}.*/\1/p' "$APP_DIR/project.yml" | head -1)"
[ -n "$VERSION" ] || fail "не нашёл MARKETING_VERSION в apps/macos/project.yml"
TAG="v$VERSION"
DMG="$REPO_ROOT/dist/Voca-$VERSION.dmg"
ZIP="$REPO_ROOT/dist/Voca-$VERSION.zip"
NOTES="$REPO_ROOT/docs/releases/$VERSION.md"

cd "$REPO_ROOT"
# Тег ставится на HEAD, поэтому несохранённые правки не попали бы ни в
# образ, ни в историю, и выпуск нельзя было бы воспроизвести из тега.
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "в рабочем дереве есть незакоммиченные изменения"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && fail "тег $TAG уже существует локально"
git ls-remote --exit-code --tags github "refs/tags/$TAG" >/dev/null 2>&1 && fail "тег $TAG уже есть в github"
[ -f "$DMG" ] || fail "нет $DMG, соберите его: ./scripts/make-dmg.sh"
[ -f "$ZIP" ] || fail "нет $ZIP, соберите его: ./scripts/make-dmg.sh"
[ -f "$NOTES" ] || fail "нет примечаний к выпуску $NOTES"
# Выпуск ссылается на коммит в GitHub, поэтому он должен быть там раньше тега.
git fetch -q github main
git merge-base --is-ancestor HEAD github/main || fail "коммит $(git rev-parse --short HEAD) ещё не в github/main, сначала запушьте main"
# Образ старше последнего коммита собран не из того, что будет помечено тегом.
for file in "$DMG" "$ZIP"; do
  [ "$(stat -f %m "$file")" -ge "$(git log -1 --format=%ct)" ] || fail "$(basename "$file") собран до последнего коммита, пересоберите: ./scripts/make-dmg.sh"
done

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
ZIP_SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
BODY="$(mktemp)"
trap 'rm -f "$BODY"' EXIT
{
  cat "$NOTES"
  printf '\n---\n\nSHA-256 `Voca-%s.dmg`: `%s`\n\nSHA-256 `Voca-%s.zip`: `%s`\n' "$VERSION" "$SHA" "$VERSION" "$ZIP_SHA"
} > "$BODY"

printf '\n'
info "репозиторий: $REPO"
info "тег: $TAG на $(git rev-parse --short HEAD)"
info "файл: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
info "SHA-256: $SHA"
info "архив: $ZIP, SHA-256: $ZIP_SHA"
printf '\n--- примечания ---\n'
cat "$BODY"
printf -- '------------------\n\n'

read -r -p "Опубликовать выпуск $TAG? Введите yes: " answer
[ "$answer" = "yes" ] || { info "отменено, ничего не опубликовано"; exit 0; }

git tag -a "$TAG" -m "Voca $VERSION"
# Сначала GitHub и выпуск, зеркала последними: сбой зеркала не должен
# оставлять тег без выпуска, на котором повторный запуск упёрся бы в проверку.
git push github "$TAG"
gh release create "$TAG" "$DMG" "$ZIP" --repo "$REPO" --title "Voca $VERSION" --notes-file "$BODY" --verify-tag
pushed=" github "
for remote in $(git remote); do
  [ "$remote" = "github" ] && continue
  if git push "$remote" "$TAG"; then
    pushed="$pushed$remote "
  else
    warn "тег не ушёл в $remote, допушьте вручную: git push $remote $TAG"
  fi
done

# Подсказка при сбое релиза зависит от того, дошёл ли туда тег: без тега
# релиз создавать не на чем, и сначала нужен git push.
tag_hint() {
  case "$pushed" in
    *" $1 "*) printf 'тег там уже есть' ;;
    *) printf 'сначала git push %s %s' "$1" "$TAG" ;;
  esac
}

# Хост указан явно: без него glab берёт хост из своего конфига, который
# может смотреть на корпоративный GitLab.
GITLAB_REPO="gitlab.com/$REPO"
if command -v glab >/dev/null 2>&1; then
  glab release create "$TAG" "$DMG" "$ZIP" --repo "$GITLAB_REPO" --name "Voca $VERSION" --notes-file "$BODY" \
    || warn "релиз в GitLab не создан, $(tag_hint origin): glab release create $TAG $DMG $ZIP --repo $GITLAB_REPO"
else
  warn "нет glab, релиз в GitLab пропущен: brew install glab, затем glab release create $TAG $DMG $ZIP --repo $GITLAB_REPO"
fi

# Токен уходит в curl через подстановку процесса, а не аргументом: заголовок
# в argv виден любому пользователю машины через ps, пока грузится образ.
gitverse_auth() { printf 'Authorization: Bearer %s\n' "$GITVERSE_TOKEN"; }

if [ -n "${GITVERSE_TOKEN:-}" ]; then
  release_json="$(python3 -c 'import json,sys; print(json.dumps({"tag_name": sys.argv[1], "name": sys.argv[2], "body": open(sys.argv[3]).read()}))' \
    "$TAG" "Voca $VERSION" "$BODY")"
  if response="$(curl -fsS -X POST "$GITVERSE_API/repos/$REPO/releases" \
      -H @<(gitverse_auth) -H "Accept: $GITVERSE_ACCEPT" -H "Content-Type: application/json" \
      -d "$release_json")"; then
    release_id="$(printf '%s' "$response" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])' 2>/dev/null || true)"
    if [ -z "$release_id" ]; then
      warn "релиз в GitVerse создан, но id в ответе не найден: загрузите образ вручную на странице релиза"
    else
      for file in "$DMG" "$ZIP"; do
        curl -fsS -X POST "$GITVERSE_API/repos/$REPO/releases/$release_id/assets?name=$(basename "$file")" \
          -H @<(gitverse_auth) -H "Accept: $GITVERSE_ACCEPT" \
          -F "attachment=@$file" >/dev/null \
          || warn "релиз в GitVerse создан, но $(basename "$file") не загрузился: добавьте его вручную на странице релиза"
      done
    fi
  else
    warn "релиз в GitVerse не создан, $(tag_hint gitverse): создайте релиз на странице репозитория"
  fi
else
  warn "GITVERSE_TOKEN не задан, релиз в GitVerse пропущен, $(tag_hint gitverse)"
fi

info "готово: https://github.com/$REPO/releases/tag/$TAG"
