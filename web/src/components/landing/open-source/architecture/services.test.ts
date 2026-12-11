// The map shows the stack the repository ships: every compose service, every api image and every doc'd service has a block.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { GROUPS, LINKS, NODES, ZONES, nodeById, zoneOf } from "./services";

const REPO = resolve(process.cwd(), "..");
const read = (path: string) => readFileSync(resolve(REPO, path), "utf8");

function composeServices(): { names: string[]; images: string[] } {
  const text = read("docker-compose.yml");
  const body = text.slice(
    text.indexOf("\nservices:\n") + "\nservices:\n".length,
    text.indexOf("\nvolumes:"),
  );
  const names = [...body.matchAll(/^ {2}([a-z0-9][a-z0-9-]*):\s*$/gm)].map(
    (m) => m[1],
  );
  const images = [
    ...body.matchAll(/image: (cuesoft\/apparule-api-[a-z]+)/g),
  ].map((m) => m[1]);
  return { names, images };
}

describe("services list against the repository", () => {
  const { names, images } = composeServices();

  it("reads the compose services", () => {
    expect(names.length).toBeGreaterThan(10);
    expect(names).toEqual(expect.arrayContaining(["common", "kafka", "web"]));
  });

  it("gives every docker-compose service a block", () => {
    const claimed = new Set(NODES.flatMap((n) => n.compose ?? []));
    expect(names.filter((name) => !claimed.has(name))).toEqual([]);
  });

  it("claims only services that docker-compose declares", () => {
    const declared = new Set(names);
    for (const node of NODES)
      for (const name of node.compose ?? [])
        expect(declared.has(name), `${node.id}: ${name}`).toBe(true);
  });

  it("has an api/<name> block for every api image, and those blocks only", () => {
    const apiImages = [...new Set(images)]
      .map((image) => `api/${image.split("apparule-api-")[1]}`)
      .sort();
    const apiBlocks = NODES.filter((n) => n.label.startsWith("api/"))
      .map((n) => n.label)
      .sort();
    expect(apiBlocks).toEqual(apiImages);
  });

  it("describes every api block in the system design", () => {
    const design = read("docs/system-design.md");
    for (const node of NODES.filter((n) => n.label.startsWith("api/")))
      expect(design, node.label).toContain(node.label);
  });

  it("uses the Kafka lanes the broker creates", () => {
    const lanes = read("deploy/docker/kafka/create-topics.sh");
    const kafka = nodeById("kafka").role;
    for (const lane of kafka.match(/cuelabs\.[a-z]+/g) ?? [])
      expect(lanes).toContain(lane);
    expect(kafka.match(/cuelabs\.[a-z]+/g)).toHaveLength(3);
  });
});
