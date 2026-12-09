import test from 'node:test';
import assert from 'node:assert/strict';
import { FALLBACK_VERSION, RELEASES_URL, selectRelease } from './release.js';

const asset = (name) => ({ name, browser_download_url: `https://example.com/${name}` });

test('prefers the Apple Silicon DMG and exposes Intel download options', () => {
  const result = selectRelease({
    tag_name: 'v0.7.0',
    assets: [asset('MicFlow-0.7.0-macOS-x86_64.dmg'), asset('MicFlow-0.7.0-macOS-arm64.dmg')],
  });
  assert.equal(result.version, 'v0.7.0');
  assert.match(result.downloadUrl, /arm64\.dmg$/);
  assert.equal(result.hasMultipleInstallers, true);
  assert.equal(result.hasIntelInstaller, true);
});

test('uses a single DMG regardless of architecture', () => {
  const result = selectRelease({ tag_name: 'v1.0.0', assets: [asset('MicFlow.dmg')] });
  assert.equal(result.downloadUrl, 'https://example.com/MicFlow.dmg');
  assert.equal(result.hasMultipleInstallers, false);
});

test('ignores non-DMG assets and DMGs without a download URL', () => {
  const result = selectRelease({
    assets: [asset('Source.zip'), { name: 'broken.dmg' }],
  });
  assert.equal(result.downloadUrl, RELEASES_URL);
  assert.equal(result.hasInstallers, false);
});

test('falls back safely for failed or incomplete API responses', () => {
  for (const response of [null, undefined, {}, { tag_name: '  ', assets: null }]) {
    const result = selectRelease(response);
    assert.equal(result.version, FALLBACK_VERSION);
    assert.equal(result.downloadUrl, RELEASES_URL);
    assert.equal(result.hasMultipleInstallers, false);
  }
});
