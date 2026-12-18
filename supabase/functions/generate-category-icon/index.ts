import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const allowedIcons = [
  "fa-lightbulb",
  "fa-bolt",
  "fa-plug",
  "fa-house",
  "fa-building",
  "fa-couch",
  "fa-fan",
  "fa-sun",
  "fa-shield-halved",
  "fa-screwdriver-wrench",
  "fa-wrench",
  "fa-snowflake",
  "fa-door-open",
  "fa-droplet",
  "fa-camera",
  "fa-tree",
  "fa-paint-roller",
  "fa-fire",
] as const;
const allowedIconSet = new Set<string>(allowedIcons);

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed." }, 405);
  }

  const authorization = request.headers.get("Authorization");
  const token = authorization?.replace(/^Bearer\s+/i, "");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!token || !supabaseUrl || !anonKey) {
    return jsonResponse({ error: "Authentication is required." }, 401);
  }

  const supabase = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userError } = await supabase.auth.getUser(token);
  if (userError || !userData.user) {
    return jsonResponse({ error: "A valid owner session is required." }, 401);
  }

  const { data: admin, error: adminError } = await supabase
    .from("site_admins")
    .select("user_id")
    .eq("user_id", userData.user.id)
    .maybeSingle();
  if (adminError || !admin) {
    return jsonResponse({ error: "Only the site owner can generate category icons." }, 403);
  }

  let name: unknown;
  try {
    ({ name } = await request.json());
  } catch {
    return jsonResponse({ error: "A valid JSON request body is required." }, 400);
  }
  if (typeof name !== "string" || !name.trim() || name.trim().length > 50) {
    return jsonResponse({ error: "Category name must contain 1 to 50 characters." }, 400);
  }

  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) {
    return jsonResponse({ error: "Set GEMINI_API_KEY in Supabase Edge Function secrets." }, 503);
  }

  const model = Deno.env.get("GEMINI_MODEL") || "gemini-2.5-flash";
  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  const geminiResponse = await fetch(endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": apiKey,
    },
    body: JSON.stringify({
      contents: [{
        parts: [{
          text: `اختر أيقونة Font Awesome واحدة فقط تمثل التصنيف التالي في موقع خدمات إنارة وكهرباء. أعد كائن JSON يحتوي المفتاح icon فقط. اسم التصنيف: ${name.trim()}`,
        }],
      }],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: {
          type: "OBJECT",
          properties: {
            icon: { type: "STRING", enum: allowedIcons },
          },
          required: ["icon"],
        },
      },
    }),
  });

  if (!geminiResponse.ok) {
    return jsonResponse({ error: "Gemini could not generate an icon. Check the Gemini API key and model configuration." }, 502);
  }

  let generated: { icon?: unknown };
  try {
    const result = await geminiResponse.json();
    const text = result.candidates?.[0]?.content?.parts?.[0]?.text;
    generated = JSON.parse(text);
  } catch {
    return jsonResponse({ error: "Gemini returned an invalid icon response." }, 502);
  }

  if (typeof generated.icon !== "string" || !allowedIconSet.has(generated.icon)) {
    return jsonResponse({ error: "Gemini returned an unsupported icon." }, 502);
  }

  return jsonResponse({ icon: generated.icon });
});
