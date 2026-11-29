# 0009. Выбор модели распознавания с поддержкой Qwen

- Статус: accepted
- Дата записи в журнале: 2026-11-29
- Дата исходной постановки: 2026-09-03

## Контекст и проблема

Требовалось дать пользователю выбор Qwen и сохранить доступные модели.

## Рассмотренные варианты

Поддержка FluidAudio рядом со speech-swift создала бы два механизма загрузки и каталога кеша.

## Решение

Использовать speech-swift для семейства поддерживаемых им моделей и переключать модель через настройки. Подробности в [ADR 0002](0002-speech-swift-and-macos-15.md).

## Последствия

Смена библиотеки поднимает минимальную версию macOS до 15. Незавершённые проверки перечислены в исходном плане.

## Исходные материалы

- [Контекст, решения и альтернативы](materials/add-model-choice-with-qwen/design.md)
- [Постановка](materials/add-model-choice-with-qwen/proposal.md)
- [План и состояние задач](materials/add-model-choice-with-qwen/tasks.md)
- [model-lifecycle](materials/add-model-choice-with-qwen/specs/model-lifecycle/spec.md)
- [model-selection](materials/add-model-choice-with-qwen/specs/model-selection/spec.md)
