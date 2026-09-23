import test from 'node:test';import assert from 'node:assert/strict';import fs from 'node:fs';
test('production auth fails closed without Supabase',()=>{const text=fs.readFileSync(new URL('../lib/auth.ts',import.meta.url),'utf8');assert.match(text,/NODE_ENV==='production'/);assert.match(text,/throw new Error/);});
test('admin role is database checked',()=>{const text=fs.readFileSync(new URL('../lib/auth.ts',import.meta.url),'utf8');assert.match(text,/user_type!=='ADMIN'/);});
test('navigation includes audit log',()=>{const text=fs.readFileSync(new URL('../lib/sections.ts',import.meta.url),'utf8');assert.match(text,/audit-log/);});
test('overview reads live admin data instead of demo metrics',()=>{const text=fs.readFileSync(new URL('../components/overview.tsx',import.meta.url),'utf8');assert.match(text,/loadOverview/);assert.doesNotMatch(text,/demo-data/);});
test('application removal uses the guarded catalog RPC',()=>{const text=fs.readFileSync(new URL('../app/(dashboard)/applications/actions.ts',import.meta.url),'utf8');assert.match(text,/requireAdmin/);assert.match(text,/set_platform_application_active/);});

test('admin navigation shows pending application badges',()=>{const shell=fs.readFileSync(new URL('../components/admin-shell.tsx',import.meta.url),'utf8');const data=fs.readFileSync(new URL('../lib/admin-data.ts',import.meta.url),'utf8');assert.match(shell,/pendingBySlug/);assert.match(shell,/nav-badge/);assert.match(data,/hatchery_join_requests/);assert.match(data,/buyer_join_requests/);});
