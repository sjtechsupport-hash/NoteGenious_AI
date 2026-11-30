// validator.ts
// Schema definitions and validation logic for Gemini structured note generation

export interface ActionItem {
  id: string;
  text: string;
  assignee: string | null;
  due_date: string | null;
}

export interface Flashcard {
  id: string;
  front: string;
  back: string;
}

export interface QuizQuestion {
  id: string;
  question: string;
  options: [string, string, string, string];
  correct_option_index: number;
  explanation: string;
}

export interface VisualElement {
  type: "equation" | "graph" | "diagram";
  payload: string;
  caption: string;
  orderIndex: number;
}

export interface StructuredNoteOutput {
  title: string;
  raw_transcript: string;
  original_language_code: string;
  summary_markdown: string;
  cheat_sheet_markdown?: string | null;
  visual_elements?: VisualElement[] | null;
  key_takeaways: string[];
  action_items: ActionItem[];
  flashcards: Flashcard[];
  quiz_questions: QuizQuestion[];
}

export interface ValidationResult {
  valid: boolean;
  errors: string[];
  data?: StructuredNoteOutput;
}

export function validateStructuredNote(data: unknown): ValidationResult {
  const errors: string[] = [];

  if (!data || typeof data !== "object") {
    return { valid: false, errors: ["Output must be a non-null object"] };
  }

  const obj = data as Record<string, unknown>;

  // title
  if (typeof obj.title !== "string" || obj.title.trim().length === 0) {
    errors.push("Field 'title' must be a non-empty string");
  }

  // raw_transcript
  if (typeof obj.raw_transcript !== "string") {
    errors.push("Field 'raw_transcript' must be a string");
  }

  // original_language_code
  if (typeof obj.original_language_code !== "string" || obj.original_language_code.trim().length === 0) {
    errors.push("Field 'original_language_code' must be a non-empty language code string");
  }

  // summary_markdown
  if (typeof obj.summary_markdown !== "string" || obj.summary_markdown.trim().length === 0) {
    errors.push("Field 'summary_markdown' must be a non-empty markdown string");
  }

  // key_takeaways (array of strings, >= 1, clamped to 6)
  if (!Array.isArray(obj.key_takeaways)) {
    errors.push("Field 'key_takeaways' must be an array");
  } else {
    const clampedTakeaways = obj.key_takeaways.slice(0, 6);
    if (clampedTakeaways.length < 1) {
      errors.push("Field 'key_takeaways' must contain at least 1 item");
    }
    for (let i = 0; i < clampedTakeaways.length; i++) {
      if (typeof clampedTakeaways[i] !== "string" || (clampedTakeaways[i] as string).trim().length === 0) {
        errors.push(`key_takeaways[${i}] must be a non-empty string`);
      }
    }
  }

  // action_items (array of objects)
  const validatedActionItems: ActionItem[] = [];
  if (!Array.isArray(obj.action_items)) {
    errors.push("Field 'action_items' must be an array");
  } else {
    for (let i = 0; i < obj.action_items.length; i++) {
      const item = obj.action_items[i];
      if (!item || typeof item !== "object") {
        errors.push(`action_items[${i}] must be an object`);
        continue;
      }
      const itemObj = item as Record<string, unknown>;
      if (typeof itemObj.text !== "string" || itemObj.text.trim().length === 0) {
        errors.push(`action_items[${i}].text must be a non-empty string`);
      }
      if (
        itemObj.assignee !== undefined &&
        itemObj.assignee !== null &&
        typeof itemObj.assignee !== "string"
      ) {
        errors.push(`action_items[${i}].assignee must be a string or null`);
      }
      if (
        itemObj.due_date !== undefined &&
        itemObj.due_date !== null &&
        typeof itemObj.due_date !== "string"
      ) {
        errors.push(`action_items[${i}].due_date must be a string or null`);
      }
      validatedActionItems.push({
        id: typeof itemObj.id === "string" && itemObj.id.trim().length > 0
          ? itemObj.id.trim()
          : crypto.randomUUID(),
        text: typeof itemObj.text === "string" ? itemObj.text.trim() : "",
        assignee: typeof itemObj.assignee === "string" ? itemObj.assignee.trim() : null,
        due_date: typeof itemObj.due_date === "string" ? itemObj.due_date.trim() : null,
      });
    }
  }

  // flashcards (array of objects with front & back, >= 1, clamped to 8)
  const validatedFlashcards: Flashcard[] = [];
  if (!Array.isArray(obj.flashcards)) {
    errors.push("Field 'flashcards' must be an array");
  } else {
    const clampedCards = obj.flashcards.slice(0, 8);
    if (clampedCards.length < 1) {
      errors.push("Field 'flashcards' must contain at least 1 item");
    }
    for (let i = 0; i < clampedCards.length; i++) {
      const card = clampedCards[i];
      if (!card || typeof card !== "object") {
        errors.push(`flashcards[${i}] must be an object`);
        continue;
      }
      const cardObj = card as Record<string, unknown>;
      if (typeof cardObj.front !== "string" || cardObj.front.trim().length === 0) {
        errors.push(`flashcards[${i}].front must be a non-empty string`);
      }
      if (typeof cardObj.back !== "string" || cardObj.back.trim().length === 0) {
        errors.push(`flashcards[${i}].back must be a non-empty string`);
      }
      validatedFlashcards.push({
        id: typeof cardObj.id === "string" && cardObj.id.trim().length > 0
          ? cardObj.id.trim()
          : crypto.randomUUID(),
        front: typeof cardObj.front === "string" ? cardObj.front.trim() : "",
        back: typeof cardObj.back === "string" ? cardObj.back.trim() : "",
      });
    }
  }

  // quiz_questions (array of objects with question, 4 options, correct_option_index 0-3, explanation, >= 1, clamped to 5)
  const validatedQuizzes: QuizQuestion[] = [];
  if (!Array.isArray(obj.quiz_questions)) {
    errors.push("Field 'quiz_questions' must be an array");
  } else {
    const clampedQuizzes = obj.quiz_questions.slice(0, 5);
    if (clampedQuizzes.length < 1) {
      errors.push("Field 'quiz_questions' must contain at least 1 item");
    }
    for (let i = 0; i < clampedQuizzes.length; i++) {
      const q = clampedQuizzes[i];
      if (!q || typeof q !== "object") {
        errors.push(`quiz_questions[${i}] must be an object`);
        continue;
      }
      const qObj = q as Record<string, unknown>;
      if (typeof qObj.question !== "string" || qObj.question.trim().length === 0) {
        errors.push(`quiz_questions[${i}].question must be a non-empty string`);
      }

      if (!Array.isArray(qObj.options) || qObj.options.length !== 4) {
        errors.push(`quiz_questions[${i}].options must be an array of exactly 4 strings`);
      } else {
        const trimmedOptions: string[] = [];
        for (let j = 0; j < 4; j++) {
          if (typeof qObj.options[j] !== "string" || (qObj.options[j] as string).trim().length === 0) {
            errors.push(`quiz_questions[${i}].options[${j}] must be a non-empty string`);
          } else {
            trimmedOptions.push((qObj.options[j] as string).trim());
          }
        }
        if (trimmedOptions.length === 4 && new Set(trimmedOptions).size !== 4) {
          errors.push(`quiz_questions[${i}].options must contain 4 distinct options`);
        }
      }

      const idx = qObj.correct_option_index;
      if (typeof idx !== "number" || !Number.isInteger(idx) || idx < 0 || idx > 3) {
        errors.push(`quiz_questions[${i}].correct_option_index must be an integer between 0 and 3`);
      }

      if (typeof qObj.explanation !== "string" || qObj.explanation.trim().length === 0) {
        errors.push(`quiz_questions[${i}].explanation must be a non-empty string`);
      }

      if (errors.length === 0 && Array.isArray(qObj.options) && qObj.options.length === 4) {
        validatedQuizzes.push({
          id: typeof qObj.id === "string" && qObj.id.trim().length > 0
            ? qObj.id.trim()
            : crypto.randomUUID(),
          question: (qObj.question as string).trim(),
          options: [
            (qObj.options[0] as string).trim(),
            (qObj.options[1] as string).trim(),
            (qObj.options[2] as string).trim(),
            (qObj.options[3] as string).trim(),
          ],
          correct_option_index: idx as number,
          explanation: (qObj.explanation as string).trim(),
        });
      }
    }
  }

  if (errors.length > 0) {
    return { valid: false, errors };
  }

  const validatedVisuals: VisualElement[] = [];
  if (Array.isArray(obj.visual_elements)) {
    for (let i = 0; i < Math.min(obj.visual_elements.length, 5); i++) {
      const v = obj.visual_elements[i];
      if (!v || typeof v !== "object") continue;
      const vObj = v as Record<string, unknown>;
      const vType = vObj.type;
      if (vType !== "equation" && vType !== "graph" && vType !== "diagram") {
        continue;
      }
      const rawPayload = typeof vObj.payload === "string"
        ? vObj.payload.trim()
        : "";
      if (!rawPayload) continue;
      const rawOrder = vObj.order_index ?? vObj.orderIndex ?? i;
      validatedVisuals.push({
        type: vType,
        payload: rawPayload,
        caption: typeof vObj.caption === "string" ? vObj.caption.trim() : "",
        orderIndex: typeof rawOrder === "number" ? rawOrder : i,
      });
    }
  }

  return {
    valid: true,
    errors: [],
    data: {
      title: (obj.title as string).trim(),
      raw_transcript: (obj.raw_transcript as string).trim(),
      original_language_code: (obj.original_language_code as string).trim(),
      summary_markdown: (obj.summary_markdown as string).trim(),
      cheat_sheet_markdown: typeof obj.cheat_sheet_markdown === "string"
        ? obj.cheat_sheet_markdown.trim()
        : null,
      visual_elements: validatedVisuals,
      key_takeaways: (obj.key_takeaways as string[]).slice(0, 6).map((s) => s.trim()),
      action_items: validatedActionItems,
      flashcards: validatedFlashcards,
      quiz_questions: validatedQuizzes,
    },
  };
}
