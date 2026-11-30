// languages.ts
// Language normalization and validation for meeting note translation

export const SUPPORTED_LANGUAGES: Record<string, string> = {
  "en": "English",
  "hi": "Hindi (हिंदी)",
  "hi-Latn": "Hinglish (Hindi in Latin script)",
  "mr": "Marathi (मराठी)",
  "ta": "Tamil (தமிழ்)",
  "es": "Spanish (Español)",
  "fr": "French (Français)",
  "de": "German (Deutsch)",
  "ar": "Arabic (العربية)",
  "ja": "Japanese (日本語)",
  "zh": "Chinese (中文)",
  "pt": "Portuguese (Português)",
  "it": "Italian (Italiano)",
  "ru": "Russian (Русский)",
  "ko": "Korean (한국어)",
};

/**
 * Normalizes language codes (e.g. "hi-latn" -> "hi-Latn", "EN" -> "en").
 */
export function normalizeLanguageCode(code: string): string {
  if (!code || typeof code !== "string") {
    return "en";
  }
  const trimmed = code.trim();
  if (trimmed.toLowerCase() === "hi-latn") {
    return "hi-Latn";
  }
  return trimmed.toLowerCase();
}

/**
 * Returns human-readable language display name.
 */
export function getLanguageDisplayName(code: string): string {
  const norm = normalizeLanguageCode(code);
  return SUPPORTED_LANGUAGES[norm] || `Language (${norm})`;
}

/**
 * Validates whether the language code is acceptable (non-empty, standard format).
 */
export function isValidLanguageCode(code: string): boolean {
  if (!code || typeof code !== "string" || code.trim().length < 2) {
    return false;
  }
  const norm = normalizeLanguageCode(code);
  // Matches 2-3 char language code optionally followed by script/region (e.g. "en", "hi", "hi-Latn", "zh-CN")
  return /^[a-z]{2,3}(-[A-Za-z0-9]+)?$/i.test(norm);
}
