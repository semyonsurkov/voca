#!/usr/bin/env bash
# Создаёт постоянный самоподписанный сертификат подписи кода и прописывает
# его в apps/macos/Signing.xcconfig.
#
#   ./scripts/signing-cert.sh            имя по умолчанию «Voca Dev Signing»
#   ./scripts/signing-cert.sh "Моё имя"  другое имя сертификата
#
# Зачем. macOS привязывает выданные Универсальный доступ и Мониторинг ввода к
# подписи кода. Ad-hoc подпись меняется с каждой сборкой, и разрешения
# слетают; постоянный сертификат делает подпись одинаковой между сборками и
# между версиями релиза.
#
# Сертификат кладётся в связку ключей «Вход». Закрытый ключ из неё не
# выходит и в репозиторий не попадает. macOS попросит пароль один раз, когда
# скрипт разрешит сертификату подписывать код.
set -euo pipefail

NAME="${1:-Voca Dev Signing}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
# Срок с запасом: истёкший сертификат заставил бы пересоздать его, а новый
# сертификат сбрасывает разрешения у всех, кто уже поставил приложение.
VALID_DAYS=3650

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[33mВнимание:\033[0m %s\n' "$1" >&2; }

# shellcheck source=lib/signing.sh
. "$REPO_ROOT/scripts/lib/signing.sh"

write_identity() {
  ensure_signing_config
  local signing="$APP_DIR/Signing.xcconfig"
  if grep -qE '^[[:space:]]*VOCA_SIGN_IDENTITY' "$signing"; then
    sed -i '' -E "s|^[[:space:]]*VOCA_SIGN_IDENTITY[[:space:]]*=.*$|VOCA_SIGN_IDENTITY = $NAME|" "$signing"
  else
    printf 'VOCA_SIGN_IDENTITY = %s\n' "$NAME" >> "$signing"
  fi
  info "Signing.xcconfig: VOCA_SIGN_IDENTITY = $NAME"
}

# Вывод читается в переменную, а не через конвейер: под pipefail ранний выход
# grep даёт ложный отказ. Имя сравнивается с кавычками, иначе «Voca» сошлось
# бы с «Voca Dev Signing».
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
case "$IDENTITIES" in
  *"\"$NAME\""*)
    info "сертификат '$NAME' уже есть, новый не создаю: пересоздание сбросило бы разрешения у всех установок"
    write_identity
    exit 0 ;;
esac

command -v openssl >/dev/null 2>&1 || fail "не найден openssl"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

info "создаю сертификат '$NAME'"
openssl req -x509 -newkey rsa:2048 -nodes -days "$VALID_DAYS" \
  -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

# Пароль контейнера нужен только на время импорта: security не принимает
# PKCS#12 без пароля, а сам файл живёт во временном каталоге секунды.
P12_PASS="$(openssl rand -hex 16)"
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$NAME" -passout "pass:$P12_PASS" -out "$WORK/cert.p12"

info "импортирую в связку ключей «Вход»"
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign >/dev/null

info "разрешаю сертификату подписывать код (macOS попросит пароль)"
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$WORK/cert.pem"

IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
case "$IDENTITIES" in
  *"\"$NAME\""*) ;;
  *) fail "сертификат импортирован, но не годится для подписи. Откройте «Связку ключей», найдите '$NAME' и проверьте, что у него есть закрытый ключ" ;;
esac

write_identity
warn "сделайте резервную копию сертификата вне репозитория: «Связка ключей» → '$NAME' → Экспортировать (.p12). Новый сертификат вместо потерянного сбросит разрешения у всех, кто поставил приложение."
info "готово"
