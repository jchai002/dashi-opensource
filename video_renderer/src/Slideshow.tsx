// Main slideshow composition. Reads the video spec and renders a sequence
// of slides with transitions between them. Each slide type is handled by
// a specialized component.
import { AbsoluteFill, Sequence, staticFile, Audio, interpolate } from "remotion";
import { SingleSlide } from "./slides/SingleSlide";
import { GridSlide } from "./slides/GridSlide";
import { TextSlide } from "./slides/TextSlide";
import { Transition } from "./slides/Transition";
import { VideoSpec, SlideSpec } from "./types";
import { normalizeTextOverlay, normalizeTextValue } from "./textNormalization";

const FPS = 15;
const TRANSITION_FRAMES = 8; // ~0.5s crossfade
const MUSIC_VOLUME = 0.3;
const MUSIC_FADE_OUT_FRAMES = FPS * 2;

interface SlideshowProps extends Record<string, unknown> {
  spec: VideoSpec;
}

export const Slideshow: React.FC<SlideshowProps> = ({ spec }) => {
  const { slides, photos, music, transition } = spec;

  // Calculate frame offsets for each slide, accounting for transitions
  let currentFrame = 0;
  const slideTimings = slides.map((slide) => {
    const durationFrames = slide.duration_sec * FPS;
    const startFrame = currentFrame;
    currentFrame += durationFrames - TRANSITION_FRAMES; // Overlap for transition
    return { startFrame, durationFrames };
  });
  const totalFrames = slideTimings.reduce(
    (maxFrame, { startFrame, durationFrames }) => Math.max(maxFrame, startFrame + durationFrames),
    0
  );

  return (
    <AbsoluteFill style={{ backgroundColor: "#000" }}>
      {slides.map((slide, i) => {
        const { startFrame, durationFrames } = slideTimings[i];
        const isLast = i === slides.length - 1;

        return (
          <Sequence
            key={i}
            from={startFrame}
            durationInFrames={durationFrames}
          >
            {/* Transition wrapper — handles fade in/out */}
            <Transition
              type={transition || "crossfade"}
              durationFrames={durationFrames}
              transitionFrames={TRANSITION_FRAMES}
              isFirst={i === 0}
              isLast={isLast}
            >
              <SlideRenderer slide={withoutFirstSlideIntro(slide, i)} photos={photos} />
            </Transition>
          </Sequence>
        );
      })}

      {/* Background music — data URI (base64-encoded) to bypass Remotion's HTTP server */}
      {music && (
        <Audio
          src={music}
          volume={(frame) => musicVolume(frame, totalFrames)}
          startFrom={0}
        />
      )}
    </AbsoluteFill>
  );
};

// Clamp index to valid photo range to prevent crashes from AI hallucinated indices
const clampIndex = (index: number, photos: string[]): number =>
  Math.min(Math.max(index, 0), photos.length - 1);

// Resolve photo path: URLs pass through, local paths go through staticFile()
const resolvePhoto = (path: string): string =>
  path.startsWith("http://") || path.startsWith("https://") || path.startsWith("data:")
    ? path
    : staticFile(path);

// Routes each slide to the correct component based on its type
const withoutFirstSlideIntro = (slide: SlideSpec, index: number): SlideSpec =>
  index === 0 ? { ...slide, animation: "none" } : slide;

const musicVolume = (frame: number, totalFrames: number): number => {
  const fadeStartFrame = Math.max(0, totalFrames - MUSIC_FADE_OUT_FRAMES);

  return interpolate(frame, [fadeStartFrame, totalFrames], [MUSIC_VOLUME, 0], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
};

const SlideRenderer: React.FC<{ slide: SlideSpec; photos: string[] }> = ({
  slide,
  photos,
}) => {
  switch (slide.type) {
    case "single":
      return (
        <SingleSlide
          photoSrc={resolvePhoto(photos[clampIndex(slide.photo_index ?? 0, photos)])}
          animation={slide.animation}
          durationSec={slide.duration_sec}
          textOverlay={normalizeTextOverlay(slide.text_overlay)}
        />
      );
    case "grid_2x1":
    case "grid_2x2":
      return (
        <GridSlide
          type={slide.type}
          photoSrcs={(slide.photo_indices ?? []).map((i) => resolvePhoto(photos[clampIndex(i, photos)]))}
          animation={slide.animation}
          durationSec={slide.duration_sec}
          textOverlay={normalizeTextOverlay(slide.text_overlay)}
        />
      );
    case "split_before_after":
      return (
        <GridSlide
          type="grid_2x1"
          photoSrcs={(slide.photo_indices ?? []).map((i) => resolvePhoto(photos[clampIndex(i, photos)]))}
          animation={slide.animation}
          durationSec={slide.duration_sec}
          textOverlay={normalizeTextOverlay(slide.text_overlay)}
        />
      );
    case "text_only": {
      const overlay = normalizeTextOverlay(slide.text_overlay);
      // text can be a string or TextSegment[] (multi-segment)
      const textContent = overlay?.text || normalizeTextValue((slide as { text?: unknown }).text) || "";
      const textStyle = (typeof textContent === "string" && overlay?.style) || "minimal";
      return (
        <TextSlide
          text={textContent}
          style={textStyle}
          backgroundColor={slide.background_color || "#1a1a2e"}
          durationSec={slide.duration_sec}
          animation={slide.animation}
        />
      );
    }
    default:
      return null;
  }
};
