// @vitest-environment node
// check:api-shapes fails a reader that reads an API field under another name
// or nesting (the Story viewer read media_url; the API sends media.url).
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";

const SCRIPT = join(process.cwd(), "scripts/check-api-shapes.mjs");
const SPEC = `openapi: 3.1.0
paths:
  /api/v1/stories/{id}:
    get:
      responses:
        "200":
          content:
            application/json:
              schema: { $ref: "#/components/schemas/Story" }
components:
  schemas:
    Story:
      type: object
      required: [id, media]
      properties:
        id: { type: string }
        media: { type: object, required: [url], properties: { url: { type: string } } }
        look: { $ref: "#/components/schemas/StoryLook" }
    StoryLook: { type: object, properties: { post_id: { type: string }, caption: { type: string } } }
`;
const dirs: string[] = [];

function run(entity: string, repo = "") {
  const dir = mkdtempSync(join(tmpdir(), "check-api-shapes-"));
  dirs.push(dir);
  mkdirSync(join(dir, "entities"));
  mkdirSync(join(dir, "repos"));
  writeFileSync(join(dir, "spec.yaml"), SPEC);
  writeFileSync(join(dir, "entities", "story.ts"), entity);
  writeFileSync(join(dir, "repos", "stories-repo.ts"), repo);
  try {
    const out = execFileSync(
      "node",
      [
        SCRIPT,
        "--spec",
        join(dir, "spec.yaml"),
        "--entities",
        join(dir, "entities"),
        "--repos",
        join(dir, "repos"),
        "--no-go",
      ],
      { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
    );
    return { code: 0, out };
  } catch (error) {
    const e = error as { status: number; stderr: string; stdout: string };
    return { code: e.status, out: `${e.stdout}${e.stderr}` };
  }
}

afterEach(() => {
  for (const dir of dirs.splice(0))
    rmSync(dir, { recursive: true, force: true });
});

describe("check:api-shapes", () => {
  it("passes a reader that reads the API's names and nesting", () => {
    const res =
      run(`export interface StoryLook { post_id: string; caption?: string }
export interface Story {
  id: string;
  media: { url: string };
  look?: StoryLook;
}
`);
    expect(res.out).toContain("0 findings");
    expect(res.code).toBe(0);
  });

  it("fails a renamed field, a flattened object and a nested reader's field", () => {
    const res =
      run(`export interface StoryLook { post_id: string; title: string }
export interface Story {
  id: string;
  media_url: string;
  media: string;
  look: StoryLook | null;
}
`);
    expect(res.code).toBe(3);
    expect(res.out).toContain(
      "Story.media_url: the API's Story has no media_url",
    );
    expect(res.out).toContain(
      "Story.media: web reads string, the API's Story.media is object",
    );
    expect(res.out).toContain(
      "StoryLook.title: the API's Story.look has no title",
    );
  });

  it("follows inline object types and the reader a repository call names", () => {
    const res = run(
      `export interface Story { id: string; media: { url: string; kind: string } }
export interface StoryCard { id: string; media_url: string }
`,
      `export const get = (id: string) => apiFetch<StoryCard>(\`/v1/stories/\${id}\`);\n`,
    );
    expect(res.code).toBe(3);
    expect(res.out).toContain(
      "Story.media.kind: the API's Story.media has no kind",
    );
    expect(res.out).toContain(
      "StoryCard.media_url: the API's GET /api/v1/stories/{id} has no media_url",
    );
  });
});
