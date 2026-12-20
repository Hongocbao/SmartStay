/* SmartStay Page Context Tracker (< 2KB JSON, privacy-safe, zero secret leakage)
 * Tự động thu thập ngữ cảnh trang hiện tại (route, tiêu đề, tab, bộ lọc, đối tượng đang mở,
 * chỉ số KPI công khai) và cung cấp danh mục thẻ @mention + 3 gợi ý câu hỏi theo trang.
 */
(function (global) {
    'use strict';

    var MAX_JSON_BYTES = 1980; // Luôn đảm bảo payload pageContext < 2048 bytes (2KB)

    var SENSITIVE_KEY_RE = /(password|passwd|pwd|secret|token|apikey|api_key|bearer|jwt|authorization|cookie|credential|antiforgery|__requestverificationtoken|private_key|social_chat|socialchat)/i;
    var SECRET_VALUE_RE = /(Bearer\s+[A-Za-z0-9\-._~+/]+=*|eyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}|AIza[0-9A-Za-z\-_]{20,}|AQ\.[0-9A-Za-z\-_.]{12,}|sb_secret_[0-9A-Za-z\-_]+)/gi;
    var PRIVATE_CONTAINER_SELECTOR = '#ssAiBubbleRoot, #ssAiSidePanel, [data-context-ignore="true"], [data-private="true"], .ss-social-chat, [data-module="social_chat"], #socialChatRoot';

    function byteLengthUtf8(str) {
        try {
            if (typeof TextEncoder !== 'undefined') {
                return new TextEncoder().encode(str).length;
            }
            return unescape(encodeURIComponent(str)).length;
        } catch (_) {
            return str.length * 2;
        }
    }

    function cleanText(raw, maxLen) {
        if (raw == null) return '';
        var s = String(raw).replace(/\s+/g, ' ').trim();
        if (!s) return '';
        s = s.replace(SECRET_VALUE_RE, '[REDACTED]');
        if (maxLen && s.length > maxLen) {
            s = s.slice(0, Math.max(1, maxLen - 1)).trim() + '…';
        }
        return s;
    }

    function isSensitiveText(str) {
        if (!str) return false;
        return SENSITIVE_KEY_RE.test(String(str));
    }

    function isIgnoredElement(el) {
        if (!el || el.nodeType !== 1) return true;
        if (el.closest && el.closest(PRIVATE_CONTAINER_SELECTOR)) return true;
        var tag = (el.tagName || '').toLowerCase();
        if (tag === 'input') {
            var type = (el.getAttribute('type') || 'text').toLowerCase();
            var ac = (el.getAttribute('autocomplete') || '').toLowerCase();
            if (type === 'password' || type === 'hidden' || ac.indexOf('password') >= 0) return true;
        }
        var attrFingerprint = [
            el.id || '',
            el.getAttribute('name') || '',
            el.getAttribute('data-key') || '',
            el.getAttribute('aria-label') || ''
        ].join(' ');
        if (isSensitiveText(attrFingerprint)) return true;
        return false;
    }

    function getNormalizedRoute() {
        var path = (global.location && global.location.pathname) ? global.location.pathname : '/';
        if (!path || path === '/') path = '/Home/Index';
        var search = (global.location && global.location.search) ? global.location.search : '';
        try {
            var params = new URLSearchParams(search);
            var tab = params.get('tab');
            if (tab && !isSensitiveText(tab)) {
                return cleanText(path + '?tab=' + tab, 110);
            }
        } catch (_) { }
        return cleanText(path, 110);
    }

    function isPrivateRoute(route) {
        var r = String(route || '').toLowerCase();
        return r.indexOf('social_chat') >= 0 || r.indexOf('/social') >= 0 || r.indexOf('nhan-tin') >= 0;
    }

    function getPageTitle() {
        var h5 = document.querySelector('.topbar .page-title-box h5');
        var fromTopbar = h5 ? cleanText(h5.textContent, 80) : '';
        if (fromTopbar) return fromTopbar;

        var rawTitle = document.title || 'SmartStay';
        rawTitle = rawTitle.replace(/\s*[-–|]\s*SmartStay.*$/i, '');
        return cleanText(rawTitle, 80) || 'SmartStay';
    }

    function getActiveTab(route) {
        var selectors = [
            '.content-body .nav-tabs .nav-link.active',
            '.content-body .nav-pills .nav-link.active',
            '.content-body .u098-tabs .is-active',
            '.content-body .u098-tab.is-active',
            '.content-body [role="tab"][aria-selected="true"]'
        ];
        for (var i = 0; i < selectors.length; i++) {
            var el = document.querySelector(selectors[i]);
            if (el && !isIgnoredElement(el)) {
                var txt = cleanText(el.textContent, 48);
                if (txt && !isSensitiveText(txt)) return txt;
            }
        }
        if (String(route || '').toLowerCase().indexOf('tab=bookings') >= 0) {
            return 'Duyệt đăng ký phòng';
        }
        return '';
    }

    function getActiveFilters() {
        var filters = {};
        function setFilter(key, val) {
            var k = cleanText(key, 32);
            var v = cleanText(val, 60);
            if (!k || !v || isSensitiveText(k) || isSensitiveText(v)) return;
            if (Object.keys(filters).length >= 6) return;
            filters[k] = v;
        }

        // 1. Dashboard building dropdown
        var bldgBtn = document.getElementById('buildingDropdownBtn');
        if (bldgBtn && !isIgnoredElement(bldgBtn)) {
            setFilter('building', bldgBtn.textContent);
        }

        // 2. Room Matrix filters
        var bldgSel = document.getElementById('buildingFilter');
        if (bldgSel && bldgSel.selectedOptions && bldgSel.selectedOptions[0]) {
            setFilter('building', bldgSel.selectedOptions[0].textContent);
        }
        var activeRoomStatus = document.querySelector('.content-body .status-filter-btn.active');
        if (activeRoomStatus && !isIgnoredElement(activeRoomStatus)) {
            setFilter('status', activeRoomStatus.textContent);
        }

        // 3. Invoice status filter
        var activeInvFilter = document.querySelector('.content-body .filter-invoice-btn.active');
        if (activeInvFilter && !isIgnoredElement(activeInvFilter)) {
            setFilter('status', activeInvFilter.textContent);
        }

        // 4. Room Publishing & Bookings filters
        var floorSel = document.getElementById('roomFloorFilter');
        if (floorSel && floorSel.selectedOptions && floorSel.selectedOptions[0]) {
            setFilter('floor', floorSel.selectedOptions[0].textContent);
        }
        var activeRoomQuick = document.querySelector('#roomQuickFilterBar .btn-primary');
        if (activeRoomQuick && !isIgnoredElement(activeRoomQuick)) {
            setFilter('listingFilter', activeRoomQuick.textContent);
        }
        var activeBookingFilter = document.querySelector('#bookingStatusFilterBar .btn-primary');
        if (activeBookingFilter && !isIgnoredElement(activeBookingFilter)) {
            setFilter('bookingStatus', activeBookingFilter.textContent);
        }

        // 5. Kanban mobile active column
        var activeKanbanMob = document.querySelector('.kanban-mob-tab.active');
        if (activeKanbanMob && activeKanbanMob.offsetParent !== null) {
            setFilter('kanbanColumn', activeKanbanMob.textContent);
        }

        // 6. Generic safe <select> filters inside .content-body (ngoài modal)
        var selects = document.querySelectorAll('.content-body select.form-select');
        for (var i = 0; i < selects.length; i++) {
            var s = selects[i];
            if (isIgnoredElement(s) || s.closest('.modal')) continue;
            if (s.id === 'buildingFilter' || s.id === 'roomFloorFilter') continue;
            var opt = s.selectedOptions && s.selectedOptions[0];
            if (!opt) continue;
            var labelKey = s.getAttribute('aria-label') || s.id || ('filter' + (i + 1));
            setFilter(labelKey, opt.textContent);
        }

        return filters;
    }

    function detectEntityFromText(text, fallbackLabel) {
        var clean = cleanText(text, 240);
        if (!clean || isSensitiveText(clean)) return null;

        var sc = clean.match(/\b(SC-[A-Z0-9-]+)\b/i);
        if (sc) return { type: 'incident', code: sc[1].toUpperCase(), label: cleanText(fallbackLabel || clean, 72) };

        var dkp = clean.match(/\b(DKP-[A-Z0-9-]+)\b/i);
        if (dkp) return { type: 'booking', code: dkp[1].toUpperCase(), label: cleanText(fallbackLabel || clean, 72) };

        var hd = clean.match(/\b(HD-[A-Z0-9-]+)\b/i);
        if (hd) return { type: 'invoice', code: hd[1].toUpperCase(), label: cleanText(fallbackLabel || clean, 72) };

        var room = clean.match(/\b([PA-Z]\.\d{2,4})\b/i);
        if (room) return { type: 'room', code: room[1].toUpperCase(), label: cleanText(fallbackLabel || clean, 72) };

        return null;
    }

    function getSelectedEntity() {
        // Kiểm tra modal chi tiết đang mở (loại trừ modal cuộc gọi & AI)
        var openModals = document.querySelectorAll('.modal.show');
        for (var i = openModals.length - 1; i >= 0; i--) {
            var modal = openModals[i];
            if (!modal || isIgnoredElement(modal)) continue;
            if (modal.id === 'ssCallCenterModal' || modal.id === 'ssIncomingCallModal') continue;

            var titleEl = modal.querySelector('.modal-title, .modal-header h5, .modal-header h6');
            var subEl = modal.querySelector('#payModalSubtitle, .modal-header .small, .modal-header small');
            var headerText = cleanText((titleEl ? titleEl.textContent : '') + ' ' + (subEl ? subEl.textContent : ''), 180);
            var bodySnippet = '';
            var codeBadges = modal.querySelectorAll('.badge, strong, [id*="Code"], [id*="Room"], [id*="Ticket"], [id*="MaPhieu"]');
            for (var b = 0; b < Math.min(codeBadges.length, 8); b++) {
                if (!isIgnoredElement(codeBadges[b])) {
                    bodySnippet += ' ' + cleanText(codeBadges[b].textContent, 50);
                }
            }
            var found = detectEntityFromText(headerText + ' ' + bodySnippet, titleEl ? titleEl.textContent : '');
            if (found) return found;
        }

        // Kiểm tra phần tử có gắn thuộc tính tường minh
        var explicitEl = document.querySelector('[data-ss-selected-entity]');
        if (explicitEl && !isIgnoredElement(explicitEl)) {
            var code = cleanText(explicitEl.getAttribute('data-ss-selected-entity'), 40);
            var type = cleanText(explicitEl.getAttribute('data-ss-entity-type') || 'entity', 24);
            var label = cleanText(explicitEl.getAttribute('data-ss-entity-label') || code, 72);
            if (code && !isSensitiveText(code)) {
                return { type: type, code: code, label: label };
            }
        }

        return null;
    }

    function getVisibleMetrics(route) {
        var metrics = [];
        var seen = {};

        function pushMetric(label, value) {
            var l = cleanText(label, 44);
            var v = cleanText(value, 56);
            if (!l || !v || v === '--' || v === '--%' || v === '-- đ' || v === '-- phiếu') return;
            if (v.toLowerCase().indexOf('đang tải') >= 0) return;
            if (isSensitiveText(l) || isSensitiveText(v)) return;
            var key = l.toLowerCase();
            if (seen[key] || metrics.length >= 8) return;
            seen[key] = true;
            metrics.push({ label: l, value: v });
        }

        var r = String(route || '').toLowerCase();

        // 1. Dashboard /Home/Index
        var kpiCards = document.querySelectorAll('.content-body .kpi-card');
        if (kpiCards.length) {
            for (var i = 0; i < kpiCards.length; i++) {
                var card = kpiCards[i];
                if (isIgnoredElement(card)) continue;
                var lbl = card.querySelector('.fw-medium, .text-muted');
                var val = card.querySelector('h3, h4, .fw-bold');
                var badge = card.querySelector('.badge-status');
                if (lbl && val) {
                    var combinedVal = cleanText(val.textContent, 36) + (badge ? (' (' + cleanText(badge.textContent, 20) + ')') : '');
                    pushMetric(lbl.textContent, combinedVal);
                }
            }
            var donutVal = document.getElementById('u097CenterVal');
            var donutLbl = document.getElementById('u097CenterLabel');
            if (donutVal && donutLbl) {
                pushMetric(donutLbl.textContent, donutVal.textContent);
            }
        }

        // 2. Kanban /SuCo/Kanban
        if (r.indexOf('/suco') >= 0) {
            var c1 = document.getElementById('badgeCol1');
            var c2 = document.getElementById('badgeCol2');
            var c3 = document.getElementById('badgeCol3');
            if (c1) pushMetric('Chờ xử lý', c1.textContent);
            if (c2) pushMetric('Đang sửa chữa', c2.textContent);
            if (c3) pushMetric('Đã hoàn thành', c3.textContent);
        }

        // 3. Hóa đơn /HoaDon/Index
        if (r.indexOf('/hoadon') >= 0) {
            var bTot = document.getElementById('badgeTotalInvoices');
            var bPaid = document.getElementById('badgePaidInvoices');
            var totAmt = document.getElementById('totalAmountText');
            var colAmt = document.getElementById('collectedAmountText');
            var fPend = document.getElementById('btnFilterPendingReview');
            var fUnp = document.getElementById('btnFilterUnpaid');
            if (bTot) pushMetric('Phát hành', bTot.textContent);
            if (bPaid) pushMetric('Đã thu (phiếu)', bPaid.textContent);
            if (totAmt) pushMetric('Tổng phát hành', totAmt.textContent);
            if (colAmt) pushMetric('Đã thu (VNĐ)', colAmt.textContent);
            if (fPend) pushMetric('Chờ đối soát', fPend.textContent);
            if (fUnp) pushMetric('Chưa thanh toán', fUnp.textContent);
        }

        // 4. Sơ đồ phòng /Phong/SoDo
        if (r.indexOf('/phong/sodo') >= 0) {
            var statusBtns = document.querySelectorAll('.content-body .status-filter-btn');
            for (var s = 0; s < statusBtns.length; s++) {
                var sb = statusBtns[s];
                if (isIgnoredElement(sb)) continue;
                var txt = cleanText(sb.textContent, 40);
                var parts = txt.match(/^(.+?)\s*\((\d+)\)$/);
                if (parts) pushMetric(parts[1], parts[2] + ' phòng');
            }
        }

        // 5. Đăng phòng & Duyệt ĐK /Phong/QuanLyDangPhong
        if (r.indexOf('/phong/quanlydangphong') >= 0) {
            var pubKpis = document.querySelectorAll('.content-body .ss-pub-kpi');
            for (var p = 0; p < pubKpis.length; p++) {
                var pk = pubKpis[p];
                if (isIgnoredElement(pk)) continue;
                var pLbl = pk.querySelector('.text-muted, small, .fs-8');
                var pVal = pk.querySelector('h3, h4, .fs-4, .fw-bold');
                if (pLbl && pVal) pushMetric(pLbl.textContent, pVal.textContent);
            }
            var bkPending = document.getElementById('bkCntPending');
            if (bkPending) pushMetric('Phiếu ĐK chờ duyệt', bkPending.textContent + ' phiếu');
        }

        // 6. Fallback thẻ KPI tùy biến khác (không đọc trang Cấu hình nhạy cảm)
        if (metrics.length === 0 && r.indexOf('/cauhinh') < 0 && r.indexOf('/hethong') < 0) {
            var customMetrics = document.querySelectorAll('.content-body [data-ss-metric-label]');
            for (var m = 0; m < customMetrics.length; m++) {
                var el = customMetrics[m];
                if (isIgnoredElement(el)) continue;
                pushMetric(el.getAttribute('data-ss-metric-label'), el.textContent);
            }
        }

        return metrics;
    }

    function enforceByteBudget(ctx) {
        var json = JSON.stringify(ctx);
        if (byteLengthUtf8(json) <= MAX_JSON_BYTES) return ctx;

        // Giảm dần visibleMetrics nếu vượt ngưỡng 2KB
        while (ctx.visibleMetrics && ctx.visibleMetrics.length > 0 && byteLengthUtf8(JSON.stringify(ctx)) > MAX_JSON_BYTES) {
            ctx.visibleMetrics.pop();
        }
        // Giảm dần activeFilters nếu vẫn vượt ngưỡng
        var fKeys = ctx.activeFilters ? Object.keys(ctx.activeFilters) : [];
        while (fKeys.length > 0 && byteLengthUtf8(JSON.stringify(ctx)) > MAX_JSON_BYTES) {
            delete ctx.activeFilters[fKeys.pop()];
        }
        // Rút gọn nhãn entity & tiêu đề
        if (ctx.selectedEntity && byteLengthUtf8(JSON.stringify(ctx)) > MAX_JSON_BYTES) {
            ctx.selectedEntity.label = cleanText(ctx.selectedEntity.label, 32);
        }
        if (byteLengthUtf8(JSON.stringify(ctx)) > MAX_JSON_BYTES) {
            ctx.pageTitle = cleanText(ctx.pageTitle, 48);
        }
        return ctx;
    }

    function collect(options) {
        var opts = options || {};
        var route = getNormalizedRoute();
        var pageTitle = getPageTitle();
        var sharePageContext = opts.sharePageContext !== false;
        var mode = opts.mode || 'auto';
        var mentions = Array.isArray(opts.mentions) ? opts.mentions.slice(0, 8) : [];

        if (isPrivateRoute(route) || !sharePageContext) {
            return enforceByteBudget({
                route: isPrivateRoute(route) ? '' : route,
                pageTitle: isPrivateRoute(route) ? '' : pageTitle,
                activeTab: '',
                activeFilters: {},
                selectedEntity: null,
                visibleMetrics: [],
                sharePageContext: false,
                mode: mode,
                mentions: mentions
            });
        }

        var payload = {
            route: route,
            pageTitle: pageTitle,
            activeTab: getActiveTab(route),
            activeFilters: getActiveFilters(),
            selectedEntity: getSelectedEntity(),
            visibleMetrics: getVisibleMetrics(route),
            sharePageContext: true,
            mode: mode,
            mentions: mentions
        };
        return enforceByteBudget(payload);
    }

    function getPageQuickSuggestions(role, route, activeTab) {
        var r = String(route || getNormalizedRoute()).toLowerCase();
        var tabNorm = String(activeTab || getActiveTab(r)).toLowerCase();
        var isStaff = role === 'Admin' || role === 'QuanLy';

        if (isStaff) {
            if (r.indexOf('/suco/kanban') >= 0) {
                return [
                    'Sự cố nào sắp hoặc đã quá hạn SLA?',
                    'Đề xuất phân công KTV cho phiếu khẩn cấp',
                    'Tóm tắt tình hình sửa chữa theo tòa nhà'
                ];
            }
            if (r.indexOf('/hoadon') >= 0) {
                return [
                    'Liệt kê hóa đơn chưa thu/quá hạn',
                    'Giải thích phòng có tiền điện cao bất thường',
                    'Tóm tắt tiến độ đối soát VietQR'
                ];
            }
            if (r.indexOf('/phong/sodo') >= 0 || r.indexOf('/phong/quanlydangphong') >= 0) {
                var isBookings = r.indexOf('tab=bookings') >= 0 || tabNorm.indexOf('duyệt') >= 0 || tabNorm.indexOf('đăng ký') >= 0;
                return [
                    'Thống kê phòng trống & giường ở ghép còn chỗ',
                    'Tóm tắt phiếu đăng ký đang chờ duyệt',
                    isBookings
                        ? 'Ưu tiên duyệt các phiếu DKP đang chờ theo ngày vào ở'
                        : 'Phân tích tỷ lệ lấp đầy & phòng đang bảo trì'
                ];
            }
            if (r.indexOf('/hopdong') >= 0) {
                return [
                    'Liệt kê hợp đồng sắp hết hạn trong 30 ngày',
                    'Thống kê phòng đang thuê và tiền cọc hiện tại',
                    'Tóm tắt tình hình cư dân và công nợ đi kèm'
                ];
            }
            if (r.indexOf('/cauhinh') >= 0 || r.indexOf('/hethong') >= 0) {
                return [
                    'Kiểm tra cấu hình VietQR & tài khoản ngân hàng',
                    'Tóm tắt biểu giá điện nước bậc thang hiện hành',
                    'Kiểm tra hạn thanh toán & trạng thái vận hành'
                ];
            }
            if (r.indexOf('/thongbao') >= 0 || r.indexOf('/spampenalty') >= 0) {
                return [
                    'Phát thông báo nhắc đóng phí toàn tòa nhà',
                    'Tóm tắt công nợ cần nhắc cư dân kỳ này',
                    'Tổng hợp sự cố khẩn cấp đang ảnh hưởng tòa nhà'
                ];
            }
            // /Home/Index (Tổng quan)
            return [
                'Phân tích danh sách sự cố cần xử lý gấp',
                'Tổng hợp các chỉ số vận hành chính',
                'Giải thích cơ cấu doanh thu & công nợ'
            ];
        }

        if (role === 'KyThuat') {
            return [
                'Sự cố nào được giao cho tôi sắp hoặc quá hạn SLA?',
                'Tóm tắt lịch sử bảo trì các phòng đang mở sự cố',
                'Cập nhật phiếu sự cố sang Đang xử lý'
            ];
        }

        // Cư dân
        if (r.indexOf('/cudan/hoadon') >= 0) {
            return [
                'Giải thích chi tiết hóa đơn điện nước tháng này của phòng tôi',
                'So sánh tiền điện nước phòng tôi với biểu giá bậc thang',
                'Hướng dẫn thanh toán VietQR cho hóa đơn chưa thu'
            ];
        }
        if (r.indexOf('/cudan/suco') >= 0) {
            return [
                'Trạng thái các phiếu sự cố phòng tôi hiện tại',
                'Tạo phiếu báo sự cố mới cho phòng tôi',
                'Phiếu sự cố phòng tôi dự kiến xử lý trong bao lâu?'
            ];
        }
        if (r.indexOf('/cudan/aiocr') >= 0 || r.indexOf('/cudan/chiatien') >= 0) {
            return [
                'Ước tính tiền điện nước bậc thang từ chỉ số gần nhất của tôi',
                'So sánh chỉ số điện nước phòng tôi với kỳ hóa đơn trước',
                'Gợi ý cách chia tiền phòng và điện nước cho phòng tôi'
            ];
        }
        return [
            'Giải thích chi tiết hóa đơn điện nước tháng này',
            'Trạng thái các phiếu sự cố phòng tôi',
            'Thông tin hợp đồng thuê phòng của tôi'
        ];
    }

    function getMentionCatalog(role, ownRoomCode) {
        var list = [];
        var seen = {};
        function add(tag, label, category) {
            var cleanTag = tag.charAt(0) === '@' ? tag : ('@' + tag);
            var key = cleanTag.toLowerCase();
            if (seen[key] || isSensitiveText(cleanTag)) return;
            seen[key] = true;
            list.push({ tag: cleanTag, label: label, category: category });
        }

        // Gắn đối tượng đang mở trong modal lên đầu danh sách @mention
        var selected = getSelectedEntity();
        if (selected && selected.code) {
            var canExposeSelected = (role === 'Admin' || role === 'QuanLy')
                || (role === 'KyThuat' && selected.type === 'incident')
                || (role === 'CuDan' && ownRoomCode && selected.code.toUpperCase() === ownRoomCode.toUpperCase());
            if (canExposeSelected) {
                add('@' + selected.code, 'Đang mở: ' + (selected.label || selected.code), 'Đang xem');
            }
        }

        if (role === 'Admin' || role === 'QuanLy') {
            add('@SuCo', 'Hàng đợi sự cố Kanban & SLA', 'Phân hệ');
            add('@HoaDon', 'Hóa đơn, công nợ & VietQR', 'Phân hệ');
            add('@Phong', 'Sơ đồ phòng & giường ở ghép', 'Phân hệ');
            add('@CauHinh', 'Cấu hình VietQR & biểu giá', 'Phân hệ');
            add('@HopDong', 'Hợp đồng & cư dân đang thuê', 'Phân hệ');
            add('@DKP', 'Phiếu đăng ký phòng chờ duyệt', 'Phân hệ');

            // Tự động quét tối đa 6 mã thực thể công khai đang hiển thị trên trang (P.xxx, SC-..., HD-..., DKP-...)
            var bodyEl = document.querySelector('.content-body');
            if (bodyEl && !isPrivateRoute(getNormalizedRoute())) {
                var textSample = (bodyEl.innerText || '').slice(0, 5000);
                var matches = textSample.match(/\b(P\.\d{3}|SC-[A-Z0-9-]+|HD-[A-Z0-9-]+|DKP-[A-Z0-9-]+)\b/g) || [];
                var dynamicAdded = 0;
                for (var i = 0; i < matches.length && dynamicAdded < 6; i++) {
                    var code = matches[i];
                    if (!seen['@' + code.toLowerCase()]) {
                        var cat = code.indexOf('SC-') === 0 ? 'Sự cố'
                            : (code.indexOf('HD-') === 0 ? 'Hóa đơn'
                                : (code.indexOf('DKP-') === 0 ? 'Phiếu ĐK' : 'Phòng'));
                        add('@' + code, cat + ' đang hiển thị trên trang', 'Trên trang');
                        dynamicAdded++;
                    }
                }
            }
            if (!seen['@p.305']) {
                add('@P.305', 'Tra cứu nhanh phòng P.305', 'Phòng');
            }
        } else if (role === 'KyThuat') {
            add('@SuCo', 'Phiếu sự cố được giao & SLA', 'Nhiệm vụ');
            add('@Phong', 'Thiết bị & lịch sử bảo trì phòng', 'Nhiệm vụ');
            var bodyTech = document.querySelector('.content-body');
            if (bodyTech) {
                var scMatches = (bodyTech.innerText || '').slice(0, 4000).match(/\bSC-[A-Z0-9-]+\b/g) || [];
                for (var k = 0; k < Math.min(scMatches.length, 4); k++) {
                    add('@' + scMatches[k], 'Phiếu sự cố trên Kanban', 'Trên trang');
                }
            }
        } else {
            // Cư dân: CHỈ phòng của chính mình + phân hệ cá nhân
            var myRoom = cleanText(ownRoomCode, 20);
            if (myRoom && myRoom.toLowerCase().indexOf('chưa') < 0) {
                add('@' + myRoom, 'Dữ liệu phòng của bạn', 'Phòng tôi');
            }
            add('@HoaDon', 'Hóa đơn điện nước phòng tôi', 'Cá nhân');
            add('@SuCo', 'Phiếu sự cố phòng tôi', 'Cá nhân');
            add('@HopDong', 'Hợp đồng lưu trú của tôi', 'Cá nhân');
            add('@ChiSo', 'Sổ ghi chỉ số điện nước cá nhân', 'Cá nhân');
        }

        return list;
    }

    // Phát sự kiện khi ngữ cảnh trang thay đổi (đổi tab, lọc, mở/đóng modal)
    var debounceTimer = null;
    var lastSignature = '';
    function emitChangeSoon() {
        clearTimeout(debounceTimer);
        debounceTimer = setTimeout(function () {
            var snapshot = collect({ sharePageContext: true });
            var sig = JSON.stringify({
                r: snapshot.route,
                t: snapshot.pageTitle,
                tab: snapshot.activeTab,
                f: snapshot.activeFilters,
                e: snapshot.selectedEntity,
                m: snapshot.visibleMetrics ? snapshot.visibleMetrics.length : 0
            });
            if (sig !== lastSignature) {
                lastSignature = sig;
                global.dispatchEvent(new CustomEvent('smartstay:page-context-changed', { detail: snapshot }));
            }
        }, 160);
    }

    function startAutoObserver() {
        document.addEventListener('shown.bs.modal', emitChangeSoon);
        document.addEventListener('hidden.bs.modal', emitChangeSoon);
        document.addEventListener('shown.bs.tab', emitChangeSoon);
        document.addEventListener('click', function (e) {
            if (e.target && e.target.closest && e.target.closest('.content-body')) {
                emitChangeSoon();
            }
        }, true);
        document.addEventListener('change', function (e) {
            if (e.target && e.target.closest && e.target.closest('.content-body')) {
                emitChangeSoon();
            }
        }, true);
        global.addEventListener('popstate', emitChangeSoon);
        global.addEventListener('hashchange', emitChangeSoon);
        if (document.readyState === 'complete') {
            emitChangeSoon();
        } else {
            global.addEventListener('load', emitChangeSoon);
        }
    }

    startAutoObserver();

    global.SmartStayPageContext = {
        collect: collect,
        getPageTitle: getPageTitle,
        getNormalizedRoute: getNormalizedRoute,
        getActiveTab: getActiveTab,
        getSelectedEntity: getSelectedEntity,
        getPageQuickSuggestions: getPageQuickSuggestions,
        getMentionCatalog: getMentionCatalog,
        byteLengthUtf8: byteLengthUtf8,
        notifyChanged: emitChangeSoon
    };
})(window);
