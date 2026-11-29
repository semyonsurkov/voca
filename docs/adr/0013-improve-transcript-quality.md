# 0013. Качество расшифровок и пунктуации

- Статус: accepted
- Дата записи в журнале: 2026-11-29
- Дата исходной постановки: 2026-09-06

## Контекст и проблема

Для сравнения распознавателей требовался воспроизводимый замер против эталонной расшифровки.

## Рассмотренные варианты

Доля ошибочных символов скрывает часть целиком неверно распознанных слов, которые человеку приходится исправлять.

## Решение

Считать долю ошибочных слов после приведения регистра и удаления пунктуации.

## Последствия

Пунктуацию оценивают отдельно. В исходном плане отмечено, какие этапы постобработки и проверок остались открытыми.

## Исходные материалы

- [Контекст, решения и альтернативы](materials/improve-transcript-quality/design.md)
- [Постановка](materials/improve-transcript-quality/proposal.md)
- [План и состояние задач](materials/improve-transcript-quality/tasks.md)
- [recognition-benchmark](materials/improve-transcript-quality/specs/recognition-benchmark/spec.md)
- [transcript-quality](materials/improve-transcript-quality/specs/transcript-quality/spec.md)
