import { DISC_LABEL, IMPACT_LABEL, TRUST_LABEL, TYPE_LABEL, type Works } from "@/lib/mods/logic";
import type { Impact, ModType, Trust } from "@/lib/mods/types";

// min-w-0 and a truncating label: in a one-line row (a mod card) a long badge shortens with "…" instead of spilling out.
const pill = "inline-flex min-w-0 max-w-full items-center gap-1.5 whitespace-nowrap rounded px-2 py-0.5 font-orbitron text-[10px] font-bold uppercase tracking-[.15em] leading-[1.4]";

/** Script and data mods are calm; native code gets the warning colour, since it runs on the player's computer. */
const TYPE_STYLE: Record<ModType, string> = {
  script: "bg-amber/10 text-amber",
  native: "bg-amber/20 text-gold",
  data: "bg-ink-deep text-soft",
  pack: "bg-discord/15 text-discord",
};

export function TypeBadge({ type }: { type: ModType }) {
  return (
    <span className={`${pill} flex-none ${TYPE_STYLE[type]}`} title={type === "native" ? "Runs native code on your computer" : type === "script" ? "Runs scripts in the game's sandbox" : undefined}>
      {type === "native" && <span aria-hidden>⚠</span>}
      <span className="truncate">{TYPE_LABEL[type]}</span>
    </span>
  );
}

export function ImpactBadges({ impact, max = 3 }: { impact: Impact[]; max?: number }) {
  return (
    <>
      {impact.slice(0, max).map((i) => (
        <span key={i} className={`${pill} ${i === "touches-saves" ? "bg-amber/10 text-amber" : "bg-ink-deep text-soft"}`}>
          <span className="truncate">{IMPACT_LABEL[i]}</span>
        </span>
      ))}
    </>
  );
}

/** A plain statement, not a warning: the calm colours, stated by the author and not checked by anyone. */
export function AiBadge() {
  return (
    <span className={`${pill} flex-none bg-ink-deep text-soft`} title="The author says AI tools helped make this mod">
      <span className="truncate">AI-assisted</span>
    </span>
  );
}

/** "Dev build only" pulses like the progress cards' research badge: it is a state, not a kind. */
export function WorksBadge({ works }: { works: Works }) {
  if (works === "release") return null;
  return (
    <span className={`${pill} ${works === "dev" ? "bg-amber/10 text-amber" : "bg-ink-deep text-dim"}`} title={works === "dev" ? "Needs the dev build of the launcher" : "Needs a newer launcher than any released"}>
      <i aria-hidden className="size-1.5 animate-pulse rounded-full bg-current" />
      <span className="truncate">{works === "dev" ? "Dev build only" : "Needs a newer launcher"}</span>
    </span>
  );
}

export function DiscBadges({ games }: { games: Record<string, string[]> }) {
  return (
    <>
      {Object.values(games)
        .flat()
        .filter((d, i, all) => all.indexOf(d) === i)
        .map((d) => (
          <span key={d} className={`${pill} bg-ink-deep text-soft`}>
            {DISC_LABEL[d] ?? d}
          </span>
        ))}
    </>
  );
}

const ICON_PATH: Record<Trust, string> = {
  openrac: "M8 1.5L14.5 8 8 14.5 1.5 8z",
  verified: "M3 8.5l3.2 3.2L13 4.8",
  trusted: "M8 1.5l1.9 4 4.4.6-3.2 3 .8 4.4L8 11.3 4.1 13.5l.8-4.4-3.2-3 4.4-.6z",
  unchecked: "M8 3.5v5.5M8 11.6v.9",
};

/** The label's icon as a drawn shape, so it sits on the text's middle line whatever the font does. */
function TrustIcon({ trust }: { trust: Trust }) {
  const line = trust === "verified" || trust === "unchecked";
  return (
    <svg aria-hidden viewBox="0 0 16 16" className="size-3.5 flex-none text-amber" fill={line ? "none" : "currentColor"} stroke={line ? "currentColor" : "none"} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <path d={ICON_PATH[trust]} />
    </svg>
  );
}

/**
 * How much OpenRAC checked the mod: an amber icon and plain words, its meaning in the tooltip. Not checked
 * is the one label in amber, on a faint amber fill (the only one with padding), so it stands out in a list.
 * `edge`: the badge starts a line, so even Not checked's icon lines up with the text above.
 * `boxed`: a small framed tag of its own, for a line that explains the label beside or under it.
 */
export function TrustBadge({ trust, big = false, edge = false, boxed = false }: { trust?: Trust; big?: boolean; edge?: boolean; boxed?: boolean }) {
  if (!trust) return null;
  const t = TRUST_LABEL[trust];
  const risk = trust === "unchecked";
  return (
    <span
      title={t.hint}
      className={`inline-flex flex-none items-center gap-1.5 whitespace-nowrap rounded py-0.5 font-medium leading-[1.4] ${big ? "text-[14px]" : "text-[13px]"} ${
        boxed
          ? `rounded-md pl-1.5 pr-2 ring-1 ring-inset ${risk ? "bg-amber/15 font-semibold text-amber ring-amber/30" : "bg-white/[0.04] text-hi ring-white/10"}`
          : risk
            ? `bg-amber/15 pl-1 pr-1.5 font-semibold text-amber ${edge ? "-ml-1" : ""}`
            : "text-soft"
      }`}
    >
      <TrustIcon trust={trust} />
      {t.text}
    </span>
  );
}
