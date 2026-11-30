// gemini.ts
// Direct REST API integration with Gemini Lite (defaults to gemini-2.5-flash-lite) for grounded Note Q&A chat

export interface ChatHistoryItem {
  role: "user" | "assistant" | "system";
  content: string;
}

export interface NoteChatResponse {
  answer: string;
  sources: string[];
}

function getEnv(key: string, fallback: string): string {
  try {
    return Deno.env.get(key) || fallback;
  } catch (_e) {
    return fallback;
  }
}

export const GEMINI_CHAT_MODEL = getEnv(
  "GEMINI_LITE_MODEL",
  getEnv("GEMINI_MODEL", "gemini-3.5-flash-lite"),
);

export const CHAT_RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    answer: {
      type: "STRING",
      description: "Direct, helpful answer strictly grounded in the provided note excerpts.",
    },
    sources: {
      type: "ARRAY",
      items: { type: "STRING" },
      description: "Excerpts, section titles, or quotes directly supporting the answer.",
    },
  },
  required: ["answer", "sources"],
};

export function buildSystemInstruction(): string {
  return [
    "You are NoteGenius AI, an expert academic and professional note-taking assistant.",
    "Your objective is to answer questions strictly grounded in the provided note context.",
    "RULES:",
    "1. Grounding: Answer ONLY based on the provided Note Context excerpts and conversation history.",
    "2. No Hallucination: If the question cannot be answered from the provided excerpts, clearly reply: 'This information is not covered in the note.'",
    "3. Sources: In the 'sources' list, cite the specific sections or key quotes that back up your answer.",
    "4. Tone: Be concise, clear, and professional. Avoid conversational filler.",
  ].join("\n");
}

export function buildUserPrompt(
  question: string,
  sources: string[],
  history: ChatHistoryItem[] = [],
): string {
  const parts: string[] = [];

  parts.push("=== RELEVANT NOTE CONTEXT ===");
  if (sources.length === 0) {
    parts.push("(No specific excerpts matched)");
  } else {
    sources.forEach((source, idx) => {
      parts.push(`[Excerpt ${idx + 1}]:\n${source}`);
    });
  }

  if (history.length > 0) {
    parts.push("\n=== PREVIOUS CONVERSATION ===");
    history.slice(-6).forEach((msg) => {
      const sender = msg.role === "user" ? "User" : "Assistant";
      parts.push(`${sender}: ${msg.content}`);
    });
  }

  parts.push("\n=== CURRENT QUESTION ===");
  parts.push(question);
  parts.push("\nProvide a strictly grounded answer and list supporting sources according to the schema.");

  return parts.join("\n");
}

export function validateChatOutput(
  data: unknown,
  allowedSources?: string[],
): NoteChatResponse {
  if (!data || typeof data !== "object") {
    throw new Error("Chat response is not an object");
  }
  const obj = data as Record<string, unknown>;
  const rawAnswer = obj.answer;
  if (typeof rawAnswer !== "string" || rawAnswer.trim().length === 0) {
    throw new Error("Missing or empty 'answer' in chat response");
  }

  const sources: string[] = [];
  if (Array.isArray(obj.sources)) {
    for (const s of obj.sources) {
      if (typeof s === "string" && s.trim().length > 0) {
        const trimmed = s.trim();
        if (allowedSources && allowedSources.length > 0) {
          const isRetrieved = allowedSources.some((src) => {
            const srcLower = src.toLowerCase();
            const citationLower = trimmed.toLowerCase();
            return srcLower.includes(citationLower);
          });
          if (isRetrieved) {
            sources.push(trimmed);
          }
        } else {
          sources.push(trimmed);
        }
      }
    }
  }

  return {
    answer: rawAnswer.trim(),
    sources,
  };
}

export async function askGeminiAboutNote(
  question: string,
  relevantSources: string[],
  history: ChatHistoryItem[] = [],
  apiKey?: string,
): Promise<NoteChatResponse> {
  const key = apiKey || Deno.env.get("GEMINI_API_KEY");
  if (!key) {
    throw new Error("GEMINI_API_KEY is not configured.");
  }

  const systemInstruction = buildSystemInstruction();
  const prompt = buildUserPrompt(question, relevantSources, history);

  const url = `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_CHAT_MODEL}:generateContent?key=${key}`;

  const payload = {
    contents: [
      {
        role: "user",
        parts: [{ text: prompt }],
      },
    ],
    systemInstruction: {
      parts: [{ text: systemInstruction }],
    },
    generationConfig: {
      temperature: 0.2,
      maxOutputTokens: 4096,
      ...(GEMINI_CHAT_MODEL.includes("lite") ? {} : { thinkingConfig: { thinkingBudget: 0 } }),
      responseMimeType: "application/json",
      responseSchema: CHAT_RESPONSE_SCHEMA,
    },
  };

  const fallbackModel = getEnv("GEMINI_HEAVY_MODEL", "gemini-3.8-flash");
  const models = [
    { model: GEMINI_CHAT_MODEL, delayMs: 0 },
    { model: GEMINI_CHAT_MODEL, delayMs: 1500 + Math.floor(Math.random() * 300) },
    ...(fallbackModel !== GEMINI_CHAT_MODEL
      ? [{ model: fallbackModel, delayMs: 2000 }]
      : []),
  ];

  let responseJson: any = null;
  let rawText: string | undefined;
  for (let i = 0; i < models.length; i++) {
    const step = models[i];
    if (step.delayMs > 0) {
      await new Promise((r) => setTimeout(r, step.delayMs));
    }
    const stepUrl = `https://generativelanguage.googleapis.com/v1beta/models/${step.model}:generateContent?key=${key}`;
    const stepPayload = {
      ...payload,
      generationConfig: {
        temperature: 0.2,
        maxOutputTokens: 4096,
        ...(step.model.includes("gemini-2.5-flash")
          ? { thinkingConfig: { thinkingBudget: 0 } }
          : {}),
        responseMimeType: "application/json",
        responseSchema: CHAT_RESPONSE_SCHEMA,
      },
    };
    const resp = await fetch(stepUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(stepPayload),
      signal: AbortSignal.timeout(30_000),
    });
    if (!resp.ok) {
      if (![503, 429, 500].includes(resp.status) || i === models.length - 1) {
        const errorBody = await resp.text();
        if (resp.status === 429) {
          throw new Error("AI rate limit reached. Please wait a moment and try again.");
        }
        throw new Error(`Gemini API error (${resp.status}): ${errorBody}`);
      }
      await resp.body?.cancel();
      continue;
    }

    responseJson = await resp.json();
    const candidate = responseJson?.candidates?.[0];
    const parts = candidate?.content?.parts;
    rawText = Array.isArray(parts)
      ? parts
          .filter((p: any) => typeof p?.text === "string" && !p.thought)
          .map((p: any) => p.text)
          .join("")
          .trim()
          .replace(/^```(?:json)?\s*|\s*```$/gi, "")
      : undefined;
    if (rawText) break;
    console.warn(
      `[note-chat] Empty candidate from ${step.model} (finishReason=${candidate?.finishReason ?? "unknown"}); retrying/falling back...`,
    );
  }

  if (!rawText) {
    throw new Error("Empty response received from Gemini.");
  }

  const parsed = JSON.parse(rawText);
  return validateChatOutput(parsed, relevantSources);
}
