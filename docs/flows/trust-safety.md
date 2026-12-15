# Flow: Trust and Safety for the Social Set

> Additions to the baseline in [engineering.md](../engineering.md) §2 and
> [data-model.md](../data-model.md) §6.2 (report, block, moderation queue) for
> stories, Reels, messages, live, events and ads. Rules: D72, D81, D85, D86;
> ruling C25 for uploads. Ships inside each phase, never after (D64).
> **[Specified 2026-12-04, not built]**: the code has the post, comment and
> account reports and silent blocks; it has no age field, no story, message,
> live, event or ad report subject.

## 1. Reporting

Every card, viewer and screen of the social set has a ⋯ menu with **Report**; the sheet takes a reason and an optional note (500 characters) and answers
`201`. Reporting is allowed on anything the reporter can see; it never tells the reported account who reported.

| Subject (`subject_kind`) | Reported from | Staff see |
| --- | --- | --- |
| `post` (a Reel or replay is a post) | card, Reel player | the post and its media, the author, the report count |
| `story` | Story Viewer | the story media, its text and look tag, the author |
| `live` | Live Viewer | a live frame now and the stream's last three frames the gate scored, the host; staff may cut |
| `event` | Event page | the event page |
| `message` | a message's long press | the held evidence (§2): that message and the 20 around it |
| `conversation` | Chat or Group Info | the same evidence for the conversation's last 20 messages |
| `account` | a profile | the profile and its recent reported items |
| `ad` | the ad menu | the creative, the campaign's audience and the advertiser |
| `comment` (existing) | a comment | unchanged |

Reasons: `spam`, `inappropriate`, `counterfeit`, `harassment`, `other` (existing) plus `minor_safety`, `scam`, `impersonation`,
`misleading_ad` (ads only) and `intellectual_property`; `blocked` is filed only by a block (§3), never by a person. The Report Sheet's **Child Safety** reason (app and web, on every subject: post, comment, story, Reel, live stream, event, message, conversation or group, profile and ad) files `minor_safety`.

- Five distinct reporters hide a story, a live chat message or an ad **pending review** (D81); the owner of the item sees it as "Under review".
- The staff queue (`GET /moderation/queue`) puts child safety (`minor_safety`) rows on top, then sorts by the targets of D86 (`minor_safety` within 1 hour, `scam`, `impersonation` and unsafe within 4, the rest within 24) and then by report count. A subject with a child safety report shows that report as its row. A child safety report is never dismissed by anything but a decision on it: dismissing another report on the same subject, or approving an ad under review, leaves it open (`TestAChildSafetyReportTopsTheQueueAndIsNeverDismissedForAnother`).
- Staff actions: `hide_post`, `hide_story`, `hide_event`, `cut_live`, `pause_ad`, `restrict_messaging` (7 or 30 days), `suspend_account`, `remove_message`, `remove_member`, `dismiss`, `approve_upload`; each stores `actioned_by` and the time. A live chat message report is hidden with `hide_post`; `cut_live` ends only a reported stream.
- **Chat reports** (ruling C115): on a `message` report staff can `remove_message` (that message), `restrict_messaging` or `suspend_account` (its sender) or `dismiss`. On a `conversation` report (a chat, or a group from Group Info) they can `remove_message` naming the held messages (`message_ids`, only lines its evidence hold keeps), `restrict_messaging`, `suspend_account` or, in a group, `remove_member`, naming the member in `account` (someone who is or was in it), or `dismiss`. A removed message is removed for every participant: its row becomes the tombstone the sender's own delete leaves, so everyone reads "Message deleted" in its place (the same line and part), its photo is dropped from storage and no longer served, a shared look is unlinked, and nothing is pushed or notified again (message notifications never carry the text). What staff and the report need stays in the evidence hold (§2): the text, the shared look's reference and a copy of the photo under `evidence/`, for the hold's 30 days from the report; a removal does not end the hold early, as a dismissal does. A member removed by staff leaves the group as the owner's Remove does, the group reads "Apparule removed {name}", and an owner's role passes to whoever has been in the group longest. The product has no closed or read-only group, so there is no such action. Walked in `TestStaffRemoveAReportedMessageForEveryParticipantAndKeepItForTheReport` and `TestStaffActOnAReportedConversationAndGroup`.
- **The reporter hears the decision** (Report Sent says "We will review this … and let you know what we decide"): when staff act on a report, every person whose open report on that subject the action answers gets one `report_update` notification in their activity list (Notifications in the app, `/dashboard/notifications` on the web) and as a push, "We acted on the {post} you reported" or, for `dismiss`, "The {post} you reported broke no rules". It never names the other account, what was done to it, or who reported; `blocked` and `appeal` rows tell no one. Walked in `TestAStaffDecisionTellsEveryReporter`.

## 2. The evidence hold

Stories expire in a day and messages can be deleted, so a report copies what it needs before anything goes: `EVIDENCE_HOLD` (data-model.md §7.8)
holds the reported item's media (a copy under `evidence/`) and, for a message or conversation, the reported message and the 20 around it. It is the **only** place staff read chat message text (an order in dispute has its own thread, which staff read through the dispute, every read audited, `StaffMessages`);
there is no staff browse of conversations. It is deleted after 30 days or when the report is dismissed, whichever is first; the deletion of the account it is about never removes it sooner, and a report about a deleted account keeps that person's name and words for its review for no more than 30 days from the report, and sooner once it is closed with no hold left; the deletion of the reporter's account passes it to another report on the same subject, or removes it when there is none (flows/auth.md §4). A reported live stream's recording is kept the same way
(§5); it is otherwise deleted.

## 3. Blocking and minors

**Blocks** (extending data-model.md §6.2; still silent and still never notified): a blocked account sees none of the blocker's stories, Reels, live streams, events or ads
(the ads side is the serving rule in flows/ads.md §6), cannot follow, comment, request, join live, react, or message the blocker, and gets `messaging_unavailable`
for every messaging attempt so a block is never revealed. A direct conversation between the pair disappears for the blocker and is locked for the other; a group
survives (the blocker may leave and the blocked account cannot be added). **Existing orders survive a block** and their threads lock to order-essential messages, as before.

What a block means, both ways, in one list (enforced in `api/common` and walked call by call in `TestABlockedPairCanDoNothingToEachOther`):

| Either side of a block | Answer |
| --- | --- |
| reads the other's profile, looks, followers, reposts, a look or its comments | `404 not_found`, as for an account that does not exist |
| follows, likes, saves, shares, reposts, comments on or requests from the other | `404 not_found` |
| reports the other or their content | `404 not_found` (report before blocking; the Report Sheet's Sent state offers Block) |
| messages the other, starts a chat, adds them to a group, replies to a story | `409 messaging_unavailable` |
| sees the other in a feed, the story tray, Reels, live, events, search, suggestions or recipients | never listed |
| existing orders | kept; their thread locks to order-essential messages |

**A block tells staff** (Apple guideline 1.2: blocking also notifies the developer): every new block files one `blocked` row in the staff queue (`GET /moderation/queue`, subject `account`), with the blocker as reporter, the blocked account as subject, and as its detail the content the block was made from (`POST /blocks/{account}` takes an optional `{from_kind, from_id}`, the Report Sheet's subject: "Blocked from post …", "Blocked from the profile"). The source is named only when it resolves, as a report subject would, to the blocked account's own content that the blocker can see (or a conversation they share); any other source reads "Blocked". It has the 24 hour review target, one open row per pair, never notifies the blocked account and changes nothing the blocker reads; `blocked` is not a reason a person can file. In the queue a subject's block signals share one row and people's reports on it share another, so neither ever stands for the other: whichever came first, staff see the report with its reporters counted and the block's who, whom and from; dismissing the block settles only block signals and tells no reporter, and a decision on the reports leaves the block row open. Walked in `TestABlockRowNeverStandsForAReport`. The row has its own allowance, 20 an hour per account (reports allow 10), and an account being deleted files none: past either, the block still lands and no row is filed. Walked in `TestABlockTellsStaffAndNotTheBlockedAccount`, `TestABlockNamesOnlyContentTheBlockedAccountOwns` and `TestBlockSignalsAreBoundedAndSkipDepartingAccounts`.

**Every screen drops a block at once.** The apps run one post-block step on every block and unblock (mobile `BlockActions`, web `block-events`), and every list of other people's content re-reads from the server, which already leaves the blocked pair out. On mobile that is Home and its list tabs, the story tray, the curated feeds, Explore and Discover Reels, Reels, post details, comment lists and sheets, story groups and an own story's viewers, profiles with their Reels, Reposts and Tagged tabs, an ad's advertiser line, follow lists and the following set, notifications, the inbox, requests, the unread count, the people list, Group Info and a look shared in a chat, runways, the runway rail, events, event pages, guest lists, fashion weeks and live looks, and Blocked Accounts; `block_actions_test.dart` re-reads each one and fails while one is left stale, and `block_fan_out_coverage_test.dart` fails on any provider that reads other people's content and is neither in the step, derived from one in it, nor named as holding only the viewer's own things. On web it is the feed and its tabs, the Explore grid, Explore's Runways rail, Explore's Designers results, the feed's Suggested Designers, the story tray, Reels, post and Reel comments, profiles, notifications, the inbox, the people list, live and events (`block-lists.test.ts` and the controller tests). A blocked reposter's "Reposted by" row leaves with them while the post stays, as the server attributes reposts only to accounts the viewer may see. A screen that is the blocked person's (their profile, chat, story, live room, event or post) closes, with the "You blocked @x" toast, which the web shows from one app-wide host so it survives the page leaving. Report then Block ends the same way as a direct Block.

The blocker sees everyone they blocked in **Settings, Privacy and Consent, Blocked Accounts** (`GET /blocks`, newest first) and unblocks there (`DELETE /blocks/{account}`); an unblock restores reads at once and restores no follow. Block is reachable from a profile's more menu, a chat's menu, Group Info, and the Sent state of every report on something with an account behind it (post, Reel, story, comment, live stream, live comment, event, message).

**Minors** (D72; an account of 13 to 17, or one with no `age_band` yet, is held to these rules; the band comes from the Age and Parent Consent screen and parent consent is not re-asked per feature):

| Feature | Rule for a `13_17` or unknown-age account |
| --- | --- |
| Ads | never served; cannot run a campaign |
| Stories | audience is followers only; `everyone` is refused |
| Messages | a message from an account they do not follow reaches Requests only if the sender is also 13 to 17, otherwise `messaging_unavailable`; no group add by an account they do not follow; Requests show no links or images until accepted |
| Live | may watch; cannot host |
| Designer role and payouts | cannot become a designer (`POST /designer-profile`) or add or change a payout account (bank account, Stripe Connect onboarding and dashboard): `403 forbidden`, `details.reason: age_band`; the customer, model and creator roles stay open (owner ruling of 14 Dec) |
| Events and stories | no location on anything they create (`venue` is refused) |
| Discovery | not in suggested designers; found by name in message search only by an account that answered 13 to 17; an account that answered 18 or older, one that has not answered, and a signed-out visitor find them (their account, looks, Reels and events) in designer search, Explore, For You, Reels, event lists and fashion week pages, reposts, tags, the look card on someone else's story and other people's follower and following lists only when they follow them or share an order with them (`repository.discoverableFor`, `minor_discovery_test.go`); a link to their profile, post or event still opens and can be reported, an owner's own lists stay whole, and an account that answered 13 to 17 sees what it saw before |
| Reels | may watch and react; creating a Reel needs a designer profile (D65) |
| Reporting | `minor_safety` reports sort first (1 hour) |

The age band is read once per request by one middleware (FX-9), so no handler decides it. An account that has not answered the age step yet is held to these rules
(no ads, followers-only stories and restricted messaging): the safe side.

The age question belongs to the account, not the device: the phone reads the signed-in account's answer (`GET /me`) at every sign-in and asks any account that has not answered, so a second account on the same phone is asked and one that answered never is (`age_per_account_test.dart`); a read that fails does not hold the account on the question. The web asks the same way, from `GET /me` (`DashboardShell`). An account that answered 13 to 17 cannot raise itself to 18 or older (`409 age_band_locked`).

**Parent consent** (7 Dec 2026): answering 13 to 17 emails the parent or guardian the address the person gives (never their own) a signed link to a page that names Apparule and Cuesoft, says who asked and what approving allows, and has Approve and Decline; the email greets the parent by the name the child gave and carries nothing else the child typed (no child name or username), so it cannot carry someone else's words. The link lives 7 days, gets one reminder after 3 (a reminder that fails is tried again next hour), decides once, and is replaced by a newer link only once that newer email is accepted, so a failed email never kills a working link; a newer link counts only if no parent answered an earlier one while its email went out (the account's state is locked and read again), so an answer is never overturned by a send, and of two links sent at once the one whose email is accepted last works; the child's own session cannot open it. The parent who approved can withdraw it from the same link at any time: the account is held again as declined, and the child is told. An account sends at most 5 links a day and at most 3 to any one address; another account's links never count against it, so a stranger cannot use up the links a child sends their own parent. Until a parent approves, the account is held, as the age step says ("A parent or guardian must agree before you can use Apparule."): the app and the web show only its Parent Approval screen (state, a new link, Help, Log Out, Delete Account), every other route answers `403 parent_consent_pending` (the open routes are listed in `api/common/internal/router/parent_consent.go`, locked by a test; the notifications are open and list only the three parent approval notices for it), and nothing of the account is shown to anyone (`account.parent_held`, checked beside every suspended filter). The hold fails closed on the phone: until a cold start has read the approval, the splash stays, and offline any account this device has not read as needing no approval is held. After a decline the teen can ask again only the parent who declined, and that email says they are asked again; another address needs support. The approved, declined and expired notices show in the app's activity list and on the Parent Approval screen on the phone and the web, held or not; a new one reads the approval again, so Settings and the hold follow the answer. The token never reaches a log: the link is `/parent-consent#<token>` (a browser never sends the fragment, so neither the web host's nor the load balancer's log holds it) and the page posts it in a body; no route carries a token or code in its path. The address of a replaced or expired link is forgotten after 30 days; the declining and approving addresses stay. Every rule in the table above applies once approved.

**Terms and privacy consent** (C116, 8 Dec 2026): the sign-in line ("By continuing you agree to our Terms and Privacy Policy") is consent, with no consent sheet. The web records `tos` and `privacy` (version `1`, the phone's) at sign-in, only the documents an account is missing and never before the account has answered the age step, never blocking sign-in; a write that fails is made again at the next sign-in or when `POST /me/sessions` answers `403 consent_required`, and the refused call is then sent once more. The phone records both documents at its first `403 consent_required`, whatever is already recorded. Neither client can record consent while a 13 to 17 account is held: `POST /consent` is not open to a held account.

## 4. Direct message abuse

| Control | Rule |
| --- | --- |
| Requests folder | a first message to someone who does not follow the sender goes to the recipient's Requests: no push, no link and no image rendered until accepted, one message until it is accepted (`409 request_pending` after), a visible "Keep payments in Apparule" safety tip (orders are protected only inside the app) |
| Decline | hides it and mutes that sender for 30 days; Delete and Block are on the same card |
| Rate limits | 20 new conversations a day and 10 an hour to accounts that do not follow the sender; 30 messages a minute (api.md §3) |
| Fan-out | one sender sending the same message to more than 10 non-followers in an hour is throttled (`429 rate_limited`); more than 25 different non-followers reached or tried in an hour (a throttled attempt counts: `fanout_attempt`, written outside the send's transaction) puts the account in the review queue, one open system report (reason `other`) with `restrict_messaging` available |
| Images | one image per message through the `attachment` gate kind (safety only); an unsafe image is refused `422 refused_unsafe` and nothing is stored |
| Unsend | the sender may delete for everyone (a tombstone); a reported message is already in the evidence hold |
| Groups | 2 to 32 members; the owner adds and removes; anyone may leave; a report on the conversation sends the same evidence |
| One code for every refusal | blocked, the minors rule, a restriction: all `409 messaging_unavailable`; a block is never revealed |
| Not encrypted end to end | messages are encrypted in transit and at rest, so a report can carry them (D71); never in logs (engineering.md §5) |

## 5. Live

A live stream cannot be gated before it airs, so it is gated while it airs and fails closed (D73):

1. Only a designer of 18 and over with no open strike and no live suspension may host (D85).
2. `api/media` takes a frame every 10 seconds from the output to `api/moderation`; a frame refused unsafe cuts the stream at once (then the record changes), a gate that cannot answer for 60 seconds cuts it too, and staff can cut from the queue. The cut files a staff report (system source, reason `other`) that holds the stream's last three scored frames with the recording; a viewer's report on a live stream holds the same frames (`api/media` keeps them as `live/<stream>/frames/<n>.jpg`, `api/common` copies them to the evidence hold, and the queue row's `preview.frames` shows them).
3. A cut records a strike, suspends hosting for 7 days, and a second within 90 days sends the account to staff review (D85); the recording is deleted unless a report holds it.
4. Viewers can report the stream or a chat message; five distinct reporters hide a chat message pending review. The host has slow mode (0 to 30 seconds, default 3), pin, and remove-and-block on a viewer; chat has a text filter for slurs and links to off-platform payment.
5. A blocked account cannot join or comment; a minor may watch and comment but cannot host.

## 6. Ads

The ad pipeline is in flows/ads.md §4. Trust and safety adds: a report on an ad is a `misleading_ad` or any reason and goes to the same queue (subject `ad`); five distinct reporters pause it
pending review; `pause_ad` stops delivery at once and the advertiser is told why; a refused creative cannot be resubmitted unchanged; repeated `misleading` rejections (3 in 90 days) put the
advertiser's campaigns on manual review first; ads are never served to minors, and the Sponsored label cannot be hidden.

## 7. Error codes added

`messaging_unavailable`, `request_pending`, `conversation_full`, `forbidden` with `details.reason` (`age_band`, `designer_required`, `strike`), `story_expired`, `live_ended`
(api.md §2.5); the upload codes (`refused_*`, `video_too_long`) are unchanged (flows/upload-gate.md).

## 8. Acceptance

- [x] a blocked account gets the same `messaging_unavailable` as a restricted one, in every endpoint of the messaging group (`TestBlocksEndConversationsWithOneCode`: send, react, start, attachment, group)
- [x] no staff endpoint reads a message outside an evidence hold (`TestNoStaffRouteReadsChatOutsideTheEvidenceHold`; the queue preview reads the hold: `TestReportsHoldTheirEvidenceForThirtyDaysAndOnlyThere`)
- [x] a reported story's media is readable by staff after its purge, and gone after 30 days (`TestAReportedStoryOutlivesItsPurgeInTheHoldAndGoesAfterThirtyDays`)
- [x] a `13_17` or unknown-age account never receives an ad, `everyone` stories, or a request from an adult (ads: `TestAdsServeToWhomD77And72Allow`; `everyone` stories: `TestStoryRulesOverHTTP`; adult requests: `TestMinorsRules`)
- [x] an account that answered 18 or older finds no `13_17` or unknown-age account it does not follow or share an order with on any discovery surface (`TestAnAdultDoesNotDiscoverATeenItHasNoTieTo`)
- [x] every account that has not answered the age question is asked it at sign-in, whatever the device answered before (`web/src/components/dashboard/DashboardShell.test.tsx`; the phone: `mobile/flutter/test/src/routing/age_per_account_test.dart`)
- [x] an unsafe live frame stops the channel before the next frame is scored (`api/media/tests/test_live_frames.py`: the channel is stopped, then `live.state: cut` is published, before the next frame is taken; a gate silent for 60 s cuts it too; the gate's `live_frame` kind: `api/moderation/tests/test_gate.py`; the live provider runs it: `live_sample` (every minute, while a stream is open) has api/common call the provider's `POST /internal/live/sweep`, which asks api/media for a 75 s window per connected stream, so nothing depends on an instance staying warm; a window that judged no frame counts toward the 60 s silence cut: `moderation_unreachable` (our outage: the stream stops, staff review it, the host takes no strike or pause, but only for a host's first two such cuts in 24 h) when the gate or media failed on any frame of the stretch, `frame_unreadable` (the host's picture could not be read: a normal cut with a strike and a 7-day pause) when every frame was a failed grab, and a cut whose channel will not close is kept pending and retried until it does: `api/common/internal/liveprovider/sampler_test.go`)
- [x] a fan-out of 11 non-followers in an hour throttles, of 26 reaches the queue (`TestAFanOutOf26NonFollowersReachesTheStaffQueue`; the throttle at 11 is `TestRateLimitsAnswerWithRetryAfter`'s same-text case)
- [x] every new report subject appears in the queue with its evidence (`TestEveryReportedSubjectAppearsInTheQueueWithItsEvidence`; a live stream's last three scored frames: `TestALiveReportCarriesTheLastThreeScoredFramesToTheQueue`, and after an unsafe-frame cut `TestAnUnsafeFrameCutFilesAReportWithItsFramesInTheQueue`)
