import 'dart:convert';
import 'dart:typed_data';

import '../../registration/domain/registration_models.dart';

/// Converts [MedicalInfo] to/from bytes (UTF-8 JSON) before encryption.
/// The payload carries its own version so the format can evolve.
class MedicalInfoCodec {
  MedicalInfoCodec._();

  static const int version = 1;

  static Uint8List encode(MedicalInfo info) => Uint8List.fromList(utf8.encode(
        jsonEncode({
          'v': version,
          'bloodType': info.bloodType?.name,
          'conditions': info.conditions,
          'allergies': info.allergies,
          'medications': info.medications,
          'specialNeeds': info.specialNeeds,
          'declinedToProvide': info.declinedToProvide,
        }),
      ));

  /// Throws [FormatException] on malformed or newer-than-known payloads.
  static MedicalInfo decode(Uint8List bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Medical payload is not an object.');
    }
    final v = json['v'];
    if (v is! int || v > version) {
      throw const FormatException('Unsupported medical payload version.');
    }
    String text(String key) {
      final value = json[key];
      return value is String ? value : '';
    }

    final bloodName = json['bloodType'];
    BloodType? blood;
    for (final b in BloodType.values) {
      if (b.name == bloodName) blood = b;
    }

    return MedicalInfo(
      bloodType: blood,
      conditions: text('conditions'),
      allergies: text('allergies'),
      medications: text('medications'),
      specialNeeds: text('specialNeeds'),
      declinedToProvide: json['declinedToProvide'] == true,
    );
  }
}
