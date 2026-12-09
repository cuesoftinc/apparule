package service

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Staff actions on chat reports (ruling C115, flows/trust-safety.md §1, §4).

// removeMessages removes messages for every participant: each row becomes the
// tombstone the sender's own delete leaves (participants read "Message
// deleted"), its photo is dropped and its shared look unlinked, and nothing
// is pushed or notified again. The evidence hold keeps the text, the shared
// look and a copy of the photo for staff and the report until it expires (30
// days, §2). conv, when set, is the conversation every message must sit in.
func (s *Services) removeMessages(ctx context.Context, tx pgx.Tx, conv string, ids []string, after *staffAfter) error {
	for _, id := range ids {
		m, err := repository.ChatMessageAny(ctx, tx, id)
		if errors.Is(err, repository.ErrNotFound) && conv == "" {
			// The conversation is gone: nothing is left to remove, and the hold stays.
			continue
		}
		if err != nil {
			return err
		}
		if conv != "" && m.ConversationID != conv {
			return invalid("message_ids names a message outside the reported conversation")
		}
		if m.Kind == "system" {
			return invalid("a system line is not a message staff remove")
		}
		if m.DeletedAt != nil {
			continue
		}
		if err := repository.Tombstone(ctx, tx, m.ConversationID, m.ID); err != nil {
			return err
		}
		if m.MediaID != nil {
			if err := repository.DropMedia(ctx, tx, *m.MediaID); err != nil {
				return err
			}
			if m.MediaKey != nil {
				after.keys = append(after.keys, *m.MediaKey)
			}
		}
		members, err := repository.MembersOf(ctx, tx, m.ConversationID)
		if err != nil {
			return err
		}
		after.ping.add(m.ConversationID, m.ID, activeOthers(members, "")...)
	}
	return nil
}

// reportedMember is the account a conversation report acts on: someone who is
// or was a member of the reported conversation.
func (s *Services) reportedMember(ctx context.Context, tx pgx.Tx, conv, who string) (string, error) {
	id, err := repository.ConversationMemberID(ctx, tx, conv, who)
	if errors.Is(err, repository.ErrNotFound) {
		return "", invalid("account is not a member of the reported conversation")
	}
	return id, err
}

// removeGroupMember takes a reported member out of a group, as its owner's
// Remove does: the group gets a line ("Apparule removed {name}"), the member
// keeps what they could read until then, and an owner's role passes to whoever
// has been in the group longest.
func (s *Services) removeGroupMember(ctx context.Context, tx pgx.Tx, conv, who string, after *staffAfter) error {
	kind, err := repository.ConversationKind(ctx, tx, conv)
	if errors.Is(err, repository.ErrNotFound) {
		return invalid("the reported conversation no longer exists")
	}
	if err != nil {
		return err
	}
	if kind != conversationKindGroup {
		return invalid("remove_member applies to a group")
	}
	account, err := s.reportedMember(ctx, tx, conv, who)
	if err != nil {
		return err
	}
	if err := repository.LockMembers(ctx, tx, conv); err != nil {
		return err
	}
	members, err := repository.MembersOf(ctx, tx, conv)
	if err != nil {
		return err
	}
	var target *repository.MemberRow
	for i := range members {
		if members[i].AccountID == account && (members[i].State == conversationStateActive || members[i].State == conversationStateRequest) {
			target = &members[i]
		}
	}
	if target == nil {
		return invalid("account is no longer in the group")
	}
	if target.Role == "owner" {
		for _, m := range members {
			if m.AccountID != account && m.State == conversationStateActive {
				if err := repository.SetMemberRole(ctx, tx, conv, m.AccountID, "owner"); err != nil {
					return err
				}
				break
			}
		}
		if err := repository.SetMemberRole(ctx, tx, conv, account, "member"); err != nil {
			return err
		}
	}
	moved, err := repository.MoveMember(ctx, tx, conv, account, []string{conversationStateActive, conversationStateRequest}, conversationStateRemoved)
	if err != nil {
		return err
	}
	if !moved {
		return invalid("account is no longer in the group")
	}
	peers, err := repository.PeersByID(ctx, tx, []string{account})
	if err != nil {
		return err
	}
	line, err := s.systemLine(ctx, tx, conv, "Apparule removed "+peers[account].DisplayName)
	if err != nil {
		return err
	}
	after.ping.add(conv, line.ID, append(activeOthers(members, account), account)...)
	return nil
}
