import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { BoxGeometry, Mesh, MeshStandardMaterial } from "three";
import { joinSkin } from "./body";

const part = (mesh: string, material: string) => {
  const m = new Mesh(new BoxGeometry(1, 1, 1), new MeshStandardMaterial());
  m.name = mesh;
  m.material.name = material;
  return m;
};

describe("joinSkin", () => {
  it("finds the skin and the head by material, whatever GLTFLoader named the meshes", () => {
    const meshes = [
      part("body_1", "skin"),
      part("body_2", "skin_head"),
      part("tee", "cloth"),
    ];
    const [body, ...rest] = joinSkin(meshes);
    expect(body.name).toBe("body");
    expect(Array.isArray(body.material)).toBe(true);
    expect(body.geometry.groups).toHaveLength(2);
    expect(rest.map((m: Mesh) => m.name)).toEqual(["tee"]);
  });

  it("keeps a single skin mesh as it is", () => {
    const skin = part("body", "skin");
    expect(joinSkin([skin, part("tee", "cloth")])[0]).toBe(skin);
  });

  it("says what it found when the model has no skin", () => {
    expect(() => joinSkin([part("tee", "cloth")])).toThrow(/tee/);
  });
});

// The scenes read the body by its materials; a new export of the models must keep them.
describe("the landing body models", () => {
  const dir = join(process.cwd(), "public/landing/models");
  it.each(["chosen.glb", "chosen-man.glb"])(
    "%s has a skin and a cloth material",
    (file) => {
      const data = readFileSync(join(dir, file));
      const json = JSON.parse(
        data.subarray(20, 20 + data.readUInt32LE(12)).toString("utf8"),
      ) as { materials: { name: string }[] };
      const names = json.materials.map((m) => m.name);
      expect(names).toContain("skin");
      expect(names).toContain("cloth");
    },
  );
});
