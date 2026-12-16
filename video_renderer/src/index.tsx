// Root composition file for Remotion. Registers the Slideshow composition
// (video) and PhotoStill composition (static images with text overlays).
import { registerRoot, Composition, Still } from "remotion";
import { Slideshow } from "./Slideshow";
import { PhotoStill } from "./PhotoStill";
import { VideoSpec } from "./types";

// Default input props for the Remotion Studio preview
const defaultSpec: VideoSpec = {
  slides: [
    {
      type: "single",
      photo_index: 0,
      duration_sec: 3,
      animation: "ken_burns_zoom_in",
      text_overlay: {
        text: "Welcome",
        position: "bottom_center",
        style: "bold_white",
      },
    },
  ],
  photos: [],
  music: "warm_acoustic",
  aspect_ratio: "9:16",
  caption: "",
  hashtags: [],
  platform: "instagram",
  transition: "crossfade",
};

const FPS = 15;

// Calculate total duration from slide specs, matching Slideshow.tsx transition overlap logic
const calculateDuration = (spec: VideoSpec): number => {
  const transitionFrames = 8;
  let totalFrames = 0;
  spec.slides.forEach((slide, i) => {
    const frames = slide.duration_sec * FPS;
    totalFrames += i === 0 ? frames : frames - transitionFrames;
  });
  return Math.max(totalFrames, FPS); // Minimum 1 second
};

export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition
        id="Slideshow"
        component={Slideshow}
        durationInFrames={calculateDuration(defaultSpec)}
        fps={FPS}
        width={1080}
        height={1920}
        defaultProps={{ spec: defaultSpec }}
        calculateMetadata={({ props }) => {
          const spec = props.spec;
          const width = spec.aspect_ratio === "1:1" ? 1080 : 1080;
          const height = spec.aspect_ratio === "1:1" ? 1080 : 1920;
          return { durationInFrames: calculateDuration(spec), width, height };
        }}
      />
      <Still
        id="PhotoStill"
        component={PhotoStill}
        width={1080}
        height={1080}
        defaultProps={{ photo: "", textOverlay: null }}
      />
    </>
  );
};

registerRoot(RemotionRoot);
