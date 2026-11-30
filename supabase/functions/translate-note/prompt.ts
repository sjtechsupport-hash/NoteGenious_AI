// prompt.ts
// Structured translation schemas and prompts for NoteGenius AI meeting note translations

export const TRANSLATION_BUNDLE_SCHEMA = {
  type: "OBJECT",
  properties: {
    target_language: {
      type: "STRING",
      description: "ISO/BCP-47 code of the translated language.",
    },
    title: {
      type: "STRING",
      description: "Translated meeting or lecture title.",
    },
    summary_markdown: {
      type: "STRING",
      description: "Full markdown executive summary translated into the target language.",
    },
    cheat_sheet_markdown: {
      type: "STRING",
      nullable: true,
      description: "Exam cheat sheet markdown translated into the target language while preserving LaTeX formulas ($...$, $$...$$).",
    },
    key_takeaways: {
      type: "ARRAY",
      items: { type: "STRING" },
      description: "Translate each key takeaway from the source note in exact order. Do not omit or add any takeaways.",
    },
    action_items: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          id: { type: "STRING" },
          text: { type: "STRING" },
          assignee: { type: "STRING" },
          due_date: { type: "STRING" },
        },
        required: ["id", "text"],
      },
      description: "Action items with translated task text and preserved IDs.",
    },
    flashcards: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          id: { type: "STRING" },
          front: { type: "STRING" },
          back: { type: "STRING" },
        },
        required: ["id", "front", "back"],
      },
      description: "Flashcards with translated front and back and preserved IDs.",
    },
    quiz_questions: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          id: { type: "STRING" },
          question: { type: "STRING" },
          options: {
            type: "ARRAY",
            items: { type: "STRING" },
          },
          correct_option_index: { type: "INTEGER" },
          explanation: { type: "STRING" },
        },
        required: ["id", "question", "options", "correct_option_index", "explanation"],
      },
      description: "Multiple choice quiz questions with translated options and preserved IDs. Options must remain in their exact source order (0 to 3) without reordering, and correct_option_index must match the source question index exactly.",
    },
    translated_at: {
      type: "STRING",
      description: "ISO 8601 timestamp of translation.",
    },
  },
  required: [
    "target_language",
    "title",
    "summary_markdown",
    "key_takeaways",
    "action_items",
    "flashcards",
    "quiz_questions",
    "translated_at",
  ],
};

export function buildTranslationSystemInstruction(targetLangName: string): string {
  return [
    `You are NoteGenius AI, an elite multilingual translator and synthesis specialist.`,
    `Your task is to translate and adapt note study materials into ${targetLangName}.`,
    `CRITICAL RULES:`,
    `1. Target Language: Every string in title, summary_markdown, cheat_sheet_markdown, key_takeaways, action_items.text, flashcards, and quiz_questions MUST be fluently translated into ${targetLangName}.`,
    `2. Hinglish Specification: If target language is Hinglish (Hindi in Latin script), use natural, conversational Hindi written in Latin English characters mixed with English technical terms (e.g. "Meeting mein discuss kiya ki caching layer optimize karni padegi").`,
    `3. ID & Math Preservation: Strictly PRESERVE all existing item IDs for action items, flashcards, and quiz questions, and preserve all LaTeX math formulas ($...$, $$...$$) verbatim.`,
    `4. Quiz Accuracy: Each quiz question MUST have exactly 4 options. The correct_option_index (0-3) must correspond to the translated correct answer. Translate explanations fully.`,
    `5. Markdown Formatting: Preserve headers (##, ###), bullet points, and bold text in summary_markdown.`,
  ].join("\n");
}

export function buildTranslationUserPrompt(
  note: {
    title: string;
    summary_markdown?: string | null;
    cheat_sheet_markdown?: string | null;
    key_takeaways?: string[] | null;
    action_items?: Array<{ id: string; text: string; assignee?: string | null; due_date?: string | null }> | null;
    flashcards?: Array<{ id: string; front: string; back: string }> | null;
    quiz_questions?: Array<{ id: string; question: string; options: string[]; correct_option_index: number; explanation: string }> | null;
  },
  targetLangCode: string,
  targetLangName: string,
): string {
  return [
    `Please translate the following note materials into ${targetLangName} (code: ${targetLangCode}).`,
    `Target Language Code: ${targetLangCode}`,
    `Original Note Content:`,
    JSON.stringify(
      {
        title: note.title,
        summary_markdown: note.summary_markdown || "",
        cheat_sheet_markdown: note.cheat_sheet_markdown || null,
        key_takeaways: note.key_takeaways || [],
        action_items: note.action_items || [],
        flashcards: note.flashcards || [],
        quiz_questions: note.quiz_questions || [],
      },
      null,
      2,
    ),
    `Ensure the output conforms exactly to the structured JSON schema.`,
  ].join("\n\n");
}
