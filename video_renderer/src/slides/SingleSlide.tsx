// Full-frame single photo slide with Ken Burns animation and optional text overlay.
// The most common slide type — shows one photo with a slow zoom/pan effect.
import { AbsoluteFill, Img } from "remotion";
import { useKenBurns, useFadeIn } from "../animations/kenBurns";
import { TextOverlay } from "../overlays/TextOverlay";
import { TextOverlay as TextOverlaySpec } from "../types";

interface SingleSlideProps {
  photoSrc: string;
  animation: string;
  durationSec: number;
  textOverlay?: TextOverlaySpec;
}

export const SingleSlide: React.FC<SingleSlideProps> = ({
  photoSrc,
  animation,
  durationSec,
  textOverlay,
}) => {
  const kenBurns = useKenBurns(animation, durationSec);
  const fadeOpacity = useFadeIn(animation, durationSec);

  return (
    <AbsoluteFill style={{ opacity: fadeOpacity }}>
      {/* Photo with Ken Burns animation */}
      <div
        style={{
          width: "100%",
          height: "100%",
          overflow: "hidden",
        }}
      >
        <Img
          src={photoSrc}
          style={{
            width: "100%",
            height: "100%",
            objectFit: "cover",
            ...kenBurns,
          }}
        />
      </div>

      {/* Text overlay */}
      {textOverlay && (
        <TextOverlay overlay={textOverlay} durationSec={durationSec} />
      )}
    </AbsoluteFill>
  );
};
