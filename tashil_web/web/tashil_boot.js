// Loaded from index.html as an external file so the Content-Security-Policy
// (firebase.json) can forbid inline scripts (TDS-31).
// Deploy freshness without wiping caches on every load:
//  1. index.html, flutter_bootstrap.js and version.json are served `max-age=0, must-revalidate`
//     with a short CDN `s-maxage` (firebase.json), so the browser revalidates them on every visit
//     (the edge answers 304) and a new build is picked up immediately. The build copies the
//     dart2js bundle to a content-hashed main.<hash>.dart.js that flutter_bootstrap.js loads and
//     that is cached `immutable` for a year (TDS-38); canvaskit, fonts and icons stay cached.
//  2. Safety net: compare the version stamped into this page with the live version.json and
//     reload once if they differ (page served by a stale intermediary or an old tab).
//  3. One-time cleanup of service workers / Flutter caches left by older builds. It only acts
//     when a worker is actually registered, so normal visits do no cache work.
(function () {
  // TDS-33: unify data.sw-point.com onto canonical www.data.sw-point.com before
  // Flutter boots so sessionStorage/localStorage are never split across two origins.
  // Pair with a Firebase Hosting Custom Domain 301 redirect in the Firebase Console.
  if (window.location && window.location.hostname === 'data.sw-point.com') {
    var target = 'https://www.data.sw-point.com' +
      (window.location.pathname || '/') +
      (window.location.search || '') +
      (window.location.hash || '');
    window.location.replace(target);
    return;
  }

  var baked = document.documentElement.getAttribute('data-app-version') || '';
  // The build stamps a number into data-app-version; anything else (placeholder, dev) disables the check.
  // Do not spell the placeholder here: the postprocess step replaces every occurrence in this file.
  if (!/^\d+$/.test(baked)) baked = '';
  var onceKey = 'tashil_reload_' + (baked || 'unknown');
  var legacyKey = 'tashil_legacy_sw_cleanup';

  function clearWorkersAndCaches() {
    var tasks = [];
    if (window.caches) {
      tasks.push(caches.keys().then(function (keys) {
        return Promise.all(keys.map(function (k) { return caches.delete(k); }));
      }));
    }
    if ('serviceWorker' in navigator) {
      tasks.push(navigator.serviceWorker.getRegistrations().then(function (regs) {
        return Promise.all(regs.map(function (r) { return r.unregister(); }));
      }));
    }
    return Promise.all(tasks);
  }

  function reloadOnce(flagKey, version) {
    if (sessionStorage.getItem(flagKey)) return;
    sessionStorage.setItem(flagKey, '1');
    var url = new URL(window.location.href);
    if (version) url.searchParams.set('v', version);
    window.location.replace(url.toString());
  }

  function removeLegacyWorkers() {
    if (!('serviceWorker' in navigator)) return Promise.resolve(false);
    return navigator.serviceWorker.getRegistrations().then(function (regs) {
      if (!regs.length) return false;
      return clearWorkersAndCaches().then(function () { return true; });
    });
  }

  function checkVersion() {
    return fetch('version.json', { cache: 'no-cache', credentials: 'same-origin' })
      .then(function (res) { return res.ok ? res.json() : null; })
      .then(function (info) {
        if (!info) return;
        var live = String(info.app_version || '');
        if (!live || !baked || live === baked) return;
        return clearWorkersAndCaches().then(function () { reloadOnce(onceKey, live); });
      });
  }

  removeLegacyWorkers()
    .then(function (removed) {
      if (removed) {
        reloadOnce(legacyKey, baked);
        return;
      }
      return checkVersion();
    })
    .catch(function () {});
})();
