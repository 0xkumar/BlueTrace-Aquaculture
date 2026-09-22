import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';
import { PageHeader } from './ui';
import { HatcheryRequestList, type HatcheryRequestRow } from './hatchery-request-list';

const demoRows: HatcheryRequestRow[] = [{
  id: '00000000-0000-4000-8000-000000000001', hatchery_name: 'Coastal Blue Hatchery',
  contact_person: 'Ravi Kumar', mobile: '+91 98765 43210', location: 'Gudivada, Andhra Pradesh',
  full_address: 'Near Coastal Road, Gudivada', registration_number: 'AP-HAT-2048',
  supports_vannamei: true, supports_tiger: false, applicant_notes: 'Vannamei PL available through the current season.',
  status: 'PENDING', submitted_at: new Date().toISOString(), review_note: null,
}];

export async function HatcheryRequests() {
  const admin = await requireAdmin();
  let rows = demoRows;
  if (isSupabaseConfigured() && !admin.demo) {
    const db = await createSupabaseServerClient();
    const {data,error} = await db.from('hatchery_join_requests').select('*').order('submitted_at',{ascending:false});
    if (error) throw error;
    rows = (data ?? []) as HatcheryRequestRow[];
  }
  const pending = rows.filter(row => row.status === 'PENDING').length;
  return <div className="page">
    <PageHeader title="Hatchery applications" description="Review identity and business details before a hatchery becomes searchable by farmers."/>
    <div className="notice warning"><span className="status status-warning">{pending} pending</span><div><b>Approval publishes the hatchery immediately.</b><p>Rejected applicants can correct their details and submit again. Every decision is audited.</p></div></div>
    {admin.demo && <div className="notice"><span className="status">Demo</span><div><b>Review controls are read-only in demo mode.</b><p>Connect Supabase and sign in as an admin to approve or reject.</p></div></div>}
    <HatcheryRequestList rows={rows} demo={admin.demo}/>
  </div>;
}
