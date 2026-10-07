# Подготовка Signing.xcconfig, общая для build-macos.sh и recognition-benchmark.sh:
# project.yml ссылается на этот файл, и xcodegen без него падает, кто бы из
# скриптов ни запустился первым.
#
# Ожидает переменную APP_DIR и функцию info.
ensure_signing_config() {
  local signing="$APP_DIR/Signing.xcconfig"
  local legacy="$APP_DIR/Secrets.xcconfig"
  [ -f "$signing" ] && return 0
  cp "$APP_DIR/Signing.xcconfig.template" "$signing"
  # До 0.9.0 идентичность подписи жила в Secrets.xcconfig. Переносится только
  # она: в старом файле лежали и ключи удалённых сервисов, им здесь не место,
  # а без переноса сборка молча ушла бы в ad-hoc и сбросила разрешения.
  if [ -f "$legacy" ] && grep -qE '^[[:space:]]*VOCA_SIGN_IDENTITY' "$legacy"; then
    grep -E '^[[:space:]]*VOCA_SIGN_IDENTITY' "$legacy" | tail -1 >> "$signing"
    info "идентичность подписи перенесена из Secrets.xcconfig в Signing.xcconfig, старый файл можно удалить"
  else
    info "Signing.xcconfig не найден, создан из шаблона"
  fi
}
