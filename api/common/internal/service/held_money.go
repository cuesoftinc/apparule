package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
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
		}
		if err := json.Unmarshal(env.Data, &m); err != nil || m.CampaignID == "" || m.AsOf.IsZero() {
			return false, errors.New("campaign state without a campaign id or as_of")
		}
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ad_campaign WHERE id = $1 AND commerce_state_at >= $2)`,
				m.CampaignID, m.AsOf).Scan(&applied)
		})
		return applied, err
	}
	return false, fmt.Errorf("%q is not a money event", env.Type)
}
