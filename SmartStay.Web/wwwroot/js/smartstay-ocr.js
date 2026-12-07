(function (global) {
    'use strict';

    /**
     * Gọi duy nhất Backend Gemini Vision OCR (/api/ocr/read-meter).
     * TUYỆT ĐỐI KHÔNG fallback sang Tesseract.js hay số giả lập/random.
     * Luôn trả về cấu trúc chuẩn:
     * { isReadable, meterType, integerValue, decimalDigit, rawText, confidence, warning,
     *   success, canAutoFill, isLessThanPrevious, validationError, errorCode, provider }
     */
    async function analyzeMeterImage(dataUrl, meterType, previousReading, apiBaseUrl, authToken) {
        var cleanType = String(meterType || 'electric').toLowerCase() === 'water' ? 'water' : 'electric';
        var base = String(apiBaseUrl || '').replace(/\/$/, '');
        var endpoint = base ? (base + '/ocr/read-meter') : '/api/ocr/read-meter';
        var prevNum = (typeof previousReading === 'number' && Number.isFinite(previousReading))
            ? Math.round(previousReading)
            : null;

        var headers = { 'Content-Type': 'application/json' };
        if (authToken) {
            headers['Authorization'] = 'Bearer ' + authToken;
        }

        try {
            var res = await fetch(endpoint, {
                method: 'POST',
                headers: headers,
                body: JSON.stringify({
                    ImageBase64: dataUrl,
                    MeterType: cleanType,
                    PreviousReading: prevNum
                })
            });

            var rawText = await res.text();
            var parsed = null;
            try {
                parsed = rawText ? JSON.parse(rawText) : null;
            } catch (_) {
                parsed = null;
            }

            if (res.status === 401) {
                return buildFailure(cleanType, prevNum, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại để sử dụng AI Vision OCR.');
            }

            if (parsed && typeof parsed === 'object' && ('isReadable' in parsed || 'warning' in parsed)) {
                return normalizeServerResult(parsed, cleanType, prevNum);
            }

            return buildFailure(
                cleanType,
                prevNum,
                'HTTP_' + res.status,
                (parsed && parsed.message)
                    ? String(parsed.message)
                    : 'Máy chủ AI Vision OCR phản hồi không hợp lệ (HTTP ' + res.status + '). Vui lòng thử chụp lại hoặc nhập tay ở ô "Tùy chỉnh chỉ số".'
            );
        } catch (err) {
            return buildFailure(
                cleanType,
                prevNum,
                'NETWORK_ERROR',
                'Không thể kết nối tới máy chủ AI Vision OCR. Vui lòng kiểm tra mạng, thử chụp lại hoặc nhập tay tại ô "Tùy chỉnh chỉ số".'
            );
        }
    }

    function normalizeServerResult(raw, meterType, prevNum) {
        var conf = typeof raw.confidence === 'number' ? raw.confidence : 0;
        if (conf > 1 && conf <= 100) conf = conf / 100;
        conf = Math.max(0, Math.min(1, conf));

        var intVal = (typeof raw.integerValue === 'number' && Number.isFinite(raw.integerValue))
            ? Math.trunc(raw.integerValue)
            : null;
        var decVal = (typeof raw.decimalDigit === 'number' && Number.isFinite(raw.decimalDigit))
            ? Math.trunc(raw.decimalDigit)
            : null;
        var isReadable = raw.isReadable === true && intVal !== null;
        var isLessThanPrev = (prevNum !== null && intVal !== null && intVal < prevNum) || raw.isLessThanPrevious === true;
        var canAutoFill = isReadable && conf >= 0.75 && !isLessThanPrev && raw.canAutoFill !== false;

        return {
            isReadable: isReadable,
            meterType: raw.meterType === 'water' ? 'water' : (raw.meterType === 'electric' ? 'electric' : meterType),
            integerValue: intVal,
            decimalDigit: decVal,
            rawText: String(raw.rawText || ''),
            confidence: conf,
            warning: raw.warning ? String(raw.warning) : null,
            success: raw.success === true,
            canAutoFill: canAutoFill,
            isLessThanPrevious: isLessThanPrev,
            previousReading: prevNum,
            consumption: (prevNum !== null && intVal !== null && intVal >= prevNum) ? (intVal - prevNum) : null,
            validationError: raw.validationError ? String(raw.validationError) : null,
            errorCode: raw.errorCode ? String(raw.errorCode) : null,
            provider: raw.provider ? String(raw.provider) : 'Gemini Vision',
            meterStyle: raw.meterStyle ? String(raw.meterStyle) : null,
            rotationDegrees: typeof raw.rotationDegrees === 'number' ? raw.rotationDegrees : null
        };
    }

    function buildFailure(meterType, prevNum, errorCode, warning) {
        return {
            isReadable: false,
            meterType: meterType,
            integerValue: null,
            decimalDigit: null,
            rawText: '',
            confidence: 0,
            warning: warning,
            success: false,
            canAutoFill: false,
            isLessThanPrevious: false,
            previousReading: prevNum,
            consumption: null,
            validationError: warning,
            errorCode: errorCode,
            provider: 'Gemini Vision'
        };
    }

    global.SmartStayMeterOcr = {
        analyzeMeterImage: analyzeMeterImage
    };
})(window);
