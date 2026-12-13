import { createClient } from 'npm:@supabase/supabase-js@2.116.0';

export const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export async function authenticatedClient(req: Request) {
  const auth = req.headers.get('Authorization');
  if (!auth?.startsWith('Bearer ')) throw new Response(JSON.stringify({error:'Authentication required'}), {status:401,headers:{...corsHeaders,'Content-Type':'application/json'}});
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_PUBLISHABLE_KEY') ?? Deno.env.get('SUPABASE_ANON_KEY');
  if (!url || !key) throw new Error('Supabase environment is not configured');
  const client = createClient(url,key,{global:{headers:{Authorization:auth}}});
  const {data:{user},error} = await client.auth.getUser();
  if (error || !user) throw new Response(JSON.stringify({error:'Invalid session'}), {status:401,headers:{...corsHeaders,'Content-Type':'application/json'}});
  return {client,user};
}

// Use only after the request has been authenticated and authorization has been
// proven through the caller-scoped client. This key remains inside Edge
// Functions and is never returned to a mobile or browser client.
export function privilegedClient() {
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SECRET_KEY') ?? Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) throw new Error('Supabase server credentials are not configured');
  return createClient(url, key, {auth:{persistSession:false,autoRefreshToken:false}});
}

export function json(data: unknown, status=200) { return new Response(JSON.stringify(data),{status,headers:{...corsHeaders,'Content-Type':'application/json'}}); }
export function options(req: Request) { return req.method==='OPTIONS' ? new Response('ok',{headers:corsHeaders}) : null; }
