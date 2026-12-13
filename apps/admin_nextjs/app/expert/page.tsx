import { loadCommunity } from '@/lib/community-data';
import { CommunityInbox } from '@/components/community-inbox';
import { requireExpert } from '@/lib/auth';
import { signOutExpert } from './actions';

export const metadata={title:'BlueTrace | Expert inbox'};

export default async function ExpertPage({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const staff=await requireExpert();
  return <main className="expert-workspace"><header className="expert-header"><div className="brand"><span className="brand-mark">B</span><div><strong>BlueTrace</strong><small>Technician workspace</small></div></div><form action={signOutExpert}><button className="button button-secondary">Log out</button></form></header><div className="page"><div className="page-head"><div><p className="support-eyebrow">ASK EXPERT</p><h1>Expert inbox</h1><p>Welcome, {staff.name}. Read questions and share practical answers.</p></div><span className="status">{staff.demo?'Demo preview':'Questions & answers'}</span></div><CommunityInbox data={await loadCommunity(await searchParams)} base="/expert"/></div></main>;
}
