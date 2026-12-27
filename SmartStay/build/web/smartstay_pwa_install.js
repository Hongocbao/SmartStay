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

  // iOS Standalone PWA touch & viewport recovery guard:
  // 1) Attach passive touchstart listeners before Flutter boots so iOS WebKit WebClip
  //    immediately activates pointer/touch event dispatch (Flutter #70858).
  // 2) Reset viewport scroll/resize after soft-keyboard dismissal or app-switcher resume
  //    so iOS Standalone never leaves an invisible dead zone blocking taps.
  if (detectPlatform() === 'ios') {
    var noopTouch = function () {};
    try {
      document.addEventListener('touchstart', noopTouch, { passive: true });
      window.addEventListener('touchstart', noopTouch, { passive: true });
    } catch (_) {
      document.addEventListener('touchstart', noopTouch);
      window.addEventListener('touchstart', noopTouch);
    }

    var recoverIosViewport = function () {
      window.setTimeout(function () {
        try {
          if (window.scrollX !== 0 || window.scrollY !== 0) {
            window.scrollTo(0, 0);
          }
          window.dispatchEvent(new Event('resize'));
        } catch (_) {}
      }, 80);
    };

    window.addEventListener('focusout', recoverIosViewport, true);
    window.addEventListener('pageshow', recoverIosViewport);
    window.addEventListener('orientationchange', recoverIosViewport);
    document.addEventListener('visibilitychange', function () {
      if (!document.hidden) {
        recoverIosViewport();
      }
    });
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
