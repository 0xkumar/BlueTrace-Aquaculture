import { authenticatedClient, json, options } from '../_shared/http.ts';

// Authorization and snapshot creation happen together in the database RPC.
Deno.serve(async (req: Request) => {
  const preflight = options(req);
  if (preflight) return preflight;
  if (req.method !== 'POST') return json({error: 'Method not allowed'}, 405);
  try {
    const {client} = await authenticatedClient(req);
    const body = await req.json();
    const pondId = body?.pondId;
    if (typeof pondId !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(pondId)) {
      return json({error: 'A valid pond ID is required'}, 400);
    }
    const {data: pond, error: pondError} = await client.from('ponds')
      .select('id,status,stocking_date,total_stocked_pl,farms(timezone)')
      .eq('id', pondId).maybeSingle();
    if (pondError) return json({error: 'Could not load pond'}, 400);
    if (!pond) return json({error: 'Pond unavailable'}, 404);
    if (pond.status !== 'ACTIVE') return json({error: 'Choose an active pond'}, 409);
    if (!pond.stocking_date || Number(pond.total_stocked_pl) <= 0) {
      return json({data: {status: 'NOT_STOCKED', message: 'Count schedule begins after pond stocking.'}});
    }
    const {data, error} = await client.rpc('recalculate_pond_metrics', {p_pond: pondId});
    if (error) return json({error: error.message}, error.code === '42501' ? 403 : 400);
    return json({data});
  } catch (error) {
    if (error instanceof Response) return error;
    if (error instanceof SyntaxError) return json({error: 'Invalid JSON body'}, 400);
    return json({error: 'Unable to recalculate pond metrics'}, 500);
  }
});
