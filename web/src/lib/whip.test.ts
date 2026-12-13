import { afterEach, describe, expect, it, vi } from "vitest";
import {
  keepPublisher,
  publisherOf,
  releasePublisher,
  whipPublish,
} from "./whip";

const track = (kind: string) => {
  const t = {
    kind,
    stopped: false,
    clone: () => track(kind),
    stop: () => (t.stopped = true),
  };
  return t;
};

function fakePeer() {
  const senders: { track: unknown; replaceTrack: ReturnType<typeof vi.fn> }[] =
    [];
  const pc = {
    iceGatheringState: "complete",
    localDescription: { sdp: "offer-sdp" },
    addTransceiver: vi.fn((t: unknown) => {
      const sender = { track: t, replaceTrack: vi.fn(async () => undefined) };
      senders.push(sender);
      return { sender };
    }),
    createOffer: vi.fn(async () => ({ type: "offer", sdp: "offer-sdp" })),
    setLocalDescription: vi.fn(async () => undefined),
    setRemoteDescription: vi.fn(async () => undefined),
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
    close: vi.fn(),
  };
  return { pc, senders };
}

afterEach(() => vi.unstubAllGlobals());

describe("whipPublish", () => {
  it("posts the offer as SDP and applies the answer", async () => {
    const { pc } = fakePeer();
    vi.stubGlobal(
      "RTCPeerConnection",
      vi.fn(function () {
        return pc;
      }),
    );
    const fetchMock = vi.fn(
      async () =>
        new Response("answer-sdp", {
          status: 201,
          headers: { Location: "/session/1" },
        }),
    );
    vi.stubGlobal("fetch", fetchMock);
    const media = {
      getTracks: () => [track("video"), track("audio")],
    } as unknown as MediaStream;
    const publisher = await whipPublish("https://ingest.example/whip", media);
    const [url, init] = fetchMock.mock.calls[0] as unknown as [
      string,
      RequestInit,
    ];
    expect(url).toBe("https://ingest.example/whip");
    expect(init.method).toBe("POST");
    expect(init.headers).toMatchObject({ "Content-Type": "application/sdp" });
    expect(init.body).toBe("offer-sdp");
    expect(pc.setRemoteDescription).toHaveBeenCalledWith({
      type: "answer",
      sdp: "answer-sdp",
    });
    expect(pc.addTransceiver).toHaveBeenCalledTimes(2);
    await publisher.stop();
    expect(pc.close).toHaveBeenCalled();
    expect((fetchMock.mock.calls as unknown[][])[1][1]).toMatchObject({
      method: "DELETE",
    });
  });

  it("hangs up and rejects when the provider refuses", async () => {
    const { pc } = fakePeer();
    vi.stubGlobal(
      "RTCPeerConnection",
      vi.fn(function () {
        return pc;
      }),
    );
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response("no", { status: 401 })),
    );
    const media = {
      getTracks: () => [track("video")],
    } as unknown as MediaStream;
    await expect(
      whipPublish("https://ingest.example/whip", media),
    ).rejects.toThrow("whip 401");
    expect(pc.close).toHaveBeenCalled();
  });

  it("swaps a new camera's tracks into the open session", async () => {
    const { pc, senders } = fakePeer();
    vi.stubGlobal(
      "RTCPeerConnection",
      vi.fn(function () {
        return pc;
      }),
    );
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response("a", { status: 201 })),
    );
    const publisher = await whipPublish("https://i.example/w", {
      getTracks: () => [track("video")],
    } as unknown as MediaStream);
    await publisher.replaceStream({
      getTracks: () => [track("video")],
    } as unknown as MediaStream);
    expect(senders[0].replaceTrack).toHaveBeenCalledTimes(1);
  });
});

describe("kept publishers", () => {
  it("are handed over by stream id and released once", async () => {
    const stop = vi.fn(async () => undefined);
    keepPublisher("s1", { stop, replaceStream: vi.fn() });
    expect(publisherOf("s1")).toBeDefined();
    await releasePublisher("s1");
    await releasePublisher("s1");
    expect(stop).toHaveBeenCalledTimes(1);
    expect(publisherOf("s1")).toBeUndefined();
  });
});
