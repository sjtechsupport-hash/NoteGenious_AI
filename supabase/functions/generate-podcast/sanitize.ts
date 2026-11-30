// sanitize.ts
// Pure input context bounding and TTS-safe script sanitization for generate-podcast.

export const MAX_PROMPT_SUMMARY_CHARS = 5_500;
export const MAX_PROMPT_TAKEAWAYS_CHARS = 1_200;
export const MAX_TTS_SCRIPT_CHARS = 1_650;

const LATEX_SYMBOL_MAP: Record<string, string> = {
  alpha: "alpha",
  beta: "beta",
  gamma: "gamma",
  delta: "delta",
  epsilon: "epsilon",
  zeta: "zeta",
  eta: "eta",
  theta: "theta",
  iota: "iota",
  kappa: "kappa",
  lambda: "lambda",
  mu: "mu",
  nu: "nu",
  xi: "xi",
  pi: "pi",
  rho: "rho",
  sigma: "sigma",
  tau: "tau",
  phi: "phi",
  chi: "chi",
  psi: "psi",
  omega: "omega",
  times: " times ",
  cdot: " times ",
  div: " divided by ",
  pm: " plus or minus ",
  leq: " less than or equal to ",
  le: " less than or equal to ",
  geq: " greater than or equal to ",
  ge: " greater than or equal to ",
  neq: " not equal to ",
  ne: " not equal to ",
  approx: " approximately ",
  equiv: " equivalent to ",
  infty: " infinity ",
  to: " leads to ",
  rightarrow: " leads to ",
  leftarrow: " from ",
  sum: "sum of ",
  prod: "product of ",
  int: "integral of ",
  partial: "partial ",
  nabla: "del ",
};

function stripLatexAndMath(text: string): string {
  return text
    // \frac{a}{b} -> a over b
    .replace(/\\frac\s*\{([^{}]+)\}\s*\{([^{}]+)\}/g, "$1 over $2")
    // \sqrt{x} -> square root of x
    .replace(/\\sqrt\s*\{([^{}]+)\}/g, "square root of $1")
    // Common named LaTeX macros
    .replace(/\\([a-zA-Z]+)\b/g, (_m, cmd: string) => {
      const mapped = LATEX_SYMBOL_MAP[cmd.toLowerCase()];
      return mapped ?? " ";
    })
    // Math delimiters & leftover braces/carets
    .replace(/\$\$?/g, " ")
    .replace(/\\[\[\]()]/g, " ")
    .replace(/[{}^]/g, " ");
}

function replaceMathOperators(text: string): string {
  return text
    .replace(/→|⇒|->/g, " leads to ")
    .replace(/←|<-/g, " from ")
    .replace(/≥|>=/g, " at least ")
    .replace(/≤|<=/g, " at most ")
    .replace(/≠|!=/g, " not equal to ")
    .replace(/≈/g, " approximately ")
    .replace(/×/g, " times ")
    .replace(/÷/g, " divided by ")
    .replace(/∞/g, " infinity ");
}

function truncateAtWordBoundary(text: string, maxChars: number): string {
  if (text.length <= maxChars) return text;
  const slice = text.slice(0, maxChars);
  const lastSpace = slice.lastIndexOf(" ");
  if (lastSpace > Math.floor(maxChars * 0.6)) {
    return slice.slice(0, lastSpace).trim();
  }
  return slice.trim();
}

function truncateAtSentenceBoundary(text: string, maxChars: number): string {
  if (text.length <= maxChars) return text;
  const slice = text.slice(0, maxChars);
  const lastSentenceEnd = Math.max(
    slice.lastIndexOf("."),
    slice.lastIndexOf("।"),
    slice.lastIndexOf("!"),
    slice.lastIndexOf("?"),
  );
  if (lastSentenceEnd > Math.floor(maxChars * 0.55)) {
    return slice.slice(0, lastSentenceEnd + 1).trim();
  }
  return truncateAtWordBoundary(text, maxChars);
}

/**
 * Cleans and bounds raw note fields before building the podcast script prompt so
 * huge PDFs, SVGs, fenced code blocks, URLs, and LaTeX markup never bloat latency.
 */
export function preparePromptNoteContext(input: {
  title: string;
  summary: string;
  takeaways: string;
}): { title: string; summary: string; takeaways: string } {
  const cleanField = (raw: string): string => {
    let s = raw
      // Drop embedded SVGs and HTML/XML tags
      .replace(/<svg[\s\S]*?<\/svg>/gi, " ")
      .replace(/<[^>]+>/g, " ")
      // Replace fenced code blocks so verbose code never stalls script synthesis
      .replace(/```[\s\S]*?```/g, " (code example omitted) ")
      // Unwrap inline code backticks
      .replace(/`([^`]+)`/g, "$1")
      // Remove markdown images and unwrap links
      .replace(/!\[[^\]]*\]\([^)]+\)/g, " ")
      .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
      // Drop raw URLs
      .replace(/https?:\/\/[^\s)>\]]+/gi, " ")
      // Remove markdown table pipes/separators and emphasis
      .replace(/\|/g, " ")
      .replace(/^\s*[-:]{3,}\s*$/gm, " ")
      .replace(/^\s{0,3}#{1,6}\s+/gm, "")
      .replace(/(\*\*|__|~~)/g, "");

    s = stripLatexAndMath(s);
    s = replaceMathOperators(s);

    return s
      .replace(/\p{Extended_Pictographic}/gu, "")
      .replace(/[\uFE0F\u200D]/g, "")
      .replace(/[ \t]+/g, " ")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
  };

  const cleanTitle = truncateAtWordBoundary(cleanField(input.title), 200) ||
    "Study Note";
  const cleanSummary = truncateAtWordBoundary(
    cleanField(input.summary),
    MAX_PROMPT_SUMMARY_CHARS,
  );
  const cleanTakeaways = truncateAtWordBoundary(
    cleanField(input.takeaways),
    MAX_PROMPT_TAKEAWAYS_CHARS,
  );

  return {
    title: cleanTitle,
    summary: cleanSummary,
    takeaways: cleanTakeaways,
  };
}

/**
 * Strips any remaining stage directions, markdown, LaTeX, emojis, or TTS-unsafe
 * symbols from the generated script and caps length cleanly at sentence boundaries.
 */
export function sanitizeScriptForTts(raw: string): string {
  let s = raw
    // Stage directions like [intro], [pause], [music]
    .replace(/\[[^\]]{1,60}\]/g, " ")
    // Speaker labels like "Host:" or "Narrator:" at line starts
    .replace(/^(Host|Speaker|Narrator|AI)\s*:\s*/gim, "")
    // Fenced code markers and XML/HTML tags
    .replace(/```[\s\S]*?```/g, " ")
    .replace(/<[^>]{1,60}>/g, " ")
    .replace(/^\s{0,3}#{1,6}\s+/gm, "")
    .replace(/^\s*[-*•]\s+/gm, "")
    .replace(/(\*\*|__|~~|`)/g, "")
    .replace(/\*{1,2}([^*]+)\*{1,2}/g, "$1")
    .replace(/https?:\/\/[^\s)]+/gi, " ");

  s = stripLatexAndMath(s);
  s = replaceMathOperators(s);

  s = s
    .replace(/\p{Extended_Pictographic}/gu, "")
    .replace(/[\uFE0F\u200D~|<>\\]/g, " ")
    .replace(/[ \t]+/g, " ")
    .replace(/\s+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();

  return truncateAtSentenceBoundary(s, MAX_TTS_SCRIPT_CHARS);
}
