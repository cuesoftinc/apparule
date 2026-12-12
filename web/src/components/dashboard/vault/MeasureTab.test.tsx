// R6, R7, R13 and R38 on the Measure tab: the vault's page with Measure
// Again, the 3D body slot, the history and the less-accurate line.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import type { MeasurementSession } from "@/models";
import { ToastProvider } from "../toast-context";

const useVaultMock = vi.fn();
const push = vi.fn();

vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    account: {
      username: "kiki",
      display_name: "Kiki Adeyemi",
      measurement_template: "women",
    },
    refreshAccount: vi.fn(),
  }),
}));
vi.mock("@/controllers/use-vault", () => ({ useVault: () => useVaultMock() }));
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: {
    createCaptureSession: vi.fn(),
    saveSession: vi.fn(),
    deleteSession: vi.fn(),
  },
}));
vi.mock("@/models/repositories/portrait-repo", () => ({
  portraitRepo: {
    latest: vi.fn().mockResolvedValue(null),
    render: vi.fn(async () => {
      const { ApiError } = await import("@/lib/api");
      throw new ApiError("capability_unavailable", "off", 503);
    }),
    remove: vi.fn(),
  },
}));
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { updateMe: vi.fn().mockResolvedValue({}) },
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ back: vi.fn(), push, replace: vi.fn() }),
}));
vi.mock("@/components/body-viewer/Body3D", () => ({
  Body3D: (props: { onMeasure?: () => void; stageClassName?: string }) => (
    <div data-testid="body3d-stub" data-stage={props.stageClassName}>
      <button onClick={props.onMeasure}>Take Measurements</button>
    </div>
  ),
}));
vi.mock("@/config/env", () => ({ env: { testMode: true } }));

import { VaultView, safeReturnTo } from "./VaultView";
import { heightSuspect, weightMissing } from "./vault-data";

const daysAgo = (n: number) =>
  new Date(Date.now() - n * 86_400_000).toISOString();

const row = (id: string, name: string, value_cm: number) => ({
  id: `${id}-${name}`,
  session_id: id,
  name,
  value_cm,
  source: "pipeline" as const,
  confidence: 0.9,
});

const scan: MeasurementSession = {
  id: "scan",
  customer_id: "acc",
  method: "mediapipe_2d_v2",
  input_height_cm: 168,
  status: "complete",
  measurements: [row("scan", "shoulder", 38.1), row("scan", "bust", 92.7)],
  pipeline_meta: {},
  created_at: daysAgo(12),
};
const older: MeasurementSession = {
  ...scan,
  id: "older",
  created_at: daysAgo(60),
};

function state(over: Record<string, unknown> = {}) {
  return {
    sessions: [scan, older],
    latest: [],
    freshness: "fresh",
    loading: false,
    refreshing: false,
    error: null,
    reload: vi.fn(),
    refresh: vi.fn().mockResolvedValue(undefined),
    addManualSession: vi.fn(),
    deleteSession: vi.fn(),
    exportSession: vi.fn(),
    ...over,
  };
}

function view(props: Parameters<typeof VaultView>[0] = {}) {
  return render(
    <ToastProvider>
      <VaultView mode="measure" {...props} />
    </ToastProvider>,
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  localStorage.setItem("apparule.unit_system", "imperial");
  useVaultMock.mockReturnValue(state());
});

describe("the Measure tab", () => {
  it("is titled Measure and offers Measure Again, Copy Measurements and Share", () => {
    view();
    expect(document.querySelector("[data-page-header]")).toHaveTextContent(
      "Measure",
    );
    expect(screen.getByTestId("vault-retake")).toHaveAccessibleName(
      "Measure Again",
    );
    expect(screen.getByTestId("more-menu")).toBeInTheDocument();
    expect(screen.getByTestId("vault-share")).toBeInTheDocument();
  });

  it("switches between in and cm", () => {
    view();
    fireEvent.click(screen.getByRole("button", { name: "Centimetres" }));
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "38.1 cm",
    );
  });

  it("lists the past sessions and a tap shows that session", () => {
    view();
    const history = screen.getByTestId("measure-history");
    const items = history.querySelectorAll("li button");
    expect(items).toHaveLength(2);
    fireEvent.click(items[1]!);
    expect(items[1]).toHaveAttribute("aria-pressed", "true");
  });

  it("mounts the person's own 3D body in the slot, not the old preview card", async () => {
    view();
    expect(screen.getByTestId("body-slot")).toContainElement(
      await screen.findByTestId("body3d-stub"),
    );
    expect(screen.queryByText("3D Preview")).toBeNull();
  });

  it("the 3D body's empty state opens the capture options", async () => {
    view();
    fireEvent.click(
      await screen.findByRole("button", { name: "Take Measurements" }),
    );
    expect(
      screen.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
  });

  it("takes another widget in the 3D slot when one is given", async () => {
    view({ bodySlot: <div data-testid="custom-body">3D</div> });
    expect(await screen.findByTestId("custom-body")).toBeInTheDocument();
    expect(screen.queryByText("3D Preview")).toBeNull();
  });

  it("says a scan without weight is less accurate", () => {
    view();
    expect(screen.getByTestId("less-accurate")).toHaveTextContent(
      "Less accurate without weight",
    );
  });

  it("says nothing when the scan carried a weight", () => {
    useVaultMock.mockReturnValue(
      state({ sessions: [{ ...scan, input_weight_kg: 68 }] }),
    );
    view();
    expect(screen.queryByTestId("less-accurate")).toBeNull();
  });

  it("asks to double-check the height when the scan is flagged", () => {
    useVaultMock.mockReturnValue(
      state({
        sessions: [
          { ...scan, pipeline_meta: { qc: { height_suspect: true } } },
        ],
      }),
    );
    view();
    expect(screen.getByTestId("height-suspect")).toHaveTextContent(
      "Double-check your height",
    );
  });

  it("says nothing about height when the scan is not flagged", () => {
    useVaultMock.mockReturnValue(
      state({
        sessions: [
          { ...scan, pipeline_meta: { qc: { height_suspect: false } } },
        ],
      }),
    );
    view();
    expect(screen.queryByTestId("height-suspect")).toBeNull();
  });

  it("with none measured it is the empty state with a way in", () => {
    useVaultMock.mockReturnValue(state({ sessions: [] }));
    view();
    fireEvent.click(screen.getByRole("button", { name: "Get Measured" }));
    expect(
      screen.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
  });

  it("opens the options when sent here to measure", () => {
    view({ initialSheet: "options", returnTo: "/dashboard" });
    expect(
      screen.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
  });
});

describe("heightSuspect", () => {
  it("reads the API's qc flag and the plain flag, never on a tape entry", () => {
    expect(
      heightSuspect({
        ...scan,
        pipeline_meta: { qc: { height_suspect: true } },
      }),
    ).toBe(true);
    expect(
      heightSuspect({ ...scan, pipeline_meta: { height_suspect: true } }),
    ).toBe(true);
    expect(heightSuspect({ ...scan, pipeline_meta: { qc: "pass" } })).toBe(
      false,
    );
    expect(heightSuspect({ ...scan, pipeline_meta: {} })).toBe(false);
    expect(
      heightSuspect({
        ...scan,
        method: "manual",
        pipeline_meta: { qc: { height_suspect: true } },
      }),
    ).toBe(false);
  });
});

describe("weightMissing and safeReturnTo", () => {
  it("a tape entry never asks for weight", () => {
    expect(weightMissing({ ...scan, method: "manual" })).toBe(false);
  });
  it("the result's own flag wins", () => {
    expect(
      weightMissing({ ...scan, pipeline_meta: { weight_missing: false } }),
    ).toBe(false);
    expect(
      weightMissing({
        ...scan,
        input_weight_kg: 60,
        pipeline_meta: { weight_missing: true },
      }),
    ).toBe(true);
  });
  it("only an in-app path is a place to return to", () => {
    expect(safeReturnTo("/dashboard/explore")).toBe("/dashboard/explore");
    expect(safeReturnTo("//evil.example")).toBeNull();
    expect(safeReturnTo("https://evil.example")).toBeNull();
    expect(safeReturnTo(undefined)).toBeNull();
  });
});
