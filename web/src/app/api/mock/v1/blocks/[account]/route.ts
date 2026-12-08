// Mock: POST/DELETE /api/v1/blocks/{account} — silent (data-model §6.2); a
// new block files a staff row naming where it was made (Apple 1.2).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getLiveStore } from "@/mocks/live-store";
import { messagePerson } from "@/mocks/messages-store";
import { getReelsStore } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ account: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { account } = await params;
    // The body is optional: where the block was made, for the staff row.
    const from = (await request.json().catch(() => null)) as {
      from_kind?: string;
      from_id?: string;
    } | null;
    // Designers, hosts, commenters and chat members the Reels, live and
    // messages stores seed have no account in the main store; the block
    // still stands for them.
    const seeded =
      messagePerson(account) ??
      (getReelsStore().knowsDesigner(account) ||
      getLiveStore().knowsHost(account)
        ? {
            id: `acc-${account}`,
            username: account,
            display_name: account,
            avatar_url: null,
          }
        : undefined);
    getStore().setBlock(actorUsername(request), account, true, from, seeded);
    return noContent();
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { account } = await params;
    getStore().setBlock(actorUsername(request), account, false);
    return noContent();
  });
}
