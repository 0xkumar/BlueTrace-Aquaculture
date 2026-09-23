import { AdminShell } from '@/components/admin-shell';
import { requireAdmin } from '@/lib/auth';
import { loadAdminAttentionCounts } from '@/lib/admin-data';

export default async function DashboardLayout({children}:{children:React.ReactNode}){
 const admin=await requireAdmin();
 const attention=await loadAdminAttentionCounts();
 return <AdminShell admin={admin} attention={attention}>{children}</AdminShell>;
}
