// Runtime guards for AI-generated text fields. The Rails planner asks for a
// narrow schema, but model output can occasionally nest styled objects in text
// positions. These helpers keep React from receiving plain objects as children.
import { TextOverlay, TextSegment } from "./types";

type UnknownRecord = Record<string, unknown>;

const DEFAULT_OVERLAY_STYLE = "bold_white" as TextOverlay["style"];
const DEFAULT_OVERLAY_POSITION = "bottom_center" as TextOverlay["position"];

export const normalizeTextOverlay = (
  overlay: TextOverlay | TextOverlay[] | null | undefined
): TextOverlay | undefined => {
  if (!overlay) return undefined;

  const selected = Array.isArray(overlay) ? overlay[0] : overlay;
  if (!isRecord(selected)) return undefined;

  const overlayText = selected.text as unknown;
  const nestedTextObject = isRecord(overlayText) ? overlayText : undefined;

  return {
    ...(selected as TextOverlay),
    text: normalizeTextValue(overlayText),
    style: normalizeOverlayStyle(nestedTextObject?.style ?? selected.style),
    position: normalizeOverlayPosition(nestedTextObject?.position ?? selected.position),
  };
};

export const normalizeTextValue = (value: unknown): string | TextSegment[] => {
  if (Array.isArray(value)) {
    return value.map(normalizeTextSegment).filter((segment) => segment.text.length > 0);
  }

  return renderableText(value);
};

export const renderableText = (value: unknown): string => {
  if (value === null || value === undefined) return "";
  if (typeof value === "string") return value;
  if (typeof value === "number" || typeof value === "boolean") return String(value);

  if (Array.isArray(value)) {
    return value.map(renderableText).filter(Boolean).join(" ");
  }

  if (isRecord(value)) {
    return renderableText(value.text ?? value.content ?? value.label ?? value.value ?? "");
  }

  return String(value);
};

const normalizeTextSegment = (segment: unknown): TextSegment => {
  if (!isRecord(segment)) {
    return { text: renderableText(segment), style: DEFAULT_OVERLAY_STYLE };
  }

  const nestedTextObject = isRecord(segment.text) ? segment.text : undefined;

  return {
    text: renderableText(segment.text),
    style: normalizeOverlayStyle(segment.style ?? nestedTextObject?.style),
  };
};

const normalizeOverlayStyle = (style: unknown): TextOverlay["style"] =>
  (typeof style === "string" && style.length > 0 ? style : DEFAULT_OVERLAY_STYLE) as TextOverlay["style"];

const normalizeOverlayPosition = (position: unknown): TextOverlay["position"] =>
  (typeof position === "string" && position.length > 0 ? position : DEFAULT_OVERLAY_POSITION) as TextOverlay["position"];

const isRecord = (value: unknown): value is UnknownRecord =>
  typeof value === "object" && value !== null && !Array.isArray(value);
