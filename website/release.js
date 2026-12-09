export const RELEASES_URL = 'https://github.com/Lucas-learner/MicFlow/releases/latest';
export const RELEASE_API_URL = 'https://api.github.com/repos/Lucas-learner/MicFlow/releases/latest';
export const FALLBACK_VERSION = 'v0.6.1';

export function selectRelease(release) {
  const version = typeof release?.tag_name === 'string' && release.tag_name.trim()
    ? release.tag_name.trim()
    : FALLBACK_VERSION;
  const assets = Array.isArray(release?.assets) ? release.assets : [];
  const installers = assets.filter((asset) =>
    typeof asset?.name === 'string'
    && asset.name.toLowerCase().endsWith('.dmg')
    && typeof asset?.browser_download_url === 'string'
    && asset.browser_download_url,
  );
  const appleSilicon = installers.find((asset) => /arm64|aarch64/i.test(asset.name));
  const selected = appleSilicon ?? installers[0];

  return {
    version,
    downloadUrl: selected?.browser_download_url ?? RELEASES_URL,
    hasInstallers: installers.length > 0,
    hasMultipleInstallers: installers.length > 1,
    hasIntelInstaller: installers.some((asset) => /x86_64|x64|intel/i.test(asset.name)),
  };
}
