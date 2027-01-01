import { expect, it } from "vitest";
import { MockStore } from "./store";

it("a waist scanned on the men's list is marked only while the person is on the women's", () => {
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
  const waistIs = () => {
    const waist = store
      .session(scan.id, me.username)
      .measurements.find((m) => m.name === "waist");
    const sent = store
      .orderMeasurements(me.username)
      .measurements.find((m) => m.name === "waist");
    return [waist?.less_certain === true, sent?.less_certain === true];
  };
  expect(waistIs()).toEqual([false, false]);
  me.measurement_template = "women";
  expect(waistIs()).toEqual([true, true]);
  me.measurement_template = "men";
  expect(waistIs()).toEqual([false, false]);
});
