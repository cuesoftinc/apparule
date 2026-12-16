import 'package:apparule/src/features/body/data/body_repository_fake.dart'
    show kSampleBodyRendersByChoice;
import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart'
    show
        ConsentRequiredError,
        NoPersonError,
        PhotoConsent,
        RenderUnavailableError;
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';

/// In-memory fake: the dev bundle's own front picture of the body the
/// account chose stands for the portrait, as the server dresses the portrait
/// for that body (a man never gets the woman's picture).
class PortraitRepositoryFake implements PortraitRepository {
  PortraitRepositoryFake({this.bodyChoice});

  /// The account's body choice (Settings > Body); the woman's picture when
  /// there is none to read.
  final Future<BodyChoice?> Function()? bodyChoice;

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

  /// The account never chose its body: [render] throws
  /// [BodyChoiceRequiredError].
  bool bodyChoiceRequired = false;

  /// The person's photo consent, null while never answered; [render] throws
  /// [ConsentRequiredError] while [photoConsentRequired] holds and it is not
  /// allowed (a stored Not Now too, as the server does).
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

  /// The stand-in portrait of [choice]'s body.
  static TryOnRender sampleFor(BodyChoice? choice) => TryOnRender.ready(
    imageUrl:
        kSampleBodyRendersByChoice[choice ?? BodyChoice.women]?.front ??
        sample.imageUrl!,
    personKind: TryOnPersonKind.photo,
  );

  @override
  Future<TryOnRender?> latest() async => previous;

  @override
  Future<TryOnRender> render() async {
    rendered++;
    if (renderUnavailable) throw const RenderUnavailableError();
    if (noPerson) throw const NoPersonError();
    // As the server: no photo goes out until consent is allowed, a stored
    // Not Now included.
    if (photoConsentRequired && consent != true) {
      throw const ConsentRequiredError();
    }
    if (bodyChoiceRequired) throw const BodyChoiceRequiredError();
    if (renders.isNotEmpty) {
      final next = renders.removeAt(0);
      if (next is TryOnRender) return next;
      if (next is Exception) throw next;
      throw next as Error;
    }
    return bodyChoice == null ? sample : sampleFor(await bodyChoice!());
  }

  /// Whether [failure] reads the portrait as failed on the server.
  bool serverFailed = false;

  /// Whether that failure is the picture provider being out of credits.
  bool serverUnavailable = false;

  /// How many times [failure] was read.
  int failedReads = 0;

  @override
  Future<TryOnRender?> failure() async {
    failedReads++;
    return serverFailed
        ? TryOnRender.failed(providerUnavailable: serverUnavailable)
        : null;
  }

  @override
  Future<void> deletePortrait() async {
    deleted++;
    previous = null;
  }

  /// Never answered reads as unasked only where [photoConsentRequired] holds;
  /// otherwise as allowed, so the sample world shows its portrait.
  @override
  Future<PhotoConsent> photoConsent() async => switch (consent) {
    null => photoConsentRequired ? PhotoConsent.unasked : PhotoConsent.allowed,
    true => PhotoConsent.allowed,
    false => PhotoConsent.declined,
  };

  @override
  Future<void> setPhotoConsent({required bool allowed}) async {
    consent = allowed;
    consentAnswers.add(allowed);
  }
}
