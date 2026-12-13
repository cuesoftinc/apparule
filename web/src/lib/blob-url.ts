// A picture the page itself made from a chosen file is an object URL; anything else is not drawn from a preview slot.
export function blobSrc(url: string | null | undefined): string | undefined {
  return typeof url === "string" && url.startsWith("blob:") ? url : undefined;
}
