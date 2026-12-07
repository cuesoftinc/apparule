// Scene 1, two photos to a body: the photos slide in, a silhouette traces
// round the person in each, points knit into the body's mesh, the mesh is
// skinned, the body turns to face you and measurement rings draw on.
import {
  BufferAttribute,
  Color,
  Group,
  Mesh,
  MeshBasicMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  Plane,
  Points,
  Scene,
  ShaderMaterial,
  SRGBColorSpace,
  Texture,
  Vector3,
} from "three";
import type { Material } from "three";
import { Line2 } from "three/examples/jsm/lines/Line2.js";
import { clone as cloneSkinned } from "three/examples/jsm/utils/SkeletonUtils.js";
import { makeLine, type DrawLine } from "./lines";
import { ease, lerp, segment } from "./scene-math";
import { photoOutline } from "./silhouette";
import {
  addStudio,
  fitDistance,
  type LandingScene,
  type SceneKit,
  type SceneTheme,
} from "./stage";

const FOV = 28;
const PHOTO_SCALE = 0.9;
const TOP = 1.8;

interface Photo {
  group: Group;
  mesh: Mesh;
  trace: DrawLine;
  width: number;
  homeX: number;
  sign: number;
}

async function buildPhoto(
  url: string,
  kit: SceneKit,
  sign: number,
  accent: Color,
): Promise<Photo> {
  const { outline, image } = await photoOutline(url);
  const texture = new Texture(image);
  texture.colorSpace = SRGBColorSpace;
  texture.anisotropy = 4;
  texture.needsUpdate = true;
  const box = outline.box;
  // The person fills 1.72 m of the body's height, scaled for the frame.
  const metresPerUnit =
    (1.72 * PHOTO_SCALE) / ((box.y1 - box.y0) * image.naturalHeight);
  const width = image.naturalWidth * metresPerUnit;
  const height = image.naturalHeight * metresPerUnit;
  const group = new Group();
  const mesh = new Mesh(
    new PlaneGeometry(width, height),
    new MeshBasicMaterial({
      map: texture,
      transparent: true,
      toneMapped: false,
      depthWrite: false,
    }),
  );
  // Feet on the floor line.
  mesh.position.set(0, height * (box.y1 - 0.5), 0);
  group.add(mesh);
  const points = outline.points.map(
    ([u, v]) =>
      new Vector3(
        (u - 0.5) * width,
        (0.5 - v) * height + mesh.position.y,
        0.004,
      ),
  );
  const trace = makeLine(points, accent, 3, kit.resolution);
  group.add(trace.line);
  return { group, mesh, trace, width, homeX: sign * 0.74, sign };
}

// Points start scattered round the body and converge on its surface.
function makePoints(kit: SceneKit, accent: Color) {
  const geometry = kit.body.skin.geometry;
  const count = geometry.getAttribute("position").count;
  if (!geometry.getAttribute("aScatter")) {
    const scatter = new Float32Array(count * 3);
    const delay = new Float32Array(count);
    let seed = 7;
    const rand = () => {
      seed = (seed * 16807) % 2147483647;
      return seed / 2147483647;
    };
    for (let i = 0; i < count; i++) {
      const a = rand() * Math.PI * 2;
      const r = 0.15 + rand() * 0.55;
      scatter[i * 3] = Math.cos(a) * r;
      scatter[i * 3 + 1] = (rand() - 0.5) * 0.9;
      scatter[i * 3 + 2] = Math.sin(a) * r;
      delay[i] = rand();
    }
    geometry.setAttribute("aScatter", new BufferAttribute(scatter, 3));
    geometry.setAttribute("aDelay", new BufferAttribute(delay, 1));
  }
  const material = new ShaderMaterial({
    transparent: true,
    depthWrite: false,
    uniforms: {
      uKnit: { value: 0 },
      uOpacity: { value: 0 },
      uSize: { value: 2.4 },
      uColor: { value: accent.clone() },
    },
    vertexShader: `
      attribute vec3 aScatter;
      attribute float aDelay;
      uniform float uKnit;
      uniform float uSize;
      varying float vSettled;
      void main() {
        float t = clamp((uKnit - aDelay * 0.45) / 0.55, 0.0, 1.0);
        t = t * t * (3.0 - 2.0 * t);
        vec3 p = mix(position + aScatter, position, t);
        p += vec3(sin(aDelay * 40.0 + uKnit * 6.0), cos(aDelay * 31.0 + uKnit * 5.0), 0.0) * 0.03 * (1.0 - t);
        vSettled = t;
        vec4 mv = modelViewMatrix * vec4(p, 1.0);
        gl_PointSize = uSize * mix(1.0, 1.35, vSettled) * (2.4 / -mv.z);
        gl_Position = projectionMatrix * mv;
      }`,
    fragmentShader: `
      uniform vec3 uColor;
      uniform float uOpacity;
      varying float vSettled;
      void main() {
        float d = length(gl_PointCoord - 0.5);
        if (d > 0.5) discard;
        gl_FragColor = vec4(uColor, uOpacity * smoothstep(0.5, 0.15, d) * mix(0.55, 1.0, vSettled));
        #include <colorspace_fragment>
      }`,
  });
  const points = new Points(geometry, material);
  points.frustumCulled = false;
  return { points, material };
}

export async function createBodyScene(kit: SceneKit): Promise<LandingScene> {
  const { body, renderer, garment } = kit;
  const scene = new Scene();
  scene.environment = kit.env;
  scene.environmentIntensity = 1.0;
  const camera = new PerspectiveCamera(FOV, 1, 0.05, 60);
  const studio = addStudio(scene, body.height, kit.lite);
  const pivot = new Group();
  scene.add(pivot);

  const accent = new Color("#6d5be8");
  const [front, side] = await Promise.all([
    buildPhoto(kit.urls.photoFront, kit, -1, accent),
    buildPhoto(kit.urls.photoSide, kit, 1, accent),
  ]);
  const photos = [front, side];
  const photoGroup = new Group();
  photoGroup.position.z = -0.35;
  photos.forEach((p) => photoGroup.add(p.group));
  scene.add(photoGroup);

  const { points, material: pointMaterial } = makePoints(kit, accent);
  const wire = new Mesh(
    body.skin.geometry,
    new MeshBasicMaterial({
      color: accent,
      wireframe: true,
      transparent: true,
      opacity: 0,
      depthWrite: false,
    }),
  );
  wire.frustumCulled = false;
  const wirePlane = new Plane(new Vector3(0, -1, 0), 0);
  const skinPlane = body.clip;
  (wire.material as MeshBasicMaterial).clippingPlanes = [wirePlane];

  const ringSpecs = [
    { y: 1.2, limit: 0.22 },
    { y: 1.0, limit: 0.26 },
    { y: 0.82, limit: 0.28 },
  ];
  const rings = ringSpecs.map((spec) => {
    const line = makeLine(
      body
        .loop(spec.y, spec.limit)
        .map((p) => p.multiplyScalar(1.0).add(new Vector3(0, 0, 0))),
      accent,
      3,
      kit.resolution,
    );
    return line;
  });
  const heightLine = makeLine(
    [new Vector3(-0.62, 0, 0.12), new Vector3(-0.62, 1.72, 0.12)],
    accent,
    3,
    kit.resolution,
  );
  const ringGroup = new Group();
  rings.forEach((r) => ringGroup.add(r.line));
  ringGroup.add(heightLine.line);

  pivot.add(points, wire, ringGroup);

  // The finished body seen from the front, the side and the back, each with the measurements drawn on.
  const views = [Math.PI / 2, Math.PI].map((yaw) => {
    const group = new Group();
    const copy = cloneSkinned(body.root) as Group;
    copy.traverse((o) => {
      if ((o as Mesh).isMesh) {
        o.castShadow = true;
        o.receiveShadow = true;
      }
    });
    group.add(copy);
    const lines = rings.map((l) => {
      const twin = new Line2(l.line.geometry, l.line.material);
      twin.frustumCulled = false;
      return twin;
    });
    lines.forEach((l) => group.add(l));
    group.rotation.y = yaw;
    group.visible = false;
    scene.add(group);
    return { group, lines };
  });
  let attached = false;

  const gate = (visible: boolean) => {
    wire.visible = visible;
  };

  return {
    scene,
    camera,
    activate() {
      body.reset();
      body.clothes.forEach((c) => (c.visible = true));
      body.clip.constant = 0;
      garment.pivot.removeFromParent();
      pivot.add(body.root);
      attached = true;
    },
    update(p: number, aspect: number, theme: SceneTheme) {
      if (!attached) return;
      accent.copy(theme.accent);
      studio.setTheme(theme);
      camera.aspect = aspect;

      // Photos slide in from the sides, then leave.
      const slide = ease(p, 0.0, 0.16);
      const leave = ease(p, 0.36, 0.5);
      const photoOpacity = (0.55 + 0.45 * ease(p, 0, 0.07)) * (1 - leave);
      photos.forEach((ph) => {
        const x =
          lerp(ph.sign * 1.45, ph.homeX, slide) + ph.sign * 0.45 * leave;
        ph.group.position.x = x;
        ph.group.rotation.y =
          ph.sign * -0.25 * (1 - slide) + ph.sign * 0.2 * leave;
        (ph.mesh.material as MeshBasicMaterial).opacity = photoOpacity;
        ph.trace.setColor(theme.accent);
        ph.trace.setOpacity(1 - leave);
        ph.trace.draw(ease(p, 0.17, 0.34));
      });
      photoGroup.visible = photoOpacity > 0.002;

      // Points knit, wireframe and skin sweep up the body.
      const knit = segment(p, 0.3, 0.56);
      pointMaterial.uniforms.uKnit.value = knit;
      pointMaterial.uniforms.uColor.value.copy(theme.accent);
      pointMaterial.uniforms.uOpacity.value =
        ease(p, 0.3, 0.36) * (1 - ease(p, 0.62, 0.74));
      pointMaterial.uniforms.uSize.value = 2.4 * (kit.lite ? 1.0 : 1.3);
      const wireMaterial = wire.material as MeshBasicMaterial;
      wireMaterial.color.copy(theme.accent);
      wirePlane.constant = TOP * ease(p, 0.5, 0.66);
      wireMaterial.opacity =
        0.32 * ease(p, 0.5, 0.54) * (1 - ease(p, 0.74, 0.84));
      gate(wireMaterial.opacity > 0.002);
      skinPlane.constant = p >= 0.8 ? 10 : TOP * ease(p, 0.6, 0.76);
      const floorOn = p > 0.6;
      studio.floor.visible = floorOn;
      studio.contact.visible = floorOn;
      points.visible = pointMaterial.uniforms.uOpacity.value > 0.002;

      // The body turns from side-on to face you.
      pivot.rotation.y = lerp(1.35, 0, ease(p, 0.34, 0.76));

      // Rings draw on, one after another.
      rings.forEach((ring, i) => {
        ring.setColor(theme.accent);
        ring.draw(ease(p, 0.76 + i * 0.03, 0.82 + i * 0.03));
      });
      heightLine.setColor(theme.accent);
      heightLine.draw(ease(p, 0.84, 0.9));

      // The finished body steps aside and is shown from the side and the back too.
      const spread = ease(p, 0.86, 0.95);
      pivot.position.x = -0.5 * spread;
      // Side view above, back view below, both at half size beside the front view.
      const place = [
        { x: 0.8, y: 0.9 },
        { x: 0.8, y: 0.0 },
      ];
      views.forEach((v, i) => {
        v.group.position.set(place[i].x * spread, place[i].y * spread, 0);
        v.group.scale.setScalar(lerp(1, 0.5, spread));
        v.group.visible = spread > 0.001;
      });

      // Camera: wide for the photos, close on the body, wide again for the three views.
      const close = ease(p, 0.38, 0.7);
      const halfW = lerp(lerp(1.7, 0.78, close), 1.42, spread);
      const halfH = lerp(1.05, 0.98, close);
      const distance = fitDistance(FOV, aspect, halfW, halfH);
      const cy = lerp(0.86, 0.87, close) + 0.0;
      const cx = 0.2 * spread;
      camera.position.set(cx, cy + 0.04, distance);
      camera.lookAt(cx, cy, 0);
      camera.updateProjectionMatrix();
    },
    dispose() {
      studio.dispose();
      photos.forEach((ph) => {
        ph.mesh.geometry.dispose();
        const m = ph.mesh.material as MeshBasicMaterial;
        m.map?.dispose();
        m.dispose();
        ph.trace.dispose();
      });
      pointMaterial.dispose();
      (wire.material as Material).dispose();
      rings.forEach((r) => r.dispose());
      views.forEach((v) => scene.remove(v.group));
      heightLine.dispose();
      void renderer;
    },
  };
}
