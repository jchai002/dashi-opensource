// Shared types for the video spec JSON that comes from the Rails AI planner.

// A single styled text segment within a multi-segment overlay.
export interface TextSegment {
  text: string;
  style: string;
}

export interface TextOverlay {
  text: string | TextSegment[];
  position:
    | "top_center"
    | "bottom_center"
    | "center"
    | "top_left"
    | "top_right"
    | "bottom_left"
    | "bottom_right";
  style:
    | "bold_white"
    | "bold_red"
    | "bold_yellow"
    | "xhs_cover_yellow"
    | "bold_cyan"
    | "bold_coral"
    | "label_white"
    | "label_yellow"
    | "label_cyan"
    | "hook_uppercase"
    | "minimal"
    | "stroke_bold"
    | "serif_elegant"
    | "bar_red"
    | "bar_yellow"
    | "bar_dark"
    | "box_pink"
    | "box_cream"
    | "box_mint"
    | "outline_white"
    | "highlight_underline";
}

export interface SlideSpec {
  type: "single" | "grid_2x1" | "grid_2x2" | "split_before_after" | "text_only";
  photo_index?: number;
  photo_indices?: number[];
  duration_sec: number;
  animation:
    | "ken_burns_zoom_in"
    | "ken_burns_zoom_out"
    | "ken_burns_pan_left"
    | "ken_burns_pan_right"
    | "fade_in"
    | "fade_in_sequence"
    | "slide_in_left"
    | "slide_in_right"
    | "none";
  text_overlay?: TextOverlay | TextOverlay[] | null;
  background_color?: string;
  text?: string; // For text_only slides
}

export interface VideoSpec {
  slides: SlideSpec[];
  photos: string[]; // File paths or URLs
  music: string | null;
  aspect_ratio: "9:16" | "1:1";
  caption: string;
  hashtags: string[];
  platform: string;
  transition: "crossfade" | "fade_through_black";
}
