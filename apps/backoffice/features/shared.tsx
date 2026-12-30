import { Plane, LoaderCircle } from "lucide-react";
import { useState } from "react";
export type Row = Record<string, any>;
export async function api(path: string, data?: Row) {
  const result = await fetch("/api/" + path, {
    cache: "no-store",
    ...(data
      ? {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(data),
        }
      : {}),
  });
  const body = await result.json();
  if (!result.ok) {
    if (
      result.status === 401 &&
      path !== "me" &&
      !["login", "verify", "change"].includes(path)
    )
      location.reload();
    throw Error(
      typeof body.detail === "string" ? body.detail : "Saisie invalide",
    );
  }
  return body;
}
export function useAction() {
  const [busy, set] = useState(false),
    [error, report] = useState("");
  async function run(task: () => Promise<void>) {
    if (busy) return;
    set(true);
    report("");
    try {
      await task();
    } catch (e) {
      report((e as Error).message);
    } finally {
      set(false);
    }
  }
  return {
    busy,
    run,
    feedback: (
      <>
        {error && <p role="alert">{error}</p>}
        {busy && <LoaderCircle className="animate-spin" />}
      </>
    ),
  };
}
export const logo = (
  <div className="logo">
    <i>
      <Plane size={22} />
    </i>
    mpepo
  </div>
);
export function Field({
  label,
  name,
  options,
  ...props
}: {
  label: string;
  name: string;
  options?: string[];
} & React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <label>
      {label}
      {options ? (
        <select required name={name}>
          {options.map((v) => (
            <option key={v}>{v}</option>
          ))}
        </select>
      ) : (
        <input name={name} required {...props} />
      )}
    </label>
  );
}
export function form(e: React.FormEvent<HTMLFormElement>) {
  e.preventDefault();
  return Object.fromEntries(new FormData(e.currentTarget)) as Record<
    string,
    string
  >;
}
export const date = (s: number) =>
  new Date(s * 1000).toLocaleString("fr-FR", {
    timeZone: "Africa/Kinshasa",
    dateStyle: "short",
    timeStyle: "short",
  });
export function Dialog({
  title,
  close,
  children,
}: {
  title: string;
  close: () => void;
  children: React.ReactNode;
}) {
  return (
    <dialog
      ref={(el) => {
        if (el && !el.open) el.showModal();
      }}
      onCancel={(e) => {
        e.preventDefault();
        close();
      }}
    >
      <div className="row">
        <h2>{title}</h2>
        <button className="ghost" onClick={close} aria-label="Fermer">
          ×
        </button>
      </div>
      {children}
    </dialog>
  );
}
