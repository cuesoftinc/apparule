package repository

import (
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// The Queue functions are the reads a request sends together in one Pipeline.Send: each queues its statements on
// b, and what it returns (or the pointer it was given) holds the answer once that Send has returned without error.
// Every statement is keyed by what the caller already holds, never by another queued statement's answer.

// QueueIDs queues a statement whose rows are one text id each.
func QueueIDs(b *pgx.Batch, out *[]string, sql string, args ...any) {
	b.Queue(sql, args...).Query(func(rows pgx.Rows) error {
		list, err := collect(rows, func(r pgx.Row) (*string, error) {
			var s string
			return &s, r.Scan(&s)
		})
		*out = list
		return err
	})
}

// QueueFollowingIDs queues FollowingIDs.
func QueueFollowingIDs(b *pgx.Batch, out *[]string, viewerID string, max int) {
	QueueIDs(b, out, followingSQL, viewerID, max)
}

// QueueForYouIDs queues ForYouIDs.
func QueueForYouIDs(b *pgx.Batch, out *[]string, viewerID string, max int) {
	QueueIDs(b, out, forYouSQL, viewerID, max)
}

// QueueNotInterested queues the read of WithoutNotInterested; the returned func filters list once the batch has run.
func QueueNotInterested(b *pgx.Batch, viewerID string, list []string) func() []string {
	var hidden []string
	if len(list) > 0 {
		QueueIDs(b, &hidden, notInterestedInSQL, viewerID, list)
	}
	return func() []string { return without(list, hidden) }
}

// QueueLoadSnapshot queues LoadSnapshot; found is false for a snapshot that is gone, expired or someone else's.
func QueueLoadSnapshot(b *pgx.Batch, out *[]string, found *bool, id, accountID, fingerprint string) {
	b.Queue(loadSnapshotSQL, id, accountID, fingerprint).Query(func(rows pgx.Rows) error {
		defer rows.Close()
		if rows.Next() {
			*found = true
			if err := rows.Scan(out); err != nil {
				return err
			}
		}
		return rows.Err()
	})
}

// QueueSaveSnapshot queues SaveSnapshot.
func QueueSaveSnapshot(b *pgx.Batch, out *string, accountID, fingerprint string, postIDs []string) {
	b.Queue(saveSnapshotSQL, accountID, fingerprint, postIDs).QueryRow(func(r pgx.Row) error { return r.Scan(out) })
}

// QueuePostsByIDs queues PostsByIDs as three statements keyed by ids (the posts, their pictures and their model
// tags); the returned func gives the visible posts in ids' order once the batch has run.
func QueuePostsByIDs(b *pgx.Batch, viewerID string, ids []string, url MediaURL) func() []model.Post {
	if len(ids) == 0 {
		return func() []model.Post { return []model.Post{} }
	}
	parts := queuePostParts(b, postsByIDsSQL, viewerID, ids, ids, url)
	return func() []model.Post { return inOrder(parts(), ids) }
}

// QueueGetPost queues GetPost; the returned func answers ErrNotFound for a post the viewer may not see. postID must
// be a UUID (IsUUID): a malformed one fails the whole batch.
func QueueGetPost(b *pgx.Batch, viewerID, postID string, url MediaURL) func() (*model.Post, error) {
	parts := queuePostParts(b, getPostSQL, viewerID, postID, []string{postID}, url)
	return func() (*model.Post, error) {
		posts := parts()
		if len(posts) == 0 {
			return nil, ErrNotFound
		}
		return &posts[0], nil
	}
}

// queuePostParts queues a postCols read ($1 the viewer, $2 key) with the pictures and model tags of ids.
func queuePostParts(b *pgx.Batch, sql, viewerID string, key any, ids []string, url MediaURL) func() []model.Post {
	var posts []model.Post
	var media []model.PostMedia
	var tags map[string][]model.PersonRef
	b.Queue(sql, viewerID, key).Query(func(rows pgx.Rows) (err error) {
		posts, err = scanPostRows(rows)
		return err
	})
	b.Queue(postMediaSQL, ids).Query(func(rows pgx.Rows) (err error) {
		media, err = scanPostMedia(rows, url)
		return err
	})
	b.Queue(modelTagsSQL, ids).Query(func(rows pgx.Rows) (err error) {
		tags, err = scanModelTags(rows)
		return err
	})
	return func() []model.Post {
		attachPostParts(posts, media, tags)
		return posts
	}
}

// QueueFeedMeta queues FeedMetaFor.
func QueueFeedMeta(b *pgx.Batch, out *map[string]FeedMeta, viewerID string, ids []string) {
	*out = map[string]FeedMeta{}
	if len(ids) == 0 {
		return
	}
	b.Queue(feedMetaSQL, viewerID, ids).Query(func(rows pgx.Rows) (err error) {
		*out, err = scanFeedMeta(rows)
		return err
	})
}

// QueueRepostedByFollowed queues RepostedByFollowed.
func QueueRepostedByFollowed(b *pgx.Batch, out *map[string]*model.RepostedBy, viewerID string, ids []string) {
	*out = map[string]*model.RepostedBy{}
	if len(ids) == 0 {
		return
	}
	b.Queue(repostedByFollowedSQL, viewerID, ids).Query(func(rows pgx.Rows) (err error) {
		*out, err = scanRepostedBy(rows)
		return err
	})
}

// QueuePostKind queues PostKind; kind stays empty for a post that does not exist.
func QueuePostKind(b *pgx.Batch, kind *string, id string) {
	b.Queue(postKindSQL, id).Query(func(rows pgx.Rows) error {
		defer rows.Close()
		if rows.Next() {
			if err := rows.Scan(kind); err != nil {
				return err
			}
		}
		return rows.Err()
	})
}

// QueueGetReel queues GetReel; the returned func answers ErrNotFound for a Reel the viewer may not see.
func QueueGetReel(b *pgx.Batch, viewerID, id string) func() (*model.Reel, error) {
	var list []model.Reel
	b.Queue(getReelSQL, viewerID, id).Query(func(rows pgx.Rows) (err error) {
		list, err = scanReels(rows)
		return err
	})
	return func() (*model.Reel, error) {
		if len(list) == 0 {
			return nil, ErrNotFound
		}
		return &list[0], nil
	}
}

// QueueNearbyHome queues the read of the viewer's home for near_me ranking: their profile location when their
// "Use My City for Nearby Recommendations" switch is on, else nil.
func QueueNearbyHome(b *pgx.Batch, home **model.Location, accountID string) {
	b.Queue(accountSQL, accountID).QueryRow(func(r pgx.Row) error {
		a, err := scanAccount(r)
		if err != nil {
			return translate(err)
		}
		if a.PrivacyPrefs.NearbyRecommendations {
			*home = a.ProfileLocation
		}
		return nil
	})
}
