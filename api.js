// Talks to the competition server in Supabase. Throws an Error whose .code names the problem.
import { SUPABASE_URL, SUPABASE_KEY } from './config.js';
const url = SUPABASE_URL.trim().replace(/\/+$/, '').replace(/\/rest\/v1$/, ''), key = SUPABASE_KEY.trim();
const oops = code => Object.assign(new Error(code), { code });
function secret(k) {
  if (k.startsWith('sb_secret_')) return true;
  try { return JSON.parse(atob(k.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).role === 'service_role'; } catch { return false; }
}
export async function call(action, body, token) {
  if (/XXXXXXXX/.test(url) || !/^https?:\/\//.test(url) || !key || key.startsWith('PASTE')) throw oops('no_store');
  if (secret(key)) throw oops('secret_key');
  let r, j;
  try {
    r = await fetch(url + '/rest/v1/rpc/khaki_api', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: key, ...(key.startsWith('eyJ') ? { Authorization: 'Bearer ' + key } : {}) },
      body: JSON.stringify({ action, body: body || {}, token: token || null }),
    });
    j = await r.json();
  } catch { throw oops('offline'); }
  if (!r.ok) throw oops(r.status === 404 ? 'no_sql' : r.status === 401 ? 'bad_key' : 'server');
  if (j && j.error) throw oops(j.error);
  return j;
}
