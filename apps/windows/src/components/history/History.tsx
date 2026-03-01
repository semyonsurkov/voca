import { useState } from 'react';
import { ChevronDown, ChevronUp } from 'lucide-react';

interface HistoryItem {
  id: string;
  icon: string;
  iconBg: string;
  text: string;
  time: string;
  app: string;
  duration: string;
}

const mockHistory: HistoryItem[] = [
  {
    id: '1',
    icon: '📩',
    iconBg: 'rgba(52,211,153,0.15)',
    text: 'Привет! Да, я видел твоё сообщение. Давай созвонимся в четверг в 15:00. Обсудим детали проекта и согласуем следующий этап разработки. Нужно также обсудить бюджет и сроки.',
    time: '12 мин назад',
    app: 'Telegram',
    duration: '0:12',
  },
  {
    id: '2',
    icon: '💡',
    iconBg: 'rgba(124,106,245,0.15)',
    text: 'Идея: добавить в приложение режим повторения слов по интервалу забывания. Это поможет пользователям лучше запоминать материал и улучшит retention.',
    time: '1 час назад',
    app: 'Notion',
    duration: '0:31',
  },
  {
    id: '3',
    icon: '📋',
    iconBg: 'rgba(251,191,36,0.15)',
    text: 'Task: реализовать экран онбординга с тремя шагами. Использовать Expo Router и добавить анимации переходов между экранами.',
    time: 'Вчера, 19:40',
    app: 'VS Code',
    duration: '0:45',
  },
];

const MAX_LINES_COLLAPSED = 2;

function HistoryItem({ item }: { item: HistoryItem }) {
  const [isExpanded, setIsExpanded] = useState(false);

  const shouldCollapse = item.text.length > 80;
  const showExpandButton = shouldCollapse;

  return (
    <div
      style={styles.item}
      onClick={() => showExpandButton && setIsExpanded(!isExpanded)}
    >
      <div style={{ ...styles.icon, background: item.iconBg }}>
        {item.icon}
      </div>
      <div style={styles.body}>
        <div style={styles.textWrapper}>
          <div style={{
            ...styles.text,
            display: showExpandButton && !isExpanded ? '-webkit-box' : 'block',
            WebkitLineClamp: showExpandButton && !isExpanded ? MAX_LINES_COLLAPSED : 'unset',
            WebkitBoxOrient: 'vertical',
          } as any}>
            {item.text}
          </div>
          {showExpandButton && !isExpanded && (
            <div style={styles.fade} />
          )}
        </div>
        <div style={styles.meta}>
          <span style={styles.time}>{item.time}</span>
          <span style={styles.app}>{item.app}</span>
          <span style={styles.duration}>{item.duration}</span>
        </div>
      </div>
      {showExpandButton && (
        <div style={styles.expandBtn}>
          {isExpanded ? (
            <ChevronUp size={16} style={styles.expandIcon} />
          ) : (
            <ChevronDown size={16} style={styles.expandIcon} />
          )}
        </div>
      )}
      <div style={styles.copyBtn}>⎘</div>
    </div>
  );
}

export function History() {
  return (
    <div style={styles.container}>
      <div style={styles.header}>
        <span style={styles.title}>Недавние записи</span>
        <button style={styles.viewAllBtn}>Вся история</button>
      </div>

      <div style={styles.list}>
        {mockHistory.map((item) => (
          <HistoryItem key={item.id} item={item} />
        ))}
      </div>
    </div>
  );
}

const styles = {
  container: {
    padding: '16px 24px 24px',
    flex: 1,
    display: 'flex',
    flexDirection: 'column' as const,
  } as const,

  header: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'space-between' as const,
    marginBottom: '12px',
  } as const,

  title: {
    fontSize: '12px',
    fontWeight: 500,
    color: 'var(--muted)',
    letterSpacing: '0.05em',
    textTransform: 'uppercase' as const,
  } as const,

  viewAllBtn: {
    padding: '4px 10px',
    fontSize: '11px',
    fontFamily: 'inherit',
    cursor: 'pointer',
    background: 'transparent',
    color: 'var(--muted)',
    border: '1px solid var(--border)',
    borderRadius: '5px',
  } as const,

  list: {
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '8px',
  } as const,

  item: {
    background: 'var(--surface2)',
    border: '1px solid var(--border)',
    borderRadius: '8px',
    padding: '12px 14px',
    cursor: 'pointer',
    transition: 'all 0.15s',
    display: 'flex',
    alignItems: 'flex-start' as const,
    gap: '12px',
  } as const,

  icon: {
    width: '30px',
    height: '30px',
    borderRadius: '7px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    fontSize: '13px',
    flexShrink: 0,
  } as const,

  body: {
    flex: 1,
    minWidth: 0,
  } as const,

  textWrapper: {
    position: 'relative' as const,
  } as const,

  text: {
    fontSize: '12.5px',
    color: 'var(--text)',
    lineHeight: 1.5,
    overflow: 'hidden',
  } as const,

  fade: {
    position: 'absolute' as const,
    bottom: 0,
    left: 0,
    right: 0,
    height: '1.5em',
    background: 'linear-gradient(transparent, var(--surface2))',
    pointerEvents: 'none' as const,
  } as const,

  meta: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '8px',
    marginTop: '6px',
  } as const,

  time: {
    fontSize: '11px',
    color: 'var(--muted)',
  } as const,

  app: {
    fontSize: '10px',
    color: 'var(--muted)',
    background: 'var(--surface)',
    border: '1px solid var(--border)',
    borderRadius: '4px',
    padding: '1px 6px',
  } as const,

  duration: {
    fontSize: '10px',
    color: 'var(--muted)',
  } as const,

  expandBtn: {
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    flexShrink: 0,
    padding: '4px',
    color: 'var(--muted)',
    transition: 'color 0.15s',
  } as const,

  expandIcon: {
    flexShrink: 0,
  } as const,

  copyBtn: {
    fontSize: '16px',
    color: 'var(--muted)',
    cursor: 'pointer',
    padding: '4px',
    transition: 'color 0.15s',
    flexShrink: 0,
  } as const,
};
