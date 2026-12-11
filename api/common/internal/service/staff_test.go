package service_test

import (
	"context"
	"errors"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func TestStaffGrantAndRevokeByEmail(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	sam := g.person(t, "sam")
	if st, _ := g.call(t, sam, "GET", "/moderation/queue", nil); st != 403 {
		t.Fatalf("a regular account reads the moderation queue: %d", st)
	}

	id, changed, err := g.s.SetStaff(ctx, " SAM@Example.com ", true)
	if err != nil || !changed || id != sam.AccountID {
		t.Fatalf("grant: %q %v %v", id, changed, err)
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE is_staff`); n != 1 {
		t.Fatalf("staff accounts: %d", n)
	}
	if st, b := g.call(t, g.refresh(t, sam), "GET", "/moderation/queue", nil); st != 200 {
		t.Fatalf("staff reads the queue at once: %d %v", st, b)
	}

	if _, changed, err = g.s.SetStaff(ctx, "sam@example.com", true); err != nil || changed {
		t.Fatalf("granting twice changes nothing: %v %v", changed, err)
	}

	if _, changed, err = g.s.SetStaff(ctx, "sam@example.com", false); err != nil || !changed {
		t.Fatalf("revoke: %v %v", changed, err)
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE is_staff`); n != 0 {
		t.Fatalf("staff accounts after revoke: %d", n)
	}
	if st, _ := g.call(t, g.refresh(t, sam), "GET", "/moderation/queue", nil); st != 403 {
		t.Fatalf("revoked staff still reads the queue: %d", st)
	}
}

func TestStaffRefusesAnUnknownEmailAndABlankOne(t *testing.T) {
	g := glueSetup(t)
	if _, _, err := g.s.SetStaff(context.Background(), "nobody@example.com", true); !errors.Is(err, repository.ErrNotFound) {
		t.Fatalf("unknown email: %v", err)
	}
	if _, _, err := g.s.SetStaff(context.Background(), "  ", true); err == nil {
		t.Fatal("a blank email is refused")
	}
}

func TestStaffRefusesAReviewAccount(t *testing.T) {
	g := glueSetup(t)
	rev := g.person(t, "rev")
	g.exec(t, `UPDATE account SET review_account = true, google_sub = NULL, apple_sub = NULL WHERE id = $1`, rev.AccountID)
	if _, _, err := g.s.SetStaff(context.Background(), "rev@example.com", true); err == nil {
		t.Fatal("a review account cannot be staff")
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE is_staff`); n != 0 {
		t.Fatalf("staff accounts: %d", n)
	}
}
