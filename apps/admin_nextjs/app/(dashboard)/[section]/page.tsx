import { loadCommunity } from '@/lib/community-data';
import { CommunityInbox } from '@/components/community-inbox';
import { requireAdmin } from '@/lib/auth';
import { loadSafetyEvents, loadTechnicianAccounts } from '@/lib/expert-data';
import { SafetyEvents, TechnicianAccess } from '@/components/safety-events';
import { notFound } from 'next/navigation';
import Link from 'next/link';
import { getSection } from '@/lib/sections';
import { loadAdminRows, loadApplications, loadPlatformSettings } from '@/lib/admin-data';
import { Overview } from '@/components/overview';
import { ResourceTable } from '@/components/resource-table';
import { PageHeader } from '@/components/ui';
import { Reports } from '@/components/reports';
import { Settings } from '@/components/settings';
import { FeedRules } from '@/components/feed-rules';
import { SeedTraceability } from '@/components/seed-traceability';
import { HatcheryRequests } from '@/components/hatchery-requests';
import { BuyerRequests } from '@/components/buyer-requests';
import { HarvestDesk } from '@/components/harvest-desk';
import { ApplicationsTable } from '@/components/applications-table';
import { ReferencePricesEditor } from '@/components/reference-prices-editor';
import { loadReferencePrices } from '@/lib/reference-price-data';

export default async function SectionPage({params,searchParams}:{params:Promise<{section:string}>;searchParams:Promise<Record<string,string|undefined>>}){
 const {section:slug}=await params; const section=getSection(slug); if(!section)notFound();
 const admin=await requireAdmin();
 if(slug==='expert-questions')return <div className="page"><PageHeader title="Ask Expert" description="Community discussions, reports and posting access."/><CommunityInbox data={await loadCommunity(await searchParams,true)} base="/expert-questions"/></div>;
 if(slug==='events-safety')return <div className="page"><PageHeader title="Events & Safety" description="Create aquaculture events and publish your approved Do’s and Don’ts."/><SafetyEvents events={await loadSafetyEvents()}/></div>;
 if(slug==='technicians')return <div className="page"><PageHeader title="Technicians" description="Dedicated accounts with access to questions and answers only."/><TechnicianAccess accounts={await loadTechnicianAccounts()}/></div>;
 if(slug==='overview')return <Overview/>;
 if(slug==='reference-prices'){
   const data=await loadReferencePrices();
   return <div className="page"><ReferencePricesEditor {...data}/></div>;
 }
 if(slug==='applications')return <div className="page"><PageHeader title="Applications" description="Platform defaults available when farmers record a pond application."><Link className="button button-primary" href="/new/applications">Add new</Link></PageHeader><ApplicationsTable rows={await loadApplications()}/></div>;
 if(slug==='seed-traceability')return <SeedTraceability/>;
 if(slug==='hatchery-requests')return <HatcheryRequests/>;
 if(slug==='buyer-requests')return <BuyerRequests/>;
 if(slug==='harvest-desk')return <HarvestDesk/>;
 if(slug==='reports')return <Reports/>;
 if(slug==='settings')return <Settings initial={await loadPlatformSettings()}/>;
 if(slug==='feed-rules')return <FeedRules/>;
 const data=section.rowKey?await loadAdminRows(section.rowKey):[];
 return <div className="page"><PageHeader title={section.label} description={section.description}><button className="button button-secondary">Export</button>{['feed-catalog','feed-prices','applications','reference-prices','feed-rules'].includes(slug)&&<a className="button button-primary" href={`/new/${slug}`}>Add new</a>}</PageHeader>{slug==='feed-catalog'&&<div className="notice"><span className="status">Setup</span><div><b>Add the product here, then create its current price under Feed Prices.</b><p>A farmer can select an active product, but feed can only be saved when an effective price exists for that date.</p></div></div>}{slug==='audit-log'&&<div className="notice warning"><span className="status status-warning">Restricted</span><div><b>Audit access is itself sensitive.</b><p>Production access should be limited to authorized admins and monitored.</p></div></div>}<ResourceTable columns={section.columns} rows={data}/></div>
}
