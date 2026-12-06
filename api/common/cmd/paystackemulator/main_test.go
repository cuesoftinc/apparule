package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func serve(t *testing.T) *httptest.Server {
	t.Helper()
	e := &emulator{transfers: map[string]map[string]any{}}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /bank/resolve", e.guard(e.resolve))
	mux.HandleFunc("POST /transfer", e.guard(e.transfer))
	mux.HandleFunc("POST /refund", e.guard(e.refund))
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return srv
}

func do(t *testing.T, method, url, body string) (int, string) {
	t.Helper()
	req, _ := http.NewRequest(method, url, strings.NewReader(body))
	req.Header.Set("Authorization", "Bearer sk_test_local")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var sb strings.Builder
	buf := make([]byte, 512)
	for {
		n, err := resp.Body.Read(buf)
		sb.Write(buf[:n])
		if err != nil {
			break
		}
	}
	return resp.StatusCode, sb.String()
}

func TestResolveNamesTheHolderUnlessTheNumberIsUnknownOrSomeoneElses(t *testing.T) {
	srv := serve(t)
	if code, body := do(t, "GET", srv.URL+"/bank/resolve?account_number=0123456789&bank_code=058&holder=Adaeze+Okafor", ""); code != 200 || !strings.Contains(body, "ADAEZE OKAFOR") {
		t.Fatalf("a normal number: %d %s", code, body)
	}
	if code, _ := do(t, "GET", srv.URL+"/bank/resolve?account_number=0012345678&bank_code=058&holder=Adaeze+Okafor", ""); code != 422 {
		t.Fatalf("a 00 number: %d", code)
	}
	if code, body := do(t, "GET", srv.URL+"/bank/resolve?account_number=1123456789&bank_code=058&holder=Adaeze+Okafor", ""); code != 200 || strings.Contains(body, "ADAEZE") {
		t.Fatalf("an 11 number is someone else: %d %s", code, body)
	}
	req, _ := http.NewRequest("GET", srv.URL+"/bank/resolve?account_number=0123456789", nil)
	if resp, _ := http.DefaultClient.Do(req); resp.StatusCode != 401 {
		t.Fatalf("no key: %d", resp.StatusCode)
	}
}

func TestATransferReferenceIsAcceptedOnce(t *testing.T) {
	srv := serve(t)
	body := `{"amount":4050000,"recipient":"RCP_1","reference":"po_abc"}`
	if code, out := do(t, "POST", srv.URL+"/transfer", body); code != 200 || !strings.Contains(out, "TRF_") {
		t.Fatalf("first transfer: %d %s", code, out)
	}
	if code, out := do(t, "POST", srv.URL+"/transfer", body); code != 400 || !strings.Contains(out, "Duplicate Transfer Reference") {
		t.Fatalf("second transfer: %d %s", code, out)
	}
	if code, _ := do(t, "POST", srv.URL+"/refund", `{"transaction":"pi_1","amount":100}`); code != 200 {
		t.Fatalf("refund: %d", code)
	}
}
