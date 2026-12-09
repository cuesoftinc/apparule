import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart'
    show ConsentRequiredError, NoPersonError, RenderUnavailableError;
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';

/// In-memory fake: the dev bundle's own front picture stands for the
/// portrait.
class PortraitRepositoryFake implements PortraitRepository {
  /// What the next [render] calls answer, in order: a [TryOnRender] to
  /// return or an error to throw. Once spent, a ready picture.
  final List<Object> renders = <Object>[];

  /// How many times the portrait was asked for.
  int rendered = 0;

  /// The portrait [latest] answers; null when none.
  TryOnRender? previous;

  /// The server has the portrait switched off.
  bool renderUnavailable = false;

  /// The person has no front capture photo.
  bool noPerson = false;

  /// The person's photo consent; [render] throws [ConsentRequiredError]
  /// while [photoConsentRequired] holds and nothing has been answered.
  bool? consent;
  bool photoConsentRequired = false;

  /// Every answer given to [setPhotoConsent].
  final List<bool> consentAnswers = <bool>[];

  /// How many times the portraits were deleted.
  int deleted = 0;

  static const TryOnRender sample = TryOnRender.ready(
    imageUrl: '/demo/body-render-front.jpg',
    personKind: TryOnPersonKind.photo,
  );

  @override
  Future<TryOnRender?> latest() async => previous;

  @override
  Future<TryOnRender> render() async {
    rendered++;
    if (renderUnavailable) throw const RenderUnavailableError();
    if (noPerson) throw const NoPersonError();
    if (photoConsentRequired && consent == null) {
      throw const ConsentRequiredError();
    }
    if (renders.isNotEmpty) {
      final next = renders.removeAt(0);
      if (next is TryOnRender) return next;
      if (next is Exception) throw next;
      throw next as Error;
    }
    return sample;
  }

  @override
  Future<void> deletePortrait() async {
    deleted++;
    previous = null;
  }

  @override
  Future<bool> photoConsent() async => consent ?? false;

  @override
  Future<void> setPhotoConsent({required bool allowed}) async {
    consent = allowed;
    consentAnswers.add(allowed);
  }
}
