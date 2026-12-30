import { LoyaltyReport, LoyaltyForm } from "./Loyalty";
import Aftercare from "./Aftercare";
import { useState } from "react";
import { api, form, Field, date, Row, Dialog, useAction } from "./shared";
import Booking, { price, route } from "./Booking";
import { Search, Plus } from "lucide-react";

const configs: Record<
  string,
  [string[], (r: Row) => string[], string?, string[]?]
> = {
  bookings: [
    ["Dossier", "Trajet", "Tarif", "Statut"],
    (b) => [b.locator || b.id, route(b), price(b), status(b.status)],
    "Réserver",
  ],
  tickets: [
    ["PNR", "Billets", "État fournisseur", "Contrôle"],
    (b) => [
      b.locator,
      b.tickets.join(", ") || "Aucun billet",
      status(b.status),
      b.review?.status || "À contrôler",
    ],
    "",
    ["À contrôler", "Examiné"],
  ],
  customers: [
    [
      "Identifiant client",
      "Niveau",
      "Marge sur 12 mois",
      "Points",
      "Crédit USD",
      "Expiration",
      "Compte",
    ],
    (r) => [
      r.id,
      r.tier,
      r.margin + " $",
      String(r.points),
      r.credit,
      r.expires ? new Date(r.expires).toLocaleDateString("fr-FR") : "—",
      r.status,
    ],
    "Trouver par e-mail",
  ],
  finance: [
    [
      "PNR",
      "Base",
      "Frais prévus",
      "Frais à l’émission PP",
      "Crédit points",
      "Net client",
      "Points attribués",
      "État fournisseur",
      "Rapprochement",
    ],
    (r) => [
      r.locator,
      r.supplier_total || "—",
      r.mpepo_fee || "—",
      r.status === "ticketed_pp" ? r.mpepo_fee || "—" : "—",
      r.redemption?.credit || "—",
      price(r),
      String(r.reward?.points ?? "—"),
      status(r.status),
      r.review?.status || "À rapprocher",
    ],
    "",
    ["À rapprocher", "Écart constaté", "Rapproché"],
  ],
  pricing: [
    ["Simulation", "Base", "Taux global", "Frais inclus", "Total", "Statut"],
    (r) => [
      r.title,
      r.base,
      r.percent + " %",
      r.fee,
      r.final + " " + r.currency,
      r.status,
    ],
    "Simuler un tarif",
    ["Brouillon", "Validé", "Archivé"],
  ],
  staff: [
    ["Compte", "Rôle", "Accès"],
    (r) => [r.email, r.role, r.status],
    "Inviter",
  ],
  support: [
    ["Objet", "Priorité", "Responsable", "Mis à jour", "État"],
    (r) => [r.title, r.category, r.actor, date(r.at), r.status],
    "Nouveau ticket",
    ["Ouvert", "En traitement", "Résolu"],
  ],
  marketing: [
    ["Campagne", "Catégorie", "Responsable", "Statut"],
    (r) => [r.title, r.category, r.actor, r.status],
    "Nouvelle campagne",
    ["Brouillon", "Publié", "Archivé"],
  ],
  settings: [
    ["Date à Kinshasa", "Personnel", "Événement", "Référence"],
    (r) => [date(r.at), r.actor, r.action, r.target || "—"],
  ],
};
export function status(s: string) {
  return (
    (
      {
        held: "Réservé",
        manual_review: "À vérifier",
        cancelled: "Annulé",
        ticketed_pp: "Émis en test",
        price_changed: "Prix modifié",
        commit_pending: "En cours",
        cancel_pending: "Annulation en cours",
      } as Record<string, string>
    )[s] || s
  );
}
export default function Records({
  module: m,
  data,
  reload,
}: {
  module: string;
  data: any;
  reload: () => void;
}) {
  const [q, filter] = useState(""),
    [page, go] = useState(0),
    [row, open] = useState<Row>(),
    [message, say] = useState("");
  const [headers, cells, create, states] = configs[m],
    { busy, run, feedback } = useAction();
  const rows: Row[] = (data.audit || data).filter((r: Row) =>
    [...cells(r), r.client, r.id]
      .join(" ")
      .toLowerCase()
      .includes(q.toLowerCase()),
  );
  function done(msg = "Enregistré") {
    open(undefined);
    say(msg);
    reload();
  }
  const add = row?.adding;
  const linked = ["finance", "tickets"].includes(m);
  return (
    <>
      {m === "finance" && <LoyaltyReport data={data} />}
      {m === "settings" && (
        <button
          className="mb-4"
          disabled={busy}
          onClick={() => {
            if (confirm("Modifier les réservations du personnel uniquement ?"))
              run(async () => {
                await api("settings", {
                  id: data.sales ? "disabled" : "enabled",
                });
                done();
              });
          }}
        >
          {data.sales ? "Suspendre" : "Autoriser"} les réservations du personnel
        </button>
      )}
      {m === "settings" && feedback}
      {data.services && (
        <div className="metrics">
          {Object.entries(data.services).map(([k, v]) => (
            <article key={k}>
              {k}
              <h3>{String(v)}</h3>
            </article>
          ))}
        </div>
      )}
      <article className="sheet">
        <div className="row tools">
          <div className="search">
            <Search size={17} />
            <input
              value={q}
              placeholder="Rechercher…"
              onChange={(e) => {
                filter(e.target.value);
                go(0);
              }}
            />
          </div>
          {m === "finance" && (
            <button
              className="ghost"
              disabled={!rows.length}
              onClick={() => {
                const csv = [headers, ...rows.map(cells)]
                  .map((line) =>
                    line
                      .map(
                        (value) =>
                          '"' +
                          String(value)
                            .replace(/^[=+@-]/, "'" + String(value)[0])
                            .replaceAll('"', '""') +
                          '"',
                      )
                      .join(";"),
                  )
                  .join("\r\n");
                const a = document.createElement("a");
                a.href = URL.createObjectURL(
                  new Blob(["\uFEFF", csv], { type: "text/csv;charset=utf-8" }),
                );
                a.download = "mpepo-rapprochement-pp.csv";
                a.click();
                setTimeout(() => URL.revokeObjectURL(a.href), 1000);
              }}
            >
              Exporter CSV
            </button>
          )}
          {create && (
            <button
              onClick={() => {
                say("");
                open({ adding: true });
              }}
            >
              <Plus size={17} />
              {create}
            </button>
          )}
        </div>
        {message && <p role="status">{message}</p>}
        <div className="scroll">
          <table>
            <thead>
              <tr>
                {headers.map((h) => (
                  <th key={h}>{h}</th>
                ))}
                {m !== "settings" && <th />}
              </tr>
            </thead>
            <tbody>
              {rows.slice(page * 10, page * 10 + 10).map((r, i) => (
                <tr key={r.id || i}>
                  {cells(r).map((v, j) => (
                    <td key={j}>
                      {j === headers.length - 1 && m !== "settings" ? (
                        <span className="tag">{v}</span>
                      ) : (
                        v
                      )}
                    </td>
                  ))}
                  {m !== "settings" && (
                    <td>
                      <button
                        className="ghost"
                        onClick={() => {
                          say("");
                          open(r);
                        }}
                      >
                        Ouvrir ›
                      </button>
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {!rows.length && (
          <p className="empty">
            {q
              ? "Aucun résultat pour cette recherche."
              : "Aucun enregistrement disponible."}
          </p>
        )}
        <div className="row foot">
          {rows.length} résultat(s)
          <div className="row">
            <button
              className="ghost"
              disabled={!page}
              onClick={() => go(page - 1)}
            >
              Précédent
            </button>
            <button
              className="ghost"
              disabled={(page + 1) * 10 >= rows.length}
              onClick={() => go(page + 1)}
            >
              Suivant
            </button>
          </div>
        </div>
      </article>
      {row && (
        <Dialog
          title={row.temporary ? "Accès temporaire" : add ? create! : "Détails"}
          close={() => {
            if (!busy) {
              open(undefined);
              if (row.temporary) reload();
            }
          }}
        >
          {row.temporary ? (
            <>
              <p>
                À transmettre une seule fois par canal sécurisé. Valable 24
                heures.
              </p>
              <code>{row.temporary}</code>
            </>
          ) : add && m === "bookings" ? (
            <Booking done={done} />
          ) : (
            <>
              {!add && (
                <>
                  {headers.map((h, i) => (
                    <p key={h}>
                      <b>{h}</b> · {cells(row)[i]}
                    </p>
                  ))}
                  {linked && (
                    <Aftercare
                      module={m}
                      item={row}
                      busy={busy}
                      done={done}
                      run={run}
                    />
                  )}
                  {m === "finance" && (
                    <LoyaltyForm item={row} busy={busy} run={run} done={done} />
                  )}
                  <p>{row.note}</p>
                  {m === "marketing" &&
                    row.status === "Publié" &&
                    (row.push ? (
                      <p>Notification · {row.push}</p>
                    ) : (
                      <button
                        disabled={busy}
                        onClick={() => {
                          if (
                            confirm(
                              "Notifier tous les appareils abonnés aux actualités de préproduction ?",
                            )
                          )
                            run(async () => {
                              await api("push/" + row.id, {});
                              done("Notification acceptée par Firebase");
                            });
                        }}
                      >
                        Envoyer une notification publique
                      </button>
                    ))}
                  <p>{row.review?.comment || row.comment}</p>
                  {m === "bookings" && (
                    <>
                      <p>Client · {row.client}</p>
                      {[...(row.outbound || []), ...(row.inbound || [])].map(
                        (s, i) => (
                          <p key={i}>
                            {s.flight} · {s.origin} → {s.destination} ·{" "}
                            {s.depart}
                          </p>
                        ),
                      )}
                      {row.events?.map((s: Row, i: number) => (
                        <p key={i}>
                          {status(s.status)} · {s.at}
                        </p>
                      ))}
                      {row.status === "held" && (
                        <div className="row">
                          {["confirm", "cancel"].map((a) => (
                            <button
                              key={a}
                              disabled={busy}
                              className={a === "cancel" ? "danger" : ""}
                              onClick={() => {
                                if (
                                  a === "cancel" &&
                                  !confirm(
                                    "Annuler le PNR " +
                                      row.locator +
                                      " chez Travelport PP ?",
                                  )
                                )
                                  return;
                                run(async () => {
                                  const r = await api(
                                    "flights/" +
                                      row.client +
                                      "/" +
                                      row.id +
                                      "/" +
                                      a,
                                    {},
                                  );
                                  done(status(r.status));
                                });
                              }}
                            >
                              {a === "cancel"
                                ? "Annuler le PNR"
                                : "Vérifier chez Travelport"}
                            </button>
                          ))}
                        </div>
                      )}
                    </>
                  )}
                  {["customers", "staff"].includes(m) && (
                    <button
                      disabled={busy}
                      onClick={() => {
                        if (confirm("Confirmer la modification de l’accès ?"))
                          run(async () => {
                            await api("toggle/" + m, { id: row.id });
                            done();
                          });
                      }}
                    >
                      {row.status === "Suspendu" ? "Réactiver" : "Suspendre"}
                    </button>
                  )}
                </>
              )}
              {(add || states) && (
                <form
                  onSubmit={(e) => {
                    const fields = form(e);
                    run(async () => {
                      if (!add) {
                        if (
                          m === "marketing" &&
                          fields.status === "Publié" &&
                          !confirm(
                            "Publier cette campagne sur l’accueil mobile PP ?",
                          )
                        )
                          return;
                        await api("review/" + m, { id: row.id, ...fields });
                        done();
                        return;
                      }
                      if (m === "staff") {
                        open(await api("invite", fields));
                        return;
                      }
                      if (m === "customers") {
                        const r = await api("lookup", fields);
                        filter(r.id);
                        go(0);
                        open(undefined);
                        return;
                      }
                      await api(m === "pricing" ? m : "notes/" + m, fields);
                      filter("");
                      go(0);
                      done();
                    });
                  }}
                >
                  {add ? (
                    <>
                      {["customers", "staff"].includes(m) ? (
                        <Field label="E-mail" name="email" type="email" />
                      ) : (
                        <Field label="Titre" name="title" maxLength={100} />
                      )}
                      {m === "staff" && (
                        <Field
                          name="role"
                          label="Rôle"
                          options={[
                            "Assistance",
                            "Finance",
                            "Marketing",
                            "Opérations",
                            "Direction",
                          ]}
                        />
                      )}
                      {m === "pricing" && (
                        <>
                          <Field
                            label="Devise ISO"
                            name="currency"
                            pattern="[A-Z]{3}"
                          />
                          <Field
                            name="base"
                            label="Total fournisseur, taxes incluses"
                            type="number"
                            step="0.0001"
                            min="0.0001"
                          />
                          <p>
                            Marge et frais réunis · 5 % du tarif fournisseur,
                            sans supplément fixe.
                          </p>
                        </>
                      )}
                      {["support", "marketing"].includes(m) && (
                        <>
                          <Field
                            name="category"
                            label="Catégorie"
                            options={
                              m === "support"
                                ? ["Normale", "Haute", "Urgente"]
                                : ["Promotion", "Découverte", "Fidélité"]
                            }
                          />
                          <label>
                            Description
                            <textarea name="note" required maxLength={800} />
                          </label>
                        </>
                      )}
                    </>
                  ) : (
                    <>
                      <Field
                        label="Statut interne"
                        name="status"
                        options={states}
                      />
                      <Field
                        label="Commentaire ou référence interne"
                        name="note"
                        required={linked}
                        maxLength={500}
                      />
                    </>
                  )}
                  <button disabled={busy}>
                    {m === "customers" ? "Rechercher" : "Valider"}
                  </button>
                </form>
              )}
              {feedback}
            </>
          )}
        </Dialog>
      )}
    </>
  );
}
