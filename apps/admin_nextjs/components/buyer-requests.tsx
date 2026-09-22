import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';
import { PageHeader } from './ui';
import { BuyerRequestList, type BuyerRequestRow } from './buyer-request-list';

const demoRows: BuyerRequestRow[] = [{
  id: '00000000-0000-4000-8000-000000000001', buyer_name: 'Coastal Seafood Buyers',
  contact_person: 'Ravi Kumar', mobile: '+91 98765 43210', location: 'Gudivada, Andhra Pradesh',
  full_address: 'Near Coastal Road, Gudivada', registration_number: 'DEMO-BUYER-2048',
  supports_vannamei: true, supports_tiger: false, applicant_notes: 'Buying harvest-size Vannamei. Transport available.',
  status: 'PENDING', submitted_at: new Date().toISOString(), review_note: null,
}];

export async function BuyerRequests() {
  const admin = await requireAdmin();
  let rows = demoRows;
  if (isSupabaseConfigured() && !admin.demo) {
    const db = await createSupabaseServerClient();
    const {data,error} = await db.from('buyer_join_requests').select('*').order('submitted_at',{ascending:false});
    if (error) throw error;
    rows = (data ?? []) as BuyerRequestRow[];
  }
  const pending = rows.filter(row => row.status === 'PENDING').length;
  return <div className="page">
    <PageHeader title="Buyer applications" description="Review business details before allowing a buyer to receive harvest invitations."/>
    <div className="notice warning"><span className="status status-warning">{pending} pending</span><div><b>Approval enables private harvest invitations.</b><p>Rejected applicants can correct their details and submit again. Every decision is audited.</p></div></div>
    {admin.demo && <div className="notice"><span className="status">Demo</span><div><b>Review controls are read-only in demo mode.</b><p>Connect Supabase and sign in as an admin to approve or reject.</p></div></div>}
    <BuyerRequestList rows={rows} demo={admin.demo}/>
  </div>;
}
