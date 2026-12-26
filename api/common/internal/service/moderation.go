package service

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"path"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

var reportKinds = map[string]bool{"post": true, "comment": true, "account": true, "story": true, "reel": true, "live": true,
	"event": true, "message": true, "conversation": true, "ad": true, "review": true}

var reportReasons = map[string]bool{"spam": true, "inappropriate": true, "counterfeit": true, "harassment": true, "other": true,
	"minor_safety": true, "scam": true, "impersonation": true, "misleading_ad": true, "intellectual_property": true}

// reportsPerHour bounds one account's reports (owner direction, 12 Dec 2026).
const reportsPerHour = 10

// autoHideReporters distinct reporters hide a story, a live chat message or an
// ad pending review (D81).
const autoHideReporters = 5

// FileReport records a report on anything the reporter can see (SOC-009, A-6,
// D81): a subject they may not see is not_found, and a second report from the
// same account on the same subject adds nothing. The subject's media, or the
// reported message and its neighbours, are held for 30 days before anything
// can purge them (flows/trust-safety.md §2).
func (s *Services) FileReport(ctx context.Context, p *Principal, kind, subjectID, reason string, detail *string) (*model.Report, error) {
	if !reportKinds[kind] || strings.TrimSpace(subjectID) == "" || !reportReasons[reason] {
		return nil, invalid("subject_kind, subject_id and reason are required")
	}
	if reason == "misleading_ad" && kind != "ad" {
		return nil, invalid("misleading_ad is for an ad")
	}
	if detail != nil {
		d := strings.TrimSpace(*detail)
		if len([]rune(d)) > 500 {
			return nil, invalid("detail is at most 500 characters")
		}
		detail = &d
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "reports", Max: reportsPerHour, Window: time.Hour}); err != nil {
		return nil, err
	}
	var target *repository.ReportTarget
	var existing *model.Report
	// A live stream's evidence is the last frames the gate scored; they are listed once, outside any transaction.
	frames := s.liveFrameKeys(ctx, kind, subjectID)
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if target, err = s.reportTarget(ctx, tx, p, kind, subjectID); err != nil {
			return err
		}
		target.MediaKeys = append(slices.Clone(frames), target.MediaKeys...)
		if target.OwnerID != nil && *target.OwnerID == p.AccountID {
			return invalid("You can't report your own content")
		}
		existing, err = repository.OpenReportBy(ctx, tx, p.AccountID, kind, target.SubjectID)
		return err
	}); err != nil {
		return nil, err
	}
	if existing != nil {
		return s.reportOut(ctx, existing), nil
	}
	reportID := uuid.NewString()
	var copies []string
	if len(target.MediaKeys) > 0 {
		// A subject that already has a hold needs no second copy of its media.
		held := false
		if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
			held, err = repository.HasEvidence(ctx, tx, kind, target.SubjectID)
			return err
		}); err != nil {
			return nil, err
		}
		if !held {
			copies = s.copyEvidence(ctx, reportID, target.MediaKeys)
		}
	}
	var out *model.Report
	copiesHeld := false
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		copiesHeld = false
		var err error
		out, err = repository.InsertReportAt(ctx, tx, repository.NewReport{ID: reportID, ReporterID: p.AccountID, Kind: kind,
			SubjectID: target.SubjectID, Reason: reason, Detail: detail, Preview: target.Preview, DueAt: repository.DueAt(reason, s.Now()),
			SubjectAccountID: target.OwnerID})
		if err != nil {
			return err
		}
		// The insert holds the owner's account row, so a purge either waits for
		// this report or has already erased the subject: read the subject again,
		// so a report can't bring back what a deletion erased while it was filed.
		fresh, err := repository.ResolveReportTarget(ctx, tx, p.AccountID, kind, target.SubjectID)
		if err != nil {
			return err
		}
		fresh.MediaKeys = append(slices.Clone(frames), fresh.MediaKeys...)
		if !reflect.DeepEqual(fresh.Preview, target.Preview) {
			if err := repository.SetReportPreview(ctx, tx, reportID, fresh.Preview); err != nil {
				return err
			}
			if out, err = repository.GetReport(ctx, tx, reportID); err != nil {
				return err
			}
		}
		// Copies of media the subject no longer has are not held.
		keep := copies
		if !slices.Equal(fresh.MediaKeys, target.MediaKeys) {
			keep = nil
		}
		if len(keep) > 0 || len(fresh.Messages) > 0 {
			held, err := repository.HasEvidence(ctx, tx, kind, target.SubjectID)
			if err != nil {
				return err
			}
			if !held {
				if err := repository.InsertEvidence(ctx, tx, repository.NewEvidence{ReportID: reportID, Kind: kind, SubjectID: target.SubjectID,
					Keys: keep, Messages: fresh.Messages, Until: s.Now().Add(repository.EvidenceHoldDays * 24 * time.Hour)}); err != nil {
					return err
				}
				copiesHeld = len(keep) > 0
			}
		}
		n, err := repository.DistinctReporters(ctx, tx, kind, target.SubjectID)
		if err != nil {
			return err
		}
		if n >= autoHideReporters {
			return repository.HidePendingReview(ctx, tx, kind, target.SubjectID)
		}
		return nil
	})
	if err != nil || !copiesHeld {
		// A hold that was made by another report in the meantime leaves these copies unreferenced.
		s.dropUnreferenced(ctx, copies...)
	}
	if err != nil {
		return nil, err
	}
	return s.reportOut(ctx, out), nil
}

// reportTarget resolves the subject, mapping an ad's serve id through the ads
// domain when it is not a campaign or creative id.
func (s *Services) reportTarget(ctx context.Context, tx pgx.Tx, p *Principal, kind, subjectID string) (*repository.ReportTarget, error) {
	if kind == "ad" && !repository.IsUUID(subjectID) && s.ServeCampaign != nil {
		campaign, err := s.ServeCampaign(ctx, p.AccountID, subjectID)
		if err != nil || campaign == "" {
			return nil, repository.ErrNotFound
		}
		subjectID = campaign
	}
	return repository.ResolveReportTarget(ctx, tx, p.AccountID, kind, subjectID)
}

// copyEvidence copies the held media under evidence/<report>/ outside any
// transaction; a copy that cannot be made (the story already expired) is left
// out and the report still stands.
func (s *Services) copyEvidence(ctx context.Context, reportID string, keys []string) []string {
	var out []string
	for i, src := range keys {
		dst := storage.EvidencePrefix(s.Store) + reportID + "/" + strconv.Itoa(i) + path.Ext(src)
		if err := s.Store.Copy(ctx, src, dst); err != nil {
			slog.WarnContext(ctx, "evidence copy skipped", "step", "report", "error", err)
			continue
		}
		out = append(out, dst)
	}
	return out
}

func requireStaff(p *Principal) error {
	if !p.IsStaff {
		return newErr(http.StatusForbidden, "forbidden", "Moderation is staff-only")
	}
	return nil
}

// ModerationQueue is pages.md B7a (staff only): open reports by subject, then
// the audit trail. kind narrows it to one subject kind.
func (s *Services) ModerationQueue(ctx context.Context, p *Principal, pg Paging) (any, error) {
	return s.ModerationQueueOf(ctx, p, "", pg)
}

func (s *Services) ModerationQueueOf(ctx context.Context, p *Principal, kind string, pg Paging) (any, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if kind != "" && !reportKinds[kind] && kind != "upload" {
		return nil, invalid("subject_kind is not a report subject")
	}
	var list []model.Report
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		list, err = repository.ModerationQueue(ctx, tx, kind, pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		s.reportOut(ctx, &list[i])
		if list[i].Preview != nil {
			list[i].Preview.ThumbURL = list[i].SubjectPreview.ThumbURL
			for _, k := range list[i].Preview.FrameKeys {
				if u := s.thumb(ctx, &k); u != nil {
					list[i].Preview.Frames = append(list[i].Preview.Frames, *u)
				}
			}
		}
	}
	return page(list, pg), err
}

// ActOnReport is ActOnReportDays without days.
func (s *Services) ActOnReport(ctx context.Context, p *Principal, id, action string) (*model.Report, error) {
	return s.ActOnReportDays(ctx, p, id, action, 0)
}

// staffActions says which subjects each action applies to; live_comment is a
// live report whose subject is a chat message. A conversation report (a chat or
// a group) names the account it acts on, and the held messages it removes.
var staffActions = map[string][]string{
	"hide_post":          {"post", "reel", "comment", "live_comment"},
	"hide_story":         {"story"},
	"hide_event":         {"event"},
	"hide_review":        {"review"},
	"cut_live":           {"live"},
	"pause_ad":           {"ad"},
	"remove_message":     {"message", "conversation"},
	"remove_member":      {"conversation"},
	"restrict_messaging": {"message", "conversation", "account", "comment", "story", "post", "reel", "live", "live_comment"},
	"suspend_account":    {"post", "reel", "comment", "account", "story", "live", "live_comment", "event", "message", "conversation", "ad", "review"},
	"dismiss":            {"post", "reel", "comment", "account", "story", "live", "live_comment", "event", "message", "conversation", "ad", "review"},
}

// maxRemovedMessages bounds one removal: a conversation report holds its last 20 lines.
const maxRemovedMessages = 20

// StaffAction is one staff decision on a report: the action, the days of a
// restrict_messaging, and for a conversation report the account it acts on
// (an id or a username of a member) and the held messages remove_message takes.
type StaffAction struct {
	Action     string
	Days       int
	Account    string
	MessageIDs []string
}

// staffAfter is what an action leaves for after the commit: stored objects to
// delete and the members to ping.
type staffAfter struct {
	keys []string
	ping pingList
}

func effectiveKind(kind, subjectID string) string {
	if kind == "live" && strings.HasPrefix(subjectID, "live_comment:") {
		return "live_comment"
	}
	return kind
}

// ActOnReportDays is ActOnReportWith for an action that names no member or message.
func (s *Services) ActOnReportDays(ctx context.Context, p *Principal, id, action string, days int) (*model.Report, error) {
	return s.ActOnReportWith(ctx, p, id, StaffAction{Action: action, Days: days})
}

// ActOnReportWith applies a staff action to a report and answers every other
// open report on the same subject the same way. Each stores who did it and when
// (A-6, D86); a dismissal also drops the evidence hold.
func (s *Services) ActOnReportWith(ctx context.Context, p *Principal, id string, a StaffAction) (*model.Report, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	action, days := a.Action, a.Days
	if action != "approve_upload" {
		if _, ok := staffActions[action]; !ok {
			return nil, invalid("action is not one staff can take")
		}
	}
	var kind string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		r, err := repository.GetReport(ctx, tx, id)
		if err == nil {
			kind = r.SubjectKind
		}
		return err
	}); err != nil {
		return nil, err
	}
	if kind == "upload" {
		return s.actOnUpload(ctx, p, id, action)
	}
	if action == "approve_upload" {
		return nil, invalid("approve_upload only applies to an upload held for review")
	}
	if action == "restrict_messaging" && days != 7 && days != 30 {
		return nil, invalid("restrict_messaging takes days of 7 or 30")
	}
	if action != "restrict_messaging" {
		days = 0
	}
	account := strings.TrimSpace(a.Account)
	if account != "" && (kind != "conversation" || action == "dismiss" || action == "remove_message") {
		return nil, invalid("account names a member of a reported conversation for restrict_messaging, suspend_account or remove_member")
	}
	var messageIDs []string
	if len(a.MessageIDs) > 0 {
		if kind != "conversation" || action != "remove_message" {
			return nil, invalid("message_ids are the held messages remove_message takes on a conversation report")
		}
		if len(a.MessageIDs) > maxRemovedMessages {
			return nil, invalid("remove_message takes at most 20 messages")
		}
		seen := map[string]bool{}
		for _, m := range a.MessageIDs {
			m = strings.ToLower(strings.TrimSpace(m))
			if !validID(m) {
				return nil, invalid("message_ids must be message ids")
			}
			if !seen[m] {
				seen[m] = true
				messageIDs = append(messageIDs, m)
			}
		}
	}
	if kind == "conversation" {
		switch action {
		case "remove_message":
			if len(messageIDs) == 0 {
				return nil, invalid("remove_message on a conversation report names the held messages in message_ids")
			}
		case "restrict_messaging", "suspend_account", "remove_member":
			if account == "" {
				return nil, invalid("a conversation report names the member to act on in account")
			}
		}
	}
	var out *model.Report
	var dropped []string
	var after staffAfter
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		after = staffAfter{}
		r, err := repository.GetReport(ctx, tx, id)
		if err != nil {
			return err
		}
		if r.Status != "open" {
			return conflict("already_actioned", "This report was already answered")
		}
		eff := effectiveKind(r.SubjectKind, r.SubjectID)
		if !contains(staffActions[action], eff) {
			return invalid("that action does not apply to a " + eff + " report")
		}
		parties, err := repository.ReportCaseParties(ctx, tx, r.SubjectKind, r.SubjectID)
		if err != nil {
			return err
		}
		if eff == "conversation" && account != "" {
			// The member a conversation decision acts on is a party too; a name that is no member fails below.
			if member, err := repository.ConversationMemberID(ctx, tx, r.SubjectID, account); err == nil {
				parties = append(parties, member)
			} else if !errors.Is(err, repository.ErrNotFound) {
				return err
			}
		}
		if err := refuseOwnCase(p, parties...); err != nil {
			return err
		}
		// Read before the rows close: every person whose report this answers.
		// A block signal answers no one's report, and dismissing another report
		// leaves a child safety report open.
		var reporters []string
		if r.Reason != "blocked" {
			keep := action == "dismiss" && r.Reason != "minor_safety"
			if reporters, err = repository.OpenReporters(ctx, tx, r.SubjectKind, r.SubjectID, keep); err != nil {
				return err
			}
		}
		if err := s.applyStaffAction(ctx, tx, r, eff, StaffAction{Action: action, Days: days, Account: account, MessageIDs: messageIDs}, &after); err != nil {
			return err
		}
		if err := repository.ActOnReportDays(ctx, tx, id, action, days, p.AccountID); err != nil {
			return err
		}
		if err := repository.CloseSiblingReports(ctx, tx, r.SubjectKind, r.SubjectID, id, action, days, p.AccountID); err != nil {
			return err
		}
		if err := tellReporters(ctx, tx, reporters, eff, action, id); err != nil {
			return err
		}
		if action == "dismiss" {
			if dropped, err = repository.DeleteEvidence(ctx, tx, r.SubjectKind, r.SubjectID); err != nil {
				return err
			}
		}
		// A closed report about an erased account keeps its preview only while evidence is held, and never past 30 days.
		if _, err := repository.ScrubErasedReports(ctx, tx); err != nil {
			return err
		}
		out, err = repository.GetReport(ctx, tx, id)
		return err
	})
	if err != nil {
		return nil, err
	}
	for _, k := range append(dropped, after.keys...) {
		_ = s.Store.Delete(ctx, k)
	}
	after.ping.send(ctx, s)
	return s.reportOut(ctx, out), nil
}

// reportNouns name a report subject the way the Report Sheet does.
var reportNouns = map[string]string{"post": "post", "comment": "comment", "reel": "reel", "story": "story", "account": "profile",
	"message": "message", "live": "live", "live_comment": "comment", "event": "event", "conversation": "conversation", "ad": "ad", "review": "review"}

// reportDecisionText is what a reporter is told once staff decide, as Report
// Sent promised ("We will review this ... and let you know what we decide").
// It names the decision, never the action taken on the other account.
func reportDecisionText(eff, action string) func(string) string {
	noun := reportNouns[eff]
	if noun == "" {
		noun = "content"
	}
	key := "n.report_actioned"
	if action == "dismiss" {
		key = "n.report_dismissed"
	}
	return func(lang string) string { return i18n.T(lang, key, "noun", i18n.T(lang, "noun."+noun)) }
}

// tellReporters sends each reporter one report_update notification; the
// reported account is never named to them and never learns who reported.
func tellReporters(ctx context.Context, tx pgx.Tx, reporters []string, eff, action, reportID string) error {
	text := reportDecisionText(eff, action)
	for _, to := range reporters {
		if err := notify(ctx, tx, note{To: to, Kind: "report_update", PayloadRef: reportID, RefKind: "report", Msg: text}); err != nil {
			return err
		}
	}
	return nil
}

func contains(list []string, v string) bool {
	for _, x := range list {
		if x == v {
			return true
		}
	}
	return false
}

func (s *Services) applyStaffAction(ctx context.Context, tx pgx.Tx, r *model.Report, eff string, a StaffAction, after *staffAfter) error {
	action, days := a.Action, a.Days
	switch action {
	case "dismiss":
		return nil
	case "remove_message":
		if eff == "message" {
			return s.removeMessages(ctx, tx, "", []string{r.SubjectID}, after)
		}
		held, err := repository.HeldMessageIDs(ctx, tx, r.SubjectKind, r.SubjectID)
		if err != nil {
			return err
		}
		for _, m := range a.MessageIDs {
			if !held[m] {
				return invalid("message_ids names a message this report does not hold")
			}
		}
		return s.removeMessages(ctx, tx, r.SubjectID, a.MessageIDs, after)
	case "remove_member":
		return s.removeGroupMember(ctx, tx, r.SubjectID, a.Account, after)
	case "hide_post":
		if eff == "comment" {
			return repository.HideComment(ctx, tx, r.SubjectID)
		}
		if eff == "live_comment" {
			return repository.HideLiveComment(ctx, tx, strings.TrimPrefix(r.SubjectID, "live_comment:"))
		}
		return repository.HidePost(ctx, tx, r.SubjectID)
	case "hide_story":
		return repository.HideStory(ctx, tx, r.SubjectID)
	case "hide_event":
		return repository.HideEvent(ctx, tx, r.SubjectID)
	case "hide_review":
		return repository.HideReview(ctx, tx, r.SubjectID)
	case "cut_live":
		return s.CutLiveStream(ctx, tx, r.SubjectID, r.Reason)
	case "pause_ad":
		return repository.PauseAd(ctx, tx, r.SubjectID, "staff")
	}
	owner, err := repository.SubjectOwner(ctx, tx, eff, r.SubjectID)
	if err != nil {
		return err
	}
	if eff == "conversation" {
		if owner, err = s.reportedMember(ctx, tx, r.SubjectID, a.Account); err != nil {
			return err
		}
	}
	if owner == "" {
		return invalid("this report names no account to act on")
	}
	if action == "restrict_messaging" {
		return repository.RestrictMessaging(ctx, tx, owner, days)
	}
	return s.SuspendAccount(ctx, tx, owner)
}

// CutLiveStream ends an open stream for safety (D85, flows/trust-safety.md §5):
// it records the host's strike, suspends hosting for 7 days and asks the media
// service to end the channel; a second cut within 90 days also puts the host
// in the staff queue. The live-events cut route calls this too.
func (s *Services) CutLiveStream(ctx context.Context, tx pgx.Tx, streamID, reason string) error {
	hostID, cut, err := repository.CutLive(ctx, tx, streamID, reason)
	if err != nil {
		return err
	}
	if !cut {
		return conflict("live_not_open", "This stream is no longer live")
	}
	if err := repository.Enqueue(ctx, tx, kafka.EventLiveRequested, streamID, map[string]any{"stream_id": streamID, "action": "end", "reason": "staff"}); err != nil {
		return err
	}
	strikes, err := repository.RecordStrike(ctx, tx, hostID, "live_cut", reason, streamID, 7*24*time.Hour)
	if err != nil {
		return err
	}
	if err := s.endHostStreams(ctx, tx, hostID); err != nil {
		return err
	}
	if strikes >= 2 {
		detail := "Second live cut within 90 days"
		_, err = repository.InsertReportAt(ctx, tx, repository.NewReport{Kind: "account", SubjectID: hostID, Reason: "other", Detail: &detail,
			Preview: model.ReportPreview{Text: detail}, DueAt: repository.DueAt("other", s.Now())})
	}
	return err
}

// ExploreFilter parses explore's query (api.md §5).
func ExploreFilter(q, tags, band, turnaround, near string) repository.ExploreFilter {
	f := repository.ExploreFilter{Q: strings.TrimSpace(q)}
	for _, t := range strings.Split(tags, ",") {
		if t = strings.ToLower(strings.TrimSpace(t)); t != "" {
			f.Tags = append(f.Tags, t)
		}
	}
	if band == "budget" || band == "mid" || band == "premium" {
		f.PriceBand = band
	}
	if n := atoiPositive(turnaround); n > 0 {
		f.MaxTurnaroundDays = n
	}
	f.NearMe = near == "1" || near == "true"
	return f
}

func atoiPositive(s string) int {
	n := 0
	for _, r := range s {
		if r < '0' || r > '9' {
			return 0
		}
		n = n*10 + int(r-'0')
		if n > 100_000 {
			return 0
		}
	}
	return n
}
