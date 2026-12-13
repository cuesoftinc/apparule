// Fat lines (a width in pixels) that draw on progressively.
import { Color, Vector2, Vector3 } from "three";
import { Line2 } from "three/examples/jsm/lines/Line2.js";
import { LineGeometry } from "three/examples/jsm/lines/LineGeometry.js";
import { LineMaterial } from "three/examples/jsm/lines/LineMaterial.js";

export interface DrawLine {
  line: Line2;
  segments: number;
  /** Shows the first `fraction` of the line. */
  draw(fraction: number): void;
  setOpacity(opacity: number): void;
  setColor(color: Color): void;
  dispose(): void;
}

export function makeLine(
  points: Vector3[],
  color: Color,
  width: number,
  resolution: Vector2,
): DrawLine {
  const geometry = new LineGeometry();
  geometry.setPositions(points.flatMap((p) => [p.x, p.y, p.z]));
  const material = new LineMaterial({
    color: color.getHex(),
    linewidth: width,
    transparent: true,
    depthWrite: false,
    worldUnits: false,
  });
  material.resolution = resolution;
  const line = new Line2(geometry, material);
  line.frustumCulled = false;
  const segments = Math.max(0, points.length - 1);
  geometry.instanceCount = 0;
  return {
    line,
    segments,
    draw(fraction) {
      const n = Math.round(Math.min(1, Math.max(0, fraction)) * segments);
      geometry.instanceCount = n;
      line.visible = n > 0;
    },
    setOpacity(opacity) {
      material.opacity = opacity;
    },
    setColor(next) {
      material.color.copy(next);
    },
    dispose() {
      geometry.dispose();
      material.dispose();
    },
  };
}
