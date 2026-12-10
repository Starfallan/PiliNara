import 'package:PiliPlus/utils/wbi_sign.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements WbiKeyStore {
  int? timestamp;
  String? mixinKey;
  int writes = 0;
  int clears = 0;

  @override
  Future<void> write(String mixinKey, int timestamp) async {
    this.mixinKey = mixinKey;
    this.timestamp = timestamp;
    writes++;
  }

  @override
  Future<void> clear() async {
    mixinKey = null;
    timestamp = null;
    clears++;
  }
}

void main() {
  late _MemoryStore store;

  setUp(() async {
    store = _MemoryStore();
    WbiSign.store = store;
    WbiSign.fetchKeys = () async => 'DEFAULT_KEY';
    await WbiSign.invalidate();
  });

  group('isFresh', () {
    final now = DateTime(2026, 1, 5, 10);

    test('same calendar day is fresh', () {
      expect(WbiSign.isFresh(DateTime(2026, 1, 5, 0, 1).millisecondsSinceEpoch, now),
          isTrue);
      expect(WbiSign.isFresh(DateTime(2026, 1, 5, 23, 59).millisecondsSinceEpoch, now),
          isTrue);
    });

    test('same day-of-month in another month is stale', () {
      expect(
        WbiSign.isFresh(
          DateTime(2026, 2, 5, 10).millisecondsSinceEpoch,
          now,
        ),
        isFalse,
      );
      expect(
        WbiSign.isFresh(
          DateTime(2025, 1, 5, 10).millisecondsSinceEpoch,
          now,
        ),
        isFalse,
      );
    });
  });

  group('getWbiKeys', () {
    test('fresh cached key is reused without fetching', () async {
      store
        ..mixinKey = 'CACHED'
        ..timestamp = DateTime.now().millisecondsSinceEpoch;
      var calls = 0;
      WbiSign.fetchKeys = () async {
        calls++;
        return 'FRESH';
      };

      expect(await WbiSign.getWbiKeys(), 'CACHED');
      expect(calls, 0);
    });

    test('stale cache fetches and persists key with timestamp', () async {
      store
        ..mixinKey = 'OLD'
        ..timestamp = DateTime(2000).millisecondsSinceEpoch;
      WbiSign.fetchKeys = () async => 'NEW';

      expect(await WbiSign.getWbiKeys(), 'NEW');
      expect(store.mixinKey, 'NEW');
      expect(store.timestamp, isNotNull);
    });

    test('failure is not cached and a later call retries', () async {
      var calls = 0;
      WbiSign.fetchKeys = () async {
        calls++;
        if (calls == 1) {
          throw Exception('network down');
        }
        return 'RECOVERED';
      };

      expect(await WbiSign.getWbiKeys(), '');
      expect(calls, 1);
      expect(store.mixinKey, isNull);
      expect(store.timestamp, isNull);
      expect(store.writes, 0);

      expect(await WbiSign.getWbiKeys(), 'RECOVERED');
      expect(calls, 2);
      expect(store.mixinKey, 'RECOVERED');
      expect(store.timestamp, isNotNull);
    });

    test('empty key is not cached and a later call retries', () async {
      var calls = 0;
      WbiSign.fetchKeys = () async {
        calls++;
        return calls == 1 ? '' : 'KEY';
      };

      expect(await WbiSign.getWbiKeys(), '');
      expect(store.mixinKey, isNull);
      expect(store.writes, 0);

      expect(await WbiSign.getWbiKeys(), 'KEY');
      expect(calls, 2);
      expect(store.mixinKey, 'KEY');
    });

    test('invalidate clears cache and forces a refetch', () async {
      store
        ..mixinKey = 'CACHED'
        ..timestamp = DateTime.now().millisecondsSinceEpoch;
      var calls = 0;
      WbiSign.fetchKeys = () async {
        calls++;
        return 'REFETCHED';
      };

      expect(await WbiSign.getWbiKeys(), 'CACHED');
      await WbiSign.invalidate();
      expect(store.mixinKey, isNull);
      expect(await WbiSign.getWbiKeys(), 'REFETCHED');
      expect(calls, 1);
    });
  });
}
