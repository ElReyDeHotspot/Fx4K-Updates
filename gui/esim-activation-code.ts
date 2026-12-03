/** Preserve an explicitly empty MatchingID for EID-based carrier downloads. */
export function normalizeActivationCode(input: string): string | null {
  let code = input.trim();
  if (!code || /[^\x21-\x7e]/.test(code)) return null;
  if (code.startsWith("1$")) code = `LPA:${code}`;
  else if (!code.includes("$") && code.includes(".")) code = `LPA:1$${code}$`;
  if (!code.startsWith("LPA:1$") || code.length > 256) return null;
  const parts = code.slice(6).split("$");
  if (parts.length < 2) return null;
  const host = parts[0];
  if (!host || /[^A-Za-z0-9.-]/.test(host) || host.startsWith(".") || host.endsWith(".") || host.includes("..")) return null;
  return code;
}
