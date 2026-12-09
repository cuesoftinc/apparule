// Android app links (R32): the signing fingerprints come from ANDROID_CERT_SHA256 (comma separated).
export const dynamic = "force-dynamic";

export function GET() {
  const fingerprints = (process.env.ANDROID_CERT_SHA256 ?? "")
    .split(",")
    .map((value) => value.trim())
    .filter(Boolean);
  return Response.json(
    fingerprints.length === 0
      ? []
      : [
          {
            relation: ["delegate_permission/common.handle_all_urls"],
            target: {
              namespace: "android_app",
              package_name: "io.cuesoft.apparule",
              sha256_cert_fingerprints: fingerprints,
            },
          },
        ],
  );
}
