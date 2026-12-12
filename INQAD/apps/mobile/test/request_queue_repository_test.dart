import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/core/storage/db_schema.dart';
import 'package:connected_relief/core/utils/id_generator.dart';
import 'package:connected_relief/features/offline/data/local_request_queue_repository.dart';
import 'package:connected_relief/features/offline/domain/queue_payload_guard.dart';
import 'package:connected_relief/features/offline/domain/retry_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SeqIds extends IdGenerator {
  int _n = 0;
  @override
  String newId() => 'id-${_n++}';
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late LocalRequestQueueRepository queue;
  late DateTime now;

  const policy = RetryPolicy(
      maxAttempts: 3,
      baseDelay: Duration(seconds: 30),
      maxDelay: Duration(minutes: 2));

  setUp(() async {
    now = DateTime.utc(2026, 12, 11, 12);
    appDb = await AppDatabase.open(
        path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    queue = LocalRequestQueueRepository(
        db: appDb.db, ids: _SeqIds(), policy: policy, clock: () => now);
  });

  tearDown(() async => appDb.close());

  Future<String> addSos({String? id}) async => (await queue.enqueue(
          type: QueueRequestType.sos,
          payload: {'message': 'Need help'},
          id: id))
      .request
      .id;

  Future<String> addAid() async => (await queue.enqueue(
          type: QueueRequestType.aidRequest,
          payload: {'categories': ['food'], 'people': 4}))
      .request
      .id;

  /// Claims the next due request and fails it.
  Future<void> claimAndFail(String id, [String? error]) async {
    expect(await queue.markSending(id), isTrue);
    await queue.markFailed(id, error: error);
  }

  group('enqueue', () {
    test('stores a pending request with its payload and location', () async {
      final r = (await queue.enqueue(
        type: QueueRequestType.sos,
        payload: {'message': 'Need ambulance', 'nested': {'floor': 2}},
        latitude: 36.7892,
        longitude: 3.0485,
      ));
      expect(r.created, isTrue);
      final q = r.request;
      expect(q.id, 'id-0');
      expect(q.status, QueueStatus.pending);
      expect(q.attempts, 0);
      expect(q.payload['message'], 'Need ambulance');
      expect((q.payload['nested']! as Map)['floor'], 2);
      expect(q.latitude, 36.7892);
      expect(q.createdAt, now);
      expect(q.nextAttemptAt, isNull);
    });

    test('the same ID is never queued twice', () async {
      await queue.enqueue(
          type: QueueRequestType.sos, payload: {'message': 'first'}, id: 'dup');
      final again = await queue.enqueue(
          type: QueueRequestType.sos, payload: {'message': 'second'}, id: 'dup');
      expect(again.created, isFalse);
      expect(again.request.payload['message'], 'first');
      expect(await queue.list(), hasLength(1));
    });

    test('medical data in the payload is refused (key name only reported)',
        () async {
      for (final payload in <Map<String, Object?>>[
        {'bloodType': 'O+'},
        {'Blood_Type': 'O+'},
        {'profile': {'allergies': 'Penicillin'}},
        {'list': [{'medications': 'Albuterol'}]},
        {'medical-info': 'x'},
        {'special_needs': 'x'},
      ]) {
        await expectLater(
          queue.enqueue(type: QueueRequestType.sos, payload: payload),
          throwsA(isA<ArgumentError>().having(
              (e) => e.toString(), 'message',
              allOf(contains('medical data'), isNot(contains('Penicillin')),
                  isNot(contains('Albuterol'))))),
        );
      }
      expect(await queue.list(), isEmpty);
    });

    test('the guard accepts normal payloads', () {
      expect(
          QueuePayloadGuard.findForbiddenKey({
            'message': 'help',
            'categories': ['food', 'medical'],
            'people': 4,
            'urgency': 'urgent',
          }),
          isNull);
    });
  });

  group('claiming and delivery', () {
    test('SOS comes before aid requests, then oldest first', () async {
      final aid1 = await addAid();
      now = now.add(const Duration(seconds: 1));
      final aid2 = await addAid();
      now = now.add(const Duration(seconds: 1));
      final sos = await addSos();

      expect((await queue.nextPending())!.id, sos);
      await queue.markSending(sos);
      expect((await queue.nextPending())!.id, aid1);
      await queue.markSending(aid1);
      expect((await queue.nextPending())!.id, aid2);
    });

    test('nextPending is null when the queue is empty', () async {
      expect(await queue.nextPending(), isNull);
    });

    test('only one caller can claim a request', () async {
      final id = await addSos();
      expect(await queue.markSending(id), isTrue);
      expect(await queue.markSending(id), isFalse);
      expect((await queue.get(id))!.status, QueueStatus.sending);
    });

    test('markSent only works from sending and removes it from the queue',
        () async {
      final id = await addSos();
      expect(await queue.markSent(id), isFalse); // still pending
      await queue.markSending(id);
      expect(await queue.markSent(id), isTrue);
      final sent = (await queue.get(id))!;
      expect(sent.status, QueueStatus.sent);
      expect(sent.sentAt, now);
      expect(await queue.nextPending(), isNull);
      expect(await queue.markSent(id), isFalse);
      expect(await queue.markSending(id), isFalse);
    });

    test('unknown IDs are handled', () async {
      expect(await queue.get('nope'), isNull);
      expect(await queue.markSending('nope'), isFalse);
      expect(await queue.markSent('nope'), isFalse);
      expect(await queue.markFailed('nope'), isNull);
    });

    test('countByStatus and list(status)', () async {
      await addSos();
      final id = await addAid();
      await queue.markSending(id);
      expect(await queue.countByStatus(QueueStatus.pending), 1);
      expect(await queue.countByStatus(QueueStatus.sending), 1);
      expect(await queue.list(status: QueueStatus.sending), hasLength(1));
    });
  });

  group('retry behaviour', () {
    test('a failure schedules a retry with backoff and keeps the ID',
        () async {
      final id = await addSos();
      await claimAndFail(id, 'No network');

      final r = (await queue.get(id))!;
      expect(r.id, id); // same idempotency key on every retry
      expect(r.status, QueueStatus.pending);
      expect(r.attempts, 1);
      expect(r.lastError, 'No network');
      expect(r.nextAttemptAt, now.add(const Duration(seconds: 30)));

      // Not due yet.
      expect(await queue.nextPending(), isNull);
      now = now.add(const Duration(seconds: 29));
      expect(await queue.nextPending(), isNull);
      now = now.add(const Duration(seconds: 1));
      expect((await queue.nextPending())!.id, id);
    });

    test('the delay doubles on each failure', () async {
      final id = await addSos();
      await claimAndFail(id);
      now = now.add(const Duration(seconds: 30));
      await claimAndFail(id);
      final r = (await queue.get(id))!;
      expect(r.attempts, 2);
      expect(r.nextAttemptAt, now.add(const Duration(seconds: 60)));
    });

    test('after the maximum attempts the request becomes failed', () async {
      final id = await addSos();
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(minutes: 10));
        await claimAndFail(id, 'Server unreachable');
      }
      final r = (await queue.get(id))!;
      expect(r.status, QueueStatus.failed);
      expect(r.attempts, 3);
      expect(r.nextAttemptAt, isNull);
      now = now.add(const Duration(days: 1));
      expect(await queue.nextPending(), isNull);
      expect(await queue.markSending(id), isFalse);
    });

    test('markFailed only works on a request that is being sent', () async {
      final id = await addSos();
      expect(await queue.markFailed(id), isNull); // pending, not sending
      expect((await queue.get(id))!.attempts, 0);
    });

    test('long error messages are cut to 200 characters', () async {
      final id = await addSos();
      await claimAndFail(id, 'x' * 500);
      expect((await queue.get(id))!.lastError, hasLength(200));
    });

    test('requeueFailed gives a failed request a fresh start', () async {
      final id = await addSos();
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(minutes: 10));
        await claimAndFail(id, 'boom');
      }
      expect(await queue.requeueFailed(id), isTrue);
      final r = (await queue.get(id))!;
      expect(r.status, QueueStatus.pending);
      expect(r.attempts, 0);
      expect(r.lastError, isNull);
      expect((await queue.nextPending())!.id, id);
      expect(await queue.requeueFailed(id), isFalse); // no longer failed
    });

    test('requests stuck in sending are recovered as a failed attempt',
        () async {
      final stuck = await addSos();
      await queue.markSending(stuck); // app "crashes" here
      now = now.add(const Duration(minutes: 2));
      final fresh = await addAid();
      await queue.markSending(fresh);

      final recovered =
          await queue.recoverStaleSending(olderThan: const Duration(minutes: 1));
      expect(recovered, 1);

      final r = (await queue.get(stuck))!;
      expect(r.status, QueueStatus.pending);
      expect(r.attempts, 1);
      expect(r.lastError, 'Interrupted before completion.');
      expect((await queue.get(fresh))!.status, QueueStatus.sending);
    });
  });

  group('RetryPolicy', () {
    test('backoff doubles and is capped', () {
      const p = RetryPolicy();
      expect(p.delayAfter(1), const Duration(seconds: 30));
      expect(p.delayAfter(2), const Duration(seconds: 60));
      expect(p.delayAfter(3), const Duration(seconds: 120));
      expect(p.delayAfter(6), const Duration(minutes: 15));
      expect(p.delayAfter(1000), const Duration(minutes: 15));
    });

    test('exhaustion uses maxAttempts', () {
      const p = RetryPolicy(maxAttempts: 8);
      expect(p.isExhausted(7), isFalse);
      expect(p.isExhausted(8), isTrue);
    });
  });
}
