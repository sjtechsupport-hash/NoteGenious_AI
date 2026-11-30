// multimodal.ts
// Magic-byte validation for PDF/Images and SSRF-protected YouTube caption extraction.

const ALLOWED_YOUTUBE_HOSTS = new Set([
  "youtube.com",
  "www.youtube.com",
  "m.youtube.com",
  "youtu.be",
]);

export function validatePdfMagicBytes(buf: ArrayBuffer): boolean {
  if (buf.byteLength < 5) return false;
  const bytes = new Uint8Array(buf, 0, 5);
  // %PDF-
  return (
    bytes[0] === 0x25 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x44 &&
    bytes[3] === 0x46 &&
    bytes[4] === 0x2d
  );
}

export function detectImageMimeFromMagicBytes(
  buf: ArrayBuffer,
): "image/jpeg" | "image/png" | "image/webp" | null {
  if (buf.byteLength < 12) return null;
  const b = new Uint8Array(buf, 0, 12);
  // JPEG: FF D8 FF
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) {
    return "image/jpeg";
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (
    b[0] === 0x89 &&
    b[1] === 0x50 &&
    b[2] === 0x4e &&
    b[3] === 0x47 &&
    b[4] === 0x0d &&
    b[5] === 0x0a &&
    b[6] === 0x1a &&
    b[7] === 0x0a
  ) {
    return "image/png";
  }
  // WEBP: RIFF....WEBP
  if (
    b[0] === 0x52 &&
    b[1] === 0x49 &&
    b[2] === 0x46 &&
    b[3] === 0x46 &&
    b[8] === 0x57 &&
    b[9] === 0x45 &&
    b[10] === 0x42 &&
    b[11] === 0x50
  ) {
    return "image/webp";
  }
  return null;
}

export function parseAllowedYouTubeUrl(rawUrl: string): URL | null {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl.trim());
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  if (parsed.username || parsed.password) return null;
  if (parsed.port && parsed.port !== "443") return null;
  const host = parsed.hostname.toLowerCase();
  if (!ALLOWED_YOUTUBE_HOSTS.has(host)) return null;
  return parsed;
}

async function fetchYouTubeSafe(
  initialUrl: URL,
  signal: AbortSignal,
  maxBytes: number,
): Promise<string> {
  let currentUrl = initialUrl;
  for (let hop = 0; hop <= 2; hop++) {
    const resp = await fetch(currentUrl.toString(), {
      method: "GET",
      redirect: "manual",
      headers: {
        "User-Agent": "NoteGeniusAI/1.0",
        Accept: "text/html,application/xml,application/json",
      },
      signal,
    });
    if (resp.status >= 300 && resp.status < 400) {
      const loc = resp.headers.get("location");
      if (!loc) throw new Error("YouTube redirect missing location.");
      const nextUrl = parseAllowedYouTubeUrl(
        new URL(loc, currentUrl).toString(),
      );
      if (!nextUrl) {
        throw new Error("Blocked redirect to non-YouTube host.");
      }
      currentUrl = nextUrl;
      continue;
    }
    if (!resp.ok) {
      throw new Error(`YouTube fetch failed with status ${resp.status}.`);
    }
    const contentLength = Number(resp.headers.get("content-length") || "0");
    if (contentLength > maxBytes) {
      throw new Error("YouTube response exceeded size limit.");
    }
    const buf = await resp.arrayBuffer();
    if (buf.byteLength > maxBytes) {
      throw new Error("YouTube response exceeded size limit.");
    }
    return new TextDecoder().decode(buf);
  }
  throw new Error("Too many YouTube redirects.");
}

function decodeHtmlEntities(input: string): string {
  return input
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&#x27;/g, "'")
    .replace(/\s+/g, " ")
    .trim();
}

export function extractYouTubeVideoId(parsed: URL): string | null {
  const host = parsed.hostname.toLowerCase();
  if (host === "youtu.be") {
    const id = parsed.pathname.replace(/^\/+/, "").split("/")[0];
    return /^[A-Za-z0-9_-]{6,20}$/.test(id) ? id : null;
  }
  const v = parsed.searchParams.get("v");
  if (v && /^[A-Za-z0-9_-]{6,20}$/.test(v)) {
    return v;
  }
  const match = parsed.pathname.match(/^\/(?:shorts|embed|live)\/([A-Za-z0-9_-]{6,20})/);
  return match ? match[1] : null;
}

export function getCanonicalYouTubeUrl(rawUrl: string): string {
  const parsed = parseAllowedYouTubeUrl(rawUrl);
  if (!parsed) {
    throw new Error(
      "Invalid YouTube URL. Only https://youtube.com and https://youtu.be links are allowed.",
    );
  }
  const videoId = extractYouTubeVideoId(parsed);
  if (!videoId) {
    throw new Error("Could not extract a valid YouTube video ID from URL.");
  }
  return `https://www.youtube.com/watch?v=${videoId}`;
}

export async function fetchYouTubeCaptions(rawUrl: string): Promise<{
  transcript: string;
  titleHint?: string;
  canonicalUrl: string;
}> {
  const parsed = parseAllowedYouTubeUrl(rawUrl);
  if (!parsed) {
    throw new Error(
      "Invalid YouTube URL. Only https://youtube.com and https://youtu.be links are allowed.",
    );
  }
  const videoId = extractYouTubeVideoId(parsed);
  if (!videoId) {
    throw new Error("Could not extract a valid YouTube video ID from URL.");
  }
  const canonicalUrl = `https://www.youtube.com/watch?v=${videoId}`;

  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 10000);
  try {
    let playerJson: {
      videoDetails?: { title?: string };
      captions?: {
        playerCaptionsTracklistRenderer?: {
          captionTracks?: Array<{ baseUrl?: string; languageCode?: string }>;
        };
      };
    } | null = null;

    // Tier 1a: YouTube InnerTube ANDROID player API (more resilient from cloud IPs)
    try {
      const itResp = await fetch("https://www.youtube.com/youtubei/v1/player", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "User-Agent": "com.google.android.youtube/20.10.38 (Linux; U; Android 14)",
        },
        body: JSON.stringify({
          context: {
            client: {
              clientName: "ANDROID",
              clientVersion: "20.10.38",
              androidSdkVersion: 34,
            },
          },
          videoId,
        }),
        signal: controller.signal,
      });
      if (itResp.ok) {
        playerJson = await itResp.json();
      } else {
        await itResp.body?.cancel();
      }
    } catch (_) {
      // Fall through to HTML watch-page extraction
    }

    // Tier 1b: HTML watch page fallback
    if (!playerJson?.captions?.playerCaptionsTracklistRenderer?.captionTracks?.length) {
      const html = await fetchYouTubeSafe(parsed, controller.signal, 2 * 1024 * 1024);
      const playerMatch = html.match(
        /ytInitialPlayerResponse\s*=\s*(\{.+?\})\s*;\s*(?:var|<\/script>)/s,
      );
      if (playerMatch) {
        playerJson = JSON.parse(playerMatch[1]);
      }
    }

    const tracks =
      playerJson?.captions?.playerCaptionsTracklistRenderer?.captionTracks;
    if (!Array.isArray(tracks) || tracks.length === 0) {
      throw new Error(
        "This YouTube video does not have captions available.",
      );
    }

    const preferred =
      tracks.find((t) => typeof t.languageCode === "string" && t.languageCode.startsWith("en")) ??
      tracks[0];
    if (!preferred?.baseUrl) {
      throw new Error("This YouTube video does not have a valid caption track.");
    }

    const trackUrl = parseAllowedYouTubeUrl(preferred.baseUrl);
    if (!trackUrl) {
      throw new Error("Blocked non-YouTube caption track URL.");
    }

    const xml = await fetchYouTubeSafe(trackUrl, controller.signal, 1024 * 1024);
    const segments: string[] = [];
    const regex = /<text[^>]*>([\s\S]*?)<\/text>/g;
    let m: RegExpExecArray | null;
    while ((m = regex.exec(xml)) !== null) {
      const cleaned = decodeHtmlEntities(m[1].replace(/<[^>]+>/g, " "));
      if (cleaned) segments.push(cleaned);
    }

    const transcript = segments.join(" ").trim();
    if (!transcript) {
      throw new Error("Extracted YouTube captions were empty.");
    }

    return {
      transcript: transcript.slice(0, 60000),
      titleHint: playerJson?.videoDetails?.title,
      canonicalUrl,
    };
  } finally {
    clearTimeout(timeoutId);
  }
}

export function wrapUntrustedUserContent(content: string): string {
  return `<<<USER_CONTENT_START>>>\n${content}\n<<<USER_CONTENT_END>>>`;
}
