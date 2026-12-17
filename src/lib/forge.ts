import { FORGE } from "./projects.ts";

/** Profile picture of a user on OpenRAC's git server. Fetched by the server; null if it cannot be found. */
export async function getForgeAvatar(user: string): Promise<string | null> {
  if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(user)) return null;
  try {
    const res = await fetch(`${FORGE}/api/v1/users/${user}`, { next: { revalidate: 86_400 }, signal: AbortSignal.timeout(8_000) });
    if (!res.ok) return null;
    const { avatar_url } = (await res.json()) as { avatar_url?: string };
    return avatar_url?.startsWith(`${FORGE}/avatars/`) ? avatar_url : null;
  } catch {
    return null;
  }
}
