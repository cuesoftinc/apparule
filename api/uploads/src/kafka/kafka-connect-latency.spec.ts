import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { connect, createServer, type Server, type Socket } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createServer as createTlsServer } from "node:tls";
import { Kafka, logLevel } from "kafkajs";
import { kafkaClientConfig } from "./kafka-producer.service";

// A real kafkajs client against a TLS endpoint behind a proxy that holds the first bytes of every connection for
// `delay` ms: the same shape as a connect whose first packets are lost on the way to Aiven.
describe("kafka connect through a slow path", () => {
  let dir: string;
  let cert: string;
  let tlsServer: Server;
  let proxy: Server;
  let delay = 0;
  const sockets = new Set<Socket>();

  beforeAll(async () => {
    dir = mkdtempSync(join(tmpdir(), "kafka-latency-"));
    execFileSync(
      "openssl",
      [
        ...["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1"],
        ...["-keyout", join(dir, "k.pem"), "-out", join(dir, "c.pem")],
        ...[
          "-subj",
          "/CN=localhost",
          "-addext",
          "subjectAltName=DNS:localhost",
        ],
      ],
      { stdio: "ignore" },
    );
    cert = readFileSync(join(dir, "c.pem"), "utf8");
    // Completes the TLS handshake, then hangs up: reaching that point means the connect stage passed.
    tlsServer = createTlsServer(
      { key: readFileSync(join(dir, "k.pem")), cert },
      (socket) => {
        sockets.add(socket);
        socket.on("error", () => undefined);
        socket.end();
      },
    );
    await new Promise<void>((resolve) =>
      tlsServer.listen(0, "127.0.0.1", resolve),
    );
    const upstream = (tlsServer.address() as { port: number }).port;
    proxy = createServer((client) => {
      sockets.add(client);
      client.on("error", () => undefined);
      const server = connect(upstream, "127.0.0.1");
      sockets.add(server);
      server.on("error", () => undefined);
      client.pause();
      setTimeout(() => {
        client.pipe(server);
        server.pipe(client);
        client.resume();
      }, delay);
      client.on("close", () => server.destroy());
    });
    await new Promise<void>((resolve) => proxy.listen(0, "127.0.0.1", resolve));
  });

  afterAll(async () => {
    sockets.forEach((socket) => socket.destroy());
    await Promise.all(
      [proxy, tlsServer].map(
        (server) => new Promise((resolve) => server.close(resolve)),
      ),
    );
    rmSync(dir, { recursive: true, force: true });
  });

  /** The error kafkajs ends the connect with, one attempt. */
  const connectError = async (): Promise<string> => {
    const port = (proxy.address() as { port: number }).port;
    const options = kafkaClientConfig({
      brokers: [`localhost:${port}`],
      username: "user",
      password: "password",
      sslCa: cert,
    } as Parameters<typeof kafkaClientConfig>[0]);
    const producer = new Kafka({
      ...options,
      logLevel: logLevel.NOTHING,
      retry: { retries: 0 },
    }).producer();
    try {
      await producer.connect();
      return "connected";
    } catch (error) {
      return (error as Error).message;
    } finally {
      await producer.disconnect().catch(() => undefined);
    }
  };

  it("passes the connect stage when the first bytes take 1.5 s", async () => {
    delay = 1_500;
    expect(await connectError()).not.toBe("Connection timeout");
  }, 15_000);

  it("passes the connect stage on a path with no delay", async () => {
    delay = 0;
    expect(await connectError()).not.toBe("Connection timeout");
  }, 15_000);
});
