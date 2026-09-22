'use client';

import { useActionState, useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { harvestDeskAction, type HarvestActionState } from '@/app/(dashboard)/harvest-desk-actions';
import { PageHeader, Status } from './ui';

type Opportunity={id:string;farm_name:string;pond_name:string;location:string|null;species:string;count_per_kg:number;estimated_biomass_kg:number;harvest_date:string;details:string;status:string;winning_price_per_kg:number|null};
type Invite={id:string;opportunity_id:string;buyer_id:string;outcome:string};
type Message={id:string;invite_id:string;sender_role:string;body:string;price_per_kg:number|null;created_at:string};
export type DeskData={ponds:{id:string;name:string;species:string;farms:{name:string}|null}[];buyers:{id:string;company_name:string}[];opportunities:Opportunity[];invites:Invite[];messages:Message[]};
const initial:HarvestActionState={};

function DeskForm({children,demo=false,className=''}:{children:React.ReactNode;demo?:boolean;className?:string}) {
  const [state,action,pending]=useActionState(harvestDeskAction,initial);
  return <form action={action} className={className}>
    <fieldset disabled={pending||demo} style={{border:0,padding:0,margin:0,minWidth:0}}>{children}</fieldset>
    {pending&&<p role="status">Saving…</p>}
    {state.error&&<p className="form-error" role="alert">{state.error}</p>}
    {state.message&&<p className="form-success" role="status">{state.message}</p>}
  </form>;
}

export function HarvestDeskClient({data,demo}:{data:DeskData;demo:boolean}) {
  const router=useRouter();
  const [selected,setSelected]=useState('');
  const [recipients,setRecipients]=useState<string[]>([]);
  const opportunity=data.opportunities.find(o=>o.id===selected)??data.opportunities[0];
  useEffect(()=>{if(demo)return;const id=setInterval(()=>router.refresh(),5000);return()=>clearInterval(id);},[demo,router]);
  const latestQuote=(id:string)=>[...data.messages].reverse().find(m=>m.invite_id===id&&m.price_per_kg!==null);
  const invited=opportunity?data.invites.filter(i=>i.opportunity_id===opportunity.id).sort((a,b)=>Number(latestQuote(b.id)?.price_per_kg??0)-Number(latestQuote(a.id)?.price_per_kg??0)):[];
  return <div className="page harvest-desk">
    <PageHeader title="Harvest desk" description="Publish a harvest, compare private quotes and confirm one buyer. Other invited buyers see the final price, never the buyer’s identity."><button className="button button-secondary" onClick={()=>router.refresh()}>Refresh</button></PageHeader>
    <div className="notice"><div><b>Farmer harvest helpline: +91 9912744675</b><p>Collect farm, pond, count, estimated biomass and harvest date on the call. Only share details needed for a quote; do not include farmer phone numbers in a broadcast.</p></div></div>
    {demo&&<div className="notice warning"><div><b>Demo preview · not connected</b><p>Connect Supabase to approve buyers and exchange harvest messages between devices.</p></div></div>}
    <details className="panel harvest-create" open={!data.opportunities.length}>
      <summary>＋ Publish a harvest</summary>
      <DeskForm demo={demo}>
        <input type="hidden" name="action" value="publish"/>
        <div className="harvest-fields">
          <label>Farm / pond<select name="pond" required defaultValue=""><option value="" disabled>Select an existing pond</option>{data.ponds.map(p=><option key={p.id} value={p.id}>{p.farms?.name} / {p.name} · {p.species}</option>)}</select></label>
          <label>Count (shrimp/kg)<input name="count" type="number" min="0.01" max="1000" step="0.01" required placeholder="e.g. 50"/></label>
          <label>Estimated biomass (kg)<input name="biomass" type="number" min="0.01" max="100000000" step="0.01" required placeholder="e.g. 2500"/></label>
          <label>Harvest date<input name="date" type="date" required/></label>
        </div>
        <label>Details for buyers<textarea name="details" maxLength={2000} rows={3} placeholder="Harvest timing, quality notes, transport and payment expectations"/></label>
        <p><b>Send separately to approved buyers</b> · Each receives a private conversation.</p>
        <button type="button" className="button button-secondary" onClick={()=>setRecipients(recipients.length===data.buyers.length?[]:data.buyers.map(b=>b.id))}>{recipients.length===data.buyers.length?'Clear selection':'Select all approved buyers'}</button>
        <div className="harvest-recipients">{data.buyers.map(b=><label key={b.id}><input type="checkbox" name="buyers" value={b.id} checked={recipients.includes(b.id)} onChange={e=>setRecipients(e.target.checked?[...recipients,b.id]:recipients.filter(id=>id!==b.id))}/>{b.company_name}</label>)}</div>
        {!data.buyers.length&&<p>No approved buyers yet. Review buyer applications first.</p>}
        <button className="button button-primary" disabled={!data.buyers.length}>Send private invitations</button>
      </DeskForm>
    </details>
    <div className="harvest-workspace">
      <aside className="panel harvest-list"><h2>Harvest offers</h2>{data.opportunities.map(o=><button className={`harvest-choice ${opportunity?.id===o.id?'selected':''}`} key={o.id} onClick={()=>setSelected(o.id)}><strong>{o.farm_name} / {o.pond_name}</strong><span>{o.species} · {o.harvest_date}</span><Status tone={o.status==='OPEN'?'warning':'good'}>{o.status==='OPEN'?'Open':o.status==='COMPLETED'?'Completed':'Cancelled'}</Status></button>)}{!data.opportunities.length&&<p>No offers yet. Publish your first harvest above.</p>}</aside>
      <section className="panel harvest-conversations">
        {!opportunity?<p>Select a harvest to compare quotes.</p>:<>
          <h2>{opportunity.farm_name} / {opportunity.pond_name}</h2>
          <p>{opportunity.count_per_kg} shrimp/kg · ~{opportunity.estimated_biomass_kg} kg · {opportunity.harvest_date}</p>
          <p>{opportunity.details}</p>
          {opportunity.winning_price_per_kg!==null&&<div className="notice"><b>Completed · Confirmed price ₹{opportunity.winning_price_per_kg}/kg</b></div>}
          <p className="muted">Latest quotes, highest price first · private conversations refresh every 5 seconds.</p>
          {invited.map(i=>{
            const messages=data.messages.filter(m=>m.invite_id===i.id);
            const latest=[...messages].reverse().find(m=>m.price_per_kg!==null);
            return <details className="harvest-thread" key={i.id}>
              <summary>{data.buyers.find(b=>b.id===i.buyer_id)?.company_name??'Buyer'} <span>{latest?`₹${latest.price_per_kg}/kg`:'Awaiting quote'}{i.outcome==='SELECTED'?' · Selected':''}</span></summary>
              <div className="harvest-chat">{messages.map(m=><article className={`harvest-message ${m.sender_role==='ADMIN'?'from-admin':''}`} key={m.id}><strong>{m.sender_role==='ADMIN'?'BlueTrace':'Buyer'}</strong><p>{m.body}</p>{m.price_per_kg!==null&&<b>₹{m.price_per_kg}/kg</b>}<small>{new Date(m.created_at).toLocaleString('en-IN')}</small></article>)}{!messages.length&&<p>No replies yet.</p>}</div>
              {opportunity.status==='OPEN'&&<>
                <DeskForm demo={demo}><input type="hidden" name="action" value="message"/><input type="hidden" name="invite" value={i.id}/><label>Private reply<textarea name="body" required maxLength={2000} rows={2}/></label><button className="button button-secondary">Send message</button></DeskForm>
                {latest&&<DeskForm demo={demo} className="harvest-confirm"><input type="hidden" name="action" value="confirm"/><input type="hidden" name="id" value={latest.id}/><label><input type="checkbox" name="acknowledge" value="yes" required/>Confirm this buyer at ₹{latest.price_per_kg}/kg and close the offer for everyone.</label><button className="button button-primary">Confirm this quote</button></DeskForm>}
              </>}
            </details>;
          })}
          {opportunity.status==='OPEN'&&<DeskForm demo={demo} className="harvest-confirm"><input type="hidden" name="action" value="cancel"/><input type="hidden" name="id" value={opportunity.id}/><label><input type="checkbox" name="acknowledge" value="yes" required/>Cancel this harvest offer for all invited buyers.</label><button className="button button-secondary">Cancel offer</button></DeskForm>}
        </>}
      </section>
    </div>
  </div>;
}
