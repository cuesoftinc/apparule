package service_test

import (
	"net/http"
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

const avatarPrefix = "apparule/test/media/avatars/"

// squarePhoto uploads a profile photo the way the app does and returns its media id.
func (e *srEnv) squarePhoto(t *testing.T, who *service.Principal) string {
	t.Helper()
	id := e.upload(t, who, "avatar", 0)
	e.exec(t, `UPDATE media SET width = 1024, height = 1024 WHERE id = $1`, id)
	return id
}

func (e *srEnv) setPhoto(t *testing.T, who *service.Principal, id any) srReply {
	t.Helper()
	return e.call(t, who, "PATCH", "/api/v1/me", map[string]any{"avatar_media_id": id})
}

func (e *srEnv) avatarKey(t *testing.T, who *service.Principal) string {
	t.Helper()
	return e.text(t, `SELECT coalesce(avatar_url, '') FROM account WHERE id = $1`, who.AccountID)
}

func (e *srEnv) hasObject(key string) bool { _, ok := e.store.objects[key]; return ok }

func TestAvatarTicketIsForAnyAccountAndOneImage(t *testing.T) {
	e := srSetup(t)
	kiki := e.user(t, "kiki")
	r := e.call(t, kiki, "POST", "/api/v1/media/tickets", map[string]any{"kind": "avatar", "count": 1})
	if r.Status != http.StatusCreated {
		t.Fatalf("avatar ticket for a regular account: %d %s", r.Status, r.Raw)
	}
	b := r.json(t)
	if b["kind"] != "avatar" || b["status"] != "awaiting_upload" {
		t.Fatalf("batch: %s", r.Raw)
	}
	if c := claimsOf(t, b["upload"].(map[string]any)["ticket"].(string)); c.Target.Kind != "avatar" || c.MaxFiles != 1 {
		t.Fatalf("ticket claims: %+v", c)
	}
	for _, count := range []int{0, 2} {
		if r := e.call(t, kiki, "POST", "/api/v1/media/tickets", map[string]any{"kind": "avatar", "count": count}); r.Status != 422 {
			t.Fatalf("avatar ticket for %d images: %d %s", count, r.Status, r.Raw)
		}
	}
	if r := e.call(t, nil, "POST", "/api/v1/media/tickets", map[string]any{"kind": "avatar", "count": 1}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
}

func TestProfilePhotoSetReplaceAndRemove(t *testing.T) {
	e := srSetup(t)
	kiki, amara := e.user(t, "kiki"), e.user(t, "amara")

	first := e.squarePhoto(t, kiki)
	r := e.setPhoto(t, kiki, first)
	if r.Status != 200 {
		t.Fatalf("set photo: %d %s", r.Status, r.Raw)
	}
	key1 := avatarPrefix + first + ".jpg"
	if got, _ := r.json(t)["avatar_url"].(string); got != "https://signed.test/"+key1 {
		t.Fatalf("the answer carries avatar_url %q", got)
	}
	if e.avatarKey(t, kiki) != key1 || !e.hasObject(key1) {
		t.Fatalf("stored key %q, object kept: %v", e.avatarKey(t, kiki), e.hasObject(key1))
	}
	if n := e.scalar(t, `SELECT count(*) FROM media WHERE id = $1 AND stage = 'confirmed' AND object_key = $2`, first, key1); n != 1 {
		t.Fatalf("the upload row is not confirmed at the new key")
	}
	for k := range e.store.objects {
		if strings.Contains(k, "/tmp/avatar/") {
			t.Fatalf("the tmp copy %q was kept", k)
		}
	}
	if me := e.call(t, kiki, "GET", "/api/v1/me", nil).json(t); me["avatar_url"] != "https://signed.test/"+key1 {
		t.Fatalf("GET /me reads %v", me["avatar_url"])
	}
	if acc, _ := e.call(t, amara, "GET", "/api/v1/profiles/kiki", nil).json(t)["account"].(map[string]any); acc == nil || acc["avatar_url"] != "https://signed.test/"+key1 {
		t.Fatalf("another account's view of the profile shows %v", acc)
	}

	// Notifications written earlier carry a copy of the picture; it follows the account.
	e.exec(t, `INSERT INTO notification (account_id, kind, payload_ref, text, actor, actor_account_id) VALUES ($1, 'like', 'p1', 'liked', $2::jsonb, $3)`,
		amara.AccountID, `{"username": "kiki", "avatar_url": null}`, kiki.AccountID)

	// A second photo replaces the first: the old object, its upload row and its batch go.
	second := e.squarePhoto(t, kiki)
	if r := e.setPhoto(t, kiki, second); r.Status != 200 {
		t.Fatalf("replace photo: %d %s", r.Status, r.Raw)
	}
	key2 := avatarPrefix + second + ".jpg"
	if e.avatarKey(t, kiki) != key2 || !e.hasObject(key2) {
		t.Fatalf("after replacing, the key is %q", e.avatarKey(t, kiki))
	}
	if e.hasObject(key1) {
		t.Fatalf("the replaced photo's object was kept")
	}
	if n := e.scalar(t, `SELECT count(*) FROM media WHERE id = $1`, first); n != 0 {
		t.Fatalf("the replaced photo's upload row was kept")
	}
	if got := e.text(t, `SELECT actor->>'avatar_url' FROM notification WHERE actor_account_id = $1`, kiki.AccountID); got != key2 {
		t.Fatalf("a notification still shows %q, not %q", got, key2)
	}

	// Removing returns to the initial placeholder.
	r = e.setPhoto(t, kiki, nil)
	if r.Status != 200 || r.json(t)["avatar_url"] != nil {
		t.Fatalf("remove photo: %d %s", r.Status, r.Raw)
	}
	if e.avatarKey(t, kiki) != "" || e.hasObject(key2) {
		t.Fatalf("after removing, key %q and object kept %v", e.avatarKey(t, kiki), e.hasObject(key2))
	}
	if n := e.scalar(t, `SELECT count(*) FROM media WHERE account_id = $1 AND kind = 'avatar'`, kiki.AccountID); n != 0 {
		t.Fatalf("%d avatar upload rows left after removing", n)
	}
	if got := e.text(t, `SELECT coalesce(actor->>'avatar_url', 'none') FROM notification WHERE actor_account_id = $1`, kiki.AccountID); got != "none" {
		t.Fatalf("a notification still shows %q after removing", got)
	}
	// Removing again is harmless.
	if r := e.setPhoto(t, kiki, nil); r.Status != 200 {
		t.Fatalf("remove twice: %d %s", r.Status, r.Raw)
	}
}

func TestProfilePhotoIsRefusedUnlessItIsTheCallersOwnReadySquareAvatar(t *testing.T) {
	e := srSetup(t)
	kiki, other := e.user(t, "kiki"), e.user(t, "other")
	good := e.squarePhoto(t, kiki)
	if r := e.setPhoto(t, kiki, good); r.Status != 200 {
		t.Fatalf("set: %d %s", r.Status, r.Raw)
	}
	wore := e.avatarKey(t, kiki)

	notSquare := e.upload(t, kiki, "avatar", 0) // the gateway reports 1536 by 2048
	held := e.squarePhoto(t, kiki)
	e.exec(t, `UPDATE media_batch SET status = 'in_review' WHERE id = (SELECT batch_id FROM media WHERE id = $1)`, held)
	cases := map[string]any{
		"someone else's":  e.squarePhoto(t, other),
		"a story upload":  e.squareUpload(t, kiki, "story"),
		"not square":      notSquare,
		"not ready":       held,
		"unknown":         uuid.NewString(),
		"not an id":       "photo.jpg",
		"empty":           "",
		"used by another": e.usedAvatar(t, other),
		"a number":        7,
	}
	for name, id := range cases {
		r := e.setPhoto(t, kiki, id)
		want := 422
		if r.Status != want {
			t.Fatalf("%s: %d %s", name, r.Status, r.Raw)
		}
		if e.avatarKey(t, kiki) != wore {
			t.Fatalf("%s: the photo changed to %q", name, e.avatarKey(t, kiki))
		}
	}
	if !e.hasObject(wore) {
		t.Fatal("a refused photo deleted the one in use")
	}
	if msg := e.setPhoto(t, kiki, notSquare).json(t)["error"].(map[string]any)["message"]; msg != "Choose a square photo" {
		t.Fatalf("a wide photo is refused with %q", msg)
	}
	// Nothing a refused save copied is left in the store.
	for k := range e.store.objects {
		if strings.HasPrefix(k, avatarPrefix) && e.scalar(t, `SELECT count(*) FROM account WHERE avatar_url = $1`, k) == 0 {
			t.Fatalf("a refused save left %q behind", k)
		}
	}
}

// usedAvatar sets a photo for who and returns the id of its (now confirmed) upload.
func (e *srEnv) usedAvatar(t *testing.T, who *service.Principal) string {
	t.Helper()
	id := e.squarePhoto(t, who)
	if r := e.setPhoto(t, who, id); r.Status != 200 {
		t.Fatalf("set photo for %s: %d %s", who.Username, r.Status, r.Raw)
	}
	return id
}

func TestProfilePhotoSaveRetryAndOtherEditsLeaveItAlone(t *testing.T) {
	e := srSetup(t)
	kiki := e.user(t, "kiki")
	id := e.squarePhoto(t, kiki)
	if r := e.setPhoto(t, kiki, id); r.Status != 200 {
		t.Fatalf("set: %d %s", r.Status, r.Raw)
	}
	key := e.avatarKey(t, kiki)
	// A retry of a save whose answer was lost succeeds and changes nothing.
	if r := e.setPhoto(t, kiki, id); r.Status != 200 || e.avatarKey(t, kiki) != key || !e.hasObject(key) {
		t.Fatalf("retry: %d %s, key %q", r.Status, r.Raw, e.avatarKey(t, kiki))
	}
	// An edit that names no photo keeps it.
	if r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"display_name": "Kiki A."}); r.Status != 200 || e.avatarKey(t, kiki) != key {
		t.Fatalf("rename kept the photo? %d, key %q", r.Status, e.avatarKey(t, kiki))
	}
	// A photo and a name saved together both land.
	next := e.squarePhoto(t, kiki)
	if r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"display_name": "Kiki B.", "avatar_media_id": next}); r.Status != 200 {
		t.Fatalf("both: %d %s", r.Status, r.Raw)
	}
	if e.avatarKey(t, kiki) != avatarPrefix+next+".jpg" || e.text(t, `SELECT display_name FROM account WHERE id = $1`, kiki.AccountID) != "Kiki B." {
		t.Fatalf("both did not land")
	}
	// A refused field refuses the whole save, photo included.
	third := e.squarePhoto(t, kiki)
	if r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"display_name": "", "avatar_media_id": third}); r.Status != 422 {
		t.Fatalf("bad name with a photo: %d", r.Status)
	}
	if e.avatarKey(t, kiki) != avatarPrefix+next+".jpg" || e.hasObject(avatarPrefix+third+".jpg") {
		t.Fatalf("a refused save changed the photo or left a copy")
	}
}

func TestProfilePhotoReplacesASignInPictureAndTheSeedsStaysShared(t *testing.T) {
	e := srSetup(t)
	kiki := e.user(t, "kiki")

	// A sign-in picture is an absolute URL: replacing or removing it deletes nothing.
	e.exec(t, `UPDATE account SET avatar_url = 'https://lh3.googleusercontent.com/a/kiki' WHERE id = $1`, kiki.AccountID)
	id := e.squarePhoto(t, kiki)
	if r := e.setPhoto(t, kiki, id); r.Status != 200 || e.avatarKey(t, kiki) != avatarPrefix+id+".jpg" {
		t.Fatalf("replace a sign-in picture: %d %s", r.Status, r.Raw)
	}
	e.exec(t, `UPDATE account SET avatar_url = 'https://lh3.googleusercontent.com/a/kiki' WHERE id = $1`, kiki.AccountID)
	if r := e.setPhoto(t, kiki, nil); r.Status != 200 || r.json(t)["avatar_url"] != nil {
		t.Fatalf("remove a sign-in picture: %d %s", r.Status, r.Raw)
	}

	// The seed's pictures are shared files: replacing one leaves the file.
	seed := "apparule/test/media/seed/avatars/kiki.jpg"
	e.store.objects[seed] = []byte("seed")
	e.exec(t, `UPDATE account SET avatar_url = $2 WHERE id = $1`, kiki.AccountID, seed)
	if r := e.setPhoto(t, kiki, e.squarePhoto(t, kiki)); r.Status != 200 {
		t.Fatalf("replace a seed picture: %d %s", r.Status, r.Raw)
	}
	if !e.hasObject(seed) {
		t.Fatal("replacing a seed picture deleted the shared file")
	}
}

func TestProfilePhotoAnswersAMalformedFieldWithoutChangingAnything(t *testing.T) {
	e := srSetup(t)
	kiki := e.user(t, "kiki")
	r := e.call(t, kiki, "PATCH", "/api/v1/me", `{"avatar_media_id": {"x": 1}}`)
	if r.Status != 422 || r.errCode(t) != "validation_failed" {
		t.Fatalf("an object as the media id: %d %s", r.Status, r.Raw)
	}
}

// squareUpload is a ready, square upload of another kind.
func (e *srEnv) squareUpload(t *testing.T, who *service.Principal, kind string) string {
	t.Helper()
	id := e.upload(t, who, kind, 0)
	e.exec(t, `UPDATE media SET width = 1024, height = 1024 WHERE id = $1`, id)
	return id
}
