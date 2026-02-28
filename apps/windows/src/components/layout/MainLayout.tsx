import { useState } from 'react';
import { Mic, History, Sparkles, BarChart3, Plug, Settings, MessageCircle, FileText, Mail, Keyboard, ChevronRight } from 'lucide-react';
import type { TabId } from '@voca/shared';

interface MainLayoutProps {
  children: React.ReactNode;
  activeTab: TabId;
  onTabChange: (tab: TabId) => void;
}

const SECTION_ICONS: Record<string, JSX.Element> = {
  'Основное': <ChevronRight size={12} />,
  'Интеграции': <ChevronRight size={12} />,
  'Настройки': <ChevronRight size={12} />,
};

const TAB_ICONS: Record<TabId, React.ElementType> = {
  dictation: Mic,
  history: History,
  'ai-commands': Sparkles,
  stats: BarChart3,
  integrations: Plug,
  settings: Settings,
};

export function MainLayout({ children, activeTab, onTabChange }: MainLayoutProps) {
  const [expandedSections, setExpandedSections] = useState<Set<string>>(new Set(['Основное']));

  const toggleSection = (section: string) => {
    setExpandedSections(prev => {
      const next = new Set(prev);
      if (next.has(section)) {
        next.delete(section);
      } else {
        next.add(section);
      }
      return next;
    });
  };

  // Group tabs by section
  const tabs = [
    { id: 'dictation' as TabId, label: 'Диктовка', icon: Mic, section: 'Основное' },
    { id: 'history' as TabId, label: 'История', icon: History, section: 'Основное', badge: '24' },
    { id: 'ai-commands' as TabId, label: 'AI-команды', icon: Sparkles, section: 'Основное' },
    { id: 'stats' as TabId, label: 'Статистика', icon: BarChart3, section: 'Основное' },
    { id: 'integrations' as TabId, label: 'Интеграции', icon: Plug, section: 'Интеграции' },
    { id: 'settings' as TabId, label: 'Настройки', icon: Settings, section: 'Настройки' },
  ];

  const sections = ['Основное', 'Интеграции', 'Настройки'];

  return (
    <div style={styles.container}>
      {/* Sidebar */}
      <aside style={styles.sidebar}>
        {sections.map((section) => (
          <div key={section}>
            <div
              style={{ ...styles.sectionLabel, cursor: 'pointer' }}
              onClick={() => toggleSection(section)}
            >
              {section}
              {SECTION_ICONS[section]}
            </div>

            {expandedSections.has(section) && tabs
              .filter(tab => tab.section === section)
              .map((tab) => {
                const Icon = tab.icon;
                return (
                  <div
                    key={tab.id}
                    style={{ ...styles.sidebarItem, ...(activeTab === tab.id && styles.sidebarItemActive) }}
                    onClick={() => onTabChange(tab.id)}
                  >
                    <Icon size={15} style={styles.sidebarIcon} />
                    <span>{tab.label}</span>
                    {tab.badge && <span style={styles.badge}>{tab.badge}</span>}
                  </div>
                );
              })}
          </div>
        ))}
      </aside>

      {/* Content */}
      <main style={styles.content}>
        {children}
      </main>
    </div>
  );
}

const styles = {
  container: {
    display: 'grid',
    gridTemplateColumns: '220px 1fr',
    height: '100vh',
    background: 'var(--surface)',
  } as const,

  sidebar: {
    borderRight: '1px solid var(--border)',
    padding: '20px 0',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '4px',
  } as const,

  sectionLabel: {
    fontSize: '10px',
    letterSpacing: '0.1em',
    textTransform: 'uppercase' as const,
    color: 'var(--muted)',
    padding: '8px 16px 4px',
    marginTop: '8px',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '4px',
    cursor: 'pointer',
    userSelect: 'none' as const,
  } as const,

  sidebarItem: {
    display: 'flex',
    alignItems: 'center' as const,
    gap: '10px',
    padding: '8px 16px',
    fontSize: '13px',
    color: '#8888a0',
    cursor: 'pointer',
    borderRadius: 0,
    transition: 'all 0.15s',
    position: 'relative' as const,
  } as const,

  sidebarItemActive: {
    color: 'var(--text)',
    background: 'rgba(124,106,245,0.1)',
  } as const,

  sidebarIcon: {
    width: '18px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
  } as const,

  badge: {
    marginLeft: 'auto',
    fontSize: '10px',
    background: 'var(--accent)',
    color: 'white',
    borderRadius: '10px',
    padding: '1px 6px',
  } as const,

  content: {
    display: 'flex',
    flexDirection: 'column' as const,
    flex: 1,
    overflow: 'auto',
  } as const,
};
