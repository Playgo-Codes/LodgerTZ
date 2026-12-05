import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

type RegistrationRequest = {
  email?: unknown;
  fullName?: unknown;
  phone?: unknown;
};

const accepted = () =>
  Response.json({ message: "If eligible, an invitation will be sent to that address." }, { status: 202 });

async function digest(secret: string, value: string) {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(value));
  return Array.from(new Uint8Array(signature), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export default {
  fetch: withSupabase({ auth: "none" }, async (request, { supabaseAdmin }) => {
    if (request.method !== "POST") {
      return Response.json({ error: "Method not allowed." }, { status: 405 });
    }

    let body: RegistrationRequest;
    try {
      body = await request.json();
    } catch {
      return Response.json({ error: "Invalid request body." }, { status: 400 });
    }

    const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    const fullName = typeof body.fullName === "string" ? body.fullName.trim() : "";
    const phone = typeof body.phone === "string" ? body.phone.trim() : "";
    if (
      email.length > 254 ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      fullName.length < 2 ||
      fullName.length > 120 ||
      phone.length > 32
    ) {
      return Response.json({ error: "Enter a valid name, email, and phone number." }, { status: 400 });
    }

    const { data: setting, error: settingsError } = await supabaseAdmin
      .from("application_settings")
      .select("setting_value")
      .eq("setting_key", "owner_registration_enabled")
      .maybeSingle();
    if (settingsError) {
      return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
    }
    if (setting?.setting_value !== true) {
      return Response.json({ error: "Owner registration is currently closed." }, { status: 403 });
    }
    const rateLimitSecret = Deno.env.get("OWNER_RATE_LIMIT_HMAC_KEY");
    if (!rateLimitSecret || rateLimitSecret.length < 32) {
      return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
    }

    const networkAddress =
      request.headers.get("cf-connecting-ip") ??
      request.headers.get("x-real-ip") ??
      request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
      "unknown";
    const [emailHash, networkHash] = await Promise.all([
      digest(rateLimitSecret, `owner-registration:email:${email}`),
      digest(rateLimitSecret, `owner-registration:network:${networkAddress}`),
    ]);
    const { data: allowed, error: rateLimitError } = await supabaseAdmin.rpc(
      "consume_owner_registration_limit",
      { p_email_hash: emailHash, p_network_hash: networkHash },
    );
    if (rateLimitError) {
      return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
    }
    if (allowed !== true) {
      return Response.json({ error: "Too many registration attempts. Try again later." }, { status: 429 });
    }

    const { data: existingProfile, error: profileLookupError } = await supabaseAdmin
      .from("profiles")
      .select("user_id")
      .eq("email", email)
      .maybeSingle();
    if (profileLookupError) {
      return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
    }
    if (existingProfile) return accepted();

    let existingAuthUser: {
      id: string;
      email_confirmed_at?: string | null;
      app_metadata?: Record<string, unknown>;
    } | null = null;
    for (let page = 1; page <= 50 && !existingAuthUser; page += 1) {
      const { data, error } = await supabaseAdmin.auth.admin.listUsers({ page, perPage: 1000 });
      if (error) {
        return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
      }
      existingAuthUser =
        data.users.find((candidate) => candidate.email?.toLowerCase() === email) ?? null;
      if (data.users.length < 1000) break;
    }

    const registrationMarker = "lodgeledger_owner_registration_pending";
    if (
      existingAuthUser &&
      existingAuthUser.app_metadata?.[registrationMarker] !== true
    ) {
      return accepted();
    }

    let authUser: {
      id: string;
      email?: string | null;
      email_confirmed_at?: string | null;
      app_metadata?: Record<string, unknown>;
    } | null = null;
    if (existingAuthUser) {
      authUser = existingAuthUser;
    } else {
      const redirectTo = Deno.env.get("OWNER_INVITE_REDIRECT_URL");
      if (!redirectTo) {
        return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
      }
      const { data, error } = await supabaseAdmin.auth.admin.inviteUserByEmail(
        email,
        { redirectTo },
      );
      if (error || !data.user) {
        return Response.json({ error: "An invitation could not be sent. Try again later." }, { status: 502 });
      }
      authUser = data.user;
      const { data: markedUser, error: markerError } =
        await supabaseAdmin.auth.admin.updateUserById(authUser.id, {
          app_metadata: {
            ...authUser.app_metadata,
            [registrationMarker]: true,
          },
        });
      if (markerError || !markedUser.user) {
        return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
      }
      authUser = markedUser.user;
    }

    if (!authUser) {
      return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
    }

    const { error: insertError } = await supabaseAdmin.from("profiles").insert({
      user_id: authUser.id,
      email,
      email_verified: Boolean(authUser.email_confirmed_at),
      full_name: fullName,
      phone: phone || null,
      role: "LODGE_OWNER",
      account_status: authUser.email_confirmed_at ? "PENDING_APPROVAL" : "PENDING_VERIFICATION",
    });
    if (insertError && insertError.code !== "23505") {
      return Response.json({ error: "Registration is temporarily unavailable." }, { status: 503 });
    }

    return accepted();
  }),
};
