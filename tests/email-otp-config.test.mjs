import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { buildPatch, configureEmailOtp, desiredTemplates, nativeRedirect }
  from '../scripts/configure-email-otp.mjs';

const projectRef = 'abcdefghijklmnopqrst';
const accessToken = 'test-token';
const base = {
  uri_allow_list: 'https://existing.example/auth,io.aqualedger.app://login-callback',
  site_url: 'https://existing.example',
  smtp_admin_email: 'sender@example.invalid', smtp_host: 'smtp.example.invalid',
  smtp_user: 'fake-user', smtp_pass: 'fake-password', smtp_sender_name: 'Existing sender',
  external_google_enabled: true, external_phone_enabled: true,
  disable_signup: false, mailer_autoconfirm: false,
  sessions_single_per_user: false, jwt_exp: 3600,
  mailer_otp_exp: 3600, mailer_otp_length: 8,
};
const jsonResponse = value => new Response(JSON.stringify(value), {
  status: 200, headers: { 'content-type': 'application/json' },
});

test('templates contain code and legacy link, and local config uses the native callback', async () => {
  const templates = await desiredTemplates();
  for (const key of ['mailer_templates_magic_link_content', 'mailer_templates_confirmation_content']) {
    assert.match(templates[key], /\{\{ \.Token \}\}/);
    assert.match(templates[key], /href="\{\{ \.ConfirmationURL \}\}"/);
    assert.doesNotMatch(templates[key], /expires in (?:10|60)/i);
  }
  const config = await readFile(new URL('../supabase/config.toml', import.meta.url), 'utf8');
  assert.ok(config.includes(nativeRedirect));
  assert.match(config, /\[auth\.email\.template\.magic_link\]/);
  assert.match(config, /\[auth\.email\.template\.confirmation\]/);
});

test('read-only plan shows safe fingerprints and merges redirects without exposing SMTP', async () => {
  const requests = [], logs = [];
  const result = await configureEmailOtp({ projectRef, accessToken,
    fetchImpl: async (url, options) => {
      requests.push({ url, ...options });
      return jsonResponse(base);
    }, log: message => logs.push(message),
  });
  assert.equal(result.applied, false);
  assert.deepEqual(requests.map(request => request.method), ['GET']);
  assert.equal(result.changes.length, 5);
  assert.ok(requests.every(request => request.url.endsWith('/config/auth')));
  const output = logs.join('\n');
  for (const privateValue of [accessToken, base.smtp_pass, base.smtp_user, base.smtp_admin_email]) {
    assert.equal(output.includes(privateValue), false);
  }
  assert.match(output, /before_sha256/);
  const patch = buildPatch(base, await desiredTemplates());
  assert.equal(patch.uri_allow_list, `${base.uri_allow_list},${nativeRedirect}`);
  assert.equal(Object.keys(patch).some(key => key.startsWith('smtp_')), false);
});

test('explicit apply reads twice, patches only email fields/redirects and verifies afterward', async () => {
  let state = { ...base };
  const requests = [];
  const result = await configureEmailOtp({ projectRef, accessToken, apply: true,
    fetchImpl: async (url, options) => {
      requests.push({ url, ...options });
      if (options.method === 'PATCH') state = { ...state, ...JSON.parse(options.body) };
      return jsonResponse(state);
    }, log() {},
  });
  assert.deepEqual(requests.map(request => request.method), ['GET', 'GET', 'PATCH', 'GET']);
  const patch = JSON.parse(requests[2].body);
  assert.deepEqual(Object.keys(patch).sort(), [
    'mailer_subjects_confirmation', 'mailer_subjects_magic_link',
    'mailer_templates_confirmation_content', 'mailer_templates_magic_link_content', 'uri_allow_list',
  ]);
  assert.equal(state.smtp_sender_name, base.smtp_sender_name);
  assert.equal(state.smtp_pass, base.smtp_pass);
  assert.equal(state.external_google_enabled, true);
  assert.equal(state.external_phone_enabled, true);
  assert.equal(state.disable_signup, false);
  assert.equal(state.sessions_single_per_user, false);
  assert.equal(state.mailer_otp_exp, 3600);
  assert.equal(state.mailer_otp_length, 8);
  assert.equal(result.verified, true);
});

test('unchanged email templates do not write or duplicate the callback', async () => {
  const templates = await desiredTemplates();
  const state = { ...base, ...templates, uri_allow_list: `${base.uri_allow_list},${nativeRedirect}` };
  const methods = [];
  const result = await configureEmailOtp({ projectRef, accessToken, apply: true,
    fetchImpl: async (_, options) => { methods.push(options.method); return jsonResponse(state); }, log() {},
  });
  assert.deepEqual(methods, ['GET']);
  assert.equal(result.applied, false);
  assert.deepEqual(result.changes, []);
});

test('successful PATCH with no response body is verified by the subsequent GET', async () => {
  let state = { ...base };
  const result = await configureEmailOtp({ projectRef, accessToken, apply: true,
    fetchImpl: async (_, options) => {
      if (options.method === 'PATCH') {
        state = { ...state, ...JSON.parse(options.body) };
        return new Response(null, { status: 204 });
      }
      return jsonResponse(state);
    }, log() {},
  });
  assert.equal(result.verified, true);
});

test('concurrent managed-field changes abort before any write', async () => {
  const methods = [];
  await assert.rejects(configureEmailOtp({ projectRef, accessToken, apply: true,
    fetchImpl: async (_, options) => {
      methods.push(options.method);
      return jsonResponse(methods.length === 1 ? base : { ...base, uri_allow_list: 'https://new.example' });
    }, log() {},
  }), /changed during review/);
  assert.deepEqual(methods, ['GET', 'GET']);
});

test('verification detects unrelated sender changes without logging credentials', async () => {
  let state = { ...base };
  await assert.rejects(configureEmailOtp({ projectRef, accessToken, apply: true,
    fetchImpl: async (_, options) => {
      if (options.method === 'PATCH') state = {
        ...state, ...JSON.parse(options.body), smtp_sender_name: 'Unexpected sender',
      };
      return jsonResponse(state);
    }, log() {},
  }), /verification failed for fields: smtp_sender_name/);
});

test('missing token and invalid templates make no network requests', async () => {
  let calls = 0;
  const fetchImpl = async () => { calls++; throw new Error('Unexpected request'); };
  await assert.rejects(configureEmailOtp({ projectRef, fetchImpl }), /SUPABASE_ACCESS_TOKEN/);
  await assert.rejects(configureEmailOtp({ projectRef, accessToken, fetchImpl, templates: {} }), /both the code/);
  assert.equal(calls, 0);
});
