import Link from 'next/link';
import { sections } from '@/lib/sections';
import { Icon } from './icon';
import type { AdminContext } from '@/lib/auth';

export function AdminShell({children,admin}:{children:React.ReactNode;admin:AdminContext}){
 const groups=['Platform','Master data','Marketplace','Operations','Governance'] as const;
 return <div className="admin-layout">
  <aside className="sidebar">
   <div className="brand"><span className="brand-mark">B</span><div><strong>BlueTrace</strong><small>Admin console</small></div></div>
   <nav>{groups.map(group=><div className="nav-group" key={group}><p>{group}</p>{sections.filter(s=>s.group===group).map(s=><Link key={s.slug} href={`/${s.slug}`} className="nav-link"><Icon name={s.icon}/><span>{s.label}</span></Link>)}</div>)}</nav>
   <div className="sidebar-foot"><div className="avatar">PA</div><div><strong>{admin.name}</strong><small>{admin.demo?'Demo workspace':admin.email}</small></div></div>
  </aside>
  <main className="admin-main"><header className="topbar"><div className="global-search">⌕ <span>Search users, farms, buyers, ponds…</span><kbd>⌘ K</kbd></div><div className="top-actions"><button className="icon-button" aria-label="Notifications">◌</button><span className={`environment ${admin.demo?'demo':'live'}`}>{admin.demo?'Demo data':'Production data'}</span></div></header>{children}</main>
 </div>
}
