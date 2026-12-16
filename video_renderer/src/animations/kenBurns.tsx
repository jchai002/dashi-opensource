// Ken Burns effect implementations. These create slow zoom/pan animations
// on static photos to give them a cinematic feel in slideshow videos.
import { interpolate, useCurrentFrame } from "remotion";

const FPS = 30;

interface KenBurnsStyle {
  transform: string;
  transition?: string;
}

export function useKenBurns(
  animation: string,
  durationSec: number
): KenBurnsStyle {
  const frame = useCurrentFrame();
  const totalFrames = durationSec * FPS;

  // Progress 0 → 1 over the slide duration
  const progress = interpolate(frame, [0, totalFrames], [0, 1], {
    extrapolateRight: "clamp",
  });

  switch (animation) {
    case "ken_burns_zoom_in": {
      const scale = interpolate(progress, [0, 1], [1.0, 1.15]);
      return { transform: `scale(${scale})` };
    }

    case "ken_burns_zoom_out": {
      const scale = interpolate(progress, [0, 1], [1.15, 1.0]);
      return { transform: `scale(${scale})` };
    }

    case "ken_burns_pan_left": {
      const translateX = interpolate(progress, [0, 1], [5, -5]);
      return { transform: `scale(1.1) translateX(${translateX}%)` };
    }

    case "ken_burns_pan_right": {
      const translateX = interpolate(progress, [0, 1], [-5, 5]);
      return { transform: `scale(1.1) translateX(${translateX}%)` };
    }

    case "slide_in_left": {
      const translateX = interpolate(progress, [0, 0.2], [100, 0], {
        extrapolateRight: "clamp",
      });
      return { transform: `translateX(${translateX}%)` };
    }

    case "slide_in_right": {
      const translateX = interpolate(progress, [0, 0.2], [-100, 0], {
        extrapolateRight: "clamp",
      });
      return { transform: `translateX(${translateX}%)` };
    }

    case "fade_in": {
      // Handled by opacity in the component, no transform needed
      return { transform: "scale(1)" };
    }

    default:
      return { transform: "scale(1)" };
  }
}

// Fade-in opacity for slides that use fade_in animation
export function useFadeIn(
  animation: string,
  durationSec: number
): number {
  const frame = useCurrentFrame();
  const totalFrames = durationSec * FPS;

  if (animation === "fade_in") {
    return interpolate(frame, [0, Math.min(15, totalFrames)], [0, 1], {
      extrapolateRight: "clamp",
    });
  }

  return 1;
}
