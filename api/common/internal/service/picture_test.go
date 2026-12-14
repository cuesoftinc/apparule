package service

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

func TestSignPostMediaOffersTheLadderBelowTheMasterWidth(t *testing.T) {
	s := &Services{Store: prefixStore{}}
	posts := []model.Post{{Media: []model.PostMedia{
		{URL: "apparule/prd/media/p/0.jpg", Width: 1350, Height: 1688},
		{URL: "apparule/prd/media/p/1.jpg", Width: 600, Height: 600},
		{URL: "apparule/prd/media/video/p/poster.jpg", Width: 720, Height: 1280},
	}}}
	s.signPosts(context.Background(), posts)
	m := posts[0].Media
	if !strings.HasPrefix(m[0].URL, "https://storage.example.com/apparule/prd/media/p/0.jpg?") {
		t.Fatalf("master url = %q", m[0].URL)
	}
	var widths []int
	for _, v := range m[0].Variants {
		widths = append(widths, v.Width)
		if !strings.Contains(v.URL, "/0.w") || !strings.Contains(v.URL, ".webp?") {
			t.Fatalf("rung url = %q", v.URL)
		}
	}
	if len(widths) != 3 || widths[0] != 320 || widths[2] != 1080 || m[0].Variants[1].Height != 800 {
		t.Fatalf("rungs = %+v", m[0].Variants)
	}
	if len(m[1].Variants) != 1 || m[1].Variants[0].Width != 320 {
		t.Fatalf("a 600 px master offers only 320, got %+v", m[1].Variants)
	}
	if len(m[2].Variants) != 0 {
		t.Fatalf("a poster has no ladder, got %+v", m[2].Variants)
	}
}

func TestPicturesOnTheCDNShareOnePrefixSignatureForADay(t *testing.T) {
	day := time.Date(2026, 12, 13, 9, 0, 0, 0, time.UTC)
	now := day
	s := &Services{Store: prefixStore{}, Now: func() time.Time { return now },
		ImageCDN: storage.CDN{Host: "video.example.com", KeyName: "k", Key: []byte("0123456789abcdef")}}
	media := []*model.PostMedia{{URL: "apparule/prd/media/p/0.jpg", Width: 1350, Height: 1688}}
	s.signPostMedia(context.Background(), media)
	master, rung := media[0].URL, media[0].Variants[1].URL
	if !strings.HasPrefix(master, "https://video.example.com/apparule/prd/media/p/0.jpg?URLPrefix=") ||
		!strings.HasPrefix(rung, "https://video.example.com/apparule/prd/media/p/0.w640.webp?URLPrefix=") {
		t.Fatalf("urls = %q %q", master, rung)
	}
	if strings.SplitN(master, "?", 2)[1] != strings.SplitN(rung, "?", 2)[1] {
		t.Fatal("the master and its ladder must share one signature")
	}
	now = day.Add(14 * time.Hour)
	again := []*model.PostMedia{{URL: "apparule/prd/media/p/0.jpg", Width: 1350, Height: 1688}}
	s.signPostMedia(context.Background(), again)
	if again[0].URL != master {
		t.Fatal("a picture must keep one URL for the whole day, on any instance")
	}
	avatar := s.mediaURL(context.Background())("apparule/prd/media/avatars/m.jpg")
	if !strings.HasPrefix(avatar, "https://video.example.com/") {
		t.Fatalf("avatar = %q", avatar)
	}
	if u := s.mediaURL(context.Background())("apparule/prd/captures/s/front.jpg"); strings.Contains(u, "video.example.com") {
		t.Fatalf("a capture must never go through the CDN: %q", u)
	}
}
