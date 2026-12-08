// The loading frame mirrors the loaded layout (Figma file A, Web pages 07
// "Vault · Loading"): the 3D Body column with its card outline and three
// pills, the Measurements column with its banner, switches, rows and the
// Save block; the page and phone headers draw above it, as when loaded.
const BLOCK = "rounded-card bg-border/50";

export function VaultSkeleton() {
  return (
    <div
      aria-busy="true"
      data-testid="vault-loading"
      className="grid gap-x-9 gap-y-4 md:gap-y-10 min-[900px]:grid-cols-[minmax(0,396px)_minmax(0,1fr)]"
    >
      <span className="sr-only">Loading your measurements</span>
      <div aria-hidden className="hidden flex-col gap-2 md:flex">
        <div className="flex min-h-10 items-center">
          <span className="font-display text-title font-semibold text-text">
            Your 3D Body
          </span>
        </div>
        <div className={`h-3.5 ${BLOCK}`} />
        <div className={`h-3.5 w-3/5 ${BLOCK}`} />
        <div className="mt-6 rounded-[24px] border border-border p-3.5">
          <div
            className={`aspect-[190/310] w-[190px] rounded-[16px] ${BLOCK}`}
          />
          <div className="h-[84px]" />
        </div>
        <div className="grid grid-cols-3 gap-3">
          <div className={`h-10 ${BLOCK}`} />
          <div className={`h-10 ${BLOCK}`} />
          <div className={`h-10 ${BLOCK}`} />
        </div>
      </div>
      <div aria-hidden className="flex flex-col gap-4">
        <div className="flex min-h-10 items-center max-md:hidden">
          <span className="font-display text-title font-semibold text-text">
            Your Measurements
          </span>
        </div>
        <div className={`h-14 w-full min-[900px]:w-[90%] ${BLOCK}`} />
        <div className="flex justify-between">
          <div className="h-9 w-32 rounded-pill bg-border/50" />
          <div className="h-9 w-24 rounded-pill bg-border/50" />
        </div>
        <ul className="flex flex-col">
          {Array.from({ length: 10 }, (_, i) => (
            <li key={i} className="flex items-center justify-between py-[17px]">
              <span className={`h-2.5 w-28 ${BLOCK}`} />
              <span className={`h-2.5 w-14 ${BLOCK}`} />
            </li>
          ))}
        </ul>
        <div className={`h-12 w-full ${BLOCK}`} />
      </div>
    </div>
  );
}
