import 'package:uuid/uuid.dart';

/// Generates random UUID v4 strings used as local primary keys.
///
/// Wrapped in a class so tests can substitute predictable IDs.
/// For `request_queue` rows the ID doubles as the idempotency key: the same ID
/// is sent on every retry so a server can ignore duplicates.
class IdGenerator {
  IdGenerator({Uuid? uuid}) : _uuid = uuid ?? Uuid();

  final Uuid _uuid;

  String newId() => _uuid.v4();
}
