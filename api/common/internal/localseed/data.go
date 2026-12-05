package localseed

// The cast, posts, follows, likes, comments, saves, measurements and orders
// are in spec.json (see spec.go). Everything here is synthetic test data for
// the local stack; the names are fictional.

// SyntheticLabel ends every seeded designer bio.
const SyntheticLabel = "Synthetic test data."

// EmailDomain marks every seeded account; the seed never touches an account
// outside it except to follow designers and add orders for the accounts a phone
// is signed in as.
const EmailDomain = "apparule.test"

// WalkerEmail is the test user the owner signs in as to walk the apps.
const WalkerEmail = "owner-walk@apparule.test"

type loc struct{ City, State, Country string }

type walkerSpec struct {
	Username, Display string
	Loc               loc
	// FaceOf is the cast member whose photograph and bio the walker accounts
	// wear: they are test accounts with no persona of their own, and the
	// C47 set has no spare face.
	FaceOf string
}

var walker = walkerSpec{"owner.walk", "Owner Walk", loc{"Lagos", "Lagos", "NG"}, "temi.adeyemi"}

// walkerFollows are the designers every walker follows, across six cities; the
// rest are left out so Discover has someone to suggest.
var walkerFollows = []string{"maisonadaora", "kente.kwabena", "wanjiru.tailoring", "atelier.ifeoma", "salimata.paris", "noor.dubai"}

// walkerLikes and walkerSaves give every walker a liked and a saved tab.
var (
	walkerLikes = []string{"adaora-ivory-mermaid", "kwabena-kente-shirt", "salimata-robe-soie", "aiko-haori"}
	walkerSaves = []string{"noor-evening-abaya", "jiwoo-coach-jacket", "adaora-ivory-mermaid"}
)

// walkerOrderStatuses is the order a walker's orders appear in: one per state,
// each copied from the first spec order that ends there.
var walkerOrderStatuses = []string{"requested", "quoted", "paid", "in_progress", "shipped", "delivered", "declined", "disputed", "refunded", "cancelled"}

// walkerDelivery is where a walker's orders go.
var walkerDelivery = SpecDelivery{RecipientName: "Owner Walk", City: "Lagos", State: "Lagos", Country: "NG"}

// The spec has no street or phone for a delivery, and the order record needs both.
const (
	deliveryLine1 = "Synthetic delivery address"
	deliveryPhone = "+00 000 000 0000"
)

// walkerMeasures is a complete women's template, every value inside its range.
var walkerMeasures = []Measure{
	{"shoulder", 40.5}, {"bust", 92}, {"under_bust", 76}, {"bust_span", 18}, {"waist", 74}, {"hip", 100},
	{"shoulder_to_bust_point", 26}, {"shoulder_to_under_bust", 34}, {"shoulder_to_waist", 40}, {"half_length", 48},
	{"waist_to_knee", 58}, {"gown_length", 130}, {"skirt_length", 80}, {"trouser_length", 102}, {"thigh", 56},
	{"knee", 38}, {"sleeve_length", 58}, {"sleeve_width", 30},
}

// retiredAccounts, retiredPosts and retiredOrderKeys name what the earlier
// seed made (the Nigerian cast, the Inbox friends who were not in the C47
// cast, its eleven posts and the orders it gave each walker). A run removes
// them, and nothing else, by these names.
var (
	retiredAccounts = []string{"ada.eze", "funmi.b", "chidi.n", "zainab.k", "emeka.u", "tola.mak",
		"amara.designs", "tunde.o", "maisonbisi", "eniola.stitches", "zuri.atelier",
		"nneka.obi", "chidi.okafor", "femi.alade", "tolu.adeyemi", "emeka.eze", "tunde.bello", "dayo.akin"}
	retiredPosts = []string{"atelier-abuja", "ankara-skirt", "print-couple", "asooke-set", "bridal-gown", "agbada",
		"print-brothers", "runway-orange", "fabric-drop", "evening-gown", "dance-troupe"}
	retiredOrderKeys = []string{"requested", "quoted", "paid", "in-progress", "shipped", "delivered", "declined", "disputed"}
)
