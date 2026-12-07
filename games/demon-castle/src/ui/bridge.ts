const overlayCloseTarget = new EventTarget();

export function requestOverlayClose(): void {
  overlayCloseTarget.dispatchEvent(new Event("close"));
}

export function onOverlayCloseRequest(handler: () => void): () => void {
  overlayCloseTarget.addEventListener("close", handler);
  return () => overlayCloseTarget.removeEventListener("close", handler);
}
