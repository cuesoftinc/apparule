-- A seller may say how long the garment is (cm, hem to the highest point), so a photo that cuts off the hem still gets the right length in its
-- 3D garment. The garment reader flags a photo whose hem is out of frame (hem_cut), which is when the app asks for it.
ALTER TABLE post ADD COLUMN garment_length_cm numeric(5,1) CHECK (garment_length_cm BETWEEN 20 AND 300);
ALTER TABLE post_garment3d ADD COLUMN hem_cut boolean NOT NULL DEFAULT false;
