import 'dart:convert';

/// Sinh chuỗi payload VietQR chuẩn EMVCo / NAPAS 247 (kèm CRC-16/CCITT-FALSE)
/// đồng nhất byte-for-byte với `VietQrPayloadGenerator.cs` trên Backend .NET 8.
class VietQrEmvCo {
  VietQrEmvCo._();

  static const String _napasGuid = 'A000000727';
  static const String _napasServiceCode = 'QRIBFTTA';
  static const String _currencyVnd = '704';
  static const String _countryVn = 'VN';

  static const Map<String, String> _bankShortCodeToBin = {
    'MB': '970422',
    'MBBANK': '970422',
    'VCB': '970436',
    'VIETCOMBANK': '970436',
    'ICB': '970415',
    'VTB': '970415',
    'VIETINBANK': '970415',
    'TCB': '970407',
    'TECHCOMBANK': '970407',
    'BIDV': '970418',
    'ACB': '970416',
    'VPB': '970432',
    'VPBANK': '970432',
    'TPB': '970423',
    'TPBANK': '970423',
    'SACOMBANK': '970403',
    'STB': '970403',
    'AGRIBANK': '970405',
    'OCB': '970448',
    'MSB': '970426',
    'VIB': '970441',
    'SHB': '970443',
    'HDBANK': '970437',
  };

  static const Map<String, String> _viFoldMap = {
    'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
    'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
    'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
    'À': 'A', 'Á': 'A', 'Ạ': 'A', 'Ả': 'A', 'Ã': 'A',
    'Â': 'A', 'Ầ': 'A', 'Ấ': 'A', 'Ậ': 'A', 'Ẩ': 'A', 'Ẫ': 'A',
    'Ă': 'A', 'Ằ': 'A', 'Ắ': 'A', 'Ặ': 'A', 'Ẳ': 'A', 'Ẵ': 'A',
    'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
    'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
    'È': 'E', 'É': 'E', 'Ẹ': 'E', 'Ẻ': 'E', 'Ẽ': 'E',
    'Ê': 'E', 'Ề': 'E', 'Ế': 'E', 'Ệ': 'E', 'Ể': 'E', 'Ễ': 'E',
    'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
    'Ì': 'I', 'Í': 'I', 'Ị': 'I', 'Ỉ': 'I', 'Ĩ': 'I',
    'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
    'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
    'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
    'Ò': 'O', 'Ó': 'O', 'Ọ': 'O', 'Ỏ': 'O', 'Õ': 'O',
    'Ô': 'O', 'Ồ': 'O', 'Ố': 'O', 'Ộ': 'O', 'Ổ': 'O', 'Ỗ': 'O',
    'Ơ': 'O', 'Ờ': 'O', 'Ớ': 'O', 'Ợ': 'O', 'Ở': 'O', 'Ỡ': 'O',
    'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
    'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
    'Ù': 'U', 'Ú': 'U', 'Ụ': 'U', 'Ủ': 'U', 'Ũ': 'U',
    'Ư': 'U', 'Ừ': 'U', 'Ứ': 'U', 'Ự': 'U', 'Ử': 'U', 'Ữ': 'U',
    'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
    'Ỳ': 'Y', 'Ý': 'Y', 'Ỵ': 'Y', 'Ỷ': 'Y', 'Ỹ': 'Y',
    'đ': 'd', 'Đ': 'D',
  };

  static String _tlv(String tag, String value) {
    if (value.isEmpty) return '';
    return '$tag${value.length.toString().padLeft(2, '0')}$value';
  }

  static String normalizeBankBin(String? rawBin) {
    final trimmed = (rawBin ?? '').trim();
    if (trimmed.isEmpty) return '970422';
    final mapped = _bankShortCodeToBin[trimmed.toUpperCase()];
    if (mapped != null) return mapped;
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length >= 6 ? digits.substring(0, 6) : '970422';
  }

  static String normalizeAccountNumber(String? rawAccount) {
    final trimmed = (rawAccount ?? '').trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  }

  static String normalizeAddInfo(String? rawInfo, {int maxLength = 50}) {
    final trimmed = (rawInfo ?? '').trim();
    if (trimmed.isEmpty) return '';
    final buf = StringBuffer();
    for (final rune in trimmed.runes) {
      final ch = String.fromCharCode(rune);
      final mapped = _viFoldMap[ch] ?? ch;
      if (RegExp(r'^[A-Za-z0-9 \-._/]$').hasMatch(mapped)) {
        buf.write(mapped);
      } else if (mapped.trim().isEmpty) {
        buf.write(' ');
      }
    }
    var collapsed = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.length > maxLength) {
      collapsed = collapsed.substring(0, maxLength).trimRight();
    }
    return collapsed;
  }

  /// Tính CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, xorOut 0x0000).
  static String computeCrc16CcittFalse(String input) {
    final bytes = utf8.encode(input);
    var crc = 0xFFFF;
    for (final b in bytes) {
      crc ^= (b & 0xFF) << 8;
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  static bool isValidEmvCoPayload(String? payload) {
    final s = (payload ?? '').trim();
    if (s.length < 24 || !s.startsWith('000201')) return false;
    if (!s.contains('6304') || s.length < 8) return false;
    final body = s.substring(0, s.length - 4);
    final crc = s.substring(s.length - 4).toUpperCase();
    return body.endsWith('6304') && computeCrc16CcittFalse(body) == crc;
  }

  static String buildPayload({
    required String bankBin,
    required String accountNumber,
    double? amount,
    String? addInfo,
  }) {
    final cleanBin = normalizeBankBin(bankBin);
    final cleanAcc = normalizeAccountNumber(accountNumber);
    if (cleanAcc.isEmpty) return '';

    final roundedAmount = (amount != null && amount >= 1) ? amount.round() : null;

    final beneficiaryOrg = _tlv('00', cleanBin) + _tlv('01', cleanAcc);
    final consumerAccountInfo = _tlv('00', _napasGuid) +
        _tlv('01', beneficiaryOrg) +
        _tlv('02', _napasServiceCode);

    final sb = StringBuffer()
      ..write(_tlv('00', '01'))
      ..write(_tlv('01', roundedAmount != null ? '12' : '11'))
      ..write(_tlv('38', consumerAccountInfo))
      ..write(_tlv('53', _currencyVnd));
    if (roundedAmount != null) {
      sb.write(_tlv('54', roundedAmount.toString()));
    }
    sb.write(_tlv('58', _countryVn));

    final cleanInfo = normalizeAddInfo(addInfo);
    if (cleanInfo.isNotEmpty) {
      sb.write(_tlv('62', _tlv('08', cleanInfo)));
    }

    sb.write('6304');
    final crc = computeCrc16CcittFalse(sb.toString());
    sb.write(crc);
    return sb.toString();
  }
}
