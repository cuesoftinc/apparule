import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/src/core/data/upload_failure.dart';

/// The sentence an upload that failed shows: the server's own sentence where
/// the person has to act on it (refused, paused, the file, the capability),
/// as given; our own words where the cause is ours or the network's. The
/// offline words appear only when no answer came because the connection
/// failed.
String uploadFailureText(AppLocalizations l10n, UploadFailure failure) {
  final server = failure.serverMessage;
  return switch (failure.kind) {
    UploadFailureKind.refused => server ?? l10n.uploadFailedRefused,
    UploadFailureKind.paused => server ?? l10n.uploadFailedPaused,
    UploadFailureKind.busy => server ?? l10n.uploadFailedBusy,
    UploadFailureKind.starting => l10n.uploadFailedStarting,
    UploadFailureKind.capability => server ?? l10n.uploadFailedCapability,
    UploadFailureKind.file => server ?? l10n.uploadFailedFile,
    UploadFailureKind.unavailable => l10n.uploadFailedUnavailable,
    UploadFailureKind.ticket => l10n.uploadFailedTicket,
    UploadFailureKind.offline => l10n.uploadFailedOffline,
    UploadFailureKind.unknown => l10n.uploadFailedUnknown,
  };
}

/// Whether the failure is best met by choosing another file (it can never
/// go as it is).
bool uploadNeedsAnotherFile(UploadFailure failure) =>
    failure.kind == UploadFailureKind.refused ||
    failure.kind == UploadFailureKind.file;
