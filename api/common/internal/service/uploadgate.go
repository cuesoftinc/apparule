package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// maxHold bounds how long held copies may stay, whatever the event says.
const maxHold = 14 * 24 * time.Hour

const appealFiled = "Thanks. Our team will take a look."

// OnModerationDecided records the upload gate's decision for audit, and the
// appeal when the gate was unsure (moderation.decided). A decision about an
// upload this service never ticketed is dropped.
func (s *Services) OnModerationDecided(ctx context.Context, raw json.RawMessage) error {
	var msg struct {
		DecisionID string `json:"decision_id"`
		TicketID   string `json:"ticket_id"`
		AccountID  string `json:"account_id"`
		Target     struct {
			Kind string `json:"kind"`
			ID   string `json:"id"`
		} `json:"target"`
		GateKind      string          `json:"gate_kind"`
		Outcome       string          `json:"outcome"`
		Reason        *string         `json:"reason"`
		Message       *string         `json:"message"`
		Checks        []string        `json:"checks"`
		ModelVersion  string          `json:"model_version"`
		PolicyVersion string          `json:"policy_version"`
		Index         *int            `json:"index"`
		Items         json.RawMessage `json:"items"`
		Appeal        *struct {
			TokenSHA256 string     `json:"token_sha256"`
			Images      []imageRef `json:"images"`
			ExpiresAt   time.Time  `json:"expires_at"`
		} `json:"appeal"`
		DecidedAt time.Time `json:"decided_at"`
	}
	if err := jsonUnmarshal(raw, &msg); err != nil {
		return err
	}
	d := repository.NewDecision{
		Decision: repository.Decision{ID: msg.DecisionID, AccountID: msg.AccountID, TicketID: msg.TicketID, TargetKind: msg.Target.Kind,
			TargetID: msg.Target.ID, GateKind: msg.GateKind, Outcome: msg.Outcome, Reason: msg.Reason, Message: msg.Message,
			Index: msg.Index, DecidedAt: msg.DecidedAt},
		Checks: msg.Checks, ModelVersion: msg.ModelVersion, PolicyVersion: msg.PolicyVersion, Items: msg.Items,
	}
	if msg.Outcome == "refused_unsure" {
		if msg.Appeal == nil || len(msg.Appeal.Images) == 0 {
			slog.Warn("decision dropped", "step", "moderation", "reason", "no_appeal", "decision", msg.DecisionID)
			return nil
		}
		for _, img := range msg.Appeal.Images {
			if img.Object.Bucket != s.Store.Bucket() || !strings.HasPrefix(img.Object.Key, storage.ReviewPrefix(s.Store)) {
				slog.Warn("decision dropped", "step", "moderation", "reason", "foreign_key", "decision", msg.DecisionID)
				return nil
			}
			d.AppealImages = append(d.AppealImages, repository.HeldImage{Key: img.Object.Key, Width: img.Width, Height: img.Height, Size: img.Object.Size})
		}
		d.TokenSHA256 = msg.Appeal.TokenSHA256
		expires := msg.Appeal.ExpiresAt
		if limit := s.Now().Add(maxHold); expires.After(limit) {
			expires = limit
		}
		d.AppealExpires = &expires
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		ok, err := repository.TicketMatches(ctx, tx, msg.TicketID, msg.AccountID, msg.Target.Kind, msg.Target.ID)
		if err != nil {
			return err
		}
		if !ok {
			slog.Warn("decision dropped", "step", "moderation", "reason", "unknown_ticket", "decision", msg.DecisionID)
			return nil
		}
		_, err = repository.InsertDecision(ctx, tx, d)
		return err
	})
}

func errAppealNotFound() *Error {
	return newErr(http.StatusNotFound, "appeal_not_found", "We couldn't find that upload. Try again in a moment.")
}

// AskForReview sends a photo the gate was unsure about to the trust and safety
// queue (POST /media/appeals). Only the person holding the token the refusal
// returned can ask, once; the upload then waits in review.
func (s *Services) AskForReview(ctx context.Context, p *Principal, token string) (*model.Appeal, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	token = strings.TrimSpace(token)
	if token == "" || len(token) > 128 {
		return nil, invalid("appeal_token is required")
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "appeal", Max: int64(s.Config.Limits.AppealsPerHour), Window: time.Hour}); err != nil {
		return nil, err
	}
	sum := sha256.Sum256([]byte(token))
	var out *model.Appeal
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		d, err := repository.DecisionByToken(ctx, tx, hex.EncodeToString(sum[:]))
		if errors.Is(err, repository.ErrNotFound) || (err == nil && d.AccountID != p.AccountID) {
			return errAppealNotFound()
		}
		if err != nil {
			return err
		}
		switch {
		case d.AppealStatus == nil:
			return errAppealNotFound()
		case *d.AppealStatus == "in_review":
			out = &model.Appeal{BatchID: d.TargetID, Status: "in_review", Message: appealFiled}
			return nil
		case *d.AppealStatus != "available":
			return conflict("appeal_closed", "That upload was already looked at.")
		case d.AppealExpires == nil || !d.AppealExpires.After(s.Now()):
			return newErr(http.StatusGone, "appeal_expired", "It's too late to ask for a review. Try another photo.")
		}
		unavailable := conflict("appeal_unavailable", "This upload was replaced. Try again with a new photo.")
		status, _, err := repository.LockBatchForAppeal(ctx, tx, d.TargetID)
		if errors.Is(err, repository.ErrNotFound) || (err == nil && status != "awaiting_upload") {
			return unavailable
		}
		if err != nil {
			return err
		}
		// The ticket is spent: nothing more can be uploaded to this batch.
		if _, err := repository.UseTicket(ctx, tx, d.TicketID); errors.Is(err, repository.ErrNotFound) {
			return unavailable
		} else if err != nil {
			return err
		}
		who, err := repository.LoadAccountNotify(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		held := d.AppealImages[0].Key
		if d.Index != nil && *d.Index < len(d.AppealImages) {
			held = d.AppealImages[*d.Index].Key
		}
		preview := model.ReportPreview{
			Text:           fmt.Sprintf("Photos the upload gate could not place (%s), held for review", d.GateKind),
			ThumbKey:       &held,
			AuthorUsername: &who.Username,
		}
		rep, err := repository.InsertReport(ctx, tx, p.AccountID, "upload", d.ID, "appeal", nil, preview)
		if err != nil {
			return err
		}
		if err := repository.FileAppeal(ctx, tx, d.ID, rep.ID, d.TargetID); err != nil {
			return err
		}
		out = &model.Appeal{BatchID: d.TargetID, Status: "in_review", Message: appealFiled}
		return nil
	})
	return out, err
}

// batchModeration is what a polled batch says about its last refusal.
func (s *Services) batchModeration(d *repository.Decision, batchStatus string) *model.BatchModeration {
	if d == nil || d.Outcome == "allowed" {
		return nil
	}
	can := d.AppealStatus != nil && *d.AppealStatus == "available" && batchStatus == "awaiting_upload" &&
		d.AppealExpires != nil && d.AppealExpires.After(s.Now())
	return &model.BatchModeration{Outcome: d.Outcome, Message: d.Message, Appeal: d.AppealStatus, CanAppeal: can}
}

// openAppeal reads the report of a held upload and its decision under lock,
// and refuses one that staff already answered.
func openAppeal(ctx context.Context, tx pgx.Tx, reportID string) (*repository.Decision, error) {
	r, err := repository.GetReport(ctx, tx, reportID)
	if err != nil {
		return nil, err
	}
	d, err := repository.DecisionByReport(ctx, tx, reportID)
	if err != nil {
		return nil, err
	}
	if r.Status != "open" || d.AppealStatus == nil || *d.AppealStatus != "in_review" {
		return nil, conflict("already_actioned", "That appeal was already answered")
	}
	return d, nil
}

// actOnUpload answers an appeal: approve_upload releases the held photos into
// the batch, dismiss refuses them, suspend_account refuses them and suspends
// the account. The held copies are deleted either way.
func (s *Services) actOnUpload(ctx context.Context, p *Principal, reportID, action string) (*model.Report, error) {
	if action == "hide_post" {
		return nil, invalid("action must be approve_upload, suspend_account or dismiss for an upload")
	}
	var d *repository.Decision
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		d, err = openAppeal(ctx, tx, reportID)
		return err
	}); err != nil {
		return nil, err
	}
	if err := refuseOwnCase(p, d.AccountID); err != nil {
		return nil, err
	}
	// The copies hold no connection and no row lock; the second transaction
	// re-checks the appeal before it fills the batch.
	var dsts []string
	var media []repository.MediaRow
	if action == "approve_upload" {
		for i, h := range d.AppealImages {
			dst := fmt.Sprintf("%s%s/%s/%s/%d.jpg", storage.TmpPrefix(s.Store), d.TargetKind, d.TargetID, d.TicketID, i)
			if err := s.Store.Copy(ctx, h.Key, dst); err != nil {
				s.dropUnreferenced(ctx, dsts...)
				if errors.Is(err, storage.ErrMissing) {
					return nil, newErr(http.StatusGone, "appeal_expired", "The held photos are gone; dismiss this appeal")
				}
				return nil, err
			}
			dsts = append(dsts, dst)
			media = append(media, repository.MediaRow{AccountID: d.AccountID, Kind: d.TargetKind, Key: dst, Width: h.Width, Height: h.Height, Size: h.Size})
		}
	}
	var out *model.Report
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := openAppeal(ctx, tx, reportID); err != nil {
			return err
		}
		switch action {
		case "approve_upload":
			ok, err := repository.FillReviewedBatch(ctx, tx, d.TargetID, media)
			if err != nil {
				return err
			}
			if !ok {
				return conflict("appeal_unavailable", "The upload this appeal was about is gone")
			}
			err = repository.CloseAppeal(ctx, tx, d.ID, d.TargetID, "approved")
			if err != nil {
				return err
			}
		case "suspend_account":
			if err := s.SuspendAccount(ctx, tx, d.AccountID); err != nil {
				return err
			}
			fallthrough
		default:
			if err := repository.CloseAppeal(ctx, tx, d.ID, d.TargetID, "dismissed"); err != nil {
				return err
			}
		}
		if err := repository.ActOnReport(ctx, tx, reportID, action, p.AccountID); err != nil {
			return err
		}
		var err error
		out, err = repository.GetReport(ctx, tx, reportID)
		return err
	})
	if err != nil {
		// An ambiguous commit error may still have saved the batch: only
		// copies no row points at go.
		s.dropUnreferenced(ctx, dsts...)
		return nil, err
	}
	for _, h := range d.AppealImages {
		_ = s.Store.Delete(ctx, h.Key)
	}
	return s.reportOut(ctx, out), nil
}

// checkUploadsNotPaused refuses a new upload while the account's refusals have
// paused its uploads: RefusalsPerHour refusals within an hour pause them for
// RefusalPause (flows/upload-gate.md section 9). It runs when a ticket is asked
// for, so a paused account gets no new ticket; api/uploads keeps one issued
// before the pause away from the gate.
func (s *Services) checkUploadsNotPaused(ctx context.Context, tx pgx.Tx, p *Principal) error {
	limit := s.Config.Limits.RefusalsPerHour
	if limit < 1 {
		return nil
	}
	now := s.Now()
	until, err := repository.RefusalPauseEnd(ctx, tx, p.AccountID, limit, time.Hour, s.Config.Limits.RefusalPause, now)
	if err != nil || until == nil {
		return err
	}
	wait := until.Sub(now)
	return &Error{Status: http.StatusTooManyRequests, Code: "uploads_paused", RetryAfter: wait,
		Message: "Several of your uploads were turned away, so uploads are paused for now. " + tryAgainIn(wait)}
}

// tryAgainIn names when a refused upload can go again, rounded up: minutes
// under two hours, hours past that.
func tryAgainIn(wait time.Duration) string {
	minutes := int((wait + time.Minute - 1) / time.Minute)
	if minutes < 1 {
		minutes = 1
	}
	if minutes < 120 {
		if minutes == 1 {
			return "Try again in 1 minute."
		}
		return fmt.Sprintf("Try again in %d minutes.", minutes)
	}
	return fmt.Sprintf("Try again in %d hours.", (minutes+59)/60)
}
