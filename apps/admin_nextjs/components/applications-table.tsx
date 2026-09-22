'use client';

import { useState, useTransition } from 'react';
import { setApplicationActive } from '@/app/(dashboard)/applications/actions';
import { Status } from './ui';

export type ApplicationCatalogRow={id:string;name:string;defaultUnit:string;priority:number;active:boolean};

export function ApplicationsTable({rows}:{rows:ApplicationCatalogRow[]}) {
  const [pending,startTransition]=useTransition();
  const [error,setError]=useState('');
  function changeState(row:ApplicationCatalogRow){
    if(row.active&&!window.confirm(`Remove ${row.name} from new pond applications? Existing pond history will be preserved.`))return;
    setError('');
    startTransition(async()=>{try{await setApplicationActive(row.id,!row.active);}catch(value){setError(value instanceof Error?value.message:'Could not update this application.');}});
  }
  return <>
    <div className="notice"><span className="status">Catalog</span><div><b>Only active applications appear in the farmer app.</b><p>Removing an item hides it from new records while preserving existing pond history.</p></div></div>
    {error&&<div className="notice warning" role="alert"><div><b>Update failed</b><p>{error}</p></div></div>}
    <div className="table-card"><div className="table-scroll"><table>
      <thead><tr><th>Name</th><th>Default unit</th><th>Priority</th><th>Status</th><th>Action</th></tr></thead>
      <tbody>{rows.map(row=><tr key={row.id}><td>{row.name}</td><td>{row.defaultUnit}</td><td>{row.priority}</td><td><Status tone={row.active?'good':'neutral'}>{row.active?'Active':'Removed'}</Status></td><td><button className="button button-secondary" disabled={pending} onClick={()=>changeState(row)}>{row.active?'Remove':'Restore'}</button></td></tr>)}</tbody>
    </table></div>{!rows.length&&<div className="table-empty"><strong>No pond applications configured</strong><span>Add the first application to make it available in the farmer app.</span></div>}</div>
  </>;
}
