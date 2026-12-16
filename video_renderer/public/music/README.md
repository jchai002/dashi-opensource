# Background Music Tracks

Source all tracks from [Pixabay Music](https://pixabay.com/music/) (royalty-free, no attribution required).

## Required Files

Download one instrumental track per mood, rename to match the filename below.
Trim each to ~45 seconds with a 2-second fade-out. Encode as 128kbps MP3.

| Filename | Search Query | What to Look For |
|----------|-------------|-----------------|
| `upbeat_cafe.mp3` | [cafe jazz](https://pixabay.com/music/search/cafe%20jazz/) | Light jazz/bossa nova, upbeat, coffee shop vibe |
| `calm_zen.mp3` | [zen ambient](https://pixabay.com/music/search/zen/) | Gentle ambient, spa/meditation feel |
| `energetic.mp3` | [energetic pop instrumental](https://pixabay.com/music/search/energetic/) | Driving beat, high energy, modern |
| `warm_acoustic.mp3` | [acoustic guitar](https://pixabay.com/music/search/acoustic%20guitar/) | Gentle acoustic guitar, warm and inviting |
| `modern_minimal.mp3` | [lofi](https://pixabay.com/music/search/lofi/) | Lo-fi beats, minimal electronic, chill |
| `traditional_chinese.mp3` | [guzheng erhu](https://pixabay.com/music/search/guzheng/) | Guzheng or erhu instrumental, traditional Chinese |

## Processing with ffmpeg

```bash
# Trim to 45s with 2s fade-out, normalize, encode 128kbps
ffmpeg -i input.mp3 -t 45 -af "afade=t=out:st=43:d=2,loudnorm" -b:a 128k output.mp3
```

## Notes

- All tracks must be instrumental only (no vocals) to avoid copyright detection on social platforms
- The renderer plays music at 30% volume (`volume={0.3}` in Slideshow.tsx)
- If a mood file is missing, the video renders silently (no error)
