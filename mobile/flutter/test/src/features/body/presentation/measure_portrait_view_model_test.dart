import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/body/data/portrait_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/measure_portrait_view_model.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart'
    show ConsentRequiredError;
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const TryOnPolling _fast = TryOnPolling(
  every: Duration(milliseconds: 5),
  renderTimeout: Duration(milliseconds: 25),
);

const TryOnRender _a = TryOnRender.ready(
  imageUrl: 'https://cdn.example/a.jpg',
  personKind: TryOnPersonKind.photo,
);
const TryOnRender _b = TryOnRender.ready(
  imageUrl: 'https://cdn.example/b.jpg',
  personKind: TryOnPersonKind.photo,
);
const TryOnRender _making = TryOnRender.rendering();

List<MeasurePortraitState> _history = <MeasurePortraitState>[];

ProviderContainer _container(
  PortraitRepositoryFake repo, {
  ProfileRepositoryFake? profile,
}) {
  final container = ProviderContainer(
    overrides: [
      portraitRepositoryProvider.overrideWithValue(repo),
      tryOnPollingProvider.overrideWithValue(_fast),
      if (profile != null) profileRepositoryProvider.overrideWithValue(profile),
    ],
  );
  addTearDown(container.dispose);
  _history = <MeasurePortraitState>[];
  container.listen(
    measurePortraitViewModelProvider,
    (_, next) => _history.add(next),
    fireImmediately: true,
  );
  return container;
}

MeasurePortraitState _state(ProviderContainer c) =>
    c.read(measurePortraitViewModelProvider);

MeasurePortraitViewModel _vm(ProviderContainer c) =>
    c.read(measurePortraitViewModelProvider.notifier);

Future<void> _until(
  ProviderContainer c,
  bool Function(MeasurePortraitState) test,
) async {
  for (var i = 0; i < 400; i++) {
    if (test(_state(c))) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('state never reached: ${_state(c).photo} ${_state(c).checking}');
}

Future<void> _pause([int ms = 60]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Photo first: checking, then the portrait lands ready', () async {
    final repo = PortraitRepositoryFake();
    final c = _container(repo);
    expect(_state(c).checking, isTrue);
    expect(_state(c).tab, TryOnTab.photo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(_state(c).checking, isFalse);
    expect(_state(c).photoUrl, '/demo/body-render-front.jpg');
    expect(_state(c).shownTab, TryOnTab.photo);
    expect(repo.rendered, 1);
  });

  test('the latest portrait shows at once, then is refreshed', () async {
    final repo = PortraitRepositoryFake()
      ..previous = _a
      ..renders.add(_b);
    final c = _container(repo);
    await _until(c, (s) => s.photoUrl == 'https://cdn.example/b.jpg');
    final first = _history.firstWhere((s) => s.photoUrl != null);
    expect(first.photo, TryOnPhotoPhase.ready);
    expect(first.photoUrl, 'https://cdn.example/a.jpg');
    expect(first.checking, isFalse);
  });

  test('a portrait still being made is asked for again until ready', () async {
    final repo = PortraitRepositoryFake()
      ..renders.addAll(<Object>[_making, _making, _b]);
    final c = _container(repo);
    await _until(
      c,
      (s) => !s.checking && s.photo == TryOnPhotoPhase.rendering,
    );
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(_state(c).photoUrl, 'https://cdn.example/b.jpg');
    expect(repo.rendered, 3);
  });

  test('one that is never ready fails with Try Again', () async {
    final repo = PortraitRepositoryFake();
    for (var i = 0; i < 30; i++) {
      repo.renders.add(_making);
    }
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    repo.renders.clear();
    _vm(c).retry();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
  });

  test('a render the worker failed shows Try Again and is not asked for '
      'again until tapped', () async {
    final repo = PortraitRepositoryFake()
      ..renders.addAll(<Object>[_making, _making]);
    final c = _container(repo);
    await _until(
      c,
      (s) => !s.checking && s.photo == TryOnPhotoPhase.rendering,
    );
    repo.serverFailed = true; // the worker could not cut the picture out
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    await _pause();
    expect(repo.rendered, 1, reason: 'a poll never queues a new render');
    expect(repo.failedReads, greaterThan(0));
    repo.serverFailed = false;
    repo.renders.clear();
    _vm(c).retry();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(repo.rendered, 2);
  });

  test('a portrait the server holds as failed shows Try Again on opening, '
      'with nothing asked for', () async {
    final repo = PortraitRepositoryFake()
      ..previous = const TryOnRender.failed();
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    await _pause();
    expect(repo.rendered, 0);
    repo.previous = null;
    _vm(c).retry();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(repo.rendered, 1);
  });

  test('a portrait the provider could not make for want of credits reads as '
      'unavailable, held or on the ask', () async {
    final held = PortraitRepositoryFake()
      ..previous = const TryOnRender.failed(providerUnavailable: true);
    await _until(
      _container(held),
      (s) => s.photo == TryOnPhotoPhase.unavailable,
    );
    final asked = PortraitRepositoryFake()
      ..renders.add(const TryOnRender.failed(providerUnavailable: true));
    await _until(
      _container(asked),
      (s) => s.photo == TryOnPhotoPhase.unavailable,
    );
  });

  test('a failed answer to the ask itself shows Try Again', () async {
    final repo = PortraitRepositoryFake()
      ..renders.add(const TryOnRender.failed());
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    expect(repo.rendered, 1);
  });

  group('a body never chosen', () {
    test('asks which body to show, then records it and makes the portrait '
        "in that body's clothing", () async {
      final profile = ProfileRepositoryFake();
      final repo = PortraitRepositoryFake()..bodyChoiceRequired = true;
      final c = _container(repo, profile: profile);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.bodyChoiceNeeded);
      expect(_state(c).checking, isFalse);
      expect(repo.rendered, 1);

      repo.bodyChoiceRequired = false; // the server now has the choice
      await _vm(c).chooseBody(BodyChoice.men);
      expect((await profile.me())?.bodyChoice, BodyChoice.men);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered, 2);
    });

    test('a slow save still records the body and makes the portrait once, '
        'with nothing else holding the account', () async {
      final profile = _SlowProfile();
      final repo = PortraitRepositoryFake()..bodyChoiceRequired = true;
      final c = _container(repo, profile: profile);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.bodyChoiceNeeded);
      repo.bodyChoiceRequired = false;
      await _vm(c).chooseBody(BodyChoice.men);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect((await profile.me())?.bodyChoice, BodyChoice.men);
      expect(repo.rendered, 2);
    });

    test('closed unanswered shows Try Again, which asks again', () async {
      final repo = PortraitRepositoryFake()..bodyChoiceRequired = true;
      final c = _container(repo, profile: ProfileRepositoryFake());
      await _until(c, (s) => s.photo == TryOnPhotoPhase.bodyChoiceNeeded);
      _vm(c).bodyChoiceDismissed();
      expect(_state(c).photo, TryOnPhotoPhase.failed);
      await _pause();
      expect(repo.rendered, 1, reason: 'nothing asked until Try Again');
      _vm(c).retry();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.bodyChoiceNeeded);
    });

    test('a choice the server does not take shows Try Again and asks '
        'nothing more', () async {
      final profile = ProfileRepositoryFake();
      final repo = PortraitRepositoryFake()..bodyChoiceRequired = true;
      final c = _container(repo, profile: profile);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.bodyChoiceNeeded);
      profile.failNext = StateError('offline');
      await _vm(c).chooseBody(BodyChoice.women);
      expect(_state(c).photo, TryOnPhotoPhase.failed);
      await _pause();
      expect(repo.rendered, 1);
    });
  });

  test('another error fails, a 429 is rate limited', () async {
    final repo = PortraitRepositoryFake()
      ..renders.addAll(<Object>[
        StateError('offline'),
        RateLimitedError('slow down'),
      ]);
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    _vm(c).retry();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.rateLimited);
    _vm(c).retry();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
  });

  test('capability off is the 3D body alone', () async {
    final c = _container(PortraitRepositoryFake()..renderUnavailable = true);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.off);
    expect(_state(c).photoOn, isFalse);
    expect(_state(c).shownTab, TryOnTab.threeD);
    expect(_state(c).checking, isFalse);
  });

  test('no_person (no front capture photo) is the 3D body alone', () async {
    final c = _container(PortraitRepositoryFake()..noPerson = true);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.off);
    expect(_state(c).shownTab, TryOnTab.threeD);
  });

  group('consent', () {
    test('consent_required waits, Allow makes the portrait', () async {
      final repo = PortraitRepositoryFake()..photoConsentRequired = true;
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.consentNeeded);
      expect(_state(c).checking, isFalse);
      await _vm(c).allow();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.consentAnswers, <bool>[true]);
    });

    test('Not Now stores the answer and shows the 3D body', () async {
      final repo = PortraitRepositoryFake()..photoConsentRequired = true;
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.consentNeeded);
      await _vm(c).decline();
      expect(repo.consentAnswers, <bool>[false]);
      expect(_state(c).photo, TryOnPhotoPhase.declined);
      expect(_state(c).shownTab, TryOnTab.threeD);
      expect(
        _state(c).photoOn,
        isTrue,
        reason: 'the Photo view stays, with its button to ask again',
      );
      await _pause();
      expect(repo.rendered, 0, reason: 'never answered asks nothing');
    });

    test(
      'a Not Now from an earlier launch is not asked again (N221)',
      () async {
        // The server keeps the decline: false, with the time it was said.
        final repo = PortraitRepositoryFake()
          ..photoConsentRequired = true
          ..consent = false;
        final c = _container(repo);
        await _until(c, (s) => s.photo == TryOnPhotoPhase.declined);
        await _pause();
        expect(
          _history.map((s) => s.photo),
          isNot(contains(TryOnPhotoPhase.consentNeeded)),
          reason: 'the sheet opens on its own only for a question never asked',
        );
        expect(_state(c).shownTab, TryOnTab.threeD);
        expect(repo.consentAnswers, isEmpty);
        expect(repo.rendered, 0, reason: 'a stored Not Now asks nothing');
      },
    );

    test('nothing is made from the photo before it is allowed', () async {
      final repo = PortraitRepositoryFake()..photoConsentRequired = true;
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.consentNeeded);
      await _pause();
      expect(
        _history.map((s) => s.photo),
        isNot(contains(TryOnPhotoPhase.ready)),
      );
      expect(repo.rendered, 0, reason: 'no ask before the consent');
    });

    test(
      'after Not Now the Photo view can still ask, and Allow makes it',
      () async {
        final repo = PortraitRepositoryFake()
          ..photoConsentRequired = true
          ..consent = false;
        final c = _container(repo);
        await _until(c, (s) => s.photo == TryOnPhotoPhase.declined);
        _vm(c).refresh();
        await _pause();
        expect(repo.rendered, 0, reason: 'a new capture asks nothing after No');
        await _vm(c).allow();
        await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
        expect(repo.consentAnswers, <bool>[true]);
      },
    );

    test('a stored yes is not asked about again', () async {
      final repo = PortraitRepositoryFake()
        ..consent = true
        ..renders.add(const ConsentRequiredError());
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered, 2);
    });
  });

  group('held and removed', () {
    test('the last portrait is cached in memory', () async {
      final repo = PortraitRepositoryFake()..renders.add(_a);
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(
        c.read(measurePortraitCacheProvider).latest?.imageUrl,
        contains('a.'),
      );
    });

    test('Delete This Picture removes it and lands on 3D', () async {
      final repo = PortraitRepositoryFake();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      await _vm(c).deletePortrait();
      expect(repo.deleted, 1);
      expect(_state(c).photo, TryOnPhotoPhase.removed);
      expect(_state(c).photoUrl, isNull);
      expect(_state(c).tab, TryOnTab.threeD);
      expect(c.read(measurePortraitCacheProvider).latest, isNull);
      _vm(c).selectTab(TryOnTab.photo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered, 2);
    });

    test('a delete the server refuses leaves the portrait', () async {
      final repo = _RefusesDelete();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      await expectLater(_vm(c).deletePortrait(), throwsStateError);
      expect(_state(c).photo, TryOnPhotoPhase.ready);
      expect(_state(c).photoUrl, isNotNull);
    });

    test('a picture that does not load fails with Try Again', () async {
      final repo = PortraitRepositoryFake();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      _vm(c).imageFailed();
      expect(_state(c).photo, TryOnPhotoPhase.failed);
      expect(_state(c).photoUrl, isNull);
      expect(c.read(measurePortraitCacheProvider).latest, isNull);
      _vm(c).retry();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    });

    test('a new capture asks again, the old portrait staying', () async {
      final repo = PortraitRepositoryFake()
        ..renders.addAll(<Object>[_a, _making, _b]);
      final c = _container(repo);
      await _until(c, (s) => s.photoUrl == 'https://cdn.example/a.jpg');
      final before = _history.length;
      _vm(c).refresh();
      await _until(c, (s) => s.photoUrl == 'https://cdn.example/b.jpg');
      final making = _history
          .skip(before)
          .firstWhere((s) => s.photo == TryOnPhotoPhase.rendering);
      expect(making.photoUrl, 'https://cdn.example/a.jpg');
    });
  });
}

class _RefusesDelete extends PortraitRepositoryFake {
  @override
  Future<void> deletePortrait() async => throw StateError('refused');
}

/// A profile whose body write takes a network round trip.
class _SlowProfile extends ProfileRepositoryFake {
  @override
  Future<Profile> setBodyChoice(BodyChoice choice) async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    return super.setBodyChoice(choice);
  }
}
