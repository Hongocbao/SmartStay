/* ============================================================================
   SmartStay × Lucian UX/UI Runtime (u471, u046, u435, u416, u008)
   Thuần Vanilla JS, 0 dependency ngoài, RBAC-safe (chỉ hiển thị trang hiện có
   trên Sidebar của đúng vai trò đăng nhập).
   ============================================================================ */
(function () {
    'use strict';

    var prefersReduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    /* ------------------------------------------------------------------------
       1. u435: Deck-Stacking Toast Notification System (window.ssToast)
       ------------------------------------------------------------------------ */
    var toastRegion = null;
    var toasts = [];
    var toastOpen = false;
    var toastPaused = false;
    var TOAST_H = 56;
    var TOAST_GAP = 8;
    var TOAST_MAX = 3;

    function ensureToastRegion() {
        if (toastRegion && toastRegion.isConnected) return toastRegion;
        toastRegion = document.getElementById('ssToastRegion');
        if (!toastRegion) {
            toastRegion = document.createElement('section');
            toastRegion.id = 'ssToastRegion';
            toastRegion.className = 'ss-u435-region';
            toastRegion.setAttribute('aria-label', 'Thông báo hệ thống');
            toastRegion.setAttribute('aria-live', 'polite');
            document.body.appendChild(toastRegion);
        }
        if (!toastRegion._ssBound) {
            toastRegion._ssBound = true;
            var leaveT = 0;
            function setOpen(v) {
                if (toastOpen === v) return;
                toastOpen = v;
                toastPaused = v;
                toastRegion.classList.toggle('is-paused', v);
                toasts.forEach(function (t) {
                    if (t.gone) return;
                    if (v) {
                        clearTimeout(t.tm);
                        t.left = Math.max(600, t.left - (Date.now() - t.t0));
                    } else {
                        scheduleToast(t);
                    }
                });
                layoutToasts();
            }
            toastRegion.addEventListener('pointerenter', function () {
                clearTimeout(leaveT);
                setOpen(true);
            });
            toastRegion.addEventListener('pointerleave', function () {
                clearTimeout(leaveT);
                leaveT = setTimeout(function () {
                    if (!toastRegion.contains(document.activeElement)) setOpen(false);
                }, 140);
            });
            toastRegion.addEventListener('focusin', function () { setOpen(true); });
            toastRegion.addEventListener('focusout', function (e) {
                if (!toastRegion.contains(e.relatedTarget)) setOpen(false);
            });
            toastRegion.addEventListener('keydown', function (e) {
                if (e.key !== 'Escape') return;
                var el = e.target.closest('.ss-u435-t');
                var t = toasts.filter(function (x) { return x.el === el; })[0];
                if (t && !t.gone) {
                    e.preventDefault();
                    dismissToast(t);
                }
            });
        }
        return toastRegion;
    }

    function layoutToasts() {
        if (!toastRegion) return;
        var live = toasts.filter(function (t) { return !t.gone; });
        var n = live.length;
        live.forEach(function (t, k) {
            var i = n - 1 - k;
            var y = toastOpen ? -i * (TOAST_H + TOAST_GAP) : -i * 10;
            var s = toastOpen ? 1 : 1 - i * 0.05;
            t.el.style.setProperty('--y', y + 'px');
            t.el.style.setProperty('--s', s.toFixed(3));
            t.el.style.setProperty('--o', i < TOAST_MAX ? '1' : '0');
            t.el.style.zIndex = String(20 - i);
            t.el.classList.toggle('is-back', !toastOpen && i > 0);
        });
        toastRegion.style.height = (toastOpen && n > 1 ? n * TOAST_H + (n - 1) * TOAST_GAP : TOAST_H + 18) + 'px';
    }

    function scheduleToast(t) {
        clearTimeout(t.tm);
        t.t0 = Date.now();
        if (!toastPaused) {
            t.tm = setTimeout(function () { dismissToast(t); }, t.left);
        }
    }

    function dismissToast(t, dir, quiet) {
        if (!t || t.gone) return;
        t.gone = true;
        clearTimeout(t.tm);
        var el = t.el;
        el.style.pointerEvents = 'none';
        var done = function () {
            el.remove();
            var idx = toasts.indexOf(t);
            if (idx >= 0) toasts.splice(idx, 1);
            layoutToasts();
        };
        layoutToasts();
        if (prefersReduced || !el.animate) {
            done();
            return;
        }
        var y = el.style.getPropertyValue('--y') || '0px';
        var s = el.style.getPropertyValue('--s') || '1';
        if (dir) {
            el.animate(
                [
                    { transform: 'translate3d(' + (t.dx || 0) + 'px,' + y + ',0) scale(' + s + ')', opacity: 1 },
                    { transform: 'translate3d(' + (dir * 340) + 'px,' + y + ',0) scale(' + s + ')', opacity: 0 }
                ],
                { duration: 220, easing: 'cubic-bezier(.2,.7,.3,1)', fill: 'forwards' }
            ).onfinish = done;
        } else {
            el.animate(
                [
                    { opacity: quiet ? 0 : 1 },
                    { transform: 'translate3d(0,calc(' + y + ' + 14px),0) scale(' + (Number(s) * 0.95) + ')', opacity: 0 }
                ],
                { duration: 220, easing: 'cubic-bezier(.4,0,.6,1)', fill: 'forwards' }
            ).onfinish = done;
        }
    }

    function bindToastSwipe(t) {
        var el = t.el;
        var down = false;
        var x0 = 0;
        el.addEventListener('pointerdown', function (e) {
            if (e.button !== 0 || e.target.closest('button') || t.gone) return;
            down = true;
            x0 = e.clientX;
            t.dx = 0;
            el.classList.add('is-drag');
            try { el.setPointerCapture(e.pointerId); } catch (_) { }
        });
        el.addEventListener('pointermove', function (e) {
            if (!down) return;
            t.dx = e.clientX - x0;
            el.style.setProperty('--x', t.dx.toFixed(1) + 'px');
            el.style.opacity = String(Math.max(0.35, 1 - Math.abs(t.dx) / 280));
        });
        function finishSwipe() {
            if (!down) return;
            down = false;
            el.style.opacity = '';
            if (Math.abs(t.dx) > 80) {
                dismissToast(t, t.dx > 0 ? 1 : -1);
                return;
            }
            el.classList.remove('is-drag');
            el.style.setProperty('--x', '0px');
            t.dx = 0;
        }
        el.addEventListener('pointerup', finishSwipe);
        el.addEventListener('pointercancel', finishSwipe);
    }

    function iconSvgForTone(tone) {
        if (tone === 'error') return '<svg viewBox="0 0 24 24"><path d="M12 7v6"/><path d="M12 17h.01"/></svg>';
        if (tone === 'warning') return '<svg viewBox="0 0 24 24"><path d="M12 8v5"/><path d="M12 16.5h.01"/></svg>';
        if (tone === 'info') return '<svg viewBox="0 0 24 24"><path d="M12 11v6"/><path d="M12 7h.01"/></svg>';
        return '<svg viewBox="0 0 24 24"><path class="ss-draw" d="m6 12.5 4 4 8-9"/></svg>';
    }

    window.ssToast = function (message, toneOrOpts) {
        if (!message) return;
        var rg = ensureToastRegion();
        var opts = typeof toneOrOpts === 'string'
            ? { tone: toneOrOpts }
            : (toneOrOpts || {});
        var tone = opts.tone || 'success';
        var duration = Math.max(1800, Number(opts.duration) || (tone === 'error' ? 5200 : 3800));

        // Loại bỏ emoji trang trí dư thừa ở đầu thông báo cũ nếu có
        var cleanMsg = String(message).replace(/^[\u2705\u26A0\uFE0F\u274C\u{1F4A1}\u{1F389}\s]+/u, '').trim();

        var el = document.createElement('div');
        el.className = 'ss-u435-t';
        el.setAttribute('role', 'status');
        el.setAttribute('data-tone', tone);
        el.innerHTML =
            '<span class="ss-u435-ic" aria-hidden="true">' + iconSvgForTone(tone) + '</span>' +
            '<span class="ss-u435-msg"></span>' +
            '<button type="button" class="ss-u435-x" aria-label="Đóng thông báo">' +
            '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>' +
            '</button>' +
            '<span class="ss-u435-pb" aria-hidden="true"><i style="animation-duration:' + duration + 'ms"></i></span>';

        el.querySelector('.ss-u435-msg').textContent = cleanMsg;
        var t = { el: el, left: duration, t0: Date.now(), gone: false };
        el.querySelector('.ss-u435-x').addEventListener('click', function () { dismissToast(t); });
        bindToastSwipe(t);

        toasts.push(t);
        if (!prefersReduced) {
            el.style.setProperty('--y', '64px');
            el.style.setProperty('--s', '.92');
            el.style.setProperty('--o', '0');
            el.style.transition = 'none';
            rg.appendChild(el);
            void el.offsetWidth;
            el.style.transition = '';
        } else {
            rg.appendChild(el);
        }

        scheduleToast(t);
        var live = toasts.filter(function (x) { return !x.gone; });
        if (live.length > TOAST_MAX) dismissToast(live[0], 0, true);
        layoutToasts();
        return t;
    };

    /* ------------------------------------------------------------------------
       2. u008: Copy-to-Check Micro-Button Helper
       ------------------------------------------------------------------------ */
    window.SmartStayCopy = function (btn, text, label) {
        var val = String(text || '').trim();
        if (!val) return;
        try {
            if (navigator.clipboard && window.isSecureContext) {
                navigator.clipboard.writeText(val).catch(function () { });
            } else {
                var ta = document.createElement('textarea');
                ta.value = val;
                ta.style.position = 'fixed';
                ta.style.opacity = '0';
                document.body.appendChild(ta);
                ta.select();
                try { document.execCommand('copy'); } catch (_) { }
                ta.remove();
            }
        } catch (_) { }

        if (btn) {
            btn.classList.remove('is-copied');
            void btn.offsetWidth;
            btn.classList.add('is-copied');
            var lblEl = btn.querySelector('.ss-u008-lbl');
            if (lblEl) {
                if (!btn.dataset.origLabel) btn.dataset.origLabel = lblEl.textContent;
                lblEl.textContent = 'Đã chép';
            }
            clearTimeout(btn._cpTimer);
            btn._cpTimer = setTimeout(function () {
                btn.classList.remove('is-copied');
                if (lblEl && btn.dataset.origLabel) lblEl.textContent = btn.dataset.origLabel;
            }, 1800);
        }
        window.ssToast('Đã sao chép ' + (label || 'nội dung') + ': ' + val, 'success');
    };

    /* ------------------------------------------------------------------------
       3. u416: Sliding Segmented Pill Tabs Enhancer
       ------------------------------------------------------------------------ */
    window.initSmartStayU416Tabs = function (selector) {
        var ul = typeof selector === 'string' ? document.querySelector(selector) : selector;
        if (!ul || ul._u416Ready) return;
        ul._u416Ready = true;
        ul.classList.add('ss-u416-track');

        var thumb = document.createElement('span');
        thumb.className = 'ss-u416-thumb';
        thumb.setAttribute('aria-hidden', 'true');
        ul.insertBefore(thumb, ul.firstChild);

        function sync(instant) {
            var active = ul.querySelector('.nav-link.active');
            if (!active) {
                thumb.style.opacity = '0';
                return;
            }
            var parentRect = ul.getBoundingClientRect();
            var btnRect = active.getBoundingClientRect();
            var left = (btnRect.left - parentRect.left) + ul.scrollLeft;
            var width = btnRect.width;
            if (instant || prefersReduced) {
                thumb.style.transition = 'none';
            }
            thumb.style.opacity = '1';
            thumb.style.setProperty('--l', left.toFixed(1) + 'px');
            thumb.style.setProperty('--w', width.toFixed(1) + 'px');
            if (instant || prefersReduced) {
                void thumb.offsetWidth;
                thumb.style.transition = '';
            }
        }

        ul.querySelectorAll('button[data-bs-toggle="pill"], a[data-bs-toggle="pill"]').forEach(function (btn) {
            btn.addEventListener('shown.bs.tab', function () { sync(false); });
            btn.addEventListener('click', function () {
                requestAnimationFrame(function () { sync(false); });
            });
        });

        window.addEventListener('resize', function () { sync(true); });
        requestAnimationFrame(function () { sync(true); });
        setTimeout(function () { sync(true); }, 120);
    };

    /* ------------------------------------------------------------------------
       4. u471 + u046: Command K Quick-Jump Palette (RBAC-Safe)
       ------------------------------------------------------------------------ */
    function initCommandPalette() {
        var trigger = document.getElementById('ssCmdKTrigger');
        var backdrop = document.getElementById('ssCmdKBackdrop');
        if (!trigger || !backdrop) return;

        var input = backdrop.querySelector('.ss-u046-in');
        var list = backdrop.querySelector('.ss-u046-list');
        var hl = backdrop.querySelector('.ss-u046-hl');
        var body = backdrop.querySelector('.ss-u046-body');
        var modCap = trigger.querySelector('[data-u471-mod]');
        var kCap = trigger.querySelector('[data-u471-k]');
        var isMac = /mac|iphone|ipad|ipod/i.test((navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || '');

        if (modCap) {
            var span = modCap.querySelector('.ss-u471-t');
            if (isMac) {
                if (span) span.textContent = '⌘';
            } else {
                modCap.classList.add('is-wide');
                if (span) span.textContent = 'Ctrl';
            }
        }
        trigger.setAttribute('aria-keyshortcuts', isMac ? 'Meta+K' : 'Control+K');

        // Thu thập động các mục điều hướng từ Sidebar hiện tại -> tự động chuẩn RBAC 100%
        function buildItems() {
            var items = [];
            var seenHref = {};
            document.querySelectorAll('.sidebar .nav-link-custom[href]').forEach(function (a) {
                var href = a.getAttribute('href');
                if (!href || href === '#' || seenHref[href]) return;
                seenHref[href] = true;
                var labelEl = a.querySelector('.u417-lb');
                var label = (labelEl ? labelEl.textContent : a.textContent || '').replace(/\s+/g, ' ').trim();
                var iconEl = a.querySelector('i');
                var iconCls = iconEl ? iconEl.className : 'bi bi-arrow-right-short';
                if (!label) return;
                items.push({
                    group: 'Điều hướng nhanh',
                    label: label,
                    icon: iconCls,
                    sub: href,
                    action: function () { window.location.href = href; }
                });
            });

            items.push({
                group: 'Thao tác nhanh',
                label: 'Chuyển chế độ Sáng / Tối',
                icon: 'bi bi-circle-half',
                sub: 'Giao diện',
                action: function () {
                    var themeBtn = document.getElementById('ssThemeToggleBtn');
                    if (themeBtn) themeBtn.click();
                }
            });

            if (document.getElementById('ssPageGuideBtn')) {
                items.push({
                    group: 'Thao tác nhanh',
                    label: 'Hướng dẫn sử dụng trang hiện tại',
                    icon: 'bi bi-exclamation-circle',
                    sub: 'Hướng dẫn từng bước',
                    action: function () {
                        if (window.SmartStayPageGuide) window.SmartStayPageGuide.open();
                    }
                });
            }

            if (document.getElementById('ssTopbarAiToggleBtn')) {
                items.push({
                    group: 'Thao tác nhanh',
                    label: 'Mở / Đóng Trợ lý SmartStay AI Copilot',
                    icon: 'bi bi-layout-sidebar-inset-reverse',
                    sub: 'AI Side Panel',
                    action: function () {
                        var aiBtn = document.getElementById('ssTopbarAiToggleBtn');
                        if (aiBtn) aiBtn.click();
                    }
                });
            }

            if (document.getElementById('ssSidebarRailToggle')) {
                items.push({
                    group: 'Thao tác nhanh',
                    label: 'Thu gọn / Mở rộng thanh bên',
                    icon: 'bi bi-layout-sidebar',
                    sub: 'Bố cục',
                    action: function () {
                        var railBtn = document.getElementById('ssSidebarRailToggle');
                        if (railBtn) railBtn.click();
                    }
                });
            }

            return items;
        }

        var allItems = buildItems();
        var filtered = [];
        var activeIdx = 0;
        var isOpen = false;
        var prevFocus = null;

        function esc(s) {
            return String(s).replace(/[&<>"]/g, function (c) {
                return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c];
            });
        }

        function normalizeVi(s) {
            return String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
        }

        function highlightLabel(label, q) {
            if (!q) return esc(label);
            var idx = label.toLowerCase().indexOf(q.toLowerCase());
            if (idx < 0) return esc(label);
            return esc(label.slice(0, idx)) + '<mark>' + esc(label.slice(idx, idx + q.length)) + '</mark>' + esc(label.slice(idx + q.length));
        }

        function render() {
            var q = (input.value || '').trim();
            var qNorm = normalizeVi(q);
            filtered = allItems.filter(function (it) {
                if (!qNorm) return true;
                return normalizeVi(it.label).indexOf(qNorm) >= 0 || normalizeVi(it.sub).indexOf(qNorm) >= 0;
            });

            var html = '';
            var lastGroup = '';
            filtered.forEach(function (it, idx) {
                if (it.group !== lastGroup) {
                    lastGroup = it.group;
                    html += '<li class="ss-u046-g" role="presentation">' + esc(it.group) + '</li>';
                }
                html += '<li class="ss-u046-op" role="option" id="ss-cmdk-opt-' + idx + '" data-idx="' + idx + '" aria-selected="false">' +
                    '<span class="ss-u046-ic" aria-hidden="true"><i class="' + esc(it.icon) + '"></i></span>' +
                    '<span>' + highlightLabel(it.label, q) + '</span>' +
                    '<span class="ss-u046-sub">' + esc(it.sub) + '</span>' +
                    '</li>';
            });

            if (!filtered.length) {
                html = '<li class="ss-u046-empty" role="presentation"><b>Không tìm thấy kết quả cho "' + esc(q) + '"</b>Thử nhập tên trang như Phòng, Hóa đơn, Sự cố hoặc Cấu hình</li>';
            }
            list.innerHTML = html;

            var opts = list.querySelectorAll('.ss-u046-op');
            opts.forEach(function (o, idx) {
                o.addEventListener('pointermove', function () {
                    if (activeIdx !== idx) selectOption(idx, false);
                });
                o.addEventListener('click', function () {
                    selectOption(idx, false);
                    executeActive();
                });
            });

            hl.style.opacity = filtered.length ? '1' : '0';
            selectOption(0, true);
        }

        function selectOption(idx, instant) {
            var opts = list.querySelectorAll('.ss-u046-op');
            if (!opts.length) {
                input.removeAttribute('aria-activedescendant');
                return;
            }
            activeIdx = (idx + opts.length) % opts.length;
            opts.forEach(function (o, k) {
                o.setAttribute('aria-selected', String(k === activeIdx));
            });
            var cur = opts[activeIdx];
            input.setAttribute('aria-activedescendant', cur.id);
            if (instant || prefersReduced) hl.style.transition = 'none';
            hl.style.setProperty('--y', (cur.offsetTop + 8) + 'px');
            if (instant || prefersReduced) {
                void hl.offsetWidth;
                hl.style.transition = '';
            }
            if (cur.offsetTop + cur.offsetHeight > body.scrollTop + body.clientHeight) {
                body.scrollTop = cur.offsetTop + cur.offsetHeight - body.clientHeight + 8;
            } else if (cur.offsetTop < body.scrollTop + 28) {
                body.scrollTop = activeIdx === 0 ? 0 : Math.max(0, cur.offsetTop - 28);
            }
        }

        function executeActive() {
            var item = filtered[activeIdx];
            if (!item) return;
            closePalette();
            if (typeof item.action === 'function') item.action();
        }

        function pulseKeycaps() {
            if (modCap) modCap.classList.add('is-down');
            if (kCap) kCap.classList.add('is-down');
            trigger.classList.add('is-hit');
            setTimeout(function () {
                if (modCap) modCap.classList.remove('is-down');
                if (kCap) kCap.classList.remove('is-down');
                trigger.classList.remove('is-hit');
            }, 220);
        }

        function openPalette() {
            if (isOpen) return;
            isOpen = true;
            prevFocus = document.activeElement;
            allItems = buildItems();
            input.value = '';
            backdrop.hidden = false;
            backdrop.classList.add('is-open');
            trigger.setAttribute('aria-expanded', 'true');
            render();
            requestAnimationFrame(function () {
                input.focus();
            });
        }

        function closePalette() {
            if (!isOpen) return;
            isOpen = false;
            backdrop.classList.remove('is-open');
            trigger.setAttribute('aria-expanded', 'false');
            setTimeout(function () {
                if (!isOpen) backdrop.hidden = true;
            }, prefersReduced ? 0 : 220);
            if (prevFocus && typeof prevFocus.focus === 'function') {
                prevFocus.focus({ preventScroll: true });
            }
        }

        trigger.addEventListener('click', function () {
            pulseKeycaps();
            openPalette();
        });

        backdrop.addEventListener('click', function (e) {
            if (e.target === backdrop) closePalette();
        });

        input.addEventListener('input', render);
        input.addEventListener('keydown', function (e) {
            if (e.key === 'ArrowDown') {
                e.preventDefault();
                selectOption(activeIdx + 1, false);
            } else if (e.key === 'ArrowUp') {
                e.preventDefault();
                selectOption(activeIdx - 1, false);
            } else if (e.key === 'Enter' && !e.isComposing) {
                e.preventDefault();
                executeActive();
            } else if (e.key === 'Escape') {
                e.preventDefault();
                e.stopPropagation();
                closePalette();
            }
        });

        document.addEventListener('keydown', function (e) {
            if ((e.metaKey || e.ctrlKey) && (e.key === 'k' || e.key === 'K') && !e.altKey && !e.shiftKey) {
                var active = document.activeElement;
                var inEditable = active && (active.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(active.tagName));
                if (inEditable && !backdrop.contains(active)) return;
                e.preventDefault();
                pulseKeycaps();
                if (isOpen) closePalette(); else openPalette();
            } else if (e.key === 'Escape' && isOpen) {
                e.preventDefault();
                closePalette();
            }
        });

        window.SmartStayCommandPalette = {
            open: openPalette,
            close: closePalette
        };
    }

    document.addEventListener('DOMContentLoaded', function () {
        initCommandPalette();
    });
})();
