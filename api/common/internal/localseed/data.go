package localseed

// Everything here is synthetic test data for the local stack. The cast is the
// mobile seed's (mobile/flutter/assets/seed/dev) plus two designers abroad, so
// prices appear in more than one currency (ruling C37); the photographs are the
// repository's own CC-licensed demo pool (mobile/flutter/assets/seed/dev/demo,
// attributions beside it).

// SyntheticLabel ends every seeded designer bio.
const SyntheticLabel = "Synthetic test data."

// EmailDomain marks every seeded account; the seed never touches an account
// outside it except to follow designers and add orders for the accounts a phone
// is signed in as.
const EmailDomain = "apparule.test"

// WalkerEmail is the test user the owner signs in as to walk the apps.
const WalkerEmail = "owner-walk@apparule.test"

type loc struct{ City, State, Country string }

type accountSpec struct {
	Username, Display string
	Loc               loc
}

type designerSpec struct {
	accountSpec
	Bio string
	// Image is the designer's own work, which also fronts the avatar; empty
	// leaves the initials state.
	Avatar string
	Bank   string
	Last4  string
}

var community = []accountSpec{
	{"ada.eze", "Ada Eze", loc{"Lagos", "Lagos", "NG"}},
	{"funmi.b", "Funmi Balogun", loc{"Lagos", "Lagos", "NG"}},
	{"chidi.n", "Chidi Nwosu", loc{"Enugu", "Enugu", "NG"}},
	{"zainab.k", "Zainab Kassim", loc{"Abuja", "FCT", "NG"}},
	{"emeka.u", "Emeka Udo", loc{"Lagos", "Lagos", "NG"}},
	{"tola.mak", "Tola Makinde", loc{"Lagos", "Lagos", "NG"}},
}

var walker = accountSpec{"owner.walk", "Owner Walk", loc{"Lagos", "Lagos", "NG"}}

var designers = []designerSpec{
	{accountSpec{"amara.designs", "Amara Designs", loc{"Lagos", "Lagos", "NG"}},
		"Ankara & contemporary tailoring. Lagos. Made-to-measure only.", "outfit-w01.jpg", "Access Bank", "4821"},
	{accountSpec{"tunde.o", "Tunde Okonkwo", loc{"Lagos", "Lagos", "NG"}},
		"Agbada, senator suits, and sharp menswear.", "outfit-w15.jpg", "GTBank", "7310"},
	{accountSpec{"maisonbisi", "Maison Bisi", loc{"Lagos", "Lagos", "NG"}},
		"Aso-oke ceremonial wear: weddings, chieftaincy, statement pieces. Ships worldwide.", "outfit-w13.jpg", "Zenith Bank", "2095"},
	{accountSpec{"eniola.stitches", "Eniola Stitches", loc{"Abuja", "FCT", "NG"}},
		"Bespoke womenswear from the Abuja atelier: corporate and occasion.", "outfit-w18.jpg", "First Bank", "6648"},
	{accountSpec{"zuri.atelier", "Zuri Atelier", loc{"London", "England", "GB"}},
		"Lagos-trained, London-based eveningwear. Prices in pounds.", "outfit-w19.jpg", "Barclays", "1157"},
}

// followedByWalkers are the designers a walker follows; zuri.atelier is left
// out so Discover has someone to suggest.
var followedByWalkers = []string{"amara.designs", "tunde.o", "maisonbisi", "eniola.stitches"}

type postSpec struct {
	Key        string
	Designer   string
	Caption    string
	Tags       []string
	Price      *int64 // minor units of Currency; nil means price on request
	Currency   string
	Days       int
	Images     []imageSpec
	AgeHours   float64
	Likers     []string
	Comments   []commentSpec
	WalkerLike bool
	WalkerSave bool
}

type imageSpec struct{ File, Alt string }

type commentSpec struct {
	Author   string
	Body     string
	AgeHours float64
}

func money(v int64) *int64 { return &v }

var posts = []postSpec{
	{Key: "atelier-abuja", Designer: "eniola.stitches", Currency: "NGN", Price: money(3_800_000), Days: 10, AgeHours: 7,
		Caption: "Cutting for the festive calendar at the Abuja atelier: corporate and occasion pieces, made to your vault numbers.",
		Tags:    []string{"bespoke", "workwear"},
		Images:  []imageSpec{{"outfit-w18.jpg", "Tailor at the sewing machine working a bold print in the atelier"}},
		Likers:  []string{"zainab.k", "ada.eze", "amara.designs", "funmi.b"},
		Comments: []commentSpec{
			{"zainab.k", "An atelier this side of Abuja at last. Booking for December.", 3},
		}},
	{Key: "ankara-skirt", Designer: "amara.designs", Currency: "NGN", Price: money(4_500_000), Days: 14, AgeHours: 40,
		Caption: "Ankara maxi skirt with structured waistband, made to your exact measurements. Slots open for January.",
		Tags:    []string{"ankara", "skirt", "occasion"},
		Images:  []imageSpec{{"outfit-w01.jpg", "Model in an ankara maxi skirt on the runway"}},
		Likers:  []string{"ada.eze", "funmi.b", "zainab.k", "emeka.u", "tola.mak", "maisonbisi", "tunde.o"}, WalkerLike: true,
		Comments: []commentSpec{
			{"ada.eze", "Obsessed with this print.", 36},
			{"maisonbisi", "Beautiful work as always, Amara.", 30},
			{"funmi.b", "Do you have this in a longer length? Asking for a wedding guest look.", 19},
		}},
	{Key: "print-couple", Designer: "amara.designs", Currency: "USD", Price: money(8_500), Days: 10, AgeHours: 26,
		Caption: "Matching African print set for two. Coordination without the costume feel. Ships worldwide, priced in dollars.",
		Tags:    []string{"print", "couple", "casual"},
		Images:  []imageSpec{{"outfit-w16.jpg", "Couple wearing matching African print outfits"}},
		Likers:  []string{"funmi.b", "chidi.n", "zuri.atelier"},
		Comments: []commentSpec{
			{"chidi.n", "Can this ship to Houston?", 20},
			{"amara.designs", "Yes, DHL in about a week.", 18},
		}},
	{Key: "asooke-set", Designer: "maisonbisi", Currency: "NGN", Price: money(6_200_000), Days: 21, AgeHours: 96,
		Caption: "Little senator: ceremonial set for the youngest guest. Aso-oke trim, custom-sized, hand-finished.",
		Tags:    []string{"senator", "kids", "traditional"},
		Images:  []imageSpec{{"outfit-w13.jpg", "Boy in a royal blue senator outfit with white piping"}},
		Likers:  []string{"ada.eze", "tunde.o", "zainab.k", "amara.designs", "tola.mak", "emeka.u"}, WalkerSave: true,
		Comments: []commentSpec{
			{"tunde.o", "Clean finishing as usual, Bisi.", 48},
			{"ada.eze", "The texture on this is unreal.", 60},
			{"zainab.k", "Could you do a lighter fabric version for Abuja heat?", 24},
		}},
	{Key: "bridal-gown", Designer: "maisonbisi", Currency: "EUR", Price: money(145_000), Days: 30, AgeHours: 216,
		Caption: "Bridal second-look dress in blush layered organza, hand-finished. Two fittings included, priced in euros for our European brides.",
		Tags:    []string{"bridal", "gown", "wedding"},
		Images:  []imageSpec{{"outfit-w00.jpg", "Model in a blush layered organza dress with voluminous sleeves"}},
		Likers:  []string{"funmi.b", "ada.eze", "tola.mak", "zuri.atelier", "amara.designs"}, WalkerSave: true,
		Comments: []commentSpec{
			{"funmi.b", "Sending this to my cousin immediately.", 100},
			{"zuri.atelier", "The sleeves. Stunning.", 90},
		}},
	{Key: "agbada", Designer: "tunde.o", Currency: "NGN", Price: money(5_500_000), Days: 21, AgeHours: 144,
		Caption: "Ceremonial robe set: traditional cut, made for movement. Ceremony-ready in three weeks.",
		Tags:    []string{"ceremonial", "menswear", "traditional"},
		Images:  []imageSpec{{"outfit-w17.jpg", "Man in an embroidered sky-blue agbada with a matching cap"}},
		Likers:  []string{"emeka.u", "chidi.n", "funmi.b", "maisonbisi"},
		Comments: []commentSpec{
			{"emeka.u", "Wore one of these to my brother's wedding. Compliments all day.", 120},
		}},
	{Key: "print-brothers", Designer: "tunde.o", Currency: "GBP", Price: money(4_200), Days: 7, AgeHours: 190,
		Caption: "African print shirts, brothers edition. Casual fit, sharp collars. Priced in pounds for the UK.",
		Tags:    []string{"print", "menswear", "casual"},
		Images:  []imageSpec{{"outfit-w15.jpg", "Two men in matching African print shirts"}},
		Likers:  []string{"emeka.u", "zuri.atelier"},
		Comments: []commentSpec{
			{"zuri.atelier", "Lovely collars.", 160},
		}},
	{Key: "runway-orange", Designer: "maisonbisi", Currency: "NGN", Price: nil, Days: 18, AgeHours: 260,
		Caption: "Resort one-piece from the new capsule: palm print, runway sample available made-to-measure.",
		Tags:    []string{"resort", "runway", "swim"},
		Images:  []imageSpec{{"outfit-w05.jpg", "Runway model in a palm-print one-piece swimsuit"}},
		Likers:  []string{"ada.eze", "funmi.b", "tola.mak", "zainab.k", "emeka.u", "amara.designs"},
		Comments: []commentSpec{
			{"tola.mak", "Price on request? DM sent.", 240},
		}},
	{Key: "fabric-drop", Designer: "amara.designs", Currency: "NGN", Price: nil, Days: 14, AgeHours: 360,
		Caption: "New fabric drop. Bring your vault measurements and pick a silhouette.",
		Tags:    []string{"fabric", "ankara"},
		Images: []imageSpec{
			{"outfit-w14.jpg", "African print fabrics on display"},
			{"outfit-w10.jpg", "Designer cutting cloth at a work table"},
		},
		Likers: []string{"ada.eze", "tola.mak"},
		Comments: []commentSpec{
			{"ada.eze", "The blue one!", 330},
		}},
	{Key: "evening-gown", Designer: "zuri.atelier", Currency: "GBP", Price: money(32_000), Days: 28, AgeHours: 30,
		Caption: "Draped bronze satin evening gown, cut and finished in our London studio. Fittings by video call for clients abroad.",
		Tags:    []string{"evening", "occasion", "gown"},
		Images:  []imageSpec{{"outfit-w19.jpg", "Model in a draped bronze satin evening gown on the runway"}},
		Likers:  []string{"funmi.b", "ada.eze", "maisonbisi", "amara.designs"},
		Comments: []commentSpec{
			{"funmi.b", "Do you ship to Lagos?", 22},
			{"zuri.atelier", "Yes, tracked courier. Duties are on the buyer.", 21},
		}},
	{Key: "dance-troupe", Designer: "tunde.o", Currency: "NGN", Price: nil, Days: 7, AgeHours: 620,
		Caption: "Costume set delivered for a university culture showcase: 12 pieces, one week.",
		Tags:    []string{"traditional", "group"},
		Images:  []imageSpec{{"outfit-w06.jpg", "Dancers performing in traditional dress"}},
		Likers:  []string{"chidi.n", "emeka.u"},
		Comments: []commentSpec{
			{"chidi.n", "The colour coordination is great.", 600},
		}},
}

// follows between the cast; walkers follow followedByWalkers on top.
var castFollows = [][2]string{
	{"amara.designs", "tunde.o"}, {"amara.designs", "maisonbisi"}, {"tunde.o", "amara.designs"},
	{"maisonbisi", "amara.designs"}, {"eniola.stitches", "amara.designs"}, {"zuri.atelier", "amara.designs"},
	{"zuri.atelier", "maisonbisi"}, {"zainab.k", "eniola.stitches"}, {"ada.eze", "amara.designs"},
	{"ada.eze", "maisonbisi"}, {"ada.eze", "zuri.atelier"}, {"funmi.b", "amara.designs"}, {"funmi.b", "maisonbisi"},
	{"funmi.b", "tunde.o"}, {"funmi.b", "zuri.atelier"}, {"chidi.n", "tunde.o"}, {"zainab.k", "amara.designs"},
	{"zainab.k", "maisonbisi"}, {"emeka.u", "amara.designs"}, {"emeka.u", "tunde.o"}, {"tola.mak", "maisonbisi"},
}

type eventSpec struct {
	Kind     string
	Actor    string
	AgeHours float64
}

type messageSpec struct {
	Designer bool
	Body     string
	AgeHours float64
}

type orderSpec struct {
	Key      string
	Post     string
	Status   string // the state the order ends in
	Notes    string
	Quote    *int64 // minor units; nil for orders never quoted
	Tracking string
	Decline  string
	Dispute  string
	Events   []eventSpec
	Messages []messageSpec
	Delivery delivery
}

type delivery struct{ Name, Phone, Line1, City, State, Country string }

var lagos = delivery{"Owner Walk", "+2348012345678", "14 Adeola Odeku St", "Lagos", "Lagos", "NG"}
var london = delivery{"Owner Walk", "+447700900123", "22 Camden High St", "London", "England", "GB"}
var paris = delivery{"Owner Walk", "+33612345678", "8 Rue de Rivoli", "Paris", "Ile-de-France", "FR"}

var orders = []orderSpec{
	{Key: "requested", Post: "agbada", Status: "requested", Delivery: lagos,
		Notes:  "Sky blue if you have it. Ceremony is on the 20th.",
		Events: []eventSpec{{"requested", "customer", 5}}},
	{Key: "quoted", Post: "print-couple", Status: "quoted", Delivery: lagos, Quote: money(7_900),
		Notes:  "Two sets, same print, one in my partner's size.",
		Events: []eventSpec{{"requested", "customer", 52}, {"quoted", "designer", 30}},
		Messages: []messageSpec{
			{false, "Hi Amara, can the second set follow the same print?", 51},
			{true, "Yes, quoted for both. Pay to start cutting.", 30},
		}},
	{Key: "paid", Post: "evening-gown", Status: "paid", Delivery: london, Quote: money(32_000),
		Notes:  "Bronze, floor length, for a December gala.",
		Events: []eventSpec{{"requested", "customer", 120}, {"quoted", "designer", 100}, {"paid", "customer", 70}}},
	{Key: "in-progress", Post: "ankara-skirt", Status: "in_progress", Delivery: lagos, Quote: money(4_500_000),
		Notes:  "Ankle length please, with a small side slit. Easier to dance in.",
		Events: []eventSpec{{"requested", "customer", 200}, {"quoted", "designer", 180}, {"paid", "customer", 150}, {"in_progress", "designer", 120}},
		Messages: []messageSpec{
			{false, "Hi Amara, please add a side slit.", 199},
			{true, "Sure. Quoted with the slit, 14 days.", 180},
			{false, "Paid. Thank you!", 150},
			{true, "Cutting starts tomorrow. I will share progress pictures.", 120},
		}},
	{Key: "shipped", Post: "bridal-gown", Status: "shipped", Delivery: paris, Quote: money(145_000), Tracking: "DHL 4471 9020 15",
		Notes:  "Second-look dress for a September wedding.",
		Events: []eventSpec{{"requested", "customer", 700}, {"quoted", "designer", 680}, {"paid", "customer", 650}, {"in_progress", "designer", 600}, {"shipped", "designer", 30}}},
	{Key: "delivered", Post: "asooke-set", Status: "delivered", Delivery: lagos, Quote: money(6_200_000),
		Notes:  "Age 6, royal blue with white piping.",
		Events: []eventSpec{{"requested", "customer", 900}, {"quoted", "designer", 880}, {"paid", "customer", 860}, {"in_progress", "designer", 800}, {"shipped", "designer", 400}, {"delivered", "customer", 360}}},
	{Key: "declined", Post: "atelier-abuja", Status: "declined", Delivery: lagos, Decline: "Fully booked until January. Please try again then.",
		Notes:  "Two corporate suits, grey.",
		Events: []eventSpec{{"requested", "customer", 300}, {"declined", "designer", 280}}},
	{Key: "disputed", Post: "print-brothers", Status: "disputed", Delivery: london, Quote: money(4_200), Tracking: "Royal Mail RM445 2210 3GB",
		Dispute: "not_as_described", Notes: "Two shirts, large.",
		Events: []eventSpec{{"requested", "customer", 500}, {"quoted", "designer", 480}, {"paid", "customer", 470}, {"in_progress", "designer", 430}, {"shipped", "designer", 200}, {"disputed", "customer", 40}}},
}

// walkerMeasures is a complete women's template, every value inside its range.
var walkerMeasures = []struct {
	Name  string
	Value float64
}{
	{"shoulder", 40.5}, {"bust", 92}, {"under_bust", 76}, {"bust_span", 18}, {"waist", 74}, {"hip", 100},
	{"shoulder_to_bust_point", 26}, {"shoulder_to_under_bust", 34}, {"shoulder_to_waist", 40}, {"half_length", 48},
	{"waist_to_knee", 58}, {"gown_length", 130}, {"skirt_length", 80}, {"trouser_length", 102}, {"thigh", 56},
	{"knee", 38}, {"sleeve_length", 58}, {"sleeve_width", 30},
}
