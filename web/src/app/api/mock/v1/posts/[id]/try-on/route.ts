// Mock: GET /api/v1/posts/{id}/try-on — the fabrics and colours a look is made in.
import { handle, jsonResponse } from "@/mocks/http";

export async function GET() {
  return handle(() =>
    jsonResponse({
      garment: {
        fabrics: [
          { id: "aso-oke", name: "Aso Oke" },
          { id: "ankara", name: "Ankara" },
        ],
        colours: [
          { id: "indigo", name: "Indigo", tone: "indigo" },
          { id: "rose", name: "Rose", tone: "rose" },
        ],
      },
    }),
  );
}
