package config

import "testing"

func TestTaggingSettings(t *testing.T) {
	off := loadWith(t, map[string]string{"ANTHROPIC_API_KEY": "", "TAGGER_MODEL": "", "POST_TAGS_BACKFILL": ""})
	if off.Tagging.Enabled() || off.Tagging.BackfillWrite {
		t.Fatalf("tagging is on without a key: %+v", off.Tagging)
	}
	on := loadWith(t, map[string]string{"ANTHROPIC_API_KEY": " sk-test ", "TAGGER_MODEL": "claude-opus-5-5", "POST_TAGS_BACKFILL": "write"})
	if !on.Tagging.Enabled() || on.Tagging.APIKey != "sk-test" || on.Tagging.Model != "claude-opus-5-5" || !on.Tagging.BackfillWrite {
		t.Fatalf("tagging settings: %+v", on.Tagging)
	}
	if on.Tagging.BackfillRequeue {
		t.Fatal("write is not requeue")
	}
	if loadWith(t, map[string]string{"ANTHROPIC_API_KEY": "k", "POST_TAGS_BACKFILL": "yes"}).Tagging.BackfillWrite {
		t.Fatal("only the words write and requeue turn the backfill on")
	}
	requeue := loadWith(t, map[string]string{"ANTHROPIC_API_KEY": "k", "POST_TAGS_BACKFILL": "requeue"}).Tagging
	if !requeue.BackfillWrite || !requeue.BackfillRequeue {
		t.Fatalf("requeue writes too: %+v", requeue)
	}
}
