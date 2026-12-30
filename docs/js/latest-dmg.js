/* Point download links at the latest GitHub release DMG.
   The HTML href stays on /releases/latest so a failed lookup still opens that page. */
(function () {
  var API = 'https://api.github.com/repos/leechsoftware/driftcast/releases/latest';
  var LATEST_RELEASE = /^\/leechsoftware\/driftcast\/releases\/latest$/i;
  var DMG_PATH = /^\/leechsoftware\/driftcast\/releases\/download\/[^/]+\/[^/]+\.dmg$/i;

  function hostName(hostname) {
    return String(hostname || '').toLowerCase().replace(/^www\./, '').replace(/\.$/, '');
  }

  function isLatestReleaseLink(anchor) {
    if (!anchor || !anchor.getAttribute('href')) return false;
    var url;
    try {
      url = new URL(anchor.getAttribute('href'), window.location.href);
    } catch (error) {
      return false;
    }
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return false;
    var path = url.pathname.replace(/\/+$/, '');
    return hostName(url.hostname) === 'github.com' && LATEST_RELEASE.test(path);
  }

  function dmgUrlFromRelease(release) {
    if (!release || release.draft || release.prerelease) return null;
    var assets = release.assets;
    if (!assets || !assets.length) return null;

    var found = null;
    for (var i = 0; i < assets.length; i++) {
      var asset = assets[i] || {};
      var name = String(asset.name || '');
      if (!/\.dmg$/i.test(name)) continue;
      var href = asset.browser_download_url;
      if (!href) return null;
      var parsed;
      try {
        parsed = new URL(href);
      } catch (error) {
        return null;
      }
      if (parsed.protocol !== 'https:') return null;
      if (hostName(parsed.hostname) !== 'github.com') return null;
      if (!DMG_PATH.test(parsed.pathname)) return null;
      var fileName = parsed.pathname.split('/').pop() || '';
      try {
        fileName = decodeURIComponent(fileName);
      } catch (error) {
        return null;
      }
      if (fileName !== name) return null;
      if (found) return null;
      found = parsed.href;
    }
    return found;
  }

  function rewriteLinks(dmgUrl) {
    var links = document.querySelectorAll('a[href]');
    for (var i = 0; i < links.length; i++) {
      if (isLatestReleaseLink(links[i])) links[i].href = dmgUrl;
    }
  }

  function applyWhenReady(dmgUrl) {
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', function () {
        rewriteLinks(dmgUrl);
      });
    } else {
      rewriteLinks(dmgUrl);
    }
  }

  if (!window.fetch || !window.URL) return;

  fetch(API, { cache: 'no-store' })
    .then(function (response) {
      if (!response.ok) throw new Error('latest release lookup failed');
      return response.json();
    })
    .then(function (release) {
      var dmgUrl = dmgUrlFromRelease(release);
      if (dmgUrl) applyWhenReady(dmgUrl);
    })
    .catch(function () {
      // Leave the original /releases/latest links in place.
    });
})();
