"use client";

import { useEffect, useId, useRef, type ReactNode } from "react";

/**
 * A modal on the native <dialog>: the browser keeps focus inside, Esc closes it and the page behind
 * goes inert. Focus moves to the heading on open and back to what opened it on close. On a phone it
 * is a sheet from the bottom, its actions in thumb reach. Drawn like the SDK docs' cards.
 */
export default function Sheet({ open, onClose, title, children, actions, wide = false, close = true }: { open: boolean; onClose: () => void; title: string; children: ReactNode; actions?: ReactNode; wide?: boolean; /** False when the actions hold their own way out. */ close?: boolean }) {
  const ref = useRef<HTMLDialogElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const opener = useRef<Element | null>(null);
  const closed = useRef(true);
  const id = useId();

  // Esc fires `cancel` at once but `close` a task later, so a reload right after Esc could miss onClose.
  // Finish on whichever comes first, once per opening.
  const finish = () => {
    if (closed.current) return;
    closed.current = true;
    onClose();
    (opener.current as HTMLElement | null)?.focus?.();
  };

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (open && !d.open) {
      opener.current = document.activeElement;
      closed.current = false;
      d.showModal();
      heading.current?.focus();
    } else if (!open && d.open) {
      d.close();
    }
  }, [open]);

  return (
    <dialog
      ref={ref}
      aria-labelledby={id}
      onCancel={finish}
      onClose={finish}
      // A click on the backdrop (the dialog box itself, outside its content) closes it.
      onClick={(e) => e.target === e.currentTarget && ref.current?.close()}
      className={`m-sheet m-0 mt-auto w-full max-w-none overflow-hidden rounded-t-xl bg-ink p-0 text-text shadow-[0_24px_80px_rgb(0_0_0/0.6)] ring-1 ring-white/10 backdrop:bg-black/70 backdrop:backdrop-blur-[3px] min-[821px]:m-auto min-[821px]:rounded-xl ${wide ? "min-[821px]:max-w-[720px]" : "min-[821px]:max-w-[520px]"}`}
    >
      <div className="flex max-h-[min(85svh,760px)] flex-col">
        <div className="overflow-y-auto overscroll-contain px-5 pb-4 pt-5 sm:px-6">
          <h2 id={id} ref={heading} tabIndex={-1} className="mb-2 text-[20px] font-semibold leading-tight tracking-tight text-hi outline-none">
            {title}
          </h2>
          {children}
        </div>
        <div className="flex flex-col-reverse gap-2 border-t border-line px-5 pb-[max(16px,env(safe-area-inset-bottom))] pt-4 sm:px-6 min-[480px]:flex-row min-[480px]:justify-end">
          {close && (
            <button type="button" className="btn" onClick={() => ref.current?.close()}>
              Close
            </button>
          )}
          {actions}
        </div>
      </div>
    </dialog>
  );
}
