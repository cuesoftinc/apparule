import { describe, expect, it } from "vitest";
import { uploadPath } from "./upload";

describe("uploadPath", () => {
  it("sends an absolute ticket URL through the site's own uploads relay", () => {
    expect(
      uploadPath(
        "https://apparule-api-uploads-1.us-central1.run.app/api/v1/uploads",
      ),
    ).toBe("/v1/uploads");
  });
  it("keeps a relative path as it is", () => {
    expect(uploadPath("/v1/uploads")).toBe("/v1/uploads");
  });
});
