// SmartStay PWA Install Bridge (Windows / macOS / Android / iOS)
(function () {
  var deferredPrompt = null;
  var installed = false;

  function isStandaloneMode() {
    try {
      if (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) {
        return true;
      }
      if (window.navigator && window.navigator.standalone === true) {
        return true;
      }
    } catch (_) {}
    return installed;
  }

  function detectPlatform() {
    var ua = (navigator.userAgent || '').toLowerCase();
    var isIpadOs = navigator.platform === 'MacIntel' && (navigator.maxTouchPoints || 0) > 1;
    if (/iphone|ipad|ipod/.test(ua) || isIpadOs) return 'ios';
    if (/android/.test(ua)) return 'android';
    if (/win/.test(ua)) return 'windows';
    if (/mac/.test(ua)) return 'macos';
    if (/linux/.test(ua)) return 'linux';
    return 'other';
  }

  function detectSafari() {
    var ua = (navigator.userAgent || '').toLowerCase();
    return /safari/.test(ua) && !/chrome|crios|fxios|edgios|edg|opr|android/.test(ua);
  }

  window.addEventListener('beforeinstallprompt', function (e) {
    e.preventDefault();
    deferredPrompt = e;
    try {
      window.dispatchEvent(new CustomEvent('smartstay-pwa-ready'));
    } catch (_) {}
  });

  window.addEventListener('appinstalled', function () {
    installed = true;
    deferredPrompt = null;
    try {
      window.dispatchEvent(new CustomEvent('smartstay-pwa-installed'));
    } catch (_) {}
  });

  window.SmartStayPwaInstall = {
    getState: function () {
      return {
        canPrompt: Boolean(deferredPrompt),
        isStandalone: isStandaloneMode(),
        platform: detectPlatform(),
        isSafari: detectSafari()
      };
    },
    promptInstall: async function () {
      if (!deferredPrompt) return 'unavailable';
      try {
        deferredPrompt.prompt();
        var res = await deferredPrompt.userChoice;
        var outcome = res && res.outcome ? String(res.outcome) : 'dismissed';
        if (outcome === 'accepted') {
          installed = true;
        }
        deferredPrompt = null;
        return outcome;
      } catch (_) {
        return 'unavailable';
      }
    }
  };
})();
