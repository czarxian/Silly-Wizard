## Function

This window allows the user to select which tune or set they are going to play and change per play settings (or at least pre planned per play setting that dot affect the whole run through).

(It may be more natural to change some of these in the playroom.)

Functionality includes:

1. Browsing/sorting/filtering tunes showing top level info
    1. Maintaining metadata/categories to facilitate sorting/filtering
2. Previewing a tune
    1. show additional info
    2. showing score images arraigned as a traditional tune
    3. playing audio
3. Chane planned per-run settings
    1. (bpm, swing, gracenote base duration, which preformance… )

## Initial Workbench Release Scope

The initial release is a browser and read-only inspection workbench, implemented by extending the existing tune-picker window and custom canvas. The existing Sets pane remains available in that window; migrating it into a new set-workbench is explicitly deferred.

Included in this release:

- Search by tune title, and filter by rhythm, category, and meter; title A–Z/Z–A sorting.
- Explicit tune selection and a separate part selector. Selecting a row does not cycle parts.
- Per-player BPM, swing, and gracenote preferences, persisted by stable tune UID where available, with legacy filename-key migration.
- Read-only Overview, Structure, Score, Rhythm, and Raw/Prepared ABC inspection.
- A score-image preview for the selected part when a valid score manifest and images exist, with an explicit unavailable/error state otherwise.
- The existing Sets pane continues to function alongside the new browser and detail pane.
- Subsequent bounded slice: all-voices Preview Play/Stop for accepted tunes and the ingested session candidate, with shared MIDI readiness (owner runtime-tested).

Not included in this release:

- Broader preview transport: count-in, metronome, seeking, looping, pause and Score synchronization.
- Candidate acceptance, transactional publication to the library, and in-place re-ingestion of accepted tunes.
- Editing raw ABC, tune metadata, structure, rhythm assignments, or authored tune content.
- Set-workbench migration.

The score view is a read-only arrangement of per-bar images using Structure's written order and ABC musical-line grouping, with Score-specific sizing from actual loaded image dimensions, not a full score engraving/layout editor. Written-span/image count mismatches and missing or invalid assets remain visible. The Structure view exposes compiled bar order and available role labels; it does not yet claim finalized internal-pickup/donor semantics or complete source-to-playback identity mapping. The Rhythm view displays resolved runtime rhythm-rule information and player preferences without changing authored tune metadata. Raw and Prepared ABC are inspection-only, with the source/derived distinction preserved.

Code completion and runtime verification are separate statuses. The source implementation may be complete while GameMaker interaction, layout, data loading, and persistence remain pending manual validation.

### Single-ABC candidate slice

The Workbench's **Import ABC** uses the shared native single-file selector. Cancelling leaves the candidate unchanged. Selecting an ABC abandons the previous candidate even if ingestion fails; the new source is byte-copied and processed by the normal ingestion path in a fresh `data/tune_candidates/candidate_<n>/tune/` directory. A successful candidate has the normal `raw.abc`, `prepared.abc`, compiled layers and cache, `tune.meta.json`, and manual score-render batch and settings. Candidate identity and diagnostics exist only in memory. Restarting starts with no active candidate; existing folders and legacy selection markers are not used to restore candidates. Superseded folders remain on disk and outside tune discovery. **Review candidate** opens Diagnostics, Structure, Score and Raw/Prepared ABC; switching back returns to the accepted library. A validation-rejected ABC remains reviewable with diagnostics.

The candidate is not accepted, does not alter player preferences or library selection and cannot enter gameplay through the normal OK handoff. Run its batch manually, then reselect Score to revalidate and refresh images; candidate part selection remains independent. Score and mapping errors remain visible. The owner validated ingestion, the manual batch, session-only lifecycle, Candidate Score review, bounded audio preview and shared MIDI readiness. Preview requires successful ingestion and uses candidate defaults/authored profiles. Automatic rendering, acceptance and existing-tune refinement are not implemented.

## Workbench layout and resilience rules

These rules apply to new and revised Tune Workbench UI. Existing text-overrun issues elsewhere in the application are out of scope and must not be changed as part of workbench layout fixes.

- Treat each content pane as a bounded viewport. Keep its drawing and input inside that pane; when content exceeds the viewport, provide vertical scrolling rather than drawing over neighboring UI or window chrome.
- Show a scrollbar when content overflows. Keep its thumb proportional to the visible content and route wheel, scrollbar, keyboard, and controller navigation through the same scroll state.
- Do not assume sample/current values fit their controls. Use compact responsive sizing, wrapping, or explicit truncation appropriate to the content; avoid relying on clipping to conceal overflow. Preserve the full underlying text when wrapping or scrolling.
- Workbench content uses two browser-referenced standards: **Normal large** is `fnt_setting` at the browser `title_scale` (currently 0.87); **Normal small** is `fnt_measure` at the browser `meta_scale` (currently 0.75). Use Normal large for the selected tune title and Normal small for detail content, Structure labels, and Score diagnostics. Existing navigation/control typography is unchanged.
- Do not reduce these content sizes to fit. Retain existing wrapping and fixed-size ellipsis truncation; treat remaining overflow as separate layout work. Structure cells use one vertically centred `Bar N / role` label, ellipsized to the cell width at Normal small, without changing musical geometry. Review narrow Overview/Rhythm columns and Score filename/error labels at runtime before redesigning their layouts.
- Raw and Prepared ABC information-field prefixes (`X:`, `L:`, `M:`, `P:`, etc.) use the same grey as Overview metadata field labels (`c_ltgray`); field values and musical content remain white. Wrapped continuations preserve source text and colour only the original prefix, not subsequent value text.
- Preserve Structure's written-span order, encoded musical-line grouping, and pickup/complement identities in Score. Structure retains duration-proportional cells. Score instead joins actual sprite widths at one uniform scale chosen to fit the widest line plus a consistently reserved leading-pickup column; do not independently fit images into Structure cells or justify shorter lines. Preserve each image's aspect ratio without cropping or stretching, and retain section spacing and vertical scrolling. Missing assets keep explicit diagnostic slots. Valid images have no card backgrounds or per-fragment padding; pickup/complement outlines remain visible.
- Score has an initial display-height cap of **8% of usable Score viewport width** (after horizontal padding). Reduce the common scale only when needed to keep the tallest fragment within this limit; scale both axes equally and allow unused space on the right. This is a UI readability limit, not a per-image aspect-ratio constraint or a structural/tune-data assumption. Text typography is unchanged.
- Keep data/mapping diagnostics available but visually secondary. Do not silently hide missing, malformed, stale, or mismatched score assets or source mappings to make a view look correct.
- The entire visible workbench owns mouse input over lower UI layers, including blank regions; only controls belonging to the active workbench may process those clicks.

## Current Layout

!image.png

## Proposed Layout

!image.png

Color, font, etc not representative of aesthetic

- **Title Panel**

    The title Panel should show:

    - Current (selected) function
    - EITHER nothing else (just current screen)
    - OR List of views/functions such that the name of the function is like a button: takes up a set space and switches to that view/function. Only if not using left nav icon bar.
- **Panel 1 Title**

    This shows the headers and allows sorting and filtering.

    Headers

    - Name
    - Rhythm (march)
    - Time signature
    - Parts (only needed to allow player part selection. Could move.)
    - High score (per player view) (optional)
    - Tag (To allow other sorting/filtering)

    Sorting

    - Click on Header text to sort or reverse sort

    Filtering

    - TBD how to engage. Maybe one of the left nav buttons? Once engaged, click on a header. Open a popup list with filterable values. If dropdown list is longer than a reasonable number (TBD based on font size) include a scroll bar.
- **Panel 1 Content**

    This shows the tunes and the info for each header similar to a row and column spreadsheet. This is sorted and filtered by the header functionality.

    The window has a scroll bar on the left, following the other drawn interfaces, if the list is larger than the window. Also, the scroll bar has an up and down arrow.

    The tune selection functionality is:

    - User selects a row → that tune is selected.
    - The detail pane provides explicit previous/next part controls when the tune has multiple parts.
    - Selecting another row changes the inspected tune; part selection is not advanced by repeated row clicks.
- **Panel 2 Title**

    This is like the Title Panel—it shows the currently selected detail panel and the available options, like buttons. The initial options are listed below in content with some initial information..

- **Panel 2 Content Overview**
    - **Info**
        - ABC metadata (composer, source, etc.)
    - **Score**
        - Score images arranged like sheet music
        - Raw/prepared ABC toggle is in the separate ABC view
    - **Audio**
        - Shared Preview Play/Stop controls above the detail tabs (owner runtime-tested).
        - Broader transport and synchronized note beams/Score remain roadmap work.
    - **Structure**
        - Measures arranged by lines
        - Indicate
            - pickup and internal pickup
            - donor/complement bars
        - Measure identity mapping
    - **Beat Map**
        - Beats
        - Subdivisions
        - Pulsing emphasis
        - Metronome preview
        - Deferred; the initial Rhythm view is read-only and does not audition a metronome.
    - **Rhythm Rules**
        - Rhythm profile selection
        - Swing curve visualization
        - Default gracenote timing
    - **Embellishments**
        - List of embellishments
        - Variant selection
        - ABC/event visualization
    - **Performance**
        - TBD
        - Choose a model performance (e.g., pipe major)
        - Review performance as event list with times, notes, etc or notebeam
        - Add/modify/delete events/notebeam placement and duration
- **Control Panel**

    TBD, need to define the control panel. This would allow one to change the per play options and—maybe—most functions would default to that.


### Panel 2 Content - ABC

### **Purpose**

Show the tune’s ABC notation in a way that reflects the tune structure and allows inspection of both the Raw and Prepared ABC forms. In the future this will be part of the tunes ingestion process and allow the user to edit the raw ABC.

#### **Core Behavior**

- The panel displays **Prepared ABC** by default.
- A toggle button switches the view to **Raw ABC**.
- ABC text is shown as plain text.
- Line breaks in the ABC are preserved.
- Parts and Voice breaks in the ABC are preserved.
- Measure boundaries are visually indicated using “|” as in ABC.
- [If possible] Unlike normal ABC, these “|” are aligned so that the measures occupy the same portion of a line. Measures are padded with spaces to allow this.

#### **Layout**

- ABC text is shown in a scrollable text region.
- Part headers and line breaks follow the Prepared ABC formatting.
- When Raw ABC is shown, its original formatting is preserved exactly as written.

#### **Ingestion**

- A selected ABC is ingested as the sole active isolated candidate; reselecting a corrected file abandons the previous candidate.
- Ingestion must update the derived timing and structural layers while preserving authored fields and prior valid artifacts on failure.
- Batch ingestion remains available as a separate developer tool.
- Transactional publication and in-place re-ingestion of accepted tunes remain future work; the ABC view is read-only.

#### **Editing**

- Raw ABC is **read‑only** for now.
- Future versions will allow editing or creating new tunes by importing Raw ABC.

#### **Data**

- Prepared ABC is generated from Raw ABC using the existing ingestion process.
- The panel displays both forms but does not modify them.

### Panel 2 Content - Tune Structure

### Purpose

Visual representation of tune structure.

- Measures - Measures are drawn (based on the ABC) as rectangles and types of measures are distinguished (pickup, donor, normal).
- Lines - These rectangles are drawn sequentially, in lines reflecting line breaks encoded in the ABC.
- Parts - Lines may be organized into parts (based on the ABC) with the part preceded by a small textual header (Part 1)

#### Layout Rules

- Each line corresponds to a musical line in the score.
- Part headers (“Part A”, “Part B”) appear above first line of each part if they are included in the ABC. .
- Horizontal spacing fixed to the panel 2 window size (though the panel size may vary based on system and resolution). Measures may take up less than the full width. Most tunes have four measures per line: some have two and some may have 6 or up to 8.
- Measure height is fixed across all meters; only width varies to reflect beat count and maintain visual proportion.
- There is a placeholder column for partial pickup measures (initial; and internal)
- Measure proportions should approximate musical scores. height is fixed; width scales approximately with beat count, but may be visually tuned (min/max width) to keep rectangles looking proportionate and readable. See measure width rules below.
- Vertical spacing is consistent. It should allow at least one full part with repeats on screen—ideally two. A scroll bar allows scrolling if tune exceeds viewport height.

#### Measure Width Rules

- Each measure rectangle has a **base width** corresponding to a standard 4/4 measure.
- Width scales approximately with the number of beats in the measure.
    - Example: a 7/8 measure is roughly 1.75× the width of a 4/4 measure (7 beats vs 4 beats).
    - Example: a 6/8 measure is roughly 1.5× the width of a 4/4 measure.
- Scaling is **approximate**, not strictly proportional — the goal is visual balance, not mathematical precision.
- When multiple measures fit on a line (e.g., four 6/8 measures), the layout may reduce individual widths slightly to fit the line without horizontal scrolling.
- When fewer measures appear on a line (e.g., two 7/8 measures), each measure can use full proportional width.
- Beat subdivisions within a measure should maintain consistent spacing per beat, so longer meters appear naturally wider.

#### Measure Type Semantics

| Type | Shape | Content | Meaning |
| --- | --- | --- | --- |
| Normal | Full rectangle | Dark grey  | Standard measure |
| Pickup | Partial rectangle | Dark grey with internal light border | Initial pickup |
| Internal Pickup | Partial rectangle | Dark grey with internal light border | Pickup inside a part |
| Donor | Full rectangle | Dark grey with internal light border | Donates beats |
| Partial | Full rectangle | Dark grey with internal light border | Incomplete measure |

#### Example Measure

A two-part tune with four measures per line, eight per part, with each part repeated. The first part has an initial pick-up measure which is repeated. The measures with light interior borders are the pickup or donor measures.

!image.png

#### Data Sources

TBD. The Prepared ABC is ultimately the source of truth but most of this data has been extracted into the “layers” (tune structure, beat map, etc).

### Panel 2 Content - Beat Map

#### **Purpose**

Show the internal beat structure of each measure, including subdivisions and pulsing emphasis.

#### **Core Behavior**

- Each measure from the Structure view is shown almost in the same way. However now they become a container for its beats.
- Beats are drawn as smaller boxes inside the measure rectangle.
- Each beat box displays a **text number** (1, 2, 3, …) centered within it.
- Subdivisions can be shown as smaller boxes within each beat box when needed. This is most likely only the case when the time signature is written outside of the dominate note duration. For example 2/2 reels are common but primarily use eighth and quarter notes.

The Beat Map panel has two modes:

- **Beat Number Mode** – shows beat numbers (1, 2, 3, …)
- **Pulsing Mode** – shows pulsing values (e.g., 1.05, 0.9725, …)

**Layout**

- Beat boxes are evenly spaced horizontally within the measure rectangle.
- Vertical alignment matches the measure’s height from the Structure view.
- Beat numbering resets for each measure.
- Measures remain arranged in lines and parts exactly as in the Structure panel.

### Pulsing

- A pulsing rule view shows the same structure but instead of labeling each beat by the beat number (e.g., 1, 2, 3, 4) it shows weight of each beat, expressed as the % of 1 beat placed in the given beat.
    - A non-pulsed 4/4 would be 1 - 1 - 1 - 1.
    - A pulsed 4/4 may be 1.05, .9725, 1, .9725.
    - The sum of weighted beats will add up to the sum of beats in a measure. In the example, this is 4.
- Pulsing will be the same throughout the tune. (In complex suites where the tune structure shifts, we will handle those like multitune sets with each distinct part of the tune acting as a separate tune.)
- Thus we can use the optional control panel extension to show the detail of one measure This allows enough space to draw the beats and include the needed text (e.g., 0.9725 in my example.)
- The control panel in panel 1 will show pulsing controls when in this mode.
- These are TBD

#### Example (wireframe only)

This wireframe illustrates the Beat Map panel layout, showing numbered beat boxes within each measure and the optional pulsing control panel extension.

This shows the same tune as the Tune Structure example. Note the last measure of the first part the first time through is a donor measure. In this case the pickup measure is a full beat. In some cases this could be a partial beat.

Pulsing is set to slightly emphasize the first beat and to a lesser extent the third beat.

!image.png

#### **Data**

- Derived directly from the measure’s beat count and pulsing data (from the beat_map_layer).

### Panel 2 Content - **Rhythm Rules**

#### **Purpose**

Set the default rhythm for a tune, this is initially defined by the swing and the gracenote timing. Both of these elements can be varied by player preferences and as per-play variables.

Rhythm Rules controls **two tune‑level timing parameters**

1. **default gracenote duration in ms**

    A single value (ms) that defines the base duration of a gracenote.

    This feeds:

    - embellishment timing (via the embellishment library)
    - cut‑note duration when swing is applied

    This is set per tune but can be changed per‑player preference and per performance.

2. **default cut_multiplier for the tune**

    A scalar that determines how long the **cut** portion of a dot‑cut or cut‑dot pair is, relative to the gracenote duration.

    - **0** → “as written” (cut = 0.25, dot = 0.75)
    - **1** → cut = 1 × gracenote duration
    - **2** → cut = 2 × gracenote duration
    - **N** → cut = N × gracenote duration
    - **N** may be fractional (1.5)

    The dot gets the remainder of the pair’s total duration.

    The swing rules are already in game—this is just the interface to interact with the tunes default setting.

    This is set per tune but can be changed per‑player preference and per performance.

3. default BPM could be set here. This is currently in the ABC headers so would show in the tune info.
4.  Rhythm profile - a potential future expansion would include setting a default rhythm profile to a tune which would include a template of all these items.

    Rhythm Rules may be combined with another panel as it is so brief.


### Panel 2 Content - Embellishments

#### **Purpose**

Allow the player to inspect all embellishments found in the tune, see where they occur, and select which **variant** the tune uses.

- Panel 2 shows the list of embellishments in the tune and context data including the location.
- Control panel plus extension shows the embellishments data from the embellishment library and allows the user to cycle through the variants.

#### Panel 2 — Embellishment List + Context

Panel 2 contains a **table** with one row per *unique* embellishment found in the tune.

### **Left side: Embellishment List (table)**

Each row includes:

- **Embellishment name** (e.g., Throw on D, Birl, Grip, Taorluath)
- **Count** (how many times it appears in the tune)
- **Status** (exists in library / missing)
- **Context (**measure numbers)

### **Selection behavior**

- When the player selects a row, the embellishment is displayed in the control panel.
- The variant is the variant previously selected for the tune (if any) OR the default variant (as indicated in the embellishment library).
- The player can cycle through the variants of that embellishment. the data is updated in the control panel.

As the player cycles through variants:

- The fields update live.
- The tune’s selected variant is updated.

Currently this interface allows:

- No editing of embellishment library fields
- No adding new variants yet

The intent is that the player can select an alternative and preview the sound in the tune score/audio preview view

#### Embellishment fields in control panel

When the player selects an embellishment in Panel 2, Panel 1 shows **only these fields**:

1. **Embellishment Name** The human‑readable name (e.g., “Throw on D”, “Birl”, “Grip”)
2. **Variant #** The variant identifier (e.g., “Variant 1”, “Variant 2”, “Heavy”, “Light”). This is the selector the player cycles through.
3. **Pattern** The ABC representation of the embellishment (inside braces, without `{}`).
4. **Anchor** The alignment rule (e.g., anchor 1, anchor 4).
5. **Timing Ratio** The relative durations of each component. This is the core timing behavior.
6. **Default Variant Indicator** Whether this variant is the default.

#### **Panel 2 Content – Score Image View**

### **Purpose**

how the tune’s score images arranged like sheet music, using the existing score images. If they This panel displays the exact images that will be used in‑game, arranged according to the tune structure. It allows the player to visually inspect measure order, line breaks, pickups, and partial measures exactly as they will appear during gameplay.

Future versions may allow regenerating score images from ABC but currently this is done by manually executing a batch file in the tune folder.

### **Core Behavior**

- The panel displays **score images**.
- Images are arranged in **musical order**, respecting:
    - tune structure
    - part boundaries
    - line breaks
    - measure order
    - pickups and partial measures.
- Each measure is shown as its **final rendered image**, with no additional text or spacing.
- Images appear **exactly as they will be used in‑game**, including scaling and alignment.
- The panel does not modify images; it only displays them.

### **Layout**

- Score images are shown in a **scrollable region**.
- Measures are arranged **left‑to‑right**, forming lines according to the tune structure.
- Line breaks follow the Prepared ABC’s part and voice layout.
- For example, a 2‑part 4/4 tune with 8 repeated measures would display:

Code

```
image 1, image 2, image 3, image 4,
image 5, image 6, image 7, image 8,
image 9, ...
```

- Pickups and partial measures are displayed exactly as rendered.
- Pickups are placed in a left column reserved for that purpose.
- Images are scaled to match the screen size.

#### **Control Panel – Audio Preview**

**Bounded implementation (owner runtime-tested):** Preview Play/Stop is available above
the detail tabs for an accepted tune or the current fully ingested session candidate. It plays
all voices once from the beginning, including opening pickups and leading ornaments.
Accepted tunes use displayed BPM/swing/grace preferences; candidates use their compiled
tempo default, automatic grace/zero swing and validated manifest-authored profiles.
There is no gameplay handoff, scoring/history/report run or Score synchronization.
Changing the source, part or preferences, replacing the candidate, closing the Workbench,
opening MIDI settings/calibration or entering gameplay stops preview. Cancelled ABC selection
preserves the candidate and preview position. Missing/invalid tune data and unavailable MIDI
output are reported. The existing manual Score-render workflow is unchanged.

**Roadmap beyond this slice:** count-in, metronome, selected starting measure, seek, loop,
pause, synchronized measure outlining and preview-local candidate settings are not implemented.
The broader controls and layout below describe that future scope, not current behavior.

### **Purpose**

Provide basic audio playback controls so the player can preview the tune using the **current timing and variant settings**. The preview plays the tune exactly as it would sound in‑game, using:

- current BPM
- current gracenote duration
- current swing settings
- current embellishment variants
- current performance model settings (future)

This allows the player to hear how structural, timing, and embellishment choices affect the tune.

This is available from the score image panel, the ABC panel, and the tune structure panel.

### **Core Behavior**

- The control panel displays **audio preview controls** whenever a tune is selected.
- Pressing **Play** plays the tune from the selected starting measure.
- Playback respects:
    - BPM
    - count‑in measures
    - metronome setting
    - embellishment variants
    - timing model
- Playback stops when the user presses **Stop** or when the tune ends.
- The preview uses the same audio engine as in‑game playback.
- In the ABC, tune structure, or score image panel the curren tmeasure in panel 2 is outlined in yellow as the tune plays.

### **Audio Preview Controls**

The following fields appear in the control panel:

1. **Count‑In Measures**
Number of measures played before the tune begins.
Used for tempo reference and metronome alignment.
2. **Starting Measure**
The measure number where playback begins.
Allows quick auditioning of specific sections.
3. **BPM**
The tempo used for playback.
Matches the tune’s current BPM setting.
4. **Metronome Mode**
    - **Drums** (pipe band style)
    - **Click** (simple metronome)
    - **Off**
    Metronome plays during count‑in and optionally during playback.
5. **Play / Stop Buttons**
    - **Play** begins playback from the selected measure.
    - **Stop** halts playback immediately.

### **Layout**

- Audio preview controls appear in the **control panel** (Panel 1), below global timing controls.
- Controls are grouped together in a compact block:
    - Count‑in
    - Starting measure (forward and back, < _ > )
    - BPM
    - Metronome
    - Play/Stop
- The panel remains consistent across all Panel 2 views (ABC, Score Image, Embellishments, Performance).