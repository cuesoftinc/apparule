package service_test

import (
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/pem"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/liveprovider"
)

// With a Cloudflare signing key set, a viewer's manifest carries a token in place of the input id;
// without one the manifest is the plain address as before.
func TestLiveJoinHandsAViewerASignedManifestWhenSigningIsSetUp(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "signedhost", true)
	viewer := e.shopper(t, "signedviewer")
	id := e.newLive(t, host, "Signed show", nil)
	const plain = "https://customer-abc.cloudflarestream.com/in1/manifest/video.m3u8"
	e.state(t, id+":create", map[string]any{"stream_id": id, "state": "channel_ready", "provider": "cloudflare", "provider_channel": "in1",
		"ingest": map[string]any{"url": "rtmps://live.cloudflare.com:443/live/", "stream_key": "key-" + id[:8] + "-0123456789"}, "playback_manifest": plain})
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	manifest := func(who string) string {
		r := e.call(t, viewer, "POST", "/live/"+id+"/join", nil)
		if r.Status != 200 {
			t.Fatalf("%s join: %d %s", who, r.Status, r.Body)
		}
		return r.json(t)["playback"].(map[string]any)["manifest_url"].(string)
	}
	if got := manifest("unsigned"); got != plain {
		t.Fatalf("with no signing key the manifest changed: %q", got)
	}

	k, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	signer, err := liveprovider.NewSigner("key-1", string(pem.EncodeToMemory(&pem.Block{Type: "RSA PRIVATE KEY", Bytes: x509.MarshalPKCS1PrivateKey(k)})))
	if err != nil {
		t.Fatal(err)
	}
	e.s.LiveSigner = signer
	got := manifest("signed")
	if !strings.HasPrefix(got, "https://customer-abc.cloudflarestream.com/") || strings.Contains(got, "/in1/") || !strings.HasSuffix(got, "/manifest/video.m3u8") ||
		strings.Count(strings.TrimPrefix(got, "https://customer-abc.cloudflarestream.com/"), ".") < 2 {
		t.Fatalf("a signed manifest is expected, got %q", got)
	}
}
