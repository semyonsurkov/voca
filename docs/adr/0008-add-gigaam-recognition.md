# 0008. Распознавание речи через GigaAM

- Статус: accepted
- Дата записи в журнале: 2026-11-29
- Дата исходной постановки: 2026-09-11

## Контекст и проблема

Для русской диктовки понадобился вариант GigaAM v3 до появления поддержки в общем пакете распознавания.

## Рассмотренные варианты

Ожидание поддержки в speech-swift привязало бы выпуск к срокам другой библиотеки.

## Решение

Запускать GigaAM v3 через C API ONNX Runtime. Выбранный ранее recognizer остаётся моделью по умолчанию, см. [ADR 0004](0004-gigaam-own-inference-default-unchanged.md).

## Последствия

Команда поддерживает свою обвязку инференса и проверяет её на контрольных записях.

## Исходные материалы

- [Контекст, решения и альтернативы](materials/add-gigaam-recognition/design.md)
- [Постановка](materials/add-gigaam-recognition/proposal.md)
- [План и состояние задач](materials/add-gigaam-recognition/tasks.md)
- [Результаты ревью](materials/add-gigaam-recognition/review.md)
- [model-lifecycle](materials/add-gigaam-recognition/specs/model-lifecycle/spec.md)
- [recognition-benchmark](materials/add-gigaam-recognition/specs/recognition-benchmark/spec.md)
