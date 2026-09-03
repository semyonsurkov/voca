#!/usr/bin/env bash
# Показывает журнал Voca: что приложение делало по шагам.
#
#   ./scripts/voca-log.sh          последние 10 минут
#   ./scripts/voca-log.sh 2h       за два часа
#   ./scripts/voca-log.sh live     поток в реальном времени
set -euo pipefail

PREDICATE='subsystem == "com.semyonsurkov.voca"'

if [ "${1:-}" = "live" ]; then
  exec /usr/bin/log stream --predicate "$PREDICATE" --style compact
fi

/usr/bin/log show --predicate "$PREDICATE" --last "${1:-10m}" --style compact \
  | sed -E 's/^([0-9-]+ )?([0-9:]+)\.[0-9]+ +[A-Za-z]+ +Voca\[[0-9:a-z]+\] +\[com\.semyonsurkov\.voca:([A-Za-z]+)\] +/\2  \3  /'
