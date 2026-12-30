import { NextRequest, NextResponse } from "next/server";
export const dynamic = "force-dynamic";
async function handler(
  req: NextRequest,
  { params }: { params: Promise<{ path: string[] }> },
) {
  const {
    OFFICE_GATE: gate,
    OFFICE_API: api,
    OFFICE_ORIGIN: origin,
  } = process.env;
  const dev = process.env.NODE_ENV !== "production";
  const cookie = dev ? "office-dev" : "__Host-office";
  const parts = (await params).path;
  const path = parts.join("/");
  const fail = (status: number) =>
    NextResponse.json({ detail: "Accès ou service indisponible" }, { status });
  if (
    !gate ||
    gate.length < 40 ||
    !api ||
    !origin ||
    (!dev && !origin.startsWith("https://")) ||
    !/^https:\/\/[^/]+$|^http:\/\/127\.0\.0\.1:\d+$/.test(api)
  )
    return fail(503);
  if (parts.some((p) => !/^[-a-zA-Z0-9]+$/.test(p))) return fail(400);
  const post = req.method === "POST";
  if (
    post &&
    (req.headers.get("origin") !== origin ||
      req.headers.get("content-type") !== "application/json")
  )
    return fail(403);
  if (
    post &&
    (!req.headers.has("content-length") ||
      Number(req.headers.get("content-length")) > 8192)
  )
    return fail(413);
  try {
    const upstream = await fetch(api + "/v1/admin/" + path, {
      method: req.method,
      redirect: "error",
      cache: "no-store",
      headers: {
        "Content-Type": "application/json",
        "X-Office-Gate": gate,
        "X-Office-Session": req.cookies.get(cookie)?.value || "",
      },
      body: post ? await req.text() : undefined,
      signal: AbortSignal.timeout(95000),
    });
    const data = await upstream.json();
    const login = upstream.ok && path === "verify" && !!data.token;
    const res = NextResponse.json(
      login ? { ok: true, recovery: data.recovery } : data,
      {
        status: upstream.status,
        headers: { "Cache-Control": "no-store" },
      },
    );
    if (
      login ||
      path === "logout" ||
      (path === "me" && upstream.status === 401)
    )
      res.cookies.set(cookie, login ? data.token : "", {
        path: "/",
        httpOnly: true,
        secure: !dev,
        sameSite: "strict",
        maxAge: login ? 28800 : 0,
      });
    return res;
  } catch {
    return fail(502);
  }
}
export { handler as GET, handler as POST };
