import { requireAdmin, requireExpert } from './auth';
import { createSupabaseServerClient } from './supabase/server';

export type CommunityPost = {id:string;question_id?:string;parent_answer_id?:string|null;author_id:string;author_name:string;author_role:string;title?:string;body:string;topic?:string;created_at:string;removed_at:string|null};
export type CommunityReport = {id:string;question_id:string;answer_id:string|null;reason:string;details:string;created_at:string};
export type CommunityBlock = {user_id:string;reason:string;blocked_at:string;profiles:{full_name:string}|null};
export type CommunityData = {questions:CommunityPost[];selected:CommunityPost|null;answers:CommunityPost[];photos:string[];reports:CommunityReport[];blocks:CommunityBlock[];more:boolean;page:number;tab:string;search:string;topic:string;admin:boolean;demo:boolean};
export async function loadCommunity(params:Record<string,string|undefined>,adminWorkspace=false):Promise<CommunityData> {
  const staff=adminWorkspace?{...await requireAdmin(),role:'ADMIN' as const}:await requireExpert();
  const admin=staff.role==='ADMIN';
  const tab=admin&&['reports','blocked'].includes(params.tab??'')?params.tab!:'questions';
  const page=Math.min(100000,Math.max(0,Number.parseInt(params.page??'0')||0));
  const search=(params.search??'').slice(0,200),topic=params.topic??'';
  const result:CommunityData={questions:[],selected:null,answers:[],photos:[],reports:[],blocks:[],more:false,page,tab,search,topic,admin,demo:staff.demo};
  if(staff.demo)return result;
  const db=await createSupabaseServerClient();
  const columns='id,author_id,author_name,author_role,title,body,topic,created_at,removed_at';
  if(tab==='reports') {
    const {data,error}=await db.from('community_reports').select('id,question_id,answer_id,reason,details,created_at').eq('status','OPEN').order('created_at',{ascending:false}).range(page*30,page*30+30);
    if(error)throw new Error('Community reports could not be loaded. Apply the community migration first.');
    result.more=data.length>30;result.reports=data.slice(0,30);
  } else if(tab==='blocked') {
    const {data,error}=await db.from('community_restrictions').select('user_id,reason,blocked_at,profiles!community_restrictions_user_id_fkey(full_name)').order('blocked_at',{ascending:false}).range(page*30,page*30+30);
    if(error)throw new Error('Posting restrictions could not be loaded.');
    result.more=data.length>30;result.blocks=data.slice(0,30) as unknown as CommunityBlock[];
  } else {
    let query=db.from('community_questions').select(columns).order('created_at',{ascending:false}).order('id').range(page*30,page*30+30);
    if(topic)query=query.eq('topic',topic);
    // Search uses the same indexed full-text expression as the mobile feed.
    if(search){
      const {data,error}=await db.rpc('community_feed',{p_search:search,p_topic:topic,p_offset:page*30,p_limit:31});
      if(error)throw new Error('Community search could not be loaded.');
      result.questions=(data as CommunityPost[]).slice(0,30);result.more=data.length>30;
    } else {
      const {data,error}=await query;
      if(error)throw new Error('Community questions could not be loaded. Apply the community migration first.');
      result.questions=data.slice(0,30);result.more=data.length>30;
    }
  }
  const id=params.thread;
  if(id&&/^[0-9a-f-]{36}$/i.test(id)) {
    const {data,error}=await db.from('community_questions').select(columns).eq('id',id).maybeSingle();
    if(error)throw new Error('Discussion could not be loaded.');
    result.selected=data;
    if(data){
      for(let offset=0;;offset+=500){
        const response=await db.from('community_answers').select('id,question_id,parent_answer_id,author_id,author_name,author_role,body,created_at,removed_at').eq('question_id',id).order('created_at').order('id').range(offset,offset+499);
        if(response.error)throw new Error('Answers could not be loaded.');
        result.answers.push(...response.data);if(response.data.length<500)break;
      }
      const photos=await db.from('community_photos').select('object_path').eq('question_id',id).order('sort_order');
      if(photos.error)throw new Error('Photos could not be loaded.');
      for(const p of photos.data){const signed=await db.storage.from('community-photos').createSignedUrl(p.object_path,60);if(signed.data)result.photos.push(signed.data.signedUrl);}
    }
  }
  return result;
}
