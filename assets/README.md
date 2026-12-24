# andon's icon

The icon is based on the andon lights in factories, stack lights with a red, a yellow, and a green lens. Its background is transparent. The images were made with the built-in `image_gen` tool.

Each lens has the silhouette of a cat: on red, a cat on alert with its fur standing up; on yellow, a cat leaping along; on green, a cat curled up asleep.

The lenses are red, yellow, and mint green, on a charcoal body with little gloss. The notification area still uses circles in the color of the current status.

- `source/andon.png` is the original with a transparent background (1254 × 1254, RGBA).
- `andon-192.png` is the image for the README, where it is shown 96 px wide.
- `../andon.png` is the icon shown on notifications (96 × 96).
- `../andon.ico` is for the window and the shortcuts. It contains 10 sizes as 32-bit DIBs: 16, 20, 24, 32, 40, 48, 64, 96, 128, and 256 px.

After replacing the original, run this on Windows from the root of the repository to make all the images again:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\assets\New-AndonIcon.ps1
```

## Prompt for the matte finish

The reference image was `assets/andon-192.png` from v0.5.0.

```text
Redesign the attached andon icon as a matte, beautifully simplified Windows desktop utility icon matching a compact dark developer UI. A single centered standalone upright cylindrical industrial stack light, front view. Follow reference composition and preserve exactly the three recognizable dark cat silhouettes printed across the centers: top coral red tier has an alert arched-back bristling cat facing left with raised tail, middle warm golden yellow tier a leaping running cat facing left, bottom soft mint green tier a curled sleeping cat head left. Three thick broad horizontal rounded bands separated by thin charcoal dividers. Make beacon a little broader, about 72 percent of square canvas width, 96 percent height. Softly rounded charcoal graphite top cap, short neck, low wide foot. Flat vector-like graphic with just a hint of matte shading, minimal clean shapes, crisp edges, very readable at small size. Restrained medium-bright colors, not neon. No glossy highlights, no reflections, no inner glow, no chrome, no shine, no white streaks. No text. True transparent background outside silhouette, no floor, no shadow, no tile, no surrounding badge. Square 1:1.
```

## Prompt for a trial without the pedestal

This used the matte image and a reference photo of a stack light. Below the green lens is a white cylinder about as wide as the body.

```text
Edit image 1, a matte Windows app icon. Use image 2 ONLY to understand the bottom geometry. Keep image 1's charming black silhouettes of three cats, original poses, three broad coral red, amber yellow and mint green bands, matte charcoal rounded top cap and thin dark separators. Replace ALL hardware below the mint band with a smooth matte off-white cylinder AS WIDE AS THE GREEN BAND, continuing the exact vertical sides of the light body straight down to the bottom edge of the square canvas, just like the white cylindrical extension in image 2. This full-width white band is roughly the bottom 20% of the canvas, cropped flush at the bottom. Very thin charcoal seam just under green. No narrow neck, no pole, no foot, no flared base, no box, no cable. Bold compact proportions for a small icon, graphic and clean like Image 1. Transparent background outside the object. Crisp smooth edges. No glow, no text, no shadows outside. Square.
```

## Prompt for the current version with a black cylinder

This used the first matte image as a reference, left out the pedestal, and made the top and bottom black.

```text
Rebuild this Windows application icon as a meticulous clean vector-like matte industrial stack light. Reference for the three black cat poses and colors only. Recompose with corrected geometry. Single centered vertical cylindrical beacon, upright straight-on, precisely symmetrical outer contour, width 61% of square canvas and height 94%, fully visible with transparent air around it. One constant outer diameter all the way down. The top cap AND bottom extension are both the same matte near-black graphite. The bottom is a plain integral black cylinder directly continuing the green lens at full width, about 15% of total height, slightly taller than the top cap (10%). Ends cleanly with gently rounded bottom corners. Absolutely no pedestal, stem, neck, feet, post, flared base, white parts, or mounting hardware. Three equal-height wide lenses with consistent shallow curvature, slim uniform black separators, crisp thin charcoal outer edge. Restrained coral-red, golden amber, soft mint green. No glows, reflections, light spills, loose pixels, or cast shadow. On each lens a carefully designed single dark cat pictogram, centered optically with generous breathing room (at least 12% of the lens height empty above and below each silhouette). Top alert arched cat facing left with one raised bushy tail, middle springing cat facing left with a long curved tail and naturally extended paws, bottom peacefully sleeping curled cat with closed eyes, tucked paws, one tail wrapping around its body. Simple anatomical clean curves, no stray limbs. Keep these three cat poses distinct. No text or branding. Polished matte black hardware with subtle rim for dark-mode legibility. Clean transparent background, crisp single isolated silhouette. Square canvas.
```

### Adjusting the bottom

The left and right edges now continue to the bottom of the image, without showing the base of the black cylinder.

```text
Precise single change to the supplied icon. The bottom black cylinder must extend OFF the bottom of the canvas, cropped by the frame. Keep the top 88% of this image unchanged. In the last 12%, simply continue the dark graphite cylinder's perfectly vertical left and right edges STRAIGHT DOWN at the SAME FULL WIDTH through the final pixel row. The object continues below the image. Both side walls intersect the canvas bottom vertically. At the very last pixel row the central 52 percent of pixels must still be solid charcoal. Absolutely NO visible base, NO rounded bottom corners, NO bottom curve, NO bottom rim, NO outline across the bottom, NO margin below. Keep the entire left and right margins transparent as in input. Preserve identical scale, alignment, matte black cap, three colored lenses and all three exact cat silhouettes. No pedestal, no narrow pole, no other changes. Transparent background. Square.
```

### Adjusting the top of the red lens

The top of the red lens now curves up at both ends like the yellow and green ones. The references were a version with a shallow curve (image 1) and one with a deep curve (image 2).

```text
Make the upper edge of the RED band of the first icon exactly match the shallow curve of the upper edge of the GREEN band in that same icon. This means increase the sag VERY SLIGHTLY from image 1. Image 2 is the overly curved version, do NOT use that much curve. Only interpolate the very narrow black seam above red: target 70 percent of image 1 plus 30 percent of image 2. It dips down in the center with the same subtle shallow elliptical arc as the other two separators, extending to the same depth relative to the ends. The red band begins at y=211 near each edge, y=221 at center. Keep the black cap, colored bands, all cat art, body, framing, scale and transparent background of first image identical. Bottom full-width charcoal extension goes off canvas. One isolated icon, transparent square PNG.
```

## Earlier versions

### First prompt

```text
Use case: logo-brand
Asset type: Windows desktop application icon for a small factory-andon-inspired session monitor named andon.
Primary request: A single distinctive industrial andon stack signal light, three thick rounded illuminated tiers: red at top, amber-yellow in middle, green at bottom, in a compact charcoal graphite metal housing with a short sturdy pedestal and wide low base. This is the real factory stacked signal beacon motif, not a roadside traffic signal.
Style/medium: Beautifully polished, restrained 3D app icon, near-front view with very slight perspective, clean bold silhouette, subtle bevels, softly luminous colored lenses, dark crisp separators, minimal surface detail. Functional industrial character with a warm friendly presence.
Composition/framing: Square 1024x1024 canvas; a single centered standalone object, filling about 85 percent height and 65 percent width, balanced proportions and generous clear edge margin. The colored tiers should be broad and readily distinguishable at 16 to 32 pixels. Thick body, very short stem, no thin protrusions.
Scene/backdrop: Genuinely transparent background outside the object. No background tile or badge.
Constraints: Exactly three colored stacked tiers, red amber green in that vertical order. One final icon only. No words, no letters, no numbers, no logo overlays, no watermark, no grid, no presentation mockup, no factory scenery, no cables, no cast shadow outside the object. Preserve crisp alpha edges.
```

### Prompt that added the cats

This edited the image above with the built-in `image_gen` tool.

```text
Use case: precise-object-edit
Asset type: transparent Windows application icon.
Input image: Image 1 is the exact edit target, the existing factory andon stack light icon.
Primary request: Add exactly one bold dark cat silhouette centered on each of the three colored lenses. Communicate three distinct moods through posture alone: TOP RED lens = danger / alarm, a tense defensive cat in side profile with strongly arched back, bristling fur, puffed upright curved tail, ears pinned back; MIDDLE AMBER-YELLOW lens = lighthearted and lively, a playful cat joyfully bounding or prancing sideways with a buoyant curved tail; BOTTOM GREEN lens = relaxation, a sleeping cat curled into a soft low oval, head resting on its paws and tail wrapped around its body.
Style: Flat solid almost-black graphite silhouettes printed onto the lens faces, with crisp simple contours, no face lines, no internal fur details. All three must clearly read as cats from ears, bodies and tails; each pose must be clearly different. Large, bold and legible, about 60 percent of each lens width and 65 percent of its height, with comfortable clear margin inside that lens. Preserve bright colored lens area around each silhouette. The cats are 2D markings on the light, not physical 3D cats sitting in front of it.
Invariants: Preserve the existing housing, pedestal, base, exact three-tier red/amber/green order, proportions, near-front perspective, lens colors, subtle 3D lighting and material treatment, outer silhouette and centered square framing. Preserve genuinely transparent background and clean alpha edges. Do not redesign the signal light.
Avoid: Text, letters, numbers, extra symbols, exclamation marks, extra animals, cats outside the colored lenses, background scenery, opaque background, badge, grid, watermark.
```

### Prompt that fitted the cats to the curved lenses

This edited the image with the cats again with the built-in `image_gen` tool.

```text
Use case: precise-object-edit
Asset type: transparent Windows application icon, material integration refinement.
Input image: Image 1 is the exact edit target: a rounded cylindrical factory andon stack light, with a warning cat on the red lens, a playful bounding cat on the amber lens, and a curled sleeping cat on the green lens.
Primary request: Make the three existing dark cat markings convincingly conform to and belong to the rounded cylindrical lens surfaces. They currently look like flat graphics floating over the image. Treat each silhouette as dark translucent ink screen-printed underneath the glossy curved outer lens, rather than a graphic pasted on a flat image plane. Wrap and gently warp each cat around the cylinder, following the same bowed horizontal surface curvature as the lens and black separator rims. Show subtly greater foreshortening at left and right and smooth curved baselines. Preserve all three original cat poses and recognizable outlines.
Material integration: The same broad soft lens reflections and highlights must flow continuously OVER the cat ink, unifying the marking with its lens. Introduce subtle shading and specular variation across the cat ink, consistent with the lens curvature, and very subdued red/amber/green internal light transmission tint respectively. Keep silhouettes dark charcoal and highly readable, but eliminate their unnaturally uniform flat black fill. The result should look like markings manufactured into the curved glowing plastic. Keep contours clean, not blurred. No bevel, extruded edge, embossing, cast shadow, floating decal, outline border, or added details on the cats. Understated physically plausible material integration.
Invariants: Keep the exact three cats, their mood and placement: red tense arched bristling cat; amber lively prancing cat; green relaxed sleeping curled cat. Preserve the existing lamp's exact overall geometry, size, framing, near-front view, dark graphite housing, short pedestal, base, three-tier red/amber/green order, lens colors and positions. Keep square canvas and genuinely transparent background with clean alpha edges. Change only the cats' surface projection and their integration with the lens light and finish.
Avoid: Redesigning cats, replacing silhouettes with 3D animals, new symbols, text, opaque background, grid, watermark, extra objects.
```
