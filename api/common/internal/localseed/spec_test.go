package localseed

import "testing"

func TestSpecIsTheInternationalSet(t *testing.T) {
	s, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	designers, shoppers := 0, 0
	countries := map[string]bool{}
	for _, a := range s.Accounts {
		countries[a.Location.Country] = true
		if a.Kind == "designer" {
			designers++
		} else {
			shoppers++
		}
	}
	seedable, comments, currencies, nonLatin := 0, 0, map[string]bool{}, 0
	for _, p := range s.Posts {
		comments += len(p.Comments)
		if p.Seedable() {
			seedable++
			currencies[*p.Currency] = true
			for _, r := range p.Caption {
				if r > 0x2FF {
					nonLatin++
					break
				}
			}
		}
	}
	statuses := map[string]bool{}
	for _, o := range s.Orders {
		statuses[o.Status] = true
	}
	for name, got := range map[string][2]int{
		"designers": {designers, 15}, "shoppers": {shoppers, 25}, "posts": {len(s.Posts), 121}, "seedable posts": {seedable, 107},
		"orders": {len(s.Orders), 24}, "order states": {len(statuses), 10}, "measurement sets": {len(s.Measurements), 25},
		"countries": {len(countries), 18}, "currencies": {len(currencies), 11}, "follows": {len(s.Follows), 207}, "comments": {comments, 293},
	} {
		if got[0] != got[1] {
			t.Errorf("%s: %d, want %d", name, got[0], got[1])
		}
	}
	if nonLatin == 0 {
		t.Error("no caption is written in a non-Latin script")
	}
}

func TestSpecNamesWhatTheSeedRelies(t *testing.T) {
	s, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	posts, designers, accounts := map[string]SpecPost{}, map[string]bool{}, map[string]bool{}
	for _, p := range s.Posts {
		if p.Seedable() {
			posts[p.Key] = p
		}
	}
	for _, a := range s.Accounts {
		accounts[a.Username] = true
		designers[a.Username] = a.Kind == "designer"
	}
	for _, k := range append(append([]string{}, walkerLikes...), walkerSaves...) {
		if _, ok := posts[k]; !ok {
			t.Errorf("walker picks post %q, which the spec does not seed", k)
		}
	}
	for _, d := range walkerFollows {
		if !designers[d] {
			t.Errorf("walker follows %q, who is not a designer in the spec", d)
		}
	}
	for _, status := range walkerOrderStatuses {
		found := false
		for _, o := range s.Orders {
			found = found || o.Status == status
		}
		if !found {
			t.Errorf("no spec order ends in %q for the walker", status)
		}
	}
	for _, u := range retiredAccounts {
		if accounts[u] || u == walker.Username {
			t.Errorf("%q is both retired and in the spec", u)
		}
	}
	for _, k := range retiredPosts {
		if _, ok := posts[k]; ok {
			t.Errorf("post %q is both retired and in the spec", k)
		}
	}
	// A seed account is only ever created on the marker domain.
	if email(walker.Username) == WalkerEmail || WalkerEmail != "owner-walk@"+EmailDomain {
		t.Errorf("walker email %q is not on %s", WalkerEmail, EmailDomain)
	}
}

func TestLoadRefusesABrokenSpec(t *testing.T) {
	for name, mutate := range map[string]func(*Spec){
		"post in the wrong currency": func(s *Spec) { c := "USD"; s.Posts[0].Currency = &c },
		"post by a shopper":          func(s *Spec) { u := "temi.adeyemi"; s.Posts[0].Designer = &u },
		"comment by a stranger":      func(s *Spec) { s.Posts[0].Comments[0].Author = "nobody.here" },
		"email off the marker":       func(s *Spec) { s.Accounts[0].Email = "maisonadaora@example.com" },
		"like on a missing post":     func(s *Spec) { s.Likes[0].Post = "no-such-post" },
		"short measurement set":      func(s *Spec) { s.Measurements[0].Values = s.Measurements[0].Values[1:] },
		"order without a quote": func(s *Spec) {
			for i := range s.Orders {
				if s.Orders[i].Status == "paid" {
					s.Orders[i].QuoteMinor = nil
					return
				}
			}
		},
		"follow of a shopper": func(s *Spec) { s.Follows[0].Designer = "temi.adeyemi" },
	} {
		t.Run(name, func(t *testing.T) {
			s, err := Load()
			if err != nil {
				t.Fatal(err)
			}
			mutate(s)
			if err := s.validate(); err == nil {
				t.Fatal("a broken spec passed")
			}
		})
	}
}

func TestFmtMoney(t *testing.T) {
	s, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		minor int64
		cur   string
		want  string
	}{
		{245_000_000, "NGN", "₦2,450,000"}, {8_500, "USD", "$85"}, {4_250, "GBP", "£42.50"}, {145_050, "EUR", "€1,450.50"},
		{185_000, "XOF", "CFA 185,000"}, {420_000, "JPY", "¥420,000"}, {950_000, "KRW", "₩950,000"}, {65_000, "GHS", "GH₵650"},
		{1_200_000, "KES", "KSh 12,000"}, {45_000, "AED", "AED 450"}, {450_000, "ZAR", "R 4,500"},
	} {
		got := fmtMoney(c.minor, s.Currencies[c.cur])
		if got != c.want {
			t.Errorf("%d %s: %q, want %q", c.minor, c.cur, got, c.want)
		}
	}
}
