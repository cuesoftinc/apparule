/// Why the upload gate refused a photo (docs/flows/upload-gate.md): the
/// gateway answers a publish with a 422 whose code is one of [codes], its
/// plain sentence in [message] and, for an unsure photo only, an
/// [appealToken] the person can send back to ask our team to look at it.
class MediaRefusal {
  const MediaRefusal({
    required this.code,
    required this.message,
    this.appealToken,
  });

  /// The gateway's refusal codes, in the order of severity.
  static const List<String> codes = <String>[
    'refused_unsafe',
    'refused_not_fashion',
    'refused_unsure',
  ];

  /// `refused_not_fashion` · `refused_unsure` · `refused_unsafe`.
  final String code;

  /// The gateway's own sentence — shown as given, never reworded.
  final String message;

  /// Present on `refused_unsure` only.
  final String? appealToken;

  /// Only an unsure photo can be sent for review.
  bool get canAskForReview => appealToken != null;
}

/// Thrown by `PostRepository.createPost` when the gate refuses one of the
/// photos: nothing was published and the draft stays as it was.
class MediaRefusedException implements Exception {
  const MediaRefusedException({required this.index, required this.refusal});

  /// Position of the refused photo in the `media` list that was sent; null
  /// when the answer names none.
  final int? index;
  final MediaRefusal refusal;

  @override
  String toString() => 'MediaRefusedException(#$index ${refusal.code})';
}
