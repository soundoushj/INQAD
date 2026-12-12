import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

enum MessageType { sos, aidRequest }

enum Severity { low, medium, high, critical }

enum Need { medical, water, food, shelter }

enum MessageStatus { pending, stored, delivered, expired }

class EmergencyMessage {
  const EmergencyMessage({
    required this.id,
    required this.senderId,
    required this.type,
    required this.latitude,
    required this.longitude,
    required this.severity,
    required this.needs,
    required this.createdAt,
    required this.expiresAt,
    required this.hopCount,
    required this.status,
    this.sealed,
    this.signature,
  });

  /// A new message. Leave latitude/longitude null if GPS is unavailable.
  factory EmergencyMessage.create({
    required String senderId,
    required MessageType type,
    required Severity severity,
    required Set<Need> needs,
    double? latitude,
    double? longitude,
    Duration lifetime = const Duration(hours: 24),
  }) {
    final now = DateTime.now().toUtc();
    return EmergencyMessage(
      id: const Uuid().v4(),
      senderId: senderId,
      type: type,
      latitude: latitude,
      longitude: longitude,
      severity: severity,
      needs: needs,
      createdAt: now,
      expiresAt: now.add(lifetime),
      hopCount: 0,
      status: MessageStatus.pending,
    );
  }

  /// Throws if a field is missing or has the wrong type.
  factory EmergencyMessage.fromJson(Map<String, dynamic> json) {
    DateTime date(String key) =>
        DateTime.fromMillisecondsSinceEpoch(json[key] as int, isUtc: true);
    return EmergencyMessage(
      id: json['id'] as String,
      senderId: json['senderId'] as String,
      type: MessageType.values.byName(json['type'] as String),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      severity: Severity.values.byName(json['severity'] as String),
      needs: {
        for (final need in json['needs'] as List<dynamic>)
          Need.values.byName(need as String),
      },
      createdAt: date('createdAt'),
      expiresAt: date('expiresAt'),
      hopCount: json['hopCount'] as int,
      status: MessageStatus.values.byName(json['status'] as String),
      sealed: json['sealed'] as String?,
      signature: json['signature'] as String?,
    );
  }

  factory EmergencyMessage.decode(Uint8List bytes) => EmergencyMessage.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);

  final String id;
  final String senderId;
  final MessageType type;
  final double? latitude;
  final double? longitude;
  final Severity severity;
  final Set<Need> needs;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int hopCount;
  final MessageStatus status;

  /// Encrypted location and needs (base64).
  final String? sealed;

  /// Sender's signature (base64).
  final String? signature;

  /// Higher is more urgent: every SOS goes before any aid request.
  int get priority => (type == MessageType.sos ? 10 : 0) + severity.index;

  EmergencyMessage copyWith(
          {int? hopCount, MessageStatus? status, String? signature}) =>
      EmergencyMessage(
        id: id,
        senderId: senderId,
        type: type,
        latitude: latitude,
        longitude: longitude,
        severity: severity,
        needs: needs,
        createdAt: createdAt,
        expiresAt: expiresAt,
        hopCount: hopCount ?? this.hopCount,
        status: status ?? this.status,
        sealed: sealed,
        signature: signature ?? this.signature,
      );

  /// Removes the readable details, keeping only the encrypted version.
  EmergencyMessage hide(String encrypted) => EmergencyMessage(
        id: id,
        senderId: senderId,
        type: type,
        latitude: null,
        longitude: null,
        severity: severity,
        needs: const {},
        createdAt: createdAt,
        expiresAt: expiresAt,
        hopCount: hopCount,
        status: status,
        sealed: encrypted,
      );

  /// A readable copy for display on the rescue phone. Never forward it.
  EmergencyMessage reveal(Map<String, dynamic> details) =>
      EmergencyMessage.fromJson({...toJson(), ...details, 'sealed': null});

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderId': senderId,
        'type': type.name,
        'latitude': latitude,
        'longitude': longitude,
        'severity': severity.name,
        'needs': [for (final need in needs) need.name],
        'createdAt': createdAt.millisecondsSinceEpoch,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'hopCount': hopCount,
        'status': status.name,
        'sealed': sealed,
        'signature': signature,
      };

  Uint8List encode() => utf8.encode(jsonEncode(toJson()));

  String get summary {
    final head = '${type.name.toUpperCase()} ${severity.name}';
    final shortId = 'id ${id.substring(0, 8)}';
    if (sealed != null) return '$head | details encrypted | $shortId';
    final place = latitude == null
        ? 'location unavailable'
        : '$latitude, $longitude';
    final wanted = needs.map((need) => need.name).join(', ');
    return '$head | needs: $wanted | $place | $shortId';
  }
}
