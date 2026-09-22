import { authenticatedClient, json, options } from '../_shared/http.ts';
Deno.serve(async (req: Request) => {
  const preflight=options(req); if(preflight) return preflight;
  if(req.method!=='POST') return json({error:'Method not allowed'},405);
  try {
    const {client}=await authenticatedClient(req);
    const body=await req.json(); let args: Record<string, unknown>;
    const {harvestId,count,weightKg,pricePerKg,notes}=body; args={p_harvest_id:harvestId,p_count:count,p_weight_kg:weightKg,p_price_per_kg:pricePerKg,p_notes:notes??null};
    const {data,error}=await client.rpc('submit_harvest',args);
    if(error) return json({error:error.message,code:error.code}, error.code==='42501'?403:409);
    return json({data});
  } catch(e) { if(e instanceof Response) return e; return json({error:e instanceof Error?e.message:'Unexpected error'},500); }
});
