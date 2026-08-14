import type { ModelThinkingLevel } from "@rakazo/contracts";

export type CatalogEntry = {
  provider: string;
  providerName?: string;
  id: string;
  label: string;
  billing: string;
  thinkingLevels: ModelThinkingLevel[];
  auth?: "api-key" | "oauth" | "both";
  oauthLabel?: string;
  subscription?: boolean;
  signIn?: "device-code";
};

export type ModelCredential = {
  id: string;
  provider: string;
  label: string;
  hasKey: boolean;
  isDefault: boolean;
  defaultModel: string | null;
  defaultThinkingLevel: ModelThinkingLevel | null;
};

export const THINKING_LEVEL_LABELS: Record<ModelThinkingLevel, string> = {
  off: "Off",
  minimal: "Minimal",
  low: "Low",
  medium: "Medium",
  high: "High",
  xhigh: "Extra high",
  max: "Maximum",
};

export function preferredThinkingLevel(
  entry: CatalogEntry | undefined,
  preferred?: ModelThinkingLevel | null,
): ModelThinkingLevel {
  if (preferred && entry?.thinkingLevels.includes(preferred)) return preferred;
  return entry?.thinkingLevels[0] ?? "off";
}

export function providerHint(entry: CatalogEntry) {
  if (entry.signIn === "device-code") {
    if (entry.provider === "openai-codex") return "ChatGPT Plus/Pro";
    if (entry.provider === "github-copilot") return "Copilot";
    if (entry.provider === "xai") return "SuperGrok / key";
    return "Sign in";
  }
  if (entry.auth === "oauth") return "Skip or deploy key";
  return "API key";
}
