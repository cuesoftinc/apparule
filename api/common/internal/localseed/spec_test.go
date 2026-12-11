package localseed

import "testing"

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
		"follow of a shopper":     func(s *Spec) { s.Follows[0].Designer = "temi.adeyemi" },
		"currency with no symbol": func(s *Spec) { s.Currencies["XYZ"] = Currency{Provider: "stripe"} },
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
