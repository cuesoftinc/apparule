import 'dart:async' show Timer, unawaited;

import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/confetti_burst.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/step_slide.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/parse_amount.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart'
    show newIdempotencyKey;
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/orders/data/request_draft_store.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/presentation/country_field.dart';
import 'package:apparule/src/features/orders/presentation/look_choice_row.dart';
import 'package:apparule/src/features/orders/presentation/measure_handoff.dart';
import 'package:apparule/src/features/orders/presentation/pad/request_layout.dart';
import 'package:apparule/src/features/orders/presentation/pad/request_pad.dart';
import 'package:apparule/src/features/orders/presentation/request_view_model.dart';
import 'package:apparule/src/features/profile/presentation/own_country.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Soft warning (web `use-request-stepper.ts` isTurnaroundTight parity):
/// the need-by date lands inside the designer's typical turnaround.
@visibleForTesting
bool turnaroundTight(Post post, DateTime? needBy, DateTime now) {
  if (needBy == null || post.turnaroundDays <= 0) return false;
  return needBy.isBefore(now.add(Duration(days: post.turnaroundDays)));
}

/// C5 — the request stepper (MI-10: 24px step slides, confetti ≤800ms), a
/// three-segment step indicator over the step body and the pinned Actions
/// block:
/// Step 1 measurement-snapshot picker (vault sessions newest-first
/// preselected, freshness warnings) · Step 2 notes/budget/delivery
/// (pre-filled from the last order, §6.3; Continue gates on the complete
/// six-field delivery set — web REQUIRED_DELIVERY parity) · Step 3
/// review (expandable frozen snapshot) → submit (failure taxonomy per
/// flows/request.md §1) · success (confetti + "View order"). Snapshot
/// values freeze at submit (order-lifecycle.md §1).
class RequestStepperScreen extends ConsumerStatefulWidget {
  const RequestStepperScreen({
    required this.postId,
    this.fabricId,
    this.colourId,
    super.key,
  });

  final String postId;

  /// The fabric and colour chosen in Try On, carried into the request.
  final String? fabricId;
  final String? colourId;

  @override
  ConsumerState<RequestStepperScreen> createState() =>
      _RequestStepperScreenState();
}

class _RequestStepperScreenState extends ConsumerState<RequestStepperScreen> {
  static const int _steps = 3;

  int _step = 0;

  /// MI-10 (D62): the slide direction — backing up slides in from the
  /// left.
  bool _steppedBack = false;
  String? _sessionId;
  bool _sessionPreselected = false;
  DateTime? _needBy;
  String? _fabric;
  String? _colour;
  Order? _submitted;
  bool _submitting = false;

  /// D38: the submit failure surfacing as an error banner (flows/
  /// request.md §1 taxonomy — duplicate_request offers "View orders").
  OrderErrorCode? _failure;

  /// The server's per-field answer to a refused address, by API field name,
  /// with the text each field held; an edited field loses its error.
  Map<String, String> _fieldErrors = const <String, String>{};
  Map<String, String> _errorValues = const <String, String>{};

  final TextEditingController _notes = TextEditingController();
  final TextEditingController _budget = TextEditingController();
  final TextEditingController _recipient = TextEditingController();
  final TextEditingController _line1 = TextEditingController();
  final TextEditingController _city = TextEditingController();
  final TextEditingController _state = TextEditingController();
  final TextEditingController _country = TextEditingController();
  final TextEditingController _postal = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  bool _deliveryPrefilled = false;
  bool _ownCountryApplied = false;

  /// The draft kept on the phone: one key per attempt, written a moment
  /// after each change and read back when the stepper opens again.
  late final RequestDraftStore _draftStore;
  String? _idempotencyKey;
  Timer? _saveTimer;
  bool _draftApplied = false;

  /// True while the draft or the pre-fill fills the fields, which is no edit.
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _draftStore = ref.read(requestDraftStoreProvider);
    for (final controller in <TextEditingController>[
      _notes,
      _budget,
      _recipient,
      _line1,
      _city,
      _state,
      _country,
      _postal,
      _phone,
    ]) {
      controller.addListener(_scheduleSave);
    }
  }

  @override
  void dispose() {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _saveNow();
    }
    for (final controller in <TextEditingController>[
      _notes,
      _budget,
      _recipient,
      _line1,
      _city,
      _state,
      _country,
      _postal,
      _phone,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, TextEditingController> get _deliveryFields =>
      <String, TextEditingController>{
        'name': _recipient,
        'line1': _line1,
        'city': _city,
        'state': _state,
        'postal_code': _postal,
        'country': _country,
        'phone': _phone,
      };

  /// A delivery field changed: Continue gating re-derives and a field the
  /// server refused drops its error once it is edited.
  void _onDeliveryChanged() {
    setState(() {
      final fields = _deliveryFields;
      _fieldErrors = <String, String>{
        for (final entry in _fieldErrors.entries)
          if (fields[entry.key]?.text == _errorValues[entry.key])
            entry.key: entry.value,
      };
    });
  }

  void _prefillDelivery(DeliveryAddress? delivery) {
    if (_deliveryPrefilled) return;
    if (delivery == null) {
      _prefillOwnCountry();
      return;
    }
    _deliveryPrefilled = true;
    _applying = true;
    _recipient.text = delivery.recipientName;
    _line1.text = delivery.line1;
    _city.text = delivery.city;
    _state.text = delivery.state;
    _country.text = delivery.country;
    _postal.text = delivery.postalCode;
    _phone.text = delivery.phone;
    _applying = false;
  }

  /// With no earlier delivery the country starts on the account's own, else
  /// the device's region, once it is read; a country already typed stays.
  void _prefillOwnCountry() {
    final own = ref.watch(ownCountryProvider);
    if (own == null || _country.text.isNotEmpty || _ownCountryApplied) return;
    _ownCountryApplied = true;
    _applying = true;
    _country.text = own;
    _applying = false;
  }

  /// Puts back what an earlier visit to this post left: the session, the
  /// step, the notes, budget, choices, date and address, under the same key.
  void _applyDraft(RequestContext requestContext) {
    if (_draftApplied) return;
    _draftApplied = true;
    final draft = requestContext.draft;
    _idempotencyKey = draft?.idempotencyKey ?? newIdempotencyKey();
    if (draft == null) return;
    _applying = true;
    _sessionId = draft.sessionId;
    _step = draft.step;
    _notes.text = draft.notes;
    _budget.text = draft.budget;
    _fabric = draft.fabric;
    _colour = draft.colour;
    _needBy = draft.needBy;
    if (draft.delivery case final delivery?
        when delivery.line1.isNotEmpty || delivery.recipientName.isNotEmpty) {
      _deliveryPrefilled = true;
      _recipient.text = delivery.recipientName;
      _line1.text = delivery.line1;
      _city.text = delivery.city;
      _state.text = delivery.state;
      _country.text = delivery.country;
      _postal.text = delivery.postalCode;
      _phone.text = delivery.phone;
    }
    _applying = false;
  }

  void _scheduleSave() {
    if (_applying || !_draftApplied || _submitting || _submitted != null) {
      return;
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _saveNow);
  }

  void _saveNow() {
    final key = _idempotencyKey;
    if (key == null || _submitted != null) return;
    // A draft that cannot be kept is no reason to stop the request.
    unawaited(
      _draftStore
          .write(
            RequestDraft(
              postId: widget.postId,
              idempotencyKey: key,
              sessionId: _sessionId,
              step: _step,
              notes: _notes.text,
              budget: _budget.text,
              fabric: _fabric,
              colour: _colour,
              needBy: _needBy,
              delivery: DeliveryAddress(
                recipientName: _recipient.text,
                phone: _phone.text,
                line1: _line1.text,
                city: _city.text,
                state: _state.text,
                country: _country.text,
                postalCode: _postal.text,
              ),
            ),
          )
          .onError((_, _) {}),
    );
  }

  void _pickSession(String id) {
    setState(() => _sessionId = id);
    _scheduleSave();
  }

  void _pickFabric(String value) {
    setState(() => _fabric = value);
    _scheduleSave();
  }

  void _pickColour(String value) {
    setState(() => _colour = value);
    _scheduleSave();
  }

  void _setNeedBy(DateTime? date) {
    setState(() => _needBy = date);
    _scheduleSave();
  }

  /// D63 (web parity: `setSelectedSessionId(prev ?? complete[0]?.id)`) —
  /// the newest vault session starts selected; Continue starts ready.
  void _preselectSession(List<MeasurementSession> sessions) {
    if (_sessionPreselected || sessions.isEmpty) return;
    _sessionPreselected = true;
    _sessionId ??= sessions.first.id;
  }

  MeasurementSession? _selectedSession(RequestContext context) {
    for (final session in context.sessions) {
      if (session.id == _sessionId) return session;
    }
    return null;
  }

  /// D14 — the six-field REQUIRED_DELIVERY set (web
  /// `use-request-stepper.ts` parity): Continue stays disabled until a
  /// deliverable address exists; a blank address can never submit.
  bool get _deliveryComplete => <TextEditingController>[
    _recipient,
    _phone,
    _line1,
    _city,
    _state,
    _country,
  ].every((controller) => controller.text.trim().isNotEmpty);

  Future<void> _submit(RequestContext requestContext) async {
    final session = _selectedSession(requestContext);
    if (session == null || _submitting) return;
    _saveTimer?.cancel();
    setState(() {
      _submitting = true;
      _failure = null;
      _fieldErrors = const <String, String>{};
    });
    try {
      final order = await ref
          .read(requestViewModelProvider(widget.postId).notifier)
          .submit(
            session: session,
            delivery: DeliveryAddress(
              // D15: the recipient the user actually typed — never a
              // hardcoded persona fallback.
              recipientName: _recipient.text.trim(),
              phone: _phone.text.trim(),
              line1: _line1.text.trim(),
              city: _city.text.trim(),
              state: _state.text.trim(),
              country: isoCountryCode(
                _country.text,
                ref.read(countriesProvider).value,
              ).trim(),
              postalCode: _postal.text.trim(),
            ),
            fabric: _fabric,
            colour: _colour,
            notes: _notes.text.trim(),
            // CLASS 8: the one shared money parser (with the C8 quote
            // sheet) — grouping/symbols never invalidate a budget.
            budgetCents: parseAmountMinor(
              _budget.text,
              currency: requestContext.post.currency,
            ),
            targetDate: _needBy,
            fabricId: widget.fabricId,
            colourId: widget.colourId,
            idempotencyKey: _idempotencyKey,
          );
      _saveTimer?.cancel();
      // MI-20 medium: request submitted.
      AppHaptics.medium();
      setState(() => _submitted = order);
    } on OrderException catch (exception) {
      // D38: the flows/request.md §1 taxonomy surfaces as a banner; the
      // user's whole stepper state survives.
      setState(() {
        _failure = exception.code;
        if (exception.code == OrderErrorCode.addressInvalid &&
            exception.fields.isNotEmpty) {
          // The fields the API named are corrected where they are drawn.
          _fieldErrors = exception.fields;
          _errorValues = <String, String>{
            for (final entry in _deliveryFields.entries)
              entry.key: entry.value.text,
          };
        }
      });
      if (_fieldErrors.isNotEmpty) _goToStep(1);
    } on Object {
      setState(() => _failure = OrderErrorCode.networkFailed);
    } finally {
      if (mounted) setState(() => _submitting = false);
      if (_submitted == null) _saveNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(requestViewModelProvider(widget.postId));

    if (_submitted case final order?) {
      return _SuccessView(
        order: order,
        designerUsername: order.designer.username,
      );
    }

    final pad = context.windowClass.hasRail;
    final step = switch (state) {
      AsyncData(:final value) => _buildStep(context, value, pad: pad),
      _ => null,
    };

    void back() {
      if (_step > 0) {
        _goToStep(_step - 1);
      } else if (context.canPop()) {
        context.pop();
      } else {
        const HomeRoute().go(context);
      }
    }

    if (pad) {
      final look = state.value?.post.media.firstOrNull?.url;
      return RequestPadLayout(
        title: l10n.profileRequestOutfit,
        onBack: back,
        image: look == null ? null : seedMediaImage(look),
        body: switch (state) {
          AsyncData() => step!.body,
          AsyncError() => PadStepFrame(
            step: 1,
            steps: _steps,
            child: PadSnapshotError(
              onRetry: () =>
                  ref.invalidate(requestViewModelProvider(widget.postId)),
            ),
          ),
          _ => PadStepFrame(
            step: 1,
            steps: _steps,
            child: PadSnapshotLoading(
              cta: Button(
                label: l10n.requestContinue,
                expand: true,
                onPressed: null,
              ),
            ),
          ),
        },
      );
    }

    return AppScreen(
      title: l10n.profileRequestOutfit,
      onBack: () {
        if (_step > 0) {
          _goToStep(_step - 1);
        } else if (context.canPop()) {
          context.pop();
        } else {
          const HomeRoute().go(context);
        }
      },
      backLabel: l10n.screenBackLabel,
      actions: <Widget>[?step?.cta],
      actionPlacement: AppActionPlacement.endOfContent,
      body: switch (state) {
        AsyncData() => step!.body,
        AsyncError() => Center(
          child: StateMessage.loadFailed(
            context,
            message: l10n.screenLoadFailed,
            onRetry: () =>
                ref.invalidate(requestViewModelProvider(widget.postId)),
          ),
        ),
        _ => const _StepperSkeleton(),
      },
    );
  }

  Future<void> _pickNeedBy(BuildContext context, {BuildContext? anchor}) async {
    final l10n = context.l10n;
    final now = DateTime.now();
    final picked = await showAppDateSheet(
      context,
      anchor: anchor,
      title: l10n.requestNeedByLabel,
      confirmLabel: l10n.dateSheetConfirm,
      previousMonthLabel: l10n.dateSheetPreviousMonth,
      nextMonthLabel: l10n.dateSheetNextMonth,
      initial: _needBy ?? now.add(const Duration(days: 30)),
      first: now,
      last: now.add(const Duration(days: 365)),
    );
    if (picked != null) _setNeedBy(picked);
  }

  void _goToStep(int step) {
    setState(() {
      _steppedBack = step < _step;
      _step = step;
    });
    _scheduleSave();
  }

  ({Widget body, Widget? cta}) _buildStep(
    BuildContext context,
    RequestContext requestContext, {
    bool pad = false,
  }) {
    _applyDraft(requestContext);
    _prefillDelivery(requestContext.lastDelivery);
    _preselectSession(requestContext.sessions);
    final session = _selectedSession(requestContext);
    final now = ref.watch(clockProvider)();

    final Widget body;
    final Widget? cta;
    final l10n = context.l10n;
    switch (_step) {
      case 0:
        // The Figma empty frame has no Continue: nothing to continue with.
        cta = requestContext.sessions.isEmpty
            ? null
            : Button(
                label: l10n.requestContinue,
                expand: true,
                onPressed: session == null ? null : () => _goToStep(1),
              );
        body = pad && requestContext.sessions.isNotEmpty
            ? PadSnapshotStep(
                sessions: requestContext.sessions,
                selectedId: _sessionId,
                onSelect: _pickSession,
                now: now,
                cta: cta,
              )
            : _SnapshotStep(
                sessions: requestContext.sessions,
                selectedId: _sessionId,
                onSelect: _pickSession,
              );
      case 1:
        final budgetKobo = parseAmountMinor(
          _budget.text,
          currency: requestContext.post.currency,
        );
        final basePrice = requestContext.post.basePriceCents;
        cta = Button(
          label: l10n.requestContinue,
          expand: true,
          // D14: a blank address/phone can never advance to submit.
          onPressed: _deliveryComplete ? () => _goToStep(2) : null,
        );
        final turnaround = turnaroundTight(requestContext.post, _needBy, now)
            ? requestContext.post.turnaroundDays
            : null;
        final below =
            basePrice != null && budgetKobo != null && budgetKobo < basePrice;
        body = pad
            ? PadDetailsStep(
                choices: <Widget>[
                  LookChoiceRow(
                    label: l10n.requestFabricLabel,
                    options: requestContext.fabrics,
                    value: _fabric ?? requestContext.fabric,
                    onPick: _pickFabric,
                  ),
                  LookChoiceRow(
                    label: l10n.requestColourLabel,
                    options: requestContext.colours,
                    value: _colour ?? requestContext.colour,
                    onPick: _pickColour,
                  ),
                ],
                notes: _notes,
                budget: _budget,
                recipient: _recipient,
                line1: _line1,
                city: _city,
                state: _state,
                country: _country,
                postal: _postal,
                phone: _phone,
                errors: _fieldErrors,
                needBy: _needBy,
                onPickNeedBy: (field) =>
                    unawaited(_pickNeedBy(context, anchor: field)),
                onFieldChanged: _onDeliveryChanged,
                budgetBelowBase: below,
                turnaroundDays: turnaround,
                currency: requestContext.post.currency,
                cta: cta,
              )
            : _DetailsStep(
                choices: <Widget>[
                  LookChoiceRow(
                    label: l10n.requestFabricLabel,
                    options: requestContext.fabrics,
                    value: _fabric ?? requestContext.fabric,
                    onPick: _pickFabric,
                  ),
                  LookChoiceRow(
                    label: l10n.requestColourLabel,
                    options: requestContext.colours,
                    value: _colour ?? requestContext.colour,
                    onPick: _pickColour,
                  ),
                ],
                notes: _notes,
                budget: _budget,
                recipient: _recipient,
                line1: _line1,
                city: _city,
                state: _state,
                country: _country,
                postal: _postal,
                phone: _phone,
                errors: _fieldErrors,
                needBy: _needBy,
                onNeedBy: _setNeedBy,
                // D14/D44: gating and warnings re-derive as the user types.
                onFieldChanged: _onDeliveryChanged,
                // D44 (web budgetWarning/turnaroundWarning parity): soft
                // warnings — warn, never block.
                budgetBelowBase:
                    basePrice != null &&
                    budgetKobo != null &&
                    budgetKobo < basePrice,
                turnaroundDays:
                    turnaroundTight(requestContext.post, _needBy, now)
                    ? requestContext.post.turnaroundDays
                    : null,
                currency: requestContext.post.currency,
              );
      default:
        final duplicate = _failure == OrderErrorCode.duplicateRequest;
        cta = pad && duplicate
            ? Button(
                label: l10n.requestViewOrders,
                expand: true,
                onPressed: () => const OrdersRoute().go(context),
              )
            : Button(
                label: l10n.requestSubmit,
                loading: _submitting,
                loadingLabel: pad ? l10n.padRequestSubmitting : null,
                expand: true,
                onPressed: () => _submit(requestContext),
              );
        body = pad
            ? PadReviewStep(
                requestContext: requestContext,
                session: session,
                needBy: _needBy,
                notes: _notes.text,
                budget: _budget.text,
                recipient: _recipient.text,
                line1: _line1.text,
                city: _city.text,
                failure: _failure,
                cta: cta,
              )
            : _ReviewStep(
                requestContext: requestContext,
                session: session,
                needBy: _needBy,
                notes: _notes.text,
                budget: _budget.text,
                line1: _line1.text,
                city: _city.text,
                state: _state.text,
                postal: _postal.text,
                country:
                    countryByCode(
                      ref.watch(countriesProvider).value,
                      isoCountryCode(
                        _country.text,
                        ref.watch(countriesProvider).value,
                      ),
                    )?.name ??
                    _country.text,
                failure: _failure,
              );
    }

    // The Figma empty frame is the state alone: no step indicator.
    if (_step == 0 && requestContext.sessions.isEmpty) {
      return (body: body, cta: null);
    }

    // The iPad frames keep Continue and Submit in the page, under the body.
    if (pad) {
      return (
        body: PadStepFrame(
          step: _step + 1,
          steps: _steps,
          child: StepSlide(
            reverse: _steppedBack,
            child: KeyedSubtree(key: ValueKey<int>(_step), child: body),
          ),
        ),
        cta: null,
      );
    }

    return (
      body: AppStepFrame(
        indicator: AppStepIndicator(
          step: _step + 1,
          steps: _steps,
          label: l10n.requestStepTitle(_step + 1, _steps),
        ),
        // MI-10 (D62): step bodies slide 24px through the shared
        // primitive, keyed by step so the switcher sees the swap.
        child: StepSlide(
          reverse: _steppedBack,
          child: KeyedSubtree(key: ValueKey<int>(_step), child: body),
        ),
      ),
      cta: cta,
    );
  }
}

/// The loading state in the loaded layout: the step indicator, the heading
/// and three snapshot rows, on the same margin and rhythm.
class _StepperSkeleton extends StatelessWidget {
  const _StepperSkeleton();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: appScrollPadding(
          context,
          const EdgeInsets.fromLTRB(
            AppLayoutTokens.pageMargin,
            AppSpaceTokens.s12,
            AppLayoutTokens.pageMargin,
            AppLayoutTokens.sectionGap,
          ),
        ),
        children: const <Widget>[
          Row(
            spacing: AppSpaceTokens.s6,
            children: <Widget>[
              Expanded(child: Skeleton.bone(height: 3)),
              Expanded(child: Skeleton.bone(height: 3)),
              Expanded(child: Skeleton.bone(height: 3)),
            ],
          ),
          SizedBox(height: AppSpaceTokens.s8),
          Skeleton.bone(height: 14, width: 120),
          SizedBox(height: AppLayoutTokens.blockGap),
          Skeleton.bone(height: 20, width: 220),
          SizedBox(height: AppLayoutTokens.blockGap),
          Skeleton.bone(height: 72),
          SizedBox(height: AppLayoutTokens.itemGap),
          Skeleton.bone(height: 72),
          SizedBox(height: AppLayoutTokens.itemGap),
          Skeleton.bone(height: 72),
        ],
      ),
    );
  }
}

/// The padding every step body shares under the step indicator.
const EdgeInsets _stepPadding = EdgeInsets.fromLTRB(
  AppLayoutTokens.pageMargin,
  AppLayoutTokens.blockGap,
  AppLayoutTokens.pageMargin,
  AppLayoutTokens.sectionGap,
);

/// A card of the request: the 20 card padding.
const EdgeInsets _cardPadding = EdgeInsets.all(AppLayoutTokens.cardPadding);

/// Step 1 — the vault snapshot picker (C6/C7 integration): session rows
/// with method, value preview, and the freshness ladder.
class _SnapshotStep extends ConsumerWidget {
  const _SnapshotStep({
    required this.sessions,
    required this.selectedId,
    required this.onSelect,
  });

  final List<MeasurementSession> sessions;
  final String? selectedId;
  final ValueChanged<String> onSelect;

  /// The MI-11 freshness ladder (design.md §2): fresh <30d · aging
  /// 30–90d · stale >90d.
  static StatusPillValue _freshnessOf(
    MeasurementSession session,
    DateTime now,
  ) {
    final days = now.difference(session.createdAt).inDays;
    if (days < 30) return StatusPillValue.fresh;
    if (days < 90) return StatusPillValue.aging;
    return StatusPillValue.stale;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final now = ref.watch(clockProvider)();

    if (sessions.isEmpty) {
      return EmptyStateBody(
        kind: EmptyStateKind.measurements,
        onCta: () => openMeasure(context),
        padding: const EdgeInsets.only(bottom: kHomeIndicatorZone),
      );
    }

    MeasurementSession? selected;
    for (final session in sessions) {
      if (session.id == selectedId) selected = session;
    }

    String detailOf(MeasurementSession session) {
      final preview = session.measurements
          .take(2)
          .map(
            (measurement) =>
                '${humanizeMeasureName(measurement.name, l10n).toLowerCase()} '
                '${formatCm(measurement.valueCm)}',
          )
          .join(' · ');
      final method = session.isManual
          ? l10n.vaultSessionManual
          : l10n.vaultSessionScan;
      return '$method · '
          '${l10n.requestSnapshotMeta(session.measurements.length, preview)}';
    }

    return ListView(
      padding: appScrollPadding(context, _stepPadding),
      children: <Widget>[
        Text(
          l10n.requestStep1Heading,
          style: typography.heading.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        for (final session in sessions)
          Padding(
            padding: const EdgeInsets.only(bottom: AppLayoutTokens.itemGap),
            child: AppChoiceRow(
              title: formatMonthDayYear(session.createdAt),
              detail: detailOf(session),
              trailing: StatusPill(status: _freshnessOf(session, now)),
              selected: session.id == selectedId,
              onChanged: (_) => onSelect(session.id),
            ),
          ),
        if (selected != null &&
            _freshnessOf(selected, now) == StatusPillValue.stale)
          AppBanner(message: l10n.requestStaleWarning, tone: BannerTone.warn),
        const SizedBox(height: AppLayoutTokens.blockGap),
        Text(
          l10n.requestSnapshotFrozen,
          style: typography.caption.copyWith(color: colors.textSecondary),
        ),
        const AppScreenTail(),
      ],
    );
  }
}

/// Step 2 — notes + budget + need-by + §6.3 delivery pre-fill, with the
/// D44 soft-warning banners and the D14 gating callback.
class _DetailsStep extends StatelessWidget {
  const _DetailsStep({
    required this.choices,
    required this.notes,
    required this.budget,
    required this.recipient,
    required this.line1,
    required this.city,
    required this.state,
    required this.country,
    required this.postal,
    required this.phone,
    required this.errors,
    required this.needBy,
    required this.onNeedBy,
    required this.onFieldChanged,
    required this.budgetBelowBase,
    required this.turnaroundDays,
    required this.currency,
  });

  final List<Widget> choices;
  final TextEditingController notes;
  final TextEditingController budget;
  final TextEditingController recipient;
  final TextEditingController line1;
  final TextEditingController city;
  final TextEditingController state;
  final TextEditingController country;
  final TextEditingController postal;
  final TextEditingController phone;

  /// The server's errors by API field name.
  final Map<String, String> errors;
  final DateTime? needBy;
  final ValueChanged<DateTime> onNeedBy;

  /// Fires on every keystroke so the parent re-derives Continue gating
  /// (D14) and the budget warning (D44).
  final VoidCallback onFieldChanged;

  /// D44: budget typed below the designer's base price.
  final bool budgetBelowBase;

  /// D44: non-null (the designer's typical days) when the need-by date
  /// is tighter than the turnaround.
  final int? turnaroundDays;

  /// ISO 4217 code of the post's price; the budget field shows its symbol.
  final String currency;

  Future<void> _pickNeedBy(BuildContext context, {BuildContext? anchor}) async {
    final l10n = context.l10n;
    final now = DateTime.now();
    final picked = await showAppDateSheet(
      context,
      anchor: anchor,
      title: l10n.requestNeedByLabel,
      confirmLabel: l10n.dateSheetConfirm,
      previousMonthLabel: l10n.dateSheetPreviousMonth,
      nextMonthLabel: l10n.dateSheetNextMonth,
      initial: needBy ?? now.add(const Duration(days: 30)),
      first: now,
      last: now.add(const Duration(days: 365)),
    );
    if (picked != null) onNeedBy(picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return ListView(
      padding: appScrollPadding(context, _stepPadding),
      children: <Widget>[
        ...choices,
        AppTextField(
          label: l10n.requestNotesLabel,
          controller: notes,
          maxLines: 3,
          hintText: l10n.requestNotesHint,
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        AppTextField(
          label: l10n.requestBudgetLabel,
          controller: budget,
          keyboardType: TextInputType.number,
          onChanged: (_) => onFieldChanged(),
          hintText: formatMoney(
            majorToMinor(45000, currency: currency),
            currency: currency,
          ).replaceFirst(currencySymbol(currency), '').trim(),
          unit: currencySymbol(currency),
          unitLeading: true,
        ),
        if (budgetBelowBase) ...<Widget>[
          const SizedBox(height: AppLayoutTokens.itemGap),
          AppBanner(message: l10n.requestBudgetWarning, tone: BannerTone.warn),
        ],
        const SizedBox(height: AppLayoutTokens.blockGap),
        Builder(
          builder: (field) => AppSelectField(
            label: l10n.requestNeedByLabel,
            icon: AppIcons.calendar,
            value: needBy == null ? null : formatMonthDayYear(needBy!),
            hintText: l10n.requestNeedByHint,
            onPressed: () => _pickNeedBy(context, anchor: field),
          ),
        ),
        if (turnaroundDays case final days?) ...<Widget>[
          const SizedBox(height: AppLayoutTokens.itemGap),
          AppBanner(
            message: l10n.requestTurnaroundWarning(days),
            tone: BannerTone.warn,
          ),
        ],
        const SizedBox(height: AppLayoutTokens.sectionGap),
        AppSectionHead(l10n.requestDeliveryHeading, inset: 0),
        const SizedBox(height: AppLayoutTokens.itemGap),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppLayoutTokens.blockGap,
          children: <Widget>[
            // D15: recipient name is part of the web REQUIRED_DELIVERY
            // set — an order must never ship addressed to a hardcoded
            // persona.
            for (final (key, fieldLabel, controller, hint)
                in <(String, String, TextEditingController, String)>[
                  (
                    'name',
                    l10n.requestRecipientName,
                    recipient,
                    l10n.padRequestHintName,
                  ),
                  (
                    'line1',
                    l10n.requestAddressLine1,
                    line1,
                    l10n.padRequestHintAddress,
                  ),
                  ('city', l10n.requestCity, city, l10n.padRequestHintCity),
                  ('state', l10n.requestState, state, l10n.fieldHintState),
                  ('country', l10n.requestCountry, country, ''),
                  (
                    'postal_code',
                    l10n.shippingPostalCode,
                    postal,
                    l10n.fieldHintPostalCode,
                  ),
                  ('phone', l10n.requestPhone, phone, l10n.fieldHintPhone),
                ])
              if (key == 'country')
                CountryField(
                  controller: controller,
                  label: fieldLabel,
                  errorText: errors[key],
                  onChanged: onFieldChanged,
                )
              else
                AppTextField(
                  label: fieldLabel,
                  hintText: hint,
                  controller: controller,
                  errorText: errors[key],
                  invalid: errors.containsKey(key),
                  onChanged: (_) => onFieldChanged(),
                ),
            Text(
              l10n.requestDeliveryFooter,
              style: Theme.of(context)
                  .extension<AppTypography>()!
                  .caption
                  .copyWith(
                    color: Theme.of(
                      context,
                    ).extension<AppColors>()!.textSecondary,
                  ),
            ),
          ],
        ),
        const AppScreenTail(),
      ],
    );
  }
}

/// Step 3 — review card + budget card (canvas C5-step3), the D38 failure
/// banner, and the D65 expandable frozen-snapshot values.
class _ReviewStep extends StatefulWidget {
  const _ReviewStep({
    required this.requestContext,
    required this.session,
    required this.needBy,
    required this.notes,
    required this.budget,
    required this.line1,
    required this.city,
    required this.state,
    required this.postal,
    required this.country,
    required this.failure,
  });

  final RequestContext requestContext;
  final MeasurementSession? session;
  final DateTime? needBy;
  final String notes;
  final String budget;
  final String line1;
  final String city;
  final String state;
  final String postal;
  final String country;
  final OrderErrorCode? failure;

  @override
  State<_ReviewStep> createState() => _ReviewStepState();
}

class _ReviewStepState extends State<_ReviewStep> {
  /// D65: the frozen values expand for inspection before submit.
  bool _snapshotOpen = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final post = widget.requestContext.post;
    final session = widget.session;
    final needBy = widget.needBy;
    final notes = widget.notes;
    final budgetKobo = parseAmountMinor(widget.budget, currency: post.currency);

    Widget reviewRow(String label, String value, {Widget? child}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: typography.caption.copyWith(color: colors.textSecondary),
          ),
        ),
        Expanded(
          child:
              child ??
              Text(
                value,
                style: typography.body.copyWith(color: colors.textPrimary),
              ),
        ),
      ],
    );

    const tnum = <FontFeature>[FontFeature.tabularFigures()];

    return ListView(
      padding: appScrollPadding(context, _stepPadding),
      children: <Widget>[
        Text(
          l10n.requestStep3Heading,
          style: typography.heading.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        // D38: submit failures land here as a banner (web RequestStepper
        // parity) — duplicate_request offers the jump to C8.
        if (widget.failure case final failure?) ...<Widget>[
          AppBanner(
            message: switch (failure) {
              OrderErrorCode.duplicateRequest => l10n.requestDuplicateFailed,
              OrderErrorCode.snapshotInvalid ||
              OrderErrorCode.paymentFailed ||
              OrderErrorCode.shippingUnavailable ||
              OrderErrorCode.shipFromMissing ||
              OrderErrorCode.addressInvalid ||
              OrderErrorCode.shippingInvalid ||
              OrderErrorCode.shippingFailed ||
              OrderErrorCode.networkFailed => l10n.requestSubmitFailed,
            },
            tone: BannerTone.error,
            actionLabel: failure == OrderErrorCode.duplicateRequest
                ? l10n.requestViewOrders
                : null,
            onAction: failure == OrderErrorCode.duplicateRequest
                ? () => const OrdersRoute().go(context)
                : null,
          ),
          const SizedBox(height: AppLayoutTokens.blockGap),
        ],
        AppSurface(
          padding: _cardPadding,
          child: Column(
            spacing: AppLayoutTokens.itemGap,
            children: <Widget>[
              reviewRow(
                l10n.requestReviewOutfit,
                '',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      post.caption.split(' — ').first,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: typography.body.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      post.designer.username,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (session case final session?)
                reviewRow(
                  l10n.requestReviewSnapshot,
                  l10n.requestSnapshotSummary(
                    formatDayMonth(session.createdAt),
                    session.isManual
                        ? l10n.vaultSessionManual.toLowerCase()
                        : l10n.vaultSessionScan.toLowerCase(),
                    session.measurements.length,
                  ),
                ),
              reviewRow(
                l10n.requestReviewDelivery,
                <String>[
                  widget.line1.trim(),
                  <String>[
                    widget.city.trim(),
                    <String>[
                      widget.state.trim(),
                      widget.postal.trim(),
                    ].where((part) => part.isNotEmpty).join(' '),
                  ].where((part) => part.isNotEmpty).join(', '),
                  widget.country.trim(),
                ].where((part) => part.isNotEmpty).join('\n'),
              ),
              reviewRow(
                l10n.requestReviewNeedBy,
                needBy == null ? '—' : formatMonthDayYear(needBy),
              ),
              reviewRow(
                l10n.requestReviewNotes,
                notes.trim().isEmpty ? '—' : notes.trim(),
              ),
            ],
          ),
        ),
        // D65 (web parity: the aria-expanded snapshot section): every
        // value about to freeze is inspectable before submit.
        if (session case final session?) ...<Widget>[
          const SizedBox(height: AppLayoutTokens.blockGap),
          AppSurface(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                AppPressable(
                  onPressed: () =>
                      setState(() => _snapshotOpen = !_snapshotOpen),
                  semanticLabel: l10n.requestSnapshotValues(
                    session.measurements.length,
                  ),
                  selected: _snapshotOpen,
                  excludeSemantics: true,
                  builder: (context, state) => Padding(
                    padding: _cardPadding,
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            l10n.requestSnapshotValues(
                              session.measurements.length,
                            ),
                            style: typography.bodyStrong.copyWith(
                              color: state.hovered || state.pressed
                                  ? colors.accentPressed
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          _snapshotOpen
                              ? AppIcons.chevronUp
                              : AppIcons.chevronDown,
                          size: AppIconTokens.sm,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_snapshotOpen)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppLayoutTokens.cardPadding,
                      0,
                      AppLayoutTokens.cardPadding,
                      AppLayoutTokens.cardPadding,
                    ),
                    child: Column(
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        for (final measurement in session.measurements)
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  humanizeMeasureName(
                                    measurement.name,
                                    context.l10n,
                                  ),
                                  style: typography.body.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                              Text(
                                formatCm(measurement.valueCm),
                                style: typography.bodyStrong.copyWith(
                                  color: colors.textPrimary,
                                  fontFeatures: tnum,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppLayoutTokens.blockGap),
        AppSurface(
          padding: _cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Text(
                l10n.requestReviewBudget(
                  budgetKobo == null
                      ? '—'
                      : formatMoney(budgetKobo, currency: post.currency),
                ),
                style: typography.bodyStrong.copyWith(
                  color: colors.textPrimary,
                  fontFeatures: tnum,
                ),
              ),
              Text(
                l10n.requestBudgetExplainer,
                style: typography.caption.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
        const AppScreenTail(),
      ],
    );
  }
}

/// The success frame (canvas C5-success): confetti scatter, check,
/// "Request Sent", View Order and Back to Feed in the Actions block.
class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.order, required this.designerUsername});

  final Order order;
  final String designerUsername;

  @override
  Widget build(BuildContext context) {
    if (context.windowClass.hasRail) {
      return RequestSentPad(
        title: context.l10n.profileRequestOutfit,
        designer: designerUsername,
        lookUrl: order.post.thumbUrl,
        onViewOrder: () =>
            OrderDetailRoute(id: order.id).pushReplacement(context),
        onBackToFeed: () => const HomeRoute().go(context),
      );
    }
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return AppScreen(
      actions: <Widget>[
        Button(
          label: l10n.requestViewOrder,
          expand: true,
          onPressed: () =>
              OrderDetailRoute(id: order.id).pushReplacement(context),
        ),
        Button(
          label: l10n.requestBackToFeed,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => const HomeRoute().go(context),
        ),
      ],
      actionPlacement: AppActionPlacement.endOfContent,
      body: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
        ),
        child: Column(
          children: <Widget>[
            const Spacer(),
            SizedBox(
              height: 220,
              width: double.infinity,
              // MI-10: the ≤800ms burst animates once per order and
              // settles on the canvas frame's static scatter.
              child: ConfettiBurst(
                colors: <Color>[
                  colors.accentDefault,
                  colors.accentPressed,
                  colors.stateFits,
                  colors.stateTight,
                ],
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Icon(
                    AppIcons.check,
                    size: AppIconTokens.hero,
                    color: colors.stateFits,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s24),
            Text(
              l10n.requestSuccessTitle,
              style: typography.heading.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Text(
              l10n.requestSuccessBody(designerUsername),
              textAlign: TextAlign.center,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
            const Spacer(),
            const AppScreenTail(),
          ],
        ),
      ),
    );
  }
}
