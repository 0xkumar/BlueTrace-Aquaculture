import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

export const nativeRedirect = 'com.aqualedger.aqualedgermobile://login-callback/';
const managedKeys = [
  'mailer_subjects_magic_link', 'mailer_templates_magic_link_content',
  'mailer_subjects_confirmation', 'mailer_templates_confirmation_content',
  'uri_allow_list',
];
const protectedKeys = [
  'site_url', 'smtp_admin_email', 'smtp_host', 'smtp_port', 'smtp_user',
  'smtp_pass', 'smtp_sender_name', 'external_google_enabled',
  'external_phone_enabled', 'disable_signup', 'mailer_autoconfirm',
  'sessions_single_per_user', 'jwt_exp', 'refresh_token_rotation_enabled',
  'mailer_otp_exp', 'email_otp_exp', 'mailer_otp_length', 'email_otp_length',
];
const equal = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const fingerprint = value => createHash('sha256')
  .update(JSON.stringify(value) ?? 'undefined').digest('hex');

export async function desiredTemplates() {
  return {
    mailer_subjects_magic_link: 'Your BlueTrace sign-in code',
    mailer_templates_magic_link_content: await readFile(
      new URL('../supabase/templates/magic_link.html', import.meta.url), 'utf8'),
    mailer_subjects_confirmation: 'Confirm your BlueTrace email',
    mailer_templates_confirmation_content: await readFile(
      new URL('../supabase/templates/confirmation.html', import.meta.url), 'utf8'),
  };
}

export function buildPatch(current, templates) {
  const entries = String(current.uri_allow_list ?? '').split(',')
    .map(value => value.trim()).filter(Boolean);
  const desired = { ...templates };
  if (!entries.includes(nativeRedirect)) {
    desired.uri_allow_list = [...entries, nativeRedirect].join(',');
  }
  return Object.fromEntries(Object.entries(desired)
    .filter(([key, value]) => managedKeys.includes(key) && !equal(current[key], value)));
}

// Reads only Auth configuration. Applying this patch never sends an email.
export async function configureEmailOtp({ projectRef, accessToken, apply = false,
  fetchImpl = fetch, templates, log = console.log }) {
  if (!/^[a-z0-9]{20}$/.test(projectRef ?? '')) {
    throw new Error('Set SUPABASE_PROJECT_REF to the hosted project reference (20 lowercase letters/digits).');
  }
  if (!accessToken?.trim()) {
    throw new Error('Set SUPABASE_ACCESS_TOKEN to an existing authorized Supabase personal access token.');
  }
  const desired = templates ?? await desiredTemplates();
  for (const key of ['mailer_templates_magic_link_content', 'mailer_templates_confirmation_content']) {
    if (!desired[key]?.includes('{{ .Token }}') || !desired[key]?.includes('{{ .ConfirmationURL }}')) {
      throw new Error(`Template ${key} must contain both the code and existing sign-in link.`);
    }
  }
  const endpoint = `https://api.supabase.com/v1/projects/${projectRef}/config/auth`;
  async function request(method, body) {
    const response = await fetchImpl(endpoint, {
      method,
      headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
      ...(body ? { body: JSON.stringify(body) } : {}),
      signal: AbortSignal.timeout(30_000),
    });
    // Never print returned Auth configuration: it can include SMTP credentials.
    if (!response.ok) throw new Error(`Supabase Auth configuration ${method} failed (HTTP ${response.status}).`);
    if (method === 'PATCH') return null; // The following GET is authoritative.
    const result = await response.json();
    if (!result || typeof result !== 'object' || Array.isArray(result)) {
      throw new Error('Supabase returned an invalid Auth configuration response.');
    }
    return result;
  }
  const before = await request('GET');
  const patch = buildPatch(before, desired);
  const changes = Object.entries(patch).map(([field, value]) => ({
    field, before_sha256: fingerprint(before[field]), after_sha256: fingerprint(value),
  }));
  log(JSON.stringify({ project_ref: projectRef, mode: apply ? 'apply' : 'plan', changes }, null, 2));
  if (!apply || changes.length === 0) return { applied: false, changes };

  // Re-read immediately before writing. Abort if another operator changed one
  // of the managed fields after the reviewed read; preserve unrelated settings.
  const fresh = await request('GET');
  if (managedKeys.some(key => !equal(before[key], fresh[key]))) {
    throw new Error('Auth email settings changed during review. Rerun the plan before applying.');
  }
  await request('PATCH', patch);
  const after = await request('GET');
  const failed = Object.keys(patch).filter(key => !equal(after[key], patch[key]));
  const unexpected = protectedKeys.filter(key => !equal(fresh[key], after[key]));
  if (failed.length || unexpected.length) {
    throw new Error(`Auth configuration verification failed for fields: ${[...failed, ...unexpected].join(', ')}.`);
  }
  log(JSON.stringify({ applied: true, verified: true, changed_fields: Object.keys(patch) }));
  return { applied: true, verified: true, changes };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  if (args.some(value => value !== '--apply')) {
    console.error('Usage: node scripts/configure-email-otp.mjs [--apply]');
    process.exitCode = 1;
  } else {
    configureEmailOtp({
      projectRef: process.env.SUPABASE_PROJECT_REF ?? process.env.PROJECT_REF,
      accessToken: process.env.SUPABASE_ACCESS_TOKEN,
      apply: args.includes('--apply'),
    }).catch(error => {
      console.error(error.message);
      process.exitCode = 1;
    });
  }
}
