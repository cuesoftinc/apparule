// The composer keeps one unsent draft per account in localStorage, under the
// account's username; a rename moves it to the new name.
export const composerDraftKey = (username: string) =>
  `apparule.composer.draft.${username}`;

export function moveComposerDraft(from: string, to: string): void {
  if (from === to) return;
  try {
    const raw = window.localStorage.getItem(composerDraftKey(from));
    if (raw === null) return;
    if (window.localStorage.getItem(composerDraftKey(to)) === null) {
      window.localStorage.setItem(composerDraftKey(to), raw);
    }
    window.localStorage.removeItem(composerDraftKey(from));
  } catch {
    // storage blocked: there is no draft to move
  }
}
