import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_photo_cache.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const TryOnPolling _fast = TryOnPolling(
  every: Duration(milliseconds: 5),
  timeout: Duration(milliseconds: 25),
  renderTimeout: Duration(milliseconds: 25),
  renderDebounce: Duration(milliseconds: 20),
);

const TryOnRender _ready = TryOnRender.ready(
  imageUrl: 'https://cdn.example/a.jpg',
  personKind: TryOnPersonKind.photo,
);
const TryOnRender _other = TryOnRender.ready(
  imageUrl: 'https://cdn.example/b.jpg',
  personKind: TryOnPersonKind.body,
);
const TryOnRender _making = TryOnRender.rendering();

/// Every state the ViewModel went through in the current test.
List<TryOnState> _history = <TryOnState>[];

ProviderContainer _container(
  TryOnRepositoryFake repo, {
  BodyRepository body = const BodyRepositoryFake(),
}) {
  final container = ProviderContainer(
    overrides: [
      tryOnRepositoryProvider.overrideWithValue(repo),
      bodyRepositoryProvider.overrideWithValue(body),
      tryOnPollingProvider.overrideWithValue(_fast),
    ],
  );
  addTearDown(container.dispose);
  // The ViewModel is autoDispose: hold it for the test.
  _history = <TryOnState>[];
  container.listen(
    tryOnViewModelProvider('p1'),
    (_, next) => _history.add(next),
    fireImmediately: true,
  );
  return container;
}

TryOnState _state(ProviderContainer c) => c.read(tryOnViewModelProvider('p1'));

TryOnViewModel _vm(ProviderContainer c) =>
    c.read(tryOnViewModelProvider('p1').notifier);

/// Waits (bounded) until [test] holds of the state.
Future<void> _until(
  ProviderContainer c,
  bool Function(TryOnState) test, {
  String? reason,
}) async {
  for (var i = 0; i < 400; i++) {
    if (test(_state(c))) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('state never reached: ${reason ?? ''} ${_state(c).photo}');
}

Future<void> _pause([int ms = 60]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('Photo is first and selected; the picture lands ready', () async {
    final repo = TryOnRepositoryFake();
    final c = _container(repo);
    expect(_state(c).tab, TryOnTab.photo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(_state(c).photoUrl, '/demo/try-on-render.jpg');
    expect(_state(c).personKind, TryOnPersonKind.photo);
    expect(_state(c).shownTab, TryOnTab.photo);
    expect(repo.rendered.single.postId, 'p1');
    expect(repo.rendered.single.colourId, isNull);
    await _until(c, (s) => s.phase == TryOnPhase.ready);
  });

  test('a picture still being made is asked for again until ready', () async {
    final repo = TryOnRepositoryFake()
      ..renders.addAll(<Object>[_making, _making, _other]);
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.rendering);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(_state(c).photoUrl, 'https://cdn.example/b.jpg');
    expect(_state(c).personKind, TryOnPersonKind.body);
    expect(repo.rendered.length, 3);
  });

  test('a picture that is never ready fails with Try Again', () async {
    final repo = TryOnRepositoryFake();
    for (var i = 0; i < 30; i++) {
      repo.renders.add(_making);
    }
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    repo.renders.clear();
    _vm(c).retryPhoto();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
  });

  test('a picture the worker failed shows Try Again, with no new render '
      'queued by the polling', () async {
    final repo = TryOnRepositoryFake()
      ..renders.addAll(<Object>[_making, _making]);
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.rendering);
    repo.previousRender = const TryOnRender.failed(); // read from the look
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    await _pause();
    expect(repo.rendered.length, 1);
    repo
      ..previousRender = null
      ..renders.clear();
    _vm(c).retryPhoto();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(repo.rendered.length, 2);
  });

  test('a provider out of credits is unavailable, whether the ask answers it '
      'or the look holds it, and a plain failure stays failed', () async {
    final asked = TryOnRepositoryFake()
      ..renders.add(const TryOnRender.failed(providerUnavailable: true));
    await _until(
      _container(asked),
      (s) => s.photo == TryOnPhotoPhase.unavailable,
    );

    final polled = TryOnRepositoryFake()
      ..renders.addAll(<Object>[_making, _making]);
    final c = _container(polled);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.rendering);
    polled.previousRender = const TryOnRender.failed(providerUnavailable: true);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.unavailable);
  });

  test('another error is a failure, a 429 is rate limited', () async {
    final repo = TryOnRepositoryFake()
      ..renders.addAll(<Object>[
        StateError('offline'),
        RateLimitedError('slow down', retryAfter: const Duration(seconds: 90)),
      ]);
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    _vm(c).retryPhoto();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.rateLimited);
    expect(_state(c).shownTab, TryOnTab.photo);
    _vm(c).retryPhoto();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
  });

  test('capability off falls back to the 3D view alone', () async {
    final repo = TryOnRepositoryFake()..renderUnavailable = true;
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.off);
    expect(_state(c).photoOn, isFalse);
    expect(_state(c).shownTab, TryOnTab.threeD);
    await _until(c, (s) => s.phase == TryOnPhase.ready);
  });

  test('no_person with no body asks for a photo or measurements', () async {
    final repo = TryOnRepositoryFake()..noPerson = true;
    final c = _container(repo, body: const BodyRepositoryFake(body: null));
    await _until(c, (s) => s.phase == TryOnPhase.noMeasurements);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.needsPerson);
    expect(_state(c).photoOn, isTrue);
  });

  test('no_person choose_look asks for the body look', () async {
    final repo = TryOnRepositoryFake()
      ..noPerson = true
      ..noPersonNext = NoPersonError.chooseLook;
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.needsLook);
    expect(_state(c).photoOn, isTrue);
  });

  test('a shopper with no body still gets the picture', () async {
    final repo = TryOnRepositoryFake();
    final c = _container(repo, body: const BodyRepositoryFake(body: null));
    await _until(c, (s) => s.phase == TryOnPhase.noMeasurements);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
    expect(_state(c).photoOn, isTrue);
  });

  test('a post the API does not serve a picture for is 3D only', () async {
    final repo = TryOnRepositoryFake()
      ..renders.add(NotFoundError('no such post'));
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.off);
  });

  group('consent', () {
    test('consent_required waits for the shopper, Allow renders', () async {
      final repo = TryOnRepositoryFake()..photoConsentRequired = true;
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.consentNeeded);
      expect(repo.rendered.length, 1);
      await _vm(c).allowPhoto();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.consentAnswers, <bool>[true]);
    });

    test('Not Now asks again and takes the body picture', () async {
      final repo = TryOnRepositoryFake()..photoConsentRequired = true;
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.consentNeeded);
      await _vm(c).declinePhoto();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.consentAnswers, <bool>[false]);
    });

    test('Not Now with no body picture to give is 3D only', () async {
      final repo = TryOnRepositoryFake()
        ..renders.addAll(<Object>[
          const ConsentRequiredError(),
          const ConsentRequiredError(),
        ]);
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.consentNeeded);
      await _vm(c).declinePhoto();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.off);
      expect(_state(c).shownTab, TryOnTab.threeD);
    });

    test('a stored yes is not asked about again', () async {
      final repo = TryOnRepositoryFake()
        ..consent = true
        ..renders.add(const ConsentRequiredError());
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered.length, 2);
    });
  });

  group('fabric and colour', () {
    test('a choice re-requests once, after it rests, with its ids', () async {
      final repo = TryOnRepositoryFake()..renders.add(_ready);
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered.length, 1);
      repo.renders.addAll(<Object>[_making, _other]);
      _vm(c)
        ..chooseFabric('lace')
        ..chooseColour('sage')
        ..chooseColour('rose');
      expect(_state(c).fabricId, 'lace');
      await _pause(5);
      expect(repo.rendered.length, 1, reason: 'still debouncing');
      await _until(c, (s) => s.photo == TryOnPhotoPhase.rendering);
      // The previous picture is still there under the skeleton.
      expect(_state(c).photoUrl, 'https://cdn.example/a.jpg');
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(_state(c).photoUrl, 'https://cdn.example/b.jpg');
      expect(repo.rendered.length, 3);
      expect(repo.rendered.last.fabricId, 'lace');
      expect(repo.rendered.last.colourId, 'rose');
    });

    test('Original sends no colour id', () async {
      final repo = TryOnRepositoryFake();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      _vm(c).chooseColour('rose');
      await _until(c, (s) => repo.rendered.length == 2);
      _vm(c).chooseColour(_state(c).options!.colours.first.id);
      await _until(c, (s) => repo.rendered.length == 3);
      expect(repo.rendered.last.colourId, isNull);
    });

    test('on the 3D view a choice retints and asks for nothing', () async {
      final repo = TryOnRepositoryFake();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      _vm(c)
        ..selectTab(TryOnTab.threeD)
        ..chooseFabric('lace');
      await _pause();
      expect(repo.rendered.length, 1);
      expect(_state(c).fabricId, 'lace');
      // Back on Photo, the choice made meanwhile is asked for at once.
      _vm(c).selectTab(TryOnTab.photo);
      await _until(c, (s) => repo.rendered.length == 2);
      expect(repo.rendered.last.fabricId, 'lace');
    });

    test('a newer choice replaces one still being made', () async {
      final repo = TryOnRepositoryFake()
        ..renders.addAll(<Object>[_ready, _making, _making, _making, _making]);
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      _vm(c).chooseFabric('lace');
      await _until(c, (s) => repo.rendered.length == 2);
      _vm(c).chooseFabric('aso-oke');
      await _until(c, (s) => repo.rendered.last.fabricId == 'aso-oke');
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      await _pause();
      final asked = repo.rendered.length;
      await _pause();
      expect(repo.rendered.length, asked, reason: 'the old poll stopped');
      final after = repo.rendered.skipWhile((r) => r.fabricId != 'aso-oke');
      expect(after.every((r) => r.fabricId == 'aso-oke'), isTrue);
    });
  });

  group('pictures held and removed', () {
    test('the look carries the previous picture, shown at once', () async {
      final repo = TryOnRepositoryFake()
        ..previousRender = _ready
        ..renders.add(_making);
      final c = _container(repo);
      await _until(
        c,
        (s) => s.photo == TryOnPhotoPhase.ready && s.phase == TryOnPhase.ready,
      );
      expect(_state(c).photoUrl, '/demo/try-on-render.jpg');
      final ready = _history.firstWhere(
        (s) => s.photo == TryOnPhotoPhase.ready,
      );
      // Shown at once, before the request answered.
      expect(ready.photoUrl, 'https://cdn.example/a.jpg');
      // Then the server was still making the exact variant: the old picture
      // stays, dimmed under the skeleton, until the new one lands.
      final making = _history.firstWhere(
        (s) => s.photo == TryOnPhotoPhase.rendering && s.photoUrl != null,
      );
      expect(making.photoUrl, 'https://cdn.example/a.jpg');
    });

    test('the last picture of a choice is cached in memory', () async {
      final repo = TryOnRepositoryFake()
        ..renders.addAll(<Object>[_ready, _other]);
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      final original = _state(c).options!.colours.first.id;
      _vm(c).chooseColour('rose');
      await _until(c, (s) => s.photoUrl == 'https://cdn.example/b.jpg');
      final cache = c.read(tryOnPhotoCacheProvider);
      expect(cache.read('p1', null, null)?.imageUrl, contains('a.jpg'));
      expect(cache.read('p1', null, 'rose')?.imageUrl, contains('b.jpg'));
      // Choosing the first variant again shows its cached picture at once.
      repo.renders.add(_making);
      final before = _history.length;
      _vm(c).chooseColour(original);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.rendering);
      final back = _history
          .skip(before)
          .firstWhere((s) => s.photoUrl == 'https://cdn.example/a.jpg');
      expect(back.photo, TryOnPhotoPhase.ready);
    });

    test('Delete This Picture removes them and lands on 3D', () async {
      final repo = TryOnRepositoryFake();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      await _vm(c).deletePicture();
      expect(repo.deleted, <String>['p1']);
      expect(_state(c).photo, TryOnPhotoPhase.removed);
      expect(_state(c).photoUrl, isNull);
      expect(_state(c).tab, TryOnTab.threeD);
      expect(c.read(tryOnPhotoCacheProvider).read('p1', null, null), isNull);
      // Photo again makes a new one.
      _vm(c).selectTab(TryOnTab.photo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered.length, 2);
    });

    test('a delete the server refuses leaves the picture', () async {
      final repo = _RefusesDelete();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      await expectLater(_vm(c).deletePicture(), throwsStateError);
      expect(_state(c).photo, TryOnPhotoPhase.ready);
      expect(_state(c).photoUrl, isNotNull);
    });
  });

  test('a look with no 3D yet asks for no picture', () async {
    final repo = _NoGarment();
    final c = _container(repo);
    await _until(c, (s) => s.phase == TryOnPhase.notReady);
    expect(_state(c).photoOn, isFalse);
    expect(_state(c).shownTab, TryOnTab.threeD);
    await _pause();
    expect(repo.rendered, isEmpty);
  });

  test(
    'a picture that does not load fails, forgets it, Try Again asks',
    () async {
      final repo = TryOnRepositoryFake();
      final c = _container(repo);
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      _vm(c).photoImageFailed();
      expect(_state(c).photo, TryOnPhotoPhase.failed);
      expect(_state(c).photoUrl, isNull);
      expect(c.read(tryOnPhotoCacheProvider).read('p1', null, null), isNull);
      _vm(c).retryPhoto();
      await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
      expect(repo.rendered.length, 2);
    },
  );

  group('the 3D fit', () {
    TryOnRepositoryFake repoWith(List<Object> fits) => TryOnRepositoryFake()
      ..renderUnavailable = true
      ..fits.addAll(fits);

    test('keeps asking while the API says processing, then shows it', () async {
      final repo = repoWith(<Object>[
        const TryOnFit.processing(),
        const TryOnFit.processing(),
        const TryOnFit.processing(),
      ]);
      final c = _container(repo);
      await _until(c, (s) => s.phase == TryOnPhase.ready);

      expect(repo.fitted.length, 4);
      expect(_state(c).glbUrl, 'https://example.test/fitted.glb');
    });

    test('a dropped ask after a 202 is asked again, not a failure', () async {
      final repo = repoWith(<Object>[
        const TryOnFit.processing(),
        StateError('connection dropped'),
        const TryOnFit.processing(),
      ]);
      final c = _container(repo);
      await _until(c, (s) => s.phase == TryOnPhase.ready);

      expect(_history.where((s) => s.phase == TryOnPhase.failed), isEmpty);
      expect(repo.fitted.length, 4);
    });

    test(
      'a 503 from a restarting fitter is a late answer, asked again',
      () async {
        final repo = repoWith(<Object>[
          ApiFailure('fitter busy', status: 503),
          ApiFailure('fitter busy', status: 503),
        ]);
        final c = _container(repo);
        await _until(c, (s) => s.phase == TryOnPhase.ready);

        expect(_history.where((s) => s.phase == TryOnPhase.failed), isEmpty);
        expect(repo.fitted.length, 3);
      },
    );

    test('a first ask that fails is still a failure', () async {
      final c = _container(repoWith(<Object>[StateError('x')]));
      await _until(c, (s) => s.phase == TryOnPhase.failed);

      expect(_state(c).failure, TryOnFailure.load);
    });

    test('a fit never stored times out', () async {
      final c = _container(
        repoWith(List<Object>.filled(40, const TryOnFit.processing())),
      );
      await _until(c, (s) => s.phase == TryOnPhase.failed);

      expect(_state(c).failure, TryOnFailure.timeout);
    });

    test('coming to the 3D view while fitting asks again at once', () async {
      const slow = TryOnPolling(
        every: Duration(minutes: 5),
        timeout: Duration(minutes: 30),
        renderTimeout: Duration(milliseconds: 25),
        renderDebounce: Duration(milliseconds: 20),
      );
      final repo = repoWith(<Object>[const TryOnFit.processing()]);
      final c = ProviderContainer(
        overrides: [
          tryOnRepositoryProvider.overrideWithValue(repo),
          bodyRepositoryProvider.overrideWithValue(const BodyRepositoryFake()),
          tryOnPollingProvider.overrideWithValue(slow),
        ],
      );
      addTearDown(c.dispose);
      c.listen(tryOnViewModelProvider('p1'), (_, _) {});
      await _until(c, (s) => s.phase == TryOnPhase.fitting);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.fitted.length, 1);

      _vm(c).selectTab(TryOnTab.threeD);
      await _until(c, (s) => s.phase == TryOnPhase.ready);
      expect(repo.fitted.length, 2);
    });

    test('the fit is asked for while the body is still being built, and '
        'the readouts follow the body', () async {
      final repo = repoWith(<Object>[const TryOnFit.processing()]);
      final body = _GatedBody();
      final c = _container(repo, body: body);
      await _until(c, (s) => s.phase == TryOnPhase.fitting);
      await _until(c, (s) => repo.fitted.isNotEmpty, reason: 'fit asked');
      expect(_state(c).body, isNull);

      body.gate.complete(BodyRepositoryFake.figmaBody);
      await _until(c, (s) => s.phase == TryOnPhase.ready);
      expect(_state(c).body, BodyRepositoryFake.figmaBody);
    });

    test('a body that finds no measurements ends the fit', () async {
      final repo = repoWith(
        List<Object>.filled(40, const TryOnFit.processing()),
      );
      final body = _GatedBody();
      final c = _container(repo, body: body);
      await _until(c, (s) => repo.fitted.isNotEmpty, reason: 'fit asked');

      body.gate.complete(null);
      await _until(c, (s) => s.phase == TryOnPhase.noMeasurements);
      final asked = repo.fitted.length;
      await _pause();
      expect(repo.fitted.length, asked);
      expect(_state(c).phase, TryOnPhase.noMeasurements);
    });

    test('a reload ends the old loop', () async {
      final repo = repoWith(<Object>[
        const TryOnFit.processing(),
        const TryOnFit.processing(),
      ]);
      final c = _container(repo);
      await _until(c, (s) => s.phase == TryOnPhase.fitting);
      _vm(c).reload();
      await _until(c, (s) => s.phase == TryOnPhase.ready);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(_state(c).phase, TryOnPhase.ready);
      expect(repo.fitted.length, lessThanOrEqualTo(4));
    });
  });

  test('reload starts over', () async {
    final repo = TryOnRepositoryFake()
      ..renders.addAll(<Object>[StateError('x')]);
    final c = _container(repo);
    await _until(c, (s) => s.photo == TryOnPhotoPhase.failed);
    _vm(c).reload();
    await _until(c, (s) => s.photo == TryOnPhotoPhase.ready);
  });
}

class _RefusesDelete extends TryOnRepositoryFake {
  @override
  Future<void> deleteRender(String postId) async => throw StateError('refused');
}

class _NoGarment extends TryOnRepositoryFake {
  @override
  Future<TryOnLook> look(String postId) async {
    final base = TryOnRepositoryFake.figmaLook(postId);
    return TryOnLook(
      id: base.id,
      designer: base.designer,
      city: base.city,
      title: base.title,
      fabrics: base.fabrics,
      colours: base.colours,
      fitPoints: base.fitPoints,
      sizeLabel: base.sizeLabel,
      sizeNote: base.sizeNote,
      leadDays: base.leadDays,
    );
  }
}

/// A body that is still being built until [gate] completes.
class _GatedBody extends BodyRepositoryFake {
  _GatedBody();

  final Completer<BodyProfile?> gate = Completer<BodyProfile?>();

  @override
  Future<BodyProfile?> currentBody() => gate.future;
}
