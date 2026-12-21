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
    if (!(await membership.json())?.member?.id) return res.status(403).end();
    const items = JSON.parse(process.env.AGRO_TUTORIALS || 'null');
    if (!Array.isArray(items)) return res.status(503).end();
    return res.status(200).json(items);
  } catch {
    return res.status(503).end();
  }
};
