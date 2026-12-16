const MAX_QUESTION = 1000;
const MAX_CONTACT = 200;

export async function POST(request: Request) {
  const webhook = process.env.DISCORD_WEBHOOK_URL;
  if (!webhook) {
    return Response.json({ error: "Not configured" }, { status: 500 });
  }

  let body: { question?: unknown; contact?: unknown; website?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "Invalid request" }, { status: 400 });
  }

  if (typeof body.website === "string" && body.website.length > 0) {
    return Response.json({ ok: true });
  }

  const question = typeof body.question === "string" ? body.question.trim() : "";
  const contact = typeof body.contact === "string" ? body.contact.trim() : "";

  if (question.length < 3 || question.length > MAX_QUESTION || contact.length > MAX_CONTACT) {
    return Response.json({ error: "Invalid input" }, { status: 400 });
  }

  const res = await fetch(webhook, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      username: "mynotch FAQ",
      allowed_mentions: { parse: [] },
      embeds: [
        {
          title: "New question",
          description: question,
          color: 0x7c6cff,
          fields: [{ name: "Contact", value: contact || "Not provided" }],
          timestamp: new Date().toISOString(),
        },
      ],
    }),
  });

  if (!res.ok) {
    return Response.json({ error: "Could not send" }, { status: 502 });
  }
  return Response.json({ ok: true });
}
