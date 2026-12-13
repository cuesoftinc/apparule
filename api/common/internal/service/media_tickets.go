package service

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// StartMedia is POST /media/tickets: a composer batch (post, designers), a
// story (any account, one item), a Reel (designers, one video), an ad
// creative (designers, one item), an event cover (designers and staff, one
// image), a live cover (designers, one image), a garment sketch
// (designers, one image, safety-checked only) or a profile photo (any
// account, one square image, safety-checked only). The gate runs on upload as
// for posts.
func (s *Services) StartMedia(ctx context.Context, p *Principal, kind string, count int) (*model.MediaBatch, error) {
	switch kind {
	case "", "post":
		return s.StartPostMedia(ctx, p, count)
	case "story", "reel", "ad_creative":
		if kind != "story" {
			if _, err := requireReelDesigner(p); err != nil {
				return nil, err
			}
		}
		if count != 1 {
			return nil, invalid("count must be 1 for a " + kind)
		}
		return s.startVideoBatch(ctx, p, kind)
	case "event_cover", "live_cover":
		if kind == "event_cover" {
			if err := eventCoverUploader(p); err != nil {
				return nil, err
			}
		} else if _, err := requireDesigner(p, "Live streams are for designer accounts"); err != nil {
			return nil, err
		}
		if count != 1 {
			return nil, invalid("count must be 1 for a " + kind)
		}
		return s.startBatch(ctx, p, kind, nil, 1)
	case "sketch":
		if _, err := requireDesigner(p, "Enable a designer profile to sketch"); err != nil {
			return nil, err
		}
		if count != 1 {
			return nil, invalid("count must be 1 for a sketch")
		}
		return s.startBatch(ctx, p, kind, nil, 1)
	case "avatar":
		if count != 1 {
			return nil, invalid("count must be 1 for an avatar")
		}
		return s.startBatch(ctx, p, kind, nil, 1)
	}
	return nil, invalid("kind must be post, story, reel, ad_creative, event_cover, live_cover, sketch or avatar")
}

// eventCoverUploader adds the model role to the event hosts: a model's portfolio pictures use the same kind.
func eventCoverUploader(p *Principal) error {
	if p.IsModel() {
		return nil
	}
	return eventStaffOrDesigner(p)
}

// startVideoBatch reserves a one-item batch of a social kind; its ticket
// allows a clip, so the size limit is the video one.
func (s *Services) startVideoBatch(ctx context.Context, p *Principal, kind string) (*model.MediaBatch, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.requireVideoKind(kind); err != nil {
		return nil, err
	}
	var out *model.MediaBatch
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.checkUploadsNotPaused(ctx, tx, p); err != nil {
			return err
		}
		if err := s.checkQuota(ctx, tx, p); err != nil {
			return err
		}
		id, err := repository.InsertMediaBatch(ctx, tx, p.AccountID, kind, nil)
		if err != nil {
			return err
		}
		upload, err := s.issueTicket(ctx, tx, ticketRequest(p.AccountID, kind, id, 1, videoMaxBytes))
		if err != nil {
			return err
		}
		out = &model.MediaBatch{ID: id, Kind: kind, Status: "awaiting_upload", Items: []model.MediaItem{}, Upload: upload}
		return nil
	})
	return out, err
}

// requireVideoKind refuses a story, Reel or ad creative ticket the deployment
// cannot take: a Reel needs the transcoder behind it, an ad creative the ad
// checks, and a story the gate every image passes.
func (s *Services) requireVideoKind(kind string) error {
	switch kind {
	case "reel":
		return s.require(capability.Reels)
	case "ad_creative":
		return s.require(capability.AdsMedia)
	}
	return s.require(capability.UploadsImages)
}
