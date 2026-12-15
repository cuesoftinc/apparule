package model

import "time"

// The shapes of the stories and Reels routes (docs/api/openapi.yaml schemas
// AccountRef, Money, Story, StoryTrayItem, StoryViewer, Reel, Playback).

// AccountRef is who a story, a Reel or a viewer row belongs to.
type AccountRef struct {
	ID          string  `json:"id"`
	Username    string  `json:"username"`
	DisplayName string  `json:"display_name"`
	AvatarURL   *string `json:"avatar_url"`
	IsDesigner  bool    `json:"is_designer"`
	Verified    bool    `json:"verified"`
}

// MoneyAny is an amount in any ISO 4217 currency, in minor units (C37).
type MoneyAny struct {
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
}

type StoryMedia struct {
	URL        string  `json:"url"`
	PosterURL  *string `json:"poster_url,omitempty"`
	Width      int     `json:"width"`
	Height     int     `json:"height"`
	DurationMS *int    `json:"duration_ms,omitempty"`

	// Object keys, signed once the transaction has closed.
	Key       string  `json:"-"`
	PosterKey *string `json:"-"`
}

// StoryLook is the tagged look; its price is in its own currency.
type StoryLook struct {
	PostID   string      `json:"post_id"`
	Caption  string      `json:"caption,omitempty"`
	Price    *MoneyAny   `json:"price,omitempty"`
	Designer *AccountRef `json:"designer,omitempty"`
}

type Story struct {
	ID          string     `json:"id"`
	Author      AccountRef `json:"author"`
	Kind        string     `json:"kind"`
	Media       StoryMedia `json:"media"`
	Audience    string     `json:"audience"`
	TextOverlay *string    `json:"text_overlay"`
	Look        *StoryLook `json:"look,omitempty"`
	Seen        bool       `json:"seen"`
	ViewCount   *int       `json:"view_count,omitempty"`
	CreatedAt   time.Time  `json:"created_at"`
	ExpiresAt   time.Time  `json:"expires_at"`
	UnderReview bool       `json:"under_review,omitempty"`
}

type StoryTrayItem struct {
	Account  AccountRef `json:"account"`
	Unseen   bool       `json:"unseen"`
	LatestAt time.Time  `json:"latest_at"`
	HasLive  bool       `json:"has_live,omitempty"`
	Own      bool       `json:"own,omitempty"`
	// Sponsored is set on the story ad group the ads domain places in the
	// tray; the group has no stories of its own to fetch.
	Sponsored *Sponsored `json:"sponsored,omitempty"`
}

type StoryViewer struct {
	Account  AccountRef `json:"account"`
	ViewedAt time.Time  `json:"viewed_at"`
	Reaction *string    `json:"reaction"`
	Replied  bool       `json:"replied"`
}

type Playback struct {
	State       string  `json:"state"`
	ManifestURL string  `json:"manifest_url,omitempty"`
	PosterURL   string  `json:"poster_url,omitempty"`
	ErrorCode   *string `json:"error_code,omitempty"`
}

type RepostedBy struct {
	Account AccountRef `json:"account"`
	Others  int        `json:"others"`
}

// Reel is a post of kind reel or replay.
type Reel struct {
	ID           string      `json:"id"`
	Kind         string      `json:"kind"`
	Designer     AccountRef  `json:"designer"`
	Caption      string      `json:"caption"`
	StyleTags    []string    `json:"style_tags"`
	Price        *MoneyAny   `json:"price,omitempty"`
	DurationMS   int         `json:"duration_ms"`
	Playback     Playback    `json:"playback"`
	LikeCount    int         `json:"like_count"`
	CommentCount int         `json:"comment_count"`
	RepostCount  int         `json:"repost_count"`
	SaveCount    int         `json:"save_count"`
	ShareCount   int         `json:"share_count"`
	ViewCount    int         `json:"view_count"`
	Liked        bool        `json:"liked"`
	Saved        bool        `json:"saved"`
	Reposted     bool        `json:"reposted"`
	RepostedBy   *RepostedBy `json:"reposted_by,omitempty"`
	CreatedAt    time.Time   `json:"created_at"`
	// TryOnReady is true when the look has a garment to try on (the Try On pill).
	TryOnReady bool `json:"try_on_ready"`
	// HostHidden is true while the host has hidden the replay; only the host reads it then.
	HostHidden bool `json:"host_hidden"`

	// Object keys, signed once the transaction has closed.
	PosterKey   string `json:"-"`
	ManifestKey string `json:"-"`
}

// StoryReplyMessage is the conversation message a story reply returns
// (openapi Message).
type StoryReplyMessage struct {
	ID             string          `json:"id"`
	ConversationID string          `json:"conversation_id"`
	Sender         *AccountRef     `json:"sender,omitempty"`
	Kind           string          `json:"kind"`
	Body           *string         `json:"body"`
	SharedRef      *StorySharedRef `json:"shared_ref,omitempty"`
	Reaction       *string         `json:"reaction,omitempty"`
	ReplyToID      *string         `json:"reply_to_id"`
	CreatedAt      time.Time       `json:"created_at"`
	Deleted        bool            `json:"deleted"`
}

type StorySharedRef struct {
	Type      string `json:"type"`
	ID        string `json:"id"`
	Available *bool  `json:"available,omitempty"`
}
