# Voca для macOS

Нативное menu bar приложение (Swift 6, SwiftUI): push-to-talk диктовка (⌃⌥ по умолчанию), транскрипция через Groq/OpenAI Whisper, вставка текста в активное приложение, история в SwiftData.

## Сборка

```bash
# Debug
xcodebuild -project Voca.xcodeproj -scheme Voca -configuration Debug build

# Release + установка в /Applications
xcodebuild -project Voca.xcodeproj -scheme Voca -configuration Release build
```

Перед сборкой скопируй `Secrets.xcconfig.template` в `Secrets.xcconfig` и заполни значения.

## Разрешения (TCC)

Приложению нужны три разрешения: Микрофон, Универсальный доступ (вставка ⌘V), Мониторинг ввода (глобальный хоткей). Онбординг проводит по ним при первом запуске; после выдачи хоткей включается автоматически, без перезапуска.

**Важно про пересборки:** без сертификата разработчика сборка подписывается ad-hoc («Sign to Run Locally»), и подпись меняется при каждой пересборке. macOS привязывает разрешения Accessibility/Input Monitoring к подписи, поэтому после пересборки их нужно выдавать заново (выключить и включить тумблер в Системных настройках). Лечится стабильной подписью — Apple Development сертификатом или самоподписанным сертификатом для кода.

Рабочую версию держи в `/Applications` — стабильный путь, разрешения выдаются один раз и живут до следующей замены бинарника.

## API-ключи

Ключи провайдеров (Groq/OpenAI/OpenRouter) хранятся в login Keychain под сервисом `com.semyonsurkov.voca` (`api_key_groq` и т.д.), задаются в Настройках приложения.

## Логи

```bash
log stream --predicate 'subsystem == "com.semyonsurkov.voca"' --style compact
```
