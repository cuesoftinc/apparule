import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/audience_selector.dart';
import 'package:apparule/src/core/ui/badge.dart';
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
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      group(
        'live, event and ad parts (${brightness.name} ${platform.name})',
        () {
          Future<void> pump(WidgetTester tester, Widget child) => pumpComponent(
            tester,
            child,
            brightness: brightness,
            platform: platform,
            size: const Size(430, 900),
            alignment: Alignment.topCenter,
          );

          testWidgets('LiveTile kinds and ViewerCountChip', (tester) async {
            var taps = 0;
            for (final kind in LiveTileKind.values) {
              await pump(
                tester,
                LiveTile(
                  kind: kind,
                  title: 'Ankara Fittings Live',
                  host: 'Atelier Ifeoma',
                  hostImage: null,
                  image: null,
                  meta: kind == LiveTileKind.upcoming ? 'Sat 7 PM' : '1.2k',
                  onPressed: () => taps++,
                ),
              );
              final size = tester.getSize(find.byType(LiveTile));
              expect(size.width, 170);
              expect(size.height, closeTo(170 * 4 / 3, 0.01));
              await tester.tap(find.byType(LiveTile));
            }
            expect(taps, 3);
            await pump(tester, const ViewerCountChip(count: '1.2k'));
            expect(find.text('1.2k'), findsOneWidget);
          });

          testWidgets('Live comment, composer, reaction', (tester) async {
            final sent = <String>[];
            final controller = TextEditingController();
            addTearDown(controller.dispose);
            await pump(
              tester,
              Container(
                color: const Color(0xFF3A4358),
                width: 393,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const LiveCommentRow(
                      name: 'Atelier Ifeoma',
                      image: null,
                      text: 'Five days, cut to your measurements.',
                      kind: LiveCommentKind.host,
                    ),
                    AppComposer(
                      variant: AppComposerVariant.onMedia,
                      controller: controller,
                      onSend: sent.add,
                      hint: 'Add a comment',
                      trailing: <Widget>[
                        AppComposerAction(
                          icon: AppIcons.heart,
                          label: 'Send a heart',
                          onPressed: () => sent.add('heart'),
                        ),
                      ],
                    ),
                    for (final kind in LiveReactionKind.values)
                      LiveReaction(
                        kind: kind,
                        onPressed: () => sent.add(kind.name),
                      ),
                  ],
                ),
              ),
            );
            expect(find.text('Host'), findsOneWidget);
            await tester.enterText(find.byType(TextField), 'Lovely');
            await tester.testTextInput.receiveAction(TextInputAction.send);
            await tester.tap(find.bySemanticsLabel('Send a heart'));
            await tester.tap(find.text('🔥'));
            expect(sent, <String>['Lovely', 'heart', 'fire']);
          });

          testWidgets('floating reaction fades out in 1.2 s', (tester) async {
            await pump(
              tester,
              const LiveReaction(kind: LiveReactionKind.heart, floating: true),
            );
            await tester.pump(LiveReaction.life);
            final opacity = tester.widget<Opacity>(find.byType(Opacity));
            expect(opacity.opacity, 0);
          });

          testWidgets('BroadcastControlBar and StreamStatusBanner', (
            tester,
          ) async {
            final taps = <String>[];
            for (final mic in <bool>[true, false]) {
              await pump(
                tester,
                Container(
                  color: const Color(0xFF3A4358),
                  width: 393,
                  child: BroadcastControlBar(
                    microphoneOn: mic,
                    cameraOn: mic,
                    onMicrophone: () => taps.add('mic'),
                    onCamera: () => taps.add('cam'),
                    onEnd: () => taps.add('end'),
                  ),
                ),
              );
              await tester.tap(
                find.bySemanticsLabel(
                  mic ? 'Mute microphone' : 'Unmute microphone',
                ),
              );
            }
            await tester.tap(find.text('End'));
            expect(taps, <String>['mic', 'mic', 'end']);
            for (final kind in StreamStatusKind.values) {
              await pump(
                tester,
                SizedBox(
                  width: 361,
                  child: StreamStatusBanner(kind: kind, label: kind.name),
                ),
              );
              expect(find.text(kind.name), findsOneWidget);
            }
          });

          testWidgets('Event parts and RSVP morph', (tester) async {
            final picked = <Rsvp>[];
            await pump(
              tester,
              SingleChildScrollView(
                child: SizedBox(
                  width: 393,
                  child: Column(
                    children: <Widget>[
                      RsvpControl(value: Rsvp.notGoing, onChanged: picked.add),
                      const DateBlock(month: 'Dec', day: '12'),
                      const EventHeader(
                        title: 'Africa Fashion Week Nigeria',
                        month: 'Dec',
                        day: '12',
                        timeLine: 'Sat 12 Dec, 7 PM',
                        venueLine: 'Eko Hotel, Lagos',
                        hostedBy: 'Hosted by Kemi Aso-Ebi House',
                        goingLabel: '1.2k going',
                      ),
                      EventCard(
                        title: 'Aso Oke Runway',
                        month: 'Dec',
                        day: '5',
                        meta: 'Lagos · 7 PM',
                        goingLabel: '86 going',
                        onPressed: () => picked.add(Rsvp.notGoing),
                      ),
                      EventCard(
                        layout: EventCardLayout.row,
                        title: 'Aso Oke Runway',
                        month: 'Dec',
                        day: '5',
                        meta: 'Lagos · 7 PM',
                        onPressed: () => picked.add(Rsvp.notGoing),
                      ),
                      FashionWeekCard(
                        name: 'Africa Fashion Week Nigeria',
                        range: '12 to 13 Dec 2026',
                        place: 'Lagos',
                        eventsLabel: '8 events',
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.tap(find.text('Interested'));
            await tester.tap(find.text('Going'));
            expect(picked, <Rsvp>[Rsvp.interested, Rsvp.going]);
            expect(find.text('DEC'), findsWidgets);
            expect(find.text('Lagos · 12 to 13 Dec 2026'), findsOneWidget);
          });

          testWidgets('RSVP chosen again returns to Not Going', (tester) async {
            final picked = <Rsvp>[];
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: RsvpControl(value: Rsvp.going, onChanged: picked.add),
              ),
            );
            await tester.tap(find.text('Going'));
            expect(picked, <Rsvp>[Rsvp.notGoing]);
          });

          testWidgets('CampaignRow statuses map to badge kinds', (
            tester,
          ) async {
            var taps = 0;
            for (final status in CampaignRowStatus.values) {
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: CampaignRow(
                    name: 'Ankara Suit Promotion',
                    status: status,
                    statusLabel: status.name,
                    spendLine: '₦8,400 of ₦12,500',
                    image: null,
                    onPressed: () => taps++,
                  ),
                ),
              );
              expect(tester.getSize(find.byType(CampaignRow)).height, 72);
              expect(
                tester.widget<AppBadge>(find.byType(AppBadge)).kind,
                status.badge,
              );
              await tester.tap(find.byType(CampaignRow));
            }
            expect(taps, CampaignRowStatus.values.length);
          });

          testWidgets('a CampaignRow with nothing to open draws no chevron '
              'and is no button', (tester) async {
            for (final (onPressed, chevrons) in <(VoidCallback?, Matcher)>[
              (() {}, findsOneWidget),
              (null, findsNothing),
            ]) {
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: CampaignRow(
                    name: 'Ankara Suit Promotion',
                    status: CampaignRowStatus.rejected,
                    statusLabel: 'Rejected',
                    image: null,
                    onPressed: onPressed,
                  ),
                ),
              );
              expect(find.byIcon(AppIcons.chevronRight), chevrons);
              expect(
                find.byType(AppTapArea),
                onPressed == null ? findsNothing : findsOneWidget,
              );
              expect(tester.getSize(find.byType(CampaignRow)).height, 72);
              expect(
                find.bySemanticsLabel('Ankara Suit Promotion, Rejected'),
                findsOneWidget,
              );
            }
          });

          testWidgets('SpendBar, DailyChart, EstimateCard, ReviewResultCard', (
            tester,
          ) async {
            final picked = <int>[];
            await pump(
              tester,
              SingleChildScrollView(
                child: SizedBox(
                  width: 361,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (final state in SpendBarState.values)
                        SpendBar(
                          spentLabel: '₦8,400 of ₦12,500 spent',
                          percentLabel: '67%',
                          fraction: 0.67,
                          state: state,
                        ),
                      DailyChart(
                        title: 'Reach per Day',
                        caption: 'Fri 4 Dec · 210 people',
                        values: const <int>[80, 120, 190, 140, 210, 110, 40],
                        labels: const <String>[
                          'M',
                          'T',
                          'W',
                          'T',
                          'F',
                          'S',
                          'S',
                        ],
                        selected: 4,
                        onSelect: picked.add,
                      ),
                      const DailyChart(
                        title: 'Reach per Day',
                        caption: '',
                        values: <int>[0],
                        labels: <String>['M'],
                        selected: 0,
                        kind: DailyChartKind.empty,
                      ),
                      for (final state in EstimateState.values)
                        EstimateCard(
                          state: state,
                          title: 'Estimated reach',
                          reach: '1.2k to 3.4k people',
                          detail: 'Based on ₦12,500 over 7 days',
                          belowMinimum: 'The minimum budget is ₦2,000.',
                        ),
                      for (final result in ReviewResult.values)
                        ReviewResultCard(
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
                    ],
                  ),
                ),
              ),
            );
            expect(find.text('Estimated reach'), findsNWidgets(3));
            expect(find.text('The minimum budget is ₦2,000.'), findsOneWidget);
            await tester.tap(find.bySemanticsLabel('W, 190'));
            expect(picked, <int>[2]);
          });

          testWidgets('Receipt, audience, checkout box', (tester) async {
            final taps = <String>[];
            AdAudience? chosen;
            await pump(
              tester,
              SingleChildScrollView(
                child: SizedBox(
                  width: 393,
                  child: Column(
                    children: <Widget>[
                      ReceiptRow(
                        title: 'Ankara Suit Promotion',
                        date: '3 Dec 2026',
                        amount: '₦12,500',
                        onPressed: () => taps.add('receipt'),
                      ),
                      AudienceSelector(
                        selected: AdAudience.everyone,
                        onChanged: (v) => chosen = v,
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
                        CheckoutPaymentBox(
                          state: state,
                          amount: '₦12,500',
                          title: 'Ad budget',
                          actionLabel: 'Pay ₦12,500',
                          message: state == CheckoutState.error
                              ? 'The payment did not go through'
                              : null,
                          onAction: () => taps.add(state.name),
                        ),
                    ],
                  ),
                ),
              ),
            );
            await tester.tap(find.text('Ankara Suit Promotion'));
            await tester.tap(find.text('Interests'));
            expect(chosen, AdAudience.interests);
            expect(taps, <String>['receipt']);
          });
        },
      );
    }
  }
}
