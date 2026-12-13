// Mock: /api/v1/designer/garment-sketches — create a sketch, list the designer's own.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { createSketch, listSketches } from "@/mocks/try-on-store";
import type { SketchInput } from "@/models";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<Partial<SketchInput>>(request);
    return jsonResponse(createSketch(actorUsername(request), body), 201);
  });
}

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse({
      items: listSketches(actorUsername(request)),
      next_cursor: null,
    }),
  );
}
