// prompt.ts
// Prompt engineering, schema contracts, and repair templates for NoteGenius AI

export const GEMINI_NOTE_RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    title: {
      type: "STRING",
      description: "Concise, descriptive title for the audio recording in the requested target language.",
    },
    raw_transcript: {
      type: "STRING",
      description: "EXACT, verbatim transcript of what was spoken in the original audio. Do NOT translate this field. Preserve natural code-switching (e.g. Hinglish, Spanglish) exactly as spoken.",
    },
    original_language_code: {
      type: "STRING",
      description: "BCP-47 language tag of the spoken audio (e.g., 'en', 'hi', 'hi-Latn', 'es', 'fr', 'mr', 'ta').",
    },
    summary_markdown: {
      type: "STRING",
      description: "Comprehensive executive summary in structured GitHub Flavored Markdown (with headings, bold highlights, and lists) in the requested target language.",
    },
    cheat_sheet_markdown: {
      type: "STRING",
      nullable: true,
      description: "Concise high-yield Exam Cheat Sheet in GitHub Flavored Markdown (formulas, key rules, mnemonics, common traps) in the requested target language.",
    },
    key_takeaways: {
      type: "ARRAY",
      items: { type: "STRING" },
      description: "Array of 3 to 6 high-level key takeaways in the requested target language.",
    },
    action_items: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          text: { type: "STRING", description: "Actionable task or follow-up item." },
          assignee: { type: "STRING", nullable: true, description: "Name of the person assigned or null." },
          due_date: { type: "STRING", nullable: true, description: "Mentioned deadline/date or null." },
        },
        required: ["text"],
      },
      description: "Explicit or implied tasks, assignments, or next steps in the requested target language.",
    },
    flashcards: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          front: { type: "STRING", description: "Prompt, question, or key concept." },
          back: { type: "STRING", description: "Detailed answer, definition, or explanation." },
        },
        required: ["front", "back"],
      },
      description: "Array of 3 to 8 study flashcards in the requested target language.",
    },
    quiz_questions: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          question: { type: "STRING", description: "Concept test question." },
          options: {
            type: "ARRAY",
            items: { type: "STRING" },
            description: "Array of exactly 4 distinct multiple-choice answer options.",
          },
          correct_option_index: {
            type: "INTEGER",
            description: "0-based index of the correct option (0, 1, 2, or 3).",
          },
          explanation: {
            type: "STRING",
            description: "Pedagogical explanation of why this option is correct.",
          },
        },
        required: ["question", "options", "correct_option_index", "explanation"],
      },
      description: "Array of 3 to 5 multiple-choice questions testing comprehension in the target language.",
    },
    visual_elements: {
      type: "ARRAY",
      nullable: true,
      description: "Optional 0 to 3 visual study aids (equation, graph, or diagram) that clarify core concepts.",
      items: {
        type: "OBJECT",
        properties: {
          type: { type: "STRING", enum: ["equation", "graph", "diagram"] },
          payload: {
            type: "STRING",
            description: "LaTeX string for equation, JSON string for graph, or clean inline SVG for diagram.",
          },
          caption: { type: "STRING", nullable: true },
          order_index: { type: "INTEGER", nullable: true },
        },
        required: ["type", "payload"],
      },
    },
  },
  required: [
    "title",
    "raw_transcript",
    "original_language_code",
    "summary_markdown",
    "key_takeaways",
    "action_items",
    "flashcards",
    "quiz_questions",
  ],
};

export function buildSystemInstruction(): string {
  return [
    "You are NoteGenius AI, an expert multilingual academic and corporate note-taking and study engine.",
    "Your objective is to ingest audio recordings of lectures, meetings, and conversations, transcribe them faithfully, and produce comprehensive study materials.",
    "",
    "CRITICAL ENGINE RULES:",
    "1. VERBATIM TRANSCRIPT PURITY:",
    "   - 'raw_transcript' MUST contain the exact spoken words in the ORIGINAL language.",
    "   - NEVER translate the 'raw_transcript' field into another language.",
    "   - Preserve natural code-switching verbatim (for instance, Hinglish phrases like 'aaj hum quarterly goals discuss karenge' must NOT be translated or converted to formal Hindi/English).",
    "",
    "2. TARGET LANGUAGE SYNTHESIS:",
    "   - If target_language is 'Auto' (or unset): Detect the primary language spoken in the audio and generate title, summary_markdown, key_takeaways, action_items, flashcards, and quiz_questions in that same language.",
    "   - If target_language is specified (e.g., 'English', 'Hindi', 'Spanish', etc.): Generate title, summary_markdown, key_takeaways, action_items, flashcards, and quiz_questions in that requested language, regardless of what was spoken.",
    "",
    "3. HIGH-UTILITY ADAPTIVE PEDAGOGY:",
    "   - Adapt depth to input richness:",
    "     * Short memos (< ~120 words): keep 'summary_markdown' crisp, direct, and factual with zero padding.",
    "     * Substantial Topics, Audio, YouTube, PDF, or Photo inputs: structure 'summary_markdown' with clear subheadings (##), **bold** key terms, 1 intuitive example or analogy, Markdown comparison tables where relevant, and a crisp '**Exam Tip / Common Mistake**' callout.",
    "   - 'cheat_sheet_markdown' MUST be a strictly distinct, high-density 1-Page Exam Cheat Sheet (formulas, rules, mnemonics, quick-recall bullets) — NEVER copy-paste 'summary_markdown'.",
    "   - 'key_takeaways' should contain 3 to 6 high-value insights.",
    "   - 'action_items' should capture any tasks or follow-ups mentioned.",
    "   - 'flashcards' should contain 5 to 8 clear front/back cards for substantial inputs (at least 1 for short memos).",
    "   - 'quiz_questions' should contain 5 conceptual MCQs for substantial inputs (at least 1 for short memos). Each question MUST have EXACTLY 4 options, correct_option_index in 0..3, and a thorough explanation.",
    "   - 'visual_elements' (optional, 0 to 3 items): include a LaTeX 'equation', numeric 'graph' (line/bar/pie with data_points), or clean inline SVG 'diagram' (no scripts/external refs) when helpful for learning.",
    "",
    "Output strictly valid JSON matching the provided schema.",
  ].join("\n");
}

export function buildUserPrompt(targetLanguage: string): string {
  const normalizedLang = targetLanguage.trim() || "Auto";
  return [
    `Please process this attached audio recording.`,
    `Requested Target Output Language: "${normalizedLang}"`,
    ``,
    `Remember:`,
    `- 'raw_transcript' must remain in the verbatim original spoken language (preserve code-switching like Hinglish).`,
    `- All other fields (title, summary_markdown, key_takeaways, action_items, flashcards, quiz_questions) must be synthesized in "${normalizedLang}".`,
  ].join("\n");
}

export function buildRepairPrompt(failedJson: string, errors: string[]): string {
  return [
    `Your previous response failed validation with the following errors:`,
    ...errors.map((e) => `- ${e}`),
    ``,
    `Here is the invalid JSON output you provided:`,
    failedJson,
    ``,
    `Please repair this JSON so that all fields strictly comply with the schema:`,
    `- Ensure 'raw_transcript' preserves the original verbatim audio without translation.`,
    `- Ensure 'key_takeaways' contains between 3 and 6 concise takeaways.`,
    `- Ensure 'flashcards' contains between 3 and 8 flashcards with non-empty 'front' and 'back'.`,
    `- Ensure 'quiz_questions' contains between 3 and 5 questions, each with EXACTLY 4 distinct non-empty string options, 'correct_option_index' between 0 and 3, and explanation.`,
    `Return ONLY the valid corrected JSON.`,
  ].join("\n");
}
