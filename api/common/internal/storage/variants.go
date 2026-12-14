package storage

import (
	"context"
	"errors"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	gcs "cloud.google.com/go/storage"
	"github.com/minio/minio-go/v7"
)

// VariantsMeta is the custom metadata key on a picture's master that lists
// the widths of the WebP copies that exist beside it ("320,640,1080").
// api/uploads writes it with the master, after its copies; the backfill
// (api/uploads/scripts/backfill-image-variants.mts) writes it once it has
// written every copy. A Copy keeps it. A master without it has no copy on
// offer, whatever the bucket holds.
const VariantsMeta = "variants"

// variantReader is a store that reads a master's recorded copy widths.
type variantReader interface {
	Variants(ctx context.Context, key string) ([]int, error)
}

// Variants are the copy widths recorded on master, ascending; none where
// the master records none or the store cannot read the record.
func Variants(ctx context.Context, s Store, master string) ([]int, error) {
	if r, ok := s.(variantReader); ok {
		return r.Variants(ctx, master)
	}
	return nil, nil
}

// parseVariants reads a VariantsMeta value; it keeps only the known ladder
// widths, so a stray value never names a copy api/uploads does not write.
func parseVariants(v string) []int {
	var out []int
	for _, part := range strings.Split(v, ",") {
		w, err := strconv.Atoi(strings.TrimSpace(part))
		if err == nil && slices.Contains(LadderWidths, w) && !slices.Contains(out, w) {
			out = append(out, w)
		}
	}
	slices.Sort(out)
	return out
}

func (s *gcsStore) Variants(ctx context.Context, key string) ([]int, error) {
	attrs, err := s.bucket.Object(key).Attrs(ctx)
	if errors.Is(err, gcs.ErrObjectNotExist) {
		return nil, ErrMissing
	}
	if err != nil {
		return nil, err
	}
	return parseVariants(attrs.Metadata[VariantsMeta]), nil
}

func (s *s3Store) Variants(ctx context.Context, key string) ([]int, error) {
	info, err := s.client.StatObject(ctx, s.bucket, key, minio.StatObjectOptions{})
	if minio.ToErrorResponse(err).Code == "NoSuchKey" {
		return nil, ErrMissing
	}
	if err != nil {
		return nil, err
	}
	for k, v := range info.UserMetadata {
		if strings.EqualFold(k, VariantsMeta) {
			return parseVariants(v), nil
		}
	}
	return nil, nil
}

func (l *ladder) Variants(ctx context.Context, key string) ([]int, error) {
	return Variants(ctx, l.Store, key)
}

// variantsTTL is how long a read record is reused: a master's record only
// ever grows (the backfill adds it), so a stale answer offers fewer copies,
// never a missing one.
const variantsTTL = 10 * time.Minute

type variantsEntry struct {
	widths []int
	at     time.Time
}

type variantsCache struct {
	mu      sync.Mutex
	entries map[string]variantsEntry
}

func (c *signCache) Variants(ctx context.Context, key string) ([]int, error) {
	now := time.Now()
	c.variants.mu.Lock()
	hit, ok := c.variants.entries[key]
	c.variants.mu.Unlock()
	if ok && now.Sub(hit.at) < variantsTTL {
		return hit.widths, nil
	}
	widths, err := Variants(ctx, c.Store, key)
	if err != nil {
		return nil, err
	}
	c.variants.mu.Lock()
	defer c.variants.mu.Unlock()
	if c.variants.entries == nil || len(c.variants.entries) >= maxSigned {
		c.variants.entries = map[string]variantsEntry{}
	}
	c.variants.entries[key] = variantsEntry{widths: widths, at: now}
	return widths, nil
}
