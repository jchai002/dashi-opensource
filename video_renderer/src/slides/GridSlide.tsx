// Grid layout slide showing 2 or 4 photos simultaneously. Used for
// comparison shots, multiple product angles, or before/after layouts.
// Supports fade_in_sequence animation where photos appear one by one.
import { AbsoluteFill, Img, interpolate, useCurrentFrame } from "remotion";
import { TextOverlay } from "../overlays/TextOverlay";
import { TextOverlay as TextOverlaySpec } from "../types";

const FPS = 15;

interface GridSlideProps {
  type: "grid_2x1" | "grid_2x2";
  photoSrcs: string[];
  animation: string;
  durationSec: number;
  textOverlay?: TextOverlaySpec;
}

export const GridSlide: React.FC<GridSlideProps> = ({
  type,
  photoSrcs,
  animation,
  durationSec,
  textOverlay,
}) => {
  const frame = useCurrentFrame();
  const isSequence = animation === "fade_in_sequence";
  const gridStyle = type === "grid_2x2" ? gridStyle2x2 : gridStyle2x1;
  const gap = 4;

  return (
    <AbsoluteFill>
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "grid",
          ...gridStyle,
          gap,
          padding: gap,
          backgroundColor: "#000",
        }}
      >
        {photoSrcs.map((src, i) => {
          // For fade_in_sequence, each photo fades in 0.3s apart
          const sequenceOpacity = isSequence
            ? interpolate(frame, [i * 9, i * 9 + 9], [0, 1], {
                extrapolateLeft: "clamp",
                extrapolateRight: "clamp",
              })
            : 1;

          return (
            <div
              key={i}
              style={{
                overflow: "hidden",
                opacity: sequenceOpacity,
                borderRadius: 8,
              }}
            >
              <Img
                src={src}
                style={{
                  width: "100%",
                  height: "100%",
                  objectFit: "cover",
                }}
              />
            </div>
          );
        })}
      </div>

      {textOverlay && (
        <TextOverlay overlay={textOverlay} durationSec={durationSec} />
      )}
    </AbsoluteFill>
  );
};

const gridStyle2x1: React.CSSProperties = {
  gridTemplateColumns: "1fr 1fr",
  gridTemplateRows: "1fr",
};

const gridStyle2x2: React.CSSProperties = {
  gridTemplateColumns: "1fr 1fr",
  gridTemplateRows: "1fr 1fr",
};
