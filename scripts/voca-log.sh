#!/usr/bin/env bash
# Журнал Voca: что приложение делало по шагам, новые записи сверху.
#
#   ./scripts/voca-log.sh            последние 10 минут
#   ./scripts/voca-log.sh 2h         за два часа
#   ./scripts/voca-log.sh live       поток в реальном времени, старые снизу невозможны
#   ./scripts/voca-log.sh 10m all    вместе с отладочными записями
#
# Отладочные уровни .debug и .info система по умолчанию на диск не пишет,
# поэтому в режиме `all` они видны только после включения:
#
#   sudo log config --subsystem com.semyonsurkov.voca --mode "level:debug,persist:debug"
#
# Обратно:
#
#   sudo log config --subsystem com.semyonsurkov.voca --reset
set -euo pipefail

SUBSYSTEM="com.semyonsurkov.voca"
PREDICATE="subsystem == \"$SUBSYSTEM\""
RANGE="${1:-10m}"
LEVEL="${2:-default}"

format() {
  sed -E 's/^([0-9-]+ )?([0-9:]+)\.[0-9]+ +([A-Za-z]+) +Voca\[[0-9:a-z]+\] +\[com\.semyonsurkov\.voca:([A-Za-z]+)\] +/\2  \3  \4  /'
}

if [ "$RANGE" = "live" ]; then
  exec /usr/bin/log stream --predicate "$PREDICATE" --style compact --level "$LEVEL"
fi

# Новые записи сверху: так последняя попытка видна без прокрутки.
/usr/bin/log show --predicate "$PREDICATE" --last "$RANGE" --style compact --info --debug 2>/dev/null \
  | { [ "$LEVEL" = "all" ] && cat || grep -vE ' (I|D) +Voca\[' ; } \
  | format \
  | tail -r
