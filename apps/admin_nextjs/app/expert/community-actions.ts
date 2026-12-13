'use server';
import {revalidatePath} from 'next/cache';
import {z} from 'zod';
import {requireAdmin,requireExpert} from '@/lib/auth';
import {createSupabaseServerClient} from '@/lib/supabase/server';
import type {SupportState} from './actions';

export async function communityAction(_previous:SupportState,form:FormData):Promise<SupportState>{
 const action=String(form.get('action'));
 const staff=action==='answer'?await requireExpert():await requireAdmin();
 if(staff.demo)return {error:'Connect Supabase to save changes.'};
 const id=z.uuid(),reason=z.string().trim().min(3).max(500);
 const optionalId=z.union([z.uuid(),z.literal('')]).transform(v=>v||null);
 const schemas={
  answer:z.object({question_id:id,answer_id:optionalId,body:z.string().trim().min(2).max(8000),request_key:id}),
  remove:z.object({question_id:id,answer_id:optionalId,reason}),
  block:z.object({user_id:id,reason,blocked:z.enum(['true','false'])}),
  review:z.object({report_id:id}),
 };
 if(!(action in schemas))return {error:'Choose a supported action.'};
 const raw=Object.fromEntries(form);
 const db=await createSupabaseServerClient();
 let response;
 if(action==='answer'){
  const p=schemas.answer.safeParse(raw);if(!p.success)return {error:'Write an answer of 2–8000 characters.'};
  response=await db.rpc('community_add_answer',{p_question_id:p.data.question_id,p_parent_answer_id:p.data.answer_id,p_body:p.data.body,p_request_key:p.data.request_key});
 } else if(action==='remove'){
  const p=schemas.remove.safeParse(raw);if(!p.success)return {error:'Add a reason of 3–500 characters.'};
  response=await db.rpc('community_remove_post',{p_question_id:p.data.question_id,p_answer_id:p.data.answer_id,p_reason:p.data.reason});
 } else if(action==='block'){
  const p=schemas.block.safeParse(raw);if(!p.success)return {error:'Select a user and add a reason of 3–500 characters.'};
  response=await db.rpc('community_block_user',{p_user_id:p.data.user_id,p_blocked:p.data.blocked==='true',p_reason:p.data.reason});
 } else {
  const p=schemas.review.safeParse(raw);if(!p.success)return {error:'Choose a report.'};
  response=await db.rpc('community_review_report',{p_report_id:p.data.report_id});
 }
 if(response.error)return {error:'Could not save this change. Check your posting access and connection, then reload if the post has changed.'};
 revalidatePath('/expert');revalidatePath('/expert-questions');
 return {success:action==='answer'?'Answer published.':action==='remove'?'Post removed from the community.':action==='block'?'Chat posting access updated. Farm access is unchanged.':'Report reviewed.'};
}
