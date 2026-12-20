import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { installer, formatRelease } from '../../web/download/windows.mjs';

const release = {
  tag_name: 'windows-setup-2-1',
  published_at: '2026-12-20T00:23:42Z',
  assets: [
    { name: 'AgroNovaSetup.exe.sha256', state: 'uploaded', size: 84 },
    { name: 'AgroNovaSetup.exe', state: 'uploaded', size: 127122 },
  ],
};

test('the public Windows paths open HTML and the fallback matches its pinned setup', () => {
  const config = JSON.parse(readFileSync(new URL('../../vercel.json', import.meta.url)));
  const html = readFileSync(new URL('../../web/download/windows.html', import.meta.url), 'utf8');
  for (const source of ['/download/windows', '/download/windows/']) {
    assert.equal(config.rewrites.find(rule => rule.source === source)?.destination, '/download/windows.html');
    assert.ok(!config.redirects?.some(rule => rule.source === source));
  }
  const setup = installer(release);
  assert.ok(html.includes('id="download" href="' + setup.url + '"'));
  assert.ok(html.includes('dir="ltr">' + setup.version + '</bdi>'));
  assert.ok(html.includes('data-bytes="' + setup.bytes + '">' + formatRelease(setup, 'ar').size));
  assert.ok(html.includes('datetime="' + setup.date + '">' + formatRelease(setup, 'ar').date));
});

test('setup version uses the build number, download includes the attempt and the official asset', () => {
  const setup = installer({
    ...release, tag_name: 'windows-setup-31-4',
    assets: [{ ...release.assets[1], browser_download_url: 'https://example.org/untrusted.exe' }],
  });
  assert.equal(setup.version, '1.0.31');
  assert.equal(setup.url, 'https://github.com/MohhammedNasr/agro-sys-v2/releases/download/windows-setup-31-4/AgroNovaSetup.exe');
  assert.deepEqual(formatRelease(setup, 'en'), { size: '127 KB', date: '20 Dec 2026' });
  assert.deepEqual(formatRelease(setup, 'ar'), { size: '127 كيلوبايت', date: '20 ديسمبر 2026' });
});

test('unrelated releases, previews, corrupt metadata and partial uploads cannot replace setup', () => {
  for (const invalid of [
    { tag_name: 'v1.0.3' }, { tag_name: 'windows-setup-2-1/other' }, { prerelease: true },
    { draft: true }, { published_at: 'invalid' }, { assets: [release.assets[0]] },
    { assets: [{ ...release.assets[1], size: 0 }] },
    { assets: [{ ...release.assets[1], state: 'new' }] },
  ]) {
    assert.equal(installer({ ...release, ...invalid }), null);
  }
  assert.equal(installer(null), null);
});
