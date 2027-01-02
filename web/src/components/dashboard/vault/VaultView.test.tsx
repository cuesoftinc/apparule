// B4 vault page (Figma file A, Web pages 07): loading, empty, error, the two
// columns, and the capture, manual, history and height flows end to end over
// mocked repositories.
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type { MeasurementSession } from "@/models";
import { ToastProvider } from "../toast-context";

const useVaultMock = vi.fn();
const createCaptureSession = vi.fn();
const saveSession = vi.fn();
const deleteSession = vi.fn();
const back = vi.fn();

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
vi.mock("@/controllers/use-vault", () => ({
  useVault: () => useVaultMock(),
}));
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: {
    createCaptureSession: (...a: unknown[]) => createCaptureSession(...a),
    saveSession: (...a: unknown[]) => saveSession(...a),
    deleteSession: (...a: unknown[]) => deleteSession(...a),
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
  useRouter: () => ({ back, push: vi.fn(), replace: vi.fn() }),
}));
vi.mock("@/components/body-viewer/Body3D", () => ({
  Body3D: () => <div data-testid="body3d-stub" />,
}));
vi.mock("@/config/env", () => ({ env: { testMode: true } }));

import { accountRepo } from "@/models/repositories/account-repo";
import { VaultView } from "./VaultView";
import { portraitRepo } from "@/models/repositories/portrait-repo";

const daysAgo = (n: number) =>
  new Date(Date.now() - n * 86_400_000).toISOString();

const row = (
  session_id: string,
  name: string,
  value_cm: number,
  confidence: number | null,
) => ({
  id: `${session_id}-${name}`,
  session_id,
  name,
  value_cm,
  source: "pipeline" as const,
  confidence,
});

const scan: MeasurementSession = {
  id: "scan",
  customer_id: "acc",
  method: "mediapipe_2d_v2",
  input_height_cm: 168,
  status: "complete",
  measurements: [
    row("scan", "shoulder", 38.1, 0.9),
    row("scan", "bust", 92.7, 0.9),
    row("scan", "waist", 73.7, 0.5),
    row("scan", "hip", 104.1, 0.9),
  ],
  pipeline_meta: {},
  created_at: daysAgo(12),
};

const old: MeasurementSession = {
  ...scan,
  id: "old",
  method: "manual",
  input_height_cm: null,
  measurements: [row("old", "shoulder", 37.9, null)],
  created_at: daysAgo(60),
};

function vaultState(over: Record<string, unknown> = {}) {
  return {
    sessions: [scan, old],
    latest: [],
    freshness: "fresh",
    loading: false,
    refreshing: false,
    error: null,
    reload: vi.fn(),
    refresh: vi.fn().mockResolvedValue(undefined),
    addManualSession: vi.fn().mockResolvedValue(old),
    correctMeasurement: vi.fn().mockResolvedValue(scan),
    deleteSession: vi.fn().mockResolvedValue(undefined),
    exportSession: vi
      .fn()
      .mockResolvedValue({ url: "data:text/csv,a", format: "csv" }),
    ...over,
  };
}

const jpeg = (name: string) => new File(["x"], name, { type: "image/jpeg" });

function renderView(props: Parameters<typeof VaultView>[0] = {}) {
  return render(
    <ToastProvider>
      <VaultView {...props} />
    </ToastProvider>,
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  localStorage.clear();
  localStorage.setItem("apparule.unit_system", "imperial");
  useVaultMock.mockReturnValue(vaultState());
  URL.createObjectURL = () => "blob:mock";
  URL.revokeObjectURL = () => {};
});

async function openUpload() {
  fireEvent.click(screen.getByTestId("vault-retake"));
  fireEvent.click(screen.getByTestId("capture-option-photo-upload"));
  await screen.findByRole("dialog", { name: "Upload Two Photos" });
}

function pickBoth() {
  fireEvent.change(screen.getByTestId("capture-file-front"), {
    target: { files: [jpeg("front.jpg")] },
  });
  fireEvent.change(screen.getByTestId("capture-file-side"), {
    target: { files: [jpeg("side.jpg")] },
  });
}

describe("VaultView states", () => {
  it("empty: the first-measurement call to action opens the options", () => {
    useVaultMock.mockReturnValue(vaultState({ sessions: [] }));
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Get Measured" }));
    expect(
      screen.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
  });

  it("the Create chooser hands off with the options already open", () => {
    renderView({ initialSheet: "options" });
    expect(
      screen.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
  });
});

describe("VaultView page", () => {
  it("titles the page Vault with Help and a back arrow only on the phone", () => {
    renderView();
    const header = document.querySelector("[data-page-header]")!;
    expect(header).toHaveTextContent("Vault");
    expect(
      within(header as HTMLElement).getByRole("link", { name: "Help" }),
    ).toHaveAttribute("href", "/support");
    expect(
      within(header as HTMLElement).getByRole("button", { name: "Back" }),
    ).toHaveClass("md:hidden");
  });

  it("a scan measured but not saved before a reload comes back to be saved", () => {
    useVaultMock.mockReturnValue(
      vaultState({
        sessions: [{ ...scan, id: "unsaved", status: "pending_save" }, old],
      }),
    );
    renderView();
    expect(screen.getByTestId("save-to-vault")).toBeEnabled();
  });

  it("shows both columns from the newest scan", () => {
    renderView();
    expect(screen.getByTestId("body-panel")).toBeInTheDocument();
    expect(screen.getByText("Measured 12 days ago")).toBeInTheDocument();
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "15.0 in",
    );
    expect(screen.getByTestId("measure-row-bust")).toHaveTextContent("36.5 in");
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "1 Field to Verify",
    );
    expect(screen.queryByTestId("save-to-vault")).not.toBeInTheDocument();
    expect(screen.getByTestId("height-stat")).toHaveTextContent("5 ft 6 in");
  });

  it("switching the unit changes every figure at once", () => {
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Centimetres" }));
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "38.1 cm",
    );
    expect(screen.getByTestId("height-stat")).toHaveTextContent("168 cm");
    expect(localStorage.getItem("apparule.unit_system")).toBe("metric");
  });

  it("the Men set lists the men's fields", () => {
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Men" }));
    expect(screen.getByTestId("measure-row-chest")).toBeInTheDocument();
    expect(screen.queryByTestId("measure-row-bust")).toBeNull();
  });

  it("the page keeps to the list orders follow: a choice that was not saved goes back", async () => {
    const refresh = vi.fn().mockResolvedValue(undefined);
    useVaultMock.mockReturnValue({ ...useVaultMock(), refresh });
    renderView();
    const men = screen.getByRole("button", { name: "Men" });
    vi.mocked(accountRepo.updateMe).mockRejectedValueOnce(new Error("off"));
    fireEvent.click(men);
    expect(screen.getByTestId("measure-row-chest")).toBeInTheDocument();
    expect(await screen.findByTestId("measure-row-bust")).toBeInTheDocument();
    expect(refresh).not.toHaveBeenCalled();

    fireEvent.click(men);
    await waitFor(() => expect(refresh).toHaveBeenCalledTimes(1));
    expect(screen.getByTestId("measure-row-chest")).toBeInTheDocument();
  });

  it("two quick taps: the list saved last is the list shown", async () => {
    const refresh = vi.fn().mockResolvedValue(undefined);
    useVaultMock.mockReturnValue({ ...useVaultMock(), refresh });
    let onServer = "women";
    let answer = () => {};
    vi.mocked(accountRepo.updateMe).mockImplementation(async (patch) => {
      if (patch.measurement_template === "men")
        await new Promise<void>((resolve) => (answer = resolve));
      onServer = patch.measurement_template ?? onServer;
      return {} as never;
    });
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Men" }));
    await waitFor(() => expect(accountRepo.updateMe).toHaveBeenCalled());
    fireEvent.click(screen.getByRole("button", { name: "Women" }));
    answer();
    await waitFor(() => expect(refresh).toHaveBeenCalled());
    expect(screen.getByTestId("measure-row-bust")).toBeInTheDocument();
    expect(onServer).toBe("women");
    vi.mocked(accountRepo.updateMe).mockResolvedValue({} as never);
  });

  it("Share Measurements copies the values", async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });
    renderView();
    fireEvent.click(screen.getByTestId("vault-share"));
    expect(writeText).toHaveBeenCalledWith(expect.stringContaining("Shoulder"));
    expect(await screen.findByText("Measurements copied")).toBeInTheDocument();
  });

  it("Copy Measurements copies the paste text with its unit and confirms", async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });
    renderView();
    fireEvent.pointerDown(screen.getByTestId("more-menu"), {
      button: 0,
      ctrlKey: false,
    });
    fireEvent.click(screen.getByTestId("more-menu"));
    fireEvent.click(await screen.findByTestId("vault-copy-swaves"));
    const text = writeText.mock.calls[0]![0] as string;
    expect(text.split("\n")[0]).toBe("Template: Women");
    expect(text).toMatch(/^Shoulder: \d+\.\d (cm|in)$/m);
    expect(text).not.toContain("Hip");
    expect(await screen.findByText("Measurements copied.")).toBeInTheDocument();
  });
});

describe("VaultView history", () => {
  it("a row opens the history with the newest session chosen; refresh runs", () => {
    const state = vaultState();
    useVaultMock.mockReturnValue(state);
    renderView();
    fireEvent.click(screen.getByTestId("measure-row-shoulder"));
    expect(state.refresh).toHaveBeenCalled();
    const radios = within(screen.getByTestId("history-list")).getAllByRole(
      "radio",
    );
    expect(radios[0]).toHaveAttribute("aria-checked", "true");
  });

  it("choosing the older session shows only its values; the newest returns to the merged view", () => {
    renderView();
    fireEvent.click(screen.getByTestId("measure-row-shoulder"));
    const radios = screen.getAllByRole("radio");
    fireEvent.click(radios[1]!);
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "14.9 in",
    );
    expect(screen.getByTestId("measure-row-bust")).toHaveTextContent(
      "Not measured yet",
    );
    expect(screen.queryByTestId("confidence-summary")).toBeNull();
  });

  it("deleting the selected session deletes it and tells the person", async () => {
    const state = vaultState();
    useVaultMock.mockReturnValue(state);
    renderView();
    fireEvent.click(screen.getByTestId("measure-row-shoulder"));
    fireEvent.click(screen.getByTestId("history-delete"));
    await waitFor(() =>
      expect(state.deleteSession).toHaveBeenCalledWith("scan"),
    );
    expect(await screen.findByText("Session deleted")).toBeInTheDocument();
  });
});

describe("VaultView corrections (F2-5)", () => {
  const corrected: MeasurementSession = {
    ...scan,
    measurements: [
      ...scan.measurements,
      {
        id: "scan-bust-fix",
        session_id: "scan",
        name: "bust",
        value_cm: 95.3,
        source: "manual_correction",
        confidence: null,
      },
    ],
  };

  it("the card shows the corrected value with a Corrected chip, the original in history", () => {
    useVaultMock.mockReturnValue(vaultState({ sessions: [corrected, old] }));
    renderView();
    const bust = screen.getByTestId("measure-row-bust");
    expect(bust).toHaveTextContent("37.5 in");
    expect(within(bust).getByTestId("corrected-chip")).toHaveTextContent(
      "Corrected",
    );
    expect(
      within(screen.getByTestId("measure-row-shoulder")).queryByTestId(
        "corrected-chip",
      ),
    ).toBeNull();
    fireEvent.click(bust);
    expect(screen.getByTestId("original-bust")).toHaveTextContent(
      "Original 36.5 in",
    );
  });

  it("a corrected low-confidence field no longer asks to be verified", () => {
    const lowWaist = {
      ...scan,
      measurements: [
        ...scan.measurements,
        {
          id: "scan-waist-fix",
          session_id: "scan",
          name: "waist",
          value_cm: 75,
          source: "manual_correction" as const,
          confidence: null,
        },
      ],
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [lowWaist, old] }));
    renderView();
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "High Confidence",
    );
  });

  it("a marked measure counts in the banner whatever its number, until it is typed", () => {
    const marked = {
      ...scan,
      measurements: [
        row("scan", "bust", 92.7, 0.9),
        { ...row("scan", "waist", 73.7, 0.9), less_certain: true },
      ],
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [marked] }));
    const { unmount } = renderView();
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "1 Field to Verify",
    );
    expect(screen.queryByText("High Confidence")).toBeNull();
    unmount();

    const typed = {
      ...marked,
      measurements: [
        ...marked.measurements,
        {
          ...row("scan", "waist", 75, null),
          id: "scan-waist-typed",
          source: "manual_correction" as const,
        },
      ],
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [typed] }));
    renderView();
    expect(screen.getByTestId("confidence-summary").textContent).toBe(
      "High Confidence",
    );
  });

  it("an older typed value stands over a newer marked reading: no marked row, nothing to verify", () => {
    const marked = {
      ...scan,
      measurements: [
        row("scan", "bust", 92.7, 0.9),
        { ...row("scan", "shoulder", 38.1, 0.69), less_certain: true },
      ],
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [marked, old] }));
    renderView();
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "14.9 in",
    );
    // one value and no mark, nowhere on the page: the figures under the body follow the list
    expect(screen.queryByTestId("less-certain")).toBeNull();
    expect(screen.queryByTestId("less-certain-note")).toBeNull();
    expect(screen.getByTestId("body-stats")).toHaveTextContent("14.9 in");
    expect(document.body).not.toHaveTextContent("15.0 in");
    expect(screen.getByTestId("confidence-summary").textContent).toBe(
      "High Confidence",
    );
  });

  it("the figures follow the list on show: an older bust never stands for the Men list's chest", () => {
    const men = {
      ...scan,
      measurements: [
        { ...row("scan", "chest", 101.6, 0.69), less_certain: true },
      ],
    };
    const women = {
      ...scan,
      id: "women",
      measurements: [row("women", "bust", 92.7, 0.9)],
      created_at: daysAgo(40),
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [men, women] }));
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Men" }));
    const body = within(screen.getByTestId("body-panel"));
    expect(body.getByText("Chest")).toBeInTheDocument();
    expect(body.getByText("40.0 in")).toBeInTheDocument();
    expect(body.getAllByTestId("less-certain")).toHaveLength(1);
    expect(body.queryByText("Bust")).toBeNull();
    expect(body.queryByText("36.5 in")).toBeNull();
  });

  it("a marked row an older photo supplies is counted, with the newest set clean", () => {
    const clean = { ...scan, measurements: [row("scan", "bust", 92.7, 0.9)] };
    const older = {
      ...scan,
      id: "older",
      measurements: [
        { ...row("older", "thigh", 58.2, 0.69), less_certain: true },
      ],
      created_at: daysAgo(40),
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [clean, older] }));
    renderView();
    expect(screen.getAllByTestId("less-certain")).toHaveLength(1);
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "1 Field to Verify",
    );
  });

  it("History offers Correct, saves through the vault and tells the person", async () => {
    const state = vaultState();
    useVaultMock.mockReturnValue(state);
    renderView();
    fireEvent.click(screen.getByTestId("measure-row-shoulder"));
    fireEvent.click(screen.getByRole("button", { name: "Correct Waist" }));
    fireEvent.change(screen.getByTestId("correct-waist"), {
      target: { value: "30" },
    });
    fireEvent.click(screen.getByTestId("correct-save-waist"));
    await waitFor(() =>
      expect(state.correctMeasurement).toHaveBeenCalledWith("scan", [
        { name: "waist", value_cm: 76.2 },
      ]),
    );
    expect(
      await screen.findByText("Measurement corrected"),
    ).toBeInTheDocument();
  });
});

describe("VaultView manual entry", () => {
  it("Enter Manually starts with typed values only, never a photo reading, and saves a session", async () => {
    // Newest first: waist typed, shoulder corrected on the scan, the rest read from photos.
    const typed: MeasurementSession = {
      ...old,
      id: "typed",
      measurements: [row("typed", "waist", 76.2, null)],
      created_at: daysAgo(1),
    };
    const corrected: MeasurementSession = {
      ...scan,
      measurements: [
        ...scan.measurements,
        {
          ...row("scan", "shoulder", 40.6, null),
          id: "fix",
          source: "manual_correction",
        },
      ],
    };
    const state = vaultState({ sessions: [typed, corrected] });
    useVaultMock.mockReturnValue(state);
    renderView();
    fireEvent.click(screen.getByTestId("vault-retake"));
    fireEvent.click(screen.getByTestId("capture-option-manual-entry"));
    expect(
      await screen.findByTestId("manual-entry-dialog"),
    ).toBeInTheDocument();
    expect(screen.getByTestId("manual-bust")).toHaveValue("");
    fireEvent.click(screen.getByTestId("manual-save"));
    await waitFor(() => expect(state.addManualSession).toHaveBeenCalled());
    const [saved, body] = state.addManualSession.mock.calls[0]!;
    expect(saved.map((m: { name: string }) => m.name).sort()).toEqual([
      "shoulder",
      "waist",
    ]);
    expect(body).toEqual({ heightCm: 167.6, weightKg: null });
    expect(await screen.findByText("Saved to your vault")).toBeInTheDocument();
    expect(localStorage.getItem("apparule.height_cm")).not.toBeNull();
  });

  it("a tape entry with a height builds the body panel without photos (R130), and asks for no portrait", () => {
    localStorage.clear();
    vi.mocked(portraitRepo.latest).mockClear();
    const typed: MeasurementSession = {
      ...old,
      id: "typed",
      input_height_cm: 172.7,
      measurements: [
        row("typed", "waist", 70, null),
        row("typed", "bust", 90, null),
      ],
      created_at: daysAgo(1),
    };
    useVaultMock.mockReturnValue(vaultState({ sessions: [typed] }));
    renderView();
    expect(screen.getByTestId("height-stat")).toHaveTextContent("5 ft 8 in");
    expect(screen.queryByText(/Photos/)).toBeNull();
    expect(portraitRepo.latest).not.toHaveBeenCalled();
  });
});

describe("VaultView height", () => {
  it("the height figure opens Edit Height and remembers the new height", async () => {
    renderView();
    fireEvent.click(screen.getByTestId("height-stat"));
    expect(await screen.findByTestId("edit-height-dialog")).toBeInTheDocument();
    fireEvent.change(screen.getByTestId("height-field-ft"), {
      target: { value: "6" },
    });
    fireEvent.change(screen.getByTestId("height-field-in"), {
      target: { value: "0" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Save Height" }));
    expect(await screen.findByText("Height saved")).toBeInTheDocument();
    expect(localStorage.getItem("apparule.height_cm")).toBe("182.9");
    expect(screen.getByTestId("height-stat")).toHaveTextContent("6 ft 0 in");
  });
});

describe("VaultView upload capture", () => {
  const pending: MeasurementSession = {
    ...scan,
    id: "pending",
    status: "pending_save",
    created_at: new Date().toISOString(),
    measurements: [
      row("pending", "shoulder", 40, 0.95),
      row("pending", "bust", 95, 0.95),
    ],
  };

  it("photos, height, checking, then the results wait on the page to be saved", async () => {
    createCaptureSession.mockResolvedValue(pending);
    saveSession.mockResolvedValue({ ...pending, status: "complete" });
    const state = vaultState();
    useVaultMock.mockReturnValue(state);
    renderView();
    await openUpload();
    expect(screen.getByTestId("measure-me")).toBeDisabled();
    pickBoth();
    fireEvent.click(screen.getByTestId("measure-me"));

    const height = await screen.findByRole("dialog", { name: "Your Height" });
    expect(
      within(height).getByText("Step 1 of 2 · Height"),
    ).toBeInTheDocument();
    expect(screen.getByTestId("height-field-ft")).toHaveValue("5");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));

    expect(
      await screen.findByRole("dialog", { name: "Checking Your Photos" }),
    ).toBeInTheDocument();
    await waitFor(() => expect(createCaptureSession).toHaveBeenCalled(), {
      timeout: 4000,
    });
    expect(createCaptureSession.mock.calls[0]![2]).toBeCloseTo(167.6, 0);

    await waitFor(
      () => expect(screen.getByTestId("save-to-vault")).toBeEnabled(),
      {
        timeout: 4000,
      },
    );
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "15.7 in",
    );
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "High Confidence",
    );

    fireEvent.click(screen.getByTestId("save-to-vault"));
    await waitFor(() => expect(saveSession).toHaveBeenCalledWith("pending"));
    expect(await screen.findByText("Saved to your vault")).toBeInTheDocument();
    expect(state.refresh).toHaveBeenCalled();
  });

  it("a quality failure returns to the photos with the rows; only the failing pose is re-picked", async () => {
    createCaptureSession.mockRejectedValueOnce(
      new ApiError("arms_position", "Keep arms slightly away", 422, {
        pose: "side",
        guidance: "Keep arms slightly away from your body",
      }),
    );
    createCaptureSession.mockResolvedValueOnce(pending);
    renderView();
    await openUpload();
    pickBoth();
    fireEvent.click(screen.getByTestId("measure-me"));
    fireEvent.click(await screen.findByRole("button", { name: "Continue" }));

    const rows = await screen.findByTestId("qc-rows", {}, { timeout: 4000 });
    expect(rows).toHaveTextContent("Whole body in frame");
    expect(rows).toHaveTextContent("Arms are hiding your waist line");
    expect(screen.getByAltText("Front Photo preview")).toBeInTheDocument();
    expect(screen.getByTestId("measure-me")).toBeDisabled();

    fireEvent.change(screen.getByTestId("capture-file-side"), {
      target: { files: [jpeg("side2.jpg")] },
    });
    expect(screen.getByTestId("measure-me")).toBeEnabled();
    expect(screen.queryByTestId("qc-rows")).toBeNull();
    fireEvent.click(screen.getByTestId("measure-me"));
    fireEvent.click(await screen.findByRole("button", { name: "Continue" }));
    await waitFor(
      () => expect(screen.getByTestId("save-to-vault")).toBeEnabled(),
      {
        timeout: 4000,
      },
    );
  });

  it("a failed upload shows the error card and Try Again measures once more", async () => {
    createCaptureSession.mockRejectedValueOnce(
      new ApiError("internal", "busy", 500),
    );
    createCaptureSession.mockResolvedValueOnce(pending);
    renderView();
    await openUpload();
    pickBoth();
    fireEvent.click(screen.getByTestId("measure-me"));
    fireEvent.click(await screen.findByRole("button", { name: "Continue" }));
    const card = await screen.findByTestId(
      "upload-error-dialog",
      {},
      { timeout: 4000 },
    );
    expect(card).toHaveTextContent("Something went wrong");
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    await waitFor(
      () => expect(screen.getByTestId("save-to-vault")).toBeEnabled(),
      {
        timeout: 4000,
      },
    );
    expect(createCaptureSession).toHaveBeenCalledTimes(2);
  });

  it("photos that uploaded and were not measured say so, and Try Again sends them anew", async () => {
    createCaptureSession.mockRejectedValueOnce(
      new ApiError("pipeline_busy", "Measuring took too long", 503),
    );
    createCaptureSession.mockResolvedValueOnce(pending);
    renderView();
    await openUpload();
    pickBoth();
    fireEvent.click(screen.getByTestId("measure-me"));
    fireEvent.click(await screen.findByRole("button", { name: "Continue" }));
    const card = await screen.findByTestId(
      "upload-error-dialog",
      {},
      { timeout: 4000 },
    );
    expect(card).toHaveTextContent("Couldn’t measure your photos");
    expect(card).not.toHaveTextContent("connection");
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    await waitFor(
      () => expect(screen.getByTestId("save-to-vault")).toBeEnabled(),
      {
        timeout: 4000,
      },
    );
    const [first, second] = createCaptureSession.mock.calls;
    expect(second![3]).not.toBe(first![3]);
  });

  it("a wrong file type marks the tile and keeps Measure Me off", async () => {
    renderView();
    await openUpload();
    fireEvent.change(screen.getByTestId("capture-file-front"), {
      target: { files: [new File(["x"], "a.gif", { type: "image/gif" })] },
    });
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Use a JPEG, PNG or WebP under 10 MB",
    );
    expect(screen.getByTestId("measure-me")).toBeDisabled();
  });

  it("a pending scan can be discarded with Retake", async () => {
    createCaptureSession.mockResolvedValue(pending);
    deleteSession.mockResolvedValue(undefined);
    renderView();
    await openUpload();
    pickBoth();
    fireEvent.click(screen.getByTestId("measure-me"));
    fireEvent.click(await screen.findByRole("button", { name: "Continue" }));
    await waitFor(
      () => expect(screen.getByTestId("save-to-vault")).toBeEnabled(),
      {
        timeout: 4000,
      },
    );
    fireEvent.click(screen.getByTestId("vault-retake"));
    await waitFor(() => expect(deleteSession).toHaveBeenCalledWith("pending"));
    expect(
      await screen.findByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
  });
});
