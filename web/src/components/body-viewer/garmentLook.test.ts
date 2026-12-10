import { describe, expect, it } from "vitest";
import {
  BoxGeometry,
  Group,
  Mesh,
  MeshPhysicalMaterial,
  type Object3D,
} from "three";
import { GARMENT_MATERIAL, applyGarmentLook } from "./garmentLook";

function model() {
  const garment = new MeshPhysicalMaterial({ color: 0x336699 });
  garment.name = GARMENT_MATERIAL;
  const skin = new MeshPhysicalMaterial({ color: 0xaa7755 });
  skin.name = "skin";
  const root = new Group();
  root.add(new Mesh(new BoxGeometry(), garment));
  root.add(new Mesh(new BoxGeometry(), skin));
  return { root: root as Object3D, garment, skin };
}

const LOOK = {
  colour: "#ff0000",
  roughness: 0.3,
  sheen: 0.9,
  sheenRoughness: 0.4,
  normalScale: 1.5,
};

describe("applyGarmentLook", () => {
  it("retints and re-surfaces only the garment material", () => {
    const { root, garment, skin } = model();
    expect(applyGarmentLook(root, LOOK)).toBe(1);
    expect(garment.color.getHexString()).toBe("ff0000");
    expect(garment.roughness).toBe(0.3);
    expect(garment.sheen).toBe(0.9);
    expect(garment.normalScale.x).toBe(1.5);
    expect(skin.color.getHexString()).toBe("aa7755");
  });

  it("restores the glb's own colour when the look has none", () => {
    const { root, garment } = model();
    applyGarmentLook(root, LOOK);
    applyGarmentLook(root, { ...LOOK, colour: null });
    expect(garment.color.getHexString()).toBe("336699");
  });

  it("changes nothing in a model with no garment material", () => {
    const root = new Group();
    expect(applyGarmentLook(root, LOOK)).toBe(0);
  });
});
