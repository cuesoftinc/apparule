package model

import "time"

// Sponsored marks a feed card that is an ad (D77); the ads domain fills it.
type Sponsored struct {
	ServeID    string     `json:"serve_id"`
	Label      string     `json:"label"`
	Advertiser AccountRef `json:"advertiser"`
	CTA        string     `json:"cta,omitempty"`
	ExpiresAt  time.Time  `json:"expires_at"`
	// Kind is the creative's kind, promoted_post or story_ad; the client
	// draws the card from it, the post id, the media and the headline.
	Kind     string `json:"kind,omitempty"`
	PostID   string `json:"post_id,omitempty"`
	MediaURL string `json:"media_url,omitempty"`
	Headline string `json:"headline,omitempty"`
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
	// ManifestKey is a ready Reel's master playlist until the response is signed.
	ManifestKey string `json:"-"`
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
	// ConversationKind is direct or group on a conversation report: a group
	// report offers remove_member.
	ConversationKind *string `json:"conversation_kind,omitempty"`
	// Frames are signed addresses of the live frames held with a live report,
	// the last three the gate scored, oldest first.
	Frames    []string `json:"frames,omitempty"`
	FrameKeys []string `json:"-"`
}

// EvidenceLine is one held message: the reported one and the lines around it.
type EvidenceLine struct {
	ID        string    `json:"id"`
	Sender    *string   `json:"sender"`
	Kind      string    `json:"kind"`
	Body      *string   `json:"body"`
	Reported  bool      `json:"reported"`
	CreatedAt time.Time `json:"created_at"`
	// SharedRef is the look, Reel or story a shared message pointed to, kept
	// for staff after the message is removed.
	SharedRef *SharedRef `json:"shared_ref,omitempty"`
}
