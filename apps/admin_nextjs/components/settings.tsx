'use client';

import { useActionState, useState } from 'react';
import { PageHeader, Status } from './ui';
import type { PlatformSettings } from '@/lib/admin-data';
import { savePlatformSettings, type SettingsState } from '@/app/(dashboard)/settings-actions';

const initialState: SettingsState = {};

export function Settings({initial}:{initial:PlatformSettings}) {
  const [flags, setFlags] = useState(initial.featureFlags);
  const [state, action, pending] = useActionState(savePlatformSettings, initialState);
  return <div className="page">
    <PageHeader title="Settings" description="Behavioral thresholds and feature rollout controls. Critical changes are auditable."/>
    <form action={action} className="grid-two">
      <section className="panel">
        <div className="panel-head"><div><h2>Calculation safeguards</h2><p>Rules stay configurable instead of living in app UI code.</p></div></div>
        <label className="form-row"><span><b>Maximum count age</b><small>Current estimates become stale after this threshold.</small></span><div className="input-suffix"><input name="maxCountAgeDays" defaultValue={initial.maxCountAgeDays} min="1" max="30" required inputMode="numeric"/><i>days</i></div></label>
        <label className="form-row"><span><b>Feed averaging window</b><small>Number of recent days used by server metric snapshots.</small></span><select name="feedAverageDays" defaultValue={initial.feedAverageDays}>{[1,2,3,4,5,7,14].map((days)=><option value={days} key={days}>{days} completed day{days===1?'':'s'}</option>)}</select></label>
        {state.error&&<div className="form-error" role="alert">{state.error}</div>}
        {state.message&&<div className="form-success" role="status">{state.message}</div>}
        <div className="save-row"><Status tone="warning">Domain approval required</Status><button className="button button-primary" disabled={pending}>{pending?'Saving…':'Save settings'}</button></div>
      </section>
      <section className="panel">
        <div className="panel-head"><div><h2>Feature flags</h2><p>Roll out functionality without shipping unsafe unfinished modules.</p></div></div>
        {Object.entries(flags).map(([key,value])=><label className="toggle-row" key={key}><span><b>{key.replace(/([A-Z])/g,' $1').replace(/^./,match=>match.toUpperCase())}</b><small>{value?'Enabled for eligible users':'Hidden from users'}</small></span><input type="checkbox" name={key} checked={value} onChange={()=>setFlags({...flags,[key]:!value})}/><span className={`switch ${value?'on':''}`} aria-hidden="true"><i/></span></label>)}
      </section>
    </form>
  </div>;
}
