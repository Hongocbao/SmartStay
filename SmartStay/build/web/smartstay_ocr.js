(function (global) {
    'use strict';

    /**
     * Trình gọi Gemini Vision OCR Backend duy nhất cho SmartStay Web.
     * Đã gỡ bỏ hoàn toàn fallback Tesseract.js và số giả lập/random.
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

            if (parsed && typeof parsed === 'object' && ('isReadable' in parsed || 'warning' in parsed)) {
                return parsed;
            }

            return {
                isReadable: false,
                meterType: cleanType,
                integerValue: null,
                decimalDigit: null,
                rawText: '',
                confidence: 0,
                warning: (parsed && parsed.message)
                    ? String(parsed.message)
                    : 'Không thể kết nối máy chủ AI Vision OCR (HTTP ' + res.status + '). Vui lòng thử chụp lại hoặc nhập tay ở ô "Tùy chỉnh chỉ số".',
                success: false,
                canAutoFill: false,
                errorCode: 'HTTP_' + res.status
            };
        } catch (_) {
            return {
                isReadable: false,
                meterType: cleanType,
                integerValue: null,
                decimalDigit: null,
                rawText: '',
                confidence: 0,
                warning: 'Mất kết nối máy chủ AI Vision OCR. Vui lòng chụp lại khi có mạng hoặc nhập tay tại ô "Tùy chỉnh chỉ số".',
                success: false,
                canAutoFill: false,
                errorCode: 'NETWORK_ERROR'
            };
        }
    }

    global.SmartStayMeterOcr = {
        analyzeMeterImage: analyzeMeterImage
    };
})(window);
