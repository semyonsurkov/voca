# 0015. Сборка и распространение публичной версии

- Статус: accepted
- Дата записи в журнале: 2026-11-29
- Дата исходной постановки: 2026-10-07
- Заменяет режим сборки из [ADR 0012](0012-harden-macos-for-corporate-rollout.md).

## Контекст и проблема

При публичном выпуске обещание локального распознавания должно действовать для любой сборки.

## Рассмотренные варианты

Две конфигурации со скрываемыми флагом онлайн-провайдерами требовали двойной проверки, а приватность зависела от выбранной сборки.

## Решение

Удалить онлайн-провайдеров и ReleaseOffline и выпускать приложение с локальным распознаванием. Это заменяет прежний отдельный локальный режим из [ADR 0012](0012-harden-macos-for-corporate-rollout.md).

## Последствия

У всех сборок один набор провайдеров. Решения о приватности и формате распространения приведены в [ADR 0005](0005-local-recognition-only.md) и [ADR 0006](0006-dmg-without-developer-id.md).

## Исходные материалы

- [Контекст, решения и альтернативы](materials/prepare-public-release/design.md)
- [Постановка](materials/prepare-public-release/proposal.md)
- [План и состояние задач](materials/prepare-public-release/tasks.md)
- [app-identity](materials/prepare-public-release/specs/app-identity/spec.md)
- [dictation-input](materials/prepare-public-release/specs/dictation-input/spec.md)
- [input-capture-boundaries](materials/prepare-public-release/specs/input-capture-boundaries/spec.md)
- [local-build-install](materials/prepare-public-release/specs/local-build-install/spec.md)
- [offline-only-mode](materials/prepare-public-release/specs/offline-only-mode/spec.md)
- [release-distribution](materials/prepare-public-release/specs/release-distribution/spec.md)
