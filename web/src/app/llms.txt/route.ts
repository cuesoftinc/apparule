import { llmsTxt } from "@/lib/llms";

// Built once per deployment: the edition and the origin are build-time.
export const dynamic = "force-static";

export function GET(): Response {
  return new Response(llmsTxt(), {
    headers: { "content-type": "text/plain; charset=utf-8" },
  });
}
