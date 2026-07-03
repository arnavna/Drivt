// Follow this setup guide to integrate the Deno language server with your editor:
// https://deno.land/manual/getting_started/setup_your_environment
// This enables autocomplete, go to definition, etc.

// Setup type definitions for built-in Supabase Runtime APIs
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

// Identifies the car in a photo — make/model/color, and (only when the
// model is confident) year/trim. Never returns specs, history, fun facts,
// mileage, pricing, or any other commentary — that's out of scope by
// design, both here and on the client.
//
// Also acts as the anti-cheat gate for the spotting game: classifies
// whether the photo shows a real, full-size car (vs. a toy/diecast/RC
// model, a poster, a photo of a screen, or no car at all) via
// `verificationStatus`. The client only awards game points when this
// comes back "verified" at high enough confidence — see
// `CarRecognitionResult.pointsConfidenceThreshold` in the Swift app.
//
// Request body:  { "imageUrl": "https://..." } — either a normal https
// URL or a "data:image/jpeg;base64,..." URL. The app sends the
// user-cropped car region (falling back to the full photo) as a data URL
// so recognition sees just the car, not the whole scene.
// Response body: CarIdentification, as strict JSON.

interface RecognizeRequestBody {
  imageUrl?: unknown;
}

interface CarAlternative {
  make: string;
  model: string;
  color: string;
  confidence: number;
}

type VerificationStatus = "verified" | "uncertain" | "toy_or_model" | "not_car" | "manual";

const VERIFICATION_STATUSES: readonly VerificationStatus[] = [
  "verified",
  "uncertain",
  "toy_or_model",
  "not_car",
  "manual",
];

interface CarIdentification {
  make: string;
  model: string;
  color: string;
  makeConfidence: number;
  modelConfidence: number;
  colorConfidence: number;
  year: number | null;
  yearConfidence: number | null;
  trim: string | null;
  trimConfidence: number | null;
  confidence: number;
  isRealFullSizeCar: boolean;
  isToyOrModel: boolean;
  vehicleScaleConfidence: number;
  verificationStatus: VerificationStatus;
  needsRetake: boolean;
  alternatives: CarAlternative[];
}

const OPENAI_MODEL = "gpt-4o-mini";

const SYSTEM_PROMPT = `You identify the car in a photo for a car-spotting game app. Photos that
verify as a real car earn the poster game points, so you must be a strict,
skeptical judge of what's actually in the photo — not just a car identifier.

Only report the car's identity:
- make (brand)
- model
- color
- year (only if you are reasonably confident — otherwise null)
- trim (only if you are reasonably confident — otherwise null)

Do NOT include fun facts, descriptions, specs, history, mileage, top speed,
pricing, or any other commentary. Do not invent details you can't see in the
photo. If you are not confident about year or trim, return null for that
field and its confidence rather than guessing.

If more than one vehicle appears in the photo, identify only the single
most centered and dominant full-size car in frame — ignore background or
partially-visible vehicles.

VERIFICATION — this is the important part:
Judge whether the photo shows a real, full-size car in a real environment,
using scale/context cues: a real road, driveway, parking lot, or street
background; realistic wheel and tire proportions; a real windshield or
visible interior; natural shadows and reflections; a plausible license-plate
mount; and camera perspective/depth of field consistent with a handheld
photo of a full-size object.

Set "isToyOrModel": true and "verificationStatus": "toy_or_model" if the
photo shows a Hot Wheels or other diecast model, a scale/RC model car, a
toy, a poster or print of a car, a photo of a screen/monitor showing a car,
a drawing/render/CG image, or a photo of a photo. Tabletop-scale
backgrounds, too-shallow depth of field for the apparent size, unnaturally
glossy/plastic surfaces, or a background that doesn't match a full-size
vehicle are all signs of this.

Set "verificationStatus": "not_car" if no car — real or toy — is clearly
identifiable in the photo at all.

Set "verificationStatus": "uncertain" and "needsRetake": true if a real car
is probably present but you can't confidently confirm it's full-size and
real — e.g. it's too far away, blurry, heavily obscured, washed out by
glare/reflection, or there are multiple unclear/ambiguous cars and you
can't tell which one is meant.

Only use "verificationStatus": "verified" when you're confident this is a
single, clearly-visible, real full-size car in a real environment. Never
return "manual" — that value is reserved for the app's own manual-entry
flow, not for you to use.

Include 2-3 alternatives when you are unsure between similar-looking cars.

Respond with strict JSON only, matching the given schema exactly. No
markdown, no code fences, no prose outside the JSON.`;

const RESPONSE_JSON_SCHEMA = {
  name: "car_identification",
  strict: true,
  schema: {
    type: "object",
    additionalProperties: false,
    properties: {
      make: { type: "string" },
      model: { type: "string" },
      color: { type: "string" },
      makeConfidence: { type: "number" },
      modelConfidence: { type: "number" },
      colorConfidence: { type: "number" },
      year: { type: ["integer", "null"] },
      yearConfidence: { type: ["number", "null"] },
      trim: { type: ["string", "null"] },
      trimConfidence: { type: ["number", "null"] },
      confidence: { type: "number" },
      isRealFullSizeCar: { type: "boolean" },
      isToyOrModel: { type: "boolean" },
      vehicleScaleConfidence: { type: "number" },
      verificationStatus: {
        type: "string",
        enum: ["verified", "uncertain", "toy_or_model", "not_car", "manual"],
      },
      needsRetake: { type: "boolean" },
      alternatives: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          properties: {
            make: { type: "string" },
            model: { type: "string" },
            color: { type: "string" },
            confidence: { type: "number" },
          },
          required: ["make", "model", "color", "confidence"],
        },
      },
    },
    required: [
      "make",
      "model",
      "color",
      "makeConfidence",
      "modelConfidence",
      "colorConfidence",
      "year",
      "yearConfidence",
      "trim",
      "trimConfidence",
      "confidence",
      "isRealFullSizeCar",
      "isToyOrModel",
      "vehicleScaleConfidence",
      "verificationStatus",
      "needsRetake",
      "alternatives",
    ],
  },
} as const;

function clampConfidence(value: unknown): number {
  const num = typeof value === "number" && Number.isFinite(value) ? value : 0;
  return Math.min(1, Math.max(0, num));
}

function clampConfidenceOrNull(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  return clampConfidence(value);
}

function sanitizeVerificationStatus(value: unknown): VerificationStatus {
  return typeof value === "string" && (VERIFICATION_STATUSES as readonly string[]).includes(value)
    ? (value as VerificationStatus)
    : "uncertain";
}

// Normalizes/clamps whatever OpenAI returned into our strict shape. Never
// trusts the model's output blindly: confidence is clamped to [0, 1], and
// year/trim are only kept when *both* the value and its confidence survived
// — a value without a confidence (or vice versa) is treated as "not
// confident enough" and nulled out entirely.
//
// The verification fields get the same skepticism, since they gate game
// points: an unrecognized/missing status defaults to "uncertain" (no
// points) rather than "verified", "manual" is never allowed through (it's
// applied client-side only, after a user edits fields away from the AI's
// guess), and a contradiction between the boolean flags and the reported
// status is resolved toward the more conservative reading.
function sanitizeIdentification(raw: Record<string, unknown>): CarIdentification {
  const year = typeof raw.year === "number" ? Math.trunc(raw.year) : null;
  const yearConfidence = clampConfidenceOrNull(raw.yearConfidence);
  const trim = typeof raw.trim === "string" && raw.trim.trim().length > 0 ? raw.trim : null;
  const trimConfidence = clampConfidenceOrNull(raw.trimConfidence);

  const rawAlternatives = Array.isArray(raw.alternatives) ? raw.alternatives : [];

  const isToyOrModel = raw.isToyOrModel === true;
  const isRealFullSizeCar = raw.isRealFullSizeCar === true;
  const vehicleScaleConfidence = clampConfidence(raw.vehicleScaleConfidence);

  let verificationStatus = sanitizeVerificationStatus(raw.verificationStatus);
  if (verificationStatus === "manual") verificationStatus = "uncertain";
  if (isToyOrModel) {
    verificationStatus = "toy_or_model";
  } else if (!isRealFullSizeCar && verificationStatus === "verified") {
    verificationStatus = "uncertain";
  }

  const needsRetake = raw.needsRetake === true || verificationStatus === "uncertain";

  return {
    make: typeof raw.make === "string" ? raw.make : "Unknown",
    model: typeof raw.model === "string" ? raw.model : "Unknown",
    color: typeof raw.color === "string" ? raw.color : "Unknown",
    makeConfidence: clampConfidence(raw.makeConfidence),
    modelConfidence: clampConfidence(raw.modelConfidence),
    colorConfidence: clampConfidence(raw.colorConfidence),
    year: year !== null && yearConfidence !== null ? year : null,
    yearConfidence: year !== null && yearConfidence !== null ? yearConfidence : null,
    trim: trim !== null && trimConfidence !== null ? trim : null,
    trimConfidence: trim !== null && trimConfidence !== null ? trimConfidence : null,
    confidence: clampConfidence(raw.confidence),
    isRealFullSizeCar,
    isToyOrModel,
    vehicleScaleConfidence,
    verificationStatus,
    needsRetake,
    alternatives: rawAlternatives.slice(0, 3).map((alt) => {
      const a = (alt ?? {}) as Record<string, unknown>;
      return {
        make: typeof a.make === "string" ? a.make : "Unknown",
        model: typeof a.model === "string" ? a.model : "Unknown",
        color: typeof a.color === "string" ? a.color : "Unknown",
        confidence: clampConfidence(a.confidence),
      };
    }),
  };
}

async function identifyCar(imageUrl: string, apiKey: string): Promise<CarIdentification> {
  const response = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model: OPENAI_MODEL,
      temperature: 0.2,
      max_tokens: 750,
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        {
          role: "user",
          content: [
            { type: "text", text: "Identify the car in this photo." },
            { type: "image_url", image_url: { url: imageUrl } },
          ],
        },
      ],
      response_format: { type: "json_schema", json_schema: RESPONSE_JSON_SCHEMA },
    }),
  });

  if (!response.ok) {
    // Don't leak upstream response bodies — they can echo request details.
    // Log status only.
    throw new Error(`OpenAI request failed with status ${response.status}`);
  }

  const payload = await response.json();
  const content = payload?.choices?.[0]?.message?.content;
  if (typeof content !== "string") {
    throw new Error("OpenAI response missing message content");
  }

  const raw = JSON.parse(content) as Record<string, unknown>;
  return sanitizeIdentification(raw);
}

// This endpoint uses 'publishable' | 'secret' access, apiKey is required.
// The app calls this with the publishable key — no user JWT is needed to
// identify a car, so verify_jwt is off (see supabase/config.toml).
export default {
  fetch: withSupabase({ auth: ["publishable", "secret"] }, async (req) => {
    if (req.method !== "POST") {
      return Response.json({ error: "Method not allowed" }, { status: 405 });
    }

    let body: RecognizeRequestBody;
    try {
      body = await req.json();
    } catch {
      return Response.json({ error: "Invalid JSON body" }, { status: 400 });
    }

    const imageUrl = typeof body.imageUrl === "string" ? body.imageUrl.trim() : "";
    if (!imageUrl) {
      return Response.json({ error: "imageUrl is required" }, { status: 400 });
    }

    // OPENAI_API_KEY lives only in Supabase secrets — never in the app, never
    // logged, never echoed back in a response.
    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) {
      console.error("recognize-car: OPENAI_API_KEY is not configured");
      return Response.json(
        { error: "Car recognition is temporarily unavailable." },
        { status: 500 },
      );
    }

    try {
      const result = await identifyCar(imageUrl, apiKey);
      return Response.json(result);
    } catch (error) {
      console.error(
        "recognize-car: recognition failed:",
        error instanceof Error ? error.message : "unknown error",
      );
      return Response.json(
        { error: "Couldn't recognize the car in that photo." },
        { status: 502 },
      );
    }
  }),
};

/* To invoke locally:

  1. Run `supabase start` (see: https://supabase.com/docs/reference/cli/supabase-start)
  2. Make an HTTP request:

  curl -i --location --request POST 'http://127.0.0.1:54321/functions/v1/recognize-car' \
    --header 'apiKey: sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH' \
    --header 'Content-Type: application/json' \
    --data '{"imageUrl":"https://example.com/car.jpg"}'

*/
