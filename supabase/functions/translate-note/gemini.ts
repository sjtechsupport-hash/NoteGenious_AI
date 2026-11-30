// gemini.ts
// Gemini Lite (defaults to gemini-2.5-flash-lite) translation execution and schema validation

import {
  TRANSLATION_BUNDLE_SCHEMA,
  buildTranslationSystemInstruction,
  buildTranslationUserPrompt,
} from "./prompt.ts";
import { getLanguageDisplayName, normalizeLanguageCode } from "./languages.ts";

function getEnv(key: string, fallback: string): string {
  try {
    return Deno.env.get(key) || fallback;
  } catch (_e) {
    return fallback;
  }
}

export const GEMINI_TRANSLATE_MODEL = getEnv(
  "GEMINI_LITE_MODEL",
  getEnv("GEMINI_MODEL", "gemini-3.5-flash-lite"),
);

export interface RawTranslationOutput {
  target_language: string;
  title: string;
  summary_markdown: string;
  cheat_sheet_markdown?: string | null;
  key_takeaways: string[];
  action_items: Array<{
    id: string;
    text: string;
    assignee?: string;
    due_date?: string;
  }>;
  flashcards: Array<{
    id: string;
    front: string;
    back: string;
  }>;
  quiz_questions: Array<{
    id: string;
    question: string;
    options: string[];
    correct_option_index: number;
    explanation: string;
  }>;
  translated_at: string;
}

export interface SourceItemIds {
  actionItemIds?: Set<string>;
  sourceActionMetadataMap?: Map<string, { assignee?: string; due_date?: string }>;
  flashcardIds?: Set<string>;
  quizQuestionIds?: Set<string>;
  quizCorrectIndexMap?: Map<string, number>;
  sourceTakeawayCount?: number;
  hasSourceSummary?: boolean;
}

export function validateTranslationOutput(
  data: unknown,
  expectedTargetLang: string,
  sourceIds?: SourceItemIds,
): RawTranslationOutput {
  if (!data || typeof data !== "object") {
    throw new Error("Translation output is not an object");
  }

  const obj = data as Record<string, unknown>;
  const normLang = normalizeLanguageCode(expectedTargetLang);

  const declaredLang =
    typeof obj.target_language === "string"
      ? normalizeLanguageCode(obj.target_language)
      : "";
  if (declaredLang && declaredLang !== normLang) {
    throw new Error(
      `Target language mismatch: expected '${normLang}', but Gemini returned '${declaredLang}'`,
    );
  }

  const title = typeof obj.title === "string" && obj.title.trim().length > 0
    ? obj.title.trim()
    : "Untitled Note";

  const summaryMarkdown =
    typeof obj.summary_markdown === "string"
      ? obj.summary_markdown
      : typeof obj.summaryMarkdown === "string"
      ? obj.summaryMarkdown
      : "";

  if (sourceIds?.hasSourceSummary && summaryMarkdown.trim().length === 0) {
    throw new Error("Translation has blank summary for non-blank source summary");
  }

  const keyTakeaways: string[] = [];
  const rawTakeaways = obj.key_takeaways || obj.keyTakeaways;
  if (Array.isArray(rawTakeaways)) {
    for (const t of rawTakeaways) {
      if (typeof t === "string" && t.trim().length > 0) {
        keyTakeaways.push(t.trim());
      }
    }
  }

  if (typeof sourceIds?.sourceTakeawayCount === "number") {
    if (keyTakeaways.length !== sourceIds.sourceTakeawayCount) {
      throw new Error(
        `Translation takeaway count mismatch: expected ${sourceIds.sourceTakeawayCount}, got ${keyTakeaways.length}`,
      );
    }
  }

  const actionItems: RawTranslationOutput["action_items"] = [];
  const rawActions = obj.action_items || obj.actionItems;
  if (Array.isArray(rawActions)) {
    for (const a of rawActions) {
      if (a && typeof a === "object") {
        const item = a as Record<string, unknown>;
        const itemId = String(item.id || "").trim();
        const text = String(item.text || "").trim();
        if (!itemId || !text) continue; // Reject missing ID or blank text
        if (sourceIds?.actionItemIds && !sourceIds.actionItemIds.has(itemId)) {
          continue; // Reject replacement ID
        }
        if (actionItems.some((act) => act.id === itemId)) {
          continue; // Reject duplicate ID
        }
        const meta = sourceIds?.sourceActionMetadataMap?.get(itemId);
        actionItems.push({
          id: itemId,
          text: text,
          assignee: meta
            ? meta.assignee
            : (item.assignee ? String(item.assignee).trim() : undefined),
          due_date: meta
            ? meta.due_date
            : (item.due_date || item.dueDate
              ? String(item.due_date || item.dueDate)
              : undefined),
        });
      }
    }
  }

  const flashcards: RawTranslationOutput["flashcards"] = [];
  if (Array.isArray(obj.flashcards)) {
    for (const f of obj.flashcards) {
      if (f && typeof f === "object") {
        const item = f as Record<string, unknown>;
        const itemId = String(item.id || "").trim();
        const front = String(item.front || "").trim();
        const back = String(item.back || "").trim();
        if (!itemId || !front || !back) continue; // Reject missing ID or blank front/back
        if (sourceIds?.flashcardIds && !sourceIds.flashcardIds.has(itemId)) {
          continue; // Reject replacement ID
        }
        if (flashcards.some((fc) => fc.id === itemId)) {
          continue; // Reject duplicate ID
        }
        flashcards.push({
          id: itemId,
          front: front,
          back: back,
        });
      }
    }
  }

  const quizQuestions: RawTranslationOutput["quiz_questions"] = [];
  const rawQuiz = obj.quiz_questions || obj.quizQuestions;
  if (Array.isArray(rawQuiz)) {
    for (const q of rawQuiz) {
      if (q && typeof q === "object") {
        const item = q as Record<string, unknown>;
        const itemId = String(item.id || "").trim();
        const question = String(item.question || "").trim();
        if (!itemId || !question) continue; // Reject missing ID or blank question

        const rawOptions = item.options;
        // Require original array to have exactly 4 items to prevent index shifts
        if (!Array.isArray(rawOptions) || rawOptions.length !== 4) {
          continue;
        }

        const options: string[] = [];
        let hasBlank = false;
        for (const opt of rawOptions) {
          const optText = String(opt || "").trim();
          if (optText.length === 0) {
            hasBlank = true;
            break;
          }
          options.push(optText);
        }

        // Require exactly 4 non-blank options validated in place
        if (!hasBlank && options.length === 4) {
          if (
            sourceIds?.quizQuestionIds &&
            !sourceIds.quizQuestionIds.has(itemId)
          ) {
            continue; // Reject replacement ID
          }
          if (quizQuestions.some((qq) => qq.id === itemId)) {
            continue; // Reject duplicate ID
          }

          // Reject quiz question if correct index deviates from source question
          const expectedCorrectIdx = sourceIds?.quizCorrectIndexMap?.get(itemId);
          const rawIdx = item.correct_option_index ?? item.correctOptionIndex;
          const returnedIdx = typeof rawIdx === "number" ? Math.floor(rawIdx) : -1;

          if (
            typeof expectedCorrectIdx === "number" &&
            returnedIdx !== expectedCorrectIdx
          ) {
            throw new Error(
              `Quiz question '${itemId}' correct_option_index mismatch: expected ${expectedCorrectIdx}, got ${returnedIdx}`,
            );
          }

          if (returnedIdx >= 0 && returnedIdx < 4) {
            quizQuestions.push({
              id: itemId,
              question: question,
              options: options,
              correct_option_index: returnedIdx,
              explanation: String(item.explanation || "").trim(),
            });
          }
        }
      }
    }
  }

  // Reject translations that omit source items
  if (sourceIds?.actionItemIds && sourceIds.actionItemIds.size > 0) {
    const outputIds = new Set(actionItems.map((a) => a.id));
    for (const srcId of sourceIds.actionItemIds) {
      if (!outputIds.has(srcId)) {
        throw new Error(`Translation omitted action item '${srcId}' from source note`);
      }
    }
  }

  if (sourceIds?.flashcardIds && sourceIds.flashcardIds.size > 0) {
    const outputIds = new Set(flashcards.map((f) => f.id));
    for (const srcId of sourceIds.flashcardIds) {
      if (!outputIds.has(srcId)) {
        throw new Error(`Translation omitted flashcard '${srcId}' from source note`);
      }
    }
  }

  if (sourceIds?.quizQuestionIds && sourceIds.quizQuestionIds.size > 0) {
    const outputIds = new Set(quizQuestions.map((q) => q.id));
    for (const srcId of sourceIds.quizQuestionIds) {
      if (!outputIds.has(srcId)) {
        throw new Error(`Translation omitted quiz question '${srcId}' from source note`);
      }
    }
  }

  const translatedAt =
    typeof obj.translated_at === "string"
      ? obj.translated_at
      : typeof obj.translatedAt === "string"
      ? obj.translatedAt
      : new Date().toISOString();

  const rawCheat = obj.cheat_sheet_markdown ?? obj.cheatSheetMarkdown;

  return {
    target_language: normLang,
    title,
    summary_markdown: summaryMarkdown,
    ...(typeof rawCheat === "string" && rawCheat.trim().length > 0
      ? { cheat_sheet_markdown: rawCheat.trim() }
      : {}),
    key_takeaways: keyTakeaways,
    action_items: actionItems,
    flashcards,
    quiz_questions: quizQuestions,
    translated_at: translatedAt,
  };
}

export async function translateNoteWithGemini(
  note: {
    title: string;
    summary_markdown?: string | null;
    key_takeaways?: string[] | null;
    action_items?: Array<{ id: string; text: string; assignee?: string | null; due_date?: string | null }> | null;
    flashcards?: Array<{ id: string; front: string; back: string }> | null;
    quiz_questions?: Array<{ id: string; question: string; options: string[]; correct_option_index: number; explanation: string }> | null;
  },
  targetLangCode: string,
  apiKey?: string,
): Promise<RawTranslationOutput> {
  const key = apiKey || Deno.env.get("GEMINI_API_KEY");
  if (!key) {
    throw new Error("GEMINI_API_KEY is not configured.");
  }

  const normLang = normalizeLanguageCode(targetLangCode);
  const langName = getLanguageDisplayName(normLang);

  const systemInstruction = buildTranslationSystemInstruction(langName);
  const prompt = buildTranslationUserPrompt(note, normLang, langName);

  const url = `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_TRANSLATE_MODEL}:generateContent?key=${key}`;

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
      maxOutputTokens: 8192,
      ...(GEMINI_TRANSLATE_MODEL.includes("lite") ? {} : { thinkingConfig: { thinkingBudget: 0 } }),
      responseMimeType: "application/json",
      responseSchema: TRANSLATION_BUNDLE_SCHEMA,
    },
  };

  const fallbackModel = getEnv("GEMINI_HEAVY_MODEL", "gemini-3.8-flash");
  const models = [
    { model: GEMINI_TRANSLATE_MODEL, delayMs: 0 },
    { model: GEMINI_TRANSLATE_MODEL, delayMs: 1500 + Math.floor(Math.random() * 300) },
    ...(fallbackModel !== GEMINI_TRANSLATE_MODEL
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
        maxOutputTokens: 8192,
        ...(step.model.includes("gemini-2.5-flash")
          ? { thinkingConfig: { thinkingBudget: 0 } }
          : {}),
        responseMimeType: "application/json",
        responseSchema: TRANSLATION_BUNDLE_SCHEMA,
      },
    };
    const resp = await fetch(stepUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(stepPayload),
      signal: AbortSignal.timeout(45_000),
    });
    if (!resp.ok) {
      if (![503, 429, 500].includes(resp.status) || i === models.length - 1) {
        const errorBody = await resp.text();
        if (resp.status === 429) {
          throw new Error("AI rate limit reached. Please wait a moment and try again.");
        }
        throw new Error(`Gemini translation error (${resp.status}): ${errorBody}`);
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
      `[translate-note] Empty candidate from ${step.model} (finishReason=${candidate?.finishReason ?? "unknown"}); retrying/falling back...`,
    );
  }

  if (!rawText) {
    throw new Error("Empty translation output received from Gemini.");
  }

  const sourceActionIds = new Set<string>();
  const sourceActionMetadataMap = new Map<
    string,
    { assignee?: string; due_date?: string }
  >();
  if (Array.isArray(note.action_items)) {
    for (const a of note.action_items) {
      if (a && typeof a === "object" && (a as Record<string, unknown>).id) {
        const item = a as Record<string, unknown>;
        const aId = String(item.id);
        sourceActionIds.add(aId);
        sourceActionMetadataMap.set(aId, {
          assignee: item.assignee ? String(item.assignee).trim() : undefined,
          due_date: item.due_date || item.dueDate
            ? String(item.due_date || item.dueDate)
            : undefined,
        });
      }
    }
  }
  const sourceFlashcardIds = new Set<string>();
  if (Array.isArray(note.flashcards)) {
    for (const f of note.flashcards) {
      if (f && typeof f === "object" && (f as Record<string, unknown>).id) {
        sourceFlashcardIds.add(String((f as Record<string, unknown>).id));
      }
    }
  }
  const sourceQuizIds = new Set<string>();
  const quizCorrectIndexMap = new Map<string, number>();
  if (Array.isArray(note.quiz_questions)) {
    for (const q of note.quiz_questions) {
      if (q && typeof q === "object" && (q as Record<string, unknown>).id) {
        const qId = String((q as Record<string, unknown>).id);
        sourceQuizIds.add(qId);
        const rawIdx = (q as Record<string, unknown>).correct_option_index ?? (q as Record<string, unknown>).correctOptionIndex;
        if (typeof rawIdx === "number") {
          quizCorrectIndexMap.set(qId, Math.floor(rawIdx));
        }
      }
    }
  }

  const sourceIds: SourceItemIds = {
    actionItemIds: sourceActionIds,
    sourceActionMetadataMap,
    flashcardIds: sourceFlashcardIds,
    quizQuestionIds: sourceQuizIds,
    quizCorrectIndexMap,
    sourceTakeawayCount: Array.isArray(note.key_takeaways)
      ? note.key_takeaways.length
      : 0,
    hasSourceSummary:
      typeof note.summary_markdown === "string" &&
      note.summary_markdown.trim().length > 0,
  };

  const parsed = JSON.parse(rawText);
  return validateTranslationOutput(parsed, normLang, sourceIds);
}
