"use client";

// F3-2: the author's Delete Post asks first, then the post leaves every list.
import type { Post } from "@/models";
import { deletePost } from "@/controllers/post-events";
import { postsRepo } from "@/models/repositories/posts-repo";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { useToasts } from "../toast-context";

export function DeletePostDialog({
  post,
  onOpenChange,
  onDeleted,
}: {
  post: Post | null;
  onOpenChange: (open: boolean) => void;
  /** The post is gone; a screen that is only this post leaves. */
  onDeleted?: (post: Post) => void;
}) {
  const t = useT();
  const { showToast } = useToasts();
  const confirm = () => {
    if (!post) return;
    // The post leaves every list now; a failure brings it back with a message.
    onOpenChange(false);
    onDeleted?.(post);
    deletePost(post, () => postsRepo.remove(post.id)).then(
      () => showToast({ kind: "success", message: N_("Post deleted") }),
      () =>
        showToast({
          kind: "error",
          message: N_("Post not deleted. Try again."),
        }),
    );
  };

  return (
    <Sheet
      open={post !== null}
      onOpenChange={onOpenChange}
      title={t("Delete Post?")}
      centered
      size="narrow"
    >
      <div className="flex flex-col gap-4">
        <p className="text-body text-text-2">
          {t(
            "It leaves your profile and every feed, and it cannot be recovered.",
          )}
        </p>
        <footer className="flex gap-2">
          <Button
            kind="secondary"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {t("Cancel")}
          </Button>
          <Button kind="destructive" className="flex-1" onClick={confirm}>
            {t("Delete Post")}
          </Button>
        </footer>
      </div>
    </Sheet>
  );
}
