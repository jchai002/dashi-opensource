// Text-only slide for intro/outro screens. Shows large text on a solid
// color background with a fade-in animation. Used for title cards,
// calls to action, or section dividers.
// Supports both plain string text and multi-segment [{text, style}] arrays.
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { TextSegment } from "../types";
import { getTextStyle } from "../overlays/styles";
import { normalizeTextValue, renderableText } from "../textNormalization";

interface TextSlideProps {
  text: string | TextSegment[];
  style: string;
  backgroundColor: string;
  durationSec: number;
  animation: string;
}

export const TextSlide: React.FC<TextSlideProps> = ({
  text,
  style,
  backgroundColor,
  durationSec,
  animation,
}) => {
  const frame = useCurrentFrame();
  const normalizedText = normalizeTextValue(text);
  const shouldAnimateIntro = animation !== "none";

  // Fade in and scale up, unless the slideshow disabled intro animation.
  const opacity = shouldAnimateIntro
    ? interpolate(frame, [0, 15], [0, 1], {
        extrapolateRight: "clamp",
      })
    : 1;
  const scale = shouldAnimateIntro
    ? interpolate(frame, [0, 15], [0.9, 1], {
        extrapolateRight: "clamp",
      })
    : 1;

  const isMultiSegment = Array.isArray(normalizedText);

  return (
    <AbsoluteFill
      style={{
        backgroundColor,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        padding: 80,
      }}
    >
      <div
        style={{
          opacity,
          transform: `scale(${scale})`,
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
        }}
      >
        {isMultiSegment ? (
          (normalizedText as TextSegment[]).map((seg, i) => {
            const segStyle = getTextStyle(seg.style);
            return (
              <div
                key={i}
                style={{
                  ...segStyle.text,
                  fontSize: ((segStyle.text.fontSize as number) || 36) * 1.2,
                  textAlign: "center",
                  textShadow: "none",
                  lineHeight: 1.4,
                  marginBottom: 12,
                }}
              >
                {renderableText(seg.text)}
              </div>
            );
          })
        ) : (
          <div
            style={{
              ...getTextStyle(style).text,
              fontSize: ((getTextStyle(style).text.fontSize as number) || 36) * 1.2,
              textAlign: "center",
              textShadow: "none",
              lineHeight: 1.4,
            }}
          >
            {renderableText(normalizedText)}
          </div>
        )}
      </div>
    </AbsoluteFill>
  );
};
