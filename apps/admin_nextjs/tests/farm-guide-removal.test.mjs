import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import ts from 'typescript';
import {createRequire} from 'node:module';

const require=createRequire(import.meta.url);
function load(path,mocks={}){
  const source=fs.readFileSync(new URL(path,import.meta.url),'utf8');
  const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
  const exports={};
  new Function('require','exports',code)(name=>mocks[name]??require(name),exports);
  return exports;
}

test('removed guide section is unavailable while Prices and technician access remain',()=>{
  const {getSection}=load('../lib/sections.ts');
  assert.equal(getSection('events-safety'),undefined);
  assert.equal(getSection('reference-prices').slug,'reference-prices');
  assert.equal(getSection('technicians').slug,'technicians');
});

test('guide publisher is removed; technician action remains authorized and functional',async()=>{
  const calls=[];
  const actions=load('../app/expert/actions.ts',{
    '@/lib/auth':{requireAdmin:async()=>{calls.push('admin');return {demo:false};},requireExpert:async()=>({demo:false})},
    'next/cache':{revalidatePath:path=>calls.push(path)},
    'next/navigation':{redirect:()=>{}},
    '@/lib/supabase/server':{createSupabaseServerClient:async()=>({rpc:async(name,params)=>{calls.push({name,params});return {error:null};}})},
  });
  assert.equal(actions.saveSafetyEvent,undefined);
  const form=new FormData();form.set('user_id','c1000000-0000-4000-8000-000000000001');form.set('enabled','true');
  const result=await actions.setTechnicianAccess({},form);
  assert.ok(result.success);
  assert.equal(calls[0],'admin');
  assert.equal(calls.find(c=>c.name)?.name,'set_technician_access');
});
