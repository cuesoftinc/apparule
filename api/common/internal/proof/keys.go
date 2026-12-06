package proof

import (
	"context"
	"errors"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// PostgresKeys keeps App Attest keys in Postgres.
type PostgresKeys struct {
	DB  *repository.DB
	Now func() time.Time
}

func (p PostgresKeys) now() time.Time {
	if p.Now != nil {
		return p.Now()
	}
	return time.Now().UTC()
}

func (p PostgresKeys) Get(ctx context.Context, id string) (*Key, error) {
	k, err := p.DB.AppAttestKey(ctx, id)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, ErrKeyUnknown
	}
	if err != nil {
		return nil, err
	}
	return &Key{ID: k.KeyID, PublicKey: k.PublicKey, Counter: k.Counter, Environment: k.Environment}, nil
}

func (p PostgresKeys) Register(ctx context.Context, k Key) error {
	err := p.DB.InsertAppAttestKey(ctx, repository.AppAttestKey{KeyID: k.ID, PublicKey: k.PublicKey, Counter: k.Counter, Environment: k.Environment}, p.now())
	if errors.Is(err, repository.ErrConflict) {
		return ErrKeyExists
	}
	return err
}

func (p PostgresKeys) AdvanceCounter(ctx context.Context, id string, counter uint32) (bool, error) {
	return p.DB.AdvanceAppAttestCounter(ctx, id, counter, p.now())
}
