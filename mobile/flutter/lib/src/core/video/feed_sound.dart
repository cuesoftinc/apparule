import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The sound choice for the session, shared by every video: null until the
/// viewer taps a Sound Toggle, then true (muted) or false (sound on) for the
/// Home feed, the Reels tab and every opened Reel. A surface reads
/// `ref.watch(feedSoundProvider) ?? <its own default>`.
class FeedSound extends Notifier<bool?> {
  @override
  bool? build() => null;

  // ignore: use_setters_to_change_properties, a named call reads clearer at the toggle sites.
  void setMuted({required bool muted}) => state = muted;
}

final NotifierProvider<FeedSound, bool?> feedSoundProvider =
    NotifierProvider<FeedSound, bool?>(FeedSound.new);
