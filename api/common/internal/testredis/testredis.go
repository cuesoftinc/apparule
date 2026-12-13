// Package testredis gives each test a key prefix on a shared Redis, and
// clears the prefixes a killed run left behind.
package testredis

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

// Root starts every test prefix; Sweep deletes only keys under it.
const Root = "apparule_redistest_"

// A live run keeps <prefix>:alive set; it expires AliveTTL after the run dies.
const (
	AliveTTL = time.Minute
	beat     = 5 * time.Second
)

func alive(prefix string) string { return prefix + ":alive" }

// Prefix sweeps the server, then returns a new prefix that stays alive until
// the test ends, when every key under it is deleted.
func Prefix(t testing.TB, client *redis.Client) string {
	t.Helper()
	ctx := context.Background()
	if _, err := Sweep(ctx, client); err != nil {
		t.Fatal(err)
	}
	p := fmt.Sprintf("%s%d", Root, time.Now().UnixNano())
	if err := client.Set(ctx, alive(p), 1, AliveTTL).Err(); err != nil {
		t.Fatal(err)
	}
	done, stopped := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(stopped)
		tick := time.NewTicker(beat)
		defer tick.Stop()
		for {
			select {
			case <-done:
				return
			case <-tick.C:
				_ = client.Set(ctx, alive(p), 1, AliveTTL).Err()
			}
		}
	}()
	t.Cleanup(func() {
		close(done)
		<-stopped
		if err := DeletePrefix(ctx, client, p); err != nil {
			t.Errorf("delete %s keys: %v", p, err)
		}
	})
	return p
}

// Sweep deletes every test prefix whose alive key has expired, which only a
// killed run leaves, and returns those prefixes.
func Sweep(ctx context.Context, client *redis.Client) ([]string, error) {
	seen := map[string]bool{}
	iter := client.Scan(ctx, 0, Root+"*", 1000).Iterator()
	for iter.Next(ctx) {
		p, _, _ := strings.Cut(iter.Val(), ":")
		seen[p] = true
	}
	if err := iter.Err(); err != nil {
		return nil, err
	}
	var swept []string
	for p := range seen {
		n, err := client.Exists(ctx, alive(p)).Result()
		if err != nil {
			return swept, err
		}
		if n > 0 {
			continue
		}
		if err := DeletePrefix(ctx, client, p); err != nil {
			return swept, err
		}
		swept = append(swept, p)
	}
	return swept, nil
}

// DeletePrefix deletes every key under prefix, its alive key included.
func DeletePrefix(ctx context.Context, client *redis.Client, prefix string) error {
	if !strings.HasPrefix(prefix, Root) || strings.ContainsAny(prefix, ":*?[]\\") {
		return fmt.Errorf("testredis: %q is not a test prefix", prefix)
	}
	iter := client.Scan(ctx, 0, prefix+":*", 1000).Iterator()
	var keys []string
	for iter.Next(ctx) {
		keys = append(keys, iter.Val())
	}
	if err := iter.Err(); err != nil {
		return err
	}
	for len(keys) > 0 {
		n := min(len(keys), 500)
		if err := client.Unlink(ctx, keys[:n]...).Err(); err != nil {
			return err
		}
		keys = keys[n:]
	}
	return nil
}

// Count returns how many keys are under prefix.
func Count(ctx context.Context, client *redis.Client, prefix string) (int, error) {
	n := 0
	iter := client.Scan(ctx, 0, prefix+":*", 1000).Iterator()
	for iter.Next(ctx) {
		n++
	}
	return n, iter.Err()
}
