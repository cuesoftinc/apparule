import { JsonLogger } from "./json-logger";

describe("JsonLogger", () => {
  const original = process.env.DD_VERSION;
  let lines: string[];
  let spy: jest.SpyInstance;

  beforeEach(() => {
    lines = [];
    spy = jest.spyOn(process.stdout, "write").mockImplementation((chunk) => {
      lines.push(String(chunk));
      return true;
    });
  });

  afterEach(() => {
    spy.mockRestore();
    if (original === undefined) delete process.env.DD_VERSION;
    else process.env.DD_VERSION = original;
  });

  it("carries the release when DD_VERSION is set", () => {
    process.env.DD_VERSION = "sha-1a2b3c4";
    new JsonLogger().log("ran", "Ctx");
    expect(JSON.parse(lines[0] ?? "{}")["dd.version"]).toBe("sha-1a2b3c4");
  });

  it("carries no release without DD_VERSION", () => {
    delete process.env.DD_VERSION;
    new JsonLogger().log("ran", "Ctx");
    expect(JSON.parse(lines[0] ?? "{}")).not.toHaveProperty("dd.version");
  });
});
