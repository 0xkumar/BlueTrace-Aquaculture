import { loadOverview } from '@/lib/admin-data';
import { num } from '@/lib/format';
import { Metric, PageHeader, Status } from './ui';

export async function Overview(){
  const data=await loadOverview();
  const pending=data.pendingBuyers+data.pendingHatcheries;
  return <div className="page">
    <PageHeader title="Overview" description="Live data from this Supabase project. Demo figures are not used."/>
    <div className="metrics-grid">
      <Metric label="Farmers" value={num(data.farmers)} detail="Active farmer accounts"/>
      <Metric label="Active farms" value={num(data.activeFarms)} detail="Not archived"/>
      <Metric label="Active ponds" value={num(data.activePonds)} detail="Currently operating"/>
      <Metric label="Feed logged today" value={`${num(data.feedTodayKg)} kg`} detail="Saved feed entries"/>
    </div>
    <div className="grid-two">
      <section className="panel"><div className="panel-head"><div><h2>Needs attention</h2><p>Only items that may require an admin or farmer action.</p></div></div>
        <div className="attention-list">
          <div><span className={`attention-icon ${data.staleCounts?'warning':'good'}`}>{data.staleCounts?'!':'✓'}</span><div><strong>{data.staleCounts} ponds need a fresh count</strong><p>Active ponds from DOC 31 without a count inside the configured freshness period.</p></div><Status tone={data.staleCounts?'warning':'good'}>{data.staleCounts?'Action':'Clear'}</Status></div>
          <div><span className={`attention-icon ${pending?'warning':'good'}`}>{pending?'!':'✓'}</span><div><strong>{pending} marketplace applications pending</strong><p>{data.pendingBuyers} buyers · {data.pendingHatcheries} hatcheries</p></div><Status tone={pending?'warning':'good'}>{pending?'Review':'Clear'}</Status></div>
        </div>
      </section>
      <section className="panel"><div className="panel-head"><div><h2>Marketplace</h2><p>Current verified participants and open deal activity.</p></div></div>
        <div className="mini-grid">
          <Metric label="Verified buyers" value={num(data.verifiedBuyers)} detail="Approved profiles"/>
          <Metric label="Verified hatcheries" value={num(data.verifiedHatcheries)} detail="Approved profiles"/>
          <Metric label="Active deals" value={num(data.activeDeals)} detail="Not completed or closed"/>
          <Metric label="Pending approvals" value={num(pending)} detail="Buyer and hatchery" tone={pending?'warning':'normal'}/>
        </div>
      </section>
    </div>
  </div>;
}
