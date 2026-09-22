import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';
import { ResourceTable } from './resource-table';
import { PageHeader } from './ui';

type StockRow = {
  pond_name_snapshot: string;
  supplier_name: string;
  source_kind: string;
  purchased_pl: number;
  bonus_pl: number;
  stocking_date: string;
  crop_id: string;
  seed_agreement_id: string | null;
  ponds: { farms: { name: string; profiles: { full_name: string } | null } | null } | null;
  seed_agreements: { batch_lot: string | null } | null;
};

export async function SeedTraceability() {
  const admin = await requireAdmin();
  let rows: string[][] = [];
  let errorMessage: string | null = null;
  if (!admin.demo) {
    const db = await createSupabaseServerClient();
    const { data, error } = await db.from('pond_seed_stockings')
      .select('pond_name_snapshot,supplier_name,source_kind,purchased_pl,bonus_pl,stocking_date,crop_id,seed_agreement_id,ponds(farms(name,profiles!farms_owner_user_id_fkey(full_name))),seed_agreements(batch_lot)')
      .order('created_at', { ascending: false }).limit(250);
    if (error) errorMessage = 'Seed records could not be loaded. Check the connection and apply the seed sources migration before opening this view.';
    else rows = ((data ?? []) as unknown as StockRow[]).map((s) => [
      s.ponds?.farms?.profiles?.full_name ?? '—', s.ponds?.farms?.name ?? '—', s.pond_name_snapshot,
      s.supplier_name, s.seed_agreement_id ?? 'No linked purchase', s.seed_agreements?.batch_lot ?? '—', s.crop_id,
      Number(s.purchased_pl).toLocaleString('en-IN'), Number(s.bonus_pl).toLocaleString('en-IN'),
      (Number(s.purchased_pl) + Number(s.bonus_pl)).toLocaleString('en-IN'), s.stocking_date,
      s.source_kind === 'PARTNER' ? 'Hatchery confirmed · coverage not configured' : s.source_kind === 'LEGACY' ? 'Legacy · source not verified' : 'Farmer recorded · no platform coverage',
    ]);
  }
  return <div className="page">
    <PageHeader title="PL tracking" description="Trace purchased and bonus PL to the exact pond and crop. Source confirmation does not establish replacement entitlement." />
    <div className="notice warning"><div><b>{admin.demo ? 'Connect Supabase to view real stocking records.' : 'Most recent 250 stocking entries'}</b>
      <p>{admin.demo ? 'Mobile demo records stay in that browser; this console does not pretend to share them.' : 'Search and CSV export apply to the records shown below. Mixed-source losses require manual assessment; no automatic coverage has been activated.'}</p></div></div>
    {errorMessage ? <div role="alert" className="notice warning">{errorMessage}</div> : <ResourceTable
      columns={['Farmer', 'Farm', 'Pond', 'Supplier', 'Purchase ID', 'Batch', 'Crop ID', 'Purchased PL', 'Bonus PL', 'Total PL', 'Stocking date', 'Source / coverage']}
      rows={rows} />}
  </div>;
}
