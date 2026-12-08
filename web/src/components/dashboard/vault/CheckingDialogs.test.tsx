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
