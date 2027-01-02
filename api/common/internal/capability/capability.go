// Package capability says which optional parts of the platform this
// deployment runs, derived once from configuration and never from a client
// claim. A part that is not deployed answers with the typed error from
// service.CapabilityUnavailable instead of hanging or failing with a 500. The
// one client input is StoreHeader, and it can only turn buying promotion off.
package capability

import "strings"

// Name is a capability's stable wire name.
type Name string

const (
	UploadsImages Name = "uploads_images"
	UploadsVideo  Name = "uploads_video"
	Reels         Name = "reels"
	Live          Name = "live"
	AdsMedia      Name = "ads_media"
	Realtime      Name = "realtime"
	BuyPromotion  Name = "buy_promotion"
	// TryOnRender is the photo-realistic picture of the shopper wearing a
	// look (POST /posts/{id}/try-on/render); on when TRYON_RENDER is on.
	// BodyViews is the rendered views of a person's own body; no service
	// stores them yet, so it is off on every deployment.
	TryOnRender Name = "try_on_render"
	BodyViews   Name = "body_views"
	// TryOn3D is fitting a shopper's own 3D body to a look's 3D garment
	// (POST /posts/{id}/try-on/fit); on where TRYON_URL names the worker.
	TryOn3D Name = "try_on_3d"
	// PressBuyers is the verified press and buyer accounts, their press kits, wholesale orders and samples; on wherever these routes are served.
	PressBuyers Name = "press_buyers"
)

// StoreHeader names the app store a native build was published through
// (app_store or play); a browser sends none.
const StoreHeader = "X-Apparule-Store"

// HandlesHeader lists, comma-separated, the newer answers a client can act
// on. A client that sends none (an app built before it) keeps the older
// answer: an account that never chose its body gets a portrait guessed from
// its measurement set instead of 409 body_choice_required.
const HandlesHeader = "X-Apparule-Handles"

// AnswerBodyChoiceRequired is the HandlesHeader entry of a client that asks
// which body to show when a portrait answers 409 body_choice_required.
const AnswerBodyChoiceRequired = "body_choice_required"

// AnswerTermsUpdate is the HandlesHeader entry of a client that lists the
// terms_update notice and opens its full text; any other client gets the row
// as a kind it knows.
const AnswerTermsUpdate = "terms_update"

// Handles reports whether a HandlesHeader value lists answer.
func Handles(header, answer string) bool {
	for _, part := range strings.Split(header, ",") {
		if strings.EqualFold(strings.TrimSpace(part), answer) {
			return true
		}
	}
	return false
}

// Report is GET /api/v1/capabilities: booleans only, no settings.
type Report struct {
	UploadsImages bool `json:"uploads_images"`
	UploadsVideo  bool `json:"uploads_video"`
	Reels         bool `json:"reels"`
	Live          bool `json:"live"`
	AdsMedia      bool `json:"ads_media"`
	Realtime      bool `json:"realtime"`
	BuyPromotion  bool `json:"buy_promotion"`
	TryOnRender   bool `json:"try_on_render"`
	BodyViews     bool `json:"body_views"`
	TryOn3D       bool `json:"try_on_3d"`
	PressBuyers   bool `json:"press_buyers"`
}

// All is every capability on: tests, fakes and a stack that runs everything.
func All() Report {
	return Report{UploadsImages: true, UploadsVideo: true, Reels: true, Live: true, AdsMedia: true, Realtime: true, TryOnRender: true, BodyViews: true, BuyPromotion: true, TryOn3D: true, PressBuyers: true}
}

// Has reports whether n is on.
func (r Report) Has(n Name) bool {
	switch n {
	case UploadsImages:
		return r.UploadsImages
	case UploadsVideo:
		return r.UploadsVideo
	case Reels:
		return r.Reels
	case Live:
		return r.Live
	case AdsMedia:
		return r.AdsMedia
	case Realtime:
		return r.Realtime
	case BuyPromotion:
		return r.BuyPromotion
	case TryOnRender:
		return r.TryOnRender
	case BodyViews:
		return r.BodyViews
	case TryOn3D:
		return r.TryOn3D
	case PressBuyers:
		return r.PressBuyers
	}
	return false
}

// Message is the plain sentence a client may show when n is off.
func (n Name) Message() string {
	switch n {
	case UploadsImages:
		return "Photo uploads aren't available on this site yet"
	case UploadsVideo:
		return "Video uploads aren't available on this site yet"
	case Reels:
		return "Reels aren't available on this site yet"
	case Live:
		return "Live isn't available on this site yet"
	case AdsMedia:
		return "Ad creatives aren't available on this site yet"
	case Realtime:
		return "Live updates aren't available on this site yet"
	case BuyPromotion:
		return "Buying promotion isn't available here"
	case TryOnRender:
		return "Try-on renders aren't available on this site yet"
	case BodyViews:
		return "3D body views aren't available on this site yet"
	case TryOn3D:
		return "Try On in 3D isn't available on this site yet"
	case PressBuyers:
		return "Press and buyer accounts aren't available on this site yet"
	}
	return "This isn't available on this site yet"
}

// Settings are the deployment switches a Report derives from.
type Settings struct {
	// ModerationURL is api/moderation. Every upload, measurement photos
	// included, passes its gate (ruling C25) and an ad is never approved unchecked, so
	// without it nothing is stored and nothing is submitted: the gate never
	// fails open.
	ModerationURL string
	// VideoUploads is false where the uploads service cannot re-encode clips.
	VideoUploads bool
	// Transcoder names the adapter api/media runs (ffmpeg or gcp); empty means
	// api/media is not deployed and a Reel would wait for a transcode that
	// never comes.
	Transcoder string
	// LiveProvider names the live channel provider (mediamtx or gcp); empty
	// means no provider answers live.requested.
	LiveProvider string
	// RealtimeURL is the public wss URL of api/realtime.
	RealtimeURL string
	// TryOnURL is the tryon worker (api/tryon) the fit call goes to.
	TryOnURL string
	// TryOnRender is TRYON_RENDER: the hosted try-on behind the worker's seam
	// is configured, so a look can be rendered on the shopper.
	TryOnRender string
}

// From derives the report.
func From(s Settings) Report {
	images := strings.TrimSpace(s.ModerationURL) != ""
	video := images && s.VideoUploads
	return Report{
		UploadsImages: images,
		UploadsVideo:  video,
		Reels:         video && Switched(s.Transcoder),
		Live:          Switched(s.LiveProvider),
		AdsMedia:      images,
		Realtime:      strings.TrimSpace(s.RealtimeURL) != "",
		TryOn3D:       strings.TrimSpace(s.TryOnURL) != "",
		TryOnRender:   Switched(s.TryOnRender),
		// A boost is an ad, so it is bought only where ads are checked.
		BuyPromotion: images,
		// The press and buyer routes are part of every deployment of this service.
		PressBuyers: true,
	}
}

// ForStore is r as a build published through store sees it: an app store
// requires its own billing for a digital feature bought in an app, so buying
// promotion stays on there only when sellIn lists that store
// (PROMOTION_PURCHASE_STORES). An empty store is a browser and changes nothing.
func (r Report) ForStore(store string, sellIn []string) Report {
	store = strings.ToLower(strings.TrimSpace(store))
	if store == "" {
		return r
	}
	for _, s := range sellIn {
		if strings.ToLower(strings.TrimSpace(s)) == store {
			return r
		}
	}
	r.BuyPromotion = false
	return r
}

// Switched reads an adapter setting: empty, none, off and false mean off.
func Switched(v string) bool {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "", "none", "off", "false":
		return false
	}
	return true
}
