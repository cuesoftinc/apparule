import { BodyViewer } from "@/components/body-viewer/BodyViewer";

// Dev-only (page.dev.tsx is routed by `next dev` alone, see next.config.ts):
// the photoreal body viewer on the committed sample model.
export const metadata = { title: "Body viewer — Apparule dev" };

export default function DevBodyViewerPage() {
  return (
    <main className="mx-auto flex w-full max-w-3xl flex-col gap-4 p-4">
      <h1 className="text-title font-semibold">Body viewer</h1>
      <BodyViewer
        modelUrl="/dev/body-viewer/asset/sample.glb"
        hdriUrl="/dev/body-viewer/asset/studio.hdr"
        initialView="front"
      />
    </main>
  );
}
