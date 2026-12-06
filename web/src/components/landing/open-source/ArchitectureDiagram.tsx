import clsx from "clsx";
import { TYPE } from "../landing-type";

// Architecture Diagram (Figma): Diagram Node boxes and hairline connectors, clients to the Go API to Python CV to the stores.
function Node({ children }: { children: string }) {
  return (
    <div
      className={clsx(
        TYPE.captionPrimary,
        "flex h-9 items-center justify-center rounded-xl border border-ln-line bg-ln-surface px-2 text-center",
      )}
    >
      {children}
    </div>
  );
}

function Connector() {
  return <span aria-hidden="true" className="h-6 w-px bg-ln-line-strong" />;
}

export function ArchitectureDiagram() {
  return (
    <div
      data-testid="architecture-diagram"
      role="img"
      aria-label="Architecture: the Flutter app and Next.js web talk to the Go API (api/common), which calls the Python CV service (MediaPipe + Anny) and stores data in Postgres and S3 media storage"
      className="w-full"
    >
      <div className="grid grid-cols-2 gap-5">
        <Node>Flutter app</Node>
        <Node>Next.js web</Node>
      </div>
      <div className="grid grid-cols-2 justify-items-center gap-5">
        <Connector />
        <Connector />
      </div>
      <Node>Go API · api/common</Node>
      <div className="flex justify-center">
        <Connector />
      </div>
      <Node>Python CV · MediaPipe + Anny</Node>
      <div className="flex justify-center">
        <Connector />
      </div>
      <div className="grid grid-cols-2 gap-5">
        <Node>Postgres</Node>
        <Node>S3 media</Node>
      </div>
    </div>
  );
}
