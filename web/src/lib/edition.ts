// Build-time edition: NEXT_PUBLIC_EDITION=open-source is the open-source deployment; unset or any other value is commercial.
export const OPEN_SOURCE = "open-source";

export function isOpenSourceEdition(): boolean {
  return process.env.NEXT_PUBLIC_EDITION === OPEN_SOURCE;
}
