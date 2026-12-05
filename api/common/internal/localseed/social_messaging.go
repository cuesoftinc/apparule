package localseed

import (
	"fmt"
	"sort"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// The Inbox sample world (C47, D71): the same people and threads the app's
// sample data names (docs of the social build plan, section 3), so a phone
// signed in to the local stack shows what the fakes showed. Order threads come
// from the walker's orders; everything here is conversations: two friends, a
// shared look, two groups and two requests.

type chatPerson struct{ Username, Display string }

// chatCast is the shoppers and friends who are not in the C47 cast.
var chatCast = []chatPerson{
	{"nneka.obi", "Nneka Obi"},
	{"chidi.okafor", "Chidi Okafor"},
	{"femi.alade", "Femi Alade"},
	{"tolu.adeyemi", "Tolu Adeyemi"},
	{"emeka.eze", "Emeka Eze"},
	{"tunde.bello", "Tunde Bello"},
	{"dayo.akin", "Dayo Akin"},
}

const walkerSender = "@walker"

type chatLine struct {
	From     string // a username, or walkerSender
	Text     string
	AgeHours float64
	Share    string // a post key: a shared look instead of text
	System   bool
}

type seedChat struct {
	Key       string
	Group     bool
	Title     string
	Owner     string   // a username; "" for a direct chat means the other person
	Members   []string // the other people, by username
	State     string   // the walker's state: active or requested
	Lines     []chatLine
	ReadUntil int // lines up to this index are read by the walker; -1 none
}

var seedChats = []seedChat{
	{Key: "nneka", Members: []string{"nneka.obi"}, State: "active", ReadUntil: 3, Lines: []chatLine{
		{From: "nneka.obi", Text: "Did you see the new ivory mermaid gown?", AgeHours: 30},
		{From: walkerSender, Text: "Yes! The lace on the bodice is unreal", AgeHours: 29.5},
		{From: "nneka.obi", Text: "Booking my fitting for Saturday, come with me?", AgeHours: 29},
		{From: walkerSender, Text: "Saturday works, I'll send the studio address", AgeHours: 28.5},
		{From: "nneka.obi", Text: "Perfect, I'll bring the aso-oke swatches too", AgeHours: 3},
		{From: "nneka.obi", Text: "Also, lunch after?", AgeHours: 2.9},
	}},
	{Key: "atelier-fans", Group: true, Title: "Atelier Fans", Owner: "maisonadaora", Members: []string{"chidi.okafor", "nneka.obi", "femi.alade"}, State: "active", ReadUntil: 4, Lines: []chatLine{
		{From: "maisonadaora", Text: "Maison Adaora created the group", AgeHours: 90, System: true},
		{From: "maisonadaora", Text: "Welcome to Atelier Fans. The autumn pieces drop on Friday", AgeHours: 89},
		{From: walkerSender, Text: "Excited for this one", AgeHours: 68},
		{From: "chidi.okafor", Text: "Can we preorder the kente shirt?", AgeHours: 70.5},
		{From: "maisonadaora", Text: "Yes, preorders open Friday at 10am Lagos time", AgeHours: 69},
		{From: "femi.alade", Text: "Counting down the hours", AgeHours: 20},
		{From: "chidi.okafor", Text: "I'm taking the green colourway", AgeHours: 19},
	}},
	{Key: "tunde", Members: []string{"tunde.bello"}, State: "active", ReadUntil: 2, Lines: []chatLine{
		{From: "tunde.bello", Share: "kwabena-kente-shirt", AgeHours: 50},
		{From: walkerSender, Text: "Love it, the collar is exactly my taste", AgeHours: 49},
		{From: "tunde.bello", Text: "Want me to ask them for a quote?", AgeHours: 48},
	}},
	{Key: "lfw-crew", Group: true, Title: "Lagos Fashion Week Crew", Owner: "nneka.obi", Members: []string{"tolu.adeyemi", "emeka.eze"}, State: "active", ReadUntil: 5, Lines: []chatLine{
		{From: "nneka.obi", Text: "Nneka Obi created the group", AgeHours: 120, System: true},
		{From: "nneka.obi", Text: "The runway call sheet is in: arrival 4pm on Friday", AgeHours: 118},
		{From: "tolu.adeyemi", Text: "I'll handle the guest list at the door", AgeHours: 100},
		{From: "emeka.eze", Text: "Collecting the garment bags on Thursday", AgeHours: 99},
		{From: walkerSender, Text: "I'll bring steamers and pins", AgeHours: 98},
		{From: "nneka.obi", Text: "Brilliant, thank you all", AgeHours: 5},
	}},
	{Key: "request-tolu", Members: []string{"tolu.adeyemi"}, State: "requested", ReadUntil: -1, Lines: []chatLine{
		{From: "tolu.adeyemi", Text: "Hi, I loved your styling post. Are you open to a collaboration?", AgeHours: 6},
	}},
	{Key: "request-dayo", Members: []string{"dayo.akin"}, State: "requested", ReadUntil: -1, Lines: []chatLine{
		{From: "dayo.akin", Text: "Hello, I make beaded clutches. May I send you a catalogue?", AgeHours: 14},
	}},
}

// chatsReady creates the friends and marks the synthetic accounts adult, once
// per run: the age rules of D72 treat an account with no age band as a minor,
// and a local phone walk needs to start conversations and groups.
func (r *run) chatsReady(tx pgx.Tx, walkers []walkerAccount) error {
	if r.chatPeople != nil {
		return nil
	}
	r.chatPeople = map[string]string{}
	for _, p := range chatCast {
		before := r.res.Created.Accounts
		if err := r.ensureAccount(tx, p.Username, p.Display, email(p.Username), loc{"Lagos", "Lagos", "NG"}, nil); err != nil {
			return err
		}
		r.res.Created.ChatPeople += r.res.Created.Accounts - before
		r.res.Created.Accounts = before
		r.chatPeople[p.Username] = r.account[p.Username]
	}
	ids := make([]string, 0, len(walkers))
	for _, w := range walkers {
		ids = append(ids, w.id)
	}
	_, err := tx.Exec(r.ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = now()
		WHERE age_band IS NULL AND (email LIKE '%@' || $1 OR id::text = ANY($2))`, EmailDomain, ids)
	return err
}

// chats writes the Inbox of one walker.
func (r *run) chats(tx pgx.Tx, w walkerAccount, all []walkerAccount) error {
	if err := r.chatsReady(tx, all); err != nil {
		return err
	}
	for _, c := range seedChats {
		if err := r.chat(tx, w, c); err != nil {
			return fmt.Errorf("chat %s: %w", c.Key, err)
		}
	}
	return nil
}

func (r *run) personID(w walkerAccount, username string) string {
	if username == walkerSender {
		return w.id
	}
	return r.account[username]
}

func (r *run) chat(tx pgx.Tx, w walkerAccount, c seedChat) error {
	id := seedID("conv", w.id, c.Key)
	r.chatIDs = append(r.chatIDs, id)
	oldest := 0.0
	for _, l := range c.Lines {
		oldest = max(oldest, l.AgeHours)
	}
	owner := w.id
	kind := "direct"
	var title, key any
	switch {
	case c.Group:
		kind, title, owner = "group", c.Title, r.account[c.Owner]
	default:
		other := r.account[c.Members[0]]
		ids := []string{w.id, other}
		sort.Strings(ids)
		key = strings.Join(ids, ":")
		owner = other
	}
	tag, err := tx.Exec(r.ctx, `INSERT INTO conversation (id, kind, title, created_by, direct_key, created_at)
		VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (id) DO NOTHING`, id, kind, title, owner, key, r.ago(oldest+1))
	if err != nil {
		return err
	}
	if tag.RowsAffected() > 0 {
		r.res.Created.Conversations++
	}
	members := map[string]string{w.id: c.State}
	for _, m := range c.Members {
		members[r.account[m]] = "active"
	}
	if c.Group {
		members[owner] = "active"
	}
	for acct, state := range members {
		role := "member"
		if c.Group && acct == owner {
			role = "owner"
		}
		if _, err := tx.Exec(r.ctx, `INSERT INTO conversation_member (conversation_id, account_id, role, state, joined_at)
			VALUES ($1, $2, $3, $4, $5)
			ON CONFLICT (conversation_id, account_id) DO UPDATE SET role = EXCLUDED.role, state = EXCLUDED.state, joined_at = EXCLUDED.joined_at`,
			id, acct, role, state, r.ago(oldest+1)); err != nil {
			return err
		}
	}
	// Chronological: the lines are written in the order of their age.
	order := make([]int, len(c.Lines))
	for i := range order {
		order[i] = i
	}
	sort.SliceStable(order, func(a, b int) bool { return c.Lines[order[a]].AgeHours > c.Lines[order[b]].AgeHours })
	var lastID string
	var readID *string
	for pos, i := range order {
		l := c.Lines[i]
		mid := seedID("chatmsg", id, fmt.Sprint(i))
		var sender any = r.personID(w, l.From)
		msgKind, body, ref := "text", any(l.Text), any(nil)
		switch {
		case l.System:
			msgKind, sender = "system", nil
		case l.Share != "":
			st := r.posts[l.Share]
			if st == nil {
				continue
			}
			msgKind, body, ref = "shared_post", nil, mustShareRef("post", st.id)
		}
		var inserted bool
		if err := tx.QueryRow(r.ctx, `INSERT INTO message (id, conversation_id, sender_id, kind, body, shared_ref, created_at)
			VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7)
			ON CONFLICT (id) DO UPDATE SET created_at = EXCLUDED.created_at RETURNING (xmax = 0)`,
			mid, id, sender, msgKind, body, ref, r.ago(l.AgeHours)).Scan(&inserted); err != nil {
			return err
		}
		if inserted {
			r.res.Created.ChatMessages++
		}
		lastID = mid
		if pos <= c.ReadUntil {
			read := mid
			readID = &read
		}
	}
	if lastID == "" {
		return nil
	}
	if _, err := tx.Exec(r.ctx, `UPDATE conversation SET last_message_id = $2, last_message_at = (SELECT created_at FROM message WHERE id = $2) WHERE id = $1`, id, lastID); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `UPDATE conversation_member SET last_read_message_id = $3 WHERE conversation_id = $1 AND account_id = $2`, id, w.id, readID); err != nil {
		return err
	}
	return r.chatNote(tx, w, c, id)
}

func mustShareRef(kind, id string) string {
	return fmt.Sprintf(`{"type":%q,"id":%q}`, kind, id)
}

// chatNote is the in-app row a walker has for what is waiting: a request, or a
// conversation with unread messages (D82).
func (r *run) chatNote(tx pgx.Tx, w walkerAccount, c seedChat, conv string) error {
	if c.ReadUntil >= len(c.Lines)-1 {
		return nil
	}
	from := c.Lines[len(c.Lines)-1].From
	name := ""
	for _, p := range chatCast {
		if p.Username == from {
			name = p.Display
		}
	}
	if a := r.acc[from]; name == "" && a != nil {
		name = a.DisplayName
	}
	if name == "" {
		return nil
	}
	kind, text := "message", name+" sent you a message"
	if c.State == "requested" {
		kind, text = "message_request", name+" wants to message you"
	} else if c.Group {
		text = name + " sent a message in " + c.Title
	}
	age := 0.0
	for _, l := range c.Lines {
		if age == 0 || l.AgeHours < age {
			age = l.AgeHours
		}
	}
	return r.noteOnce(tx, w.id, kind, conv, text, &model.Actor{Username: from, AvatarURL: r.avatar[from]}, nil, age, true)
}
