import { BodyViewer } from "@/components/body-viewer/BodyViewer";
import type { BodyView } from "@/components/body-viewer/bodyScene";

// Dev-only (page.dev.tsx is routed by `next dev` alone, see next.config.ts):
// the photoreal body viewer on a model in web/dev-assets (sample by default;
// ?model=name picks name.glb, ?view=front|side|back the view).
export const metadata = { title: "Body viewer — Apparule dev" };

const VIEWS: BodyView[] = ["front", "side", "back"];

export default async function DevBodyViewerPage({
  searchParams,
}: {
  searchParams: Promise<{ model?: string; view?: string }>;
}) {
  const { model, view } = await searchParams;
  const name = model && /^[a-z0-9_-]+$/.test(model) ? model : "sample";
  const initialView = VIEWS.find((v) => v === view) ?? "front";
  return (
    <main className="mx-auto flex w-full max-w-3xl flex-col gap-4 p-4">
      <h1 className="text-title font-semibold">Body viewer</h1>
      <BodyViewer
        modelUrl={`/dev/body-viewer/asset/${name}.glb`}
        hdriUrl="/dev/body-viewer/asset/studio.hdr"
        initialView={initialView}
      />
    </main>
  );
}
