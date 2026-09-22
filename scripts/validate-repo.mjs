import fs from 'node:fs'; import path from 'node:path'; import assert from 'node:assert/strict';
const root=path.resolve(path.dirname(new URL(import.meta.url).pathname),'..');
const mustExist=[
  'apps/mobile_flutter/pubspec.yaml','apps/mobile_flutter/lib/main.dart','apps/mobile_flutter/android/app/src/main/AndroidManifest.xml','apps/mobile_flutter/ios/Runner/Info.plist','apps/admin_nextjs/package.json','apps/admin_nextjs/app/page.tsx',
  'supabase/migrations/202609120001_initial_schema.sql','supabase/functions/create-deal/index.ts','supabase/functions/submit-harvest/index.ts',
  'docs/PRODUCTION_READINESS.md','preview/aqualedger_complete_ui.html',
  'supabase/migrations/202609170001_pond_boundaries.sql','apps/mobile_flutter/lib/features/farmer/pond_boundary_screen.dart',
  'supabase/migrations/202609180001_seed_sources.sql','apps/mobile_flutter/lib/features/farmer/seed_screens.dart',
  'apps/mobile_flutter/lib/core/domain/count_protocol.dart','docs/COUNT_SAMPLING_PROTOCOL.md'
];
for(const rel of mustExist) assert.ok(fs.existsSync(path.join(root,rel)),`Missing ${rel}`);
const sql=fs.readFileSync(path.join(root,'supabase/migrations/202609120001_initial_schema.sql'),'utf8');
for(const table of ['pond_feed_entries','buyer_deals','harvest_submissions','seed_agreements','audit_logs']) { assert.match(sql,new RegExp(`['\"]${table}['\"]`,'i'),`RLS loop must include ${table}`); }
assert.match(sql,/enable row level security/i);
assert.match(sql,/unit_price_snapshot/i); assert.match(sql,/one_active_buyer_deal_per_pond/i); assert.match(sql,/pg_advisory_xact_lock/i);
assert.match(sql,/verification_status='VERIFIED'/i,'deal creation must require a verified buyer');
assert.match(sql,/pond_id<>p_pond_id/i,'seed reallocation must exclude the row being replaced');
assert.match(sql,/update_platform_settings/i,'platform setting changes must use an audited RPC');
const boundarySql=fs.readFileSync(path.join(root,'supabase/migrations/202609170001_pond_boundaries.sql'),'utf8');
assert.match(boundarySql,/st_area\(v_geom::extensions\.geography, true\)/i,'pond area must use WGS84 geography');
assert.match(boundarySql,/before insert or update on public\.ponds/i,'all pond writes must validate boundary-derived fields');
const seedSql=fs.readFileSync(path.join(root,'supabase/migrations/202609180001_seed_sources.sql'),'utf8');
assert.match(seedSql,/used_p\+p_purchased>a\.purchased_seed or used_b\+p_bonus>a\.bonus_seed/,'purchased and bonus balances must be checked separately');
assert.match(seedSql,/pond_seed_stockings enable row level security/,'stocking provenance needs RLS');
assert.match(seedSql,/request_key uuid not null unique/,'stocking retries must be idempotent');
const metricFunction=fs.readFileSync(path.join(root,'supabase/functions/recalculate-pond-metrics/index.ts'),'utf8');
assert.match(metricFunction,/doc<30[\s\S]*COUNT_NOT_DUE/,'count cannot be requested before DOC 30');
assert.match(metricFunction,/doc<45[\s\S]*COUNT_OPTIONAL/,'count must remain optional before DOC 45');
const prohibited=[];
for(const rel of walk(root)) { if(/node_modules|\.git/.test(rel)) continue; const full=path.join(root,rel); if(!fs.statSync(full).isFile()) continue; const txt=fs.readFileSync(full,'utf8'); if(/service_role\s*=\s*['\"][A-Za-z0-9._-]{20,}/i.test(txt)) prohibited.push(rel); }
assert.deepEqual(prohibited,[],`Potential embedded secret in ${prohibited.join(', ')}`);
console.log(`Repository validation passed (${mustExist.length} required artifacts, RLS/transactional checks, secret scan).`);
function* walk(dir,prefix=''){ for(const e of fs.readdirSync(dir,{withFileTypes:true})){ const rel=path.join(prefix,e.name); if(e.isDirectory()) yield* walk(path.join(dir,e.name),rel); else yield rel; } }
