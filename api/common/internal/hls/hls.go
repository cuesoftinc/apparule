// Package hls serves a Reel's playlists. A player resolves a relative
// playlist URL without the query of the manifest it came from, so a signature
// in the query reaches the master and no variant. The master URL carries its
// token in the path instead, which every relative variant URL inherits, and
// each segment is answered as an absolute URL signed on its own.
package hls

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// ErrDenied is a token that is wrong or expired; ErrMissing is no such playlist.
var (
	ErrDenied  = errors.New("playlist token refused")
	ErrMissing = errors.New("playlist missing")
)

const videoDir = "/media/video/"

var (
	postID   = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)
	fileName = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._-]*$`)
	uriAttr  = regexp.MustCompile(`URI="([^"]*)"`)
)

// Gateway signs manifest URLs and answers their playlists.
type Gateway struct {
	Store storage.Store
	// APIURL is the public base of this API, for example https://api.apparule.com.
	APIURL string
	// Secret signs the path token.
	Secret []byte
	// CDN signs segments for Cloud CDN; when it is off they take the store's signed URLs.
	CDN storage.CDN
	TTL time.Duration
	Now func() time.Time
}

func (g *Gateway) now() time.Time {
	if g.Now != nil {
		return g.Now()
	}
	return time.Now()
}

func (g *Gateway) token(post string, exp int64) string {
	mac := hmac.New(sha256.New, g.Secret)
	mac.Write([]byte("hls|" + post + "|" + strconv.FormatInt(exp, 10)))
	return strconv.FormatInt(exp, 10) + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// ManifestURL is the playback URL of a stored master key
// (<prefix>/media/video/<post>/master.m3u8); false for any other key.
func (g *Gateway) ManifestURL(key string) (string, bool) {
	rest, ok := strings.CutPrefix(key, g.Store.Prefix()+videoDir)
	if !ok || g.APIURL == "" {
		return "", false
	}
	post, file, ok := strings.Cut(rest, "/")
	if !ok || !postID.MatchString(post) || !fileName.MatchString(file) {
		return "", false
	}
	exp := g.now().Add(g.TTL).Unix()
	return g.APIURL + "/api/v1/hls/" + post + "/" + g.token(post, exp) + "/" + file, true
}

// Playlist reads one playlist of a video and points its segments at signed URLs.
func (g *Gateway) Playlist(ctx context.Context, post, token, file string) ([]byte, error) {
	if !postID.MatchString(post) || !strings.HasSuffix(file, ".m3u8") || !fileName.MatchString(file) {
		return nil, ErrMissing
	}
	expRaw, _, _ := strings.Cut(token, ".")
	exp, err := strconv.ParseInt(expRaw, 10, 64)
	if err != nil || !hmac.Equal([]byte(token), []byte(g.token(post, exp))) || g.now().Unix() >= exp {
		return nil, ErrDenied
	}
	dir := g.Store.Prefix() + videoDir + post + "/"
	raw, err := g.Store.Get(ctx, dir+file)
	if errors.Is(err, storage.ErrMissing) {
		return nil, ErrMissing
	}
	if err != nil {
		return nil, err
	}
	return g.rewrite(ctx, dir, string(raw), exp)
}

// rewrite leaves absolute URLs and relative playlists alone and signs the rest.
func (g *Gateway) rewrite(ctx context.Context, dir, body string, exp int64) ([]byte, error) {
	query := ""
	if g.CDN.Enabled() {
		query = g.CDN.PrefixQuery(g.CDN.URL(dir), time.Unix(exp, 0))
	}
	sign := func(ref string) (string, error) {
		if strings.Contains(ref, "://") || strings.HasSuffix(ref, ".m3u8") {
			return ref, nil
		}
		if !fileName.MatchString(ref) {
			return "", ErrMissing
		}
		if g.CDN.Enabled() {
			return g.CDN.URL(dir+ref) + "?" + query, nil
		}
		return g.Store.SignedURL(ctx, dir+ref, g.TTL)
	}
	lines := strings.Split(body, "\n")
	for i, line := range lines {
		trimmed := strings.TrimRight(line, "\r")
		switch {
		case trimmed == "":
		case strings.HasPrefix(trimmed, "#"):
			var failed error
			lines[i] = uriAttr.ReplaceAllStringFunc(trimmed, func(m string) string {
				u, err := sign(uriAttr.FindStringSubmatch(m)[1])
				if err != nil {
					failed = err
				}
				return `URI="` + u + `"`
			})
			if failed != nil {
				return nil, failed
			}
		default:
			u, err := sign(trimmed)
			if err != nil {
				return nil, err
			}
			lines[i] = u
		}
	}
	return []byte(strings.Join(lines, "\n")), nil
}
