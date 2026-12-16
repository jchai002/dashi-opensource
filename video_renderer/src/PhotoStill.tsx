// Static photo composition for rendering still images with text overlays.
// Used by PhotoPostRenderer via `npx remotion still PhotoStill`.
// No animations, no transitions, no timing — just photo + styled text.
import { AbsoluteFill, Img, staticFile } from "remotion";
import { TextOverlay as TextOverlaySpec, TextSegment } from "./types";
import { DEFAULT_TEXT_SHADOW, getTextStyle, TextStyleResult } from "./overlays/styles";
import { normalizeTextOverlay, normalizeTextValue, renderableText } from "./textNormalization";

// Resolve photo path: URLs pass through, local paths go through staticFile()
const resolvePhoto = (path: string): string =>
  path.startsWith("http://") || path.startsWith("https://") || path.startsWith("data:")
    ? path
    : staticFile(path);

export interface PhotoStillProps {
  photo?: string; // staticFile path
  textOverlay?: TextOverlaySpec | null;
}

export const PhotoStill: React.FC<PhotoStillProps> = ({
  photo,
  textOverlay,
}) => {
  const normalizedOverlay = normalizeTextOverlay(textOverlay);

  return (
    <AbsoluteFill style={{ backgroundColor: "#000" }}>
      {/* Full-frame photo, no animation */}
      {photo && (
        <Img
          src={resolvePhoto(photo)}
          style={{
            width: "100%",
            height: "100%",
            objectFit: "cover",
          }}
        />
      )}

      {/* Static text overlay — no fade-in, no slide-up */}
      {normalizedOverlay && <StaticTextOverlay overlay={normalizedOverlay} />}
    </AbsoluteFill>
  );
};

// Text overlay without any animation — always fully visible.
const StaticTextOverlay: React.FC<{ overlay: TextOverlaySpec }> = ({
  overlay,
}) => {
  const normalizedOverlay = normalizeTextOverlay(overlay)!;
  const normalizedText = normalizeTextValue(normalizedOverlay.text);
  const positionStyle = getPositionStyle(normalizedOverlay.position);
  const isMultiSegment = Array.isArray(normalizedText);

  const styleResult = isMultiSegment ? null : getTextStyle(normalizedOverlay.style);
  const textShadow = resolveShadow(styleResult);
  const hasContainer = !!styleResult?.container;

  return (
    <div
      style={{
        position: "absolute",
        ...positionStyle,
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
