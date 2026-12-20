(() => {
  const current = document.querySelector('meta[name="agronova-release"]')?.content;
  if (!/^[0-9a-f]{40}$/.test(current)) return;

  let lastCheck = 0;
  let found = false;
  async function check() {
    if (document.hidden || found || Date.now() - lastCheck < 60_000) return;
    lastCheck = Date.now();
    try {
      const response = await fetch(new URL('release.json', document.baseURI), { cache: 'no-store' });
      if (!response.ok) return;
      const { revision } = await response.json();
      if (found || !/^[0-9a-f]{40}$/.test(revision) || revision === current) return;
      found = true;
      const notice = document.createElement('aside');
      notice.id = 'agronova-update';
      notice.dir = 'rtl';
      notice.setAttribute('aria-live', 'polite');
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = 'تحديث متاح · إعادة تحميل';
      button.addEventListener('click', () => location.reload());
      notice.append(button);
      document.body.append(notice);
    } catch {
      // Keep the current session usable while offline.
    }
  }
  document.addEventListener('visibilitychange', check);
  window.addEventListener('online', check);
  setInterval(check, 300_000);
})();
