import { api, Field, form, Row, date } from "./shared";
export default function Aftercare({
  module: m,
  item: r,
  run,
  done,
  busy,
}: {
  module: string;
  item: Row;
  run: (task: () => Promise<void>) => void;
  done: (s: string) => void;
  busy: boolean;
}) {
  const kind = m === "tickets" ? "Réémission" : "Remboursement";
  const ticket = r.case;
  const stages =
    !ticket || ticket.stage === "Refusé"
      ? ["Demande"]
      : ticket.kind !== kind
        ? []
        : ticket.stage === "Demande"
          ? ["Approuvé", "Refusé"]
          : ticket.stage === "Approuvé"
            ? ["Justificatif reçu"]
            : [];
  return (
    <>
      {r.mpepo_fee && (
        <p>
          Fournisseur {r.supplier_total} · Frais Mpepo inclus {r.mpepo_fee} ·
          {r.redemption && <>Crédit fidélité −{r.redemption.credit} USD · </>} Total {r.total} {r.currency}. Frais non encaissés en test.
        </p>
      )}
      {m === "tickets" &&
        r.status === "held" &&
        (r.canIssue ? (
          <form
            onSubmit={(e) => {
              const { brand } = form(e);
              if (
                confirm(
                  "Émettre en préproduction pour " +
                    r.locator +
                    " ? Seul le montant fournisseur sera transmis sur la carte de test.",
                )
              )
                run(async () => {
                  const result = await api("issue", {
                    id: r.id,
                    client: r.client,
                    payment: {
                      brand,
                      currency: r.currency,
                      expected_total: r.total,
                      request_id: crypto.randomUUID(),
                    },
                  });
                  done(
                    result.status === "ticketed_pp"
                      ? "Billet de test émis"
                      : "Contrôle du dossier requis",
                  );
                });
            }}
          >
            <Field
              name="brand"
              label="Carte agréée configurée sur le serveur"
              options={["visa", "mastercard"]}
            />
            <button disabled={busy}>Émettre en sandbox</button>
          </form>
        ) : (
          <p>Émission indisponible pour ce dossier ou ce profil.</p>
        ))}
      {r.status === "ticketed_pp" && (
        <section className="offer">
          <h3>{ticket?.kind || kind} · Suivi externe</h3>
          {ticket?.events.map((v: Row, i: number) => (
            <p key={i}>
              {date(v.at)} · {v.actor} · {v.stage} · {v.reference}
            </p>
          ))}
          {stages.length > 0 && (
            <form
              onSubmit={(e) => {
                const fields = form(e);
                if (
                  confirm(
                    "Enregistrer cette étape interne sans opération bancaire ni changement Travelport ?",
                  )
                )
                  run(async () => {
                    await api("case", {
                      id: r.id,
                      client: r.client,
                      kind,
                      ...fields,
                    });
                    done("Étape enregistrée");
                  });
              }}
            >
              <Field name="stage" label={kind} options={stages} />
              <Field
                name="reference"
                label="Motif ou référence externe, sans données bancaires"
                minLength={3}
                maxLength={90}
              />
              <button disabled={busy}>Enregistrer le suivi</button>
            </form>
          )}
        </section>
      )}
    </>
  );
}
