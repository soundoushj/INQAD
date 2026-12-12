/// Type of an offline request waiting to be sent.
enum QueueRequestType {
  sos('sos'),
  aidRequest('aid_request');

  const QueueRequestType(this.dbValue);
  final String dbValue;
}

/// Delivery state of a queued request.
enum QueueStatus {
  pending('pending'),
  sending('sending'),
  sent('sent'),
  failed('failed');

  const QueueStatus(this.dbValue);
  final String dbValue;
}

/// Schema of the local SQLite database (current version: see [version]).
///
/// Conventions:
/// - Primary keys are UUID v4 strings (see `IdGenerator`).
/// - Timestamps are INTEGER = milliseconds since epoch, UTC.
/// - Dates of birth are TEXT `YYYY-MM-DD`.
/// - SENSITIVE medical data is only ever stored as an AES-GCM ciphertext blob
///   (`medical_profile.ciphertext`); the key lives in the Android Keystore via
///   flutter_secure_storage. Never add plaintext medical columns.
class DbSchema {
  DbSchema._();

  static const int version = 4;

  // Tables
  static const String profileTable = 'beneficiary_profile';
  static const String familyMembersTable = 'family_members';
  static const String requestQueueTable = 'request_queue';
  static const String medicalProfileTable = 'medical_profile';
  static const String emergencyContactsTable = 'emergency_contacts';

  static String _inList(Iterable<String> values) =>
      values.map((v) => "'$v'").join(', ');

  static final String _typeList =
      _inList(QueueRequestType.values.map((e) => e.dbValue));
  static final String _statusList =
      _inList(QueueStatus.values.map((e) => e.dbValue));

  /// Version 1 statements. Frozen: never edit, add a migration instead.
  /// The upgrade tests also use this to build a genuine v1 database.
  static List<String> get baseStatements => [
        '''
CREATE TABLE $profileTable (
  id TEXT PRIMARY KEY,
  phone TEXT NOT NULL,
  full_name TEXT NOT NULL,
  date_of_birth TEXT NOT NULL,
  gender TEXT NOT NULL,
  nationality TEXT NOT NULL,
  email TEXT NOT NULL DEFAULT '',
  id_number TEXT NOT NULL DEFAULT '',
  members_count INTEGER NOT NULL DEFAULT 1 CHECK (members_count >= 1),
  children_count INTEGER NOT NULL DEFAULT 0 CHECK (children_count >= 0),
  elderly_count INTEGER NOT NULL DEFAULT 0 CHECK (elderly_count >= 0),
  disabilities_count INTEGER NOT NULL DEFAULT 0 CHECK (disabilities_count >= 0),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)''',
        '''
CREATE TABLE $familyMembersTable (
  id TEXT PRIMARY KEY,
  profile_id TEXT NOT NULL
    REFERENCES $profileTable(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  relationship TEXT NOT NULL,
  age INTEGER NOT NULL CHECK (age >= 0 AND age <= 120),
  note TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
)''',
        'CREATE INDEX idx_family_members_profile ON $familyMembersTable(profile_id)',
        '''
CREATE TABLE $requestQueueTable (
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL CHECK (type IN ($_typeList)),
  payload TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ($_statusList)),
  attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  last_error TEXT,
  latitude REAL,
  longitude REAL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  next_attempt_at INTEGER,
  sent_at INTEGER
)''',
        'CREATE INDEX idx_request_queue_status ON $requestQueueTable(status, created_at)',
      ];

  /// Everything `onCreate` runs for a brand-new database: v1 plus every
  /// migration up to [version].
  static List<String> get createStatements => [
        ...baseStatements,
        for (var v = 2; v <= version; v++) ...?migrations[v],
      ];

  /// v2 (Task 2.2): encrypted medical data. One row per profile; the only
  /// payload column is an opaque ciphertext blob.
  static const String _medicalProfileV2 = '''
CREATE TABLE $medicalProfileTable (
  profile_id TEXT PRIMARY KEY
    REFERENCES $profileTable(id) ON DELETE CASCADE,
  ciphertext BLOB NOT NULL,
  updated_at INTEGER NOT NULL
)''';

  /// v3: personal emergency contacts (plain text, like the profile's name and
  /// phone; they are not medical data).
  static const String _emergencyContactsV3 = '''
CREATE TABLE $emergencyContactsTable (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  relationship TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
)''';

  /// v4: wilaya and commune of the beneficiary (used by the server to route
  /// SOS alerts and requests to the right municipality / APC).
  static const List<String> _profilePlaceV4 = [
    "ALTER TABLE $profileTable ADD COLUMN wilaya TEXT NOT NULL DEFAULT ''",
    "ALTER TABLE $profileTable ADD COLUMN commune TEXT NOT NULL DEFAULT ''",
  ];

  /// Migrations: key = target version, value = statements to run when
  /// upgrading to it. Never edit an entry once released.
  static const Map<int, List<String>> migrations = {
    2: [_medicalProfileV2],
    3: [_emergencyContactsV3],
    4: _profilePlaceV4,
  };
}
