import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { CheckingDialog, UploadErrorDialog } from "./CheckingDialogs";

describe("CheckingDialog", () => {
  it("says what it is doing, with the front photo beside it", () => {
    render(
      <CheckingDialog open onOpenChange={vi.fn()} previewUrl="blob:front" />,
    );
    expect(
      screen.getByRole("dialog", { name: "Checking Your Photos" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent(
      "Checking your photos",
    );
    expect(screen.getByRole("status")).toHaveTextContent(
      "Checking it follows our rules",
    );
  });
});

describe("CheckingDialog while the safety check starts", () => {
  it("says it is waiting for the safety check, not that it is checking", () => {
    render(
      <CheckingDialog
        open
        onOpenChange={vi.fn()}
        previewUrl={null}
        safetyStarting
      />,
    );
    expect(screen.getByRole("status")).toHaveTextContent(
      "Starting the safety check",
    );
    expect(screen.getByRole("status")).toHaveTextContent(
      "can take up to two minutes",
    );
  });
});

describe("UploadErrorDialog", () => {
  it("explains the failure and offers Try Again", () => {
    const onRetry = vi.fn();
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "network" }}
        onRetry={onRetry}
        onEnterManually={vi.fn()}
      />,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t upload your photos",
    );
    // The web holds the photos only in this card: it promises no more.
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Try Again sends the same two photos.",
    );
    expect(screen.getByRole("alert")).not.toHaveTextContent("on this device");
    expect(
      screen.getByRole("button", { name: "Enter Manually" }),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onRetry).toHaveBeenCalled();
  });
});

describe("UploadErrorDialog for a capture limit or the daily quota", () => {
  it("shows the API's sentence, offers no Try Again and leads to tape entry", () => {
    const onEnterManually = vi.fn();
    const sentence = "Daily upload limit reached. Try again in 5 hours.";
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "limited", message: sentence }}
        onRetry={vi.fn()}
        onEnterManually={onEnterManually}
      />,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "You’ve reached the photo limit",
    );
    expect(screen.getByRole("alert")).toHaveTextContent(sentence);
    expect(screen.getByRole("alert")).not.toHaveTextContent("connection");
    expect(screen.queryByRole("button", { name: "Try Again" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enter Manually" }));
    expect(onEnterManually).toHaveBeenCalled();
  });
});

describe("UploadErrorDialog for what the gateway and the API answer", () => {
  const paused =
    "Several of your uploads were turned away, so uploads are paused for now. Try again in 42 minutes.";

  it("a pause shows the API's sentence as given, no retry, and tape entry", () => {
    const onEnterManually = vi.fn();
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "paused", message: paused }}
        onRetry={vi.fn()}
        onEnterManually={onEnterManually}
      />,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Photo uploads are paused",
    );
    expect(screen.getByRole("alert")).toHaveTextContent(paused);
    expect(screen.queryByRole("button", { name: "Try Again" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enter Manually" }));
    expect(onEnterManually).toHaveBeenCalled();
  });

  it("a safety check that never answered says nothing was stored and offers both ways on", () => {
    const onRetry = vi.fn();
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "safety_unavailable" }}
        onRetry={onRetry}
        onEnterManually={vi.fn()}
      />,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "The safety check isn’t answering",
    );
    expect(screen.getByRole("alert")).toHaveTextContent("nothing was stored");
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onRetry).toHaveBeenCalled();
    expect(
      screen.getByRole("button", { name: "Enter Manually" }),
    ).toBeInTheDocument();
  });

  it("a deployment without photo uploads says so and offers tape entry only", () => {
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "uploads_off" }}
        onRetry={vi.fn()}
        onEnterManually={vi.fn()}
      />,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Photo uploads aren’t available on this site yet",
    );
    expect(screen.queryByRole("button", { name: "Try Again" })).toBeNull();
    expect(
      screen.getByRole("button", { name: "Enter Manually" }),
    ).toBeInTheDocument();
  });
});

describe("UploadErrorDialog when photo processing is off", () => {
  it("says so, links to Privacy and Consent, and keeps tape entry open", () => {
    const onEnterManually = vi.fn();
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "photo_processing_off" }}
        onRetry={vi.fn()}
        onEnterManually={onEnterManually}
      />,
    );
    const alert = screen.getByRole("alert");
    expect(alert).toHaveAttribute("data-problem", "photo_processing_off");
    expect(alert).toHaveTextContent("Photo processing is off");
    expect(alert).toHaveTextContent("Turn on photo processing");
    expect(
      screen.getByRole("link", { name: "Privacy and Consent" }),
    ).toHaveAttribute("href", "/dashboard/settings/privacy");
    expect(screen.queryByRole("button", { name: "Try Again" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enter Manually" }));
    expect(onEnterManually).toHaveBeenCalled();
  });
});

describe("UploadErrorDialog for photos that are in but were not measured", () => {
  it.each([
    [
      "measuring",
      "Couldn’t measure your photos",
      "measuring them didn’t finish",
    ],
    [
      "results_unreachable",
      "Couldn’t get your results",
      "the connection dropped while they were measured",
    ],
  ] as const)(
    "%s says the photos uploaded and offers Try Again",
    (kind, title, detail) => {
      const onRetry = vi.fn();
      render(
        <UploadErrorDialog
          open
          onOpenChange={vi.fn()}
          problem={{ kind }}
          onRetry={onRetry}
          onEnterManually={vi.fn()}
        />,
      );
      const alert = screen.getByRole("alert");
      expect(alert).toHaveTextContent(title);
      expect(alert).toHaveTextContent("Your photos uploaded");
      expect(alert).toHaveTextContent(detail);
      expect(alert).not.toHaveTextContent("Couldn’t upload");
      fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
      expect(onRetry).toHaveBeenCalled();
    },
  );

  it("an error the API answered names no connection problem", () => {
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind: "server" }}
        onRetry={vi.fn()}
        onEnterManually={vi.fn()}
      />,
    );
    const alert = screen.getByRole("alert");
    expect(alert).toHaveTextContent("Something went wrong");
    expect(alert).not.toHaveTextContent("connection");
    expect(
      screen.getByRole("button", { name: "Try Again" }),
    ).toBeInTheDocument();
  });
});

describe("the cards of a capture for a client", () => {
  it("name the client in the progress card", () => {
    render(
      <CheckingDialog
        open
        onOpenChange={vi.fn()}
        previewUrl={null}
        who="Zainab"
      />,
    );
    expect(
      screen.getByRole("dialog", { name: "Checking Zainab’s Photos" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent(
      "Checking Zainab’s photos",
    );
    expect(screen.getByRole("status")).not.toHaveTextContent(/your/i);
  });

  it("name the client when the safety check starts", () => {
    render(
      <CheckingDialog
        open
        onOpenChange={vi.fn()}
        previewUrl={null}
        safetyStarting
        who="Zainab"
      />,
    );
    expect(screen.getByRole("status")).toHaveTextContent(
      "We send Zainab’s photos again",
    );
  });

  it.each([
    ["network", "Couldn’t upload Zainab’s photos"],
    ["measuring", "Couldn’t measure Zainab’s photos"],
    ["results_unreachable", "Couldn’t get Zainab’s results"],
    ["server", "Zainab’s photos weren’t measured"],
    ["safety_unavailable", "enter their measurements by hand"],
  ] as const)("name the client in the %s error card", (kind, text) => {
    render(
      <UploadErrorDialog
        open
        onOpenChange={vi.fn()}
        problem={{ kind }}
        onRetry={vi.fn()}
        onEnterManually={vi.fn()}
        who="Zainab"
      />,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(text);
    expect(screen.getByRole("alert").textContent).not.toMatch(
      /your (photos|results|measurements)/i,
    );
  });
});
