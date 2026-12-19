import fs from 'node:fs'; import path from 'node:path'; import assert from 'node:assert/strict';
const root=path.resolve(path.dirname(new URL(import.meta.url).pathname),'..');
const mustExist=[
  'apps/mobile_flutter/pubspec.yaml','apps/mobile_flutter/lib/main.dart','apps/mobile_flutter/android/app/src/main/AndroidManifest.xml','apps/mobile_flutter/ios/Runner/Info.plist','apps/admin_nextjs/package.json','apps/admin_nextjs/app/page.tsx',
  'supabase/migrations/202609120001_initial_schema.sql','supabase/functions/create-deal/index.ts','supabase/functions/submit-harvest/index.ts',
  'docs/PRODUCTION_READINESS.md','preview/aqualedger_complete_ui.html',
  'supabase/migrations/202610280004_manual_pond_measurements.sql','apps/mobile_flutter/lib/core/domain/pond_measurements.dart',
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
const measurementSql=fs.readFileSync(path.join(root,'supabase/migrations/202610280004_manual_pond_measurements.sql'),'utf8');
assert.match(measurementSql,/if new\.boundary_geojson is null then/,'manual pond measurements must work without a map boundary');
assert.match(measurementSql,/if tg_op = 'INSERT' then\s+raise exception 'Enter the pond size and depth'/,'new unmapped ponds must require measurements');
assert.match(measurementSql,/new\.area_unit not in \('acre','hectare'\)/,'manual pond area must validate acres/hectares');
assert.match(measurementSql,/new\.area := trunc\(new\.area, 2\)/,'manual pond area must truncate to two decimals before conversion');
assert.match(measurementSql,/new\.area_square_meters := new\.area \* case new\.area_unit\s+when 'acre' then 4046\.8564224 else 10000 end/,'manual pond area must convert acres/hectares to square meters');
assert.match(measurementSql,/new\.area_square_meters not between 1 and 100000000/,'manual pond area must enforce valid positive bounds');
assert.match(measurementSql,/new\.depth <= 0 or new\.depth in \('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric\)/,'pond depth must reject nonpositive and nonfinite values');
assert.match(measurementSql,/new\.depth_unit not in \('feet','meters'\)/,'manual pond depth must validate feet/meters');
assert.match(measurementSql,/new\.depth_meters := new\.depth \* case new\.depth_unit when 'feet' then 0\.3048 else 1 end/,'manual pond depth must convert feet/meters to meters');
assert.match(measurementSql,/if new\.depth_meters > 100 then/,'pond depth must not exceed 100 meters');
assert.match(measurementSql,/if tg_op = 'INSERT' and new\.depth is null then\s+raise exception 'Enter the pond depth'/,'new manual ponds must require depth');
assert.match(measurementSql,/v_values := public\.calculate_pond_boundary\(new\.boundary_geojson\)/,'existing geographic boundaries must retain server validation');
const seedSql=fs.readFileSync(path.join(root,'supabase/migrations/202609180001_seed_sources.sql'),'utf8');
assert.match(seedSql,/used_p\+p_purchased>a\.purchased_seed or used_b\+p_bonus>a\.bonus_seed/,'purchased and bonus balances must be checked separately');
assert.match(seedSql,/pond_seed_stockings enable row level security/,'stocking provenance needs RLS');
assert.match(seedSql,/request_key uuid not null unique/,'stocking retries must be idempotent');
const metricFunction=fs.readFileSync(path.join(root,'supabase/functions/recalculate-pond-metrics/index.ts'),'utf8');
assert.match(metricFunction,/client\.rpc\('recalculate_pond_metrics'/,'metric endpoint must use the authorized database calculator');
assert.doesNotMatch(metricFunction,/from\('count_samples'\)/,'endpoint must not block count-free density estimates');
// This migration replaces both calculation and snapshot-selection functions.
const insightsSql=fs.readFileSync(path.join(root,'supabase/migrations/202610280001_sampling_observation_controls.sql'),'utf8');
assert.match(insightsSql,/if doc<=25 then method:='DENSITY_DOC'/,'fixed-survival biomass ends at DOC 25');
assert.match(insightsSql,/elsif doc<=30 or \(doc<=45 and c\.id is null\) then method:='DENSITY_FEED'/,'modeled weight must support count-free estimates through DOC 45');
assert.match(insightsSql,/expected_method:=case when doc<=25 then 'DENSITY_DOC'\s+when doc<=30 or \(doc<=45 and current_count\.id is null\) then 'DENSITY_FEED'/,'snapshot selection must use the same DOC 25/45 boundaries as calculation');
assert.match(insightsSql,/foreach feed_day in array array\[today,today-1\]/,'current estimates must prefer today\'s recorded feed before yesterday');
const countProtocol=fs.readFileSync(path.join(root,'apps/mobile_flutter/lib/core/domain/count_protocol.dart'),'utf8');
assert.match(countProtocol,/optionalFromDoc = 31/,'count becomes optional at DOC 31');
assert.match(countProtocol,/requiredFromDoc = 46/,'count stays optional through DOC 45 and becomes required at DOC 46');
const prohibited=[];
const generatedDirectories=new Set(['.git','node_modules','.dart_tool','build','.next','Pods','DerivedData']);
const binaryExtensions=new Set(['.apk','.aab','.png','.jpg','.jpeg','.webp','.gif','.ico','.ttf','.otf','.woff','.woff2','.zip','.gz','.pdf','.so','.dill','.jar','.class','.bin']);
for(const rel of walk(root)) { if(/node_modules|\.git/.test(rel)) continue; const full=path.join(root,rel); if(!fs.statSync(full).isFile() || binaryExtensions.has(path.extname(rel).toLowerCase())) continue; const txt=fs.readFileSync(full,'utf8'); if(/service_role\s*=\s*['\"][A-Za-z0-9._-]{20,}/i.test(txt)) prohibited.push(rel); }
assert.deepEqual(prohibited,[],`Potential embedded secret in ${prohibited.join(', ')}`);
console.log(`Repository validation passed (${mustExist.length} required artifacts, RLS/transactional checks, secret scan).`);
function* walk(dir,prefix=''){ for(const e of fs.readdirSync(dir,{withFileTypes:true})){ const rel=path.join(prefix,e.name); if(e.isDirectory()){ if(!generatedDirectories.has(e.name)) yield* walk(path.join(dir,e.name),rel); } else yield rel; } }
