# MeasureUp app icon

The MeasureUp app icon. It shows a piano close-up: the black keys
hang from the bar like an M, and the white keys around the short middle black key form a U.

- `measureup-icon.svg`: the source. Edit this one.
- `measureup-icon-1024.png`: 1024 × 1024 px, no transparency, copied to
  `MeasureUp/Assets.xcassets/AppIcon.appiconset/AppIcon.png`. The square is full-bleed on purpose: iOS rounds the corners.

Colours come from `MeasureUp/DesignSystem/Theme.swift`: `keyBed` background, `keyWhite` and
`keyBlack` keys, and the dark-mode `accent` (brass) for the bar above the keys.

To render the PNG again after changing the SVG:

```bash
qlmanage -t -s 1024 -o . measureup-icon.svg && sips -s format jpeg measureup-icon.svg.png --out flat.jpg && sips -s format png flat.jpg --out measureup-icon-1024.png && rm flat.jpg measureup-icon.svg.png
```
