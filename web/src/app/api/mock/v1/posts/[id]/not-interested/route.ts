// Mock: POST/DELETE /api/v1/posts/{id}/not-interested — idempotent; the client hides the post, so there is nothing to keep.
import { handle, noContent } from "@/mocks/http";

export async function POST() {
  return handle(async () => noContent());
}

export async function DELETE() {
  return handle(async () => noContent());
}
