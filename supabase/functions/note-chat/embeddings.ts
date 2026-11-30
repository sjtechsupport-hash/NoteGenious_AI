// embeddings.ts
// Note chunking, Gemini text-embedding generation, cosine similarity, and top-K source retrieval

export interface NoteChunk {
  id: string;
  section: string;
  text: string;
  embedding?: number[];
  score?: number;
}

/**
 * Splits structured note components into discrete contextual chunks for retrieval.
 */
export function chunkNote(note: {
  title: string;
  summary_markdown?: string | null;
  key_takeaways?: string[] | null;
  action_items?: Array<{ text: string; assignee?: string | null }> | null;
  raw_transcript?: string | null;
  flashcards?: Array<{ front: string; back: string }> | null;
  quiz_questions?: Array<{ question: string; explanation?: string | null }> | null;
}): NoteChunk[] {
  const chunks: NoteChunk[] = [];

  if (note.title && note.title.trim().length > 0) {
    chunks.push({
      id: "chunk-title",
      section: "Title",
      text: `Title: ${note.title.trim()}`,
    });
  }

  if (note.summary_markdown && note.summary_markdown.trim().length > 0) {
    chunks.push({
      id: "chunk-summary",
      section: "Summary",
      text: `Summary:\n${note.summary_markdown.trim()}`,
    });
  }

  if (Array.isArray(note.key_takeaways)) {
    note.key_takeaways.forEach((takeaway, idx) => {
      if (takeaway && takeaway.trim().length > 0) {
        chunks.push({
          id: `chunk-takeaway-${idx + 1}`,
          section: "Key Takeaways",
          text: `Key Takeaway ${idx + 1}: ${takeaway.trim()}`,
        });
      }
    });
  }

  if (Array.isArray(note.action_items)) {
    note.action_items.forEach((item, idx) => {
      if (item && item.text && item.text.trim().length > 0) {
        const assignee = item.assignee ? ` (Assignee: ${item.assignee.trim()})` : "";
        chunks.push({
          id: `chunk-action-${idx + 1}`,
          section: "Action Items",
          text: `Action Item ${idx + 1}: ${item.text.trim()}${assignee}`,
        });
      }
    });
  }

  if (note.raw_transcript && note.raw_transcript.trim().length > 0) {
    const paragraphs = note.raw_transcript
      .split(/\n\n+/)
      .map((p) => p.trim())
      .filter((p) => p.length > 0);

    const chunkSize = 800;
    paragraphs.forEach((p, idx) => {
      if (p.length <= chunkSize) {
        chunks.push({
          id: `chunk-transcript-${idx + 1}`,
          section: "Transcript",
          text: `Transcript Excerpt ${idx + 1}: ${p}`,
        });
      } else {
        let part = 1;
        for (let i = 0; i < p.length; i += chunkSize) {
          chunks.push({
            id: `chunk-transcript-${idx + 1}-part-${part}`,
            section: "Transcript",
            text: `Transcript Excerpt ${idx + 1} (Part ${part}): ${p.slice(i, i + chunkSize)}`,
          });
          part++;
        }
      }
    });
  }

  if (Array.isArray(note.flashcards)) {
    note.flashcards.forEach((card, idx) => {
      if (card && card.front && card.back) {
        chunks.push({
          id: `chunk-card-${idx + 1}`,
          section: "Flashcards",
          text: `Flashcard: ${card.front} -> ${card.back}`,
        });
      }
    });
  }

  return chunks;
}

/**
 * Computes cosine similarity between two numeric vectors.
 * Returns 0 if either vector has zero magnitude or unequal dimensions.
 */
export function cosineSimilarity(vecA: number[], vecB: number[]): number {
  if (!vecA || !vecB || vecA.length === 0 || vecB.length === 0 || vecA.length !== vecB.length) {
    return 0;
  }

  let dotProduct = 0;
  let normA = 0;
  let normB = 0;

  for (let i = 0; i < vecA.length; i++) {
    dotProduct += vecA[i] * vecB[i];
    normA += vecA[i] * vecA[i];
    normB += vecB[i] * vecB[i];
  }

  const magnitude = Math.sqrt(normA) * Math.sqrt(normB);
  if (magnitude === 0) return 0;
  return dotProduct / magnitude;
}

/**
 * Deterministic bag-of-words token vectorizer used as reliable offline fallback.
 * Uses Unicode-aware tokenization to support non-Latin scripts (e.g. Devanagari, CJK, Cyrillic, Arabic).
 */
export function fallbackTokenVector(text: string, dimensions = 64): number[] {
  // Matches individual CJK ideographs/syllabaries, and continuous words for alphabetic/syllabic scripts
  // Excludes CJK scripts from the continuous word branch so mixed strings (e.g. "CPU猫") properly separate CJK unigrams
  const words =
    text.toLowerCase().match(
      /\p{Script=Han}|\p{Script=Hiragana}|\p{Script=Katakana}|[^\s\p{P}\p{S}\p{Z}\p{C}\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]+/gu,
    ) || [];
  const vector = new Array(dimensions).fill(0);

  for (const word of words) {
    let hash = 0;
    for (let i = 0; i < word.length; i++) {
      hash = (hash << 5) - hash + word.charCodeAt(i);
      hash |= 0;
    }
    const bucket = Math.abs(hash) % dimensions;
    vector[bucket] += 1;
  }

  let norm = 0;
  for (let i = 0; i < dimensions; i++) {
    norm += vector[i] * vector[i];
  }
  const mag = Math.sqrt(norm);
  if (mag > 0) {
    for (let i = 0; i < dimensions; i++) {
      vector[i] /= mag;
    }
  }
  return vector;
}

function getEmbeddingModel(): string {
  try {
    return Deno.env.get("GEMINI_EMBEDDING_MODEL") || "gemini-embedding-001";
  } catch {
    return "gemini-embedding-001";
  }
}

/**
 * Generates an embedding vector using Gemini text embedding (gemini-embedding-001),
 * or falls back to token vectorizer on network failure or absent key.
 */
export async function generateEmbedding(
  text: string,
  apiKey?: string,
): Promise<number[]> {
  if (!apiKey || apiKey.trim().length === 0) {
    return fallbackTokenVector(text);
  }

  try {
    const model = getEmbeddingModel();
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:embedContent?key=${apiKey}`;
    const res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        model: `models/${model}`,
        content: {
          parts: [{ text }],
        },
      }),
      signal: AbortSignal.timeout(15_000),
    });

    if (!res.ok) {
      await res.body?.cancel();
      return fallbackTokenVector(text);
    }

    const data = await res.json();
    if (data?.embedding?.values && Array.isArray(data.embedding.values)) {
      return data.embedding.values as number[];
    }
    return fallbackTokenVector(text);
  } catch (_err) {
    return fallbackTokenVector(text);
  }
}

/**
 * Ranks chunks by cosine similarity to the question embedding and returns top-K.
 */
export function rankChunks(
  questionEmbedding: number[],
  chunks: NoteChunk[],
  topK = 4,
): NoteChunk[] {
  const scored = chunks.map((chunk) => {
    const score = chunk.embedding
      ? cosineSimilarity(questionEmbedding, chunk.embedding)
      : 0;
    return { ...chunk, score };
  });

  scored.sort((a, b) => (b.score ?? 0) - (a.score ?? 0));
  return scored.slice(0, topK);
}
