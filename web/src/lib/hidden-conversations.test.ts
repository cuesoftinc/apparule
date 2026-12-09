import { beforeEach, describe, expect, it } from "vitest";
import { hiddenConversations, hideConversation } from "./hidden-conversations";

describe("hidden conversations", () => {
  beforeEach(() => window.sessionStorage.clear());

  it("starts empty", () => {
    expect(hiddenConversations().size).toBe(0);
  });

  it("remembers a hidden thread once", () => {
    hideConversation("c1");
    hideConversation("c1");
    hideConversation("c2");
    expect([...hiddenConversations()].sort()).toEqual(["c1", "c2"]);
  });

  it("ignores a damaged value", () => {
    window.sessionStorage.setItem("apparule:hidden-conversations", "{oops");
    expect(hiddenConversations().size).toBe(0);
  });
});
