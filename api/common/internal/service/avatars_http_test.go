package service_test

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

const googlePicture = "https://lh3.googleusercontent.com/a/picture"

// avatarKeyOf is where the seed puts an account's avatar object.
func avatarKeyOf(username string) string {
	return "apparule/test/media/seed/avatars/" + username + ".jpg"
}

func signedAvatar(username string) string { return "https://signed.test/" + avatarKeyOf(username) }

// A seeded account stores its avatar as an object key; every read signs it
// like any other picture, and a stored absolute URL is served as it is.
func TestSeededAvatarKeyReadsBackSignedThroughProfileFeedAndLists(t *testing.T) {
	s := socialSetup(t)
	designer := s.designer(t, "avadesigner", true)
	viewer := s.shopper(t, "avaviewer")
	googler := s.shopper(t, "avagoogler")
	s.band(t, viewer, "18_plus")
	s.band(t, googler, "18_plus")
	s.exec(t, `UPDATE account SET avatar_url = $2 WHERE id = $1`, designer.AccountID, avatarKeyOf(designer.Username))
	s.exec(t, `UPDATE account SET avatar_url = $2 WHERE id = $1`, viewer.AccountID, avatarKeyOf(viewer.Username))
	s.exec(t, `UPDATE account SET avatar_url = $2 WHERE id = $1`, googler.AccountID, googlePicture)
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *designer.DesignerID, Caption: "Aso oke", TurnaroundDays: 7}, nil)
		return err
	})
	s.follow(t, viewer, designer)
	s.follow(t, googler, designer)

	// no response may carry a bare object key
	check := func(name string, r reply, want ...string) {
		t.Helper()
		if r.Status != 200 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
		body := string(r.Body)
		if strings.Contains(body, `"avatar_url":"apparule/`) {
			t.Fatalf("%s carries an unsigned avatar key: %s", name, body)
		}
		for _, w := range want {
			if !strings.Contains(body, `"avatar_url":"`+w+`"`) {
				t.Fatalf("%s lacks avatar_url %s: %s", name, w, body)
			}
		}
	}
	check("profile", s.call(t, viewer, "GET", "/profiles/"+designer.Username, nil), signedAvatar(designer.Username))
	check("feed", s.call(t, viewer, "GET", "/feed?tab=following", nil), signedAvatar(designer.Username))
	check("me", s.call(t, viewer, "GET", "/me", nil), signedAvatar(viewer.Username))
	check("followers", s.call(t, viewer, "GET", "/profiles/"+designer.Username+"/followers", nil), signedAvatar(viewer.Username), googlePicture)
	// the activity row the follow wrote stored the actor's key, and the sheet signs it
	check("notifications", s.call(t, designer, "GET", "/notifications", nil), signedAvatar(viewer.Username), googlePicture)

	if got := s.text(t, `SELECT avatar_url FROM account WHERE id = $1`, designer.AccountID); got != avatarKeyOf(designer.Username) {
		t.Fatalf("the stored avatar is %q: reading must not rewrite the key", got)
	}
}

// An unsignable key reads as no avatar, so a client shows initials.
func TestAvatarKeyThatCannotBeSignedReadsAsNull(t *testing.T) {
	s := socialSetup(t)
	designer := s.designer(t, "avabroken", true)
	s.exec(t, `UPDATE account SET avatar_url = $2 WHERE id = $1`, designer.AccountID, "apparule/test/media/seed/avatars/x.jpg")
	s.s.Store = unsignable{s.s.Store}
	r := s.call(t, designer, "GET", "/me", nil)
	if r.Status != 200 || !strings.Contains(string(r.Body), `"avatar_url":null`) {
		t.Fatalf("%d %s", r.Status, r.Body)
	}
}

// unsignable is a store whose signer is down.
type unsignable struct{ storage.Store }

func (unsignable) SignedURL(context.Context, string, time.Duration) (string, error) {
	return "", errors.New("signer down")
}
