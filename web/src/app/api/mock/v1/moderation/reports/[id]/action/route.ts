// Mock: POST /api/v1/moderation/reports/{id}/action — the staff actions of
// api.md §5 (A-6; audit via actioned_by); a conversation report names the
// member (account) and the held messages (message_ids) it acts on.
import {
  actorUsername,
  handle,
  jsonResponse,
  MockApiError,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";
import type { ModerationAction, ModerationActionInput } from "@/models";

type Params = { params: Promise<{ id: string }> };

const ACTIONS: ModerationAction[] = [
  "hide_post",
  "hide_story",
  "hide_event",
  "hide_review",
  "cut_live",
  "pause_ad",
  "restrict_messaging",
  "suspend_account",
  "remove_message",
  "remove_member",
  "dismiss",
];

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    const body = await readJson<
      { action?: ModerationAction } & ModerationActionInput
    >(request);
    if (!body.action || !ACTIONS.includes(body.action)) {
      throw new MockApiError(
        "validation_failed",
        "action is not one staff can take",
        422,
      );
    }
    if (
      body.action === "restrict_messaging" &&
      body.days !== 7 &&
      body.days !== 30
    ) {
      throw new MockApiError(
        "validation_failed",
        "restrict_messaging takes days of 7 or 30",
        422,
      );
    }
    return jsonResponse(
      getStore().actOnReport(id, actorUsername(request), body.action, {
        days: body.days,
        account: body.account,
        message_ids: body.message_ids,
      }),
    );
  });
}
