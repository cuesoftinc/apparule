package service_test

import "testing"

// GET /me/export carries the designer side and everything the account said or
// filed: every key is present for a designer, and the rows are the account's.
func TestExportCarriesTheDesignerSideAndSocialRecords(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	postBola := g.post(t, bola, "bola dress", 2)
	postAda := g.post(t, ada, "ada dress", 3)
	g.exec(t, `INSERT INTO comment (post_id, author_id, body) VALUES ($1, $2, 'lovely')`, postBola, ada.AccountID)
	g.exec(t, `INSERT INTO follow (follower_id, designer_id) SELECT $1, id FROM designer_profile WHERE account_id = $2`, ada.AccountID, bola.AccountID)
	g.exec(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, ada.AccountID, bola.AccountID)
	g.exec(t, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, detail) VALUES ($1, 'post', $2, '{}', 'spam', 'ad')`,
		ada.AccountID, postBola)

	st, out := g.call(t, ada, "GET", "/me/export", nil)
	if st != 200 {
		t.Fatalf("export: %d %v", st, out)
	}
	for _, key := range []string{"account", "sessions", "orders", "consent", "saved_post_ids", "exported_at", "designer_profile", "posts", "orders_as_designer",
		"earnings", "payouts", "comments", "messages", "follows", "blocks", "reports_filed"} {
		if _, ok := out[key]; !ok {
			t.Errorf("export has no %q", key)
		}
	}
	count := func(key string) int {
		list, _ := out[key].([]any)
		return len(list)
	}
	if count("posts") != 1 || count("comments") != 1 || count("follows") != 1 || count("blocks") != 1 || count("reports_filed") != 1 {
		t.Fatalf("posts %d comments %d follows %d blocks %d reports %d, want one of each", count("posts"), count("comments"), count("follows"), count("blocks"), count("reports_filed"))
	}
	if posts := out["posts"].([]any); posts[0].(map[string]any)["id"] != postAda {
		t.Fatalf("the exported post is not Ada's: %v", posts[0])
	}
	profile, _ := out["designer_profile"].(map[string]any)
	if profile["display_name"] != "Ada" {
		t.Fatalf("designer_profile = %v", out["designer_profile"])
	}
	if _, leaked := profile["recipient_code"]; leaked {
		t.Fatal("the payout provider's recipient reference is exported")
	}
}

// A person who is not a designer gets every key, empty.
func TestExportForACustomerHasEmptyDesignerKeys(t *testing.T) {
	g := glueSetup(t)
	kiki := g.person(t, "kiki")
	st, out := g.call(t, kiki, "GET", "/me/export", nil)
	if st != 200 {
		t.Fatalf("export: %d %v", st, out)
	}
	if out["designer_profile"] != nil {
		t.Fatalf("designer_profile = %v, want null", out["designer_profile"])
	}
	for _, key := range []string{"posts", "orders_as_designer", "earnings", "payouts", "comments", "messages", "follows", "blocks", "reports_filed"} {
		list, ok := out[key].([]any)
		if !ok || len(list) != 0 {
			t.Errorf("%s = %v, want an empty list", key, out[key])
		}
	}
}
