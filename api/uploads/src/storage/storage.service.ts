import { Inject, Injectable } from "@nestjs/common";
import { Storage } from "@google-cloud/storage";
import { Client as MinioClient } from "minio";
import { CONFIG, type Config } from "../config/config";

export interface StoredObject {
  bucket: string;
  key: string;
  size: number;
  content_type: string;
  sha256: string;
}

/**
 * Writes uploads to the temporary prefix (system-design.md §6.1). Cloud Storage via ADC in
 * cloud, where IAM lets this service write tmp/ only; MinIO in compose.
 */
@Injectable()
export class StorageService {
  private readonly put: (
    key: string,
    data: Buffer,
    contentType: string,
    cacheControl?: string,
    meta?: Record<string, string>,
  ) => Promise<void>;
  private readonly ping: () => Promise<void>;
  readonly bucket: string;
  readonly prefix: string;

  constructor(@Inject(CONFIG) config: Config) {
    const { storage } = config;
    this.bucket = storage.bucket;
    this.prefix = storage.prefix;
    if (storage.driver === "s3") {
      const [host, port] = storage.endpoint.split(":");
      const client = new MinioClient({
        endPoint: host,
        port: port ? Number(port) : undefined,
        useSSL: storage.useSsl,
        accessKey: storage.accessKey,
        secretKey: storage.secretKey,
      });
      this.put = async (key, data, contentType, cacheControl, meta) => {
        await client.putObject(storage.bucket, key, data, data.length, {
          "Content-Type": contentType,
          ...(cacheControl ? { "Cache-Control": cacheControl } : {}),
          ...Object.fromEntries(
            Object.entries(meta ?? {}).map(([k, v]) => [`X-Amz-Meta-${k}`, v]),
          ),
        });
      };
      this.ping = async () => {
        if (!(await client.bucketExists(storage.bucket)))
          throw new Error("bucket missing");
      };
    } else {
      const bucket = new Storage().bucket(storage.bucket);
      this.put = (key, data, contentType, cacheControl, meta) =>
        bucket.file(key).save(data, {
          contentType,
          resumable: false,
          metadata: {
            ...(cacheControl ? { cacheControl } : {}),
            ...(meta ? { metadata: meta } : {}),
          },
        });
      // Write-only IAM can't read bucket metadata; readiness doesn't probe GCS.
      this.ping = async () => undefined;
    }
  }

  /** tmp/<kind>/<target id>/<ticket id>/<pose or index>.jpg (.mp4 for a clip).
   * No client file name in the key: names can carry personal data. */
  tmpKey(
    kind: string,
    targetId: string,
    ticketId: string,
    name: string,
    extension: "jpg" | "mp4" = "jpg",
  ): string {
    return `${this.prefix}/tmp/${kind}/${targetId}/${ticketId}/${name}.${extension}`;
  }

  /** review/<kind>/<target id>/<decision id>/<index>.jpg: the copies of an
   * "unsure" upload that staff look at if the person asks for a review. */
  reviewKey(
    kind: string,
    targetId: string,
    decisionId: string,
    index: number,
    extension: "jpg" | "mp4" = "jpg",
  ): string {
    return `${this.prefix}/review/${kind}/${targetId}/${decisionId}/${index}.${extension}`;
  }

  /** cacheControl is set on the object (a picture's immutable header); none
   * by default. meta is custom object metadata (a master's `variants`). */
  async store(
    key: string,
    data: Buffer,
    contentType: string,
    sha256: string,
    cacheControl?: string,
    meta?: Record<string, string>,
  ): Promise<StoredObject> {
    await this.put(key, data, contentType, cacheControl, meta);
    return {
      bucket: this.bucket,
      key,
      size: data.length,
      content_type: contentType,
      sha256,
    };
  }

  async ready(): Promise<void> {
    await this.ping();
  }
}
