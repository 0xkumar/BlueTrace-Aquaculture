'use client';

import { useActionState, useState } from 'react';
import { saveSafetyEvent, setTechnicianAccess } from '@/app/expert/actions';
import type { SafetyEvent, TechnicianAccount } from '@/lib/expert-data';

export function SafetyEvents({events}:{events:SafetyEvent[]}){
  const [selected,setSelected]=useState<string|null>(events[0]?.id??null);
  const [search,setSearch]=useState('');
  const [newVersion,setNewVersion]=useState(0);
  const event=events.find(e=>e.id===selected);
  return <><div className="support-toolbar"><input aria-label="Find an event" placeholder="Find an event…" value={search} onChange={e=>setSearch(e.target.value)}/><button type="button" className="button button-primary" onClick={()=>{setSelected(null);setNewVersion(v=>v+1);}}>+ New event</button></div><div className="expert-grid"><section className="expert-list" aria-label="Events">{events.filter(e=>e.title.toLowerCase().includes(search.toLowerCase())).map(e=><button type="button" key={e.id} className={`expert-question ${selected===e.id?'selected':''}`} onClick={()=>setSelected(e.id)}><div className="support-meta"><span className={`status ${e.published?'status-good':''}`}>{e.published?'Published':'Draft'}</span><small>{e.dos.length+e.donts.length} points</small></div><h3>{e.title}</h3><p>{e.summary}</p></button>)}{!events.length&&<div className="support-empty"><h3>Create your first event</h3><p>Add guidance for pond preparation, stocking or another stage.</p></div>}</section><section className="expert-thread"><EventForm key={selected??`new-${newVersion}`} event={event}/></section></div></>;
}

function EventForm({event}:{event?:SafetyEvent}){
  const [state,action,pending]=useActionState(saveSafetyEvent,{});
  const [title,setTitle]=useState(event?.title??'');
  const [summary,setSummary]=useState(event?.summary??'');
  const [dos,setDos]=useState(event?.dos.join('\n')??'');
  const [donts,setDonts]=useState(event?.donts.join('\n')??'');
  const [published,setPublished]=useState(event?.published??false);
  const [order,setOrder]=useState(String(event?.sort_order??100));
  return <form action={action} className="support-form"><div><span className="support-eyebrow">EVENT CHECKLIST</span><h2>{event?'Edit event':'New event'}</h2><p>Write one point per line. Include the conditions that apply to each instruction.</p></div><input name="id" type="hidden" value={state.savedId??event?.id??''}/><label>Event name<input name="title" required minLength={3} maxLength={120} value={title} onChange={e=>setTitle(e.target.value)} placeholder="Pond Preparation" disabled={pending}/></label><label>Short introduction<textarea name="summary" maxLength={1000} rows={2} value={summary} onChange={e=>setSummary(e.target.value)} disabled={pending}/></label><div className="safety-columns"><label className="safety-do">✓ Do’s<textarea name="dos" rows={9} value={dos} onChange={e=>setDos(e.target.value)} placeholder="One approved instruction per line" disabled={pending}/></label><label className="safety-dont">⊘ Don’ts<textarea name="donts" rows={9} value={donts} onChange={e=>setDonts(e.target.value)} placeholder="One precaution per line" disabled={pending}/></label></div><p className="muted">Up to 40 points in each list. Add your approved dosages and conditions before publishing.</p><label>Display order<input name="sort_order" type="number" min={0} max={10000} value={order} onChange={e=>setOrder(e.target.value)} required disabled={pending}/></label><label className="support-checkbox"><input type="checkbox" name="published" checked={published} onChange={e=>setPublished(e.target.checked)} disabled={pending}/>Published — visible in the app</label>{state.error&&<p className="form-error" role="alert">{state.error}</p>}{state.success&&<p className="support-success" role="status">{state.success}</p>}<button className="button button-primary" disabled={pending}>{pending?'Saving…':'Save event'}</button></form>;
}

export function TechnicianAccess({accounts}:{accounts:TechnicianAccount[]}){
  const [state,action,pending]=useActionState(setTechnicianAccess,{});
  const [search,setSearch]=useState('');
  const [selected,setSelected]=useState('');
  const account=accounts.find(a=>a.id===selected);
  const visible=accounts.filter(a=>`${a.full_name} ${a.mobile??''} ${a.id}`.toLowerCase().includes(search.toLowerCase()));
  return <section className="expert-thread"><form action={action} className="support-form"><h2>Manage technician access</h2><p>Ask the technician to sign in once to create an account, then select it below. Use a dedicated account without a farm, team membership or business registration.</p><label>Find account<input value={search} onChange={e=>setSearch(e.target.value)} placeholder="Name, mobile or user ID"/></label><label>Account<select name="user_id" value={selected} onChange={e=>setSelected(e.target.value)} required disabled={pending}><option value="">Choose an account</option>{visible.map(a=><option value={a.id} key={a.id}>{a.full_name} · {a.mobile??a.id} · {a.user_type} · {a.status}</option>)}</select></label><input type="hidden" name="enabled" value={account?.user_type==='TECHNICIAN'?'false':'true'}/><p>Technicians can read questions and publish answers. Farm records, financials, user directories and event editing stay in Admin.</p>{state.error&&<p className="form-error" role="alert">{state.error}</p>}{state.success&&<p className="support-success" role="status">{state.success}</p>}<button className="button button-primary" disabled={pending||!account}>{pending?'Saving…':account?.user_type==='TECHNICIAN'?'Remove technician access':'Grant technician access'}</button></form><h3>Technician accounts</h3>{accounts.filter(a=>a.user_type==='TECHNICIAN').map(a=><div className="support-meta" key={a.id}><span>{a.full_name}</span><span className="status">{a.status}</span></div>)}{!accounts.some(a=>a.user_type==='TECHNICIAN')&&<p className="muted">No technicians assigned yet.</p>}</section>;
}
