# Custom controller layouts

A controller layout adds a picture and clickable input regions to **Map → Buttons**. It uses the inputs ControllerKeys already receives from your device. Open the controller layout menu and choose **Import Controller Layout…** to try [the example](example.json). Select an imported layout from the same menu to use it with another profile. When sharing the profile, share the layout file alongside it so the recipient can import both.

## Create a layout

1. Take a straight-on photo or draw the controller. Export a PNG at 2048 × 2048 pixels or smaller.
2. Use **Press to Edit** or the input timeline in ControllerKeys to identify the input each control reports. Match each control with a raw identifier in [ControllerButton.swift](../../XboxControllerMapper/XboxControllerMapper/Models/ControllerButton.swift), such as `a`, `leftBumper`, or `dpadUp`.
3. Save a JSON file using the shape in the example. Set `version` to `1`, assign a UUID to `id`, and give the layout a name. Use a new UUID when sharing a revised copy as a separate layout. In `image`, put the Base64-encoded PNG with no data-URL prefix.
4. Give each entry in `controls` an `input`, `x`, `y`, `width`, and `height`. Coordinates are fractions of the image measured from the top left. All rectangles must fit within the image, and each input may appear once.
5. Import the file and press each physical control to check where the highlight appears. Click each rectangle to open its mapping.

To have a coding agent create the layout, give it your image, the list of inputs you verified in ControllerKeys, and the example file. Ask it to return 1 JSON file with the picture and regions. For this version, a package may contain up to 64 input regions and be up to 6 MB.

## Match the button icons to the picture

Add `"buttonStyle": "nintendo"` next to `name` for a controller with A/B/X/Y and −, Home and +. The style applies to mapping icons and accessibility labels even when a different controller is connected. Omit `buttonStyle` to keep following the selected controller preview.

| `buttonStyle` | Face buttons (`a`, `b`, `x`, `y`) | Center buttons (`view`, `xbox`, `menu`) |
| --- | --- | --- |
| `xbox` | A, B, X, Y | View, Xbox, Menu |
| `playstation` | ✕, ○, □, △ | Create, PS, Options |
| `nintendo` | A, B, X, Y | −, Home, + |

Changing styles preserves the input IDs and mappings. Use each input's rectangle to match its physical position on your controller.

### Override a single button label

Add an optional `label` to a control to match the text printed on your controller. For example, keep `"buttonStyle": "nintendo"` for −, Home and +, then add `"label": "L2"` and `"label": "R2"` to the existing trigger entries. Keep your own coordinates, groups and panel offsets.

```json
[
  { "input": "leftTrigger", "label": "L2", "x": 0.15, "y": 0.02, "width": 0.1, "height": 0.06 },
  { "input": "rightTrigger", "label": "R2", "x": 0.75, "y": 0.02, "width": 0.1, "height": 0.06 }
]
```

Use a short, single-line label. The mapping row, editor header and VoiceOver use the same name. The picture and shortcut stay unchanged. Joined emoji such as 🧑‍💻 work too.

Remove `label` to restore the style's default. Blank or invisible labels, multiline text, non-string values and labels over 128 UTF-8 bytes count as omitted. Reimporting those values only prompts you to replace the layout if that changes an existing label or another layout setting.

## Revise or remove a layout

To update an installed layout, keep its `id` and import the revised JSON. Choose **Replace** to update the picture and regions in every profile that uses it. To keep both versions, give the second one a new UUID and a distinct name.

To remove a layout from this Mac, open the Buttons layout menu and choose **Delete Layout…**. Pick a layout and review which profiles use it before confirming. Each affected profile returns to its pinned built-in layout or follows the connected controller. Your button mappings and the original file you imported stay intact.

## Position mapping panels

By default, mappings appear in a list to the right. To place a mapping near its button, add `panel` to that control. This example requests a panel 45% of the image width to the left and 6% of its height above the button center.

```json
{
  "input": "leftBumper",
  "x": 0.156, "y": 0.202, "width": 0.094, "height": 0.056,
  "panel": { "dx": -0.45, "dy": -0.06 }
}
```

Positive offsets move right and down. Give several controls the same `group` name to stack their mappings in file order. The first `panel` in a group sets the offset from the center of the group's combined bounding box. See [example.json](example.json) for a D-pad, face buttons and a center pair.

ControllerKeys adjusts positions to keep the picture and other panels clear. It fits the whole arrangement to the canvas. Any ungrouped control without a panel, or group with no panel, stays in the right-hand list.

### Show a D-pad cross

Group exactly `dpadUp`, `dpadLeft`, `dpadRight` and `dpadDown` under `"group": "dpad"` and give one of them a `panel` offset. The panel uses the built-in D-pad cross and preset picker regardless of file order.

For a different group name, add `"arrangement": "cross"` inside the `panel` object or alongside `group`. Use `"arrangement": "stack"` to keep a vertical list. The first explicit arrangement in file order wins. Groups missing a direction or containing other controls stay stacked so every mapping remains visible.
