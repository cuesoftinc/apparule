package router

import (
	"encoding/json"
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/logging"
)

// versionHandler answers GET /version with the release CI stamped: service, version, commit and env.
func versionHandler(service string) http.HandlerFunc {
	return func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]string{
			"service": service,
			"version": logging.Version(),
			"commit":  logging.Commit(),
			"env":     logging.Env(),
		})
	}
}
