// Animated text overlay on slides. Supports both single-style text (plain string)
// and multi-segment text (array of {text, style} objects for mixed colors/sizes).
// Styles can include optional container backgrounds (pills, boxes, borders)
// via the TextStyleResult structure from styles.ts.
import { interpolate, useCurrentFrame } from "remotion";
import { TextOverlay as TextOverlaySpec, TextSegment } from "../types";
import { DEFAULT_TEXT_SHADOW, getTextStyle, TextStyleResult } from "./styles";
import { normalizeTextOverlay, normalizeTextValue, renderableText } from "../textNormalization";

interface TextOverlayProps {
  overlay: TextOverlaySpec;
  durationSec: number;
}

export const TextOverlay: React.FC<TextOverlayProps> = ({
  overlay,
  durationSec,
}) => {
  const frame = useCurrentFrame();
  const normalizedOverlay = normalizeTextOverlay(overlay) || overlay;
  const normalizedText = normalizeTextValue(normalizedOverlay.text);

  // Animate in: slide up + fade in over 0.5s
  const animationProgress = interpolate(frame, [5, 20], [0, 1], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });

  const translateY = interpolate(animationProgress, [0, 1], [20, 0]);
  const opacity = animationProgress;

  const positionStyle = getPositionStyle(normalizedOverlay.position);
  const isMultiSegment = Array.isArray(normalizedText);

  // For single-style overlays, use the overlay's style. For multi-segment,
  // each segment carries its own style — the overlay-level style is ignored.
  const styleResult = isMultiSegment ? null : getTextStyle(normalizedOverlay.style);
  const textShadow = resolveShadow(styleResult);
  const hasContainer = !!styleResult?.container;

  return (
    <div
      style={{
        position: "absolute",
        ...positionStyle,
        transform: `translateY(${translateY}px)`,
        opacity,
        zIndex: 10,
        padding: "0 40px",
        boxSizing: "border-box",
        width: "100%",
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
      }}
    >
      {isMultiSegment ? (
        // Multi-segment: each segment gets its own style
        (normalizedText as TextSegment[]).map((seg, i) => {
          const segStyle = getTextStyle(seg.style);
          const segShadow = resolveShadow(segStyle);
          const segHasContainer = !!segStyle.container;

          return segHasContainer ? (
            <div key={i} style={{ ...segStyle.container, marginBottom: 8 }}>
              <div
                style={{
                  ...segStyle.text,
                  textShadow: segShadow !== "none" ? segShadow : undefined,
                  textAlign: "center",
                  lineHeight: 1.3,
                }}
              >
                {renderableText(seg.text)}
              </div>
            </div>
          ) : (
            <div
              key={i}
              style={{
                ...segStyle.text,
                textShadow: segShadow !== "none" ? segShadow : undefined,
                textAlign: "center",
                lineHeight: 1.3,
                marginBottom: 8,
              }}
            >
              {renderableText(seg.text)}
            </div>
          );
        })
      ) : hasContainer ? (
        // Single style with container
        <div style={{ ...styleResult!.container }}>
          <div
            style={{
              ...styleResult!.text,
              textShadow: textShadow !== "none" ? textShadow : undefined,
              textAlign: "center",
              lineHeight: 1.3,
            }}
          >
            {renderableText(normalizedText)}
          </div>
        </div>
      ) : (
        // Single style, no container
        <div
          style={{
            ...styleResult!.text,
            textShadow: textShadow !== "none" ? textShadow : undefined,
            textAlign: "center",
            lineHeight: 1.3,
          }}
        >
          {renderableText(normalizedText)}
        </div>
      )}
    </div>
  );
};

// Resolve text-shadow from a style result, falling back to the heavy default.
function resolveShadow(style: TextStyleResult | null): string {
  return style?.textShadow ?? DEFAULT_TEXT_SHADOW;
}

function getPositionStyle(position: string): React.CSSProperties {
  switch (position) {
    case "top_center":
      return { top: 120, left: 0, right: 0 };
    case "bottom_center":
      return { bottom: 180, left: 0, right: 0 };
    case "center":
      return { top: "50%", left: 0, right: 0, marginTop: -60 };
    case "top_left":
      return { top: 120, left: 40 };
    case "top_right":
      return { top: 120, right: 40 };
    case "bottom_left":
      return { bottom: 180, left: 40 };
    case "bottom_right":
      return { bottom: 180, right: 40 };
    default:
      return { bottom: 180, left: 0, right: 0 };
  }
}
