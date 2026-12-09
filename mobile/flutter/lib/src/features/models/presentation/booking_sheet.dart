import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the booking request sheet for [profile]: the dates, an optional
/// event of the requester's, a note and a rate offer. Resolves true once the
/// request is sent.
Future<bool?> showBookingSheet(
  BuildContext context, {
  required ModelProfile profile,
}) => Sheet.show<bool>(
  context,
  title: context.l10n.bookingRequestTitle(profile.person.displayName),
  child: BookingForm(profile: profile),
);

class BookingForm extends ConsumerStatefulWidget {
  const BookingForm({required this.profile, super.key});

  final ModelProfile profile;

  @override
  ConsumerState<BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends ConsumerState<BookingForm> {
  final TextEditingController _note = TextEditingController();
  final TextEditingController _rate = TextEditingController();
  DateTime? _from;
  DateTime? _to;
  Event? _event;
  int? _rateMinor;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    _rate.dispose();
    super.dispose();
  }

  DateTime get _today {
    final now = ref.read(clockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> _pick({
    required bool start,
    required BuildContext anchor,
  }) async {
    final l10n = context.l10n;
    final today = _today;
    final first = start ? today : (_from ?? today);
    final picked = await showAppDateSheet(
      context,
      title: l10n.bookingPickDate,
      confirmLabel: l10n.bookingConfirmDate,
      previousMonthLabel: l10n.bookingPreviousMonth,
      nextMonthLabel: l10n.bookingNextMonth,
      initial: (start ? _from : _to) ?? first,
      first: first,
      last: today.add(const Duration(days: 730)),
      anchor: anchor,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _error = null;
      if (start) {
        _from = picked;
        if (_to != null && _to!.isBefore(picked)) _to = null;
      } else {
        _to = picked;
      }
    });
  }

  Future<void> _send() async {
    final l10n = context.l10n;
    final from = _from;
    if (from == null) {
      setState(() => _error = l10n.bookingDatesRequired);
      return;
    }
    final currency = ref.read(viewerCurrencyProvider);
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(modelsRepositoryProvider)
          .requestBooking(
            widget.profile.person.username,
            BookingRequest(
              startsOn: from,
              endsOn: _to,
              eventId: _event?.id,
              note: _note.text.trim(),
              rateOfferMinor: _rateMinor,
              currency: _rateMinor == null ? null : currency,
            ),
          );
      ref.invalidate(bookingsProvider(BookingSide.requester));
      if (!mounted) return;
      showAppToast(context, l10n.bookingSentToast, kind: ToastKind.success);
      Navigator.of(context).pop(true);
    } on DateTakenError {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = l10n.bookingDateTaken;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = l10n.bookingFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final currency = ref.watch(viewerCurrencyProvider);
    final events = <Event>[
      for (final event in ref.watch(eventsListProvider).value ?? <Event>[])
        if (event.isHost && event.status == EventStatus.upcoming) event,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Builder(
          builder: (anchor) => AppSelectField(
            label: l10n.bookingFrom,
            value: _from == null ? null : formatMonthDayYear(_from!),
            hintText: l10n.bookingPickDate,
            onPressed: _sending
                ? null
                : () => unawaited(_pick(start: true, anchor: anchor)),
          ),
        ),
        Builder(
          builder: (anchor) => AppSelectField(
            label: l10n.bookingTo,
            value: _to == null ? null : formatMonthDayYear(_to!),
            hintText: l10n.bookingPickDate,
            onPressed: _sending || _from == null
                ? null
                : () => unawaited(_pick(start: false, anchor: anchor)),
          ),
        ),
        if (events.isNotEmpty) ...<Widget>[
          Text(
            l10n.bookingEventLabel,
            style: type.label.copyWith(color: colors.textPrimary),
          ),
          ChipRow.filter(
            labels: <String>[
              l10n.bookingEventNone,
              for (final event in events) event.title,
            ],
            selected: <int>{
              if (_event == null) 0 else events.indexOf(_event!) + 1,
            },
            onToggle: (index) => setState(
              () => _event = index == 0 ? null : events[index - 1],
            ),
          ),
        ],
        AppTextField(
          label: l10n.bookingNote,
          controller: _note,
          hintText: l10n.bookingNoteHint,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
          enabled: !_sending,
        ),
        if (currency != null)
          MoneyInput(
            controller: _rate,
            currency: currency,
            label: l10n.bookingRate,
            enabled: !_sending,
            onChanged: (minor) => _rateMinor = minor,
          ),
        if (_error case final error?)
          Text(
            error,
            style: type.caption.copyWith(color: colors.stateDanger),
          ),
        Button(
          label: l10n.bookingSend,
          expand: true,
          loading: _sending,
          onPressed: _sending ? null : _send,
        ),
      ],
    );
  }
}
