import 'package:apparule/src/core/public_origin.dart';

/// The public links the app shares; each opens in the app when it is
/// installed (universal and app links) and on the web otherwise.
const String kShareOrigin = kPublicOrigin;

String postShareLink(String postId) => '$kShareOrigin/p/$postId';

String reelShareLink(String reelId) => '$kShareOrigin/reels/$reelId';

String profileShareLink(String username) => '$kShareOrigin/u/$username';

String storyShareLink(String username) => '$kShareOrigin/stories/$username';

String eventShareLink(String eventId) => '$kShareOrigin/e/$eventId';
