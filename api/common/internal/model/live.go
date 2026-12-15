package model

import "time"

// PersonRef is the compact person every social payload carries.
type PersonRef struct {
	ID          string  `json:"id"`
	Username    string  `json:"username"`
	DisplayName string  `json:"display_name"`
	AvatarURL   *string `json:"avatar_url"`
	IsDesigner  bool    `json:"is_designer"`
	Verified    bool    `json:"verified"`
	// PressVerified and BuyerVerified are the staff-checked press and buyer badges.
	PressVerified bool `json:"press_verified,omitempty"`
	BuyerVerified bool `json:"buyer_verified,omitempty"`
}

type EventVenue struct {
	Name    string `json:"name"`
	City    string `json:"city"`
	Country string `json:"country"`
}

type LivePlayback struct {
	ManifestURL string `json:"manifest_url"`
	// Unavailable is set on a test stream, whose manifest sits on a reserved .example host that no player can reach.
	Unavailable bool `json:"unavailable,omitempty"`
}

// LiveJoin is the answer to POST /live/{id}/join: the playback a viewer may watch.
type LiveJoin struct {
	Playback *LivePlayback `json:"playback,omitempty"`
	// PlaybackKind is hls or ll_hls; Load is the room's degrade state when the viewer joined.
	PlaybackKind string   `json:"playback_kind,omitempty"`
	Load         LiveLoad `json:"load"`
}

// LiveStream is GET /live/{id} and the rows of GET /live.
type LiveStream struct {
	ID                string        `json:"id"`
	Host              PersonRef     `json:"host"`
	Title             string        `json:"title"`
	Status            string        `json:"status"`
	CoverURL          *string       `json:"cover_url"`
	EventID           *string       `json:"event_id"`
	ScheduledAt       *time.Time    `json:"scheduled_at"`
	StartedAt         *time.Time    `json:"started_at"`
	Viewers           int           `json:"viewers"`
	Followed          bool          `json:"followed"`
	Playback          *LivePlayback `json:"playback,omitempty"`
	CommentsSlowModeS int           `json:"comments_slow_mode_s"`
	// CommentsEnabled is false when the host turned the chat off; LookPostID is the look pinned to the live.
	CommentsEnabled bool    `json:"comments_enabled"`
	LookPostID      *string `json:"look_post_id"`
	// Reactions are the running totals by kind (heart, applause, fire) while the stream is live.
	Reactions map[string]int `json:"reactions,omitempty"`
	LiveScale

	CoverKey *string `json:"-"`
}

type LiveIngest struct {
	URL       string `json:"url"`
	StreamKey string `json:"stream_key"`
	// SRTURL and WebRTCURL are the crew's SRT address and the phone's WHIP address, when the provider has them.
	SRTURL    string `json:"srt_url,omitempty"`
	WebRTCURL string `json:"webrtc_url,omitempty"`
}

type LiveComment struct {
	ID        string    `json:"id"`
	Author    PersonRef `json:"author"`
	Body      string    `json:"body"`
	Pinned    bool      `json:"pinned"`
	CreatedAt time.Time `json:"created_at"`
}

type LiveReplay struct {
	State  string  `json:"state"`
	PostID *string `json:"post_id"`
	// Hidden is true while the host has hidden the published replay from viewers.
	Hidden bool `json:"hidden"`
}

type LiveSummary struct {
	Status       string     `json:"status"`
	StartedAt    time.Time  `json:"started_at"`
	EndedAt      time.Time  `json:"ended_at"`
	DurationS    int        `json:"duration_s"`
	PeakViewers  int        `json:"peak_viewers"`
	UniqueViewer int        `json:"unique_viewers"`
	CommentCount int        `json:"comment_count"`
	HeartCount   int        `json:"heart_count"`
	NewFollowers int        `json:"new_followers"`
	Replay       LiveReplay `json:"replay"`
}

type ReplayPlayback struct {
	State       string  `json:"state"`
	ManifestURL *string `json:"manifest_url,omitempty"`
	PosterURL   *string `json:"poster_url,omitempty"`
	ErrorCode   *string `json:"error_code,omitempty"`

	HLSPrefix *string `json:"-"`
	PosterKey *string `json:"-"`
}

// ReplayReel is the part of the Reel payload a replay carries (api.md §2.7).
type ReplayReel struct {
	ID           string         `json:"id"`
	Kind         string         `json:"kind"`
	Designer     PersonRef      `json:"designer"`
	Caption      string         `json:"caption"`
	StyleTags    []string       `json:"style_tags"`
	DurationMS   int            `json:"duration_ms"`
	Playback     ReplayPlayback `json:"playback"`
	LikeCount    int            `json:"like_count"`
	CommentCount int            `json:"comment_count"`
	RepostCount  int            `json:"repost_count"`
	SaveCount    int            `json:"save_count"`
	ShareCount   int            `json:"share_count"`
	ViewCount    int            `json:"view_count"`
	Liked        bool           `json:"liked"`
	Saved        bool           `json:"saved"`
	Reposted     bool           `json:"reposted"`
	CreatedAt    time.Time      `json:"created_at"`
	// HostHidden is true while the host has hidden the replay; only the host reads it then.
	HostHidden bool `json:"host_hidden"`
}

type LiveList struct {
	Now        []LiveStream `json:"now"`
	Upcoming   []LiveStream `json:"upcoming"`
	Replays    []ReplayReel `json:"replays"`
	NextCursor *string      `json:"next_cursor"`
}

type FashionWeekRef struct {
	ID   string `json:"id"`
	Slug string `json:"slug"`
	Name string `json:"name"`
}

type EventRsvp struct {
	State  string `json:"state"`
	Remind bool   `json:"remind"`
}

type EventLive struct {
	StreamID string `json:"stream_id"`
	Status   string `json:"status"`
	// Access is who may watch: "free", or "ticketed" for ticket holders only.
	// An app that may not sell a ticket opening the stream reads it (iOS).
	Access string `json:"access,omitempty"`
	// ReplayPostID is the published replay this viewer may watch, once the stream has ended.
	ReplayPostID *string `json:"replay_post_id,omitempty"`
}

// Event is the event page and the rows of GET /events.
type Event struct {
	ID              string          `json:"id"`
	Kind            string          `json:"kind"`
	Title           string          `json:"title"`
	Description     string          `json:"description"`
	CoverURL        *string         `json:"cover_url"`
	StartsAt        time.Time       `json:"starts_at"`
	EndsAt          time.Time       `json:"ends_at"`
	Timezone        string          `json:"timezone"`
	Venue           *EventVenue     `json:"venue,omitempty"`
	Online          bool            `json:"online"`
	Host            *PersonRef      `json:"host,omitempty"`
	FashionWeek     *FashionWeekRef `json:"fashion_week,omitempty"`
	Status          string          `json:"status"`
	GoingCount      int             `json:"going_count"`
	InterestedCount int             `json:"interested_count"`
	MyRsvp          *EventRsvp      `json:"my_rsvp,omitempty"`
	Live            *EventLive      `json:"live,omitempty"`
	ShareURL        string          `json:"share_url"`
	// IsHost is true for the host reading the page; HostFollowed when the reader follows the host.
	IsHost       bool `json:"is_host,omitempty"`
	HostFollowed bool `json:"host_followed,omitempty"`
	// GuestListVisible is the host's choice to show who is coming to people who hold a ticket or an RSVP (off until the host turns it on);
	// CanSeeGuestList is whether this reader may open that list: the host, or a holder when it is on.
	GuestListVisible bool `json:"guest_list_visible"`
	CanSeeGuestList  bool `json:"can_see_guest_list"`
	// PressKitPublished is whether the event's press kit is published, so a
	// reader who is not the host is offered it (and asks for it) only then: an
	// unpublished kit is the host's and answers 404 to everyone else.
	PressKitPublished bool `json:"press_kit_published"`

	// Ticketing is null when the event sells no tickets; Lineup is the accepted invitees; MyInvite is the reading designer's invite.
	Ticketing *EventTicketing `json:"ticketing"`
	Lineup    []PersonRef     `json:"lineup"`
	MyInvite  *EventMyInvite  `json:"my_invite"`

	CoverKey *string `json:"-"`
	// Holds is whether the reader has an RSVP or a ticket.
	Holds bool `json:"-"`
	// HostAccountID and CreatedBy decide who may read a draft and edit.
	HostAccountID *string `json:"-"`
	CreatedBy     *string `json:"-"`
	Hidden        bool    `json:"-"`
	HostSuspended bool    `json:"-"`
}

type Attendee struct {
	Account   PersonRef `json:"account"`
	State     string    `json:"state"`
	CreatedAt time.Time `json:"created_at"`
	// Followed is true when the host reading the list follows this designer.
	Followed bool `json:"followed"`
	// City is where the person says they live, when they said.
	City string `json:"city,omitempty"`
}

type FashionWeek struct {
	ID        string `json:"id"`
	Slug      string `json:"slug"`
	Name      string `json:"name"`
	City      string `json:"city"`
	Country   string `json:"country"`
	StartsOn  string `json:"starts_on"`
	EndsOn    string `json:"ends_on"`
	SourceURL string `json:"source_url"`
	// CoverURL is a signed picture of the week, null until staff add one.
	CoverURL *string `json:"cover_url"`
	// Pictures are the week's show pictures in strip order (runway, front row,
	// photographers' pit, backstage); only the week's own page carries them.
	Pictures []FashionWeekPicture `json:"pictures,omitempty"`
	Events   []Event              `json:"events,omitempty"`
	// EventCount is the week's published events; RunwayCount is the ones with a live stream.
	EventCount  int `json:"event_count"`
	RunwayCount int `json:"runway_count"`

	CoverKey *string `json:"-"`
}

// FashionWeekPicture is one picture of a week's strip, signed for the response.
type FashionWeekPicture struct {
	Kind string `json:"kind"`
	URL  string `json:"url"`

	Key string `json:"-"`
}

// FashionWeekPictureKinds are the strip's slots in order.
var FashionWeekPictureKinds = []string{"runway", "front_row", "pit", "backstage"}
