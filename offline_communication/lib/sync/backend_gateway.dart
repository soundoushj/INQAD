import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../database/message_dao.dart';
import '../models/emergency_message.dart';
import '../security/encryption_service.dart';

/// Result of one upload round.
class GatewayReport {
  const GatewayReport({
    this.accepted = 0,
    this.duplicate = 0,
    this.rejected = 0,
    this.detailsSent = 0,
  });

  final int accepted, duplicate, rejected, detailsSent;
  int get delivered => accepted + duplicate;

  @override
  String toString() => 'accepted $accepted, already on server $duplicate, '
      'rejected $rejected${detailsSent > 0 ? ', details $detailsSent' : ''}';
}

/// HTTP error from the INQAD server (status and its `code`).
class GatewayHttpException implements Exception {
  GatewayHttpException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'HTTP $status $code: $message';
}

/// Bridge between the BLE mesh and the INQAD server (`/api/v1`).
///
/// Any phone that has internet (victim, relay or rescue) uploads the sealed
/// messages it holds to `POST /sos/mesh`, exactly as stored
/// (`EmergencyMessage.toJson()`; no plaintext leaves the phone). Messages the
/// server confirmed are marked stored (never delivered) and not re-uploaded.
/// A rescue phone (signed in with an APC admin account) also uploads the
/// decrypted location and needs to `POST /sos/{id}/details`.
///
/// Delivery stays honest: `delivered` is only ever set from a rescue receipt
/// that verified (BLE path). A server acceptance means "the next hop saved
/// it", i.e. `stored`, so the message keeps travelling to the rescue team;
/// it is remembered in [serverConfirmed] and not uploaded again.
class BackendGateway {
  /// Message ids the INQAD server confirmed storing (this app run).
  static final serverConfirmed = <String>{};
  static final _detailsSent = <String>{};

  BackendGateway({
    required String baseUrl,
    required this.accessToken,
    MessageDao? dao,
    HttpClient? client,
    this.timeout = const Duration(seconds: 20),
  })  : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _dao = dao ?? MessageDao(),
        _client = client ?? HttpClient();

  /// e.g. `https://api.example.dz/api/v1`
  final String baseUrl;

  /// Returns a valid Bearer token (the caller refreshes it if needed).
  final Future<String?> Function() accessToken;
  final Duration timeout;
  final MessageDao _dao;
  final HttpClient _client;

  /// True when the server answers `/health`.
  Future<bool> isReachable() async {
    try {
      final r = await _send('GET', '/health', auth: false,
          wait: const Duration(seconds: 5));
      return r.status == 200;
    } catch (_) {
      return false;
    }
  }

  /// Links this phone's mesh identity to the signed-in account (idempotent).
  Future<void> linkDevice(String userId, {String platform = 'android'}) async {
    final r = await _send('POST', '/devices', body: {
      'public_key': await EncryptionService.deviceId(),
      'signature': await EncryptionService.signDeviceChallenge(userId),
      'platform': platform,
    });
    if (r.status != 200 && r.status != 201) throw r.error();
  }

  /// Uploads every sealed message that is not delivered yet (50 per call).
  Future<GatewayReport> uploadPending() async {
    await _dao.deleteExpiredMessages();
    final now = DateTime.now().toUtc();
    final waiting = (await _dao.getAllMessages())
        .where((m) =>
            m.sealed != null &&
            m.status != MessageStatus.delivered &&
            m.status != MessageStatus.expired &&
            !serverConfirmed.contains(m.id) &&
            m.expiresAt.isAfter(now))
        .toList();
    var accepted = 0, duplicate = 0, rejected = 0;
    for (var i = 0; i < waiting.length; i += 50) {
      final batch = waiting.skip(i).take(50).toList();
      final r = await _send('POST', '/sos/mesh', body: {
        'messages': [
          for (final m in batch)
            {
              ...m.toJson(),
              if (await _dao.receiptOf(m.id) case final String receipt)
                'receipt': receipt,
            }
        ],
      });
      if (r.status != 200) throw r.error();
      for (final res in (r.json['results'] as List).cast<Map>()) {
        final id = res['id'] as String;
        switch (res['status']) {
          case 'accepted':
            accepted++;
            await _markServerConfirmed(id);
          case 'duplicate':
            duplicate++;
            await _markServerConfirmed(id);
          default:
            rejected++;
            final reason = res['reason'] as String?;
            // Permanent problems: stop relaying a message no one can accept.
            if (reason == 'expired' || reason == 'id conflict') {
              await _dao.updateMessageStatus(id, MessageStatus.expired);
            }
        }
      }
    }
    return GatewayReport(
        accepted: accepted, duplicate: duplicate, rejected: rejected);
  }

  Future<void> _markServerConfirmed(String id) async {
    serverConfirmed.add(id);
    if (await _dao.statusOf(id) == MessageStatus.pending) {
      await _dao.updateMessageStatus(id, MessageStatus.stored);
    }
  }

  /// Rescue phone only: decrypts what it holds and uploads location + needs.
  /// Returns how many were sent. Requires an APC admin account.
  Future<int> uploadRescueDetails() async {
    // Authorization: only the phone holding the pinned rescue keys.
    if (!await EncryptionService.isRescuePhone()) return 0;
    var sent = 0;
    for (final m in await _dao.getAllMessages()) {
      if (m.sealed == null ||
          !serverConfirmed.contains(m.id) ||
          _detailsSent.contains(m.id)) {
        continue;
      }
      final open = await EncryptionService.reveal(m);
      if (open == null) continue;
      final r = await _send('POST', '/sos/${m.id}/details', body: {
        'latitude': open.latitude,
        'longitude': open.longitude,
        'needs': [for (final n in open.needs) n.name],
        if (await EncryptionService.receiptIfRescue(m.id) case final String receipt)
          'receipt': receipt,
      });
      if (r.status == 200) {
        sent++;
        _detailsSent.add(m.id);
      }
      if (r.status == 401 || r.status == 403) throw r.error();
    }
    return sent;
  }

  /// Upload what is waiting; a rescue phone then adds the decrypted details.
  Future<GatewayReport> sync({bool rescue = false}) async {
    final report = await uploadPending();
    if (!rescue) return report;
    return GatewayReport(
      accepted: report.accepted,
      duplicate: report.duplicate,
      rejected: report.rejected,
      detailsSent: await uploadRescueDetails(),
    );
  }

  void close() => _client.close(force: true);

  Future<_Reply> _send(String method, String path,
      {Object? body, bool auth = true, Duration? wait}) async {
    final req = await _client
        .openUrl(method, Uri.parse('$baseUrl$path'))
        .timeout(wait ?? timeout);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (auth) {
      final token = await accessToken();
      if (token == null) {
        throw GatewayHttpException(401, 'not_authenticated', 'Sign in first.');
      }
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close().timeout(wait ?? timeout);
    final text = await utf8.decodeStream(res).timeout(wait ?? timeout);
    Object? data;
    try {
      data = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {}
    return _Reply(res.statusCode, data);
  }
}

class _Reply {
  _Reply(this.status, this.data);

  final int status;
  final Object? data;

  Map<String, dynamic> get json =>
      data is Map<String, dynamic> ? data as Map<String, dynamic> : const {};

  GatewayHttpException error() => GatewayHttpException(
      status,
      json['code'] as String? ?? 'http_$status',
      json['message'] as String? ?? 'Request failed');
}
