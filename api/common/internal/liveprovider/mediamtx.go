package liveprovider

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// MediaMTX is the control API client (v3) of one MediaMTX server.
type MediaMTX struct {
	Base   string
	Client *http.Client
}

func NewMediaMTX(base string) *MediaMTX {
	return &MediaMTX{Base: strings.TrimRight(base, "/"), Client: &http.Client{Timeout: 5 * time.Second}}
}

func (m *MediaMTX) get(ctx context.Context, path string, out any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, m.Base+path, nil)
	if err != nil {
		return err
	}
	res, err := m.Client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("mediamtx %s: %s", path, res.Status)
	}
	return json.NewDecoder(res.Body).Decode(out)
}

type pathItem struct {
	Name  string `json:"name"`
	Ready bool   `json:"ready"`
}

// Ready lists every path that has a publisher sending media.
func (m *MediaMTX) Ready(ctx context.Context) (map[string]bool, error) {
	ready := map[string]bool{}
	for page := 0; ; page++ {
		var list struct {
			PageCount int        `json:"pageCount"`
			Items     []pathItem `json:"items"`
		}
		if err := m.get(ctx, fmt.Sprintf("/v3/paths/list?page=%d&itemsPerPage=100", page), &list); err != nil {
			return nil, err
		}
		for _, item := range list.Items {
			if item.Ready {
				ready[item.Name] = true
			}
		}
		if page+1 >= list.PageCount {
			return ready, nil
		}
	}
}

type connItem struct {
	ID   string `json:"id"`
	Path string `json:"path"`
}

// Kick closes every RTMP and WebRTC session publishing to the path.
func (m *MediaMTX) Kick(ctx context.Context, path string) error {
	for _, kind := range []struct{ list, kick string }{
		{"/v3/rtmpconns/list", "/v3/rtmpconns/kick/"},
		{"/v3/webrtcsessions/list", "/v3/webrtcsessions/kick/"},
	} {
		var list struct {
			Items []connItem `json:"items"`
		}
		if err := m.get(ctx, kind.list+"?itemsPerPage=100", &list); err != nil {
			return err
		}
		for _, item := range list.Items {
			if item.Path != path {
				continue
			}
			req, err := http.NewRequestWithContext(ctx, http.MethodPost, m.Base+kind.kick+url.PathEscape(item.ID), nil)
			if err != nil {
				return err
			}
			res, err := m.Client.Do(req)
			if err != nil {
				return err
			}
			_ = res.Body.Close()
		}
	}
	return nil
}

// AuthHandler is MediaMTX's http auth callback over the provider.
func AuthHandler(p *Provider) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Action string `json:"action"`
			Path   string `json:"path"`
			Query  string `json:"query"`
		}
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<16)).Decode(&in); err != nil {
			http.Error(w, "bad request", http.StatusBadRequest)
			return
		}
		if !p.Allow(r.Context(), in.Action, in.Path, in.Query) {
			http.Error(w, "denied", http.StatusUnauthorized)
			return
		}
		w.WriteHeader(http.StatusOK)
	})
}
