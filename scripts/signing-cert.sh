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

# Системный openssl (LibreSSL), а не первый в PATH: OpenSSL 3 из Homebrew по
# умолчанию шифрует PKCS#12 так, что security import его не принимает.
OPENSSL=/usr/bin/openssl
[ -x "$OPENSSL" ] || fail "не найден $OPENSSL"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

trust_and_verify() {
  info "разрешаю сертификату подписывать код (macOS попросит пароль)"
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$WORK/cert.pem"
  # Без списка разделов ключа codesign спрашивал бы доступ к ключу при каждой
  # сборке, а сборка без экрана, например по SSH, на этом шаге падала бы.
  info "разрешаю codesign пользоваться ключом без запроса (macOS спросит пароль связки ключей)"
  # -l ограничивает правку ключом Voca: без метки -s переписал бы списки у
  # всех ключей подписи в связке, включая ключи чужих приложений.
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -l "$NAME" "$KEYCHAIN" >/dev/null
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  case "$IDENTITIES" in
    *"\"$NAME\""*) ;;
    *) fail "сертификат в связке ключей, но не годится для подписи. Откройте «Связку ключей», найдите '$NAME' и проверьте, что у него есть закрытый ключ" ;;
  esac
}

# Сертификат мог остаться недоверенным, если прошлый запуск оборвался после
# импорта, например на отменённом запросе пароля. find-identity -v его не
# видит, и без этой проверки появился бы второй сертификат с тем же именем.
# -c ищет подстроку, поэтому имя сверяется целиком по полю метки.
CERTS="$(security find-certificate -a -c "$NAME" "$KEYCHAIN" 2>/dev/null || true)"
EXACT="$(printf '%s\n' "$CERTS" | grep -cF "\"labl\"<blob>=\"$NAME\"" || true)"
LOOSE="$(printf '%s\n' "$CERTS" | grep -c '"labl"<blob>=' || true)"
if [ "$EXACT" -gt 0 ]; then
  # Выгрузка по имени ищет подстроку, и при соседнем сертификате вроде
  # «$NAME old» выгрузился бы не тот, поэтому неоднозначность останавливает.
  [ "$EXACT" -eq 1 ] && [ "$LOOSE" -eq 1 ] \
    || fail "в связке ключей несколько сертификатов с именем, содержащим '$NAME'. Удалите лишние в «Связке ключей» и запустите снова"
  info "сертификат '$NAME' уже в связке ключей, но не доверен для подписи кода, довожу его"
  security find-certificate -c "$NAME" -p "$KEYCHAIN" > "$WORK/cert.pem"
  trust_and_verify
  write_identity
  info "готово"
  exit 0
fi

info "создаю сертификат '$NAME'"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days "$VALID_DAYS" \
  -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

# Пароль контейнера нужен только на время импорта: security не принимает
# PKCS#12 без пароля, а сам файл живёт во временном каталоге секунды.
P12_PASS="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" pkcs12 -export -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$NAME" -passout "pass:$P12_PASS" -out "$WORK/cert.p12"

info "импортирую в связку ключей «Вход»"
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign >/dev/null

trust_and_verify
write_identity
warn "сделайте резервную копию сертификата вне репозитория: «Связка ключей» → '$NAME' → Экспортировать (.p12). Новый сертификат вместо потерянного сбросит разрешения у всех, кто поставил приложение."
info "готово"
