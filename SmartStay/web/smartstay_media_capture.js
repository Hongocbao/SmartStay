(function (global) {
  'use strict';

  function recordVideoWithOverlay() {
    return new Promise(async function (resolve) {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia || typeof MediaRecorder === 'undefined') {
        resolve(null);
        return;
      }

      var stream = null;
      try {
        try {
          stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: true });
        } catch (_) {
          stream = await navigator.mediaDevices.getUserMedia({ video: true, audio: true });
        }
      } catch (_) {
        resolve(null);
        return;
      }

      var backdrop = document.createElement('div');
      backdrop.style.cssText = 'position:fixed;inset:0;z-index:99999;background:rgba(15,23,42,0.85);backdrop-filter:blur(6px);display:flex;align-items:center;justify-content:center;padding:16px;font-family:system-ui,-apple-system,sans-serif;';

      var card = document.createElement('div');
      card.style.cssText = 'width:100%;max-width:560px;background:#0F172A;border:1px solid #334155;border-radius:20px;overflow:hidden;color:#F8FAFC;box-shadow:0 24px 60px rgba(0,0,0,0.6);';

      var header = document.createElement('div');
      header.style.cssText = 'padding:14px 18px;background:linear-gradient(135deg,#1E1B4B,#4F46E5);display:flex;align-items:center;justify-content:space-between;';
      header.innerHTML = '<div style="font-weight:700;font-size:15px;">🎥 Quay Video Tour Phòng (Có âm thanh)</div><div id="ssCamTimer" style="font-size:12px;font-weight:700;background:rgba(0,0,0,0.35);padding:4px 10px;border-radius:99px;">00:00 • Sẵn sàng</div>';

      var vidWrap = document.createElement('div');
      vidWrap.style.cssText = 'background:#020617;position:relative;';
      var video = document.createElement('video');
      video.autoplay = true;
      video.muted = true;
      video.playsInline = true;
      video.style.cssText = 'width:100%;max-height:360px;object-fit:cover;display:block;';
      video.srcObject = stream;
      vidWrap.appendChild(video);

      var footer = document.createElement('div');
      footer.style.cssText = 'padding:14px 18px;display:flex;flex-wrap:wrap;gap:10px;justify-content:flex-end;border-top:1px solid #1E293B;';

      var btnCancel = document.createElement('button');
      btnCancel.textContent = 'Hủy';
      btnCancel.style.cssText = 'min-height:44px;padding:0 16px;border-radius:10px;border:1px solid #475569;background:transparent;color:#E2E8F0;font-weight:600;cursor:pointer;';

      var btnStart = document.createElement('button');
      btnStart.textContent = '● Bắt đầu quay';
      btnStart.style.cssText = 'min-height:44px;padding:0 18px;border-radius:10px;border:none;background:#EF4444;color:#fff;font-weight:700;cursor:pointer;';

      var btnStop = document.createElement('button');
      btnStop.textContent = '■ Dừng & Dùng Video này';
      btnStop.style.cssText = 'display:none;min-height:44px;padding:0 18px;border-radius:10px;border:none;background:#10B981;color:#fff;font-weight:700;cursor:pointer;';

      footer.appendChild(btnCancel);
      footer.appendChild(btnStart);
      footer.appendChild(btnStop);

      card.appendChild(header);
      card.appendChild(vidWrap);
      card.appendChild(footer);
      backdrop.appendChild(card);
      document.body.appendChild(backdrop);

      var timerEl = header.querySelector('#ssCamTimer');
      var recorder = null;
      var chunks = [];
      var timerId = null;
      var seconds = 0;

      function cleanup() {
        if (timerId) { clearInterval(timerId); timerId = null; }
        if (stream) {
          stream.getTracks().forEach(function (t) { t.stop(); });
          stream = null;
        }
        if (backdrop.parentNode) backdrop.parentNode.removeChild(backdrop);
      }

      btnCancel.addEventListener('click', function () {
        if (recorder && recorder.state !== 'inactive') {
          try { recorder.stop(); } catch (_) {}
        }
        cleanup();
        resolve(null);
      });

      btnStart.addEventListener('click', function () {
        chunks = [];
        var mime = 'video/webm';
        if (MediaRecorder.isTypeSupported('video/mp4')) mime = 'video/mp4';
        else if (MediaRecorder.isTypeSupported('video/webm;codecs=vp8,opus')) mime = 'video/webm;codecs=vp8,opus';

        recorder = new MediaRecorder(stream, { mimeType: mime });
        recorder.ondataavailable = function (e) {
          if (e.data && e.data.size > 0) chunks.push(e.data);
        };
        recorder.start(400);

        seconds = 0;
        timerEl.textContent = '00:00 • Đang quay...';
        timerId = setInterval(function () {
          seconds++;
          var mm = String(Math.floor(seconds / 60)).padStart(2, '0');
          var ss = String(seconds % 60).padStart(2, '0');
          timerEl.textContent = mm + ':' + ss + ' • Đang quay...';
        }, 1000);

        btnStart.style.display = 'none';
        btnStop.style.display = 'inline-block';
      });

      btnStop.addEventListener('click', function () {
        if (!recorder) { cleanup(); resolve(null); return; }
        btnStop.disabled = true;
        btnStop.textContent = 'Đang xử lý...';
        recorder.onstop = function () {
          var finalMime = recorder.mimeType || 'video/webm';
          var blob = new Blob(chunks, { type: finalMime });
          var ext = finalMime.indexOf('mp4') !== -1 ? 'mp4' : 'webm';
          var fileName = 'video_tour_' + Date.now() + '.' + ext;
          var objectUrl = URL.createObjectURL(blob);

          var reader = new FileReader();
          reader.onloadend = function () {
            var resStr = typeof reader.result === 'string' ? reader.result : '';
            var b64 = resStr.indexOf(';base64,') !== -1 ? resStr.split(';base64,')[1] : '';
            cleanup();
            resolve({
              fileName: fileName,
              mimeType: finalMime,
              dataUrl: objectUrl,
              base64: b64
            });
          };
          reader.onerror = function () {
            cleanup();
            resolve({ fileName: fileName, mimeType: finalMime, dataUrl: objectUrl, base64: '' });
          };
          reader.readAsDataURL(blob);
        };
        recorder.stop();
      });
    });
  }

  global.SmartStayMediaCapture = {
    recordVideoWithOverlay: recordVideoWithOverlay
  };
})(window);
