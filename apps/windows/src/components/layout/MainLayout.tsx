import { useEffect, useState, useMemo } from 'react';
import { Mic, History, Sparkles, BarChart3, Plug, Settings, ChevronLeft, ChevronRight } from 'lucide-react';
import type { TabId } from '@voca/shared';
import { useLanguage } from '../../contexts/LanguageContext';
import { AuthButton } from '../auth/AuthButton';

interface MainLayoutProps {
  children: React.ReactNode;
  activeTab: TabId;
  onTabChange: (tab: TabId) => void;
}

interface SidebarTab {
  id: TabId;
  labelKey: 'dictation' | 'history' | 'aiCommands' | 'stats' | 'integrations' | 'settings';
  icon: typeof Mic;
  badge?: string;
}

export function MainLayout({ children, activeTab, onTabChange }: MainLayoutProps) {
  const { t } = useLanguage();
  const [isCollapsed, setIsCollapsed] = useState(false);
  const [viewportSize, setViewportSize] = useState(() => ({
    width: window.innerWidth,
    height: window.innerHeight,
  }));

  useEffect(() => {
    const updateViewportSize = () => {
      setViewportSize({
        width: window.innerWidth,
        height: window.innerHeight,
      });
    };

    window.addEventListener('resize', updateViewportSize);
    return () => window.removeEventListener('resize', updateViewportSize);
  }, []);

  // Responsive breakpoints
  const isMobile = viewportSize.width < 640;
  const isTablet = viewportSize.width >= 640 && viewportSize.width < 1024;

  // Auto-collapse on mobile/tablet
  const isSidebarCollapsed = isCollapsed || isMobile;

  // Adjust sidebar width based on viewport
  const sidebarWidth = useMemo(() => {
    if (isMobile) return '50px';
    if (isTablet && isSidebarCollapsed) return '50px';
    if (isSidebarCollapsed) return '60px';
    return 'minmax(180px, 220px)';
  }, [isMobile, isTablet, isSidebarCollapsed]);

  const tabs: SidebarTab[] = [
    { id: 'dictation' as TabId, labelKey: 'dictation' as const, icon: Mic },
    { id: 'history' as TabId, labelKey: 'history' as const, icon: History },
    { id: 'ai-commands' as TabId, labelKey: 'aiCommands' as const, icon: Sparkles },
    { id: 'stats' as TabId, labelKey: 'stats' as const, icon: BarChart3 },
    { id: 'integrations' as TabId, labelKey: 'integrations' as const, icon: Plug },
    { id: 'settings' as TabId, labelKey: 'settings' as const, icon: Settings },
  ];

  return (
    <div
      style={{
        ...styles.container,
        gridTemplateColumns: `${sidebarWidth} minmax(0, 1fr)`,
      }}
    >
      <aside style={styles.sidebar}>
        <div style={styles.sidebarContent}>
          {tabs.map((tab) => {
            const Icon = tab.icon;
            const label = t.sidebar[tab.labelKey];
            return (
              <div
                key={tab.id}
                style={{
                  ...styles.sidebarItem,
                  ...(activeTab === tab.id && styles.sidebarItemActive),
                  ...(isSidebarCollapsed && styles.sidebarItemCollapsed),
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
                title={label}
              >
                <Icon size={isMobile ? 18 : 20} style={styles.sidebarIcon} />
                {!isSidebarCollapsed && <span style={styles.sidebarLabel}>{label}</span>}
                {!isSidebarCollapsed && tab.badge && <span style={styles.badge}>{tab.badge}</span>}
              </div>
            );
          })}
        </div>

        {/* Only show collapse button on desktop */}
        {!isMobile && (
          <button
            style={{ ...styles.collapseBtn, justifyContent: isSidebarCollapsed ? 'center' : 'flex-start' }}
            onClick={() => setIsCollapsed(!isCollapsed)}
            onMouseEnter={(e) => e.currentTarget.style.background = 'var(--surface2)'}
            onMouseLeave={(e) => e.currentTarget.style.background = 'transparent'}
            aria-label={isSidebarCollapsed ? t.sidebar.expandPanel : t.sidebar.collapsePanel}
          >
            {isSidebarCollapsed ? (
              <ChevronRight size={16} />
            ) : (
              <>
                <ChevronLeft size={16} />
                <span style={styles.collapseBtnText}>{t.sidebar.collapsePanel}</span>
              </>
            )}
          </button>
        )}
        {/* Auth button */}
        <AuthButton />
      </aside>

      <main style={styles.content}>
        <div style={styles.contentInner}>
          {children}
        </div>
      </main>
    </div>
  );
}

const styles = {
  container: {
    display: 'grid',
    gridTemplateColumns: '220px minmax(0, 1fr)',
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
    padding: '8px 12px',
    fontSize: '13px',
    color: 'var(--muted)',
    cursor: 'pointer',
    borderRadius: 0,
    transition: 'all 0.15s',
    whiteSpace: 'nowrap' as const,
    overflow: 'hidden' as const,
  } as const,

  sidebarLabel: {
    overflow: 'hidden' as const,
    textOverflow: 'ellipsis' as const,
    flex: 1,
  } as const,

  sidebarItemCollapsed: {
    justifyContent: 'center' as const,
    padding: '8px 0',
  } as const,

  sidebarItemActive: {
    color: 'var(--text)',
    background: 'var(--accent-active, rgba(124,106,245,0.15))',
  } as const,

  sidebarIcon: {
    width: '24px',
    display: 'flex',
    alignItems: 'center' as const,
    justifyContent: 'center',
    flexShrink: 0,
    color: 'inherit',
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
    minWidth: 0,
    padding: '0',
  } as const,

  contentInner: {
    maxWidth: '1200px',
    width: '100%',
    margin: '0 auto',
  } as const,
};
