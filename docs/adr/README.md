# Архитектурные решения

По одному файлу на решение, нумерация сквозная. Формат и правила ведения — `~/.agents/standards/adr.md`.
Решение фиксируется в тот же заход, что и код, который его воплощает, вместе с отвергнутыми
вариантами: без них следующий читатель повторит уже пройденный путь.

| Решение | Статус | О чём |
|---|---|---|
| [0001](0001-apple-silicon-only-and-fluidaudio-0-15.md) | принято | Сборка только под arm64 и переход на FluidAudio 0.15.6; почему `ARCHS` приходится передавать аргументом `xcodebuild`, а не только через `project.yml` |
| [0002](0002-speech-swift-and-macos-15.md) | принято | Замена FluidAudio на `soniqo/speech-swift`, порог macOS 15 и цена этой зависимости; почему выбор модели без неё оказывался пустым |
| [0003](0003-serialized-recognition-and-shared-capture.md) | принято | Последовательное распознавание вне UI, общий захват и проверка владения полем |
| [0004](0004-gigaam-own-inference-default-unchanged.md) | принято | GigaAM v3 своим инференсом на onnxruntime; почему модель по умолчанию пока не меняется и чего не хватает замеру |
| [0005](0005-local-recognition-only.md) | принято | Удаление распознавания через Groq и OpenAI и конфигурации `ReleaseOffline`: обещание приватности верно для любой сборки |
| [0006](0006-dmg-without-developer-id.md) | принято | Образ в GitHub Releases с самоподписанной подписью без Developer ID: почему так, путь первого запуска через «Всё равно открыть», отказ от `create-dmg` |
| [0007](0007-self-relocation-without-letsmove.md) | принято | Перенос в программы при первом запуске своей реализацией: почему не LetsMove, выбор папки без пароля администратора, ZIP рядом с образом |

## Решения и материалы проекта

Статусы отражают архитектурный выбор. Выполненные задачи и оставшиеся проверки перечислены в исходных чек-листах.

- [0008. Распознавание речи через GigaAM](0008-add-gigaam-recognition.md) — accepted
- [0009. Выбор модели распознавания с поддержкой Qwen](0009-add-model-choice-with-qwen.md) — accepted
- [0010. Предложение о голосовых командах](0010-add-voice-commands.md) — proposed
- [0011. Жизненный цикл голосовой диктовки](0011-stabilize-dictation-lifecycle.md) — accepted
- [0012. Локальная сборка для корпоративных Mac](0012-harden-macos-for-corporate-rollout.md) — superseded by ADR-0015
- [0013. Качество расшифровок и пунктуации](0013-improve-transcript-quality.md) — accepted
- [0014. Перемещение приложения при первом запуске](0014-move-to-applications-on-first-launch.md) — accepted
- [0015. Сборка и распространение публичной версии](0015-prepare-public-release.md) — accepted
- [dictation-safety](materials/requirements/dictation-safety/spec.md)
- [input-capture-boundaries](materials/requirements/input-capture-boundaries/spec.md)
- [local-build-install](materials/requirements/local-build-install/spec.md)
- [local-data-protection](materials/requirements/local-data-protection/spec.md)
- [offline-only-mode](materials/requirements/offline-only-mode/spec.md)
- [security-disclosure](materials/requirements/security-disclosure/spec.md)
- [supply-chain-integrity](materials/requirements/supply-chain-integrity/spec.md)
