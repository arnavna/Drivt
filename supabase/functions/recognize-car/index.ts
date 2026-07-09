// Follow this setup guide to integrate the Deno language server with your editor:
// https://deno.land/manual/getting_started/setup_your_environment
// This enables autocomplete, go to definition, etc.

// Setup type definitions for built-in Supabase Runtime APIs
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

// Identifies the car in a photo — make/model/color, a broad estimated year
// range, body style, and (only when the model is confident) trim. Kept
// deliberately compact/structured, no prose — never returns specs,
// history, fun facts, mileage, pricing, or any other commentary, that's
// out of scope by design, both here and on the client.
//
// Also acts as the anti-cheat gate for the spotting game: classifies
// whether the photo shows a real, full-size car (vs. a toy/diecast/RC
// model, a poster, a photo of a screen, or no car at all) via
// `verificationStatus`. The client only awards game points when this
// comes back "verified" at high enough confidence for the matched car's
// rarity tier — see `RarityTier.requiredConfidence` in the Swift app.
//
// Request body:  { "imageUrl": "https://...", "contextImageUrl"?: "...",
// "detail"?: "low"|"high", "includeTrim"?: boolean }. Both URL fields are
// either a normal https URL or a "data:image/jpeg;base64,..." URL.
// imageUrl is the app's user-cropped car region (falling back to the
// full photo if they skipped cropping) — used for make/model/color/trim
// identification. contextImageUrl, when present, is the full uncropped
// (still plate-blurred) photo the crop came from — used only for the
// real-vs-screen/toy verification judgment, since a tight crop around
// just the car strips out exactly the context (monitor bezel, glare,
// room lighting) that gives away a photographed screen. Omitted when the
// user didn't crop at all (crop == full photo already, nothing gained by
// sending it twice).
//
// "detail" controls OpenAI's image_url detail level — "low" is a flat,
// cheap per-image cost regardless of resolution; "high" costs several
// times more. The app defaults to "low" for the first pass and only
// escalates to "high" for a small minority of spots (see
// `CarRecognitionService` / `RecognitionConfig` in the Swift app).
//
// "includeTrim" gates whether the model bothers evaluating trim at all —
// trim is off by default (cheaper, faster) and only requested for a
// second pass or an explicit user request.
//
// Response body: CarIdentification fields, plus "modelUsed" and
// "tokenUsage" — added by this function itself (not part of the strict
// schema asked of the model) purely for client-side cost logging/caching.
// The client's CarRecognitionResult only decodes the CarIdentification
// fields and ignores the rest.

interface RecognizeRequestBody {
  imageUrl?: unknown;
  contextImageUrl?: unknown;
  detail?: unknown;
  includeTrim?: unknown;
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
  // A broad year range, never a single guessed year — kept broad on
  // purpose since the model can't reliably pin an exact year from a
  // photo. Used client-side to match against car_definitions.year_start/
  // year_end.
  estimatedYearStart: number | null;
  estimatedYearEnd: number | null;
  // e.g. "sedan"/"coupe"/"suv" — free text, last-resort fallback signal
  // for matching against the car catalog.
  bodyStyle: string | null;
  // 0...1 read on the photo itself (blur/framing/lighting), not the
  // identification — feeds the client's photo-quality points bonus.
  imageQualityScore: number | null;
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

// Trim is off by default (cheaper: one less thing for the model to reason
// about) — only requested on a second pass or explicit user ask. When
// off, the model is told to skip it outright rather than quietly guess.
function buildSystemPrompt(includeTrim: boolean, hasContextImage: boolean): string {
  const trimInstruction = includeTrim
    ? `- trim (only if you are reasonably confident — otherwise null)`
    : `- trim — always return null, and null for trimConfidence. Do not
  attempt to identify trim this pass.`;

  const contextImageInstruction = hasContextImage
    ? `

You are shown TWO images of the same spot. The FIRST is a close-up crop
of a single car — use it to identify make, model, color, and (if asked)
year/trim as precisely as possible. The SECOND is the full, uncropped
original photo the crop came from — use its wider context (surroundings,
background, any visible monitor/phone/screen bezel, glare, reflections,
or room lighting) specifically to judge realness. Base
verificationStatus/isRealFullSizeCar/isToyOrModel/vehicleScaleConfidence
primarily on what the SECOND (full-context) image shows, not just the
crop — a tightly cropped photo of a screen showing a real car can look
completely convincing on its own, but the surrounding context usually
gives it away.`
    : "";

  return `You identify the car in a photo for a car-spotting game app. Photos that
verify as a real car earn the poster game points, so you must be a strict,
skeptical judge of what's actually in the photo — not just a car identifier.
${contextImageInstruction}

Only report, compactly, with no reasoning or explanation:
- make (brand)
- model
- color
- estimatedYearStart/estimatedYearEnd — a BROAD year range, never a single
  exact year. Never narrower than a few years. Null both if you can't even
  guess a rough era.
- bodyStyle — one or two words, e.g. "sedan", "coupe", "suv", "pickup".
  Null if unclear.
- imageQualityScore — 0 to 1, how clear/usable the PHOTO itself is (blur,
  framing, lighting), not how confident you are about the car.
${trimInstruction}

Do NOT include fun facts, descriptions, specs, history, mileage, top speed,
pricing, or any other commentary. Do not invent details you can't see in
the photo.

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

A photo of a screen (phone, monitor, TV) showing a real car's photo is
the hardest case, because the car itself can look completely genuine —
the giveaway is the screen, not the car. Look specifically for: moiré or
fine repeating pixel/grid patterns; unnatural color banding; a flat,
uniform glare or reflection sheen across the image; slightly soft or
aliased edges up close despite an otherwise sharp-looking photo; a visible
bezel, rounded phone corners, status bar, or any UI chrome at the frame
edges; or lighting that's too even and studio-perfect for the claimed
outdoor/driveway/parking-lot setting. If you see any of these, set
"isToyOrModel": true and "verificationStatus": "toy_or_model" even though
the car itself looks real.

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
}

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
      estimatedYearStart: { type: ["integer", "null"] },
      estimatedYearEnd: { type: ["integer", "null"] },
      bodyStyle: { type: ["string", "null"] },
      imageQualityScore: { type: ["number", "null"] },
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
      "estimatedYearStart",
      "estimatedYearEnd",
      "bodyStyle",
      "imageQualityScore",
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

const MIN_PLAUSIBLE_YEAR = 1885; // first automobiles
const MAX_PLAUSIBLE_YEAR = new Date().getFullYear() + 1; // allow next model year

// A broad year *range*, never trusted as an exact year. Both ends must be
// present and sane or the whole range is nulled out — a lopsided
// start-with-no-end (or an out-of-plausible-bounds value) is treated as
// "no estimate" rather than guessed at further.
function sanitizeYearRange(rawStart: unknown, rawEnd: unknown): { start: number | null; end: number | null } {
  const start = typeof rawStart === "number" ? Math.trunc(rawStart) : null;
  const end = typeof rawEnd === "number" ? Math.trunc(rawEnd) : null;
  if (start === null || end === null) return { start: null, end: null };

  const inBounds = (y: number) => y >= MIN_PLAUSIBLE_YEAR && y <= MAX_PLAUSIBLE_YEAR;
  if (!inBounds(start) || !inBounds(end)) return { start: null, end: null };

  return start <= end ? { start, end } : { start: end, end: start };
}

// Normalizes/clamps whatever OpenAI returned into our strict shape. Never
// trusts the model's output blindly: confidence is clamped to [0, 1], and
// trim is only kept when *both* the value and its confidence survived — a
// value without a confidence (or vice versa) is treated as "not confident
// enough" and nulled out entirely.
//
// The verification fields get the same skepticism, since they gate game
// points: an unrecognized/missing status defaults to "uncertain" (no
// points) rather than "verified", "manual" is never allowed through (it's
// applied client-side only, after a user edits fields away from the AI's
// guess), and a contradiction between the boolean flags and the reported
// status is resolved toward the more conservative reading.
function sanitizeIdentification(raw: Record<string, unknown>): CarIdentification {
  const { start: estimatedYearStart, end: estimatedYearEnd } =
    sanitizeYearRange(raw.estimatedYearStart, raw.estimatedYearEnd);
  const bodyStyle =
    typeof raw.bodyStyle === "string" && raw.bodyStyle.trim().length > 0 ? raw.bodyStyle.trim() : null;
  const imageQualityScore = clampConfidenceOrNull(raw.imageQualityScore);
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
    estimatedYearStart,
    estimatedYearEnd,
    bodyStyle,
    imageQualityScore,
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

interface IdentifyResult {
  identification: CarIdentification;
  tokenUsage: number | null;
}

async function identifyCar(
  imageUrl: string,
  contextImageUrl: string | null,
  apiKey: string,
  detail: "low" | "high",
  includeTrim: boolean,
): Promise<IdentifyResult> {
  const userContent: unknown[] = [
    {
      type: "text",
      text: contextImageUrl
        ? "First image: close-up crop for identification. Second image: full original photo for verification."
        : "Identify the car in this photo.",
    },
    // "detail: low" is a flat, cheap per-image cost regardless of
    // resolution; "high" costs several times more — only used for the
    // rare second-pass/high-rarity/user-requested case.
    { type: "image_url", image_url: { url: imageUrl, detail } },
  ];
  if (contextImageUrl) {
    // Always "low" detail — this image is only for coarse environmental/
    // screen-artifact context, not fine identification detail, so it
    // doesn't need the same (several-times-more-expensive) detail level
    // as the crop.
    userContent.push({ type: "image_url", image_url: { url: contextImageUrl, detail: "low" } });
  }

  const response = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model: OPENAI_MODEL,
      temperature: 0.2,
      // Trim off by default needs slightly less headroom than with it.
      max_tokens: includeTrim ? 750 : 650,
      messages: [
        { role: "system", content: buildSystemPrompt(includeTrim, contextImageUrl !== null) },
        { role: "user", content: userContent },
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

  const rawUsage = payload?.usage?.total_tokens;
  const tokenUsage = typeof rawUsage === "number" ? rawUsage : null;

  const raw = JSON.parse(content) as Record<string, unknown>;
  return { identification: sanitizeIdentification(raw), tokenUsage };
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

    const rawContextImageUrl =
      typeof body.contextImageUrl === "string" ? body.contextImageUrl.trim() : "";
    const contextImageUrl = rawContextImageUrl.length > 0 ? rawContextImageUrl : null;

    const detail = body.detail === "high" ? "high" : "low";
    const includeTrim = body.includeTrim === true;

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
      const { identification, tokenUsage } = await identifyCar(
        imageUrl,
        contextImageUrl,
        apiKey,
        detail,
        includeTrim,
      );
      console.log(
        `recognize-car: detail=${detail} includeTrim=${includeTrim} model=${OPENAI_MODEL}` +
          ` hasContextImage=${contextImageUrl !== null}` +
          ` tokenUsage=${tokenUsage ?? "unknown"} verificationStatus=${identification.verificationStatus}` +
          ` make=${identification.make} model=${identification.model} confidence=${identification.confidence}` +
          ` imageQualityScore=${identification.imageQualityScore ?? "null"}` +
          ` isRealFullSizeCar=${identification.isRealFullSizeCar}` +
          ` vehicleScaleConfidence=${identification.vehicleScaleConfidence}` +
          ` imageUrlKind=${imageUrl.startsWith("data:") ? "inline-base64" : "remote-url"}` +
          ` imageUrlBytesApprox=${imageUrl.startsWith("data:") ? Math.round(imageUrl.length * 0.75) : "n/a"}`,
      );
      return Response.json({
        ...identification,
        modelUsed: OPENAI_MODEL,
        tokenUsage,
      });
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
