describe("tracer", () => {
  it("names the service before any other module loads", async () => {
    const saved = process.env.DD_SERVICE;
    delete process.env.DD_SERVICE;
    await jest.isolateModulesAsync(async () => {
      await import("./tracer");
    });
    expect(process.env.DD_SERVICE).toBe("apparule-api-realtime");
    if (saved !== undefined) process.env.DD_SERVICE = saved;
  });
});
