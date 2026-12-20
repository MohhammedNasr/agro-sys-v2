const repo = 'MohhammedNasr/agro-sys-v2';
const file = 'AgroNovaSetup.exe';

// Match setup.nsi's DisplayVersion and the Windows installer workflow tag.
// Derive the destination from the trusted repo, never from a response URL.
export function installer(release) {
  const match = /^windows-setup-([1-9]\d*)-([1-9]\d*)$/.exec(release?.tag_name);
  const asset = Array.isArray(release?.assets)
    && release.assets.find(item => item?.name === file && item.state === 'uploaded');
  if (!match || release.draft || release.prerelease || !asset ||
      !Number.isSafeInteger(asset.size) || asset.size <= 0 ||
      typeof release.published_at !== 'string' || !Number.isFinite(Date.parse(release.published_at))) {
    return null;
  }
  return {
    version: '1.0.' + match[1],
    bytes: asset.size,
    date: new Date(release.published_at).toISOString().slice(0, 10),
    url: 'https://github.com/' + repo + '/releases/download/' + match[0] + '/' + file,
  };
}

export function formatRelease(setup, language) {
  const locale = language === 'en' ? 'en-GB' : 'ar-EG-u-nu-latn';
  const size = new Intl.NumberFormat(locale, { maximumFractionDigits: 1 });
  const date = new Intl.DateTimeFormat(locale, {
    timeZone: 'UTC', day: 'numeric', month: language === 'en' ? 'short' : 'long', year: 'numeric',
  });
  return {
    size: setup.bytes < 1e6
      ? Math.max(1, Math.round(setup.bytes / 1000)) + (language === 'en' ? ' KB' : ' كيلوبايت')
      : size.format(setup.bytes / 1e6) + (language === 'en' ? ' MB' : ' ميجابايت'),
    date: date.format(new Date(setup.date + 'T00:00:00Z')),
  };
}

async function init() {
  const root = document.documentElement;
  const language = document.querySelector('#language');
  const download = document.querySelector('#download');
  const version = document.querySelector('#version');
  const size = document.querySelector('#size');
  const date = document.querySelector('time');
  const page = new URL(location.href);
  let setup = {
    url: download.href,
    version: version.textContent,
    bytes: Number(size.dataset.bytes),
    date: date.dateTime,
  };

  function render(lang) {
    root.lang = lang;
    root.dir = lang === 'en' ? 'ltr' : 'rtl';
    document.title = lang === 'en' ? 'Install AgroNova on Windows' : 'تنزيل AgroNova لنظام Windows';
    const labels = formatRelease(setup, lang);
    download.href = setup.url;
    version.textContent = setup.version;
    size.textContent = labels.size;
    date.dateTime = setup.date;
    date.textContent = labels.date;
  }

  render(page.searchParams.get('lang') === 'en' ? 'en' : 'ar');
  language.hidden = false;
  language.addEventListener('click', () => {
    const next = root.lang === 'ar' ? 'en' : 'ar';
    render(next);
    page.searchParams.set('lang', next);
    history.replaceState(null, '', page);
  });

  try {
    const response = await fetch('https://api.github.com/repos/' + repo + '/releases/latest', {
      credentials: 'omit', referrerPolicy: 'no-referrer', signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) return;
    const published = installer(await response.json());
    if (published && published.date >= setup.date && published.url !== setup.url) {
      setup = published;
      render(root.lang);
    }
  } catch {
    // Offline, blocked or rate limited. Keep the bundled link and its matching details.
  }
}

if (typeof document !== 'undefined') init();
