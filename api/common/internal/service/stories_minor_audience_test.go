package service_test

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// TestAMinorOrUnknownAgeAccountPostsStoriesToFollowersOnly: flows/trust-safety.md
// §3 and §8. An account that answered 13 to 17 (a parent approved) and one that
// has not answered both have `everyone` refused, with or without a designer
// profile, and both still post to their followers.
func TestAMinorOrUnknownAgeAccountPostsStoriesToFollowersOnly(t *testing.T) {
	e := srSetup(t)
	teenDesigner := e.designer(t, "teend")
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, teenDesigner.AccountID)
	unknownDesigner := e.designer(t, "unknownd")
	e.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, unknownDesigner.AccountID)
	teen := e.user(t, "teen")
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, teen.AccountID)
	unknown := e.user(t, "unknown")

	for _, c := range []struct {
		name   string
		who    *service.Principal
		reason string
	}{
		{"a 13 to 17 designer", teenDesigner, "age_band"},
		{"an unknown-age designer", unknownDesigner, "age_band"},
		{"a 13 to 17 account", teen, "designer_required"},
		{"an unknown-age account", unknown, "designer_required"},
	} {
		got := e.postStory(t, c.who, e.upload(t, c.who, "story", 0), "everyone")
		if got.Status != 403 || got.errReason(t) != c.reason {
			t.Errorf("%s posting to everyone: %d %s, want 403 %s", c.name, got.Status, got.Raw, c.reason)
		}
		if n := e.scalar(t, `SELECT count(*) FROM story_item WHERE author_id = $1`, c.who.AccountID); n != 0 {
			t.Errorf("%s left %d stories behind a refusal", c.name, n)
		}
		if got := e.postStory(t, c.who, e.upload(t, c.who, "story", 0), "followers"); got.Status != 201 {
			t.Errorf("%s posting to followers: %d %s", c.name, got.Status, got.Raw)
		}
	}
}
