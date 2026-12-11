import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_fake.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 9, 12);
  late ClientBookRepositoryFake repo;
  setUp(() => repo = ClientBookRepositoryFake(now: now));

  test('searches name and contact and sorts four ways', () async {
    final all = await repo.clients();
    expect(all.map((c) => c.name), <String>[
      'Dayo Martins',
      'Emeka Umeh',
      'Kiki Adeyemi',
      'Ngozi Okafor',
      'Zainab Bello',
    ]);
    expect((await repo.clients(query: 'ZAIN')).single.name, 'Zainab Bello');
    expect((await repo.clients(query: 'okafor@')).single.name, 'Ngozi Okafor');
    final measured = await repo.clients(sort: ClientSort.measured);
    expect(measured.first.name, 'Zainab Bello');
    expect(measured.last.measuredAt, isNull);
    expect(
      (await repo.clients(sort: ClientSort.orders)).first.name,
      'Kiki Adeyemi',
    );
    expect(
      (await repo.clients(sort: ClientSort.added)).first.name,
      'Dayo Martins',
    );
  });

  test('a client needs a name', () async {
    await expectLater(
      repo.create(const ClientInput(name: '  ')),
      throwsA(isA<ApiFailure>()),
    );
    final created = await repo.create(const ClientInput(name: 'Ada Lovelace'));
    expect(created.client.template, MeasurementTemplate.women);
    expect(created.latest, isEmpty);
    await repo.addManualSession(
      created.client.id,
      <String, double>{
        'waist': 70,
      },
      heightCm: 168,
      weightKg: 64,
    );
    final after = await repo.client(created.client.id);
    expect(after.latest.single.valueCm, 70);
    expect(after.sessions.single.inputHeightCm, 168);
    expect(after.sessions.single.inputWeightKg, 64);
    expect(after.client.sessionCount, 1);
    await repo.remove(created.client.id);
    await expectLater(
      repo.client(created.client.id),
      throwsA(isA<NotFoundError>()),
    );
  });

  test('a shared client is read while the share is active only', () async {
    final kiki = (await repo.clients(query: 'Kiki')).single;
    expect(kiki.linked, isTrue);
    final read = await repo.client(kiki.id);
    expect(read.sessions.every((s) => s.fromClient), isTrue);
    expect(read.latest, isNotEmpty);
    expect(read.orders, hasLength(1));
    final stopped = await repo.stopShare(kiki.id);
    expect(stopped.client.share!.status, ShareStatus.revoked);
    expect(stopped.latest, isEmpty);
    expect(stopped.sessions, isEmpty);
    expect(stopped.orders, isEmpty);
    expect(stopped.client.orderCount, 0);
  });

  test('asking needs a username and a free client', () async {
    final zainab = (await repo.clients(query: 'Zainab')).single;
    final asked = await repo.requestShare(zainab.id, '@tunde.o');
    expect(asked.client.share!.status, ShareStatus.pending);
    expect(asked.latest, hasLength(4));
    await expectLater(
      repo.requestShare(zainab.id, 'eniola'),
      throwsA(isA<ApiFailure>()),
    );
    await expectLater(
      repo.requestShare(zainab.id, ' '),
      throwsA(isA<ApiFailure>()),
    );
  });

  test('a client accepts, declines, stops and shares first', () async {
    var mine = await repo.myShares();
    final request = mine.firstWhere((s) => s.requestedByDesigner);
    expect(request.status, ShareStatus.pending);
    expect((await repo.acceptShare(request.id)).status, ShareStatus.active);
    await repo.revokeShare(request.id);
    mine = await repo.myShares();
    expect(
      mine.firstWhere((s) => s.id == request.id).status,
      ShareStatus.revoked,
    );
    final first = await repo.shareWith('@new.designer');
    expect(first.status, ShareStatus.active);
    expect((await repo.shareWith('new.designer')).id, first.id);
    await expectLater(repo.shareWith(' '), throwsA(isA<ApiFailure>()));
    await expectLater(repo.acceptShare('nope'), throwsA(isA<NotFoundError>()));
  });
}
