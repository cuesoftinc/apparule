-- A garment keeps its category (top, bottom or outfit) across redraws of an unchanged post: the first reading sets it, a redraw
-- gets it back in its request, and a change to the post's photos, caption or tags (input_hash) clears it so the next reading starts over.
ALTER TABLE post_garment3d ADD COLUMN category text CHECK (category IN ('top', 'bottom', 'outfit')), ADD COLUMN input_hash text;
