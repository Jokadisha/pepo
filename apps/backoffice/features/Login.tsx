import { Field, api, form, logo, useAction } from "./shared";
import { useState } from "react";
import QRCode from "qrcode";
export default function Login({ done }: { done: () => void }) {
  const [step, set] = useState("login"),
    [challenge, save] = useState(""),
    [qr, image] = useState("");
  const { busy, run, feedback } = useAction();
  return (
    <main className="signin">
      <section>
        {logo}
        <div className="globe" />
        <small>ESPACE DU PERSONNEL</small>
        <h1>
          Opérations
          <br />
          aériennes
        </h1>
        <p>Kinshasa &nbsp; / &nbsp; RDC</p>
      </section>
      <article>
        <small>MPEPO &nbsp; / &nbsp; ACCÈS SÉCURISÉ</small>
        <h1>
          {step === "login"
            ? "Connexion"
            : step === "change"
              ? "Nouveau mot de passe"
              : "Double authentification"}
        </h1>
        <form
          key={step}
          onSubmit={(e) => {
            const data = form(e);
            run(async () => {
              if (step === "login") {
                const r = await api(step, data);
                save(r.challenge);
                set(r.setup ? "change" : "verify");
              }
              if (step === "change") {
                if (data.password !== data.repeat)
                  throw Error("Les mots de passe diffèrent.");
                const r = await api(step, {
                  password: data.password,
                  challenge,
                });
                image(await QRCode.toDataURL(r.uri, { width: 220 }));
                set("verify");
              }
              if (step === "verify") {
                await api(step, { ...data, challenge });
                done();
              }
            });
          }}
        >
          {step === "login" && (
            <>
              <Field
                label="Adresse professionnelle"
                name="email"
                type="email"
                autoComplete="username"
              />
              <Field
                label="Mot de passe ou accès temporaire"
                name="password"
                type="password"
                autoComplete="current-password"
              />
            </>
          )}
          {step === "change" && (
            <>
              <p>
                À la première connexion, choisissez un mot de passe personnel de
                15 à 128 caractères.
              </p>
              <Field
                name="password"
                label="Nouveau mot de passe"
                type="password"
                autoComplete="new-password"
                minLength={15}
                maxLength={128}
              />
              <Field
                label="Confirmer"
                name="repeat"
                type="password"
                autoComplete="new-password"
              />
            </>
          )}
          {step === "verify" && (
            <>
              {qr && (
                <>
                  <p>
                    Scannez ce QR code dans votre application
                    d’authentification. Gardez-le confidentiel.
                  </p>
                  <img src={qr} alt="Configuration TOTP" />
                </>
              )}
              <Field
                label="Code de votre authentificateur"
                name="code"
                autoComplete="one-time-code"
                inputMode="numeric"
                pattern="[0-9]{6}"
                maxLength={6}
              />
            </>
          )}
          {feedback}
          <button disabled={busy}>Continuer →</button>
          {step !== "login" && (
            <button
              className="ghost"
              type="button"
              onClick={() => location.reload()}
            >
              Recommencer
            </button>
          )}
        </form>
      </article>
    </main>
  );
}
