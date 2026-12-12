package service_test

import (
	"context"
	"testing"
)

// A phone's token follows whoever signed in last: a sign-out that never
// reached the API must not leave the next account's registration refused.
func TestADeviceTokenMovesToTheAccountThatRegistersItNext(t *testing.T) {
	g := glueSetup(t)
	ada, bola := g.person(t, "ada"), g.person(t, "bola")
	const device = "fcm-shared-phone-token-0123456789"
	if st, body := g.call(t, ada, "POST", "/me/devices", map[string]any{"token": device, "platform": "android"}); st != 204 {
		t.Fatalf("ada registers: %d %v", st, body)
	}
	if st, body := g.call(t, bola, "POST", "/me/devices", map[string]any{"token": device, "platform": "android"}); st != 204 {
		t.Fatalf("bola registers the same phone: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM device_token WHERE token = $1 AND account_id = $2`, device, bola.AccountID); n != 1 {
		t.Fatalf("the token should now belong to bola, rows for bola: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM device_token WHERE token = $1`, device); n != 1 {
		t.Fatalf("one phone, one row: %d", n)
	}
}

// A like is the first push a designer gets: the queued event carries the
// recipient's registered tokens, and none for an account with no phone.
func TestALikeQueuesAPushForTheAuthorsRegisteredPhones(t *testing.T) {
	g := glueSetup(t)
	maker, fan := g.maker(t, "zainab"), g.person(t, "tola")
	post := g.post(t, maker, "A lace set", 1)
	if st, body := g.call(t, fan, "POST", "/posts/"+post+"/like", nil); st != 204 && st != 200 {
		t.Fatalf("like: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.notifications.created' AND payload->'recipient'->'push_tokens' = '[]'::jsonb`); n != 1 {
		t.Fatalf("a phoneless author's push should list no tokens, got %d such events", n)
	}
	const device = "fcm-zainab-phone-0123456789"
	if st, body := g.call(t, maker, "POST", "/me/devices", map[string]any{"token": device, "platform": "ios"}); st != 204 {
		t.Fatalf("register: %d %v", st, body)
	}
	other := g.person(t, "femi")
	if st, body := g.call(t, other, "POST", "/posts/"+post+"/like", nil); st != 204 && st != 200 {
		t.Fatalf("second like: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.notifications.created' AND payload->'recipient'->'push_tokens' = to_jsonb(ARRAY[$1::text])`, device); n != 1 {
		t.Fatalf("the like should queue one push for the registered phone, got %d", n)
	}
}

// The app registers at every launch, so the retention sweep drops a token its
// phone has not registered for 60 days, and keeps a recent one.
func TestRetentionDropsADeviceTokenSilentFor60Days(t *testing.T) {
	g := glueSetup(t)
	ada := g.person(t, "ada")
	const stale, fresh = "fcm-stale-phone-token-0123456789", "fcm-fresh-phone-token-0123456789"
	for _, token := range []string{stale, fresh} {
		if st, body := g.call(t, ada, "POST", "/me/devices", map[string]any{"token": token, "platform": "android"}); st != 204 {
			t.Fatalf("register: %d %v", st, body)
		}
	}
	g.exec(t, `UPDATE device_token SET updated_at = now() - interval '61 days' WHERE token = $1`, stale)
	if err := g.sweeper().Retention(context.Background()); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if n := g.count(t, `SELECT count(*) FROM device_token WHERE token = $1`, stale); n != 0 {
		t.Fatalf("a token silent for 61 days should go, rows left: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM device_token WHERE token = $1`, fresh); n != 1 {
		t.Fatalf("a recent token should stay, rows: %d", n)
	}
}
