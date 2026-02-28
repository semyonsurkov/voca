interface MainLayoutProps {
  children: React.ReactNode;
}

export function MainLayout({ children }: MainLayoutProps) {
  return (
    <div style={styles.container}>
      {/* Sidebar */}
      <aside style={styles.sidebar}>
        <div style={styles.sectionLabel}>Основное</div>
        <SidebarItem icon="🎙" label="Диктовка" active />
        <SidebarItem icon="📋" label="История" badge="24" />
        <SidebarItem icon="✨" label="AI-команды" />
        <SidebarItem icon="📊" label="Статистика" />

        <div style={styles.sectionLabel}>Интеграции</div>
        <SidebarItem icon="💬" label="Telegram" />
        <SidebarItem icon="📝" label="Notion" />
        <SidebarItem icon="📧" label="Outlook" />
        <SidebarItem icon="🔗" label="Все приложения" />

        <div style={styles.sectionLabel}>Настройки</div>
        <SidebarItem icon="🎛" label="Микрофон" />
        <SidebarItem icon="🌐" label="Язык" />
        <SidebarItem icon="🔑" label="Горячие клавиши" />
      </aside>

      {/* Content */}
      <main style={styles.content}>
        {children}
      </main>
    </div>
  );
}

interface SidebarItemProps {
  icon: string;
  label: string;
  active?: boolean;
  badge?: string;
}

function SidebarItem({ icon, label, active, badge }: SidebarItemProps) {
  return (
    <div style={{ ...styles.sidebarItem, ...(active && styles.sidebarItemActive) }}>
      <span style={styles.sidebarIcon}>{icon}</span>
      <span>{label}</span>
      {badge && <span style={styles.badge}>{badge}</span>}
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
    fontSize: '15px',
    width: '18px',
    textAlign: 'center' as const,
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
