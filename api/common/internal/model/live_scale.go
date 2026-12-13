package model

import "time"

// LiveLoad is how the room is degrading under its audience: the chat's mode and
// how often a client polls it.
type LiveLoad struct {
	// Level is normal, busy, heavy or overflow.
	Level string `json:"level"`
	// Chat is open, followers (followers and ticket holders post), or closed (the host only).
	Chat           string `json:"chat"`
	PollCommentsMS int    `json:"poll_comments_ms"`
	// ReactionBatchMS is how long a client gathers taps before it sends them.
	ReactionBatchMS int `json:"reaction_batch_ms"`
	// SlowModeS is the slow mode in force: the host's, raised to the level's floor.
	SlowModeS int `json:"slow_mode_s"`
}

// LiveScale is the part of a stream the scale work adds to GET /live/{id}.
type LiveScale struct {
	Access         string   `json:"access"`
	AutoHighlights bool     `json:"auto_highlights"`
	PlaybackKind   string   `json:"playback_kind"`
	CurrentLookID  *string  `json:"current_look_id"`
	Load           LiveLoad `json:"load"`
}

// LiveLook is one look of a stream's running order.
type LiveLook struct {
	ID         string     `json:"id"`
	PostID     string     `json:"post_id"`
	Position   int        `json:"position"`
	ShownAt    *time.Time `json:"shown_at"`
	Current    bool       `json:"current"`
	Caption    string     `json:"caption"`
	CoverURL   *string    `json:"cover_url"`
	Designer   PersonRef  `json:"designer"`
	PriceMinor *int64     `json:"price_minor"`
	Currency   *string    `json:"currency"`
	// Orderable is true when the look has a price, so Order This is offered.
	Orderable bool `json:"orderable"`
	// TryOnReady is true when the look has a garment to try on.
	TryOnReady bool `json:"try_on_ready"`

	CoverKey *string `json:"-"`
}

// LiveHighlight is a clip of a stream.
type LiveHighlight struct {
	ID        string    `json:"id"`
	Source    string    `json:"source"`
	StartS    int       `json:"start_s"`
	EndS      int       `json:"end_s"`
	Caption   string    `json:"caption"`
	Status    string    `json:"status"`
	PostID    *string   `json:"post_id"`
	CreatedAt time.Time `json:"created_at"`
}
