"use client";

// Dev only: throws on render so the branded error boundary (app/error.tsx)
// can be looked at and pictured at every width.
export default function ErrorBoundaryProbe(): never {
  throw new Error("error boundary probe");
}
