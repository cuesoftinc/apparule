package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/ticket"
)

// CaptureRetention is how long saved capture images are kept (flows/vault.md §1).
const CaptureRetention = 30 * 24 * time.Hour

var poses = []string{"front", "side"}

// view turns a stored session into its wire shape, with QC copy.
func view(s *repository.SessionRow) model.Session {
	out := s.Session
	if len(out.PipelineMeta) == 0 {
		out.PipelineMeta = json.RawMessage(`{}`)
	}
	out.Measurements = readMeasurements(s)
	out.WeightMissing = weightMissing(s)
	if s.Status == "failed_qc" && s.QCCode != nil && s.QCPose != nil {
		copyText := qcCopy(*s.QCCode, *s.QCPose)
		out.QC = &model.QCFailure{Code: *s.QCCode, Pose: *s.QCPose, Message: copyText, Guidance: copyText}
	}
	return out
}

// Sessions lists the vault (data-model.md §6.1: the self customer's sessions).
func (s *Services) Sessions(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.Session
	var rows []*repository.SessionRow
	// One round trip: the page of sessions with their measurements and poses, under the caller's row-level security.
	err := s.DB.AccountPipeline(ctx, p.AccountID, func(pl *repository.Pipeline) error {
		return pl.Send(ctx, func(b *pgx.Batch) {
			repository.QueueListSessions(b, &rows, p.SelfCustomerID, pg.Offset, pg.Limit+1)
		})
	})
	for _, r := range rows {
		list = append(list, view(r))
	}
	return page(list, pg), err
}

func (s *Services) Session(ctx context.Context, p *Principal, id string) (*model.Session, error) {
	var out model.Session
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetSession(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := s.holdClientRead(ctx, tx, p, row.CustomerID); err != nil {
			return err
		}
		out = view(row)
		return nil
	})
	return &out, err
}

type ManualInput struct {
	Name    string  `json:"name"`
	ValueCM float64 `json:"value_cm"`
	// ToFloor says a trouser, skirt or gown length was taken to the floor, as the form asks.
	ToFloor bool `json:"to_floor"`
}

// floorLengths are the lengths the form asks for, and the corrected photo formulas read, to the floor; the first formulas stopped at the ankle.
var floorLengths = []string{"trouser_length", "skirt_length", "gown_length"}

func (s *Services) requireConsent(ctx context.Context, tx pgx.Tx, p *Principal) error {
	ok, err := repository.HasConsent(ctx, tx, p.AccountID)
	if err != nil {
		return err
	}
	if !ok {
		return newErr(http.StatusForbidden, "consent_required", "Accept the terms and privacy policy first")
	}
	return nil
}

func validMeasurements(ms []ManualInput) error {
	if len(ms) == 0 {
		return invalid("At least one measurement is required")
	}
	for _, m := range ms {
		if !nameRe.MatchString(m.Name) {
			return invalid("Measurement names are snake_case")
		}
		// flows/vault.md §2: 10-200 cm; the advisory ranges are client-side.
		if m.ValueCM < 10 || m.ValueCM > 200 || math.IsNaN(m.ValueCM) {
			return invalid("Values must be 10-200 cm")
		}
		if m.ToFloor && !slices.Contains(floorLengths, m.Name) {
			return invalid("Only trouser, skirt and gown lengths are taken to the floor")
		}
	}
	return nil
}

// CreateManualSession stores tape values (MI-13): complete at once. The
// height (100-230 cm) and the weight (25-300 kg) are optional and stored on
// the session; a session with a height also builds the 3D body (R130).
func (s *Services) CreateManualSession(ctx context.Context, p *Principal, ms []ManualInput, heightCM, weightKG *float64, key string) (*model.Session, error) {
	return s.createManual(ctx, p, p.SelfCustomerID, ms, heightCM, weightKG, key)
}

// ownFloor refuses the floor mark on a client's length: the form asks only a person measuring themselves to go to the floor, and nobody
// knows how a tailor took it.
func ownFloor(p *Principal, customerID string, ms []ManualInput) error {
	if customerID != p.SelfCustomerID && slices.ContainsFunc(ms, func(m ManualInput) bool { return m.ToFloor }) {
		return invalid("Only your own lengths can be marked as taken to the floor")
	}
	return nil
}

// validHeight is the capture range for a height that is optional.
func validHeight(cm *float64) error {
	if cm == nil {
		return nil
	}
	if math.IsNaN(*cm) || *cm < 100 || *cm > 230 {
		return invalid("Height must be 100-230 cm")
	}
	return nil
}

// createManual stores tape values for customerID, the caller's own vault or
// one of their clients.
func (s *Services) createManual(ctx context.Context, p *Principal, customerID string, ms []ManualInput, heightCM, weightKG *float64, key string) (*model.Session, error) {
	if err := validMeasurements(ms); err != nil {
		return nil, err
	}
	if err := ownFloor(p, customerID, ms); err != nil {
		return nil, err
	}
	if err := validHeight(heightCM); err != nil {
		return nil, err
	}
	if err := validWeight(weightKG); err != nil {
		return nil, err
	}
	var h, w *float64
	if heightCM != nil {
		r := round1(*heightCM)
		h = &r
	}
	if weightKG != nil {
		r := round1(*weightKG)
		w = &r
	}
	var out model.Session
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.requireConsent(ctx, tx, p); err != nil {
			return err
		}
		if customerID != p.SelfCustomerID {
			if err := s.holdClientConsent(ctx, tx, customerID); err != nil {
				return err
			}
		}
		if key != "" {
			if id, err := repository.SessionByIdempotencyKey(ctx, tx, customerID, key); err == nil {
				row, err := repository.GetSession(ctx, tx, id)
				if err == nil {
					out = view(row)
				}
				return err
			}
		}
		id, err := repository.InsertSession(ctx, tx, repository.NewSession{
			WorkspaceID: p.WorkspaceID, CustomerID: customerID, Method: "manual", HeightCM: h, WeightKG: w, Status: "complete", IdempotencyKey: optional(key),
		})
		if err != nil {
			return err
		}
		inputs := make([]repository.MeasurementInput, len(ms))
		for i, m := range ms {
			inputs[i] = repository.MeasurementInput{Name: m.Name, ValueCM: round1(m.ValueCM), Source: "pipeline", ToFloor: m.ToFloor}
		}
		if err := repository.AppendMeasurements(ctx, tx, id, p.WorkspaceID, inputs); err != nil {
			return err
		}
		row, err := repository.GetSession(ctx, tx, id)
		if err == nil {
			out = view(row)
		}
		return err
	})
	return &out, err
}

// CreateCapture creates a session awaiting its photos and returns the
// upload ticket for both poses (system-design.md §6.1). Everything is
// authorized here, before a byte is stored: consent, template, account
// state, rate limits, the daily upload quota, and the upload gate the two
// photos pass for safety (flows/upload-gate.md).
func (s *Services) CreateCapture(ctx context.Context, p *Principal, heightCM float64, weightKG *float64, key string) (*model.CaptureStarted, error) {
	return s.createCapture(ctx, p, p.SelfCustomerID, heightCM, weightKG, key)
}

// createCapture starts a capture for customerID, the caller's own vault or one
// of their clients, with the optional weight (R38).
func (s *Services) createCapture(ctx context.Context, p *Principal, customerID string, heightCM float64, weightKG *float64, key string) (*model.CaptureStarted, error) {
	if math.IsNaN(heightCM) || heightCM < 100 || heightCM > 230 {
		return nil, invalid("Height must be 100-230 cm")
	}
	if err := validWeight(weightKG); err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.UploadsImages); err != nil {
		return nil, err
	}
	var out model.CaptureStarted
	var template *string
	replayID := ""
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.requireConsent(ctx, tx, p); err != nil {
			return err
		}
		var err error
		template, err = repository.CustomerTemplate(ctx, tx, customerID)
		if err != nil {
			return err
		}
		if template == nil {
			// A-10b: no template, no measuring (the mock's template gate).
			return conflict("template_required", "Choose a measurement set first")
		}
		if key != "" {
			if id, err := repository.SessionByIdempotencyKey(ctx, tx, customerID, key); err == nil {
				replayID = id
			}
		}
		return nil
	})
	if err != nil {
		return &out, err
	}
	// A retried create spends the same allowance as a new one: a ticket is a
	// ticket. The rate limit is a Valkey call: it runs between the two
	// transactions so no connection waits on it.
	if ok, wait := s.Limiter.Take(ctx, p.AccountID, 1,
		ratelimit.Rule{Name: "capture-min", Max: int64(s.Config.Limits.CapturesPerMin), Window: time.Minute},
		ratelimit.Rule{Name: "capture-day", Max: int64(s.Config.Limits.CapturesPerDay), Window: 24 * time.Hour}); !ok {
		return &out, rateLimited(wait, "You've sent a lot of measurement photos. "+tryAgainIn(wait))
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if customerID != p.SelfCustomerID {
			if err := s.holdClientConsent(ctx, tx, customerID); err != nil {
				return err
			}
		}
		if err := s.checkUploadsNotPaused(ctx, tx, p); err != nil {
			return err
		}
		if err := s.checkQuota(ctx, tx, p); err != nil {
			return err
		}
		if replayID != "" {
			return s.replayCapture(ctx, tx, p, replayID, &out)
		}
		h := round1(heightCM)
		var w *float64
		if weightKG != nil {
			rw := round1(*weightKG)
			w = &rw
		}
		id, err := repository.InsertSession(ctx, tx, repository.NewSession{
			WorkspaceID: p.WorkspaceID, CustomerID: customerID, Method: "mediapipe_2d_v2", HeightCM: &h, WeightKG: w,
			Status: "awaiting_upload", Template: template, IdempotencyKey: optional(key),
		})
		if err != nil {
			return err
		}
		return s.captureTicket(ctx, tx, p, id, poses, &out)
	})
	return &out, err
}

// replayCapture answers a retried create: the same session, with a fresh
// ticket only while it still waits for its photos. Past that (uploaded,
// measured, failed) it is the session as it stands, with no ticket.
func (s *Services) replayCapture(ctx context.Context, tx pgx.Tx, p *Principal, id string, out *model.CaptureStarted) error {
	row, err := repository.GetSession(ctx, tx, id)
	if err != nil {
		return err
	}
	if row.Status != "awaiting_upload" {
		*out = model.CaptureStarted{Session: view(row)}
		return nil
	}
	return s.captureTicket(ctx, tx, p, id, poses, out)
}

// RetakeTicket issues a ticket for one pose of a failed_qc session; the
// accepted pose is kept (flows/vault.md §1).
func (s *Services) RetakeTicket(ctx context.Context, p *Principal, sessionID, pose string) (*model.CaptureStarted, error) {
	if pose != "front" && pose != "side" {
		return nil, ErrNotFound
	}
	if err := s.require(capability.UploadsImages); err != nil {
		return nil, err
	}
	var out model.CaptureStarted
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetSession(ctx, tx, sessionID)
		if err != nil {
			return err
		}
		if err := s.holdClientSession(ctx, tx, p, row.CustomerID); err != nil {
			return err
		}
		if row.Status != "failed_qc" {
			return conflict("invalid_transition", "Only a capture that failed its check can be retaken by pose")
		}
		if row.Poses[pose] == "accepted" {
			return conflict("pose_accepted", "That pose was accepted; retake the other one")
		}
		if err := s.checkUploadsNotPaused(ctx, tx, p); err != nil {
			return err
		}
		if err := s.checkQuota(ctx, tx, p); err != nil {
			return err
		}
		return s.captureTicket(ctx, tx, p, sessionID, []string{pose}, &out)
	})
	return &out, err
}

func (s *Services) checkQuota(ctx context.Context, tx pgx.Tx, p *Principal) error {
	used, err := repository.UploadedBytesToday(ctx, tx, p.AccountID)
	if err != nil {
		return err
	}
	if used >= s.Config.Limits.UploadBytesDay {
		wait := time.Until(time.Now().UTC().Truncate(24 * time.Hour).Add(24 * time.Hour))
		return rateLimited(wait, "Daily upload limit reached. "+tryAgainIn(wait))
	}
	return nil
}

func (s *Services) captureTicket(ctx context.Context, tx pgx.Tx, p *Principal, sessionID string, allowed []string, out *model.CaptureStarted) error {
	upload, err := s.issueTicket(ctx, tx, ticket.Request{
		AccountID: p.AccountID, Target: ticket.Target{Kind: "capture", ID: sessionID}, Poses: allowed,
		MaxFiles: len(allowed), MaxBytes: s.Config.Limits.ImageMaxBytes,
	})
	if err != nil {
		return err
	}
	row, err := repository.GetSession(ctx, tx, sessionID)
	if err != nil {
		return err
	}
	*out = model.CaptureStarted{Session: view(row), Upload: upload}
	return nil
}

// issueTicket signs a ticket and records it (single use, S-15). Recording
// needs the bypass: tickets are a system table.
func (s *Services) issueTicket(ctx context.Context, tx pgx.Tx, r ticket.Request) (*model.UploadTicket, error) {
	raw, claims := s.Tickets.Issue(r, s.Now())
	expires := time.Unix(claims.EXP, 0).UTC()
	err := repository.Bypass(ctx, tx, func() error {
		return repository.InsertTicket(ctx, tx, repository.TicketRow{
			JTI: claims.JTI, AccountID: r.AccountID, TargetKind: r.Target.Kind, TargetID: r.Target.ID,
			Poses: nonNil(r.Poses), MaxFiles: r.MaxFiles, MaxBytes: r.MaxBytes, ExpiresAt: expires,
		})
	})
	if err != nil {
		return nil, err
	}
	fields := []string{"images"}
	if r.Target.Kind == "capture" {
		fields = make([]string, len(r.Poses))
		for i, pose := range r.Poses {
			fields[i] = "image_" + pose
		}
	}
	return &model.UploadTicket{Ticket: raw, URL: s.Config.UploadsURL, Fields: fields, MaxFiles: r.MaxFiles,
		MaxBytes: r.MaxBytes, ExpiresAt: expires}, nil
}

// SaveSession keeps a capture: images move from tmp/ to captures/ with a
// 30-day retention clock, and the session becomes complete (§6.2).
func (s *Services) SaveSession(ctx context.Context, p *Principal, id string) (*model.Session, error) {
	// pending reads the session under its row lock and lists the assets that
	// still sit in tmp/ with the key each one moves to.
	var workspaceID, customerID string
	pending := func(tx pgx.Tx) (map[string]repository.Asset, error) {
		row, err := repository.LockSession(ctx, tx, id)
		if err != nil {
			return nil, err
		}
		if row.Status != "pending_save" {
			return nil, conflict("invalid_transition", "Only unsaved capture results can be saved")
		}
		workspaceID = row.WorkspaceID
		customerID = row.CustomerID
		assets, err := repository.ListAssets(ctx, tx, id)
		if err != nil {
			return nil, err
		}
		for pose, a := range assets {
			if a.Stage == "confirmed" {
				delete(assets, pose)
			}
		}
		return assets, nil
	}
	var todo map[string]repository.Asset
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		todo, err = pending(tx)
		return err
	}); err != nil {
		return nil, err
	}
	// The copies hold no connection and no row lock; the second transaction
	// re-checks the session before it confirms them.
	dsts := map[string]string{}
	for pose, a := range todo {
		dst := fmt.Sprintf("%s/captures/%s/%s/%s.jpg", s.Store.Prefix(), workspaceID, id, pose)
		if err := s.Store.Copy(ctx, a.Key, dst); err != nil && !errors.Is(err, storage.ErrMissing) {
			return nil, err
		}
		dsts[pose] = dst
	}
	var out model.Session
	var tmpKeys []string
	var trainKeys []trainCopy
	var trainSubject string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		// The consent lock comes before the session's row lock, the order a withdrawal takes them in.
		if customerID != p.SelfCustomerID {
			if err := s.holdClientConsent(ctx, tx, customerID); err != nil {
				return err
			}
		}
		assets, err := pending(tx)
		if err != nil {
			return err
		}
		until := s.Now().Add(CaptureRetention)
		tmpKeys = tmpKeys[:0]
		trainKeys = trainKeys[:0]
		// The copy needs the consent of the person in the photos: the vault's
		// owner, or the account a shared client entry points at. A client with
		// no account has no one to consent, so the designer's own choice never counts.
		var subject string
		training := false
		if err := repository.Bypass(ctx, tx, func() (err error) {
			if subject, err = repository.SessionSubject(ctx, tx, customerID); err != nil || subject == "" {
				return err
			}
			training, err = repository.ModelTrainingConsented(ctx, tx, subject)
			return err
		}); err != nil {
			return err
		}
		trainSubject = subject
		var items []repository.TrainingItem
		for pose, a := range assets {
			dst, ok := dsts[pose]
			if !ok {
				return conflict("save_conflict", "The capture changed while saving; try again")
			}
			if err := repository.ConfirmAsset(ctx, tx, a.ID, dst, until); err != nil {
				return err
			}
			tmpKeys = append(tmpKeys, a.Key)
			if training {
				// A copy under its own key outlives the 30-day capture image.
				key := fmt.Sprintf("%s%s/%s/%s.jpg", storage.TrainingPrefix(s.Store), subject, id, pose)
				items = append(items, repository.TrainingItem{SessionID: id, Pose: pose, Key: key})
				trainKeys = append(trainKeys, trainCopy{src: dst, key: key, pose: pose})
			}
		}
		// The set is closed to every role but the system's.
		if err := repository.Bypass(ctx, tx, func() error {
			return repository.AddTrainingItems(ctx, tx, subject, items)
		}); err != nil {
			return err
		}
		if err := repository.UpdateSession(ctx, tx, id, repository.SessionUpdate{Status: "complete", Saved: true}); err != nil {
			return err
		}
		row, err := repository.GetSession(ctx, tx, id)
		if err == nil {
			out = view(row)
		}
		return err
	})
	if err != nil {
		keys := make([]string, 0, len(dsts))
		for _, dst := range dsts {
			keys = append(keys, dst)
		}
		s.dropUnreferenced(ctx, keys...)
		return &out, err
	}
	for _, k := range tmpKeys {
		_ = s.Store.Delete(ctx, k)
	}
	// The training copies are made once the save is committed. A withdrawal can
	// land while a copy runs, so each is re-checked afterwards and removed when
	// its row is gone or the person no longer consents.
	for _, c := range trainKeys {
		if err := s.Store.Copy(ctx, c.src, c.key); err != nil && !errors.Is(err, storage.ErrMissing) {
			slog.Warn("training copy failed", "step", "save", "error", err)
			continue
		}
		s.recheckTraining(ctx, p, trainSubject, id, c)
	}
	return &out, nil
}

// trainCopy is one capture image on its way into the training set.
type trainCopy struct{ src, key, pose string }

// recheckTraining drops a training copy, row and object, when the set no
// longer holds its row or its person has withdrawn since the save.
func (s *Services) recheckTraining(ctx context.Context, p *Principal, subject, sessionID string, c trainCopy) {
	drop := false
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.Bypass(ctx, tx, func() error {
			held, err := repository.TrainingItemExists(ctx, tx, sessionID, c.pose)
			if err != nil {
				return err
			}
			consented, err := repository.ModelTrainingConsented(ctx, tx, subject)
			if err != nil {
				return err
			}
			if drop = !held || !consented; drop && held {
				_, err = tx.Exec(ctx, `DELETE FROM training_item WHERE session_id = $1 AND pose = $2`, sessionID, c.pose)
			}
			return err
		})
	})
	if err != nil {
		slog.Warn("training re-check failed; the sweep retries", "error", err)
		return
	}
	if drop {
		_ = s.Store.Delete(ctx, c.key)
	}
}

// dropTraining removes the set's copies of sessions being deleted, rows first.
func (s *Services) dropTraining(ctx context.Context, tx pgx.Tx, drop func() ([]string, error)) ([]string, error) {
	var keys []string
	err := repository.Bypass(ctx, tx, func() (err error) {
		keys, err = drop()
		return err
	})
	return keys, err
}

// AppendCorrections adds manual_correction rows; pipeline values are never
// mutated (data-model.md §2).
func (s *Services) AppendCorrections(ctx context.Context, p *Principal, id string, ms []ManualInput) (*model.Session, error) {
	if err := validMeasurements(ms); err != nil {
		return nil, err
	}
	var out model.Session
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetSession(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := s.holdClientSession(ctx, tx, p, row.CustomerID); err != nil {
			return err
		}
		if err := ownFloor(p, row.CustomerID, ms); err != nil {
			return err
		}
		if row.Status != "complete" && row.Status != "pending_save" {
			return conflict("invalid_transition", "Only measured sessions take corrections")
		}
		inputs := make([]repository.MeasurementInput, len(ms))
		for i, m := range ms {
			inputs[i] = repository.MeasurementInput{Name: m.Name, ValueCM: round1(m.ValueCM), Source: "manual_correction", ToFloor: m.ToFloor}
		}
		if err := repository.AppendMeasurements(ctx, tx, id, row.WorkspaceID, inputs); err != nil {
			return err
		}
		// An edit changes what a copy already sent to a client says: its links end.
		if err := repository.Bypass(ctx, tx, func() error { return repository.RevokeClientCopies(ctx, tx, row.CustomerID, s.Now()) }); err != nil {
			return err
		}
		row, err = repository.GetSession(ctx, tx, id)
		if err == nil {
			out = view(row)
		}
		return err
	})
	return &out, err
}

// DeleteSession removes a session and its images (history delete, or
// "Retake" discarding unsaved results).
func (s *Services) DeleteSession(ctx context.Context, p *Principal, id string) error {
	var keys []string
	var gone *repository.SessionRow
	var left []*repository.SessionRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		assets, err := repository.ListAssets(ctx, tx, id)
		if err != nil {
			return err
		}
		if gone, err = repository.GetSession(ctx, tx, id); err != nil {
			return err
		}
		for _, a := range assets {
			keys = append(keys, a.Key)
		}
		if err := repository.DeleteSession(ctx, tx, id); err != nil {
			return err
		}
		// A copy sent to a client holds the values it was sent with: deleting a session ends it.
		if err := repository.Bypass(ctx, tx, func() error { return repository.RevokeClientCopies(ctx, tx, gone.CustomerID, s.Now()) }); err != nil {
			return err
		}
		trainKeys, err := s.dropTraining(ctx, tx, func() ([]string, error) {
			return repository.DeleteTrainingForSessions(ctx, tx, []string{id})
		})
		if err != nil {
			return err
		}
		keys = append(keys, trainKeys...)
		left, err = repository.ListSessions(ctx, tx, p.SelfCustomerID, 0, bodyScan)
		return err
	})
	if err != nil {
		return err
	}
	if gone.CustomerID == p.SelfCustomerID {
		s.dropBodyMesh(ctx, p, gone, left)
		s.dropStandIns(ctx, p.AccountID) // photographed from the body's measures, which this session may have given
	}
	for _, k := range keys {
		if err := s.Store.Delete(ctx, k); err != nil {
			slog.Warn("capture image delete failed; the sweep retries", "error", err)
		}
	}
	return nil
}

// exportsPerDay bounds one account's session exports (a dated default,
// 10 Dec 2026).
const exportsPerDay = 20

// ExportSession renders a PDF or CSV (formatting, not a decision, so it
// stays here: open question 4) and returns a signed URL (PLAT-004).
func (s *Services) ExportSession(ctx context.Context, p *Principal, id, format, unit string) (*model.Export, error) {
	if format != "csv" && format != "pdf" {
		return nil, invalid("format must be csv or pdf")
	}
	if strings.TrimSpace(unit) != "" {
		var err error
		if unit, err = normalizeUnit(unit); err != nil {
			return nil, err
		}
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "exports", Max: exportsPerDay, Window: 24 * time.Hour}); err != nil {
		return nil, err
	}
	var row *repository.SessionRow
	var saved []*repository.SessionRow
	var name string
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if row, err = repository.GetSession(ctx, tx, id); err != nil {
			return err
		}
		if err := s.holdClientSession(ctx, tx, p, row.CustomerID); err != nil {
			return err
		}
		if saved, err = repository.ListSessions(ctx, tx, row.CustomerID, 0, 200); err != nil {
			return err
		}
		name, _ = repository.CustomerName(ctx, tx, row.CustomerID)
		if unit == "" {
			saved, err := repository.AccountMeasurementUnit(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			unit, _ = normalizeUnit(saved)
		}
		return nil
	}); err != nil {
		return nil, err
	}
	if row.Status != "complete" && row.Status != "pending_save" {
		return nil, conflict("invalid_transition", "Only measured sessions can be exported")
	}
	unit, _ = normalizeUnit(unit)
	data, contentType, err := renderExport(row, fileValues(row, saved), format, name, unit)
	if err != nil {
		return nil, err
	}
	key := fmt.Sprintf("%s/exports/%s/%s/%s.%s", s.Store.Prefix(), row.WorkspaceID, id, s.Now().UTC().Format("20060102T150405"), format)
	if err := s.Store.Put(ctx, key, data, contentType); err != nil {
		return nil, err
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.holdClientSession(ctx, tx, p, row.CustomerID); err != nil {
			return err
		}
		return repository.InsertExport(ctx, tx, id, row.WorkspaceID, format, key)
	}); err != nil {
		s.dropUnreferenced(ctx, key)
		return nil, err
	}
	url, err := s.Store.SignedURL(ctx, key, 15*time.Minute)
	if err != nil {
		return nil, err
	}
	return &model.Export{URL: url, Format: format}, nil
}

func renderExport(row *repository.SessionRow, values []model.Measurement, format, name, unit string) ([]byte, string, error) {
	if format == "csv" {
		var b strings.Builder
		b.WriteString("name,value_cm,source,confidence,measured_to,less_certain\n")
		for _, m := range values {
			conf := ""
			if m.Confidence != nil {
				conf = trimFloat(*m.Confidence)
			}
			to := ""
			if m.ToFloor {
				to = "floor"
			}
			less := ""
			if m.LessCertain {
				less = "yes"
			}
			fmt.Fprintf(&b, "%s,%s,%s,%s,%s,%s\n", m.Name, trimFloat(m.ValueCM), m.Source, conf, to, less)
		}
		return []byte(b.String()), "text/csv", nil
	}
	pdf, err := drawExportPDF(buildExportDoc(row, values, name, unit), row.CreatedAt)
	return pdf, "application/pdf", err
}

// ── Consumers (§6.1) ────────────────────────────────────────────────────

type imageRef struct {
	Object struct {
		Bucket string `json:"bucket"`
		Key    string `json:"key"`
		Size   int64  `json:"size"`
	} `json:"object"`
	Width  int `json:"width"`
	Height int `json:"height"`
}

// OnCaptureUploaded records the pose images the gateway stored, marks the
// ticket used, and hands the capture to segmentation.
func (s *Services) OnCaptureUploaded(ctx context.Context, raw json.RawMessage) error {
	var msg struct {
		TicketID  string              `json:"ticket_id"`
		AccountID string              `json:"account_id"`
		SessionID string              `json:"session_id"`
		Poses     map[string]imageRef `json:"poses"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	var stale []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		t, err := repository.UseTicket(ctx, tx, msg.TicketID)
		if errors.Is(err, repository.ErrNotFound) {
			slog.Warn("upload with a used or unknown ticket; ignored", "step", "capture.uploaded", "session_id", msg.SessionID)
			return nil
		}
		if err != nil {
			return err
		}
		if t.TargetKind != "capture" || t.TargetID != msg.SessionID || t.AccountID != msg.AccountID {
			slog.Error("upload does not match its ticket; ignored", "step", "capture.uploaded", "session_id", msg.SessionID)
			return nil
		}
		row, err := repository.LockSession(ctx, tx, msg.SessionID)
		if errors.Is(err, repository.ErrNotFound) {
			return nil // deleted (retake discarded it, or the sweep expired it)
		}
		if err != nil {
			return err
		}
		if row.Status != "awaiting_upload" && row.Status != "failed_qc" {
			return nil
		}
		for _, pose := range t.Poses {
			if ref, ok := msg.Poses[pose]; ok && !s.objectInTmp(ref.Object.Bucket, ref.Object.Key) {
				slog.Warn("upload dropped", "step", "capture.uploaded", "reason", "foreign_key", "session_id", msg.SessionID)
				return nil
			}
		}
		for _, pose := range t.Poses {
			ref, ok := msg.Poses[pose]
			if !ok {
				continue
			}
			old, err := repository.PutAsset(ctx, tx, row.ID, row.WorkspaceID, pose, ref.Object.Key, ref.Width, ref.Height, ref.Object.Size)
			if err != nil {
				return err
			}
			if old != "" {
				stale = append(stale, old)
			}
		}
		return s.sendCaptureReady(ctx, tx, row, row.Attempt+1)
	})
	for _, k := range stale {
		_ = s.Store.Delete(ctx, k)
	}
	return err
}

// sendCaptureReady queues capture.ready for the session's current images.
func (s *Services) sendCaptureReady(ctx context.Context, tx pgx.Tx, row *repository.SessionRow, attempt int) error {
	assets, err := repository.ListAssets(ctx, tx, row.ID)
	if err != nil {
		return err
	}
	if _, ok := assets["front"]; !ok {
		return nil // can't happen with a first-upload ticket; nothing to measure
	}
	if _, ok := assets["side"]; !ok {
		return nil
	}
	template := "women"
	if row.Template != nil {
		template = *row.Template
	}
	posesOut := map[string]any{}
	for pose, a := range assets {
		posesOut[pose] = map[string]any{
			"object": map[string]any{"bucket": s.Store.Bucket(), "key": a.Key, "size": a.Size, "content_type": "image/jpeg"},
			"width":  a.Width, "height": a.Height,
		}
	}
	now := s.Now()
	if err := repository.UpdateSession(ctx, tx, row.ID, repository.SessionUpdate{
		Status: "processing", Attempt: &attempt, ClearQC: true, ProcessingSince: &now,
	}); err != nil {
		return err
	}
	return repository.EnqueueRequest(ctx, tx, kafka.EventCaptureReady, row.ID, captureRequestID(row.ID, attempt),
		captureReadyPayload(row, attempt, template, posesOut))
}

// captureReadyPayload is the capture.ready event: weight_kg rides only when
// the person gave one (R38).
func captureReadyPayload(row *repository.SessionRow, attempt int, template string, poses map[string]any) map[string]any {
	payload := map[string]any{
		"session_id": row.ID, "attempt": attempt, "method": "mediapipe_2d_v2", "height_cm": *row.InputHeightCM,
		"template": template, "measures": Templates[template], "poses": poses,
	}
	if row.InputWeightKG != nil {
		payload["weight_kg"] = *row.InputWeightKG
	}
	return payload
}

// validWeight is the optional weight gate: absent, or 25 to 300 kg (R38).
func validWeight(kg *float64) error {
	if kg == nil {
		return nil
	}
	if math.IsNaN(*kg) || *kg < 25 || *kg > 300 {
		return invalid("Weight must be 25-300 kg")
	}
	return nil
}

// weightMissing is true for a scan measured without a weight. The result's
// own meta.weight_missing wins; a tape entry is never asked for one.
func weightMissing(s *repository.SessionRow) bool {
	if s.Method == "manual" {
		return false
	}
	var meta struct {
		WeightMissing *bool `json:"weight_missing"`
	}
	if len(s.PipelineMeta) > 0 && json.Unmarshal(s.PipelineMeta, &meta) == nil && meta.WeightMissing != nil {
		return *meta.WeightMissing
	}
	return s.InputWeightKG == nil
}

// captureRequestID names one attempt's work; a re-send keeps it.
func captureRequestID(sessionID string, attempt int) string {
	return fmt.Sprintf("%s:%d", sessionID, attempt)
}

// OnCaptureMeasured stores segmentation's verdict for the current attempt.
func (s *Services) OnCaptureMeasured(ctx context.Context, raw json.RawMessage) error {
	var msg struct {
		SessionID         string            `json:"session_id"`
		Attempt           int               `json:"attempt"`
		Status            string            `json:"status"`
		Method            string            `json:"method"`
		ThresholdsVersion string            `json:"thresholds_version"`
		Poses             map[string]string `json:"poses"`
		QC                *struct {
			Code string `json:"code"`
			Pose string `json:"pose"`
		} `json:"qc"`
		Measurements []struct {
			Name       string   `json:"name"`
			ValueCM    float64  `json:"value_cm"`
			Confidence *float64 `json:"confidence"`
		} `json:"measurements"`
		Meta      map[string]any `json:"meta"`
		ErrorCode *string        `json:"error_code"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	var timeToResult time.Duration
	var droppedKeys []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		timeToResult = 0
		droppedKeys = droppedKeys[:0]
		if first, err := s.firstResult(ctx, tx, kafka.EventCaptureMeasured); err != nil || !first {
			return err
		}
		// A client's consent lock comes before the session's row lock, the order a withdrawal takes them in.
		peek, err := repository.GetSession(ctx, tx, msg.SessionID)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		consentGone := false
		if err := repository.LockClientConsentCustomer(ctx, tx, peek.CustomerID); err != nil {
			return err
		}
		if _, err := s.requireClientConsent(ctx, tx, peek.CustomerID); err != nil {
			var refused *Error
			if !errors.As(err, &refused) || refused.Code != "client_consent_required" {
				return err
			}
			consentGone = true
		}
		row, err := repository.LockSession(ctx, tx, msg.SessionID)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		// pipeline_busy is the sweep's verdict that the result was late, not that the fit failed: a result that lands after it
		// still reaches the session, which the phone reads again when the person continues.
		late := row.Status == "failed" && row.ErrorCode != nil && *row.ErrorCode == "pipeline_busy"
		if (row.Status != "processing" && !late) || row.Attempt != msg.Attempt {
			return nil // a stale result for an older attempt, or a redelivery
		}
		if consentGone {
			// The client is waiting on, or withdrew, their consent: the result is dropped, with the photos, not kept.
			assets, err := repository.ListAssets(ctx, tx, row.ID)
			if err != nil {
				return err
			}
			for _, a := range assets {
				droppedKeys = append(droppedKeys, a.Key)
			}
			return repository.DeleteSession(ctx, tx, row.ID)
		}
		for pose, verdict := range msg.Poses {
			if err := repository.SetAssetVerdict(ctx, tx, row.ID, pose, verdict == "accepted"); err != nil {
				return err
			}
		}
		meta := map[string]any{"qc": map[string]any{"thresholds_version": msg.ThresholdsVersion}}
		for k, v := range msg.Meta {
			if k == "height_suspect" {
				meta["qc"].(map[string]any)[k] = v
				continue
			}
			meta[k] = v
		}
		metaRaw, _ := json.Marshal(meta)
		update := repository.SessionUpdate{PipelineMeta: metaRaw, ClearProcessing: true, ClearError: late && msg.Status != "failed"}
		switch msg.Status {
		case "measured":
			update.Status = "pending_save"
			update.Method = &msg.Method // the session records the estimator that measured it
			inputs := make([]repository.MeasurementInput, 0, len(msg.Measurements))
			for _, m := range msg.Measurements {
				inputs = append(inputs, repository.MeasurementInput{Name: m.Name, ValueCM: round1(m.ValueCM), Source: "pipeline", Confidence: m.Confidence})
			}
			if err := repository.AppendMeasurements(ctx, tx, row.ID, row.WorkspaceID, inputs); err != nil {
				return err
			}
		case "failed_qc":
			update.Status = "failed_qc"
			update.QCCode, update.QCPose = &msg.QC.Code, &msg.QC.Pose
		default:
			update.Status = "failed"
			update.ErrorCode = msg.ErrorCode
		}
		if err := repository.UpdateSession(ctx, tx, row.ID, update); err != nil {
			return err
		}
		if row.Processing != nil && !late {
			timeToResult = s.now().Sub(*row.Processing)
		}
		owner, err := sessionOwner(ctx, tx, row.CustomerID)
		if err != nil || owner == "" {
			return err
		}
		// A silent push so a backgrounded app refreshes (§6.1).
		return notify(ctx, tx, note{To: owner, Kind: "capture_result", PayloadRef: row.ID, RefKind: "session", Msg: say("n.capture_ready")})
	})
	if err == nil {
		s.dropUnreferenced(ctx, droppedKeys...)
	}
	if err == nil && timeToResult > 0 {
		// Only a result that was stored counts, once the transaction committed (SLO of system-design.md §9.1).
		metrics.Observe(metrics.CaptureTimeToResult, timeToResult.Seconds(), "outcome:"+msg.Status)
	}
	return err
}

// OnCaptureUploadedFailed fails a session whose upload could not be stored
// after retries, so the client stops waiting.
func (s *Services) OnCaptureUploadedFailed(ctx context.Context, raw json.RawMessage, _ error) error {
	var msg struct {
		SessionID string `json:"session_id"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.failSession(ctx, msg.SessionID, func(row *repository.SessionRow) bool {
		return row.Status == "awaiting_upload" || row.Status == "failed_qc"
	})
}

// OnCaptureMeasuredFailed fails the attempt whose result could not be
// stored after retries.
func (s *Services) OnCaptureMeasuredFailed(ctx context.Context, raw json.RawMessage, _ error) error {
	var msg struct {
		SessionID string `json:"session_id"`
		Attempt   int    `json:"attempt"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.failSession(ctx, msg.SessionID, func(row *repository.SessionRow) bool {
		return row.Status == "processing" && row.Attempt == msg.Attempt
	})
}

func (s *Services) failSession(ctx context.Context, id string, applies func(*repository.SessionRow) bool) error {
	code := "pipeline_error"
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		row, err := repository.LockSession(ctx, tx, id)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil || !applies(row) {
			return err
		}
		return repository.UpdateSession(ctx, tx, id, repository.SessionUpdate{Status: "failed", ErrorCode: &code, ClearProcessing: true})
	})
}

func sessionOwner(ctx context.Context, tx pgx.Tx, customerID string) (string, error) {
	var account *string
	err := tx.QueryRow(ctx, `SELECT account_id FROM customer WHERE id = $1`, customerID).Scan(&account)
	if err != nil || account == nil {
		return "", err
	}
	return *account, nil
}

// ── helpers ─────────────────────────────────────────────────────────────

func round1(v float64) float64 { return math.Round(v*10) / 10 }

func trimFloat(v float64) string {
	return strings.TrimRight(strings.TrimRight(fmt.Sprintf("%.2f", v), "0"), ".")
}

func optional(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

func nonNil(s []string) []string {
	if s == nil {
		return []string{}
	}
	return s
}
