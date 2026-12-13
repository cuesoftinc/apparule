// Mock: POST /api/v1/designer/clients/{id}/sessions — measure a client: tape
// values typed by hand, or two photos with a height and an optional weight
// taken on their behalf (R21, R38).
import {
  actorUsername,
  handle,
  jsonResponse,
  MockApiError,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";

type Ctx = { params: Promise<{ id: string }> };

export async function POST(request: Request, { params }: Ctx) {
  return handle(async () => {
    const store = getStore();
    const actor = actorUsername(request);
    const client = store.clientBook.target(actor, (await params).id);
    const weightOf = (raw: unknown) => {
      if (raw === null || raw === undefined || raw === "") return null;
      return Number(raw);
    };
    if (request.headers.get("content-type")?.includes("multipart/form-data")) {
      const form = await request.formData();
      const front = form.get("image_front");
      const side = form.get("image_side");
      if (!(front instanceof File) || !(side instanceof File)) {
        throw new MockApiError(
          "validation_failed",
          "image_front and image_side files are required",
          422,
        );
      }
      const weight = weightOf(form.get("input_weight_kg"));
      if (weight !== null) store.clientBook.checkWeight(weight);
      const session = store.createCaptureSession(
        actor,
        {
          input_height_cm: Number(form.get("input_height_cm")),
          filenameFront: front.name,
          filenameSide: side.name,
        },
        { id: client.id, template: client.template },
      );
      if (weight !== null) store.clientBook.setWeight(session.id, weight);
      return jsonResponse(session, 201);
    }
    const body = await readJson<{
      method?: string;
      measurements?: { name: string; value_cm: number }[];
      input_height_cm?: number;
      input_weight_kg?: number;
    }>(request);
    if (body.method === "manual" || !body.input_height_cm) {
      const typed = store.createManualSession(
        actor,
        {
          measurements: body.measurements ?? [],
          input_height_cm: body.input_height_cm,
          input_weight_kg: body.input_weight_kg,
        },
        client.id,
      );
      if (typed.input_weight_kg != null) {
        store.clientBook.setWeight(typed.id, typed.input_weight_kg);
      }
      return jsonResponse(typed, 201);
    }
    const weight = weightOf(body.input_weight_kg);
    if (weight !== null) store.clientBook.checkWeight(weight);
    const session = store.createCaptureSession(
      actor,
      {
        input_height_cm: body.input_height_cm,
        filenameFront: "",
        filenameSide: "",
      },
      { id: client.id, template: client.template },
    );
    if (weight !== null) store.clientBook.setWeight(session.id, weight);
    return jsonResponse(session, 201);
  });
}
