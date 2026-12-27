// SmartStay Web Admin & Portal — Multi-Platform App Download & PWA Installer Modal
(function () {
  if (window.SmartStayAppDownload) return;

  var LINKS = {
    webClient: 'https://smartstay-client-rp4w.onrender.com',
    releases: 'https://github.com/Hongocbao/SmartStay/releases/latest',
    androidApk: 'https://github.com/Hongocbao/SmartStay/releases/latest/download/SmartStay-Android.apk',
    windowsZip: 'https://github.com/Hongocbao/SmartStay/releases/latest/download/SmartStay-Windows.zip',
    iosIpa: 'https://github.com/Hongocbao/SmartStay/releases/latest/download/SmartStay-iOS-Unsigned.ipa'
  };

  var deferredPrompt = null;
  var installed = false;
  var modalRoot = null;

  function detectPlatform() {
    var ua = (navigator.userAgent || '').toLowerCase();
    var isIpadOs = navigator.platform === 'MacIntel' && (navigator.maxTouchPoints || 0) > 1;
    if (/iphone|ipad|ipod/.test(ua) || isIpadOs) return 'ios';
    if (/android/.test(ua)) return 'android';
    return 'desktop';
  }

  function isStandalone() {
    try {
      if (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) return true;
      if (window.navigator && window.navigator.standalone === true) return true;
    } catch (_) {}
    return installed;
  }

  window.addEventListener('beforeinstallprompt', function (e) {
    e.preventDefault();
    deferredPrompt = e;
    syncPromptButtons();
  });

  window.addEventListener('appinstalled', function () {
    installed = true;
    deferredPrompt = null;
    syncPromptButtons();
  });

  function ensureStyles() {
    if (document.getElementById('ssAppDownloadStyles')) return;
    var style = document.createElement('style');
    style.id = 'ssAppDownloadStyles';
    style.textContent = [
      '.ss-dl-backdrop{position:fixed;inset:0;z-index:10950;background:rgba(15,23,42,.58);backdrop-filter:blur(6px);display:flex;align-items:center;justify-content:center;padding:16px;font-family:"Be Vietnam Pro",system-ui,sans-serif;}',
      '.ss-dl-backdrop[hidden]{display:none!important;}',
      '.ss-dl-card{width:100%;max-width:540px;max-height:90vh;overflow:hidden;display:flex;flex-direction:column;border-radius:20px;background:#FFFFFF;color:#0F172A;border:1px solid #E2E8F0;box-shadow:0 24px 64px -16px rgba(15,23,42,.38);}',
      'body.ss-dark-mode .ss-dl-card,html.ss-login-dark .ss-dl-card{background:#1E293B;color:#F8FAFC;border-color:#334155;}',
      '.ss-dl-head{display:flex;align-items:center;gap:12px;padding:16px 18px 12px;border-bottom:1px solid rgba(148,163,184,.2);}',
      '.ss-dl-ic{width:42px;height:42px;border-radius:12px;background:#4F46E5;color:#FFF;display:grid;place-items:center;font-size:20px;flex:none;}',
      '.ss-dl-head h3{margin:0;font-size:16.5px;font-weight:800;line-height:1.25;}',
      '.ss-dl-head p{margin:2px 0 0;font-size:12px;color:#64748B;}',
      'body.ss-dark-mode .ss-dl-head p,html.ss-login-dark .ss-dl-head p{color:#94A3B8;}',
      '.ss-dl-close{margin-left:auto;width:38px;height:38px;border:none;border-radius:10px;background:transparent;color:inherit;cursor:pointer;display:grid;place-items:center;font-size:18px;}',
      '.ss-dl-close:hover{background:rgba(148,163,184,.16);}',
      '.ss-dl-tabs{display:grid;grid-template-columns:repeat(3,1fr);gap:4px;margin:12px 16px 6px;padding:4px;border-radius:12px;background:#F1F5F9;border:1px solid #E2E8F0;}',
      'body.ss-dark-mode .ss-dl-tabs,html.ss-login-dark .ss-dl-tabs{background:#0F172A;border-color:#334155;}',
      '.ss-dl-tab{border:none;border-radius:9px;min-height:38px;padding:6px 8px;background:transparent;color:inherit;font-size:12.5px;font-weight:700;cursor:pointer;display:inline-flex;align-items:center;justify-content:center;gap:6px;transition:background .15s,color .15s;}',
      '.ss-dl-tab.is-active{background:#4F46E5;color:#FFFFFF;}',
      '.ss-dl-body{padding:10px 18px 18px;overflow-y:auto;}',
      '.ss-dl-panel{display:none;}',
      '.ss-dl-panel.is-active{display:block;}',
      '.ss-dl-box{padding:14px;border-radius:14px;background:#F8FAFC;border:1px solid #E2E8F0;}',
      'body.ss-dark-mode .ss-dl-box,html.ss-login-dark .ss-dl-box{background:#0F172A;border-color:#334155;}',
      '.ss-dl-box h4{margin:0 0 6px;font-size:14px;font-weight:700;display:flex;align-items:center;gap:8px;}',
      '.ss-dl-box p{margin:0 0 12px;font-size:12.5px;line-height:1.5;color:#475569;}',
      'body.ss-dark-mode .ss-dl-box p,html.ss-login-dark .ss-dl-box p{color:#94A3B8;}',
      '.ss-dl-btn-primary{width:100%;min-height:44px;border:none;border-radius:12px;background:#4F46E5;color:#FFFFFF;font-size:13.5px;font-weight:700;cursor:pointer;display:inline-flex;align-items:center;justify-content:center;gap:8px;text-decoration:none;padding:10px 14px;}',
      '.ss-dl-btn-primary:hover{background:#4338CA;color:#FFFFFF;}',
      '.ss-dl-btn-outline{width:100%;min-height:42px;margin-top:8px;border:1px solid #CBD5E1;border-radius:12px;background:transparent;color:inherit;font-size:12.5px;font-weight:600;cursor:pointer;display:inline-flex;align-items:center;justify-content:center;gap:8px;text-decoration:none;padding:8px 12px;}',
      'body.ss-dark-mode .ss-dl-btn-outline,html.ss-login-dark .ss-dl-btn-outline{border-color:#475569;color:#E2E8F0;}',
      '.ss-dl-btn-outline:hover{background:rgba(79,70,229,.10);}',
      '.ss-dl-qr-wrap{display:flex;flex-direction:column;align-items:center;margin:0 auto 12px;padding:10px;width:fit-content;background:#FFFFFF;border-radius:14px;border:1px solid #E2E8F0;color:#0F172A;}',
      '.ss-dl-qr-wrap img{width:136px;height:136px;display:block;}',
      '.ss-dl-qr-wrap span{margin-top:4px;font-size:11px;font-weight:700;}',
      '.ss-dl-steps{list-style:none;margin:0 0 12px;padding:0;display:flex;flex-direction:column;gap:8px;}',
      '.ss-dl-steps li{display:flex;align-items:flex-start;gap:10px;font-size:12.5px;line-height:1.45;}',
      '.ss-dl-step-num{width:22px;height:22px;border-radius:50%;background:#4F46E5;color:#FFF;font-size:11.5px;font-weight:800;display:grid;place-items:center;flex:none;margin-top:1px;}',
      '.ss-dl-status{margin:8px 16px 0;padding:9px 12px;border-radius:10px;font-size:12px;font-weight:600;background:rgba(79,70,229,.12);color:#4F46E5;}',
      'body.ss-dark-mode .ss-dl-status,html.ss-login-dark .ss-dl-status{color:#A5B4FC;}',
      '.ss-dl-status[hidden]{display:none!important;}',
      '.ss-dl-note{margin:10px 0 0!important;font-size:11.5px!important;}'
    ].join('');
    document.head.appendChild(style);
  }

  function qrSrc(targetUrl) {
    return 'https://api.qrserver.com/v1/create-qr-code/?size=160x160&margin=6&data=' + encodeURIComponent(targetUrl);
  }

  function showStatus(msg) {
    if (!modalRoot) return;
    var el = modalRoot.querySelector('#ssDlStatus');
    if (!el) return;
    el.textContent = msg;
    el.hidden = !msg;
  }

  function syncPromptButtons() {
    if (!modalRoot) return;
    var desktopBtn = modalRoot.querySelector('#ssDlDesktopPwaBtn');
    if (desktopBtn) {
      if (isStandalone()) {
        desktopBtn.innerHTML = '<i class="bi bi-check-circle-fill"></i><span>Bạn đang dùng bản ứng dụng đã cài đặt</span>';
      } else if (deferredPrompt) {
        desktopBtn.innerHTML = '<i class="bi bi-download"></i><span>Cài đặt SmartStay lên máy tính ngay</span>';
      } else {
        desktopBtn.innerHTML = '<i class="bi bi-laptop"></i><span>Cài đặt ứng dụng (Chrome / Edge)</span>';
      }
    }
  }

  async function triggerInstall() {
    if (isStandalone()) {
      showStatus('Ứng dụng SmartStay đã được cài đặt trên thiết bị này.');
      return;
    }
    if (!deferredPrompt) {
      showStatus('Hãy nhấn biểu tượng Cài đặt (⊕) ở góc phải thanh địa chỉ trình duyệt Chrome hoặc Edge để cài SmartStay trong 1 chạm.');
      return;
    }
    try {
      deferredPrompt.prompt();
      var choice = await deferredPrompt.userChoice;
      if (choice && choice.outcome === 'accepted') {
        installed = true;
        showStatus('Đã cài đặt SmartStay thành công! Biểu tượng ứng dụng sẽ hiện ngoài màn hình.');
      } else {
        showStatus('Bạn đã hủy cài đặt. Bạn có thể bấm lại bất cứ lúc nào.');
      }
      deferredPrompt = null;
      syncPromptButtons();
    } catch (_) {
      showStatus('Không mở được hộp thoại tự động. Vui lòng dùng biểu tượng Cài đặt (⊕) trên thanh địa chỉ.');
    }
  }

  function buildModal() {
    if (modalRoot) return modalRoot;
    ensureStyles();

    var wrap = document.createElement('div');
    wrap.id = 'ssAppDownloadBackdrop';
    wrap.className = 'ss-dl-backdrop';
    wrap.hidden = true;
    wrap.setAttribute('role', 'dialog');
    wrap.setAttribute('aria-modal', 'true');
    wrap.setAttribute('aria-labelledby', 'ssDlTitle');

    wrap.innerHTML =
      '<div class="ss-dl-card">' +
        '<div class="ss-dl-head">' +
          '<span class="ss-dl-ic"><i class="bi bi-cloud-arrow-down-fill"></i></span>' +
          '<div>' +
            '<h3 id="ssDlTitle">Tải ứng dụng SmartStay</h3>' +
            '<p>Hỗ trợ Máy tính (Windows/macOS), Android &amp; iOS miễn phí</p>' +
          '</div>' +
          '<button type="button" class="ss-dl-close" id="ssDlCloseBtn" aria-label="Đóng"><i class="bi bi-x-lg"></i></button>' +
        '</div>' +
        '<div class="ss-dl-tabs" role="tablist">' +
          '<button type="button" class="ss-dl-tab" data-ss-tab="desktop"><i class="bi bi-laptop"></i><span>Máy tính</span></button>' +
          '<button type="button" class="ss-dl-tab" data-ss-tab="android"><i class="bi bi-android2"></i><span>Android</span></button>' +
          '<button type="button" class="ss-dl-tab" data-ss-tab="ios"><i class="bi bi-apple"></i><span>iOS</span></button>' +
        '</div>' +
        '<div id="ssDlStatus" class="ss-dl-status" hidden></div>' +
        '<div class="ss-dl-body">' +
          '<div class="ss-dl-panel" data-ss-panel="desktop">' +
            '<div class="ss-dl-box">' +
              '<h4><i class="bi bi-pc-display-horizontal" style="color:#4F46E5"></i><span>Cài đặt ứng dụng Desktop (Windows &amp; macOS)</span></h4>' +
              '<p>Tạo biểu tượng SmartStay ngoài Desktop / Start Menu / Dock, mở cửa sổ độc lập không thanh địa chỉ và tự động cập nhật bản mới.</p>' +
              '<button type="button" class="ss-dl-btn-primary" id="ssDlDesktopPwaBtn"><i class="bi bi-download"></i><span>Cài đặt ứng dụng (Chrome / Edge)</span></button>' +
              '<a class="ss-dl-btn-outline" href="' + LINKS.releases + '" target="_blank" rel="noopener noreferrer"><i class="bi bi-file-earmark-zip"></i><span>Xem gói Windows (.zip) trên GitHub Releases</span></a>' +
              '<p class="ss-dl-note">Mẹo nhanh: Trên Chrome/Edge, có thể bấm trực tiếp biểu tượng Cài đặt (⊕) ở góc phải thanh địa chỉ.</p>' +
            '</div>' +
          '</div>' +
          '<div class="ss-dl-panel" data-ss-panel="android">' +
            '<div class="ss-dl-box">' +
              '<h4><i class="bi bi-android2" style="color:#16A34A"></i><span>Ứng dụng Android chính thức (.APK)</span></h4>' +
              '<p>Tải trực tiếp tệp <b>SmartStay-Android.apk</b> (đã nối sẵn Render &amp; Supabase) hoặc quét mã QR bằng camera điện thoại Android.</p>' +
              '<div class="ss-dl-qr-wrap">' +
                '<img src="' + qrSrc(LINKS.androidApk) + '" alt="Mã QR tải SmartStay Android APK" onerror="this.parentElement.style.display=\'none\'" />' +
                '<span>Quét để tải SmartStay.apk</span>' +
              '</div>' +
              '<a class="ss-dl-btn-primary" href="' + LINKS.androidApk + '" target="_blank" rel="noopener noreferrer"><i class="bi bi-download"></i><span>Tải file SmartStay-Android.apk</span></a>' +
              '<button type="button" class="ss-dl-btn-outline" id="ssDlAndroidPwaBtn"><i class="bi bi-phone"></i><span>Hoặc cài nhanh Web App (không cần tải APK)</span></button>' +
              '<p class="ss-dl-note">Lưu ý: Nếu Android hỏi bảo mật khi mở file .apk, chọn "Cho phép cài đặt từ nguồn này" để tiếp tục.</p>' +
            '</div>' +
          '</div>' +
          '<div class="ss-dl-panel" data-ss-panel="ios">' +
            '<div class="ss-dl-box">' +
              '<h4><i class="bi bi-apple"></i><span>Cài lên iPhone / iPad — Miễn phí 100%</span></h4>' +
              '<p>Cài trực tiếp từ Safari thành ứng dụng toàn màn hình, không cần tài khoản Apple Developer ($99/năm) và không bao giờ hết hạn chứng chỉ.</p>' +
              '<ol class="ss-dl-steps">' +
                '<li><span class="ss-dl-step-num">1</span><span>Mở <b>smartstay-client-rp4w.onrender.com</b> bằng <b>Safari</b> (hoặc quét mã QR bên dưới bằng camera iPhone).</span></li>' +
                '<li><span class="ss-dl-step-num">2</span><span>Nhấn nút <b>Chia sẻ</b> (biểu tượng mũi tên lên ↑) ở thanh dưới cùng của Safari.</span></li>' +
                '<li><span class="ss-dl-step-num">3</span><span>Chọn <b>"Thêm vào Màn hình chính"</b> (Add to Home Screen) &rarr; nhấn <b>Thêm</b>.</span></li>' +
              '</ol>' +
              '<div class="ss-dl-qr-wrap">' +
                '<img src="' + qrSrc(LINKS.webClient) + '" alt="Mã QR mở SmartStay trên Safari iOS" onerror="this.parentElement.style.display=\'none\'" />' +
                '<span>Quét bằng iPhone để mở Safari</span>' +
              '</div>' +
              '<button type="button" class="ss-dl-btn-primary" id="ssDlCopyIosBtn"><i class="bi bi-clipboard-check"></i><span>Sao chép link mở trên Safari</span></button>' +
              '<a class="ss-dl-btn-outline" href="' + LINKS.releases + '" target="_blank" rel="noopener noreferrer"><i class="bi bi-box-arrow-up-right"></i><span>Tùy chọn nâng cao: Tải .IPA miễn phí (AltStore / Sideloadly)</span></a>' +
            '</div>' +
          '</div>' +
        '</div>' +
      '</div>';

    document.body.appendChild(wrap);
    modalRoot = wrap;

    wrap.addEventListener('click', function (e) {
      if (e.target === wrap) closeModal();
    });
    wrap.querySelector('#ssDlCloseBtn').addEventListener('click', closeModal);
    wrap.querySelectorAll('[data-ss-tab]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        selectTab(btn.getAttribute('data-ss-tab'));
      });
    });
    wrap.querySelector('#ssDlDesktopPwaBtn').addEventListener('click', triggerInstall);
    wrap.querySelector('#ssDlAndroidPwaBtn').addEventListener('click', triggerInstall);
    wrap.querySelector('#ssDlCopyIosBtn').addEventListener('click', function () {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(LINKS.webClient).then(function () {
          showStatus('Đã sao chép đường dẫn SmartStay! Hãy dán vào Safari trên iPhone/iPad.');
        }).catch(function () {
          showStatus('Link Safari: ' + LINKS.webClient);
        });
      } else {
        showStatus('Link Safari: ' + LINKS.webClient);
      }
    });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && modalRoot && !modalRoot.hidden) closeModal();
    });

    return wrap;
  }

  function selectTab(tabName) {
    if (!modalRoot) return;
    modalRoot.querySelectorAll('[data-ss-tab]').forEach(function (b) {
      b.classList.toggle('is-active', b.getAttribute('data-ss-tab') === tabName);
    });
    modalRoot.querySelectorAll('[data-ss-panel]').forEach(function (p) {
      p.classList.toggle('is-active', p.getAttribute('data-ss-panel') === tabName);
    });
  }

  function openModal(initialTab) {
    buildModal();
    showStatus('');
    syncPromptButtons();
    selectTab(initialTab || detectPlatform());
    modalRoot.hidden = false;
  }

  function closeModal() {
    if (modalRoot) modalRoot.hidden = true;
  }

  document.addEventListener('click', function (e) {
    var trigger = e.target.closest('[data-ss-open-download]');
    if (!trigger) return;
    e.preventDefault();
    openModal(trigger.getAttribute('data-ss-open-download') || '');
  });

  window.SmartStayAppDownload = {
    open: openModal,
    close: closeModal
  };
})();
