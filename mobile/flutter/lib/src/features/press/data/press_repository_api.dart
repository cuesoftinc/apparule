import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';

/// The real press calls over `/api/v1`.
class PressRepositoryApi implements PressRepository {
  PressRepositoryApi({required this._dio, MediaUploader? uploader})
    : _uploader = uploader ?? MediaUploader(_dio);

  final Dio _dio;
  final MediaUploader _uploader;

  Future<Map<String, dynamic>> _body(Future<Response<Object?>> call) async {
    final response = await call;
    return mapOf(response.data);
  }

  @override
  Future<PressProfile?> myProfile() async {
    try {
      return await mapApiErrors(
        () async => PressProfile.fromJson(
          await _body(_dio.get<Object?>('/api/v1/me/press-profile')),
        ),
      );
    } on Object catch (error) {
      if (error is NoAccessError && error.reason == 'press_required') {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<PressProfile> saveProfile(PressProfile profile) => mapApiErrors(
    () async {
      return PressProfile.fromJson(
        await _body(
          _dio.put<Object?>('/api/v1/me/press-profile', data: profile.toJson()),
        ),
      );
    },
  );

  @override
  Future<PressProfile> requestVerification({
    String evidenceUrl = '',
    String note = '',
  }) => mapApiErrors(() async {
    return PressProfile.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/me/press-profile/verification',
          data: <String, Object?>{'evidence_url': evidenceUrl, 'note': note},
        ),
      ),
    );
  });

  @override
  Future<void> leave() => mapApiErrors(
    () async => _dio.delete<Object?>('/api/v1/me/press-profile'),
  );

  @override
  Future<List<Accreditation>> myAccreditations() => mapApiErrors(
    () async => <Accreditation>[
      for (final json in await fetchAll(_dio, '/api/v1/me/accreditations'))
        Accreditation.fromJson(json),
    ],
  );

  @override
  Future<Accreditation> requestAccreditation(
    String eventId, {
    String note = '',
  }) => mapApiErrors(() async {
    return Accreditation.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/events/$eventId/accreditations',
          data: <String, Object?>{'note': note},
        ),
      ),
    );
  });

  @override
  Future<void> withdrawAccreditation(String id) => mapApiErrors(
    () async => _dio.delete<Object?>('/api/v1/accreditations/$id'),
  );

  @override
  Future<List<Accreditation>> eventAccreditations(String eventId) =>
      mapApiErrors(
        () async => <Accreditation>[
          for (final json in await fetchAll(
            _dio,
            '/api/v1/events/$eventId/accreditations',
          ))
            Accreditation.fromJson(json),
        ],
      );

  @override
  Future<Accreditation> decideAccreditation(
    String id, {
    required bool approve,
  }) => mapApiErrors(() async {
    return Accreditation.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/accreditations/$id/${approve ? 'approve' : 'decline'}',
        ),
      ),
    );
  });

  @override
  Future<PressKit> designerKit(String username) => mapApiErrors(() async {
    return PressKit.fromJson(
      await _body(
        _dio.get<Object?>(
          '/api/v1/designers/${Uri.encodeComponent(username)}/press-kit',
        ),
      ),
    );
  });

  @override
  Future<PressKit> eventKit(String eventId) => mapApiErrors(() async {
    return PressKit.fromJson(
      await _body(_dio.get<Object?>('/api/v1/events/$eventId/press-kit')),
    );
  });

  @override
  Future<PressKit> saveDesignerKit(PressKitDraft draft) =>
      mapApiErrors(() async {
        return PressKit.fromJson(
          await _body(
            _dio.put<Object?>('/api/v1/me/press-kit', data: draft.toJson()),
          ),
        );
      });

  @override
  Future<PressKit> saveEventKit(String eventId, PressKitDraft draft) =>
      mapApiErrors(() async {
        return PressKit.fromJson(
          await _body(
            _dio.put<Object?>(
              '/api/v1/events/$eventId/press-kit',
              data: draft.toJson(),
            ),
          ),
        );
      });

  @override
  Future<void> removeKitImage(String kitId, String imageId) => mapApiErrors(
    () async =>
        _dio.delete<Object?>('/api/v1/press-kits/$kitId/images/$imageId'),
  );

  @override
  Future<PressKitImage> addKitImage(
    String kitId,
    String path, {
    String caption = '',
    PressKitImageKind kind = PressKitImageKind.photo,
  }) => mapApiErrors(() async {
    final mediaId = await _uploader.upload(
      UploadSource(path),
      kind: 'event_cover',
    );
    final json = await _body(
      _dio.post<Object?>(
        '/api/v1/press-kits/$kitId/images',
        data: <String, Object?>{
          'media_id': mediaId,
          'caption': caption,
          'kind': kind.name,
        },
      ),
    );
    return PressKitImage.fromJson(json);
  });

  @override
  Future<List<PressReplay>> replays() => mapApiErrors(
    () async => <PressReplay>[
      for (final json in await fetchAll(_dio, '/api/v1/press/replays'))
        PressReplay.fromJson(json),
    ],
  );

  @override
  Future<KitDownloads> kitDownloads(String kitId) => mapApiErrors(() async {
    return KitDownloads.fromJson(
      await _body(_dio.get<Object?>('/api/v1/press-kits/$kitId/downloads')),
    );
  });

  @override
  Future<KitDownload> kitDownload(String kitId, String fileId) =>
      mapApiErrors(() async {
        return KitDownload.fromJson(
          await _body(
            _dio.get<Object?>('/api/v1/press-kits/$kitId/downloads/$fileId'),
          ),
        );
      });

  @override
  Future<PressProfile> publicProfile(String username) => mapApiErrors(() async {
    return PressProfile.fromJson(
      await _body(
        _dio.get<Object?>('/api/v1/press/${Uri.encodeComponent(username)}'),
      ),
    );
  });

  @override
  Future<PressAccess> liveAccess(String streamId) => mapApiErrors(() async {
    return PressAccess.fromJson(
      await _body(_dio.get<Object?>('/api/v1/live/$streamId/press-access')),
    );
  });

  @override
  Future<List<StaffVerification>> staffQueue({
    required VerificationKind kind,
    VerificationStatus state = VerificationStatus.pending,
  }) => mapApiErrors(
    () async => <StaffVerification>[
      for (final json in await fetchAll(
        _dio,
        '/api/v1/staff/verifications',
        query: <String, Object?>{'kind': kind.name, 'state': state.name},
      ))
        StaffVerification.fromJson(json),
    ],
  );

  @override
  Future<StaffVerification> decideVerification(
    VerificationKind kind,
    String username, {
    required bool approve,
    String note = '',
  }) => mapApiErrors(() async {
    return StaffVerification.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/staff/verifications/${kind.name}/${Uri.encodeComponent(username)}',
          data: <String, Object?>{
            'decision': approve ? 'approve' : 'reject',
            'note': note,
          },
        ),
      ),
    );
  });
}
