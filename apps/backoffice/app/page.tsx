"use client";
import { useEffect, useState } from "react";
import {
  LayoutGrid,
  PlaneTakeoff,
  Ticket,
  Users,
  Wallet,
  Percent,
  ShieldCheck,
  Headphones,
  Megaphone,
  Settings,
  LogOut,
  RefreshCw,
  Menu,
  ArrowUpRight,
} from "lucide-react";
import { api, logo, Row } from "../features/shared";
import Login from "../features/Login";
import Records, { status } from "../features/Records";
const nav: Record<string, [string, typeof Menu, string]> = {
  dashboard: [
    "Vue d’ensemble",
    LayoutGrid,
    "Activité enregistrée dans Mpepo · Toutes périodes",
  ],
  bookings: [
    "Réservations",
    PlaneTakeoff,
    "Dossiers Travelport et réservations sans paiement",
  ],
  tickets: [
    "Billetterie",
    Ticket,
    "Billets et opérations après-vente · Travelport PP",
  ],
  customers: [
    "Clients",
    Users,
    "Comptes vérifiés et gestion des accès mobiles",
  ],
  finance: [
    "Finances",
    Wallet,
    "Rapprochement interne · Les valeurs des dossiers ne sont pas des encaissements",
  ],
  pricing: [
    "Tarification",
    Percent,
    "Taux unique sur chaque émission · Marge et frais réunis de 5 %",
  ],
  staff: [
    "Personnel",
    ShieldCheck,
    "Invitations et gestion de la double authentification",
  ],
  support: [
    "Support",
    Headphones,
    "Suivi des demandes internes · Ne saisissez aucune donnée bancaire",
  ],
  marketing: [
    "Marketing",
    Megaphone,
    "Campagnes et publications sur l’accueil mobile PP",
  ],
  settings: [
    "Supervision",
    Settings,
    "Configuration locale et 100 derniers événements · Aucun test externe",
  ],
};
function Dashboard({ d }: { d: Row }) {
  return (
    <>
      <div className="metrics">
        {[
          "Réservations",
          "Clients vérifiés",
          "À vérifier",
          "Tickets ouverts",
        ].map((v, i) => {
          const Icon = [PlaneTakeoff, Users, ShieldCheck, Headphones][i];
          return (
            <article key={v}>
              <Icon />
              {v}
              <strong>
                {[d.count, d.clients, d.stats.manual_review || 0, d.support][i]}
              </strong>
            </article>
          );
        })}
      </div>
      {Object.entries(d.fees || {}).map(([c, v]) => (
        <p className="mb-4" key={c}>
          Frais calculés sur billets émis en test · {String(v)} {c} · non
          encaissés
        </p>
      ))}
      <div className="grid2">
        <article className="panel">
          <small>RÉSEAU</small>
          <h2>Trajets les plus réservés</h2>
          {d.routes.length === 0 && (
            <p className="empty">Aucun trajet enregistré.</p>
          )}
          {d.routes.map(([k, n]: [string, number]) => (
            <section key={k}>
              <div className="row">
                {k}
                <b>{n}</b>
              </div>
              <meter value={n} max={d.routes[0][1]} />
            </section>
          ))}
        </article>
        <article className="panel">
          <small>OPÉRATIONS</small>
          <h2>État des dossiers</h2>
          {!d.count && <p className="empty">Aucun dossier à afficher.</p>}
          {Object.keys(d.stats).map((k) => (
            <section key={k} className="row">
              <span className="tag">{status(k)}</span>
              <b>{d.stats[k]}</b>
            </section>
          ))}
        </article>
      </div>
    </>
  );
}
export default function Page() {
  const [me, user] = useState<Row | null>(),
    [m, choose] = useState("dashboard"),
    [data, show] = useState<Row>(),
    [rev, tick] = useState(0),
    [error, fail] = useState(""),
    [menu, toggle] = useState(false);
  useEffect(() => {
    let current = true;
    fail("");
    if (!me)
      api("me")
        .then((r) => {
          if (current) user(r);
        })
        .catch((e) => {
          if (current) {
            if (
              e.message === "Session expirée" ||
              e.message === "Authentification requise"
            )
              user(null);
            else fail(e.message);
          }
        });
    else
      api("list/" + m)
        .then((r) => {
          if (current) show(r);
        })
        .catch((e) => {
          if (current) fail(e.message);
        });
    return () => {
      current = false;
    };
  }, [m, rev, me]);
  if (me === null) return <Login done={() => location.reload()} />;
  if (!me)
    return (
      <div className="empty">
        {error || "Ouverture de Mpepo…"}
        {error && <button onClick={() => location.reload()}>Réessayer</button>}
      </div>
    );
  return (
    <div className="shell">
      <aside className={menu ? "on" : ""}>
        {logo}
        <small>BACK OFFICE</small>
        <nav>
          {me.modules.map((id: string) => {
            const [name, Icon] = nav[id];
            return (
              <button
                className={id === m ? "active" : ""}
                key={id}
                onClick={() => {
                  if (id !== m) {
                    show(undefined);
                    choose(id);
                  }
                  toggle(false);
                }}
              >
                <Icon size={18} />
                {name}
              </button>
            );
          })}
        </nav>
        <button
          onClick={async () => {
            try {
              await api("logout", {});
              location.reload();
            } catch {
              fail("Échec de déconnexion");
            }
          }}
        >
          <LogOut size={17} /> Déconnexion
        </button>
      </aside>
      <main>
        <header className="row">
          <button className="mobile ghost" onClick={() => toggle(!menu)}>
            <Menu />
          </button>
          <span className="tag">● &nbsp; Travelport PP</span>
          <div className="row">
            <div>
              {me.email}
              <p>{me.role}</p>
            </div>
            <i>{me.email[0].toUpperCase()}</i>
          </div>
        </header>
        <div className="body">
          <div className="row heading">
            <div>
              <h1>{nav[m][0]}</h1>
              <p>{nav[m][2]}</p>
            </div>
            <button
              aria-label="Actualiser"
              onClick={() => tick(rev + 1)}
              className="ghost"
            >
              <RefreshCw size={17} />
            </button>
          </div>
          {error && <p role="alert">{error}</p>}
          {data ? (
            m === "dashboard" ? (
              <>
                <Dashboard d={data} />
                <div className="links">
                  {me.modules.slice(1, 4).map((id: string) => (
                    <button
                      className="ghost"
                      key={id}
                      onClick={() => {
                        show(undefined);
                        choose(id);
                      }}
                    >
                      {nav[id][0]}
                      <ArrowUpRight size={15} />
                    </button>
                  ))}
                </div>
              </>
            ) : (
              <Records
                key={m}
                module={m}
                data={data}
                reload={() => tick(rev + 1)}
              />
            )
          ) : (
            !error && "Chargement…"
          )}
        </div>
      </main>
    </div>
  );
}
