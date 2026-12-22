// Command paystackemulator is the part of Paystack's API commerce calls for
// money leaving the platform, for the local stack where no Paystack key
// exists (compose only): bank-account resolution, transfer recipients,
// transfers, refunds and the reconciliation lists. Point commerce's
// PAYSTACK_BASE_URL at it with any secret key.
//
// A bank account resolves to the holder name commerce hints at (the
// designer's own name, upper-cased, as banks return it); numbers starting 00
// are not found and numbers starting 11 resolve to someone else, so the
// not-found and name-mismatch states can be reached on a phone. A transfer
// reference is accepted once.
package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
)

type emulator struct {
	mu        sync.Mutex
	transfers map[string]map[string]any
	refunds   []map[string]any
	nextID    int64
}

func token(n int) string {
	b := make([]byte, n)
	_, _ = rand.Read(b)
	return strings.ToUpper(hex.EncodeToString(b))
}

func (e *emulator) authorised(r *http.Request) bool {
	return strings.HasPrefix(r.Header.Get("Authorization"), "Bearer ")
}

func reply(w http.ResponseWriter, status int, ok bool, message string, data any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]any{"status": ok, "message": message, "data": data})
}

func (e *emulator) guard(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !e.authorised(r) {
			reply(w, http.StatusUnauthorized, false, "Invalid key", nil)
			return
		}
		next(w, r)
	}
}

func (e *emulator) resolve(w http.ResponseWriter, r *http.Request) {
	number := r.URL.Query().Get("account_number")
	if len(number) != 10 || strings.Trim(number, "0123456789") != "" || strings.HasPrefix(number, "00") {
		reply(w, http.StatusUnprocessableEntity, false, "Could not resolve account name. Check parameters or try again.", nil)
		return
	}
	name := strings.ToUpper(strings.TrimSpace(r.URL.Query().Get("holder")))
	if name == "" || strings.HasPrefix(number, "11") {
		name = "ADEBAYO OLUWASEUN TUNDE"
	}
	reply(w, http.StatusOK, true, "Account number resolved", map[string]any{"account_number": number, "account_name": name})
}

func (e *emulator) recipient(w http.ResponseWriter, _ *http.Request) {
	reply(w, http.StatusOK, true, "Recipient created", map[string]any{"recipient_code": "RCP_" + token(6), "active": true})
}

func (e *emulator) transfer(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Amount    int64  `json:"amount"`
		Recipient string `json:"recipient"`
		Reference string `json:"reference"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<16)).Decode(&in) != nil || in.Amount < 1 || in.Recipient == "" || in.Reference == "" {
		reply(w, http.StatusBadRequest, false, "Invalid transfer", nil)
		return
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	if _, seen := e.transfers[in.Reference]; seen {
		reply(w, http.StatusBadRequest, false, "Duplicate Transfer Reference", nil)
		return
	}
	t := map[string]any{"transfer_code": "TRF_" + token(6), "reference": in.Reference, "amount": in.Amount, "recipient": in.Recipient, "status": "success", "currency": "NGN"}
	e.transfers[in.Reference] = t
	slog.Info("transfer", "reference", in.Reference, "amount", in.Amount)
	reply(w, http.StatusOK, true, "Transfer has been queued", t)
}

func (e *emulator) refund(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Transaction  string `json:"transaction"`
		Amount       int64  `json:"amount"`
		MerchantNote string `json:"merchant_note"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<16)).Decode(&in) != nil || in.Amount < 1 || in.Transaction == "" {
		reply(w, http.StatusBadRequest, false, "Invalid refund", nil)
		return
	}
	e.mu.Lock()
	e.nextID++
	rf := map[string]any{"id": 9000 + e.nextID, "transaction": in.Transaction, "amount": in.Amount, "status": "processed", "currency": "NGN", "merchant_note": in.MerchantNote}
	e.refunds = append(e.refunds, rf)
	e.mu.Unlock()
	slog.Info("refund", "transaction", in.Transaction, "amount", in.Amount)
	reply(w, http.StatusOK, true, "Refund has been queued for processing", rf)
}

// verifyTransfer answers as Paystack does: the transfer made under the reference, or 404 "Transfer not found".
func (e *emulator) verifyTransfer(w http.ResponseWriter, r *http.Request) {
	e.mu.Lock()
	t, ok := e.transfers[r.PathValue("reference")]
	e.mu.Unlock()
	if !ok {
		reply(w, http.StatusNotFound, false, "Transfer not found", nil)
		return
	}
	reply(w, http.StatusOK, true, "Transfer retrieved", t)
}

func (e *emulator) listTransfers(w http.ResponseWriter, _ *http.Request) {
	e.mu.Lock()
	out := make([]map[string]any, 0, len(e.transfers))
	for _, t := range e.transfers {
		out = append(out, t)
	}
	e.mu.Unlock()
	reply(w, http.StatusOK, true, "Transfers retrieved", out)
}

// listRefunds pages as Paystack does (perPage, page from 1), so a client that
// reads every page stops.
func (e *emulator) listRefunds(w http.ResponseWriter, r *http.Request) {
	per, _ := strconv.Atoi(r.URL.Query().Get("perPage"))
	if per < 1 {
		per = 50
	}
	page, _ := strconv.Atoi(r.URL.Query().Get("page"))
	if page < 1 {
		page = 1
	}
	e.mu.Lock()
	all := append([]map[string]any{}, e.refunds...)
	e.mu.Unlock()
	from, to := min((page-1)*per, len(all)), min(page*per, len(all))
	reply(w, http.StatusOK, true, "Refunds retrieved", all[from:to])
}

func (e *emulator) listTransactions(w http.ResponseWriter, _ *http.Request) {
	reply(w, http.StatusOK, true, "Transactions retrieved", []map[string]any{})
}

func env(k, d string) string {
	if v := strings.TrimSpace(os.Getenv(k)); v != "" {
		return v
	}
	return d
}

func main() {
	e := &emulator{transfers: map[string]map[string]any{}}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /bank/resolve", e.guard(e.resolve))
	mux.HandleFunc("POST /transferrecipient", e.guard(e.recipient))
	mux.HandleFunc("POST /transfer", e.guard(e.transfer))
	mux.HandleFunc("POST /refund", e.guard(e.refund))
	mux.HandleFunc("GET /transfer", e.guard(e.listTransfers))
	mux.HandleFunc("GET /transfer/verify/{reference}", e.guard(e.verifyTransfer))
	mux.HandleFunc("GET /refund", e.guard(e.listRefunds))
	mux.HandleFunc("GET /transaction", e.guard(e.listTransactions))
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte("ok")) })
	addr := ":" + env("PORT", "8092")
	slog.Info("paystack emulator", "addr", addr)
	if err := http.ListenAndServe(addr, mux); err != nil {
		slog.Error("paystack emulator stopped", "error", err)
		os.Exit(1)
	}
}
