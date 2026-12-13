import 'package:apparule/src/features/orders/data/request_draft_store.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/in_memory_persistence.dart';

void main() {
  late InMemoryPersistenceService persistence;
  late RequestDraftStore store;

  setUp(() {
    persistence = InMemoryPersistenceService();
    store = RequestDraftStore(persistence);
  });

  test('reads nothing before a draft is written', () async {
    expect(await store.read(), isNull);
  });

  test('a written draft reads back whole', () async {
    final draft = RequestDraft(
      postId: 'post-1',
      idempotencyKey: 'key-1',
      sessionId: 'sess-1',
      step: 2,
      notes: 'Hem to the knee',
      budget: '40,000',
      fabric: 'Aso Oke',
      colour: 'Indigo',
      needBy: DateTime(2026, 12, 20),
      delivery: const DeliveryAddress(
        recipientName: 'Temitope Adeyemi',
        phone: '+2348000000000',
        line1: '1 Marina',
        city: 'Lagos',
        state: 'Lagos',
        country: 'NG',
        postalCode: '101241',
      ),
    );
    await store.write(draft);

    final read = await store.read();
    expect(read?.toJson(), draft.toJson());
    expect(read?.needBy, DateTime(2026, 12, 20));
  });

  test('clear removes it', () async {
    await store.write(
      const RequestDraft(postId: 'post-1', idempotencyKey: 'key-1'),
    );
    await store.clear();
    expect(await store.read(), isNull);
  });

  test('signing out takes the draft with the session', () async {
    await store.write(
      const RequestDraft(postId: 'post-1', idempotencyKey: 'key-1'),
    );
    await persistence.clearSessionToken();
    expect(await store.read(), isNull);
  });

  test(
    'a draft that is not JSON, or of another version, reads as none',
    () async {
      persistence.requestDraft = 'not json';
      expect(await store.read(), isNull);
      persistence.requestDraft = '{"v":99,"post_id":"p","key":"k"}';
      expect(await store.read(), isNull);
    },
  );

  test('a step out of range is held to the three steps', () async {
    persistence.requestDraft = '{"v":1,"post_id":"p","key":"k","step":9}';
    expect((await store.read())?.step, 2);
  });
}
