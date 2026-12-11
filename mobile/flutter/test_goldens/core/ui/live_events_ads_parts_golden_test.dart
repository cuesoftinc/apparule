import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/audience_selector.dart';
import 'package:apparule/src/core/ui/broadcast_parts.dart';
import 'package:apparule/src/core/ui/campaign_parts.dart';
import 'package:apparule/src/core/ui/campaign_row.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/event_header.dart';
import 'package:apparule/src/core/ui/live_chat_parts.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/payment_box.dart';
import 'package:apparule/src/core/ui/receipt_row.dart';
import 'package:apparule/src/core/ui/rsvp_control.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/platform_golden.dart';

/// Live Tile (282:1715), Viewer Count Chip, Live Comment Row, Live
/// Composer, Live Reaction, Broadcast Control Bar (282:1844), Stream Status
/// Banner, Date Block, Event Header, RSVP Control (282:1886), Social Event
/// Card (282:1992), Fashion Week Card, Campaign Row (285:3022), Spend Bar,
/// Daily Chart, Estimate Card, Review Result Card, Receipt Row, Audience
/// Selector, Payment Box (285:3363). Light and Dark, iOS and Android.
void main() {
  platformGoldenTest(
    'Live parts',
    fileName: 'live_parts',
    scenarios: <String, Widget Function()>{
      for (final kind in LiveTileKind.values)
        'tile ${kind.name}': () => Center(
          child: LiveTile(
            kind: kind,
            title: 'Ankara Fittings Live',
            host: 'Atelier Ifeoma',
            hostImage: null,
            image: null,
            meta: kind == LiveTileKind.upcoming ? 'Sat 7 PM' : '1.2k',
            onPressed: () {},
          ),
        ),
      'viewer chip': () => const GoldenMediaBackdrop(
        width: 120,
        child: ViewerCountChip(count: '1.2k'),
      ),
      'chat': () => GoldenMediaBackdrop(
        child: Column(
          children: <Widget>[
            const LiveCommentRow(
              name: 'Chinedu Okeke',
              image: null,
              text: 'That Ankara suit is beautiful, how long to make it?',
            ),
            const LiveCommentRow(
              name: 'Atelier Ifeoma',
              image: null,
              text: 'Five days, cut to your measurements.',
              kind: LiveCommentKind.host,
            ),
            AppComposer(
              variant: AppComposerVariant.onMedia,
              controller: TextEditingController(),
              onSend: (_) {},
              hint: 'Add a comment',
              trailing: <Widget>[
                AppComposerAction(
                  icon: AppIcons.heart,
                  label: 'Send a heart',
                  onPressed: () {},
                ),
              ],
            ),
          ],
        ),
      ),
      'reactions': () => const GoldenMediaBackdrop(
        width: 200,
        child: Row(
          children: <Widget>[
            LiveReaction(kind: LiveReactionKind.heart),
            LiveReaction(kind: LiveReactionKind.applause),
            LiveReaction(kind: LiveReactionKind.fire),
          ],
        ),
      ),
      'broadcast on': () => GoldenMediaBackdrop(
        child: BroadcastControlBar(
          microphoneOn: true,
          cameraOn: true,
          onMicrophone: () {},
          onCamera: () {},
          onEnd: () {},
        ),
      ),
      'broadcast off': () => GoldenMediaBackdrop(
        child: BroadcastControlBar(
          microphoneOn: false,
          cameraOn: false,
          onMicrophone: () {},
          onCamera: () {},
          onEnd: () {},
        ),
      ),
      for (final kind in StreamStatusKind.values)
        'status ${kind.name}': () => GoldenMediaBackdrop(
          child: StreamStatusBanner(kind: kind, label: kind.name),
        ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Event parts',
    fileName: 'event_parts',
    scenarios: <String, Widget Function()>{
      'date block': () => const Align(
        alignment: Alignment.centerLeft,
        child: DateBlock(month: 'Dec', day: '12'),
      ),
      'event header': () => const SizedBox(
        height: 520,
        child: EventHeader(
          title: 'Africa Fashion Week Nigeria',
          month: 'Dec',
          day: '12',
          timeLine: 'Sat 12 Dec, 7 PM',
          venueLine: 'Eko Hotel, Lagos',
          hostedBy: 'Hosted by Kemi Aso-Ebi House',
          goingLabel: '1.2k going',
        ),
      ),
      'event large': () => EventCard(
        title: 'Aso Oke Runway',
        month: 'Dec',
        day: '5',
        meta: 'Lagos · 7 PM',
        goingLabel: '86 going',
        onPressed: () {},
      ),
      'event row': () => EventCard(
        layout: EventCardLayout.row,
        title: 'Aso Oke Runway',
        month: 'Dec',
        day: '5',
        meta: 'Lagos · 7 PM',
        onPressed: () {},
      ),
      'fashion week': () => FashionWeekCard(
        name: 'Africa Fashion Week Nigeria',
        range: '12 to 13 Dec 2026',
        place: 'Lagos',
        eventsLabel: '8 events',
        onPressed: () {},
      ),
      for (final value in Rsvp.values)
        'rsvp ${value.name}': () =>
            RsvpControl(value: value, onChanged: (_) {}),
    },
  );

  platformGoldenTest(
    'Ads parts',
    fileName: 'ads_parts',
    scenarios: <String, Widget Function()>{
      for (final status in CampaignRowStatus.values)
        'row ${status.name}': () => CampaignRow(
          name: 'Ankara Suit Promotion',
          status: status,
          statusLabel: status.name,
          spendLine: '₦8,400 of ₦12,500',
          image: null,
          onPressed: () {},
        ),
      for (final state in SpendBarState.values)
        'spend ${state.name}': () => SpendBar(
          spentLabel: '₦8,400 of ₦12,500 spent',
          percentLabel: '67%',
          fraction: 0.67,
          state: state,
        ),
      'chart': () => const DailyChart(
        title: 'Reach per Day',
        caption: 'Fri 4 Dec · 210 people',
        values: <int>[80, 120, 190, 140, 210, 110, 40],
        labels: <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'],
        selected: 4,
      ),
      'chart empty': () => const DailyChart(
        title: 'Reach per Day',
        caption: '',
        values: <int>[0],
        labels: <String>['M'],
        selected: 0,
        kind: DailyChartKind.empty,
      ),
      for (final state in EstimateState.values)
        'estimate ${state.name}': () => EstimateCard(
          state: state,
          title: 'Estimated reach',
          reach: '1.2k to 3.4k people',
          detail: 'Based on ₦12,500 over 7 days',
          belowMinimum: 'The minimum budget is ₦2,000.',
        ),
      for (final result in ReviewResult.values)
        'review ${result.name}': () => ReviewResultCard(
          result: result,
          title: result.name,
          body: 'We check every ad within 1 business day.',
          reasons: result == ReviewResult.rejected
              ? const <String>['The image has too much text']
              : const <String>[],
          actionLabel: result == ReviewResult.rejected
              ? 'Edit and Resubmit'
              : null,
          onAction: () {},
        ),
      'receipt': () => ReceiptRow(
        title: 'Ankara Suit Promotion',
        date: '3 Dec 2026',
        amount: '₦12,500',
        onPressed: () {},
      ),
      'audience': () => AudienceSelector(
        selected: AdAudience.followers,
        onChanged: (_) {},
        labels: const <AdAudience, String>{
          AdAudience.everyone: 'Everyone',
          AdAudience.followers: 'Followers',
          AdAudience.interests: 'Interests',
        },
        descriptions: const <AdAudience, String>{
          AdAudience.everyone: 'People near you and beyond',
          AdAudience.followers: 'People who follow you',
          AdAudience.interests: 'People who like what you make',
        },
      ),
      for (final state in CheckoutState.values)
        'checkout ${state.name}': () => CheckoutPaymentBox(
          state: state,
          amount: '₦12,500',
          title: 'Ad budget',
          actionLabel: 'Pay ₦12,500',
          message: state == CheckoutState.error
              ? 'The payment did not go through'
              : state == CheckoutState.paid
              ? 'Receipt sent to you'
              : null,
          onAction: () {},
        ),
    },
    pumpBeforeTest: pumpFrame,
  );
}
