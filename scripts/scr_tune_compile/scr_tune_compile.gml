// Compile pipeline stage registry and compiled-tune validator.
// See TUNE_PIPELINE_CONTRACT.md §6 (compile/run boundary) and §10 (stage ordering).
//
// Every stage below is a no-op stub. Stages are filled in by later phases; a deferred
// feature stays a no-op in the list rather than being absent from it.

/// @function tune_compiled_create_empty(_tune_uid)
/// @description Create the compiled-tune envelope with all layers empty.
/// @param {string} [_tune_uid]  Stable tune identity (folder slug)
/// @returns {struct}  Compiled tune carrying layers L0, L1, L2 and L4
function tune_compiled_create_empty(_tune_uid = "") {
	return {
		schema_version: TUNE_PIPELINE_SCHEMA_VERSION,
		tune_uid: tune_uid_sanitize_token(_tune_uid),
		provenance: undefined,

		meter: "",
		voices: [],

		structure: { parts: [], measures: [] },   // L0
		beat_grid: { beats: [] },                 // L1 — unit space only; ms is a run-time projection
		events: {},                               // L2 — voice name -> array of events
		annotations: []                           // L4
	};
}

/// @function tune_compile_context(_abc_text, _tune_config, _tune_uid, _output_prefix)
/// @description Build the mutable context threaded through every compile stage.
/// @param {string} _abc_text      ABC source text
/// @param {struct} _tune_config   Resolved tune configuration
/// @param {string} [_tune_uid]    Stable tune identity
/// @param {string} [_output_prefix] Level-file path prefix with no extension, e.g.
///                                <dir>compiled/<stem>; when non-empty each stage writes its
///                                own Level file (§3, §8) as it produces that layer
/// @returns {struct}  {abc_text, config, compiled, diagnostics, tokens, output_prefix}
function tune_compile_context(_abc_text, _tune_config, _tune_uid = "", _output_prefix = "") {
	return {
		abc_text: string(_abc_text),
		config: is_struct(_tune_config) ? _tune_config : {},
		compiled: tune_compiled_create_empty(_tune_uid),
		diagnostics: tune_diagnostics_create(),
		parsed: undefined,
		tokens: [],
		output_prefix: string(_output_prefix)
	};
}

/// @function tune_compile_write_level_file(_ctx, _suffix, _doc)
/// @description Write one Level file when the context names an output prefix; a no-op
///              otherwise (e.g. validation-only compiles in tests).
/// @param {struct} _ctx     Compile context
/// @param {string} _suffix  Level suffix, e.g. "structure.json"
/// @param {struct} _doc     Document containing only that layer's data
/// @returns {undefined}
/// @writes <output_prefix>.<suffix> when _ctx.output_prefix is set
function tune_compile_write_level_file(_ctx, _suffix, _doc) {
	var _prefix = _ctx[$ "output_prefix"];
	if (string(_prefix) == "") return;

	var _path = string(_prefix) + "." + _suffix;
	if (!scr_path_ensure_parent_dir(_path)) {
		tune_diagnostics_add(_ctx[$ "diagnostics"], TUNE_DIAG_WARNING, "level_file_directory_failed",
			"Could not create directory for Level file " + _path + ".");
		return;
	}
	if (!tune_author_write_text(_path, json_stringify(_doc))) {
		tune_diagnostics_add(_ctx[$ "diagnostics"], TUNE_DIAG_WARNING, "level_file_write_failed",
			"Could not write Level file " + _path + ".");
	}
}

// ---------------------------------------------------------------------------
// tune_compile stages (§10) — pure, cacheable, stored
// ---------------------------------------------------------------------------

/// @function tune_compile_stage_parse_abc(_ctx)
/// @description Stage 1: parse every voice into unit-space flat events.
///              Repeat expansion happens inside this pass per voice, so stage 2 is a no-op.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_parse_abc(_ctx) {
	var _parsed = abc_parse_tune(_ctx[$ "abc_text"], _ctx[$ "diagnostics"]);
	_ctx[$ "parsed"] = _parsed;

	var _compiled = _ctx[$ "compiled"];
	var _consts = _parsed[$ "consts"];
	var _headers = _parsed[$ "headers"];

	_compiled[$ "meter"] = string(_consts[$ "meter"]);
	_compiled[$ "title"] = string(_headers[$ "t"] ?? "");
	_compiled[$ "composer"] = string(_headers[$ "c"] ?? "");
	_compiled[$ "rhythm_type"] = string(_headers[$ "r"] ?? "");
	_compiled[$ "unit_note_length"] = string(_consts[$ "unit_note_length"]);

	var _tempo = abc_parse_tempo(_headers[$ "q"] ?? "");
	_compiled[$ "tempo_default"] = _tempo[$ "bpm"];
	_compiled[$ "tempo_beat_unit_fraction"] = _tempo[$ "beat_unit_fraction"];

	var _voices = _parsed[$ "voices"];
	var _names = [];
	for (var _i = 0; _i < array_length(_voices); _i++) {
		array_push(_names, _voices[_i].voice_name);
	}
	_compiled[$ "voices"] = _names;

	if (array_length(_voices) == 0) {
		tune_diagnostics_add(_ctx[$ "diagnostics"], TUNE_DIAG_ERROR, "abc_no_voices",
			"ABC produced no playable voices.");
	}
}

/// @function tune_compile_stage_expand_repeats(_ctx)
/// @description Stage 2: repeats are already flattened per voice by stage 1.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_expand_repeats(_ctx) { }

/// @function tune_compile_stage_build_structure(_ctx)
/// @description Stage 3: build L0 from the first voice's bar positions. Measure 0 is a pickup;
///              a pickup is paired with the short measure that completes its beat budget.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_build_structure(_ctx) {
	var _parsed = _ctx[$ "parsed"];
	var _voices = _parsed[$ "voices"];
	if (array_length(_voices) == 0) return;

	var _consts = _parsed[$ "consts"];
	var _units_per_beat = _consts[$ "units_per_beat"];
	var _expected_beats = _consts[$ "beats_per_measure"];
	var _events = _voices[0].events;

	// Collect measure spans in the order they first appear.
	var _measures = [];
	var _seen = {};
	for (var _i = 0; _i < array_length(_events); _i++) {
		var _e = _events[_i];
		var _m = _e.measure;
		var _key = string(_m);

		if (!variable_struct_exists(_seen, _key)) {
			var _uid = tune_uid_measure("1", _m);
			var _rec = {
				measure_uid: _uid,
				part_id: "1",
				expanded_index: _m,
				canonical_measure: _m,
				start_units: _e.total_units,
				end_units: _e.total_units,
				expected_beats: _expected_beats,
				actual_beats: 0,
				pickup_role: (_m == 0) ? "pickup_head" : "none",
				complement_uid: ""
			};
			variable_struct_set(_seen, _key, _rec);
			array_push(_measures, _rec);
		}

		var _cur = variable_struct_get(_seen, _key);
		_cur.end_units = max(_cur.end_units, _e.total_units + real(_e.written));
	}

	for (var _i = 0; _i < array_length(_measures); _i++) {
		var _rec = _measures[_i];
		_rec.actual_beats = (_rec.end_units - _rec.start_units) / _units_per_beat;
	}

	// A pickup is completed by the last short measure; pair them so loops stay whole.
	if (array_length(_measures) > 0 && _measures[0].pickup_role == "pickup_head") {
		var _head = _measures[0];
		var _need = _head.expected_beats - _head.actual_beats;
		for (var _i = array_length(_measures) - 1; _i >= 1; _i--) {
			if (abs(_measures[_i].actual_beats - _need) < 0.01) {
				_measures[_i].pickup_role = "pickup_complement";
				_measures[_i].complement_uid = _head.measure_uid;
				_head.complement_uid = _measures[_i].measure_uid;
				break;
			}
		}
		if (_head.complement_uid == "") {
			tune_diagnostics_add(_ctx[$ "diagnostics"], TUNE_DIAG_WARNING, "pickup_no_complement",
				"Pickup of " + string(_head.actual_beats)
				+ " beats has no matching short measure.", { measure_uid: _head.measure_uid });
		}
	}

	var _compiled = _ctx[$ "compiled"];
	_compiled[$ "structure"] = {
		parts: [{ part_id: "1", measure_count: array_length(_measures) }],
		measures: _measures,
		bars: tune_structure_bar_spans(_events, _voices[0].phase, _measures,
			_consts[$ "units_per_measure"])
	};

	tune_compile_write_level_file(_ctx, "structure.json", {
		schema_version: TUNE_PIPELINE_SCHEMA_VERSION,
		tune_uid: _compiled[$ "tune_uid"],
		meter: _compiled[$ "meter"],
		voices: _compiled[$ "voices"],
		structure: _compiled[$ "structure"]
	});
}

/// @function tune_structure_bar_spans(_events, _phase, _measures, _units_per_measure)
/// @description Build the bar-faithful score-alignment layer: one span per written ABC bar,
///              including the pickup fragments that `measures[]` merges into their host measure.
///              Score rendering aligns to this list (the engraver emits one image per ABC bar of
///              the same prepared.abc); playback and scoring identity stay on `measures[]`, so
///              nothing here re-keys an event UID.
/// @param {array}  _events             Flat parsed events for the reference voice
/// @param {struct} _phase              Bar phase map: downbeats and effective measure length
/// @param {array}  _measures           Built L0 measures, used to attach each bar to its owner
/// @param {real}   _units_per_measure  Fallback when the phase map reports no effective length
/// @returns {array}  Bars in written order, index-aligned to the engraver's image list
function tune_structure_bar_spans(_events, _phase, _measures, _units_per_measure) {
	var _eps = 0.0001;
	var _effective = is_struct(_phase) ? real(_phase[$ "effective_measure_units"] ?? 0) : 0;
	if (_effective <= 0) _effective = _units_per_measure;

	var _total_units = 0;
	for (var _i = 0; _i < array_length(_measures); _i++) {
		_total_units = max(_total_units, real(_measures[_i][$ "end_units"] ?? 0));
	}
	if (_total_units <= 0) return [];

	// Bar lines carry the running unit total, so they are the written bar boundaries. A line break
	// commonly writes the same boundary twice ("...|" then "|..."), hence the duplicate check.
	var _bounds = [0];
	for (var _i = 0; _i < array_length(_events); _i++) {
		var _e = _events[_i];
		if (_e.type != "structure") continue;
		if (string(_e[$ "structure"] ?? "") != "bar") continue;

		var _u = real(_e.total_units);
		if (_u <= _eps || _u >= _total_units - _eps) continue;
		if (abs(_u - _bounds[array_length(_bounds) - 1]) <= _eps) continue;
		array_push(_bounds, _u);
	}
	array_push(_bounds, _total_units);

	var _downbeats = is_struct(_phase) ? _phase[$ "downbeats"] : [];
	if (!is_array(_downbeats)) _downbeats = [];

	var _bars = [];
	for (var _b = 0; _b + 1 < array_length(_bounds); _b++) {
		var _start = _bounds[_b];
		var _end = _bounds[_b + 1];
		var _duration = _end - _start;
		if (_duration <= _eps) continue;

		var _on_downbeat = false;
		for (var _d = 0; _d < array_length(_downbeats); _d++) {
			if (abs(real(_downbeats[_d]) - _start) <= _eps) { _on_downbeat = true; break; }
		}

		// A short bar starting on a downbeat completes an earlier pickup; a short bar starting
		// off the downbeat is itself a pickup into the next measure.
		var _role = "full";
		if (_duration < _effective - _eps) _role = _on_downbeat ? "complement" : "pickup";

		var _owner = "";
		for (var _m = 0; _m < array_length(_measures); _m++) {
			var _mm = _measures[_m];
			if (_start >= real(_mm[$ "start_units"]) - _eps && _start < real(_mm[$ "end_units"]) - _eps) {
				_owner = string(_mm[$ "measure_uid"]);
				break;
			}
		}

		array_push(_bars, {
			bar_index: array_length(_bars),
			start_units: _start,
			end_units: _end,
			duration_units: _duration,
			role: _role,
			is_pickup: (_role == "pickup"),
			measure_uid: _owner
		});
	}
	return _bars;
}

/// @function tune_compile_stage_build_beat_grid(_ctx)
/// @description Stage 4: build L1 in unit space. Milliseconds are a run-time projection.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_build_beat_grid(_ctx) {
	var _parsed = _ctx[$ "parsed"];
	var _consts = _parsed[$ "consts"];
	var _units_per_beat = _consts[$ "units_per_beat"];

	var _compiled = _ctx[$ "compiled"];
	var _structure = _compiled[$ "structure"];
	var _measures = _structure[$ "measures"];

	var _beats = [];
	for (var _i = 0; _i < array_length(_measures); _i++) {
		var _m = _measures[_i];
		var _count = ceil((_m.end_units - _m.start_units) / _units_per_beat);
		for (var _b = 1; _b <= _count; _b++) {
			array_push(_beats, {
				beat_uid: tune_uid_beat(_m.measure_uid, _b),
				measure_uid: _m.measure_uid,
				beat_index: _b,
				units_from_start: _m.start_units + (_b - 1) * _units_per_beat,
				weight: 1
			});
		}
	}

	_compiled[$ "beat_grid"] = {
		units_per_beat: _units_per_beat,
		beats_per_measure: _consts[$ "beats_per_measure"],
		units_per_measure: _consts[$ "units_per_measure"],
		beats: _beats
	};

	tune_compile_write_level_file(_ctx, "beatgrid.json", {
		schema_version: TUNE_PIPELINE_SCHEMA_VERSION,
		tune_uid: _compiled[$ "tune_uid"],
		beat_grid: _compiled[$ "beat_grid"]
	});
}

/// @function tune_compile_stage_build_events(_ctx)
/// @description Stage 5: build L2 per voice with grid-reference UIDs. Ornaments are stored as
///              unexpanded attachments on their host note; components appear only at run time.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_build_events(_ctx) {
	var _parsed = _ctx[$ "parsed"];
	var _voices = _parsed[$ "voices"];
	var _consts = _parsed[$ "consts"];
	var _units_per_beat = _consts[$ "units_per_beat"];

	var _out = {};

	for (var _v = 0; _v < array_length(_voices); _v++) {
		var _voice = _voices[_v];
		var _name = _voice.voice_name;
		var _events = _voice.events;

		var _list = [];
		var _tracker = tune_uid_ordinal_tracker();
		var _pending = [];
		var _pending_broken_pair = undefined;

		for (var _i = 0; _i < array_length(_events); _i++) {
			var _e = _events[_i];

			if (_e.type == "embellishment") {
				var _voice_family = embellishment_voice_canonical(_name);
				if (_voice_family == "none") continue;
				var _pattern = string_replace_all(string_replace_all(_e.emb_literal, "{", ""), "}", "");
				var _prior_note = "";
				if (array_length(_list) > 0) _prior_note = string(_list[array_length(_list) - 1][$ "letter"] ?? "");
				array_push(_pending, { pattern: _pattern, anchor: 1, prior_note: _prior_note,
					voice: _voice_family });
				continue;
			}
			if (_e.type != "note") continue;

			var _measure_uid = tune_uid_measure("1", _e.measure);
			var _units_into_beat = round(_e.total_units
				- (_e.total_units - (_e.division * _units_per_beat)));
			var _pos_key = tune_uid_event_position_key(_name, _measure_uid, _e.beat, _units_into_beat);
			var _ordinal = tune_uid_next_ordinal(_tracker, _pos_key);

			var _event_uid = tune_uid_event(_name, _measure_uid, _e.beat, _units_into_beat, _ordinal);
			var _event_rec = {
				event_uid: _event_uid,
				measure_uid: _measure_uid,
				beat_index: _e.beat,
				units_from_beat_start: _units_into_beat,
				ordinal: _ordinal,
				letter: _e.letter,
				written_units: _e.written,
				total_units: _e.total_units,
				is_dotted: bool(_e[$ "is_dotted"] ?? false),
				beamed_to_next: bool(_e[$ "beamed_to_next"] ?? false),
				beamed_from_prev: bool(_e[$ "beamed_from_prev"] ?? false),
				has_ornament: (array_length(_pending) > 0),
				attachments: _pending
			};

			if (is_struct(_pending_broken_pair)) {
				_event_rec[$ "broken_pair_uid"] = _pending_broken_pair[$ "broken_pair_uid"];
				_event_rec[$ "broken_role"] = _pending_broken_pair[$ "second_role"];
				_event_rec[$ "broken_pair_total_units"] = _pending_broken_pair[$ "total_units"];
				_pending_broken_pair = undefined;
			}

			var _broken_dir = string(_e.broken_dir ?? "");
			if (_broken_dir != "" && (_i + 1) < array_length(_events) && _events[_i + 1].type == "note") {
				var _first_role = (_broken_dir == "dotcut") ? "long" : "short";
				var _second_role = (_broken_dir == "dotcut") ? "short" : "long";
				var _pair_total = real(_e.written) + real(_events[_i + 1].written);
				_event_rec[$ "broken_pair_uid"] = _event_uid;
				_event_rec[$ "broken_role"] = _first_role;
				_event_rec[$ "broken_pair_total_units"] = _pair_total;
				_pending_broken_pair = {
					broken_pair_uid: _event_uid,
					second_role: _second_role,
					total_units: _pair_total
				};
			}

			array_push(_list, _event_rec);
			_pending = [];
		}

		if (array_length(_pending) > 0) {
			tune_diagnostics_add(_ctx[$ "diagnostics"], TUNE_DIAG_WARNING, "ornament_no_host",
				string(array_length(_pending)) + " ornament(s) in voice '" + _name
				+ "' have no following note to attach to.");
		}

		variable_struct_set(_out, _name, _list);
	}

	_ctx[$ "compiled"][$ "events"] = _out;

	tune_compile_write_level_file(_ctx, "events.json", {
		schema_version: TUNE_PIPELINE_SCHEMA_VERSION,
		tune_uid: _ctx[$ "compiled"][$ "tune_uid"],
		events: _out
	});
}

/// @function tune_compile_stage_attach_annotations(_ctx)
/// @description Stage 6: attach L4 from compile config; target resolution is enforced by validation.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_attach_annotations(_ctx) {
	var _annotations = _ctx[$ "config"][$ "annotations"];
	_ctx[$ "compiled"][$ "annotations"] = is_array(_annotations) ? _annotations : [];
}

/// @function tune_compile_stage_stamp_provenance(_ctx)
/// @description Stage 7: stamp provenance onto the compiled tune.
/// @param {struct} _ctx  Compile context
/// @returns {undefined}
function tune_compile_stage_stamp_provenance(_ctx) {
	var _compiled = _ctx[$ "compiled"];
	_compiled[$ "provenance"] = tune_provenance_create(_ctx[$ "abc_text"], _ctx[$ "config"]);

	tune_compile_write_level_file(_ctx, "provenance.json", {
		tune_uid: _compiled[$ "tune_uid"],
		provenance: _compiled[$ "provenance"]
	});
}

/// @function tune_compile_stages()
/// @description The ordered compile stage list. Order is contractual — see §10.
/// @returns {array}  Array of {name, fn}
function tune_compile_stages() {
	return [
		{ name: "parse_abc",          fn: tune_compile_stage_parse_abc },
		{ name: "expand_repeats",     fn: tune_compile_stage_expand_repeats },
		{ name: "build_structure",    fn: tune_compile_stage_build_structure },
		{ name: "build_beat_grid",    fn: tune_compile_stage_build_beat_grid },
		{ name: "build_events",       fn: tune_compile_stage_build_events },
		{ name: "attach_annotations", fn: tune_compile_stage_attach_annotations },
		{ name: "stamp_provenance",   fn: tune_compile_stage_stamp_provenance }
	];
}

/// @function tune_compile(_abc_text, _tune_config, _tune_uid, _output_prefix)
/// @description Run the compile stage list. Pure with respect to the returned layers: same
///              inputs produce identical layers regardless of `_output_prefix`. Never runs
///              during active playback — see contract invariant 13.
/// @param {string} _abc_text     ABC source text
/// @param {struct} _tune_config  Resolved tune configuration
/// @param {string} [_tune_uid]   Stable tune identity
/// @param {string} [_output_prefix] Level-file path prefix with no extension, matching the
///                                <Tune>.compiled.json stem; when non-empty, each stage writes
///                                its Level file (§3, §8) alongside the combined compiled cache
/// @returns {struct}  {compiled, diagnostics, ok}
/// @reads   none
/// @writes  <output_prefix>.{structure,beatgrid,events,provenance}.json when `_output_prefix`
///          is given
/// @objects none
/// @callers tune_author_create_from_abc, scr_tune_load_manifest_struct
function tune_compile(_abc_text, _tune_config, _tune_uid = "", _output_prefix = "") {
	var _ctx = tune_compile_context(_abc_text, _tune_config, _tune_uid, _output_prefix);
	var _diagnostics = _ctx[$ "diagnostics"];
	var _stages = tune_compile_stages();

	for (var _i = 0; _i < array_length(_stages); _i++) {
		var _stage = _stages[_i];
		var _fn = _stage[$ "fn"];
		_fn(_ctx);
		if (tune_diagnostics_has_errors(_diagnostics)) break;
	}

	var _compiled = _ctx[$ "compiled"];
	tune_diagnostics_merge(_diagnostics, tune_compiled_validate(_compiled));

	return {
		compiled: _compiled,
		diagnostics: _diagnostics,
		ok: !tune_diagnostics_has_errors(_diagnostics)
	};
}

/// @function tune_compiled_voice_map(_compiled, _voice)
/// @description Return a view of one unexpanded voice from compiled L2 data.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {string} _voice  Voice name to select
/// @returns {struct}  {voice, events, source} view over compiled events
function tune_compiled_voice_map(_compiled, _voice) {
	if (!is_struct(_compiled)) return { voice: "", events: [], source: "compiled.events", voice_kind: "unknown", applies_bagpipe_rules: false };
	var _events = _compiled[$ "events"];
	if (!is_struct(_events)) return { voice: "", events: [], source: "compiled.events", voice_kind: "unknown", applies_bagpipe_rules: false };

	var _selected = string(_voice);
	if (!variable_struct_exists(_events, _selected)) {
		var _voices = variable_struct_get_names(_events);
		_selected = (array_length(_voices) > 0) ? string(_voices[0]) : "";
	}
	var _list = (_selected != "") ? variable_struct_get(_events, _selected) : [];
	if (!is_array(_list)) _list = [];
	var _is_bagpipe = tune_voice_is_bagpipe(_selected);
	return {
		voice: _selected,
		events: _list,
		source: "compiled.events",
		voice_kind: _is_bagpipe ? "bagpipe" : "backing",
		applies_bagpipe_rules: _is_bagpipe
	};
}

/// @function tune_voice_is_bagpipe(_voice)
/// @description Identify voices that receive bagpipe rhythm and embellishment rules.
/// @param {string} _voice  Compiled voice name
/// @returns {bool} True for bagpipe voices, false for backing voices
function tune_voice_is_bagpipe(_voice) {
	var _name = string_lower(string(_voice));
	return _name == "pipes"
		|| string_pos("pipes_", _name) == 1
		|| _name == "melody"
		|| _name == "harmony1"
		|| _name == "harmony2"
		|| _name == "harmony3";
}

/// @function tune_voice_map_apply_rhythm(_voice_map, _pointing_profile)
/// @description Create an independent unit-space working view for one voice.
///              The identity rule preserves compiled L2 until rhythm rules are configured.
/// @param {struct} _voice_map  Compiled voice-map view
/// @param {struct} _pointing_profile  Resolved pointing profile
/// @returns {struct}  Per-run voice map with copied events
function tune_voice_map_apply_rhythm(_voice_map, _pointing_profile) {
	var _source = is_struct(_voice_map) ? _voice_map[$ "events"] : [];
	var _working = [];
	for (var _i = 0; _i < array_length(_source); _i++) {
		var _source_event = _source[_i];
		var _event_copy = {};
		if (is_struct(_source_event)) {
			var _fields = variable_struct_get_names(_source_event);
			for (var _f = 0; _f < array_length(_fields); _f++) {
				var _field = _fields[_f];
				variable_struct_set(_event_copy, _field, variable_struct_get(_source_event, _field));
			}
		}
		array_push(_working, _event_copy);
	}

	var _result = {};
	if (is_struct(_voice_map)) {
		var _map_fields = variable_struct_get_names(_voice_map);
		for (var _m = 0; _m < array_length(_map_fields); _m++) {
			var _map_field = _map_fields[_m];
			variable_struct_set(_result, _map_field, variable_struct_get(_voice_map, _map_field));
		}
	}
	variable_struct_set(_result, "events", _working);
	var _pointing_id = is_struct(_pointing_profile) ? string(_pointing_profile[$ "pointing_id"] ?? "written") : "written";
	variable_struct_set(_result, "pointing_id", _pointing_id);
	variable_struct_set(_result, "source_events", _source);

	if (bool(_result[$ "applies_bagpipe_rules"] ?? false)
		&& is_struct(_pointing_profile)
		&& string(_pointing_profile[$ "mode"] ?? "written") == "ratio") {
		var _long_share = max(0, real(_pointing_profile[$ "long_share"] ?? 1.67));
		var _short_share = max(0, real(_pointing_profile[$ "short_share"] ?? 0.33));
		var _share_total = _long_share + _short_share;
		if (_share_total > 0) {
			for (var _p = 0; _p + 1 < array_length(_working); _p++) {
				var _first = _working[_p];
				var _second = _working[_p + 1];
				var _pair_uid = string(_first[$ "broken_pair_uid"] ?? "");
				if (_pair_uid == "" || string(_second[$ "broken_pair_uid"] ?? "") != _pair_uid) continue;

				var _pair_units = real(_first[$ "broken_pair_total_units"] ?? 0);
				if (_pair_units <= 0) continue;
				var _long_units = _pair_units * _long_share / _share_total;
				var _short_units = _pair_units - _long_units;
				var _first_units = (string(_first[$ "broken_role"] ?? "") == "long") ? _long_units : _short_units;
				var _second_units = _pair_units - _first_units;
				_first[$ "written_units"] = _first_units;
				_second[$ "written_units"] = _second_units;
				_second[$ "total_units"] = real(_first[$ "total_units"]) + _first_units;
				_p += 1;
			}
		}
	}
	return _result;
}

/// @function tune_rhythm_registry_load()
/// @description Load the packaged rhythm profile registry, with safe built-in fallbacks.
/// @returns {struct} Rhythm profile registry
function tune_rhythm_registry_load() {
	var _fallback = {
		pointing_profiles: [
			{ pointing_id: "written", mode: "written" },
			{ pointing_id: "pointed_default", mode: "ratio", long_share: 1.67, short_share: 0.33 }
		],
		pulse_profiles: [],
		grouping_profiles: [],
		defaults: { pointing_id: "written", pulse_by_meter: {} }
	};
	var _path = scr_path("library") + "rhythm_rules.json";
	if (file_exists(_path)) {
		var _loaded = scr_tune_parse_json_file(_path);
		if (is_struct(_loaded)) return _loaded;
	}
	return _fallback;
}

/// @function tune_rhythm_profile_find(_profiles, _id, _id_field)
/// @description Find a named profile in a registry array.
/// @param {array} _profiles  Profile records
/// @param {string} _id  Requested identifier
/// @param {string} _id_field  Identifier field name
/// @returns {struct|undefined} Matching profile
function tune_rhythm_profile_find(_profiles, _id, _id_field) {
	for (var _i = 0; _i < array_length(_profiles); _i++) {
		var _profile = _profiles[_i];
		if (is_struct(_profile) && string(_profile[$ _id_field] ?? "") == string(_id)) return _profile;
	}
	return undefined;
}

/// @function tune_pulse_normalize(_profile, _meter)
/// @description Validate pulse meter/slot count and normalize weights to preserve measure length.
/// @param {struct} _profile  Pulse profile
/// @param {string} _meter  Normalized tune meter
/// @returns {struct|undefined} Copied profile with normalized_weights, or undefined when incompatible
function tune_pulse_normalize(_profile, _meter) {
	if (!is_struct(_profile)) return undefined;
	var _meter_norm = timing_normalize_time_sig(string(_meter));
	if (timing_normalize_time_sig(string(_profile[$ "meter"] ?? "")) != _meter_norm) return undefined;
	var _parts = string_split(_meter_norm, "/");
	if (array_length(_parts) != 2) return undefined;
	var _beats = floor(real(_parts[0]));
	var _subdivision = max(1, floor(real(_profile[$ "subdivision"] ?? 1)));
	var _weights = _profile[$ "weights"];
	var _slot_count = _beats * _subdivision;
	if (!is_array(_weights) || array_length(_weights) != _slot_count) return undefined;

	var _sum = 0;
	for (var _i = 0; _i < array_length(_weights); _i++) _sum += max(0, real(_weights[_i]));
	if (_sum <= 0) return undefined;
	var _normalized = [];
	for (var _i = 0; _i < array_length(_weights); _i++) {
		array_push(_normalized, max(0, real(_weights[_i])) * _slot_count / _sum);
	}

	var _copy = {};
	var _fields = variable_struct_get_names(_profile);
	for (var _f = 0; _f < array_length(_fields); _f++) {
		var _field = _fields[_f];
		variable_struct_set(_copy, _field, variable_struct_get(_profile, _field));
	}
	_copy[$ "normalized_weights"] = _normalized;
	_copy[$ "subdivision"] = _subdivision;
	return _copy;
}

/// @function tune_rhythm_resolve(_registry, _meter, _config)
/// @description Resolve pointing and meter-compatible pulse profiles with safe defaults.
/// @param {struct} _registry  Rhythm registry
/// @param {string} _meter  Tune meter
/// @param {struct} _config  Run overrides
/// @returns {struct} {pointing, pulse, pointing_id, pulse_id}
function tune_rhythm_resolve(_registry, _meter, _config) {
	var _meter_norm = timing_normalize_time_sig(string(_meter));
	var _defaults = _registry[$ "defaults"];
	var _pointing_id = string(_config[$ "pointing_id"] ?? _defaults[$ "pointing_id"] ?? "written");
	var _pointing = tune_rhythm_profile_find(_registry[$ "pointing_profiles"], _pointing_id, "pointing_id");
	if (!is_struct(_pointing)) {
		_pointing_id = "written";
		_pointing = tune_rhythm_profile_find(_registry[$ "pointing_profiles"], _pointing_id, "pointing_id");
	}

	var _pulse_id = string(_config[$ "pulse_id"] ?? "");
	var _pulse_defaults = _defaults[$ "pulse_by_meter"];
	if (_pulse_id == "" && is_struct(_pulse_defaults) && variable_struct_exists(_pulse_defaults, _meter_norm)) {
		_pulse_id = string(variable_struct_get(_pulse_defaults, _meter_norm));
	}
	var _pulse = tune_pulse_normalize(
		tune_rhythm_profile_find(_registry[$ "pulse_profiles"], _pulse_id, "pulse_id"),
		_meter_norm
	);
	if (!is_struct(_pulse)) _pulse_id = "";
	return { pointing: _pointing, pulse: _pulse, pointing_id: _pointing_id, pulse_id: _pulse_id };
}

/// @function run_build_warp_units(_compiled, _pulse, _absolute_units)
/// @description Apply a normalized pulse profile within one measure while preserving its boundaries.
/// @param {struct} _compiled  Compiled tune
/// @param {struct|undefined} _pulse  Normalized pulse profile
/// @param {real} _absolute_units  Absolute tune-unit position
/// @returns {real} Warped absolute tune-unit position
function run_build_warp_units(_compiled, _pulse, _absolute_units) {
	if (!is_struct(_pulse)) return real(_absolute_units);
	var _structure = _compiled[$ "structure"];
	var _measures = is_struct(_structure) ? _structure[$ "measures"] : [];
	var _measure = undefined;
	var _units = real(_absolute_units);
	for (var _i = 0; _i < array_length(_measures); _i++) {
		var _candidate = _measures[_i];
		if (_units >= real(_candidate[$ "start_units"]) - 0.0001
			&& _units <= real(_candidate[$ "end_units"]) + 0.0001) {
			_measure = _candidate;
			break;
		}
	}
	if (!is_struct(_measure)) return _units;

	var _start = real(_measure[$ "start_units"]);
	var _length = real(_measure[$ "end_units"]) - _start;
	if (_length <= 0) return _units;
	var _x = clamp(_units - _start, 0, _length);
	var _grid = _compiled[$ "beat_grid"];
	var _units_per_beat = real(_grid[$ "units_per_beat"] ?? 0);
	var _subdivision = max(1, real(_pulse[$ "subdivision"] ?? 1));
	var _slot_units = _units_per_beat / _subdivision;
	var _weights = _pulse[$ "normalized_weights"];
	if (_slot_units <= 0 || !is_array(_weights) || array_length(_weights) == 0) return _units;

	var _weighted_total = 0;
	var _weighted_x = 0;
	var _position = 0;
	var _slot = 0;
	while (_position < _length - 0.0001) {
		var _segment = min(_slot_units, _length - _position);
		var _weight = real(_weights[_slot mod array_length(_weights)]);
		_weighted_total += _segment * _weight;
		if (_x > _position) _weighted_x += min(_segment, _x - _position) * _weight;
		_position += _segment;
		_slot += 1;
	}
	if (_weighted_total <= 0) return _units;
	return _start + _weighted_x * _length / _weighted_total;
}

/// @function tune_compiled_melody_map(_compiled)
/// @description Return the primary melody voice view over unexpanded compiled L2 events.
/// @param {struct} _compiled  Compiled tune envelope
/// @returns {struct}  {voice, events, source} view over compiled events
function tune_compiled_melody_map(_compiled) {
	return tune_compiled_voice_map(_compiled, "pipes_melody");
}

// ---------------------------------------------------------------------------
// run_build stages (§10) — per play, never stored
// ---------------------------------------------------------------------------

/// @function run_build_stage_resolve_config(_ctx)
/// @description Stage 1: resolve displayed BPM, Q:-aware unit duration and MIDI base settings for a compiled tune.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
/// @reads compiled tune, run config, rhythm registry
/// @writes _ctx.resolved
/// @objects none
/// @callers run_build
function run_build_stage_resolve_config(_ctx) {
	var _compiled = _ctx[$ "compiled"];
	var _config = _ctx[$ "config"];
	var _bpm = real(_config[$ "bpm"] ?? _compiled[$ "tempo_default"] ?? 120);
	if (_bpm <= 0) _bpm = 120;
	var _meter = string(_compiled[$ "meter"] ?? "4/4");
	var _quarter_bpm = timing_get_effective_quarter_bpm_from_beat_unit(
		_bpm, real(_compiled[$ "tempo_beat_unit_fraction"] ?? 0), _meter);
	var _unit_multiplier = tune_note_fraction_to_quarter_multiplier(_compiled[$ "unit_note_length"] ?? "1/8");
	if (_unit_multiplier <= 0) _unit_multiplier = 0.5;
	var _resolved = {
		bpm: _bpm,
		meter: _meter,
		unit_ms: (60000 / _quarter_bpm) * _unit_multiplier,
		base_midi: real(_config[$ "base_midi"] ?? 55),
		default_channel: real(_config[$ "default_channel"] ?? 2),
		gracenote_override_ms: real(_config[$ "gracenote_override_ms"] ?? 0),
		swing_mult: max(0, real(_config[$ "swing_mult"] ?? _config[$ "swing"] ?? 0)),
		// Run-ref identity (§2.2): 0 for single-tune playback; sets pass their segment index.
		// Iteration is always stamped 0 here — the scheduler folds in the actual loop pass via
		// tune_uid_run_ref_with_iteration() once one is known.
		segment_index: real(_config[$ "segment_index"] ?? 0),
		run_iteration: real(_config[$ "iteration"] ?? 0)
	};
	var _registry = tune_rhythm_registry_load();
	var _rhythm = tune_rhythm_resolve(_registry, _meter, _config);
	_resolved[$ "rhythm"] = _rhythm;
	_ctx[$ "resolved"] = _resolved;
}

/// @function run_build_single_config(_authored, _settings)
/// @description Build the shared single-tune music configuration without changing runtime settings.
/// @param {struct} _authored Manifest-authored musical profiles.
/// @param {struct} _settings Resolved BPM, swing and grace values.
/// @returns {struct} Configuration for run_build.
/// @reads function parameters
/// @writes none
/// @objects none
/// @callers scr_button_prepare_single_tune_playback_events, scr_tune_workbench_preview_play
function run_build_single_config(_authored, _settings) {
	if (!is_struct(_authored)) _authored = {};
	return {
		bpm: real(_settings[$ "bpm"] ?? 120),
		swing_mult: real(_settings[$ "swing_mult"] ?? 0),
		base_midi: 55,
		default_channel: 2,
		gracenote_override_ms: real(_settings[$ "gracenote_override_ms"] ?? 0),
		pointing_id: string(_authored[$ "pointing_id"] ?? "written"),
		pulse_id: string(_authored[$ "pulse_id"] ?? _authored[$ "pulse_profile_id"] ?? ""),
		grouping_id: string(_authored[$ "grouping_id"] ?? ""),
		embellishment_variant_set: string(_authored[$ "embellishment_variant_set"] ?? "")
	};
}


/// @function run_build_stage_apply_rhythm_rules(_ctx)
/// @description Stage 2: apply unit-space rhythm rules. The initial rule is identity.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
function run_build_stage_apply_rhythm_rules(_ctx) {
	var _compiled = _ctx[$ "compiled"];
	_ctx[$ "melody_map"] = tune_compiled_melody_map(_compiled);
	var _rhythm = _ctx[$ "resolved"][$ "rhythm"];
	var _pointing = _rhythm[$ "pointing"];
	var _voice_maps = {};
	var _voice_names = variable_struct_get_names(_compiled[$ "events"]);
	for (var _v = 0; _v < array_length(_voice_names); _v++) {
		var _voice_name = _voice_names[_v];
		var _compiled_map = tune_compiled_voice_map(_compiled, _voice_name);
		variable_struct_set(_voice_maps, _voice_name, tune_voice_map_apply_rhythm(_compiled_map, _pointing));
	}
	_ctx[$ "voice_maps"] = _voice_maps;
	var _working_events = {};
	for (var _v = 0; _v < array_length(_voice_names); _v++) {
		var _name = _voice_names[_v];
		var _map = variable_struct_get(_voice_maps, _name);
		variable_struct_set(_working_events, _name, _map[$ "events"]);
	}
	var _swing_mult = real(_ctx[$ "resolved"][$ "swing_mult"] ?? 0);
	if (_swing_mult > 0) {
		for (var _swing_index = 0; _swing_index < array_length(_voice_names); _swing_index++) {
			var _swing_name = _voice_names[_swing_index];
			variable_struct_set(_working_events, _swing_name,
				run_build_apply_swing(variable_struct_get(_working_events, _swing_name), _ctx[$ "resolved"]));
		}
	}
	_ctx[$ "unit_events"] = _working_events;
	_ctx[$ "resolved_pointing_id"] = _rhythm[$ "pointing_id"];
	_ctx[$ "resolved_pulse_id"] = _rhythm[$ "pulse_id"];
}

/// @function run_build_apply_swing(_events, _resolved)
/// @description Apply the active swing multiplier to explicit broken-rhythm pairs in unit space.
/// @param {array} _events Voice events from compiled L2.
/// @param {struct} _resolved Resolved run timing/configuration.
/// @returns {array} Independent swing-adjusted event copies.
function run_build_apply_swing(_events, _resolved) {
	var _out = array_create(array_length(_events));
	for (var _copy_index = 0; _copy_index < array_length(_events); _copy_index++) {
		_out[_copy_index] = variable_clone(_events[_copy_index]);
	}

	var _swing_mult = real(_resolved[$ "swing_mult"] ?? 0);
	var _unit_ms = max(0.0001, real(_resolved[$ "unit_ms"] ?? 1));
	var _grace_ms = real(_resolved[$ "gracenote_override_ms"] ?? 0);
	if (_grace_ms <= 0 && variable_global_exists("EMBELLISHMENT_CONFIG")
		&& is_struct(global.EMBELLISHMENT_CONFIG)) {
		var _emb_cfg = global.EMBELLISHMENT_CONFIG;
		var _reference_bpm = real(_emb_cfg[$ "reference_bpm"] ?? 84);
		var _base_ms = real(_emb_cfg[$ "gracenote_unit_ms_base"] ?? 35);
		var _bpm_scale = real(_emb_cfg[$ "bpm_scaling_factor"] ?? 0);
		var _bpm = real(_resolved[$ "bpm"] ?? _reference_bpm);
		_grace_ms = clamp(_base_ms + ((_bpm - _reference_bpm) * _bpm_scale),
			real(_emb_cfg[$ "min_gracenote_ms"] ?? 1),
			real(_emb_cfg[$ "max_gracenote_ms"] ?? _base_ms));
	}
	var _grace_units = max(0, _grace_ms / _unit_ms);

	for (var _pair_index = 0; _pair_index + 1 < array_length(_out); _pair_index++) {
		var _first = _out[_pair_index];
		var _second = _out[_pair_index + 1];
		var _pair_uid = string(_first[$ "broken_pair_uid"] ?? "");
		var _explicit_pair = _pair_uid != ""
			&& string(_second[$ "broken_pair_uid"] ?? "") == _pair_uid;
		if (!_explicit_pair) {
			var _same_measure = string(_first[$ "measure_uid"] ?? "") == string(_second[$ "measure_uid"] ?? "");
			var _first_written = real(_first[$ "written_units"] ?? 0);
			var _second_written = real(_second[$ "written_units"] ?? 0);
			var _is_dotcut = _first_written > 0 && _second_written > 0
				&& abs((_first_written / _second_written) - 3) <= 0.0001;
			var _is_cutdot = _first_written > 0 && _second_written > 0
				&& abs((_second_written / _first_written) - 3) <= 0.0001;
			var _is_dotted_pair = bool(_first[$ "is_dotted"] ?? false)
				|| bool(_second[$ "is_dotted"] ?? false);
			var _is_beamed_pair = bool(_first[$ "beamed_to_next"] ?? false)
				&& bool(_second[$ "beamed_from_prev"] ?? false);
			if (!_same_measure || (!_is_dotcut && !_is_cutdot)
				|| !_is_dotted_pair || !_is_beamed_pair) continue;
			_pair_uid = string(_first[$ "event_uid"] ?? "") + "/swing";
		}

		var _first_voice = string(_first[$ "voice"] ?? "");
		var _second_voice = string(_second[$ "voice"] ?? "");
		if (_first_voice != "" && _second_voice != "" && _first_voice != _second_voice) continue;

		var _pair_total = real(_first[$ "broken_pair_total_units"] ?? 0);
		if (_pair_total <= 0) _pair_total = real(_first[$ "written_units"] ?? 0) + real(_second[$ "written_units"] ?? 0);
		var _cut_units = clamp(_swing_mult * _grace_units, 0, max(0, _pair_total - 0.0001));
		var _first_units = ((_explicit_pair && string(_first[$ "broken_role"] ?? "") == "long")
			|| (!_explicit_pair && real(_first[$ "written_units"] ?? 0) > real(_second[$ "written_units"] ?? 0)))
			? (_pair_total - _cut_units) : _cut_units;
		var _second_units = _pair_total - _first_units;
		variable_struct_set(_first, "written_units", _first_units);
		variable_struct_set(_second, "written_units", _second_units);
		variable_struct_set(_second, "total_units", real(_first[$ "total_units"] ?? 0) + _first_units);
		_out[_pair_index] = _first;
		_out[_pair_index + 1] = _second;
		_pair_index += 1;
	}
	return _out;
}

/// @function run_build_stage_compose_performance(_ctx)
/// @description Stage 3: apply half-open head/tail cuts in unit space and flatten voice streams.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
function run_build_stage_compose_performance(_ctx) {
	var _voices = _ctx[$ "unit_events"];
	var _compiled = _ctx[$ "compiled"];
	var _config = _ctx[$ "config"];
	var _grid = _compiled[$ "beat_grid"];
	var _units_per_beat = real(_grid[$ "units_per_beat"] ?? 1);
	var _measures = _compiled[$ "structure"][$ "measures"];
	var _total_units = 0;
	for (var _m = 0; _m < array_length(_measures); _m++) {
		_total_units = max(_total_units, real(_measures[_m][$ "end_units"] ?? 0));
	}
	var _start_units = max(0, real(_config[$ "head_cut_beats"] ?? 0) * _units_per_beat);
	var _end_units = max(_start_units, _total_units
		- max(0, real(_config[$ "tail_cut_beats"] ?? 0) * _units_per_beat));
	_ctx[$ "performance_start_units"] = _start_units;
	_ctx[$ "performance_end_units"] = _end_units;
	var _flat = [];
	var _names = variable_struct_get_names(_voices);
	for (var _v = 0; _v < array_length(_names); _v++) {
		var _voice = _names[_v];
		var _list = variable_struct_get(_voices, _voice);
		for (var _i = 0; _i < array_length(_list); _i++) {
			var _event = _list[_i];
			var _event_start = real(_event[$ "total_units"]);
			if (_event_start < _start_units || _event_start >= _end_units) continue;
			var _copy = variable_clone(_event);
			_copy[$ "total_units"] = _event_start - _start_units;
			_copy[$ "written_units"] = min(real(_copy[$ "written_units"]), _end_units - _event_start);
			array_push(_flat, { voice: _voice, event: _copy });
		}
	}
	_ctx[$ "composed"] = _flat;
}

/// @function run_build_stage_project_to_ms(_ctx)
/// @description Stage 4: project unit-space events onto milliseconds and emit scheduler events.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
function run_build_stage_project_to_ms(_ctx) {
	var _resolved = _ctx[$ "resolved"];
	var _compiled = _ctx[$ "compiled"];
	var _pulse = _resolved[$ "rhythm"][$ "pulse"];
	var _out = [];
	var _composed = _ctx[$ "composed"];
	var _source_start_units = real(_ctx[$ "performance_start_units"] ?? 0);
	var _source_start_ms = run_build_warp_units(_compiled, _pulse, _source_start_units) * _resolved[$ "unit_ms"];
	for (var _i = 0; _i < array_length(_composed); _i++) {
		var _row = _composed[_i];
		var _voice = string(_row[$ "voice"]);
		var _event = _row[$ "event"];
		var _start_units = real(_event[$ "total_units"]);
		var _end_units = _start_units + real(_event[$ "written_units"]);
		var _absolute_start_units = _start_units + _source_start_units;
		var _absolute_end_units = _end_units + _source_start_units;
		var _start_ms = run_build_warp_units(_compiled, _pulse, _absolute_start_units) * _resolved[$ "unit_ms"] - _source_start_ms;
		var _end_ms = run_build_warp_units(_compiled, _pulse, _absolute_end_units) * _resolved[$ "unit_ms"] - _source_start_ms;
		var _duration_ms = max(_end_ms - _start_ms, 1);
		var _channel = run_build_voice_channel(_voice, _resolved[$ "default_channel"]);
		var _parsed = tune_uid_parse_event(_event[$ "event_uid"]);
		var _measure = is_struct(_parsed) ? real(_parsed[$ "expanded_index"]) : 0;
		var _beat = is_struct(_parsed) ? real(_parsed[$ "beat_index"]) : 0;
		var _division = is_struct(_parsed) ? real(_parsed[$ "units_from_beat_start"]) : 0;
		var _note = tune_note_letter_to_midi(_event[$ "letter"], _resolved[$ "base_midi"]);
		var _event_uid = string(_event[$ "event_uid"]);
		var _event_id = _i + 1;
		var _run_ref = tune_uid_run_ref(_resolved[$ "segment_index"], _resolved[$ "run_iteration"], _event_uid);
		array_push(_out, {
			time: _start_ms, type: "note_on", note: _note, velocity: 80,
			channel: _channel, part: _channel - 1, measure: _measure, beat: _beat,
			beat_fraction: _division, is_embellishment: false, event_id: _event_id,
			event_uid: _event_uid, run_ref: _run_ref, voice: _voice, attachments: _event[$ "attachments"]
		});
		array_push(_out, {
			time: _start_ms + _duration_ms, type: "note_off", note: _note, velocity: 0,
			channel: _channel, part: _channel - 1, measure: _measure, beat: _beat,
			beat_fraction: _division, is_embellishment: false, event_id: _event_id,
			event_uid: _event_uid, run_ref: _run_ref, voice: _voice
		});
	}

	var _beats = _compiled[$ "beat_grid"][$ "beats"];
	var _source_end_units = real(_ctx[$ "performance_end_units"] ?? 0);
	var _marker_id = array_length(_out) + 1;
	for (var _b = 0; _b < array_length(_beats); _b++) {
		var _beat = _beats[_b];
		var _beat_units = real(_beat[$ "units_from_start"]);
		if (_beat_units < _source_start_units || _beat_units >= _source_end_units) continue;
		var _beat_index = real(_beat[$ "beat_index"] ?? 0);
		var _measure_parsed = tune_uid_parse_measure(string(_beat[$ "measure_uid"] ?? ""));
		var _measure = is_struct(_measure_parsed) ? real(_measure_parsed[$ "expanded_index"] ?? 0) : 0;
		array_push(_out, {
			time: run_build_warp_units(_compiled, _pulse, _beat_units) * _resolved[$ "unit_ms"] - _source_start_ms,
			type: "marker", marker_type: (_beat_index == 1) ? "bar" : "beat",
			measure: _measure, beat: _beat_index, beat_fraction: 0,
			measure_uid: string(_beat[$ "measure_uid"] ?? ""),
			beat_uid: string(_beat[$ "beat_uid"] ?? ""),
			run_ref: tune_uid_run_ref(_resolved[$ "segment_index"], _resolved[$ "run_iteration"], string(_beat[$ "beat_uid"] ?? "")),
			event_id: _marker_id
		});
		_marker_id += 1;
	}
	_ctx[$ "projected"] = _out;
}

/// @function run_build_voice_channel(_voice, _default_channel)
/// @description Map a compiled voice name to its playback MIDI channel.
/// @param {string} _voice  Compiled voice name
/// @param {real} _default_channel  Fallback MIDI channel
/// @returns {real} MIDI channel
function run_build_voice_channel(_voice, _default_channel) {
	var _entry = voice_registry_entry_for_voice(_voice);
	if (!is_undefined(_entry)) return _entry.channel;
	var _name = string_lower(string(_voice));
	if (_name == "snare" || _name == "drums") return 9;
	return _default_channel;
}

/// @function run_build_stage_apply_timing_map(_ctx)
/// @description Stage 5: apply the expressive timing map. Deferred; intentionally a no-op.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
function run_build_stage_apply_timing_map(_ctx) { }

/// @function run_build_stage_resolve_embellishments(_ctx)
/// @description Stage 6: expand attachments against final host ms and declared anchor.
///              Numeric anchors and lead placement are supported; trail awaits a test tune.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
function run_build_stage_resolve_embellishments(_ctx) {
	var _events = _ctx[$ "projected"];
	var _resolved = _ctx[$ "resolved"];
	var _extra = [];
	var _previous_off_by_voice = {};
	var _previous_on_by_voice = {};
	var _component_serial = array_length(_events) + 1;
	var _expanded_count = 0;
	var _missing_count = 0;
	var _trail_count = 0;

	for (var _i = 0; _i + 1 < array_length(_events); _i += 2) {
		var _host_on = _events[_i];
		var _host_off = _events[_i + 1];
		if (string(_host_on[$ "type"] ?? "") != "note_on") continue;
		var _voice = embellishment_voice_canonical(_host_on[$ "voice"] ?? "");
		var _attachments = _host_on[$ "attachments"];
		if (!is_array(_attachments) || array_length(_attachments) == 0 || _voice == "none" || !tune_voice_is_bagpipe(_voice)) {
			variable_struct_set(_previous_off_by_voice, _voice, _host_off);
			variable_struct_set(_previous_on_by_voice, _voice, _host_on);
			continue;
		}

		for (var _a = 0; _a < array_length(_attachments); _a++) {
			var _attachment = _attachments[_a];
			var _pattern = is_struct(_attachment) ? string(_attachment[$ "pattern"] ?? "") : "";
			var _prior_note = is_struct(_attachment) ? string(_attachment[$ "prior_note"] ?? "") : "";
			var _variant_id = is_struct(_attachment) ? string(_attachment[$ "variant_id"] ?? "") : "";
			var _definition = find_embellishment(global.emb_library, _pattern,
				string(_ctx[$ "composed"][_i div 2][$ "event"][$ "letter"]), 0, "", _prior_note,
				_voice, _variant_id);
			if (!is_struct(_definition)) {
				_missing_count += 1;
				show_debug_message("[EMB] ERROR missing definition pattern=" + _pattern
					+ " target=" + string(_ctx[$ "composed"][_i div 2][$ "event"][$ "letter"])
					+ " voice=" + _voice + " host=" + string(_host_on[$ "event_uid"]));
				continue;
			}

			var _notes_text = string(_definition[$ "notes"] ?? "");
			var _component_count = array_length(string_split(_notes_text, ","));
			var _legacy_anchor = floor(real(_definition[$ "anchor_index"] ?? 1));
			var _anchor = (_legacy_anchor > _component_count) ? TUNE_ANCHOR_LEAD : max(1, _legacy_anchor);
			if (is_struct(_attachment) && variable_struct_exists(_attachment, "alt_anchor")) {
				_anchor = _attachment[$ "alt_anchor"];
			}
			var _is_trail = is_string(_anchor) && string_lower(string(_anchor)) == TUNE_ANCHOR_TRAIL;
			if (_is_trail) _trail_count += 1;

			var _host_start = real(_host_on[$ "time"]);
			var _host_end = real(_host_off[$ "time"]);
			var _host_duration = max(1, _host_end - _host_start);
			var _previous_off = variable_struct_exists(_previous_off_by_voice, _voice)
				? variable_struct_get(_previous_off_by_voice, _voice) : undefined;
			var _previous_duration = _resolved[$ "unit_ms"];
			if (is_struct(_previous_off)) _previous_duration = max(1, _host_start - real(_previous_off[$ "time"]) + _resolved[$ "unit_ms"]);
			var _components = embellishment_to_notes(_definition, _host_duration, _previous_duration,
				_resolved[$ "bpm"], _resolved[$ "gracenote_override_ms"]);

			var _anchor_index = _is_trail ? 0 : (is_string(_anchor) ? array_length(_components) : clamp(floor(real(_anchor)) - 1, 0, max(0, array_length(_components) - 1)));
			var _before_ms = 0;
			var _after_ms = 0;
			for (var _c = 0; _c < array_length(_components); _c++) {
				if (_c < _anchor_index) _before_ms += real(_components[_c][$ "duration_ms"]);
				else _after_ms += real(_components[_c][$ "duration_ms"]);
			}
			var _component_time = _is_trail ? _host_end : _host_start - _before_ms;
			if (_before_ms > 0 && is_struct(_previous_off)) {
				// Symmetric guard to the host-side clamp below: don't let stealing from the
				// preceding note invert ITS duration if it is itself short.
				var _new_previous_off = min(real(_previous_off[$ "time"]), _component_time);
				var _previous_on = variable_struct_exists(_previous_on_by_voice, _voice)
					? variable_struct_get(_previous_on_by_voice, _voice) : undefined;
				if (is_struct(_previous_on)) _new_previous_off = max(_new_previous_off, real(_previous_on[$ "time"]) + 1);
				_previous_off[$ "time"] = _new_previous_off;
			}
			// Ornament components trailing the anchor steal from the host's own sounding time
			// (contract §2.1.2). On a short host (e.g. a 0.5-unit broken-rhythm note) a heavy
			// ornament can steal more than the host has, pushing note_on past its own note_off —
			// an inverted duration that corrupts scheduling (note_off -> marker -> note_on
			// ordering assumes non-negative durations). Clamp so the host always keeps at least
			// 1ms of sounding time instead of inverting.
			var _new_host_on = _is_trail ? _host_start : _host_start + _after_ms;
			_host_on[$ "time"] = _is_trail ? _new_host_on : min(_new_host_on, _host_end - 1);

			for (var _c = 0; _c < array_length(_components); _c++) {
				var _component = _components[_c];
				var _duration = max(1, real(_component[$ "duration_ms"]));
				var _component_uid = tune_uid_component(string(_host_on[$ "event_uid"]), _anchor, _c + 1);
				var _component_id = _component_serial;
				_component_serial += 1;
				var _component_note = tune_note_letter_to_midi(_component[$ "note"], _resolved[$ "base_midi"]);
				var _component_run_ref = tune_uid_run_ref(_resolved[$ "segment_index"], _resolved[$ "run_iteration"], _component_uid);
				array_push(_extra, {
					time: _component_time, type: "note_on", note: _component_note, velocity: 70,
					channel: _host_on[$ "channel"], part: _host_on[$ "part"], measure: _host_on[$ "measure"],
					beat: _host_on[$ "beat"], beat_fraction: _host_on[$ "beat_fraction"],
					is_embellishment: true, event_id: _component_id, event_uid: _component_uid,
					run_ref: _component_run_ref, host_event_uid: _host_on[$ "event_uid"], voice: _voice
				});
				array_push(_extra, {
					time: _component_time + _duration, type: "note_off", note: _component_note, velocity: 0,
					channel: _host_on[$ "channel"], part: _host_on[$ "part"], measure: _host_on[$ "measure"],
					beat: _host_on[$ "beat"], beat_fraction: _host_on[$ "beat_fraction"],
					is_embellishment: true, event_id: _component_id, event_uid: _component_uid,
					run_ref: _component_run_ref, host_event_uid: _host_on[$ "event_uid"], voice: _voice
				});
				_component_time += _duration;
			}
			_expanded_count += 1;
		}
		variable_struct_set(_previous_off_by_voice, _voice, _host_off);
		variable_struct_set(_previous_on_by_voice, _voice, _host_on);
	}

	if (_missing_count > 0 || _trail_count > 0) {
		_ctx[$ "projected"] = [];
	} else {
		for (var _x = 0; _x < array_length(_extra); _x++) array_push(_events, _extra[_x]);
		_ctx[$ "projected"] = _events;
	}
	show_debug_message("[EMB] expanded=" + string(_expanded_count)
		+ " missing=" + string(_missing_count) + " trail_deferred=" + string(_trail_count));
}

/// @function run_build_stage_emit_run_events(_ctx)
/// @description Stage 7: emit the ordered run event list with note_off, marker, note_on precedence at equal times.
/// @param {struct} _ctx  Run context
/// @returns {undefined}
function run_build_stage_emit_run_events(_ctx) {
	array_sort(_ctx[$ "projected"], function(a, b) {
		var _time_diff = real(a[$ "time"] ?? 0) - real(b[$ "time"] ?? 0);
		if (_time_diff != 0) return _time_diff;
		var _type_a = string(a[$ "type"] ?? "");
		var _type_b = string(b[$ "type"] ?? "");
		var _rank_a = (_type_a == "note_off") ? 0 : ((_type_a == "marker") ? 1 : 2);
		var _rank_b = (_type_b == "note_off") ? 0 : ((_type_b == "marker") ? 1 : 2);
		if (_rank_a != _rank_b) return _rank_a - _rank_b;
		return real(a[$ "event_id"] ?? 0) - real(b[$ "event_id"] ?? 0);
	});
}

/// @function run_build(_compiled, _run_config)
/// @description Build the first playable run projection from a compiled tune. Rhythm maps and
///              ornament expansion remain identity/deferred until their dedicated stages land.
///              Every emitted event carries `run_ref` (contract §2.2): `<segment_index>#0#<uid>`.
///              Iteration is always stamped 0 here since the scheduler doesn't know the loop pass
///              yet; callers fold in the actual iteration via `tune_uid_run_ref_with_iteration()`.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {struct} [_run_config]  Player/run overrides: bpm, base_midi, `segment_index`
///                                (0 for single-tune playback; a set passes its segment index)
/// @returns {array} Scheduler-compatible note events
function run_build(_compiled, _run_config = {}) {
	var _ctx = {
		compiled: _compiled,
		config: is_struct(_run_config) ? _run_config : {},
		resolved: undefined,
		unit_events: {},
		voice_maps: {},
		composed: [],
		projected: []
	};
	var _stages = run_build_stages();
	for (var _i = 0; _i < array_length(_stages); _i++) {
		_stages[_i][$ "fn"](_ctx);
	}
	show_debug_message("[RHYTHM] pointing=" + string(_ctx[$ "resolved_pointing_id"] ?? "written")
		+ " pulse=" + string(_ctx[$ "resolved_pulse_id"] ?? "none")
		+ " meter=" + string(_ctx[$ "resolved"][$ "meter"] ?? "")
		+ " events=" + string(array_length(_ctx[$ "projected"])));
	return _ctx[$ "projected"];
}

/// @function run_build_stages()
/// @description The ordered run-build stage list. Order is contractual — see §10.
/// @returns {array}  Array of {name, fn}
function run_build_stages() {
	return [
		{ name: "resolve_config",         fn: run_build_stage_resolve_config },
		{ name: "apply_rhythm_rules",     fn: run_build_stage_apply_rhythm_rules },
		{ name: "compose_performance",    fn: run_build_stage_compose_performance },
		{ name: "project_to_ms",          fn: run_build_stage_project_to_ms },
		{ name: "apply_timing_map",       fn: run_build_stage_apply_timing_map },
		{ name: "resolve_embellishments", fn: run_build_stage_resolve_embellishments },
		{ name: "emit_run_events",        fn: run_build_stage_emit_run_events }
	];
}

// ---------------------------------------------------------------------------
// Validation — the acceptance gate for every later phase
// ---------------------------------------------------------------------------

/// @function tune_compiled_validate(_compiled)
/// @description Check a compiled tune against the contract. Tolerates empty layers so that
///              stub compiles pass; reports structural violations once layers are populated.
/// @param {struct} _compiled  Compiled tune
/// @returns {struct}  Diagnostics collector describing any violations
function tune_compiled_validate(_compiled) {
	var _d = tune_diagnostics_create();

	if (!is_struct(_compiled)) {
		tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "compiled_not_struct", "Compiled tune is not a struct.");
		return _d;
	}

	var _required = ["schema_version", "tune_uid", "structure", "beat_grid", "events", "annotations"];
	for (var _i = 0; _i < array_length(_required); _i++) {
		if (!variable_struct_exists(_compiled, _required[_i])) {
			tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "compiled_missing_field",
				"Compiled tune is missing required field '" + _required[_i] + "'.");
		}
	}
	if (tune_diagnostics_has_errors(_d)) return _d;

	if (real(_compiled[$ "schema_version"]) != TUNE_PIPELINE_SCHEMA_VERSION) {
		tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "schema_version_mismatch",
			"Compiled schema_version " + string(_compiled[$ "schema_version"])
			+ " does not match compiler version " + string(TUNE_PIPELINE_SCHEMA_VERSION) + ".");
	}

	tune_compiled_validate_measures(_compiled, _d);
	tune_compiled_validate_events(_compiled, _d);
	tune_compiled_validate_annotations(_compiled, _d);

	return _d;
}

/// @function tune_compiled_validate_measures(_compiled, _d)
/// @description Check measure uid uniqueness and pickup beat-budget pairing in L0.
/// @param {struct} _compiled  Compiled tune
/// @param {struct} _d         Diagnostics collector to append to
/// @returns {undefined}
function tune_compiled_validate_measures(_compiled, _d) {
	var _structure = _compiled[$ "structure"];
	if (!is_struct(_structure)) return;

	var _measures = _structure[$ "measures"];
	if (!is_array(_measures)) return;

	var _seen = {};
	for (var _i = 0; _i < array_length(_measures); _i++) {
		var _m = _measures[_i];
		if (!is_struct(_m) || !variable_struct_exists(_m, "measure_uid")) {
			tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "measure_missing_uid",
				"Measure at index " + string(_i) + " has no measure_uid.");
			continue;
		}

		var _uid = string(_m[$ "measure_uid"]);
		if (variable_struct_exists(_seen, _uid)) {
			tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "measure_uid_duplicate",
				"Duplicate measure_uid.", { measure_uid: _uid });
		}
		variable_struct_set(_seen, _uid, true);

		// A pickup measure must name the measure that completes its beat budget.
		var _role = string(_m[$ "pickup_role"] ?? "none");
		if (_role == "pickup_head" || _role == "pickup_complement") {
			if (string(_m[$ "complement_uid"] ?? "") == "") {
				tune_diagnostics_add(_d, TUNE_DIAG_WARNING, "pickup_missing_complement",
					"Measure has pickup_role '" + _role + "' but no complement_uid.",
					{ measure_uid: _uid });
			}
		}
	}
}

/// @function tune_compiled_validate_events(_compiled, _d)
/// @description Check event uid uniqueness per voice and that voices are declared in L2.
/// @param {struct} _compiled  Compiled tune
/// @param {struct} _d         Diagnostics collector to append to
/// @returns {undefined}
function tune_compiled_validate_events(_compiled, _d) {
	var _events = _compiled[$ "events"];
	if (!is_struct(_events)) return;

	var _voices = variable_struct_get_names(_events);
	for (var _v = 0; _v < array_length(_voices); _v++) {
		var _voice = _voices[_v];
		var _list = variable_struct_get(_events, _voice);
		if (!is_array(_list)) continue;

		var _seen = {};
		for (var _i = 0; _i < array_length(_list); _i++) {
			var _e = _list[_i];
			if (!is_struct(_e) || !variable_struct_exists(_e, "event_uid")) {
				tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "event_missing_uid",
					"Event at index " + string(_i) + " in voice '" + _voice + "' has no event_uid.");
				continue;
			}

			var _uid = string(_e[$ "event_uid"]);
			if (variable_struct_exists(_seen, _uid)) {
				tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "event_uid_duplicate",
					"Duplicate event_uid; ordinals must disambiguate simultaneous events.",
					{ event_uid: _uid });
			}
			variable_struct_set(_seen, _uid, true);

			if (is_undefined(tune_uid_parse_event(_uid))) {
				tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "event_uid_malformed",
					"event_uid does not parse as a grid reference.", { event_uid: _uid });
			}

			// Components are generated at run_build stage 6 and must not be stored.
			if (variable_struct_exists(_e, "components")) {
				tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "event_has_components",
					"Compiled events store ornament attachments, not expanded components.",
					{ event_uid: _uid });
			}
		}
	}
}

/// @function tune_compiled_validate_annotations(_compiled, _d)
/// @description Check that every annotation targets a grid reference that exists.
/// @param {struct} _compiled  Compiled tune
/// @param {struct} _d         Diagnostics collector to append to
/// @returns {undefined}
function tune_compiled_validate_annotations(_compiled, _d) {
	var _annotations = _compiled[$ "annotations"];
	if (!is_array(_annotations)) return;
	var _measure_refs = {};
	var _beat_refs = {};
	var _event_refs = {};
	var _measures = _compiled[$ "structure"][$ "measures"];
	var _beats = _compiled[$ "beat_grid"][$ "beats"];
	var _events = _compiled[$ "events"];
	for (var _m = 0; _m < array_length(_measures); _m++) {
		variable_struct_set(_measure_refs, string(_measures[_m][$ "measure_uid"]), true);
	}
	for (var _b = 0; _b < array_length(_beats); _b++) {
		variable_struct_set(_beat_refs, string(_beats[_b][$ "beat_uid"]), true);
	}
	if (is_struct(_events)) {
		var _voices = variable_struct_get_names(_events);
		for (var _v = 0; _v < array_length(_voices); _v++) {
			var _list = variable_struct_get(_events, _voices[_v]);
			for (var _e = 0; _e < array_length(_list); _e++) {
				variable_struct_set(_event_refs, string(_list[_e][$ "event_uid"]), true);
			}
		}
	}

	for (var _i = 0; _i < array_length(_annotations); _i++) {
		var _a = _annotations[_i];
		var _t = is_struct(_a) ? _a[$ "target"] : undefined;
		if (!is_struct(_t)) {
			tune_diagnostics_add(_d, TUNE_DIAG_WARNING, "annotation_no_target",
				"Annotation at index " + string(_i) + " has no target.");
			continue;
		}

		var _target_kind = "";
		var _target_uid = "";
		var _target_exists = false;
		if (variable_struct_exists(_t, "measure_uid")) {
			_target_kind = "measure";
			_target_uid = string(_t[$ "measure_uid"]);
			_target_exists = variable_struct_exists(_measure_refs, _target_uid);
		} else if (variable_struct_exists(_t, "beat_uid")) {
			_target_kind = "beat";
			_target_uid = string(_t[$ "beat_uid"]);
			_target_exists = variable_struct_exists(_beat_refs, _target_uid);
		} else if (variable_struct_exists(_t, "event_uid")) {
			_target_kind = "event";
			_target_uid = string(_t[$ "event_uid"]);
			_target_exists = variable_struct_exists(_event_refs, _target_uid);
		}
		if (_target_kind == "") {
			tune_diagnostics_add(_d, TUNE_DIAG_WARNING, "annotation_target_empty",
				"Annotation target names no measure, beat or event.");
		} else if (!_target_exists) {
			tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "annotation_target_unresolved",
				"Annotation " + _target_kind + " target no longer resolves: " + _target_uid + ".");
		}
	}
}
