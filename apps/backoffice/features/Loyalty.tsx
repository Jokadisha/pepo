import { useState, useEffect } from "react";
import { api, Row, form, Field, date } from "./shared";

export function LoyaltyReport({ data }: { data: Row[] }) {
  const [v, set] = useState<Row>();
  useEffect(() => {
    let active = true;
    api("loyalty")
      .then((x) => {
        if (active) set(x);
      })
      .catch(() => {
        if (active) set({ error: true });
      });
    return () => {
      active = false;
    };
  }, [data]);
  if (!v) return <p>Chargement de la fidélité…</p>;
  if (v.error) return <p role="alert">Indicateurs de fidélité indisponibles</p>;
  return (
    <article className="panel mb-5">
      <small>FIDÉLITÉ · USD · {v.current.month}</small>
      <h2>{v.rate} points par dollar de marge nette</h2>
      <div className="metrics">
        <article>
          Marge admissible<strong>{v.current.margin} $</strong>
        </article>
        <article>
          Points attribués, bonus inclus<strong>{v.current.cost} $</strong>
        </article>
        <article>
          Coût mensuel · cible 12 à 15 %
          <strong>
            {v.current.ratio === null ? "—" : v.current.ratio + " %"}
          </strong>
        </article>
        <article>
          {v.outstanding} points disponibles<strong>{v.credit} $</strong>
        </article>
      </div>
      <p>
        Mois clos {v.previous.month} ·{" "}
        {v.previous.ratio === null
          ? "Marge nulle, ratio indisponible"
          : v.previous.ratio + " %"}
        . Taux réduit à 8 si le coût dépasse 15 %.
      </p>
      {v.current.over && (
        <p role="alert">
          Coût supérieur à 15 %. Si ce dépassement persiste à la clôture, le
          taux passera à 8 le mois suivant.
        </p>
      )}
      <p>
        Provision indicative à valider avec l’expert-comptable ·{" "}
        {v.estimates
          .map((s: string, i: number) => 60 + i * 10 + " % = " + s + " $")
          .join(" · ")}
      </p>
    </article>
  );
}
export function LoyaltyForm({
  item,
  busy,
  run,
  done,
}: {
  item: Row;
  busy: boolean;
  run: (t: () => Promise<void>) => void;
  done: (s: string) => void;
}) {
  const [promo, toggle] = useState(false);
  if (
    item.status !== "ticketed_pp" ||
    item.currency !== "USD" ||
    !item.mpepo_fee
  )
    return null;
  const r = item.reward;
  if (r)
    return (
      <p>
        Fidélité · {r.points} points · {r.tier} · {(r.net / 100).toFixed(2)} USD
        nets · {date(r.at)} · {r.actor}
      </p>
    );
  return (
    <form
      className="offer"
      onSubmit={(e) => {
        const d = form(e);
        if (
          confirm(
            "Valider définitivement la marge nette et attribuer les points une seule fois ?",
          )
        )
          run(async () => {
            const result = await api("loyalty", {
              id: item.id,
              client: item.client,
              discounted: promo,
              low: d.low === "on",
              net: promo ? "0" : d.net,
            });
            done(result.points + " points attribués · " + result.tier);
          });
      }}
    >
      <h3>Fidélité · Validation de la marge</h3>
      <p>
        Déduisez frais de dossier, taxes, assurances, crédits et coûts directs.
        Plafond de 1 000 points par réservation.
      </p>
      <label className="flex">
        <input
          type="checkbox"
          style={{ width: "auto" }}
          checked={promo}
          onChange={(e) => toggle(e.target.checked)}
        />
        Promotion déjà remisée · aucun point
      </label>
      {!promo && (
        <>
          <Field
            name="net"
            label="Marge nette éligible en USD"
            min="0"
            max={item.mpepo_fee}
            step=".01"
            type="number"
          />
          <label className="flex">
            <input name="low" type="checkbox" style={{ width: "auto" }} />
            Hors saison · points doublés
          </label>
        </>
      )}
      <button disabled={busy}>Valider la marge</button>
    </form>
  );
}
