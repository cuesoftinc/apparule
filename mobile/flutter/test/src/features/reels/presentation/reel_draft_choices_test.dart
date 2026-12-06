import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const clip = Duration(seconds: 10);

  test('an untouched draft sends the whole clip with the default still', () {
    expect(const ReelDraft(video: '/c.mp4', clip: clip).choices, isNull);
  });

  test('moved handles send the kept part as seconds into the source', () {
    final choices = const ReelDraft(
      video: '/c.mp4',
      clip: clip,
      start: 0.2,
      end: 0.9,
    ).choices!;
    expect(choices.fields, {'trim_start': '2.000', 'trim_end': '9.000'});
    expect(choices.coverPath, isNull);
  });

  test('a handle left at its end sends no cut', () {
    final choices = const ReelDraft(
      video: '/c.mp4',
      clip: clip,
      start: 0.3,
    ).choices!;
    expect(choices.fields.keys, contains('trim_start'));
    expect(choices.fields['trim_end'], '10.000');
  });

  test('a tapped cover frame is a time inside the kept part', () {
    // 5 s kept from 2 s: four frames, the third is the middle of the third quarter.
    final choices = const ReelDraft(
      video: '/c.mp4',
      clip: clip,
      start: 0.2,
      end: 0.7,
      cover: 2,
      coverChosen: true,
    ).choices!;
    expect(choices.fields['cover_at'], '3.125');
  });

  test('a cover not tapped sends no frame time', () {
    final choices = const ReelDraft(
      video: '/c.mp4',
      clip: clip,
      start: 0.1,
    ).choices!;
    expect(choices.fields.containsKey('cover_at'), isFalse);
  });

  test('an uploaded cover picture replaces a chosen frame', () {
    final choices = const ReelDraft(
      video: '/c.mp4',
      clip: clip,
      cover: 1,
      coverChosen: true,
      coverPicture: '/cover.jpg',
    ).choices!;
    expect(choices.coverPath, '/cover.jpg');
    expect(choices.fields, isEmpty);
  });

  test('tapping a frame after an upload drops the uploaded picture', () {
    final draft = const ReelDraft(
      video: '/c.mp4',
      clip: clip,
      coverPicture: '/cover.jpg',
    ).copyWith(cover: 3, clearCoverPicture: true);
    expect(draft.coverPicture, isNull);
  });
}
