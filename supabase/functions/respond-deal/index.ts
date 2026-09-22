import { authenticatedClient, json, options } from '../_shared/http.ts';
Deno.serve(async (req: Request) => {
  const preflight=options(req); if(preflight) return preflight;
  if(req.method!=='POST') return json({error:'Method not allowed'},405);
  try {
    const {client}=await authenticatedClient(req);
    const body=await req.json(); let args: Record<string, unknown>;
    const {dealId,accept}=body; args={p_deal_id:dealId,p_accept:!!accept};
    const {data,error}=await client.rpc('respond_to_buyer_deal',args);
    if(error) return json({error:error.message,code:error.code}, error.code==='42501'?403:409);
    return json({data});
  } catch(e) { if(e instanceof Response) return e; return json({error:e instanceof Error?e.message:'Unexpected error'},500); }
});
