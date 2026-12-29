import { expect, it } from "vitest";
import { MockStore } from "./store";

it("a waist scanned on the men's list counts only while the person is on it", () => {
  const store = new MockStore();
  const [me] = store.accounts.filter((a) => a.measurement_template);
  if (!me) throw new Error("no seeded account has a list");
  me.measurement_template = "men";
  store.sessions = [];
  const scan = store.createCaptureSession(me.username, {
    input_height_cm: 175,
    filenameFront: "front.jpg",
    filenameSide: "side.jpg",
  });
  store.saveSession(scan.id, me.username);
  const held = () => {
    const waist = store
      .session(scan.id, me.username)
      .measurements.find((m) => m.name === "waist");
    const { missing } = store.orderMeasurements(me.username);
    return [waist?.not_for_tailor === true, missing.includes("waist")];
  };
  expect(held()).toEqual([false, false]);
  me.measurement_template = "women";
  expect(held()).toEqual([true, true]);
  me.measurement_template = "men";
  expect(held()).toEqual([false, false]);
});
