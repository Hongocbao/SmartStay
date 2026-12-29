import 'api_transport_io.dart'
    if (dart.library.html) 'api_transport_web.dart' as transport;
import 'api_response.dart';

export 'api_response.dart';

typedef DebugApiRequestHandler =
    Future<ApiResponse> Function({
      required String method,
      required Uri uri,
      required Map<String, String> headers,
      String? body,
      Duration? timeout,
    });

/// Optional hook for unit/widget tests to stub HTTP responses cleanly.
DebugApiRequestHandler? debugApiRequestOverride;

Future<ApiResponse> sendApiRequest({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  Duration? timeout,
}) {
  final override = debugApiRequestOverride;
  if (override != null) {
    return override(
      method: method,
      uri: uri,
      headers: headers,
      body: body,
      timeout: timeout,
    );
  }
  return transport.sendApiRequest(
    method: method,
    uri: uri,
    headers: headers,
    body: body,
    timeout: timeout,
  );
}

Future<PickedImageFile?> pickMediaFile({
  bool acceptVideo = false,
  bool useCamera = false,
}) => transport.pickMediaFile(
  acceptVideo: acceptVideo,
  useCamera: useCamera,
);

Future<List<PickedImageFile>> pickMultipleImageFiles() =>
    transport.pickMultipleImageFiles();

Future<PickedImageFile?> recordVideoFromCamera() =>
    transport.recordVideoFromCamera();

Future<PickedImageFile?> pickImageFile() => transport.pickImageFile();

Future<String?> pickImageDataUrl() => transport.pickImageDataUrl();

void writeLocalStorage(String key, String value) =>
    transport.writeLocalStorage(key, value);

String? readLocalStorage(String key) => transport.readLocalStorage(key);

void removeLocalStorage(String key) => transport.removeLocalStorage(key);

String readUrlHash() => transport.readUrlHash();

void writeUrlHash(String hash) => transport.writeUrlHash(hash);

void resetTransportMemoryForTest() => transport.resetTransportMemoryForTest();

void rtcStartRingtone() => transport.rtcStartRingtone();
void rtcStopRingtone() => transport.rtcStopRingtone();
Future<bool> rtcPrepareLocalMedia(bool isVideo, String label) =>
    transport.rtcPrepareLocalMedia(isVideo, label);
Future<void> rtcStartCallerPeer(String metaJson) =>
    transport.rtcStartCallerPeer(metaJson);
Future<void> rtcStartCalleePeer(String metaJson) =>
    transport.rtcStartCalleePeer(metaJson);
Future<void> rtcHandleSignal(String packetJson) =>
    transport.rtcHandleSignal(packetJson);
void rtcSetMic(bool enabled) => transport.rtcSetMic(enabled);
void rtcSetCam(bool enabled) => transport.rtcSetCam(enabled);
void rtcHangup() => transport.rtcHangup();

Future<Map<String, dynamic>?> analyzeMeterImageOcr({
  required String dataUrl,
  required String meterType,
  required int previousReading,
  required String apiBaseUrl,
  String? authToken,
  bool clientOnly = false,
}) => transport.analyzeMeterImageOcr(
  dataUrl: dataUrl,
  meterType: meterType,
  previousReading: previousReading,
  apiBaseUrl: apiBaseUrl,
  authToken: authToken,
  clientOnly: clientOnly,
);

Map<String, dynamic> getPwaInstallState() => transport.getPwaInstallState();

Future<String> triggerPwaInstall() => transport.triggerPwaInstall();

void openExternalUrl(String url) => transport.openExternalUrl(url);
