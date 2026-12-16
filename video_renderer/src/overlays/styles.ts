// Platform-specific text overlay styles. Each style defines font, size, weight,
// color, optional container (background pill/box/border), and text shadow.
// The AI planner picks a style per overlay; the TextOverlay component applies it.
//
// Design reference: Xiaohongshu / Douyin cover text — massive bold type,
// heavy outline via multi-layer shadow (NOT -webkit-text-stroke, which eats
// into the fill color on dense glyphs like Chinese characters). These styles
// are language-agnostic and work for Chinese, English, Arabic, etc.
import React from "react";

export interface TextStyleResult {
  text: React.CSSProperties;
  container?: React.CSSProperties;
  textShadow?: string; // defaults to heavy outline shadow if omitted
}

const CJK_DISPLAY_FONT =
  "'Noto Sans SC', 'Source Han Sans SC', 'PingFang SC', 'Hiragino Sans GB', " +
  "'Microsoft YaHei', 'SimHei', 'Heiti SC', 'Arial Unicode MS', 'Inter', sans-serif";

const CJK_SERIF_FONT =
  "'Noto Serif SC', 'Source Han Serif SC', 'Songti SC', 'STSong', Georgia, serif";

const LATIN_DISPLAY_FONT = "'Inter', 'Helvetica Neue', sans-serif";

// Heavy multi-layer shadow that creates a thick outline effect WITHOUT eating
// into the glyph fill. Each offset covers a direction so the outline is even.
const HEAVY_OUTLINE = [
  // Dense inner ring keeps Chinese strokes crisp.
  "2px 0 0 rgba(0,0,0,0.96)",
  "-2px 0 0 rgba(0,0,0,0.96)",
  "0 2px 0 rgba(0,0,0,0.96)",
  "0 -2px 0 rgba(0,0,0,0.96)",
  "2px 2px 0 rgba(0,0,0,0.96)",
  "-2px -2px 0 rgba(0,0,0,0.96)",
  "2px -2px 0 rgba(0,0,0,0.96)",
  "-2px 2px 0 rgba(0,0,0,0.96)",
  // Outer ring gives the Xiaohongshu cover-style thick black border.
  "5px 0 0 rgba(0,0,0,0.96)",
  "-5px 0 0 rgba(0,0,0,0.96)",
  "0 5px 0 rgba(0,0,0,0.96)",
  "0 -5px 0 rgba(0,0,0,0.96)",
  "4px 4px 0 rgba(0,0,0,0.96)",
  "-4px -4px 0 rgba(0,0,0,0.96)",
  "4px -4px 0 rgba(0,0,0,0.96)",
  "-4px 4px 0 rgba(0,0,0,0.96)",
  // Soft shadow behind for separation from bright, busy photos.
  "0 8px 18px rgba(0,0,0,0.58)",
].join(", ");

export const DEFAULT_TEXT_SHADOW = HEAVY_OUTLINE;

// Thinner outline for label/subtitle text
const MEDIUM_OUTLINE = [
  "2px 0 0 rgba(0,0,0,0.92)",
  "-2px 0 0 rgba(0,0,0,0.92)",
  "0 2px 0 rgba(0,0,0,0.92)",
  "0 -2px 0 rgba(0,0,0,0.92)",
  "2px 2px 0 rgba(0,0,0,0.92)",
  "-2px -2px 0 rgba(0,0,0,0.92)",
  "2px -2px 0 rgba(0,0,0,0.92)",
  "-2px 2px 0 rgba(0,0,0,0.92)",
  "4px 0 0 rgba(0,0,0,0.88)",
  "-4px 0 0 rgba(0,0,0,0.88)",
  "0 4px 0 rgba(0,0,0,0.88)",
  "0 -4px 0 rgba(0,0,0,0.88)",
  "0 6px 14px rgba(0,0,0,0.5)",
].join(", ");

const LIGHT_SHADOW = "0 2px 8px rgba(0,0,0,0.6)";

export function getTextStyle(style: string): TextStyleResult {
  switch (style) {
    // ── Hero / title styles — massive, screen-filling ─────────────────

    // Big bold white text
    case "bold_white":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 90,
          fontWeight: 950,
          color: "#ffffff",
          letterSpacing: 2,
          lineHeight: 1.15,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // Bold red title — urgent, attention-grabbing
    case "bold_red":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 90,
          fontWeight: 950,
          color: "#ff3333",
          letterSpacing: 2,
          lineHeight: 1.15,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // Bold yellow title — bright, energetic, eye-catching
    case "bold_yellow":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 92,
          fontWeight: 950,
          color: "#ffe43b",
          letterSpacing: 2,
          lineHeight: 1.15,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // Xiaohongshu-style cover text — thick yellow Chinese type with a
    // heavy black border, matching high-contrast RED cover thumbnails.
    case "xhs_cover_yellow":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 96,
          fontWeight: 950,
          color: "#ffe44a",
          letterSpacing: 1,
          lineHeight: 1.08,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // Bold cyan title — fresh, modern, techy
    case "bold_cyan":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 90,
          fontWeight: 950,
          color: "#3bffe4",
          letterSpacing: 2,
          lineHeight: 1.15,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // Bold coral/orange title — warm, food, lifestyle
    case "bold_coral":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 90,
          fontWeight: 950,
          color: "#ff7b54",
          letterSpacing: 2,
          lineHeight: 1.15,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // ── Label / subtitle styles — smaller supporting text ─────────────

    // White label
    case "label_white":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 58,
          fontWeight: 900,
          color: "#ffffff",
          letterSpacing: 1,
          lineHeight: 1.2,
        },
        textShadow: MEDIUM_OUTLINE,
      };

    // Yellow label — pairs well with white or red titles
    case "label_yellow":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 58,
          fontWeight: 900,
          color: "#ffe43b",
          letterSpacing: 1,
          lineHeight: 1.2,
        },
        textShadow: MEDIUM_OUTLINE,
      };

    // Cyan label — pairs well with white or red titles
    case "label_cyan":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 58,
          fontWeight: 900,
          color: "#3bffe4",
          letterSpacing: 1,
          lineHeight: 1.2,
        },
        textShadow: MEDIUM_OUTLINE,
      };

    // ── Special text treatments ───────────────────────────────────────

    // Giant uppercase hook text — TikTok / Reels first-frame
    case "hook_uppercase":
      return {
        text: {
          fontFamily: LATIN_DISPLAY_FONT,
          fontSize: 80,
          fontWeight: 900,
          color: "#ffffff",
          letterSpacing: -1,
          lineHeight: 1.1,
          textTransform: "uppercase" as const,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // Minimal — clean, understated, still readable
    case "minimal":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 44,
          fontWeight: 850,
          color: "#ffffff",
          letterSpacing: 0.5,
          lineHeight: 1.3,
        },
        textShadow: MEDIUM_OUTLINE,
      };

    // Outlined stroke text — hollow letters with thick white border.
    // This is the ONE style that intentionally uses -webkit-text-stroke
    // since the fill is transparent (no color to eat into).
    case "stroke_bold":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 80,
          fontWeight: 900,
          color: "transparent",
          letterSpacing: -0.5,
          lineHeight: 1.15,
          WebkitTextStroke: "5px #ffffff",
        } as React.CSSProperties,
        textShadow: "0 4px 16px rgba(0,0,0,0.5)",
      };

    // Serif font, warm gold — upscale/elegant businesses
    case "serif_elegant":
      return {
        text: {
          fontFamily: CJK_SERIF_FONT,
          fontSize: 76,
          fontWeight: 900,
          color: "#ffe8c2",
          letterSpacing: 3,
          lineHeight: 1.2,
        },
        textShadow: HEAVY_OUTLINE,
      };

    // ── Container styles — text on colored backgrounds ────────────────

    // Red highlight bar — classic "key phrase" look
    case "bar_red":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 52,
          fontWeight: 900,
          color: "#ffffff",
          letterSpacing: 2,
          lineHeight: 1.2,
        },
        container: {
          background: "linear-gradient(135deg, #ff3b3b, #e02020)",
          borderRadius: 8,
          padding: "16px 36px",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.4)",
        },
        textShadow: "0 2px 4px rgba(0,0,0,0.3)",
      };

    // Yellow highlight bar — cheerful, promotional
    case "bar_yellow":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 52,
          fontWeight: 900,
          color: "#1a1a1a",
          letterSpacing: 2,
          lineHeight: 1.2,
        },
        container: {
          background: "linear-gradient(135deg, #ffe43b, #ffc800)",
          borderRadius: 8,
          padding: "16px 36px",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.4)",
        },
        textShadow: "none",
      };

    // Dark semi-transparent bar — high contrast on any photo
    case "bar_dark":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 52,
          fontWeight: 800,
          color: "#ffffff",
          letterSpacing: 0.5,
          lineHeight: 1.2,
        },
        container: {
          background: "rgba(0, 0, 0, 0.75)",
          borderRadius: 8,
          padding: "16px 36px",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.3)",
        },
        textShadow: "none",
      };

    // Pastel pink box — beauty, cute aesthetic
    case "box_pink":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 50,
          fontWeight: 900,
          color: "#3d1010",
          letterSpacing: 1,
          lineHeight: 1.2,
        },
        container: {
          background: "linear-gradient(135deg, #ffb8b8, #ff8fa0)",
          borderRadius: 12,
          padding: "20px 36px",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.3)",
        },
        textShadow: "none",
      };

    // Cream/beige box — cafe, bakery, warm tone
    case "box_cream":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 50,
          fontWeight: 900,
          color: "#4a2c0a",
          letterSpacing: 1,
          lineHeight: 1.2,
        },
        container: {
          background: "linear-gradient(135deg, #fff3d6, #ffe4a8)",
          borderRadius: 12,
          padding: "20px 36px",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.3)",
        },
        textShadow: "none",
      };

    // Mint box — fresh, health, nature
    case "box_mint":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 50,
          fontWeight: 900,
          color: "#0d3028",
          letterSpacing: 1,
          lineHeight: 1.2,
        },
        container: {
          background: "linear-gradient(135deg, #b8f0d8, #7de8b8)",
          borderRadius: 12,
          padding: "20px 36px",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.3)",
        },
        textShadow: "none",
      };

    // White border frame on semi-dark backdrop — editorial
    case "outline_white":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 56,
          fontWeight: 800,
          color: "#ffffff",
          letterSpacing: 0.5,
          lineHeight: 1.2,
        },
        container: {
          border: "4px solid #ffffff",
          borderRadius: 8,
          padding: "18px 32px",
          background: "rgba(0, 0, 0, 0.35)",
          display: "inline-block",
          boxShadow: "0 4px 20px rgba(0,0,0,0.3)",
        },
        textShadow: LIGHT_SHADOW,
      };

    // Yellow text on red underline — attention-grabbing subtitle
    case "highlight_underline":
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 60,
          fontWeight: 900,
          color: "#ffe43b",
          letterSpacing: 2,
          lineHeight: 1.2,
        },
        container: {
          borderBottom: "6px solid #ff3b3b",
          paddingBottom: 10,
          display: "inline-block",
        },
        textShadow: HEAVY_OUTLINE,
      };

    default:
      return {
        text: {
          fontFamily: CJK_DISPLAY_FONT,
          fontSize: 56,
          fontWeight: 800,
          color: "#ffffff",
          lineHeight: 1.2,
        },
        textShadow: HEAVY_OUTLINE,
      };
  }
}
