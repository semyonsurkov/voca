import { useState } from 'react';
import { Mic, History, Sparkles, BarChart3, Plug, Settings, ChevronLeft, ChevronRight } from 'lucide-react';
import type { TabId } from '@voca/shared';

interface MainLayoutProps {
  children: React.ReactNode;
  activeTab: TabId;
  onTabChange: (tab: TabId) => void;
}

const TAB_ICONS: Record<TabId, React.ElementType> = {
  dictation: Mic,
  history: History,
  'ai-commands': Sparkles,
  stats: BarChart3,
  integrations: Plug,
  settings: Settings,
};

export function MainLayout({ children, activeTab, onTabChange }: MainLayoutProps) {
  const [isCollapsed, setIsCollapsed] = useState(false);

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
    <div style={{ ...styles.container, gridTemplateColumns: isCollapsed ? '60px 1fr' : '220px 1fr' }}>
      <aside style={styles.sidebar}>
        <div style={styles.sidebarContent}>
          {tabs.map((tab) => {
            const Icon = tab.icon;
            return (
              <div
                key={tab.id}
                style={{
                  ...styles.sidebarItem,
                  ...(activeTab === tab.id && styles.sidebarItemActive),
                  ...(isCollapsed && styles.sidebarItemCollapsed),
                }}
                onClick={() => onTabChange(tab.id)}
                onMouseEnter={(e) => {
                  if (activeTab !== tab.id) {
                    e.currentTarget.style.background = 'var(--surface2)';
                  }
                }}
                onMouseLeave={(e) => {
                  if (activeTab !== tab.id) {
                    e.currentTarget.style.background = 'transparent';
                  }
                }}
                title={tab.label}
              >
                <Icon size={20} style={styles.sidebarIcon} />
                {!isCollapsed && <span>{tab.label}</span>}
                {!isCollapsed && tab.badge && <span style={styles.badge}>{tab.badge}</span>}
              </div>
            );
          })}
        </div>

        <button
          style={{ ...styles.collapseBtn, justifyContent: isCollapsed ? 'center' : 'flex-start' }}
          onClick={() => setIsCollapsed(!isCollapsed)}
          onMouseEnter={(e) => e.currentTarget.style.background = 'var(--surface2)'}
          onMouseLeave={(e) => e.currentTarget.style.background = 'transparent'}
          aria-label={isCollapsed ? 'Развернуть меню' : 'Сворачивание меню'}
        >
          {isCollapsed ? (
            <ChevronRight size={16} />
          ) : (
            <>
              <ChevronLeft size={16} />
              <span style={styles.collapseBtnText}>Свернуть панель</span>
            </>
          )}
        </button>
      </aside>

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
    display: 'flex',
    flexDirection: 'column' as const,
    justifyContent: 'space-between' as const,
  } as const,

  sidebarContent: {
    padding: '4px 0',
    display: 'flex',
    flexDirection: 'column' as const,
    gap: '2px',
  } as const,

  collapseBtn: {
    margin: '8px',
    padding: '8px',
    display: 'flex',
    alignItems: 'center' as const,
    gap: '6px',
    background: 'transparent',
    border: 'none',
    color: 'var(--muted)',
    cursor: 'pointer',
    borderRadius: '6px',
    transition: 'all 0.15s',
    fontSize: '12px',
  } as const,

  collapseBtnText: {
    fontSize: '12px',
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
  } as const,

  sidebarItemCollapsed: {
    justifyContent: 'center' as const,
    padding: '8px 0',
  } as const,

  sidebarItemActive: {
    color: 'var(--text)',
    background: 'rgba(124,106,245,0.1)',
  } as const,

  sidebarIcon: {
    width: '24px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    flexShrink: 0,
  } as const,

  badge: {
    marginLeft: 'auto',
    fontSize: '10px',
    background: 'var(--accent)',
    color: 'white',
    borderRadius: '10px',
    padding: '2px 6px',
  } as const,

  content: {
    display: 'flex',
    flexDirection: 'column' as const,
    flex: 1,
    overflow: 'auto',
  } as const,
};
