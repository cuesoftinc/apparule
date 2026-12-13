package sessionmint

import (
	"strings"
	"testing"
)

const localURL = "postgres://apparule_app:apparule_app@localhost:5432/apparule?sslmode=disable"

func env(m map[string]string) func(string) string { return func(k string) string { return m[k] } }

func good() map[string]string {
	return map[string]string{"MINT_SESSION_CONFIRM": ConfirmValue, "DATABASE_URL": localURL, "JWT_SECRET": "a-secret"}
}

func TestFromEnvAcceptsTheLocalStack(t *testing.T) {
	cfg, err := FromEnv(env(good()))
	if err != nil || cfg.TTL.Hours() != 1 || cfg.JWTSecret != "a-secret" {
		t.Fatalf("cfg = %+v, %v", cfg, err)
	}
	m := good()
	m["JWT_ACCESS_TTL"] = "15m"
	if cfg, err = FromEnv(env(m)); err != nil || cfg.TTL.Minutes() != 15 {
		t.Fatalf("ttl cfg = %+v, %v", cfg, err)
	}
}

func TestFromEnvRefuses(t *testing.T) {
	for name, change := range map[string]func(map[string]string){
		"no confirmation":      func(m map[string]string) { delete(m, "MINT_SESSION_CONFIRM") },
		"a wrong confirmation": func(m map[string]string) { m["MINT_SESSION_CONFIRM"] = "yes" },
		"Cloud Run":            func(m map[string]string) { m["K_SERVICE"] = "common" },
		"Kubernetes":           func(m map[string]string) { m["KUBERNETES_SERVICE_HOST"] = "10.0.0.1" },
		"no database":          func(m map[string]string) { delete(m, "DATABASE_URL") },
		"no secret":            func(m map[string]string) { delete(m, "JWT_SECRET") },
		"a remote database": func(m map[string]string) {
			m["DATABASE_URL"] = strings.Replace(localURL, "localhost", "db.example.com", 1)
		},
		"another database name": func(m map[string]string) { m["DATABASE_URL"] = strings.Replace(localURL, "/apparule?", "/prod?", 1) },
		"another database user": func(m map[string]string) {
			m["DATABASE_URL"] = strings.Replace(localURL, "apparule_app:", "cuesoft:", 1)
		},
		"a host override":         func(m map[string]string) { m["DATABASE_URL"] = localURL + "&host=db.example.com" },
		"a bad ttl":               func(m map[string]string) { m["JWT_ACCESS_TTL"] = "soon" },
		"a zero ttl":              func(m map[string]string) { m["JWT_ACCESS_TTL"] = "0s" },
		"a non-postgres database": func(m map[string]string) { m["DATABASE_URL"] = "mysql://apparule_app@localhost/apparule" },
	} {
		t.Run(name, func(t *testing.T) {
			m := good()
			change(m)
			if cfg, err := FromEnv(env(m)); err == nil {
				t.Fatalf("accepted %+v", cfg)
			}
		})
	}
}
