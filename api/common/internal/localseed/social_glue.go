package localseed

import (
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The safety and feed glue of the social set (docs/social-contract.md): the
// age band on every seeded account, blocks, reposts and reports, so Following
// shows "Reposted by", a Reposts tab has rows and the staff queue has reports.
// Every row is named here and written under an id derived from its name, so a
// rerun writes nothing.

// glueMinors answered the Age and Parent Consent screen as 13 to 17; every
// other seeded account, and each walker without an answer, is 18 and over.
var glueMinors = []string{"seoyeon.park"}

// glueBlocks are {blocker, blocked}.
var glueBlocks = [][2]string{{"chloe.mr", "jonas.vogel"}}

// glueReposts reposts looks of designers the walkers do not follow through
// designers they do, so Following carries them with "Reposted by" and the
// first look is reposted by two followed designers (others: 1); the shoppers'
// reposts fill their Reposts tabs.
var glueReposts = []struct {
	By, Post string
	Hours    float64
}{
	{"kente.kwabena", "aiko-haori", 30},
	{"wanjiru.tailoring", "aiko-haori", 20},
	{"atelier.ifeoma", "kemi-lace-asoebi", 14},
	{"salimata.paris", "marchetti-navy-suit", 9},
	{"noor.dubai", "jiwoo-coach-jacket", 6},
	{"maisonadaora", "kemi-lace-asoebi", 3},
	{"temi.adeyemi", "adaora-ivory-mermaid", 26},
	{"chinedu.ok", "adaora-ivory-mermaid", 12},
	{"ibi.briggs", "kwabena-kente-suit", 8},
}

// glueTags are looks a designer tagged an account in, so a Tagged tab has rows;
// every walker is tagged in the looks of glueWalkerTags too.
var glueTags = []struct {
	Account, Post string
	Hours         float64
}{
	{"temi.adeyemi", "kemi-lace-asoebi", 40},
	{"chinedu.ok", "adaora-ivory-mermaid", 30},
	{"ibi.briggs", "kwabena-kente-suit", 20},
}

var glueWalkerTags = []string{"kemi-lace-asoebi", "adaora-ivory-mermaid"}

// glueReports are open user reports for the staff queue; Subject is a post key
// or an account username.
var glueReports = []struct {
	Reporter, Kind, Subject, Reason string
	Hours                           float64
}{
	{"chinedu.ok", "post", "kemi-lace-asoebi", "spam", 5},
	{"temi.adeyemi", "post", "kemi-lace-asoebi", "counterfeit", 4},
	{"obi.nnamdi", "account", "jonas.vogel", "harassment", 3},
	{"ibi.briggs", "post", "marchetti-groom", "scam", 2},
}

// glueSystemReport is a flag with no reporter (a fan-out check).
const glueSystemReportAccount = "yabathreadclub"

func (r *run) socialGlue(tx pgx.Tx) error {
	for _, b := range glueBlocks {
		if err := r.glueBlock(tx, b[0], b[1]); err != nil {
			return err
		}
	}
	for _, rp := range glueReposts {
		if err := r.glueRepost(tx, rp.By, rp.Post, rp.Hours); err != nil {
			return err
		}
	}
	for _, tg := range glueTags {
		if err := r.glueTag(tx, tg.Account, tg.Post, tg.Hours); err != nil {
			return err
		}
	}
	for _, rp := range glueReports {
		if err := r.glueReport(tx, rp.Reporter, rp.Kind, rp.Subject, rp.Reason, rp.Hours); err != nil {
			return err
		}
	}
	return r.glueSystemReport(tx)
}

// glueAgeBands sets the band of every seeded account.
func (r *run) glueAgeBands(tx pgx.Tx) error {
	// A seeded minor's parent has approved it, so it shows the minors rules and not the wait for approval.
	tag, err := tx.Exec(r.ctx, `UPDATE account SET age_band = CASE WHEN username = ANY($2) THEN '13_17' ELSE '18_plus' END, age_checked_at = $3,
			parent_consent_state = CASE WHEN username = ANY($2) THEN 'approved' END
		WHERE email LIKE '%@'||$1 AND (age_band IS DISTINCT FROM CASE WHEN username = ANY($2) THEN '13_17' ELSE '18_plus' END
			OR parent_consent_state IS DISTINCT FROM CASE WHEN username = ANY($2) THEN 'approved' END)`,
		EmailDomain, glueMinors, r.now)
	if err != nil {
		return err
	}
	r.res.Created.AgeBands += int(tag.RowsAffected())
	return nil
}

// glueWalkers gives each walker without an answer the adult band, so the
// phone's own account sees ads, stories and messages as an adult does.
func (r *run) glueWalkers(tx pgx.Tx, walkers []walkerAccount) error {
	for _, w := range walkers {
		tag, err := tx.Exec(r.ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = $2 WHERE id = $1 AND age_band IS NULL`, w.id, r.now)
		if err != nil {
			return err
		}
		r.res.Created.AgeBands += int(tag.RowsAffected())
		for i, post := range glueWalkerTags {
			if err := r.glueTagID(tx, w.id, post, float64(12+i*6)); err != nil {
				return err
			}
		}
	}
	return nil
}

func (r *run) glueTag(tx pgx.Tx, account, postKey string, hours float64) error {
	who := r.account[account]
	if who == "" {
		return fmt.Errorf("tag of %s: account not in the seed", account)
	}
	return r.glueTagID(tx, who, postKey, hours)
}

func (r *run) glueTagID(tx pgx.Tx, who, postKey string, hours float64) error {
	st := r.posts[postKey]
	if st == nil {
		return nil // the photograph is not in ImagesDir: the post was left out
	}
	tag, err := tx.Exec(r.ctx, `INSERT INTO post_tag (post_id, account_id, created_at) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, st.id, who, r.ago(hours))
	if err != nil {
		return err
	}
	r.res.Created.Tags += int(tag.RowsAffected())
	return nil
}

func (r *run) glueBlock(tx pgx.Tx, blocker, blocked string) error {
	a, b := r.account[blocker], r.account[blocked]
	if a == "" || b == "" {
		return fmt.Errorf("block %s -> %s: account not in the seed", blocker, blocked)
	}
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM block WHERE blocker_id = $1 AND blocked_id = $2)`, a, b).Scan(&exists); err != nil {
		return err
	}
	if exists {
		return nil
	}
	if _, err := repository.SetBlock(r.ctx, tx, a, b, true); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `DELETE FROM follow f USING designer_profile d WHERE f.designer_id = d.id AND
		((f.follower_id = $1 AND d.account_id = $2) OR (f.follower_id = $2 AND d.account_id = $1))`, a, b); err != nil {
		return err
	}
	r.res.Created.Blocks++
	return nil
}

func (r *run) glueRepost(tx pgx.Tx, by, postKey string, hours float64) error {
	st, who := r.posts[postKey], r.account[by]
	if st == nil {
		return nil // the photograph is not in ImagesDir: the post was left out
	}
	if who == "" {
		return fmt.Errorf("repost by %s: account not in the seed", by)
	}
	tag, err := tx.Exec(r.ctx, `INSERT INTO repost (post_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, st.id, who)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 1 {
		if _, err := tx.Exec(r.ctx, `UPDATE post SET repost_count = repost_count + 1 WHERE id = $1`, st.id); err != nil {
			return err
		}
		r.res.Created.Reposts++
	}
	_, err = tx.Exec(r.ctx, `UPDATE repost SET created_at = $3 WHERE post_id = $1 AND account_id = $2`, st.id, who, r.ago(hours))
	return err
}

func (r *run) glueReport(tx pgx.Tx, reporter, kind, subject string, reason string, hours float64) error {
	who := r.account[reporter]
	id := seedID("report", reporter, kind, subject)
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM report WHERE id = $1)`, id).Scan(&exists); err != nil {
		return err
	}
	subjectID := subject
	if kind == "post" {
		st := r.posts[subject]
		if st == nil {
			return nil
		}
		subjectID = st.id
	}
	if exists {
		return nil
	}
	target, err := repository.ResolveReportTarget(r.ctx, tx, who, kind, subjectID)
	if errors.Is(err, repository.ErrNotFound) {
		return nil // the subject is not visible to that reporter in this seed
	}
	if err != nil {
		return err
	}
	if _, err := repository.InsertReportAt(r.ctx, tx, repository.NewReport{ID: id, ReporterID: who, Kind: kind, SubjectID: target.SubjectID,
		Reason: reason, Preview: target.Preview, DueAt: repository.DueAt(reason, r.ago(hours)), SubjectAccountID: target.OwnerID}); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `UPDATE report SET created_at = $2 WHERE id = $1`, id, r.ago(hours)); err != nil {
		return err
	}
	r.res.Created.Reports++
	return nil
}

func (r *run) glueSystemReport(tx pgx.Tx) error {
	account := r.account[glueSystemReportAccount]
	id := seedID("report", "system", "account", glueSystemReportAccount)
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM report WHERE id = $1)`, id).Scan(&exists); err != nil || exists {
		return err
	}
	detail := "Sent the same message to more than 25 accounts in an hour"
	username := glueSystemReportAccount
	if _, err := repository.InsertReportAt(r.ctx, tx, repository.NewReport{ID: id, Kind: "account", SubjectID: account, Reason: "spam", Detail: &detail,
		Preview: model.ReportPreview{Text: username, AuthorUsername: &username}, DueAt: repository.DueAt("spam", r.ago(1))}); err != nil {
		return err
	}
	r.res.Created.Reports++
	return nil
}

// glueReportIDs are the ids of the reports this file writes.
func (r *run) glueReportIDs() []string {
	out := []string{seedID("report", "system", "account", glueSystemReportAccount)}
	for _, rp := range glueReports {
		out = append(out, seedID("report", rp.Reporter, rp.Kind, rp.Subject))
	}
	return out
}
