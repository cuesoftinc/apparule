// Scene 1, sketch to garment: the pattern sketch fills the view, the sheet
// bends round the body and the seam is sewn, three cloths are laid out and
// one is picked, then the finished dress turns slowly.
import {
  Color,
  DoubleSide,
  Group,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  RingGeometry,
  Scene,
} from "three";
import type { LineGeometry } from "three/examples/jsm/lines/LineGeometry.js";
import { makeLine } from "./lines";
import { ease, lerp, segment } from "./scene-math";
import {
  addStudio,
  fitDistance,
  type LandingScene,
  type SceneKit,
  type SceneTheme,
} from "./stage";

const FOV = 28;
const SWATCH_X = 1.05;
// Top, middle and bottom cloth; the dress tries the top, then the bottom, and settles on the middle.
const SWATCH_Y = [1.25, 0.8, 0.35];
const SWATCH_VARIANT = [1, 0, 2];
const PICKS: [number, number][] = [
  [0.585, 1],
  [0.665, 2],
  [0.735, 0],
];

export function createGarmentScene(kit: SceneKit): LandingScene {
  const { body, garment } = kit;
  const scene = new Scene();
  scene.environment = kit.env;
  scene.environmentIntensity = 1.0;
  const camera = new PerspectiveCamera(FOV, 1, 0.05, 60);
  const studio = addStudio(scene, body.height, kit.lite);
  const pivot = new Group();
  scene.add(pivot);
  let attached = false;

  const geometries: { dispose(): void }[] = [];
  const materials: { dispose(): void }[] = [];
  const swatches = new Group();
  scene.add(swatches);
  const cloth: Mesh[] = SWATCH_Y.map((y, i) => {
    const geometry = new PlaneGeometry(0.42, 0.42, 24, 24);
    const position = geometry.getAttribute("position");
    for (let k = 0; k < position.count; k++) {
      const x = position.getX(k);
      const v = position.getY(k);
      position.setZ(
        k,
        0.02 * Math.sin(x * 14 + i) * Math.cos(v * 11) + 0.03 * x * x,
      );
    }
    geometry.computeVertexNormals();
    const material = new MeshStandardMaterial({
      map: garment.variants[SWATCH_VARIANT[i]],
      roughness: 0.75,
      side: DoubleSide,
    });
    geometries.push(geometry);
    materials.push(material);
    const mesh = new Mesh(geometry, material);
    mesh.position.set(SWATCH_X, y, 0.1);
    mesh.rotation.y = -0.28;
    mesh.castShadow = true;
    swatches.add(mesh);
    return mesh;
  });
  const ringGeometry = new RingGeometry(0.265, 0.29, 64);
  const ringMaterial = new MeshBasicMaterial({
    color: 0xffffff,
    toneMapped: false,
    transparent: true,
    side: DoubleSide,
  });
  geometries.push(ringGeometry);
  materials.push(ringMaterial);
  const ring = new Mesh(ringGeometry, ringMaterial);
  ring.rotation.y = -0.28;
  swatches.add(ring);

  const accent = new Color();
  // The two front panel seams are sewn down the dress.
  const SEAMS = [0.37, 0.63];
  const stitches = SEAMS.map((f) =>
    makeLine(garment.seam(f), accent.set(0xe5446d), 3, kit.resolution),
  );
  let stitchAttached = false;

  const pickAt = (p: number) => {
    let current = 0;
    let previous = 0;
    let since = 1;
    for (const [at, variant] of PICKS) {
      if (p >= at) {
        previous = current;
        current = variant;
        since = (p - at) / 0.04;
      }
    }
    return { current, previous, blend: ease(since, 0, 1) };
  };

  return {
    scene,
    camera,
    activate() {
      body.reset();
      body.clothes.forEach((c) => (c.visible = true));
      pivot.add(body.root);
      pivot.add(garment.pivot);
      stitches.forEach((st) => {
        st.line.position.y = 0.87;
        pivot.add(st.line);
      });
      garment.setVariant(0, 0, 0);
      stitchAttached = true;
      attached = true;
    },
    update(p: number, aspect: number, theme: SceneTheme) {
      if (!attached) return;
      studio.setTheme(theme);
      camera.aspect = aspect;
      accent.set(theme.mode === "dark" ? 0xff7a9c : 0xe5446d);
      stitches.forEach((st) => st.setColor(accent));

      // The body steps in from the feet up after the sketch has had the view.
      body.clip.constant = lerp(-0.2, 2.0, ease(p, 0.16, 0.34));

      // The sheet comes in beside the body, bends round it and is sewn shut at the back.
      const approach = ease(p, 0.2, 0.4);
      const wrap = ease(p, 0.3, 0.54);
      garment.wrap(approach, wrap);
      // The gown replaces the tee and shorts once it has closed round the body.
      body.clothes.forEach((c) => (c.visible = wrap < 0.8));
      garment.setFabric(ease(p, 0.4, 0.52));

      // The seam is sewn from the waist down once the sheet has closed.
      if (stitchAttached) {
        stitches.forEach((st, i) => {
          (st.line.geometry as LineGeometry).setPositions(
            garment.seam(SEAMS[i]).flatMap((v) => [v.x, v.y, v.z + 0.006]),
          );
          st.draw(segment(p, 0.44, 0.58));
          st.setOpacity(1 - segment(p, 0.74, 0.8));
        });
      }

      // Cloths laid out to pick from, one tried after another.
      const lay = ease(p, 0.5, 0.58);
      const away = 1 - ease(p, 0.78, 0.86);
      swatches.visible = lay * away > 0.001;
      cloth.forEach((mesh, i) => {
        const s = Math.max(0.001, lay * away);
        mesh.scale.setScalar(s);
        mesh.position.x = SWATCH_X + (1 - lay) * 0.5;
        mesh.position.z = 0.1 + 0.04 * i * (1 - lay);
      });
      const pick = pickAt(p);
      garment.setVariant(pick.previous, pick.current, pick.blend);
      const on = SWATCH_VARIANT.indexOf(pick.current);
      ring.position.set(SWATCH_X, SWATCH_Y[on], 0.12);
      ring.scale.setScalar(Math.max(0.001, lay * away));
      ringMaterial.opacity = lay * away;

      // The finished dress turns slowly.
      const turn = ease(p, 0.78, 0.99);
      pivot.rotation.y = turn * Math.PI * 2;
      garment.pivot.rotation.y = 0;

      // Camera: on the sketch, back to the body, across to the cloths, in on the dress.
      const toBody = ease(p, 0.2, 0.44);
      const toCloths = ease(p, 0.5, 0.6) * (1 - ease(p, 0.76, 0.84));
      const sketchX = -0.8;
      const centreX = lerp(lerp(sketchX, 0, toBody), 0.5, toCloths);
      const halfW = lerp(lerp(1.2, 0.85, toBody), 1.5, toCloths);
      const halfH = lerp(lerp(1.0, 0.98, toBody), 1.1, toCloths);
      const cy = lerp(lerp(0.62, 0.87, toBody), 0.8, toCloths);
      const distance = fitDistance(FOV, aspect, halfW, halfH);
      camera.position.set(centreX, cy + 0.04, distance);
      camera.lookAt(centreX, cy, 0);
      camera.updateProjectionMatrix();
    },
    dispose() {
      studio.dispose();
      stitches.forEach((st) => st.dispose());
      geometries.forEach((g) => g.dispose());
      materials.forEach((m) => m.dispose());
    },
  };
}
