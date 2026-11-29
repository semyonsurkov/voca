# 0014. Перемещение приложения при первом запуске

- Статус: accepted
- Дата записи в журнале: 2026-11-29
- Дата исходной постановки: 2026-10-07

## Контекст и проблема

При первом запуске из образа приложение должно предложить перенос в программы. Решение не должно требовать прав администратора.

## Рассмотренные варианты

LetsMove потребовала бы включить исходники Objective-C и изменить механизм повышения прав.

## Решение

Выполнять перенос кодом на Swift через FileManager с перезапуском приложения. Полный выбор описан в [ADR 0007](0007-self-relocation-without-letsmove.md).

## Последствия

Пользователю доступен целевой каталог без административного пароля. Сценарий переноса поддерживается внутри проекта.

## Исходные материалы

- [Контекст, решения и альтернативы](materials/move-to-applications-on-first-launch/design.md)
- [Постановка](materials/move-to-applications-on-first-launch/proposal.md)
- [План и состояние задач](materials/move-to-applications-on-first-launch/tasks.md)
- [app-relocation](materials/move-to-applications-on-first-launch/specs/app-relocation/spec.md)
- [release-distribution](materials/move-to-applications-on-first-launch/specs/release-distribution/spec.md)
