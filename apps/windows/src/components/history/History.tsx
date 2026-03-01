import { useState, useEffect } from 'react';
import { ChevronDown, ChevronUp } from 'lucide-react';
import { useLanguage } from '../../contexts/LanguageContext';

interface HistoryItem {
  id: string;
  icon: string;
  iconBg: string;
  text: string;
  time: string;
  app: string;
  duration: string;
}

function getMockHistory(language: 'ru' | 'en'): HistoryItem[] {
  return language === 'en'
    ? [
        {
          id: '1',
          icon: '📩',
          iconBg: 'rgba(52,211,153,0.15)',
          text: 'Hi! Yes, I saw your message. Let’s jump on a call on Thursday at 3:00 PM. We can review the project details, align on the next development stage, and discuss budget and timeline.',
          time: '12 min ago',
          app: 'Telegram',
          duration: '0:12',
        },
        {
          id: '2',
          icon: '💡',
          iconBg: 'rgba(124,106,245,0.15)',
          text: 'Idea: add a spaced repetition mode for words inside the app. It should help users memorize material better and improve retention.',
          time: '1 hour ago',
          app: 'Notion',
          duration: '0:31',
        },
        {
          id: '3',
          icon: '📋',
          iconBg: 'rgba(251,191,36,0.15)',
          text: 'Task: build a three-step onboarding screen. Use Expo Router and add transition animations between the screens.',
          time: 'Yesterday, 7:40 PM',
          app: 'VS Code',
          duration: '0:45',
        },
      ]
    : [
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
}

const MAX_LINES_COLLAPSED = 2;

function HistoryItem({ item, isCompact }: { item: HistoryItem; isCompact: boolean }) {
  const [isExpanded, setIsExpanded] = useState(false);

  const shouldCollapse = item.text.length > 80;
  const showExpandButton = shouldCollapse;

  return (
    <div
      style={{...styles.item, ...(isCompact && styles.itemCompact)}}
      onClick={() => showExpandButton && setIsExpanded(!isExpanded)}
    >
      <div style={{ ...styles.icon, ...(isCompact && styles.iconCompact), background: item.iconBg }}>
        {item.icon}
      </div>
      <div style={styles.body}>
        <div style={styles.textWrapper}>
          <div style={{
            ...styles.text,
            ...(isCompact && styles.textCompact),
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
        <div style={{...styles.meta, ...(isCompact && styles.metaCompact)}}>
          <span style={styles.time}>{item.time}</span>
          {!isCompact && <span style={styles.app}>{item.app}</span>}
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
      <div style={{...styles.copyBtn, ...(isCompact && styles.copyBtnCompact)}}>⎘</div>
    </div>
  );
}

export function History() {
  const { language } = useLanguage();
  const [isCompact, setIsCompact] = useState(false);
  const historyText = language === 'en'
    ? { recent: 'Recent recordings', viewAll: 'View all' }
    : { recent: 'Недавние записи', viewAll: 'Вся история' };
  const mockHistory = getMockHistory(language);

  useEffect(() => {
    const checkSize = () => {
      setIsCompact(window.innerWidth < 500);
    };
    checkSize();
    window.addEventListener('resize', checkSize);
    return () => window.removeEventListener('resize', checkSize);
  }, []);

  return (
    <div style={{...styles.container, ...(isCompact && styles.containerCompact)}}>
      <div style={styles.header}>
        <span style={styles.title}>{historyText.recent}</span>
        <button style={styles.viewAllBtn}>{historyText.viewAll}</button>
      </div>

      <div style={styles.list}>
        {mockHistory.map((item) => (
          <HistoryItem key={item.id} item={item} isCompact={isCompact} />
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

  containerCompact: {
    padding: '12px 16px 16px',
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
    overflow: 'hidden' as const,
    textOverflow: 'ellipsis' as const,
    whiteSpace: 'nowrap' as const,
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
    width: '100%',
    minWidth: 0,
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
    width: '100%',
    minWidth: 0,
    boxSizing: 'border-box' as const,
  } as const,

  itemCompact: {
    padding: '10px 12px',
    gap: '10px',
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

  iconCompact: {
    width: '26px',
    height: '26px',
    fontSize: '12px',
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
    overflowWrap: 'break-word' as const,
    wordBreak: 'break-word' as const,
    minWidth: 0,
  } as const,

  textCompact: {
    fontSize: '12px',
    lineHeight: 1.4,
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
    overflow: 'hidden' as const,
    minWidth: 0,
  } as const,

  metaCompact: {
    gap: '6px',
    flexWrap: 'wrap' as const,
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

  copyBtnCompact: {
    fontSize: '14px',
    padding: '2px',
  } as const,
};
