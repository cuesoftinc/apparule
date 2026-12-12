package service_test

import (
	"fmt"
	"testing"
)

func TestListsPageByDefault20AndMax50(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")
	for i := 0; i < 55; i++ {
		g.post(t, ada, fmt.Sprintf("look %d", i), float64(i+1))
	}
	_, def := g.call(t, me, "GET", "/profiles/"+ada.Username+"/posts", nil)
	if n := len(glueItems(t, def)); n != 20 || def["next_cursor"] == nil {
		t.Fatalf("default page holds %d", n)
	}
	_, big := g.call(t, me, "GET", "/profiles/"+ada.Username+"/posts?limit=500", nil)
	if n := len(glueItems(t, big)); n != 50 || big["next_cursor"] == nil {
		t.Fatalf("capped page holds %d", n)
	}
	_, rest := g.call(t, me, "GET", "/profiles/"+ada.Username+"/posts?limit=500&cursor="+big["next_cursor"].(string), nil)
	if n := len(glueItems(t, rest)); n != 5 || rest["next_cursor"] != nil {
		t.Fatalf("last page holds %d", n)
	}
}

func TestProfileGridKeepsItsPlaceWhenAPostLandsMidScroll(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")
	var made []string
	for i := 0; i < 25; i++ {
		made = append(made, g.post(t, ada, fmt.Sprintf("look %d", i), float64(i+1)))
	}
	path := "/profiles/" + ada.Username + "/posts?limit=10"
	_, p1 := g.call(t, me, "GET", path, nil)
	g.post(t, ada, "lands mid scroll", 0)
	_, p2 := g.call(t, me, "GET", path+"&cursor="+p1["next_cursor"].(string), nil)
	_, p3 := g.call(t, me, "GET", path+"&cursor="+p2["next_cursor"].(string), nil)
	got := append(append(glueIDs(glueItems(t, p1)), glueIDs(glueItems(t, p2))...), glueIDs(glueItems(t, p3))...)
	if len(got) != 25 || p3["next_cursor"] != nil {
		t.Fatalf("walked %d, last cursor %v", len(got), p3["next_cursor"])
	}
	for i, id := range got {
		if id != made[i] {
			t.Fatalf("position %d is %s, want %s (newest first, no repeat, no gap)", i, id, made[i])
		}
	}
}
