package model

import "testing"

func TestActorShowNameNeverLeavesAGeneratedHandle(t *testing.T) {
	cases := []struct {
		name, username, text string
		names                []string
		wantName, wantText   string
	}{
		{"placeholder handle falls to the designer name", "member_dcd33b", "member_dcd33b started work on your order #APR-1598",
			[]string{"member_dcd33b", "Test"}, "Test", "Test started work on your order #APR-1598"},
		{"account name wins", "amara.designs", "amara.designs quoted your request", []string{"Amara Okoye", "Amara Studio"}, "Amara Okoye", "Amara Okoye quoted your request"},
		{"handle only keeps the handle", "member_dcd33b", "member_dcd33b liked your post", []string{"member_dcd33b", ""}, "", "member_dcd33b liked your post"},
		{"name equal to handle is not a name", "ibi", "ibi followed you", []string{"ibi"}, "", "ibi followed you"},
	}
	for _, c := range cases {
		a := &Actor{Username: c.username}
		text := c.text
		a.ShowName(&text, c.names...)
		if a.DisplayName != c.wantName || text != c.wantText {
			t.Errorf("%s: got %q / %q, want %q / %q", c.name, a.DisplayName, text, c.wantName, c.wantText)
		}
	}
}
