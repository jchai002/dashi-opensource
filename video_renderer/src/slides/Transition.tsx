// Transition wrapper that handles fade in/out between slides.
// Supports crossfade (simple opacity) and fade-through-black (fade to black,
// then fade from black to next slide).
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";

interface TransitionProps {
  type: "crossfade" | "fade_through_black";
  durationFrames: number;
  transitionFrames: number;
  isFirst: boolean;
  isLast: boolean;
  children: React.ReactNode;
}

export const Transition: React.FC<TransitionProps> = ({
  type,
  durationFrames,
  transitionFrames,
  isFirst,
  isLast,
  children,
}) => {
  const frame = useCurrentFrame();

  let opacity = 1;

  if (type === "crossfade") {
    // Fade in at the start (unless first slide)
    if (!isFirst) {
      const fadeIn = interpolate(frame, [0, transitionFrames], [0, 1], {
        extrapolateRight: "clamp",
      });
      opacity = Math.min(opacity, fadeIn);
    }

    // Fade out at the end (unless last slide)
    if (!isLast) {
      const fadeOut = interpolate(
        frame,
        [durationFrames - transitionFrames, durationFrames],
        [1, 0],
        { extrapolateLeft: "clamp" }
      );
      opacity = Math.min(opacity, fadeOut);
    }
  } else if (type === "fade_through_black") {
    // Faster fade to/from black
    const halfTransition = Math.floor(transitionFrames / 2);

    if (!isFirst) {
      const fadeIn = interpolate(frame, [0, halfTransition], [0, 1], {
        extrapolateRight: "clamp",
      });
      opacity = Math.min(opacity, fadeIn);
    }

    if (!isLast) {
      const fadeOut = interpolate(
        frame,
        [durationFrames - halfTransition, durationFrames],
        [1, 0],
        { extrapolateLeft: "clamp" }
      );
      opacity = Math.min(opacity, fadeOut);
    }
  }

  return (
    <AbsoluteFill style={{ opacity }}>
      {children}
    </AbsoluteFill>
  );
};
