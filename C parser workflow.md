The active path is the new manifest-backed compiler, not the older Excel/VBA parser described in the score plan. I have the end-to-end trace; next I’m checking the parser’s token and output schemas directly so the explanation can be exact about constructs that are preserved, discarded, or deferred.




The parser’s core model is now clear: it expands repeat tokens before positional annotation, derives structure solely from the first voice, and stores only note events in L2 with preceding ornament tokens pending until the next note. I’m following the remaining annotation and run-build code to pin down pickups, rests, beat/division math, pulse/pointing rewrites, and the final scheduler-event shape.






One important mismatch has surfaced between the design contract and implementation: the contract says ornament host direction comes from the library anchor, but compiled L2 currently attaches every {...} token forward to the next note with provisional anchor: 1; run-build later resolves the catalog anchor and can reassign "trail" to the previous host. I’m reading that code and UID helpers closely so this caveat is represented accurately, not as idealized design.





The implementation does not currently create explicit “internal pickup” or general “partial measure” record types. It infers downbeat anchors from bar timing, labels only pre-first-downbeat material as measure 0, labels ordinary short spans by their measured duration, and only adds a special pickup_complement role when the final matching short measure completes an opening pickup. I’m doing the last schema/validation pass, then I’ll present the full workflow with these limitations called out.






The final schema check confirms UID identity is positional and integer-quantized: measure_uid = m:<part>:<expanded_index>, while event UIDs include voice, measure, beat, floored units-within-beat, and an ordinal. That quantization, first-voice structural authority, and the limited repeat state machine are the three biggest constraints a Prepared ABC layer must mirror or deliberately replace.

Read scr_preprocess_tune.gml, lines 1200 to 1245

Current Active Pipeline

The active implementation is in scr_tune_abc_parse.gml and scr_tune_compile.gml. The older Excel parser is no longer the runtime authority.

1. Raw ABC Ingestion
Manifest-backed loading reads the ABC named by tune.meta.json. If the compiled cache is missing or its provenance hash no longer matches, tune_compile() rebuilds it.

Header processing:

Line endings are normalized.
Empty lines and full-line % comments are removed.
Single-letter information fields such as T:, M:, L:, Q:, K:, R: are collected.
Only the first occurrence of each field is retained.
V: fields are handled separately as voices.
Inline comments are not explicitly stripped.
Body processing removes all header lines and concatenates the remaining lines.

Recognized Tokens
abc_tokenize() recognizes:

ABC	Token
A, c2, G/2, z	note
{gde}	embellishment
|	bar
||	double_bar
|], ]|	end_bar
[|	start_bar
|:, [|:	repeat_start
:|	repeat_end
[1, |1	ending1
[2, |2	ending2
(2, (3, (4, (3:2	tuplet
> / < attached to notes	broken rhythm
- attached to notes	forward tie
~	durationless decoration
Simplified or Unsupported Syntax
Accidentals ^, _, and = do not survive as pitch information. ^ and _ are skipped as unknown characters; = is explicitly skipped.
Octave markers are scanned but discarded from the parsed note identity.
Chords such as [CEG] are not modeled as chords; brackets are skipped and notes become sequential events.
Grace-note braces are treated as one opaque ornament pattern, not individual ABC notes.
Slur-opening ( is ignored unless followed by tuplet digits.
Every ) becomes tuplet_end, even when it is really a slur close.
Beam grouping is not retained.
Decorations such as ~ produce tokens but no compiled event.
Endings beyond [1 and [2 are unsupported.
Nested repeats are unsupported.
A bare :| does not imply “repeat from tune start.”
Bare duration / and repeated slashes such as // are not parsed correctly; explicit /2, /4, etc. are required.
2. Meter and Durations
scr_tune_abc_parse.gml:440 derives:


The formulas are:

unitsPerBeat
=
1
/
meterDenominator
𝐿
unitsPerBeat=
L
1/meterDenominator
​

unitsPerMeasure
=
meterNumerator
×
unitsPerBeat
unitsPerMeasure=meterNumerator×unitsPerBeat
For M:6/8, L:1/8, the parser therefore uses six one-eighth-note beats, not two compound beats. Grouping into two dotted-quarter pulses is a separate runtime rhythm-profile concern.

Defaults are M:4/4 and L:1/8. C becomes 4/4; C| becomes 2/2.

Note duration suffixes produce unit-note multiples:

A → 1
A2 → 2
A/2 → 0.5
A3/2 → 1.5
Tuplets multiply durations by:

(3 → 2/3
(2 → 3/2
(4 → 3/4
Other counts →
(
𝑛
−
1
)
/
𝑛
(n−1)/n
Ties merge immediately adjacent same-letter note tokens into one event and sum their durations.

Broken rhythm rewrites adjacent pairs to 1.5/0.5 or 0.5/1.5 proportions. A later inference pass also recognizes already-written 1.5 + 0.5 pairs.

3. Repeat and Ending Expansion
scr_tune_abc_parse.gml:364 operates on each voice independently.

For a simple repeat:


the output is conceptually:


For first and second endings, it buffers:

Repeat main body.
First ending.
Following second ending.
It emits:


The second ending closes at a double/end bar or at end of input.

Important limitations:

Repeat structure is erased after expansion.
Synthetic double_bar tokens are inserted between passes.
No repeat-block identity is retained in L0.
Physical source measures cannot be recovered from compiled output.
Only first/second endings are modeled.
Nested repeats and more elaborate ABC repeat conventions are not supported.
This is the main reason a Prepared ABC representation should be generated before this destructive flattening step.

4. Bar Phase, Pickups, and Measures
After token expansion, scr_tune_abc_parse.gml:482 creates a running unit timeline. Bar tokens become zero-duration structure events at the current total_units.

scr_tune_abc_parse.gml:787 then:

Collects unique nonzero bar positions.
Uses the gap between the first two bars as the effective measure length when available.
Otherwise uses the M:/L: calculated measure length.
Treats a first bar shorter than that effective length as an opening pickup.
Selects other bar positions as downbeats when their preceding or following gap approximately matches the effective length.
The tolerance is 20% of the effective measure length, with a minimum of 0.2 units.

Positions before the first inferred downbeat become measure 0. Later downbeat anchors produce measures 1, 2, and so on.

What Is Not Implemented
There is no explicit general partial_measure role.
There is no explicit internal-pickup record type.
Internal short spans may influence inferred downbeat anchors, but they remain ordinary short canonical measures.
Implicit missing bar lengths are not filled with rests.
A short measure is represented only by actual_beats < expected_beats.
Structural ABC parts are not parsed. L0 always contains part "1".
An opening measure 0 receives pickup_role: "pickup_head". The compiler searches backward for a short measure whose duration completes its expected beat budget and marks that measure pickup_complement.

5. Position Annotation
Every flat event receives:


beat is one-based. division is the fractional position through the beat:

division
=
unitsIntoBeat
unitsPerBeat
division=
unitsPerBeat
unitsIntoBeat
​

Despite the name, it is a fraction, not an integer subdivision index.

Each voice computes its own phase map and restarts total_units from zero. However, L0 structure is built exclusively from the first voice. Other voices are expected to align structurally with it.

6. Flat Intermediate Events
Before compilation, each voice contains:


Semantics:

written is duration in L: units.
total_units is absolute onset from the expanded tune start.
Bar events have zero duration.
Ornament events have zero duration and share the following note’s onset.
Rests use type: "note" with letter: "".
The rest representation is currently unsafe in the compiled run path: it becomes an L2 note and an empty letter later falls through MIDI lookup to the fallback pitch 55, rather than producing silence.

abc_populate_embellishment_targets() scans backward and forward to add emb_preceding and emb_target, although L2 compilation later recomputes the prior note and binds the attachment forward.

7. Canonical Compiled Structure
The final compiled envelope is:


L0 Measure Record

Measure numbering is the measure number assigned after repeat expansion. Both expanded_index and canonical_measure currently contain that same number.

Canonical boundaries are the minimum and maximum event extents assigned to each inferred measure, not preserved source-bar spans.

Measure UID format:


Example:


L1 Beat Record

The number of beats is:

⌈
measure.endUnits
−
measure.startUnits
unitsPerBeat
⌉
⌈
unitsPerBeat
measure.endUnits−measure.startUnits
​
 ⌉
Thus short and partial measures naturally receive fewer beat records.

L2 Event Record
Only note events survive into L2:


Event UID format:


The within-beat UID component is floored to a whole unit. Fractional positions therefore rely on ordinal to avoid collisions.

Attachments currently look like:


Every ornament token is initially attached to the following note. The embellishment library’s actual anchor is resolved only during run construction.

8. Runtime Transformations
run_build() performs:

Resolve BPM, MIDI channels, grace duration, pointing, and pulse profiles.
Clone each voice’s L2 events.
Apply pointing to explicit broken-rhythm pairs while preserving pair duration.
Apply head/tail cuts in unit space.
Flatten voices.
Warp positions through the pulse profile while preserving measure boundaries.
Convert units to milliseconds.
Emit note-on, note-off, and beat/bar marker events.
Expand ornaments after final host timing is known.
Sort by time with note_off → marker → note_on precedence.
The timing-map stage exists but is currently a no-op.

Ornaments consume no compile-time units. At runtime their components steal milliseconds from the preceding note and/or host according to the resolved anchor. Missing definitions or any "trail" ornament currently cause the entire projected run to be cleared; trail support is explicitly deferred in scr_tune_compile.gml:811.

Runtime events use:


Prepared ABC Implications
A Prepared ABC layer should sit between tokenization and destructive repeat expansion. It needs to preserve:

Source measure identity separately from playback measure identity.
Repeat-block and ending membership.
Exact source bar boundaries.
Explicit pickup/partial classification.
Voice alignment against one shared structure.
Original ABC text or token slices per physical measure.
A playback sequence mapping each canonical expanded measure back to its physical source measure.
Unsupported syntax diagnostics before score rendering.
Rests as real silent spans.
Accidentals, octave, chords, slurs, and beam grouping if score rendering depends on them.
The current canonical compiler is suitable as a playback-linear representation, but it is not sufficient by itself to reconstruct notation segmentation because repeat identity and physical-measure provenance have already been discarded.