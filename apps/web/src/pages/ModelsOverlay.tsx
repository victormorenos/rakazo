import type { ModelThinkingLevel } from "@rakazo/contracts";
import { useEffect, useMemo, useState } from "react";
import { rpc } from "../lib/rpc";
import {
  type CatalogEntry,
  type ModelCredential,
  preferredThinkingLevel,
  providerHint,
  THINKING_LEVEL_LABELS,
} from "./model-config";

export function ModelsOverlay({ onClose }: { onClose: () => void }) {
  const [catalog, setCatalog] = useState<CatalogEntry[]>([]);
  const [credentials, setCredentials] = useState<ModelCredential[]>([]);
  const [provider, setProvider] = useState("openrouter");
  const [modelId, setModelId] = useState("");
  const [thinkingLevel, setThinkingLevel] = useState<ModelThinkingLevel>("off");
  const [query, setQuery] = useState("");
  const [apiKey, setApiKey] = useState("");
  const [oauth, setOauth] = useState<{
    loginId: string;
    verificationUri: string;
    userCode: string;
  } | null>(null);
  const [oauthPending, setOauthPending] = useState(false);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function refresh() {
    const [models, rows, me] = await Promise.all([
      rpc.models.list(),
      rpc.models.credentials(),
      rpc.me(),
    ]);
    setCatalog(models);
    setCredentials(rows);
    const current =
      rows.find((row) => row.isDefault) ??
      (me.defaultProvider
        ? {
            provider: me.defaultProvider,
            defaultModel: me.defaultModel,
            defaultThinkingLevel: null,
          }
        : undefined);
    const preferredProvider = current?.provider ?? models[0]?.provider ?? "openrouter";
    const providerModels = models.filter((entry) => entry.provider === preferredProvider);
    setProvider(preferredProvider);
    const preferredModelId =
      current?.defaultModel && providerModels.some((entry) => entry.id === current.defaultModel)
        ? current.defaultModel
        : providerModels[0]?.id;
    const preferredModel = providerModels.find((entry) => entry.id === preferredModelId);
    setModelId(preferredModelId ?? "");
    setThinkingLevel(preferredThinkingLevel(preferredModel, current?.defaultThinkingLevel));
  }

  useEffect(() => {
    void refresh()
      .catch((err: unknown) =>
        setError(err instanceof Error ? err.message : "Could not load models"),
      )
      .finally(() => setLoading(false));
  }, []);

  const providers = useMemo(() => {
    const seen = new Map<string, CatalogEntry>();
    for (const entry of catalog) if (!seen.has(entry.provider)) seen.set(entry.provider, entry);
    return [...seen.values()];
  }, [catalog]);

  const filteredProviders = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return providers;
    return providers.filter((entry) =>
      catalog.some(
        (model) =>
          model.provider === entry.provider &&
          `${model.provider} ${model.providerName ?? ""} ${model.label} ${model.id} ${model.billing}`
            .toLowerCase()
            .includes(q),
      ),
    );
  }, [catalog, providers, query]);

  const modelsForProvider = useMemo(
    () => catalog.filter((entry) => entry.provider === provider),
    [catalog, provider],
  );
  const selected = modelsForProvider.find((entry) => entry.id === modelId) ?? modelsForProvider[0];
  const acceptsKey = selected?.auth !== "oauth";
  const connected = credentials.filter((row) => row.provider === provider);

  function selectProvider(next: string) {
    setProvider(next);
    const row = credentials.find((entry) => entry.provider === next);
    const first = catalog.find((entry) => entry.provider === next);
    const nextModelId = row?.defaultModel ?? first?.id ?? "";
    const nextModel = catalog.find((entry) => entry.provider === next && entry.id === nextModelId);
    setModelId(nextModelId);
    setThinkingLevel(preferredThinkingLevel(nextModel, row?.defaultThinkingLevel));
    setApiKey("");
    setOauth(null);
    setError(null);
  }

  async function setDefault() {
    if (!selected) return;
    setSaving(true);
    setError(null);
    try {
      await rpc.models.setDefault({
        provider: selected.provider,
        modelId: selected.id,
        thinkingLevel,
      });
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not set the default model");
    } finally {
      setSaving(false);
    }
  }

  async function connectApiKey() {
    if (!selected || !apiKey.trim()) return;
    setSaving(true);
    setError(null);
    try {
      await rpc.models.connect({
        provider: selected.provider,
        apiKey: apiKey.trim(),
        modelId: selected.id,
        label: selected.providerName ?? selected.provider,
      });
      setApiKey("");
      await refresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not connect this API key");
    } finally {
      setSaving(false);
    }
  }

  async function startOAuth() {
    if (!selected?.signIn) return;
    setOauthPending(true);
    setError(null);
    try {
      const started = await rpc.models.beginOAuth({
        provider: selected.provider,
        modelId: selected.id,
        label: selected.oauthLabel ?? selected.providerName ?? selected.provider,
      });
      setOauth(started);
      window.open(started.verificationUri, "_blank", "noopener,noreferrer");
      for (let i = 0; i < 180; i += 1) {
        const result = await rpc.models.completeOAuth({
          loginId: started.loginId,
        });
        if (result.status === "connected") {
          await rpc.models.setDefault({
            provider: selected.provider,
            modelId: selected.id,
            thinkingLevel,
          });
          setOauth(null);
          await refresh();
          return;
        }
        if (result.status === "error") throw new Error(result.error);
        await new Promise((resolve) => setTimeout(resolve, 5000));
      }
      throw new Error("Sign-in timed out. Try again.");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not complete sign-in");
      setOauth(null);
    } finally {
      setOauthPending(false);
    }
  }

  return (
    <div className="absolute inset-0 z-40 flex items-center justify-center bg-[rgba(4,4,5,.94)] px-6 py-8">
      <div className="rk-scroll max-h-full w-[min(720px,100%)] overflow-y-auto rounded-[22px] border border-[#29292E] bg-[#121214] p-6 shadow-[0_24px_80px_rgba(0,0,0,.6)]">
        <div className="flex items-start justify-between gap-6">
          <div>
            <h1 className="text-[25px] font-medium text-[#F1F1F2]">Models</h1>
            <p className="mt-1.5 text-[14px] leading-[1.45] text-[#85858A]">
              Choose the provider and model used by your bots. Credentials are stored encrypted;
              their secret values are never shown here.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="text-[18px] text-[#85858A] hover:text-[#ECECEE]"
          >
            ✕
          </button>
        </div>

        {loading ? <p className="mt-8 text-sm text-[#85858A]">Loading models…</p> : null}
        {!loading ? (
          <>
            <div className="mt-6 rounded-[15px] border border-[#26262A] bg-[#0D0D0E] p-4">
              <div className="flex items-center justify-between gap-3">
                <div className="text-[14px] text-[#85858A]">Connected credentials</div>
                <div className="text-[12.5px] text-[#6C6C70]">{credentials.length} saved</div>
              </div>
              <div className="mt-3 space-y-1.5">
                {credentials.length ? (
                  credentials.map((row) => (
                    <div key={row.id} className="flex items-center gap-3 rounded-[10px] px-2 py-2">
                      <span className="h-2 w-2 rounded-full bg-[#4ECB71]" />
                      <span className="min-w-0 flex-1 truncate text-[14px] text-[#ECECEE]">
                        {row.label}
                      </span>
                      <span className="text-[12.5px] text-[#85858A]">
                        {row.defaultModel ?? row.provider}
                      </span>
                      {row.defaultThinkingLevel ? (
                        <span className="text-[12px] text-[#85858A]">
                          {THINKING_LEVEL_LABELS[row.defaultThinkingLevel]}
                        </span>
                      ) : null}
                      {row.isDefault ? (
                        <span className="rounded-full bg-[rgba(78,203,113,.12)] px-2 py-0.5 text-[11.5px] text-[#4ECB71]">
                          Default
                        </span>
                      ) : null}
                    </div>
                  ))
                ) : (
                  <p className="px-2 py-1 text-[13.5px] text-[#6C6C70]">
                    No provider connected yet.
                  </p>
                )}
              </div>
            </div>

            <input
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              placeholder="Search providers and models"
              className="mt-5 w-full rounded-[11px] border border-[#26262A] bg-transparent px-3.5 py-3 text-[14.5px] text-[#ECECEE] outline-none"
            />
            <div className="mt-3 max-h-44 overflow-y-auto rounded-[11px] border border-[#26262A]">
              {filteredProviders.map((entry) => (
                <button
                  key={entry.provider}
                  type="button"
                  onClick={() => selectProvider(entry.provider)}
                  className={`flex w-full items-center justify-between border-b border-[#202023] px-3.5 py-2.5 text-left last:border-0 ${
                    entry.provider === provider ? "bg-[#1A1A1D]" : "hover:bg-[#161618]"
                  }`}
                >
                  <span className="text-[14.5px] text-[#ECECEE]">
                    {entry.providerName ?? entry.provider}
                  </span>
                  <span className="text-[12px] text-[#85858A]">{providerHint(entry)}</span>
                </button>
              ))}
            </div>

            <label className="mt-4 block text-[14px] text-[#85858A]">
              Model
              <select
                value={selected?.id ?? modelId}
                onChange={(event) => {
                  const next = modelsForProvider.find((entry) => entry.id === event.target.value);
                  setModelId(event.target.value);
                  setThinkingLevel((current) => preferredThinkingLevel(next, current));
                }}
                className="mt-2 w-full rounded-[11px] border border-[#26262A] bg-[#121214] px-3.5 py-3 text-[14.5px] text-[#ECECEE] outline-none"
              >
                {modelsForProvider.map((entry) => (
                  <option key={`${entry.provider}:${entry.id}`} value={entry.id}>
                    {entry.label}
                  </option>
                ))}
              </select>
            </label>
            <p className="mt-2 text-[13px] leading-[1.4] text-[#85858A]">{selected?.billing}</p>

            <label className="mt-4 block text-[14px] text-[#85858A]">
              Reasoning effort
              <select
                value={thinkingLevel}
                onChange={(event) => setThinkingLevel(event.target.value as ModelThinkingLevel)}
                disabled={!selected?.thinkingLevels.length}
                className="mt-2 w-full rounded-[11px] border border-[#26262A] bg-[#121214] px-3.5 py-3 text-[14.5px] text-[#ECECEE] outline-none disabled:opacity-50"
              >
                {(selected?.thinkingLevels ?? ["off"]).map((level) => (
                  <option key={level} value={level}>
                    {THINKING_LEVEL_LABELS[level]}
                  </option>
                ))}
              </select>
            </label>
            <p className="mt-2 text-[13px] leading-[1.4] text-[#85858A]">
              Higher effort can improve difficult tasks but may use more tokens and take longer.
            </p>

            {connected.length ? (
              <div className="mt-4 rounded-[11px] border border-[#26262A] px-3.5 py-3 text-[13.5px] text-[#C9C9CE]">
                This provider is connected. Changing the model below updates the default for new
                runs.
              </div>
            ) : null}

            {selected?.signIn ? (
              <div className="mt-4">
                {oauth ? (
                  <div className="rounded-[11px] border border-[#26262A] px-3.5 py-3">
                    <p className="text-[13.5px] text-[#85858A]">
                      Enter the code at{" "}
                      <a
                        href={oauth.verificationUri}
                        target="_blank"
                        rel="noreferrer"
                        className="text-[#ECECEE] underline"
                      >
                        {oauth.verificationUri.replace(/^https:\/\//, "")}
                      </a>
                    </p>
                    <p className="mt-2 font-mono text-[21px] tracking-[0.18em] text-[#F1F1F2]">
                      {oauth.userCode}
                    </p>
                    <p className="mt-2 text-[13px] text-[#85858A]">Waiting for sign-in…</p>
                  </div>
                ) : (
                  <button
                    type="button"
                    disabled={oauthPending}
                    onClick={() => void startOAuth()}
                    className="rounded-[11px] bg-[#F1F1EF] px-4 py-2.5 text-[14px] text-[#17171A] disabled:opacity-40"
                  >
                    {oauthPending ? "Starting…" : (selected.oauthLabel ?? "Sign in")}
                  </button>
                )}
              </div>
            ) : null}

            {acceptsKey ? (
              <label className="mt-4 block text-[14px] text-[#85858A]">
                {selected?.signIn ? "Or connect an API key" : "API key"}
                <input
                  value={apiKey}
                  onChange={(event) => setApiKey(event.target.value)}
                  type="password"
                  placeholder="Paste a key to connect this provider"
                  className="mt-2 w-full rounded-[11px] border border-[#26262A] bg-transparent px-3.5 py-3 text-[14.5px] text-[#ECECEE] outline-none"
                />
              </label>
            ) : null}

            {error ? <p className="mt-3 text-[13.5px] text-[#E65707]">{error}</p> : null}
            <div className="mt-6 flex flex-wrap items-center gap-3">
              {acceptsKey && apiKey.trim() ? (
                <button
                  type="button"
                  disabled={saving || oauthPending || apiKey.trim().length < 8}
                  onClick={() => void connectApiKey()}
                  className="rounded-[11px] bg-[#F1F1EF] px-4 py-2.5 text-[14px] text-[#17171A] disabled:opacity-40"
                >
                  {saving ? "Connecting…" : "Connect key"}
                </button>
              ) : null}
              <button
                type="button"
                disabled={saving || oauthPending || !selected}
                onClick={() => void setDefault()}
                className="rounded-[11px] border border-[#35353A] px-4 py-2.5 text-[14px] text-[#ECECEE] disabled:opacity-40"
              >
                {saving ? "Saving…" : "Use this model"}
              </button>
            </div>
          </>
        ) : null}
      </div>
    </div>
  );
}
