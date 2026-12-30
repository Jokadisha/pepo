import { useEffect, useState } from "react";
import { Field, api, form, Row, useAction } from "./shared";
export const route = (b: Row) =>
  b.outbound?.length
    ? b.outbound[0].origin + " → " + b.outbound.at(-1).destination
    : "—";
export const price = (r: Row) => (r.total ? r.total + " " + r.currency : "—");
export default function Booking({ done }: { done: (s: string) => void }) {
  const [clients, set] = useState<Row[]>([]),
    [uid, select] = useState(""),
    [offers, show] = useState<Row[]>(),
    [quote, save] = useState<Row>(),
    [adults, count] = useState(1);
  const { busy, run, feedback } = useAction();
  useEffect(() => {
    run(async () =>
      set(
        (await api("list/customers")).filter((c: Row) => c.status === "Actif"),
      ),
    );
  }, []);
  if (quote)
    return (
      <form
        onSubmit={(e) => {
          const { email, prefix, phone, ...names } = form(e);
          const passengers = Array.from({ length: adults }, (_, i) => ({
            given: names["given" + i],
            surname: names["surname" + i],
          }));
          if (
            confirm(
              "Créer ce PNR dans la sandbox Travelport pour " +
                price(quote) +
                " ?",
            )
          )
            run(async () => {
              const b = await api("flights/" + uid + "/hold", {
                quote_id: quote.quote_id,
                email,
                prefix,
                phone,
                passengers,
              });
              done(
                b.locator
                  ? "PNR " + b.locator
                  : "Consultez le statut du dossier avant toute nouvelle demande.",
              );
            });
        }}
      >
        <h2>
          {quote.changed ? "Tarif modifié • " : ""}
          {price(quote)}
          <small>
            {" "}
            · dont {quote.mpepo_fee} {quote.currency} de frais Mpepo (5 %)
          </small>
        </h2>
        <p>Offre valable 3 minutes. Passagers de test uniquement.</p>
        {Array.from({ length: adults }, (_, i) => (
          <div className="pair" key={i}>
            <Field label={"Prénom " + (i + 1)} name={"given" + i} />
            <Field label="Nom" name={"surname" + i} />
          </div>
        ))}
        <Field label="E-mail de contact" type="email" name="email" />
        <div className="pair">
          <Field
            label="Indicatif sans +"
            name="prefix"
            pattern="[1-9][0-9]{0,2}"
          />
          <Field label="Téléphone" name="phone" pattern="[0-9]{6,12}" />
        </div>
        {feedback}
        <button disabled={busy}>Réserver sans paiement</button>
      </form>
    );
  return (
    <>
      <form
        onSubmit={(e) => {
          const { client, adults, inbound, ...q } = form(e);
          run(async () => {
            show(undefined);
            select(client);
            count(+adults);
            show(
              await api("flights/" + client + "/search", {
                ...q,
                adults: +adults,
                inbound: inbound || null,
              }),
            );
          });
        }}
      >
        <Field
          label="Identifiant du client actif"
          name="client"
          options={clients.map((c) => c.id)}
        />
        <div className="pair">
          <Field label="Départ IATA" name="origin" pattern="[A-Z]{3}" />
          <Field label="Arrivée IATA" name="destination" pattern="[A-Z]{3}" />
        </div>
        <div className="pair">
          <Field label="Date aller" type="date" name="departure" />
          <Field
            label="Retour facultatif"
            name="inbound"
            type="date"
            required={false}
          />
        </div>
        <div className="pair">
          <Field
            label="Adultes"
            name="adults"
            type="number"
            min={1}
            max={9}
            defaultValue="1"
          />
          <Field
            label="Cabine"
            name="cabin"
            options={["Economy", "Business"]}
          />
        </div>
        <button disabled={busy || !clients.length}>
          Rechercher chez Travelport
        </button>
      </form>
      {feedback}
      {offers?.length === 0 && <p>Aucune offre.</p>}
      {offers?.map((o, i) => (
        <div className="offer" key={i}>
          <strong>
            {route(o)} · {price(o)}
          </strong>
          <p>
            {[...o.outbound, ...o.inbound]
              .map((s) => s.flight + " " + s.depart)
              .join(" / ")}
          </p>
          <button
            disabled={busy || !o.offer_id}
            onClick={() =>
              run(async () =>
                save(
                  await api("flights/" + uid + "/price", {
                    offer_id: o.offer_id,
                  }),
                ),
              )
            }
          >
            Vérifier le tarif
          </button>
        </div>
      ))}
    </>
  );
}
