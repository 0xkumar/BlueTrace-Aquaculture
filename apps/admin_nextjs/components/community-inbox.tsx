'use client';
import {useActionState,useState} from 'react';
import Link from 'next/link';
import Image from 'next/image';
import {communityAction} from '@/app/expert/community-actions';
import type {CommunityData,CommunityPost} from '@/lib/community-data';

function questionText(post:CommunityPost){
 const title=(post.title??'').trim(),body=post.body.trim();
 const normalized=(value:string)=>value.replace(/\s+/g,' ');
 return !body?title:!title||normalized(body).startsWith(normalized(title))?body:`${title}\n\n${body}`;
}

function ActionForm({action,fields,label,reason=false,children}:{action:string;fields:Record<string,string>;label:string;reason?:boolean;children?:React.ReactNode}){
 const [state,submit,pending]=useActionState(communityAction,{});
 return <form action={submit} className="community-action"><input type="hidden" name="action" value={action}/>{Object.entries(fields).map(([name,value])=><input key={name} type="hidden" name={name} value={value}/>)}{children}{reason&&<input name="reason" aria-label="Moderation reason" placeholder="Reason (required)" minLength={3} maxLength={500} required/>}<button className="button button-secondary" disabled={pending}>{pending?'Saving…':label}</button>{state.error&&<p role="alert" className="form-error">{state.error}</p>}{state.success&&<p role="status">{state.success}</p>}</form>;
}
function Reply({question,parent=''}:{question:string;parent?:string}){
 const [key,setKey]=useState('');
 const [body,setBody]=useState('');
 const [state,submit,pending]=useActionState(async (previous: {error?:string;success?:string}, form:FormData)=>{
  const result=await communityAction(previous,form);
  if(result.success){setBody('');setKey(crypto.randomUUID());}
  return result;
 },{});
 return <details className="community-reply" onToggle={e=>{if(e.currentTarget.open&&!key)setKey(crypto.randomUUID());}}><summary>{parent?'Reply to this answer':'Write an answer'}</summary><form action={submit} className="community-action"><input type="hidden" name="action" value="answer"/><input type="hidden" name="question_id" value={question}/><input type="hidden" name="answer_id" value={parent}/><input type="hidden" name="request_key" value={key}/><textarea name="body" aria-label="Your answer" value={body} onChange={e=>setBody(e.target.value)} disabled={pending} minLength={2} maxLength={8000} rows={4} placeholder="Share a helpful answer…" required/><button className="button button-primary" disabled={pending||!key}>{pending?'Publishing…':'Publish answer'}</button>{state.error&&<p role="alert">{state.error}</p>}{state.success&&<p role="status">{state.success}</p>}</form></details>;
}
function Moderation({post,question}:{post:CommunityPost;question:string}){
 return <details className="community-moderation"><summary>Moderate {post.question_id?'answer':'question'}</summary>{!post.removed_at&&<ActionForm action="remove" fields={{question_id:question,answer_id:post.question_id?post.id:''}} label="Remove post" reason/>}{post.author_role!=='ADMIN'&&<ActionForm action="block" fields={{user_id:post.author_id,blocked:'true'}} label={`Block ${post.author_name} from posting`} reason/>}<small>Posting blocks apply to community chats. Farm access stays active.</small></details>;
}
function Byline({post}:{post:CommunityPost}) {return <p className="community-byline"><span className="community-avatar">{post.author_name.trim().slice(0,1)}</span><strong>{post.author_name}</strong><span>{post.author_role==='TECHNICIAN'?'Technician · ':post.author_role==='ADMIN'?'Admin · ':''}{new Date(post.created_at).toLocaleString('en-GB',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Kolkata'})} IST</span>{post.removed_at&&<b className="status">Removed</b>}</p>;}
export function CommunityInbox({data,base}:{data:CommunityData;base:string}){
 const link=(updates:Record<string,string>)=>`${base}?${new URLSearchParams({tab:data.tab,search:data.search,topic:data.topic,page:String(data.page),...updates})}`;
 const q=data.selected;
 const roots=data.answers.filter(a=>!a.parent_answer_id);
 const orphan=data.answers.filter(a=>a.parent_answer_id&&!roots.some(r=>r.id===a.parent_answer_id));
 function answer(a:CommunityPost,nested=false){return <article key={a.id} id={`answer-${a.id}`} className={`community-answer ${nested?'nested':''}`}><Byline post={a}/><p className="community-body">{a.body}</p>{!q?.removed_at&&!a.removed_at&&(!a.parent_answer_id||roots.some(r=>r.id===a.parent_answer_id&&!r.removed_at))&&<Reply question={q!.id} parent={a.parent_answer_id??a.id}/>} {data.admin&&<Moderation post={a} question={q!.id}/>}</article>;}
 return <section className="community-desk">
  <nav className="community-tabs" aria-label="Community views"><Link href={link({tab:'questions',page:'0'})} aria-current={data.tab==='questions'?'page':undefined}>Discussions</Link>{data.admin&&<><Link href={link({tab:'reports',page:'0'})} aria-current={data.tab==='reports'?'page':undefined}>Reports</Link><Link href={link({tab:'blocked',page:'0'})} aria-current={data.tab==='blocked'?'page':undefined}>Blocked from posting</Link></>}</nav>
  {data.demo&&<p className="notice">Demo preview. Connect the database to load community discussions.</p>}
  <div className="community-columns"><div>
  {data.tab==='questions'&&<><form className="community-search" action={base}><input name="search" defaultValue={data.search} placeholder="Search discussions…" aria-label="Search discussions"/><select name="topic" defaultValue={data.topic} aria-label="Category">{['','General','Pond preparation','Water quality','Feed & growth','Health & biosecurity','Harvest'].map(t=><option value={t} key={t}>{t||'All categories'}</option>)}</select><button className="button button-primary">Search</button></form>{data.questions.length===0&&<p className="empty-state">No discussions found.</p>}{data.questions.map(p=><Link key={p.id} className="community-list-post" href={link({thread:p.id})}><Byline post={p}/><small>{p.topic}</small><p className="community-body">{questionText(p).slice(0,240)}</p></Link>)}</>}
  {data.tab==='reports'&&<>{data.reports.length===0&&<p className="empty-state">No open reports.</p>}{data.reports.map(r=><article key={r.id} className="community-list-post"><b>{r.reason}</b><p>{r.details||'No additional details.'}</p><Link href={`${link({thread:r.question_id})}${r.answer_id?'#answer-'+r.answer_id:''}`}>Open reported {r.answer_id?'answer':'question'}</Link><ActionForm action="review" fields={{report_id:r.id}} label="Mark reviewed"/></article>)}</>}
  {data.tab==='blocked'&&<>{data.blocks.length===0&&<p className="empty-state">No users are blocked from posting.</p>}{data.blocks.map(b=><article key={b.user_id} className="community-list-post"><h3>{b.profiles?.full_name??'Community member'}</h3><p>{b.reason}</p><ActionForm action="block" fields={{user_id:b.user_id,blocked:'false'}} label="Restore posting access" reason/></article>)}</>}
  <nav className="community-tabs" aria-label="Pages">{data.page>0&&<Link href={link({page:String(data.page-1)})}>Previous</Link>}{data.more&&<Link href={link({page:String(data.page+1)})}>Next</Link>}</nav></div>
  <div className="community-thread">{q?<><Byline post={q}/><small>{q.topic}</small><p className="community-body">{questionText(q)}</p><div className="community-photos">{data.photos.map(src=><a key={src} href={src} target="_blank" rel="noreferrer"><Image unoptimized width={130} height={110} src={src} alt="Question attachment"/></a>)}</div>{data.photos.length>0&&<small>Photos expire after one minute. Reload to view them again.</small>}{data.admin&&<Moderation post={q} question={q.id}/>}<h3>{data.answers.filter(a=>!a.removed_at).length} answers</h3>{roots.map(a=><div key={a.id}>{answer(a)}{data.answers.filter(r=>r.parent_answer_id===a.id).map(r=>answer(r,true))}</div>)}{orphan.length>0&&<p>Replies to removed answers</p>}{orphan.map(a=>answer(a,true))}{!q.removed_at&&<Reply key={q.id} question={q.id}/>}</>:<div className="empty-state">Choose a discussion to read and reply.</div>}</div></div>
 </section>;
}
