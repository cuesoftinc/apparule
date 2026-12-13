package model

import "time"

type LastMessage struct {
	Preview  string    `json:"preview"`
	At       time.Time `json:"at"`
	SenderID *string   `json:"sender_id,omitempty"`
	Kind     string    `json:"kind"`
}

type Price struct {
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
}

// OrderCard is on kind order Inbox rows only, never on a direct conversation (D71).
type OrderCard struct {
	RequestID   string  `json:"request_id"`
	OrderNumber string  `json:"order_number"`
	ThumbURL    *string `json:"thumb_url,omitempty"`
	Status      string  `json:"status"`
	StatusLabel string  `json:"status_label"`
	Price       *Price  `json:"price,omitempty"`
}

type InboxItem struct {
	Kind         string       `json:"kind"`
	ID           string       `json:"id"`
	Title        string       `json:"title"`
	AvatarURL    *string      `json:"avatar_url"`
	Participants []AccountRef `json:"participants"`
	LastMessage  *LastMessage `json:"last_message"`
	Unread       int          `json:"unread"`
	Muted        bool         `json:"muted"`
	Order        *OrderCard   `json:"order,omitempty"`
}

type UnreadCounts struct {
	Primary  int `json:"primary"`
	Requests int `json:"requests"`
}

type Recipient struct {
	Account    AccountRef `json:"account"`
	FollowsYou bool       `json:"follows_you"`
	YouFollow  bool       `json:"you_follow"`
}

type ConversationMember struct {
	Account AccountRef `json:"account"`
	Role    string     `json:"role"`
	State   string     `json:"state"`
}

type ConversationRequest struct {
	From  AccountRef `json:"from"`
	State string     `json:"state"`
}

type Conversation struct {
	ID         string               `json:"id"`
	Kind       string               `json:"kind"`
	Title      *string              `json:"title"`
	Members    []ConversationMember `json:"members"`
	MutedUntil *time.Time           `json:"muted_until"`
	Request    *ConversationRequest `json:"request,omitempty"`
	Locked     bool                 `json:"locked"`
	CreatedAt  time.Time            `json:"created_at"`
}

type SharedRef struct {
	Type      string `json:"type"`
	ID        string `json:"id"`
	Available *bool  `json:"available,omitempty"`
}

type ChatMessage struct {
	ID             string      `json:"id"`
	ConversationID string      `json:"conversation_id"`
	Sender         *AccountRef `json:"sender,omitempty"`
	Kind           string      `json:"kind"`
	Body           *string     `json:"body"`
	ImageURL       *string     `json:"image_url,omitempty"`
	// Attachments are the message's photos in order; ImageURL is the first.
	Attachments []MessageAttachment `json:"attachments,omitempty"`
	SharedRef   *SharedRef          `json:"shared_ref,omitempty"`
	Reaction    *string             `json:"reaction,omitempty"`
	Reactions   []ReactionCount     `json:"reactions,omitempty"`
	MyReaction  *string             `json:"my_reaction,omitempty"`
	ReplyToID   *string             `json:"reply_to_id"`
	// ReplyTo is the quoted message, read for the viewer at the time of reading.
	ReplyTo   *ReplyQuote `json:"reply_to,omitempty"`
	CreatedAt time.Time   `json:"created_at"`
	Deleted   bool        `json:"deleted"`
}

// MessageAttachment is one photo of a message, with a signed URL.
type MessageAttachment struct {
	ID  string `json:"id"`
	URL string `json:"url"`
}

// ReplyQuote is a short copy of the message a reply answers.
type ReplyQuote struct {
	ID      string      `json:"id"`
	Sender  *AccountRef `json:"sender,omitempty"`
	Kind    string      `json:"kind"`
	Preview string      `json:"preview"`
	Deleted bool        `json:"deleted"`
}

// ReactionCount is one emoji and how many members left it on a message.
type ReactionCount struct {
	Emoji string `json:"emoji"`
	Count int    `json:"count"`
}

type RealtimeTicket struct {
	URL       string    `json:"url"`
	Ticket    string    `json:"ticket"`
	ExpiresAt time.Time `json:"expires_at"`
}

// UnderReviewItem is one of the caller's own items held back for a person to
// check; the app reads the stage as step of steps.
type UnderReviewItem struct {
	ID   string `json:"id"`
	Kind string `json:"kind"`
	// Title is the item's own words (a story's text); empty when it has none.
	Title    string    `json:"title"`
	PostedAt time.Time `json:"posted_at"`
	ThumbURL *string   `json:"thumb_url"`
	Step     int       `json:"step"`
	Steps    int       `json:"steps"`
	ThumbKey *string   `json:"-"`
}

// RestrictionReview answers Ask for Review on a messaging restriction.
type RestrictionReview struct {
	Status  string    `json:"status"`
	AskedAt time.Time `json:"asked_at"`
}
