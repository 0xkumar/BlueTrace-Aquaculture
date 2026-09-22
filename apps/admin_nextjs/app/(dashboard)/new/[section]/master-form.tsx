'use client';
import { useActionState } from 'react';
import { createMasterRecord, type FormState } from './actions';

type FeedProduct={id:string;label:string};
const initial:FormState={};
export function MasterForm({section,products}:{section:string;products:FeedProduct[]}){
 const bound=createMasterRecord.bind(null,section); const [state,action,pending]=useActionState(bound,initial);
 return <form action={action} className="editor-card">
   {section==='feed-catalog'&&<><Field name="brand" label="Brand"/><Field name="product_name" label="Product name"/><Field name="stage" label="Stage"/><Select name="species_scope" label="Species scope" options={[['','Both / not restricted'],['VANNAMEI','Vannamei'],['TIGER','Tiger']]}/></>}
   {section==='feed-prices'&&<><label>Feed product<select name="feed_product_id" required defaultValue=""><option value="" disabled>Select product</option>{products.map(p=><option key={p.id} value={p.id}>{p.label}</option>)}</select></label><Field name="price_per_kg" label="Price per kg" type="number" step="0.01"/><Field name="effective_from" label="Effective from" type="datetime-local"/></>}
   {section==='applications'&&<><Field name="name" label="Application name"/><Field name="default_unit" label="Default unit" placeholder="kg, L, packet…"/><Field name="sort_order" label="Priority order (lower appears first)" type="number" defaultValue="100"/></>}
   {section==='reference-prices'&&<><Select name="species" label="Species" options={[["VANNAMEI","Vannamei"],["TIGER","Tiger"]]}/><Field name="count_value" label="Count" type="number" step="0.01"/><Field name="price_per_kg" label="Price per kg" type="number" step="0.01"/><Field name="price_date" label="Price date" type="date"/><Field name="market_location" label="Market / location (optional)"/></>}
   {section==='feed-rules'&&<><div className="notice warning"><span className="status status-warning">Domain gate</span><div><b>Biological rules affect pond recommendations.</b><p>Only enter a rule after the product owner/aquaculture expert has approved the exact range and percentage.</p></div></div><Select name="species" label="Species" options={[["VANNAMEI","Vannamei"],["TIGER","Tiger"]]}/><div className="form-grid"><Field name="min_abw_g" label="Minimum ABW (g)" type="number" step="0.001"/><Field name="max_abw_g" label="Maximum ABW (g)" type="number" step="0.001"/></div><div className="form-grid"><Field name="feed_percent" label="Feed % of biomass" type="number" step="0.001"/><Field name="version" label="Rule version" type="number"/></div><Field name="effective_from" label="Effective from" type="datetime-local"/><label className="check-row"><input type="checkbox" name="domain_approved" value="yes" required/> I confirm this rule has domain approval.</label></>}
   {state.error&&<div className="form-error" role="alert">{state.error}</div>}
   <div className="form-actions"><a className="button button-secondary" href={`/${section}`}>Cancel</a><button className="button button-primary" disabled={pending} type="submit">{pending?'Saving…':'Save record'}</button></div>
 </form>;
}
function Field(props:{name:string;label:string;type?:string;step?:string;placeholder?:string;defaultValue?:string}){return <label>{props.label}<input name={props.name} type={props.type??'text'} step={props.step} placeholder={props.placeholder} defaultValue={props.defaultValue} required={props.name!=='stage'&&props.name!=='market_location'}/></label>}
function Select({name,label,options}:{name:string;label:string;options:[string,string][]}){return <label>{label}<select name={name} required>{options.map(([value,text])=><option key={value} value={value}>{text}</option>)}</select></label>}
