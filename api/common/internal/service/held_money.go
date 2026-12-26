package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// HeldMoneyApplied reports whether common has already applied what a held
// money event says, so its held copy is spent and `jobs resolve` may remove
// it: a payment outcome whose outcome id is stored (applied, or flagged for a
// person), a duplicate-charge acknowledgement whose provider event is
// processed, or a campaign state no newer than the one common holds. Anything
// it cannot read stays held.
func (s *Services) HeldMoneyApplied(ctx context.Context, envelope []byte) (bool, error) {
	var env struct {
		Type string          `json:"type"`
		Data json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(envelope, &env); err != nil {
		return false, fmt.Errorf("unreadable envelope: %w", err)
	}
	if len(env.Data) == 0 {
		return false, errors.New("the envelope carries no inline data (claim check): check it by hand")
	}
	var applied bool
	switch env.Type {
	case kafka.EventPaymentsOutcome:
		var m struct {
			OutcomeID       string  `json:"outcome_id"`
			Kind            string  `json:"kind"`
			ProviderEventID *string `json:"provider_event_id"`
		}
		if err := json.Unmarshal(env.Data, &m); err != nil || m.OutcomeID == "" {
			return false, errors.New("payment outcome without an outcome id")
		}
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			if m.Kind == "charge_duplicate" {
				// An acknowledgement stores no outcome row: its provider event being processed is the proof.
				if m.ProviderEventID == nil {
					return errors.New("duplicate charge acknowledgement without a provider event id")
				}
				return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM provider_event WHERE id = $1 AND processed_at IS NOT NULL)`,
					*m.ProviderEventID).Scan(&applied)
			}
			return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payment_outcome WHERE outcome_id = $1)`, m.OutcomeID).Scan(&applied)
		})
		return applied, err
	case kafka.EventAdsCampaignState:
		var m struct {
			CampaignID string    `json:"campaign_id"`
			AsOf       time.Time `json:"as_of"`
			BatchID    string    `json:"batch_id"`
		}
		if err := json.Unmarshal(env.Data, &m); err != nil || m.CampaignID == "" || m.AsOf.IsZero() {
			return false, errors.New("campaign state without a campaign id or as_of")
		}
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			// OnAdsCampaignState ignores a state for an unknown campaign: nothing is left to apply.
			var known bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ad_campaign WHERE id::text = $1)`, m.CampaignID).Scan(&known); err != nil {
				return err
			}
			if !known {
				applied = true
				return nil
			}
			// Dated as OnAdsCampaignState dates it: a spend batch's state by the batch, any other by as_of.
			at := m.AsOf
			if m.BatchID != "" {
				var err error
				if at, err = repository.AdSpendBatchAt(ctx, tx, m.CampaignID, m.BatchID); errors.Is(err, repository.ErrNotFound) {
					applied = true // and one for an unknown batch
					return nil
				} else if err != nil {
					return err
				}
			}
			return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ad_campaign WHERE id::text = $1 AND commerce_state_at >= $2)`,
				m.CampaignID, at).Scan(&applied)
		})
		return applied, err
	}
	return false, fmt.Errorf("%q is not a money event", env.Type)
}

// OutboxVouches reports whether a held command was sent by common: its type,
// request id and data (inline, or the claim check it points to) match a row in
// common's outbox (published rows kept 7 days). Claim checks under compute/
// expire after a day, so in practice a command can be vouched for, and read by
// its receiver, for about a day; after that it stays held for a person. The
// dead-letter topic is open to every worker, so this is what lets `jobs
// replay` send a command to the requests topic, which only common may publish to.
func (s *Services) OutboxVouches(ctx context.Context, envelope []byte) (bool, error) {
	var env struct {
		Type      string          `json:"type"`
		RequestID string          `json:"request_id"`
		Data      json.RawMessage `json:"data"`
		DataRef   *struct {
			Key string `json:"key"`
		} `json:"data_ref"`
	}
	if err := json.Unmarshal(envelope, &env); err != nil {
		return false, fmt.Errorf("unreadable envelope: %w", err)
	}
	data := env.Data
	if len(data) == 0 {
		if env.DataRef == nil || env.DataRef.Key == "" {
			return false, nil
		}
		var err error
		if data, err = s.Store.Get(ctx, env.DataRef.Key); err != nil {
			return false, fmt.Errorf("read the claim check: %w", err)
		}
	}
	if !json.Valid(data) {
		return false, nil
	}
	var vouched bool
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM outbox WHERE event = $1 AND payload = $2::jsonb
			AND coalesce(request_id, '') = $3 AND published_at IS NOT NULL)`, env.Type, string(data), env.RequestID).Scan(&vouched)
	})
	return vouched, err
}
