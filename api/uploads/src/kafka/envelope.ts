import { createHash, randomUUID } from "node:crypto";
import type { ContractService } from "../contract/contract.service";
import type { StorageService } from "../storage/storage.service";

/** `<major>.<minor>` (envelope.schema.json); consumers reject another major. */
export const ENVELOPE_VERSION = "1.0";

export interface Envelope {
  type: string;
  version: string;
  id: string;
  produced_at: string;
  request_id: string;
  data_ref: unknown;
}

/**
 * Validates `data`, writes it to tmp/claims/ and returns the validated
 * envelope that points at it (docs/system-design.md §5.3; the bucket's 24 h
 * tmp/ lifecycle removes the claim). Both bus drivers send exactly this.
 */
export async function buildEnvelope(
  contract: ContractService,
  storage: StorageService,
  event: string,
  data: object,
  requestId: string,
): Promise<Envelope> {
  contract.validateData(event, data);
  const id = randomUUID();
  const body = Buffer.from(JSON.stringify(data));
  const dataRef = await storage.store(
    `${storage.prefix}/tmp/claims/${id}.json`,
    body,
    "application/json",
    createHash("sha256").update(body).digest("hex"),
  );
  const envelope: Envelope = {
    type: event,
    version: ENVELOPE_VERSION,
    id,
    produced_at: new Date().toISOString(),
    request_id: requestId,
    data_ref: dataRef,
  };
  contract.validateEnvelope(envelope);
  return envelope;
}
