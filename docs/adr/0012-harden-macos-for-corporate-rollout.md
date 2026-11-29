# 0012. Локальная сборка для корпоративных Mac

- Статус: superseded by ADR-0015
- Дата записи в журнале: 2026-11-29
- Дата исходной постановки: 2026-09-03
- Заменено [ADR 0015](0015-prepare-public-release.md).

## Контекст и проблема

Корпоративным Mac требовалась сборка, в которой сетевое распознавание технически недоступно.

## Рассмотренные варианты

Настройка в интерфейсе оставляла бы код онлайн-провайдеров внутри поставляемого приложения.

## Решение

На этом этапе использовали отдельную конфигурацию ReleaseOffline с флагом OFFLINE_ONLY.

## Последствия

Приходилось поддерживать два варианта поставки. Затем [ADR 0015](0015-prepare-public-release.md) закрепил локальное распознавание во всех сборках.

## Исходные материалы

- [Контекст, решения и альтернативы](materials/2026-10-07-harden-macos-for-corporate-rollout/design.md)
- [Постановка](materials/2026-10-07-harden-macos-for-corporate-rollout/proposal.md)
- [План и состояние задач](materials/2026-10-07-harden-macos-for-corporate-rollout/tasks.md)
- [Результаты ревью](materials/2026-10-07-harden-macos-for-corporate-rollout/review.md)
- [input-capture-boundaries](materials/2026-10-07-harden-macos-for-corporate-rollout/specs/input-capture-boundaries/spec.md)
- [local-build-install](materials/2026-10-07-harden-macos-for-corporate-rollout/specs/local-build-install/spec.md)
- [local-data-protection](materials/2026-10-07-harden-macos-for-corporate-rollout/specs/local-data-protection/spec.md)
- [offline-only-mode](materials/2026-10-07-harden-macos-for-corporate-rollout/specs/offline-only-mode/spec.md)
- [security-disclosure](materials/2026-10-07-harden-macos-for-corporate-rollout/specs/security-disclosure/spec.md)
- [supply-chain-integrity](materials/2026-10-07-harden-macos-for-corporate-rollout/specs/supply-chain-integrity/spec.md)
