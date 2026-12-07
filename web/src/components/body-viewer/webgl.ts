// WebGL2 capability probe; the viewer falls back to a static panel without it.
// The probe context is released at once so it never counts against the page's limit.
export function webglAvailable(): boolean {
  if (typeof document === "undefined") return false;
  try {
    const gl = document.createElement("canvas").getContext("webgl2");
    if (!gl) return false;
    gl.getExtension("WEBGL_lose_context")?.loseContext();
    return true;
  } catch {
    return false;
  }
}
