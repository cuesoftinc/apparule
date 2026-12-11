const mockInit = jest.fn();
jest.mock("@cuesoftinc/observability-node", () => ({
  initObservability: mockInit,
}));

describe("tracer", () => {
  it("names the service and sends each finished trace at once", async () => {
    await import("./tracer");
    expect(mockInit).toHaveBeenCalledWith({
      service: "apparule-api-realtime",
      tracer: { flushInterval: 0 },
    });
  });
});
