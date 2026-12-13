import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import ts from 'typescript';
import {createRequire} from 'node:module';
const require=createRequire(import.meta.url);
const source=fs.readFileSync(new URL('../app/expert/community-actions.ts',import.meta.url),'utf8');
const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
function setup(role='ADMIN',rpcError=null){
 const calls=[];
 const exports={};
 const auth={requireAdmin:async()=>{calls.push('admin');if(role!=='ADMIN')throw new Error('Admin required');return {demo:false};},requireExpert:async()=>{calls.push('expert');if(!['ADMIN','TECHNICIAN'].includes(role))throw new Error('Staff required');return {demo:false};}};
 const mocks={'@/lib/auth':auth,'next/cache':{revalidatePath:p=>calls.push(p)},'@/lib/supabase/server':{createSupabaseServerClient:async()=>({rpc:async(name,params)=>{calls.push({name,params});return {error:rpcError};}})}};
 new Function('require','exports',code)(name=>mocks[name]??require(name),exports);
 return {run:exports.communityAction,calls};
}
const q='c1000000-0000-4000-8000-000000000001',a='c2000000-0000-4000-8000-000000000001';
function form(values){const f=new FormData();for(const [k,v]of Object.entries(values))f.set(k,v);return f;}
test('technician can answer but cannot invoke moderation actions',async()=>{
 const t=setup('TECHNICIAN');
 const result=await t.run({},form({action:'answer',question_id:q,answer_id:'',body:'A helpful answer',request_key:a}));
 assert.equal(result.success,'Answer published.');assert.equal(t.calls.find(c=>c.name)?.name,'community_add_answer');
 for(const action of ['remove','block','review'])await assert.rejects(t.run({},form({action})),/Admin required/);
});
test('farmer cannot call staff web answer action',async()=>{
 const t=setup('FARMER');await assert.rejects(t.run({},form({action:'answer'})),/Staff required/);
 assert.equal(t.calls.some(c=>c.name),false);
});
test('Admin block calls only chat restriction RPC and revalidates both views',async()=>{
 const t=setup();const result=await t.run({},form({action:'block',user_id:q,blocked:'true',reason:'Repeated spam'}));
 assert.ok(result.success);
 assert.deepEqual(t.calls.find(c=>c.name),{name:'community_block_user',params:{p_user_id:q,p_blocked:true,p_reason:'Repeated spam'}});
 assert.ok(t.calls.includes('/expert'));assert.ok(t.calls.includes('/expert-questions'));
});
test('remove validates IDs and requires reason before writing',async()=>{
 const t=setup();assert.ok((await t.run({},form({action:'remove',question_id:q,answer_id:a,reason:''}))).error);
 assert.equal(t.calls.some(c=>c.name),false);
 assert.ok((await t.run({},form({action:'remove',question_id:q,answer_id:a,reason:'Misleading advice'}))).success);
 assert.equal(t.calls.find(c=>c.name).params.p_answer_id,a);
});
test('server rejection is returned as an error and does not report success',async()=>{
 const t=setup('ADMIN',{code:'42501'});const result=await t.run({},form({action:'review',report_id:q}));
 assert.ok(result.error);assert.equal(result.success,undefined);assert.equal(t.calls.includes('/expert'),false);
});
