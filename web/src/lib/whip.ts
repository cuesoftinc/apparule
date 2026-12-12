// WHIP publishing: the browser's camera and microphone go to the provider's
// WebRTC ingest (Cloudflare Stream) with one SDP offer, as the host's camera
// feed. The publisher outlives the Go Live page: the broadcast room takes it
// over by id and swaps in its own tracks.

export interface WhipPublisher {
  /** Sends the tracks of `media` in place of the ones now sent. */
  replaceStream(media: MediaStream): Promise<void>;
  /** Hangs up and tells the provider. */
  stop(): Promise<void>;
}

const ICE_SERVERS: RTCIceServer[] = [{ urls: "stun:stun.cloudflare.com:3478" }];
const GATHER_MS = 3000;

function gathered(pc: RTCPeerConnection): Promise<void> {
  if (pc.iceGatheringState === "complete") return Promise.resolve();
  return new Promise((resolve) => {
    const done = () => {
      clearTimeout(timer);
      pc.removeEventListener("icegatheringstatechange", check);
      resolve();
    };
    const check = () => {
      if (pc.iceGatheringState === "complete") done();
    };
    const timer = setTimeout(done, GATHER_MS);
    pc.addEventListener("icegatheringstatechange", check);
  });
}

/** Opens the WHIP session at `url` and sends `media`; rejects when the provider refuses. */
export async function whipPublish(
  url: string,
  media: MediaStream,
): Promise<WhipPublisher> {
  const pc = new RTCPeerConnection({
    iceServers: ICE_SERVERS,
    bundlePolicy: "max-bundle",
  });
  // Clones keep sending when the page that opened the camera lets go of it.
  let sent = media.getTracks().map((track) => track.clone());
  const senders = new Map<string, RTCRtpSender>();
  for (const track of sent) {
    const transceiver = pc.addTransceiver(track, { direction: "sendonly" });
    senders.set(track.kind, transceiver.sender);
  }
  const hangUp = () => {
    sent.forEach((track) => track.stop());
    pc.close();
  };
  try {
    await pc.setLocalDescription(await pc.createOffer());
    await gathered(pc);
    const res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/sdp" },
      body: pc.localDescription?.sdp ?? "",
    });
    if (!res.ok) throw new Error(`whip ${res.status}`);
    const session = res.headers.get("Location");
    await pc.setRemoteDescription({ type: "answer", sdp: await res.text() });
    return {
      replaceStream: async (next) => {
        const replaced: MediaStreamTrack[] = [];
        for (const track of next.getTracks()) {
          const sender = senders.get(track.kind);
          if (!sender) continue;
          const copy = track.clone();
          await sender.replaceTrack(copy);
          replaced.push(copy);
        }
        const kept = new Set(replaced.map((t) => t.kind));
        sent.filter((t) => kept.has(t.kind)).forEach((t) => t.stop());
        sent = [...sent.filter((t) => !kept.has(t.kind)), ...replaced];
      },
      stop: async () => {
        hangUp();
        if (session) {
          await fetch(new URL(session, url), { method: "DELETE" }).catch(
            () => undefined,
          );
        }
      },
    };
  } catch (error) {
    hangUp();
    throw error;
  }
}

const publishers = new Map<string, WhipPublisher>();

/** Keeps the publisher of a stream so the broadcast room can take it over. */
export function keepPublisher(streamId: string, publisher: WhipPublisher) {
  publishers.set(streamId, publisher);
}

export function publisherOf(streamId: string): WhipPublisher | undefined {
  return publishers.get(streamId);
}

export async function releasePublisher(streamId: string): Promise<void> {
  const publisher = publishers.get(streamId);
  publishers.delete(streamId);
  await publisher?.stop();
}
