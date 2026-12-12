import 'dart:convert';
import 'dart:io';

import '../protocol/models/relief_package.dart';

typedef DetailedPackageRecord = ({
  ReliefPackage package,
  List<PackageTrackingEvent> history,
  List<PackageDistributionEvent> distributions,
});

/// Lightweight HTTP REST client syncing offline SQLite package state with the
/// bitmsg FastAPI + SQLite Relief Package backend.
class PackageApiClient {
  static const String defaultBaseUrl = 'http://127.0.0.1:8000';

  String _baseUrl;
  final Duration timeout;
  final HttpClient Function() _httpClientFactory;

  PackageApiClient({
    String? baseUrl,
    this.timeout = const Duration(seconds: 2),
    HttpClient Function()? httpClientFactory,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl),
        _httpClientFactory = httpClientFactory ?? HttpClient.new;

  String get baseUrl => _baseUrl;

  void setBaseUrl(String rawUrl) {
    _baseUrl = _normalizeBaseUrl(rawUrl);
  }

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  Future<bool> checkHealth() async {
    try {
      final res = await _requestJson('GET', '/health');
      return res['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  Future<void> syncPackageBundle({
    required ReliefPackage package,
    required List<PackageTrackingEvent> history,
    required List<PackageDistributionEvent> distributions,
  }) async {
    await _requestJson(
      'POST',
      '/api/packages/sync',
      body: {
        'package': package.toMap(),
        'historyEvents': history.map((e) => e.toMap()).toList(),
        'distributionEvents': distributions.map((e) => e.toMap()).toList(),
      },
    );
  }

  Future<List<DetailedPackageRecord>> fetchAllDetailed() async {
    final json = await _requestJson(
      'GET',
      '/api/packages?include_details=true',
    );
    final rawList = json['packages'];
    if (rawList is! List) return const [];
    final out = <DetailedPackageRecord>[];
    for (final entry in rawList) {
      if (entry is Map<String, dynamic>) {
        out.add(_parseDetailMap(entry));
      }
    }
    return out;
  }

  Future<DetailedPackageRecord?> scanQr(String rawCode) async {
    final encoded = Uri.encodeQueryComponent(rawCode.trim());
    try {
      final json = await _requestJson('GET', '/api/packages/scan?code=$encoded');
      return _parseDetailMap(json);
    } on PackageApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  DetailedPackageRecord _parseDetailMap(Map<String, dynamic> map) {
    final pkg = ReliefPackage.fromMap(map['package'] as Map<String, dynamic>);
    final histList = (map['history'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PackageTrackingEvent.fromMap)
        .toList();
    final distList = (map['distributions'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PackageDistributionEvent.fromMap)
        .toList();
    return (package: pkg, history: histList, distributions: distList);
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String pathAndQuery, {
    Map<String, dynamic>? body,
  }) async {
    final client = _httpClientFactory();
    client.connectionTimeout = timeout;
    try {
      final uri = Uri.parse('$_baseUrl$pathAndQuery');
      final request = await client.openUrl(method, uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close().timeout(timeout);
      final rawBody = await response.transform(utf8.decoder).join().timeout(timeout);
      final decoded = rawBody.isNotEmpty ? jsonDecode(rawBody) : <String, dynamic>{};
      final map = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{'data': decoded};

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message =
            map['error']?.toString() ?? 'Backend HTTP ${response.statusCode}';
        throw PackageApiException(response.statusCode, message);
      }
      return map;
    } finally {
      client.close(force: true);
    }
  }
}

class PackageApiException implements Exception {
  final int statusCode;
  final String message;

  const PackageApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}
