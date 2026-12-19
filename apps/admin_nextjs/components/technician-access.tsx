'use client';

import { useActionState, useState } from 'react';
import { setTechnicianAccess } from '@/app/expert/actions';
import type { TechnicianAccount } from '@/lib/expert-data';

export function TechnicianAccess({accounts}:{accounts:TechnicianAccount[]}){
  const [state,action,pending]=useActionState(setTechnicianAccess,{});
  const [search,setSearch]=useState('');
  const [selected,setSelected]=useState('');
  const account=accounts.find(a=>a.id===selected);
  const visible=accounts.filter(a=>`${a.full_name} ${a.mobile??''} ${a.id}`.toLowerCase().includes(search.toLowerCase()));
  return <section className="expert-thread"><form action={action} className="support-form"><h2>Manage technician access</h2><p>Ask the technician to sign in once to create an account, then select it below. Use a dedicated account without a farm, team membership or business registration.</p><label>Find account<input value={search} onChange={e=>setSearch(e.target.value)} placeholder="Name, mobile or user ID"/></label><label>Account<select name="user_id" value={selected} onChange={e=>setSelected(e.target.value)} required disabled={pending}><option value="">Choose an account</option>{visible.map(a=><option value={a.id} key={a.id}>{a.full_name} · {a.mobile??a.id} · {a.user_type} · {a.status}</option>)}</select></label><input type="hidden" name="enabled" value={account?.user_type==='TECHNICIAN'?'false':'true'}/><p>Technicians can read questions and publish answers. Farm records, financials and user directories stay in Admin.</p>{state.error&&<p className="form-error" role="alert">{state.error}</p>}{state.success&&<p className="support-success" role="status">{state.success}</p>}<button className="button button-primary" disabled={pending||!account}>{pending?'Saving…':account?.user_type==='TECHNICIAN'?'Remove technician access':'Grant technician access'}</button></form><h3>Technician accounts</h3>{accounts.filter(a=>a.user_type==='TECHNICIAN').map(a=><div className="support-meta" key={a.id}><span>{a.full_name}</span><span className="status">{a.status}</span></div>)}{!accounts.some(a=>a.user_type==='TECHNICIAN')&&<p className="muted">No technicians assigned yet.</p>}</section>;
}
