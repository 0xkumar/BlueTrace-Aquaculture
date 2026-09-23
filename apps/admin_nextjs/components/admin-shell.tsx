import Link from 'next/link';
import { sections } from '@/lib/sections';
import { Icon } from './icon';
import type { AdminContext } from '@/lib/auth';
import type { AdminAttentionCounts } from '@/lib/admin-data';

export function AdminShell({children,admin,attention}:{children:React.ReactNode;admin:AdminContext;attention:AdminAttentionCounts}){
 const groups=['Platform','Master data','Marketplace','Operations','Governance'] as const;
 const pendingBySlug:Record<string,number>={
  'buyer-requests':attention.pendingBuyerApplications,
  'hatchery-requests':attention.pendingHatcheryApplications,
 };
 const pendingTotal=attention.pendingBuyerApplications+attention.pendingHatcheryApplications;
 const attentionHref=attention.pendingHatcheryApplications>0?'/hatchery-requests':attention.pendingBuyerApplications>0?'/buyer-requests':'/overview';
 return <div className="admin-layout">
  <aside className="sidebar">
   <div className="brand"><span className="brand-mark">B</span><div><strong>BlueTrace</strong><small>Admin console</small></div></div>
   <nav>{groups.map(group=><div className="nav-group" key={group}><p>{group}</p>{sections.filter(s=>s.group===group).map(s=>{const pending=pendingBySlug[s.slug]??0;return <Link key={s.slug} href={`/${s.slug}`} className="nav-link"><Icon name={s.icon}/><span className="nav-link-label">{s.label}</span>{pending>0&&<span className="nav-badge" aria-label={`${pending} pending`}>{pending>99?'99+':pending}</span>}</Link>;})}</div>)}</nav>
   <div className="sidebar-foot"><div className="avatar">PA</div><div><strong>{admin.name}</strong><small>{admin.demo?'Demo workspace':admin.email}</small></div></div>
  </aside>
  <main className="admin-main"><header className="topbar"><div className="global-search">⌕ <span>Search users, farms, buyers, ponds…</span><kbd>⌘ K</kbd></div><div className="top-actions"><Link className="icon-button admin-alert-button" href={attentionHref} aria-label={pendingTotal>0?`${pendingTotal} pending applications`:'No pending applications'}>◌{pendingTotal>0&&<span className="nav-badge">{pendingTotal>99?'99+':pendingTotal}</span>}</Link><span className={`environment ${admin.demo?'demo':'live'}`}>{admin.demo?'Demo data':'Production data'}</span></div></header>{children}</main>
 </div>;
}
