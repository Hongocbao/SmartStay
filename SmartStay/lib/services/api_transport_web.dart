import 'dart:async';
import 'dart:convert';
// Conditional-import web transport uses dart:html until migrated to package:web, plus dart:js_interop for WASM-safe JS bridges.
// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'api_response.dart';
import 'webrtc_call_service.dart';

Future<ApiResponse> sendApiRequest({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  Duration? timeout,
}) async {
  final completer = Completer<ApiResponse>();
  final xhr = html.HttpRequest();
  xhr.open(method, uri.toString());
  final effectiveTimeout = timeout ?? const Duration(seconds: 15);
  xhr.timeout = effectiveTimeout.inMilliseconds;
  headers.forEach(xhr.setRequestHeader);

  xhr.onLoad.listen((_) {
    if (!completer.isCompleted) {
      completer.complete(ApiResponse(xhr.status ?? 0, xhr.responseText ?? ''));
    }
  });

  xhr.onError.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('Network error'));
    }
  });

  xhr.onTimeout.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(TimeoutException('Request timeout'));
    }
  });

  xhr.send(body);
  return completer.future;
}

Future<PickedImageFile?> pickMediaFile({
  bool acceptVideo = false,
  bool useCamera = false,
}) async {
  final input = html.FileUploadInputElement()
    ..accept = acceptVideo
        ? 'video/*'
        : 'image/png,image/jpeg,image/webp,image/gif';
  if (useCamera) {
    input.setAttribute('capture', 'environment');
  }
  input.click();
  await input.onChange.first;
  final files = input.files;
  if (files == null || files.isEmpty) return null;

  final file = files.first;
  final mime = file.type.isNotEmpty
      ? file.type
      : (acceptVideo ? 'video/mp4' : 'image/jpeg');

  if (acceptVideo) {
    final completer = Completer<PickedImageFile?>();
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      if (!completer.isCompleted) {
        Uint8List? rawBytes;
        final res = reader.result;
        if (res is ByteBuffer) {
          rawBytes = res.asUint8List();
        } else if (res is Uint8List) {
          rawBytes = res;
        }
        final objectUrl = html.Url.createObjectUrlFromBlob(file);
        completer.complete(
          PickedImageFile(
            fileName: file.name,
            dataUrl: objectUrl,
            bytes: rawBytes,
            mimeType: mime,
          ),
        );
      }
    });
    reader.onError.listen((_) {
      if (!completer.isCompleted) {
        final objectUrl = html.Url.createObjectUrlFromBlob(file);
        completer.complete(
          PickedImageFile(
            fileName: file.name,
            dataUrl: objectUrl,
            mimeType: mime,
          ),
        );
      }
    });
    reader.readAsArrayBuffer(file);
    return completer.future;
  }

  final completer = Completer<PickedImageFile?>();
  final reader = html.FileReader();
  reader.onLoadEnd.listen((_) {
    if (!completer.isCompleted) {
      final result = reader.result;
      completer.complete(
        result is String
            ? PickedImageFile(
                fileName: file.name,
                dataUrl: result,
                mimeType: mime,
              )
            : null,
      );
    }
  });
  reader.onError.listen((_) {
    if (!completer.isCompleted) {
      completer.complete(null);
    }
  });
  reader.readAsDataUrl(file);
  return completer.future;
}

Future<PickedImageFile?> pickImageFile() => pickMediaFile(acceptVideo: false);

Future<List<PickedImageFile>> pickMultipleImageFiles() async {
  final input = html.FileUploadInputElement()
    ..accept = 'image/png,image/jpeg,image/webp,image/gif'
    ..multiple = true;
  input.click();
  await input.onChange.first;
  final files = input.files;
  if (files == null || files.isEmpty) return [];

  final results = <PickedImageFile>[];
  for (final file in files) {
    final mime = file.type.isNotEmpty ? file.type : 'image/jpeg';
    final completer = Completer<PickedImageFile?>();
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      if (!completer.isCompleted) {
        final result = reader.result;
        completer.complete(
          result is String
              ? PickedImageFile(
                  fileName: file.name,
                  dataUrl: result,
                  mimeType: mime,
                )
              : null,
        );
      }
    });
    reader.onError.listen((_) {
      if (!completer.isCompleted) completer.complete(null);
    });
    reader.readAsDataUrl(file);
    final picked = await completer.future;
    if (picked != null) results.add(picked);
  }
  return results;
}

Future<PickedImageFile?> recordVideoFromCamera() async {
  try {
    final cap = _windowGlobalObj('SmartStayMediaCapture');
    if (cap != null) {
      final promise = cap.callMethod<JSPromise<JSAny?>>(
        'recordVideoWithOverlay'.toJS,
      );
      final dartRes = (await promise.toDart)?.dartify();
      if (dartRes is Map) {
        final map = Map<String, dynamic>.from(dartRes);
        final fileName = (map['fileName'] ?? 'video_tour.webm').toString();
        final mimeType = (map['mimeType'] ?? 'video/webm').toString();
        final dataUrl = (map['dataUrl'] ?? '').toString();
        final b64 = (map['base64'] ?? '').toString();
        Uint8List? bytes;
        if (b64.isNotEmpty) {
          try {
            bytes = base64Decode(b64);
          } catch (_) {}
        }
        return PickedImageFile(
          fileName: fileName,
          dataUrl: dataUrl,
          bytes: bytes,
          mimeType: mimeType,
        );
      }
      return null;
    }
  } catch (_) {}
  return pickMediaFile(acceptVideo: true, useCamera: true);
}

Future<String?> pickImageDataUrl() async => (await pickImageFile())?.dataUrl;

void writeLocalStorage(String key, String value) {
  try {
    html.window.localStorage[key] = value;
  } catch (_) {}
}

String? readLocalStorage(String key) {
  try {
    return html.window.localStorage[key];
  } catch (_) {
    return null;
  }
}

void removeLocalStorage(String key) {
  try {
    html.window.localStorage.remove(key);
  } catch (_) {}
}

String readUrlHash() {
  try {
    return html.window.location.hash;
  } catch (_) {
    return '';
  }
}

void writeUrlHash(String hash) {
  try {
    final normalized = hash.trim();
    final path = html.window.location.pathname ?? '/';
    final search = html.window.location.search ?? '';
    if (normalized.isEmpty) {
      if (html.window.location.hash.isNotEmpty) {
        html.window.history.replaceState(null, '', '$path$search');
      }
      return;
    }
    final target = normalized.startsWith('#') ? normalized : '#$normalized';
    if (html.window.location.hash != target) {
      html.window.history.replaceState(null, '', '$path$search$target');
    }
  } catch (_) {}
}

void resetTransportMemoryForTest() {}

JSObject? _windowGlobalObj(String propName) {
  try {
    final val = globalContext.getProperty<JSAny?>(propName.toJS);
    return (val != null && val.isA<JSObject>()) ? val as JSObject : null;
  } catch (_) {
    return null;
  }
}

void rtcStartRingtone() {
  // Ringtone playback is handled by Flutter UI where an explicit user gesture exists.
}

void rtcStopRingtone() {
  // No legacy signaling script is loaded in the secure call flow.
}

Future<bool> rtcPrepareLocalMedia(bool isVideo, String label) async {
  return WebRtcCallService().prepareLocalMedia(isVideo, label);
}

Future<void> rtcStartCallerPeer(String metaJson) async {
  await WebRtcCallService().startCallerPeer(metaJson);
}

Future<void> rtcStartCalleePeer(String metaJson) async {
  await WebRtcCallService().startCalleePeer(metaJson);
}

Future<void> rtcHandleSignal(String packetJson) async {
  await WebRtcCallService().handleRemoteSignal(packetJson);
}

void rtcSetMic(bool enabled) {
  WebRtcCallService().setMicEnabled(enabled);
}

void rtcSetCam(bool enabled) {
  WebRtcCallService().setCamEnabled(enabled);
}

void rtcHangup() {
  unawaited(WebRtcCallService().hangup());
}

Future<Map<String, dynamic>?> analyzeMeterImageOcr({
  required String dataUrl,
  required String meterType,
  required int previousReading,
  required String apiBaseUrl,
  String? authToken,
  bool clientOnly = false,
}) async {
  try {
    final ocrObj = _windowGlobalObj('SmartStayMeterOcr');
    if (ocrObj == null) return null;
    final promise = clientOnly
        ? ocrObj.callMethodVarArgs<JSPromise<JSAny?>>(
            'runClientVisionOcr'.toJS,
            [dataUrl.toJS, meterType.toJS, previousReading.toJS],
          )
        : ocrObj
              .callMethodVarArgs<JSPromise<JSAny?>>('analyzeMeterImage'.toJS, [
                dataUrl.toJS,
                meterType.toJS,
                previousReading.toJS,
                apiBaseUrl.toJS,
                (authToken ?? '').toJS,
              ]);
    final dartRes = (await promise.toDart)?.dartify();
    if (dartRes is! Map) return null;
    final map = Map<String, dynamic>.from(dartRes);
    final readingProp = map['reading'];
    if (readingProp is! num) return null;
    final altProp = map['alternativeReading'];
    final confProp = map['confidence'];
    return <String, dynamic>{
      'success': map['success'] == true,
      'provider': map['provider']?.toString() ?? '',
      'meterType': map['meterType']?.toString() ?? meterType,
      'rawText': map['rawText']?.toString() ?? '',
      'reading': readingProp.toInt(),
      'alternativeReading': altProp is num ? altProp.toInt() : null,
      'hasRedDecimalDigit': map['hasRedDecimalDigit'] == true,
      'meterStyle': map['meterStyle']?.toString() ?? '',
      'confidence': confProp is num ? confProp.toDouble() : null,
      'note': map['note']?.toString() ?? '',
    };
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> getPwaInstallState() {
  try {
    final obj = _windowGlobalObj('SmartStayPwaInstall');
    if (obj != null) {
      final raw = obj.callMethodVarArgs<JSAny?>('getState'.toJS, const [])?.dartify();
      if (raw is Map) {
        final m = Map<String, dynamic>.from(raw);
        return <String, dynamic>{
          'canPrompt': m['canPrompt'] == true,
          'isStandalone': m['isStandalone'] == true,
          'platform': (m['platform'] ?? 'other').toString(),
          'isSafari': m['isSafari'] == true,
        };
      }
    }
  } catch (_) {}
  final ua = (html.window.navigator.userAgent).toLowerCase();
  String platform = 'other';
  if (ua.contains('iphone') || ua.contains('ipad') || ua.contains('ipod')) {
    platform = 'ios';
  } else if (ua.contains('android')) {
    platform = 'android';
  } else if (ua.contains('win')) {
    platform = 'windows';
  } else if (ua.contains('mac')) {
    platform = 'macos';
  } else if (ua.contains('linux')) {
    platform = 'linux';
  }
  return <String, dynamic>{
    'canPrompt': false,
    'isStandalone': false,
    'platform': platform,
    'isSafari': ua.contains('safari') && !ua.contains('chrome') && !ua.contains('crios'),
  };
}

Future<String> triggerPwaInstall() async {
  try {
    final obj = _windowGlobalObj('SmartStayPwaInstall');
    if (obj == null) return 'unavailable';
    final promise = obj.callMethodVarArgs<JSPromise<JSAny?>>(
      'promptInstall'.toJS,
      const [],
    );
    final res = (await promise.toDart)?.dartify();
    return res?.toString() ?? 'unavailable';
  } catch (_) {
    return 'unavailable';
  }
}

void openExternalUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return;
  try {
    html.window.open(trimmed, '_blank');
  } catch (_) {
    try {
      final anchor = html.AnchorElement(href: trimmed)
        ..target = '_blank'
        ..rel = 'noopener noreferrer';
      anchor.click();
    } catch (_) {}
  }
}
