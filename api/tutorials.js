// Keep unlisted video links out of the public repository and anonymous responses.
const { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } = require('../config/hosted.json');

module.exports = async function tutorials(req, res) {
  res.setHeader('Cache-Control', 'private, no-store');
  res.setHeader('X-Robots-Tag', 'noindex, nofollow');
  if (req.method !== 'GET') return res.status(405).end();
  const authorization = req.headers.authorization || '';
  if (!/^Bearer [a-zA-Z0-9._-]{20,8192}$/.test(authorization)) return res.status(401).end();
  try {
    const user = await fetch(new URL('/auth/v1/user', SUPABASE_URL), {
      headers: { apikey: SUPABASE_PUBLISHABLE_KEY, authorization },
      signal: AbortSignal.timeout(6000), redirect: 'error',
    });
    if (!user.ok) return res.status(user.status === 401 || user.status === 403 ? 401 : 503).end();
    const profile = await user.json();
    if (!profile.id || profile.is_anonymous) return res.status(403).end();
    // A restricted catalog login is authenticated but has no company workspace.
    const membership = await fetch(new URL('/rest/v1/rpc/workspace_snapshot', SUPABASE_URL), {
      method: 'POST',
      headers: { apikey: SUPABASE_PUBLISHABLE_KEY, authorization, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_preferred: null, p_claim: false }),
      signal: AbortSignal.timeout(6000), redirect: 'error',
    });
    if (!membership.ok) return res.status(503).end();
    const member = JSON.parse((await membership.text()) || 'null')?.member;
    let manager = false;
    if (!member?.id) {
      const entry = await fetch(new URL('/rest/v1/rpc/catalog_entry', SUPABASE_URL), {
        method: 'POST',
        headers: { apikey: SUPABASE_PUBLISHABLE_KEY, authorization, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_action: 'context' }),
        signal: AbortSignal.timeout(6000), redirect: 'error',
      });
      if (!entry.ok) return res.status(503).end();
      const context = JSON.parse((await entry.text()) || 'null');
      if (context?.active !== true) return res.status(403).end();
      manager = context.manager === true;
    }
    const items = JSON.parse(process.env.AGRO_TUTORIALS || 'null');
    if (!Array.isArray(items)) return res.status(503).end();
    const allowed = manager
      ? ['manager-item','manager-asset','manager-quantity','manager-edit','manager-print','manager-csv','manager-cost','manager-specs','manager-pages','manager-cleanup']
      : ['entry-item','entry-asset','entry-labels','entry-register','entry-serial'];
    const visible = member?.id ? items.filter(({slug}) => !slug?.startsWith("entry-")) : items.filter(({slug}) => allowed.includes(slug));
    return res.status(200).json(visible);
  } catch {
    return res.status(503).end();
  }
};
