import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kvkk_consent/kvkk_consent.dart';

KvkkConfig config({String notice = 'n1', String consent = 'c1'}) => KvkkConfig(
  noticeText: 'Aydınlatma metni',
  noticeVersion: notice,
  consentVersion: consent,
  purposes: const [
    ConsentPurpose(id: 'marketing', title: 'Pazarlama', description: '-'),
    ConsentPurpose(id: 'analytics', title: 'Analitik', description: '-'),
  ],
);

Future<KvkkConsentController> loaded(
  ConsentStore store, [
  KvkkConfig? c,
]) async {
  final ctrl = KvkkConsentController(
    config: c ?? config(),
    store: store,
    clock: () => DateTime.utc(2026, 1, 1),
  );
  await ctrl.load();
  return ctrl;
}

/// Holds each save until the test completes the matching completer.
class ManualStore extends InMemoryConsentStore {
  final pending = <Completer<void>>[];

  @override
  Future<void> save(List<ConsentRecord> records) async {
    final c = Completer<void>();
    pending.add(c);
    await c.future;
    await super.save(records);
  }
}

/// Fails to load, like corrupted stored data.
class BrokenStore extends InMemoryConsentStore {
  bool broken = true;
  int saves = 0;

  @override
  Future<List<ConsentRecord>> load() async {
    if (broken) throw const FormatException('corrupted');
    return super.load();
  }

  @override
  Future<void> save(List<ConsentRecord> records) async {
    saves++;
    await super.save(records);
  }
}

void main() {
  test('fresh user needs notice and consent, nothing granted', () async {
    final c = await loaded(InMemoryConsentStore());
    expect(c.needsNotice, isTrue);
    expect(c.needsConsent, isTrue);
    expect(c.isGranted('marketing'), isFalse);
  });

  test('notice acknowledgement does not grant any consent', () async {
    final c = await loaded(InMemoryConsentStore());
    await c.acknowledgeNotice();
    expect(c.needsNotice, isFalse);
    expect(c.needsConsent, isTrue);
    expect(c.isGranted('marketing'), isFalse);
  });

  test('missing choices are recorded as refused', () async {
    final c = await loaded(InMemoryConsentStore());
    await c.saveConsents({'marketing': true});
    expect(c.needsConsent, isFalse);
    expect(c.isGranted('marketing'), isTrue);
    expect(c.isGranted('analytics'), isFalse);
  });

  test('reject all is a decision and does not re-prompt', () async {
    final c = await loaded(InMemoryConsentStore());
    await c.saveConsents({});
    expect(c.needsConsent, isFalse);
  });

  test('withdraw via setConsent keeps history append-only', () async {
    final c = await loaded(InMemoryConsentStore());
    await c.saveConsents({'marketing': true});
    await c.setConsent('marketing', false);
    expect(c.isGranted('marketing'), isFalse);
    expect(c.history.length, 3);
  });

  test('version bumps ask again', () async {
    final store = InMemoryConsentStore();
    final c1 = await loaded(store);
    await c1.acknowledgeNotice();
    await c1.saveConsents({'marketing': true});

    final c2 = await loaded(store, config(notice: 'n2', consent: 'c2'));
    expect(c2.needsNotice, isTrue);
    expect(c2.needsConsent, isTrue);
    expect(c2.isGranted('marketing'), isFalse);
  });

  test('unknown purpose id throws', () async {
    final c = await loaded(InMemoryConsentStore());
    expect(() => c.setConsent('nope', true), throwsArgumentError);
    expect(() => c.saveConsents({'nope': true}), throwsArgumentError);
  });

  test('changing before load throws', () {
    final c = KvkkConsentController(
      config: config(),
      store: InMemoryConsentStore(),
    );
    expect(c.acknowledgeNotice, throwsStateError);
  });

  test('JsonStringConsentStore round-trips', () async {
    String? saved;
    JsonStringConsentStore store() => JsonStringConsentStore(
      read: () async => saved,
      write: (v) async => saved = v,
    );
    final c1 = await loaded(store());
    await c1.acknowledgeNotice();
    await c1.saveConsents({'analytics': true});

    final c2 = await loaded(store());
    expect(c2.needsNotice, isFalse);
    expect(c2.isGranted('analytics'), isTrue);
    expect(c2.history.first.at, DateTime.utc(2026, 1, 1));
    expect(c2.exportJson(), contains('"purposeId": "analytics"'));
  });

  test('overlapping changes are saved in order, none lost', () async {
    final store = ManualStore();
    final c = await loaded(store);
    final first = c.setConsent('marketing', true);
    final second = c.setConsent('analytics', true);
    await pumpEventQueue();
    expect(store.pending, hasLength(1)); // second waits for the first

    store.pending.single.complete();
    await first;
    await pumpEventQueue();
    store.pending.last.complete();
    await second;

    expect(c.history, hasLength(2));
    expect((await store.load()), hasLength(2));
    expect(c.isGranted('marketing'), isTrue);
    expect(c.isGranted('analytics'), isTrue);
  });

  test('a failed save does not block later saves', () async {
    var fail = true;
    final c = KvkkConsentController(
      config: config(),
      store: JsonStringConsentStore(
        read: () async => null,
        write: (_) async {
          if (fail) throw Exception('disk full');
        },
      ),
    );
    await c.load();
    await expectLater(c.acknowledgeNotice(), throwsException);
    expect(c.history, isEmpty);
    fail = false;
    await c.acknowledgeNotice();
    expect(c.history, hasLength(1));
  });

  test(
    'a failed load is reported, blocks changes and can be retried',
    () async {
      final store = BrokenStore();
      final c = KvkkConsentController(config: config(), store: store);
      final reported = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);

      await c.load(); // does not throw
      expect(c.isLoaded, isFalse);
      expect(c.loadError, isA<FormatException>());
      expect(reported, hasLength(1));
      expect(c.acknowledgeNotice, throwsStateError);
      expect(store.saves, 0); // stored data is never overwritten

      store.broken = false;
      await c.load();
      expect(c.isLoaded, isTrue);
      expect(c.loadError, isNull);
    },
  );
}
