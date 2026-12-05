package model

import "time"

// AccountRef is the short account form of the social set (openapi AccountRef).
type AccountRef struct {
	ID          string  `json:"id"`
	Username    string  `json:"username"`
	DisplayName string  `json:"display_name"`
	AvatarURL   *string `json:"avatar_url"`
	IsDesigner  bool    `json:"is_designer"`
	Verified    bool    `json:"verified"`
}

// RepostedBy is the Following attribution: one followed name and how many
// other followed accounts reposted too (C43).
type RepostedBy struct {
	Account AccountRef `json:"account"`
	Others  int        `json:"others"`
}

// Sponsored marks a feed card that is an ad (D77); the ads domain fills it.
type Sponsored struct {
	ServeID    string     `json:"serve_id"`
	Label      string     `json:"label"`
	Advertiser AccountRef `json:"advertiser"`
	CTA        string     `json:"cta,omitempty"`
	ExpiresAt  time.Time  `json:"expires_at"`
}

// Playback is a Reel's playback as the feed knows it: state and poster. The
// signed manifest is the stories-reels domain's.
type Playback struct {
	State     string  `json:"state"`
	PosterURL *string `json:"poster_url,omitempty"`
}

// FeedItem is a post, a Reel or a sponsored card on a feed or a Reposts tab.
type FeedItem struct {
	Post
	Kind        string      `json:"kind"`
	DurationMS  *int        `json:"duration_ms,omitempty"`
	ViewCount   int         `json:"view_count"`
	RepostCount int         `json:"repost_count"`
	Reposted    bool        `json:"reposted"`
	RepostedBy  *RepostedBy `json:"reposted_by,omitempty"`
	Playback    *Playback   `json:"playback,omitempty"`
	Sponsored   *Sponsored  `json:"sponsored,omitempty"`
	// PosterKey is the stored poster until the response is signed.
	PosterKey *string `json:"-"`
}

// RepostState is the answer of POST and DELETE /posts/{id}/repost.
type RepostState struct {
	Reposted    bool `json:"reposted"`
	RepostCount int  `json:"repost_count"`
}

// BlockedAccount is one row of GET /blocks.
type BlockedAccount struct {
	Account   AccountRef `json:"account"`
	BlockedAt time.Time  `json:"blocked_at"`
}

// QueuePreview is the subject as staff see it. Message and conversation
// reports carry only the evidence hold (flows/trust-safety.md §2).
type QueuePreview struct {
	Text           string         `json:"text"`
	ThumbURL       *string        `json:"thumb_url"`
	AuthorUsername *string        `json:"author_username"`
	Messages       []EvidenceLine `json:"messages,omitempty"`
}

// EvidenceLine is one held message: the reported one and the lines around it.
type EvidenceLine struct {
	ID        string    `json:"id"`
	Sender    *string   `json:"sender"`
	Kind      string    `json:"kind"`
	Body      *string   `json:"body"`
	Reported  bool      `json:"reported"`
	CreatedAt time.Time `json:"created_at"`
}
