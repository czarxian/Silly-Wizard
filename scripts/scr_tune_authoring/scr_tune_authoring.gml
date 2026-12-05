// Minimal "create a new tune" workflow: ABC text in, tune folder out.
// See TUNE_PIPELINE_CONTRACT.md §7. This is the authoring path that replaces the Excel export.
//
// The authoring path writes canonical ABC/compiled/manifest artifacts. Developer ingestion
// retains a manual batch; candidate engraving uses the bundled, contained renderer.

#macro TUNE_STAGING_FOLDER "_incoming"
#macro TUNE_PIPELINE_FIXTURE_FOLDER "_pipeline_fixtures"
#macro TUNE_INGESTION_REPORT_FILENAME "tune_ingestion_errors.json"

/// @function tune_candidate_read_source(_path)
/// @description Read a candidate source without conflating an empty file with a read failure.
/// @param {string} _path Candidate ABC path.
/// @returns {struct} Read status and text.
/// @reads candidate ABC
/// @writes none
/// @objects none
/// @callers tune_candidate_import, tune_candidate_load
function tune_candidate_read_source(_path) {
	if (!file_exists(_path)) return { ok: false, text: "" };
	var _file = file_text_open_read(_path);
	if (_file < 0) return { ok: false, text: "" };
	var _text = "";
	while (!file_text_eof(_file)) {
		_text += file_text_read_string(_file);
		file_text_readln(_file);
		if (!file_text_eof(_file)) _text += "\n";
	}
	file_text_close(_file);
	return { ok: true, text: _text };
}

/// @function tune_candidate_copy_verified(_source, _destination)
/// @description Copy a source to a new path and verify its bytes.
/// @param {string} _source Selected file.
/// @param {string} _destination New candidate source path.
/// @returns {bool} Whether the copied bytes match.
/// @reads selected file
/// @writes candidate source
/// @objects none
/// @callers tune_candidate_import, tune_candidate_copy_score_assets, tune_candidate_render_next, tune_candidate_render_poll, tune_candidate_publish
function tune_candidate_copy_verified(_source, _destination) {
	if (!file_exists(_source) || file_exists(_destination)) return false;
	file_copy(_source, _destination);
	if (!file_exists(_destination)) return false;
	var _original = buffer_load(_source);
	var _copy = buffer_load(_destination);
	if (_original < 0 || _copy < 0) {
		if (_original >= 0) buffer_delete(_original);
		if (_copy >= 0) buffer_delete(_copy);
		return false;
	}
	var _size = buffer_get_size(_original);
	var _same = _size == buffer_get_size(_copy);
	for (var _i = 0; _same && _i < _size; _i++) {
		_same = buffer_peek(_original, _i, buffer_u8) == buffer_peek(_copy, _i, buffer_u8);
	}
	buffer_delete(_original);
	buffer_delete(_copy);
	return _same;
}

/// @function tune_candidate_source_hash(_path)
/// @description Hash all file bytes to bind candidate artifacts to their staging directory.
/// @param {string} _path Candidate artifact path.
/// @returns {string} SHA-1 digest, or an empty string on read failure.
/// @reads candidate artifacts
/// @writes none
/// @objects none
/// @callers tune_candidate_import, tune_candidate_load
function tune_candidate_source_hash(_path) {
	if (!file_exists(_path)) return "";
	var _buffer = buffer_load(_path);
	if (_buffer < 0) return "";
	var _hash = buffer_sha1(_buffer, 0, buffer_get_size(_buffer));
	buffer_delete(_buffer);
	return _hash;
}

/// @function tune_candidate_next_slot(_root)
/// @description Find an unused candidate directory number without loading older candidates.
/// @param {string} _root Candidate storage directory.
/// @returns {real} Next directory number.
/// @reads candidate path existence
/// @writes none
/// @objects none
/// @callers tune_candidate_import
function tune_candidate_next_slot(_root) {
	var _slot = 1;
	var _path = _root + "candidate_" + string(_slot);
	while (directory_exists(_path) || file_exists(_path)) {
		_slot += 1;
		_path = _root + "candidate_" + string(_slot);
	}
	return _slot;
}

/// @function tune_candidate_load(_record)
/// @description Revalidate the in-memory candidate against its isolated source and tune artifacts.
/// @param {struct} _record Current session's candidate identity and diagnostics.
/// @returns {struct} Candidate inspection data or an error.
/// @reads candidate source and tune artifacts
/// @writes candidate inspection fields on _record
/// @objects none
/// @callers tune_candidate_import, tune_candidate_publish, scr_tune_workbench_refresh_candidate
function tune_candidate_load(_record) {
	if (!is_struct(_record) || !variable_struct_exists(_record, "revision")
		|| !is_real(_record.revision) || _record.revision < 1 || floor(_record.revision) != _record.revision) {
		return { status: "error", message: "Candidate identity is invalid." };
	}
	var _root = scr_path("data") + "tune_candidates/";
	var _dir = _root + "candidate_" + string(_record.revision) + "/";
	if (!variable_struct_exists(_record, "source_name") || !is_string(_record.source_name)
		|| !variable_struct_exists(_record, "compiled_ok") || !is_bool(_record.compiled_ok)
		|| !variable_struct_exists(_record, "diagnostics") || !is_struct(_record.diagnostics)
		|| !variable_struct_exists(_record.diagnostics, "items") || !is_array(_record.diagnostics.items)) {
		return { status: "error", message: "Candidate record is incomplete or invalid." };
	}
	for (var _i = 0; _i < array_length(_record.diagnostics.items); _i++) {
		var _item = _record.diagnostics.items[_i];
		if (!is_struct(_item) || !is_string(_item[$ "severity"])
			|| !is_string(_item[$ "code"]) || !is_string(_item[$ "message"])) {
			return { status: "error", message: "Candidate diagnostics are invalid." };
		}
	}
	var _normal_layout = string(_record[$ "layout"] ?? "") == "tune";
	var _tune_dir = _dir + (_normal_layout ? "tune/" : "");
	var _source_hash = tune_candidate_source_hash(_tune_dir + "raw.abc");
	var _source = tune_candidate_read_source(_tune_dir + "raw.abc");
	if (!_source.ok
		|| _source_hash == "" || string(_record[$ "source_hash"] ?? "") != _source_hash
		|| _source_hash != tune_candidate_source_hash(_tune_dir + "raw.abc")) {
		return { status: "error", message: "Candidate could not be read or its source changed." };
	}
	if (_normal_layout) {
		var _prepared = tune_candidate_read_source(_tune_dir + "prepared.abc");
		_record[$ "prepared"] = _prepared.ok ? _prepared.text : "";
		if (bool(_record[$ "ingested"] ?? false)) {
			var _folder = tune_author_slug(string(abc_parse_headers(_source.text)[$ "t"] ?? ""));
			var _compiled_name = "compiled/" + _folder + ".compiled.json";
			var _compiled_hash = tune_candidate_source_hash(_tune_dir + _compiled_name);
			var _prepared_hash = tune_candidate_source_hash(_tune_dir + "prepared.abc");
			var _manifest_hash = tune_candidate_source_hash(_tune_dir + "tune.meta.json");
			var _compiled = undefined;
			try {
				var _manifest = tune_manifest_read(_tune_dir);
				var _manifest_source = is_struct(_manifest) ? _manifest[$ "source"] : undefined;
				var _artifacts = is_struct(_manifest) ? _manifest[$ "artifacts"] : undefined;
				if (_folder == "" || !is_struct(_manifest_source) || !is_struct(_artifacts)
					|| string(_manifest_source[$ "abc"] ?? "") != "raw.abc"
					|| string(_artifacts[$ "compiled"] ?? "") != _compiled_name) {
					return { status: "error", message: "Candidate tune manifest is invalid." };
				}
				_compiled = scr_tune_parse_json_file(_tune_dir + _compiled_name);
			} catch (_artifact_error) {
				return { status: "error", message: "Candidate tune artifacts are invalid: " + string(_artifact_error) };
			}
			if (!is_struct(_compiled) || !_prepared.ok
				|| _compiled_hash == "" || _compiled_hash != string(_record[$ "compiled_hash"] ?? "")
				|| _compiled_hash != tune_candidate_source_hash(_tune_dir + _compiled_name)
				|| _prepared_hash == "" || _prepared_hash != string(_record[$ "prepared_hash"] ?? "")
				|| _prepared_hash != tune_candidate_source_hash(_tune_dir + "prepared.abc")
				|| _manifest_hash == "" || _manifest_hash != string(_record[$ "manifest_hash"] ?? "")
				|| _manifest_hash != tune_candidate_source_hash(_tune_dir + "tune.meta.json")
				|| !tune_provenance_matches(_compiled[$ "provenance"],
					tune_shadow_read_text(_tune_dir + "raw.abc"), { annotations: [] })
				|| _source_hash != tune_candidate_source_hash(_tune_dir + "raw.abc")) {
				return { status: "error", message: "Candidate tune artifacts are missing, invalid, or changed." };
			}
			_record[$ "compiled"] = _compiled;
			_record[$ "compiled_path"] = _tune_dir + _compiled_name;
		}
	}
	if (!is_struct(_record[$ "compiled"]) || !is_string(_record[$ "prepared"])) {
		return { status: "error", message: "Candidate inspection data is incomplete or invalid." };
	}
	_record[$ "raw"] = _source.text;
	_record[$ "status"] = "ready";
	return _record;
}

/// @function tune_candidate_import_failure(_revision, _message)
/// @description Discard a failed import's slot and report a cleanup failure explicitly.
/// @param {real} _revision Allocated candidate slot.
/// @param {string} _message Import failure.
/// @returns {struct} Import failure and optional cleanup warning.
/// @reads candidate slot
/// @writes candidate slot and debug output
/// @objects none
/// @callers tune_candidate_import
function tune_candidate_import_failure(_revision, _message) {
	if (!tune_candidate_discard(_revision)) {
		show_debug_message("[TUNE-WORKBENCH] Could not remove failed candidate: " + tune_candidate_slot_dir(_revision));
		return { ok: false, message: _message + " Candidate cleanup failed; see debug output." };
	}
	return { ok: false, message: _message };
}

/// @function tune_candidate_import(_source_path)
/// @description Ingest one ABC in a new isolated directory and return its session-only candidate.
/// @param {string} _source_path Selected external ABC.
/// @returns {struct} Import status, message and in-memory candidate on success.
/// @reads selected ABC, candidate directories, embellishment and rhythm registries
/// @writes candidate artifacts under the writable data directory
/// @objects none
/// @callers Tune Workbench
function tune_candidate_import(_source_path) {
	if (string_lower(filename_ext(_source_path)) != ".abc") {
		return { ok: false, message: "Select an .abc file." };
	}
	var _root = scr_path("data") + "tune_candidates/";
	if (!scr_path_ensure_parent_dir(_root + ".keep")) {
		return { ok: false, message: "Could not create candidate storage." };
	}
	var _revision = tune_candidate_next_slot(_root);
	var _dir = _root + "candidate_" + string(_revision) + "/";
	var _tune_dir = _dir + "tune/";
	if (!scr_path_ensure_parent_dir(_tune_dir + "raw.abc")
		|| !tune_candidate_copy_verified(_source_path, _tune_dir + "raw.abc")) {
		return tune_candidate_import_failure(_revision, "Could not copy and verify the selected file.");
	}
	var _source_hash = tune_candidate_source_hash(_tune_dir + "raw.abc");
	if (_source_hash == "") return tune_candidate_import_failure(_revision, "Could not hash the candidate source.");
	var _source = tune_candidate_read_source(_tune_dir + "raw.abc");
	if (!_source.ok || _source_hash != tune_candidate_source_hash(_tune_dir + "raw.abc")) {
		return tune_candidate_import_failure(_revision, "Could not read a stable candidate source.");
	}
	var _diag = tune_diagnostics_create();
	var _lines = string_split(string_replace_all(_source.text, "\r", ""), "\n");
	var _tunes = 0;
	for (var _i = 0; _i < array_length(_lines); _i++) {
		if (string_upper(string_copy(string_trim(_lines[_i]), 1, 2)) == "X:") _tunes += 1;
	}
	if (_source.text == "") {
		tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "candidate_empty", "The selected ABC is empty.");
	} else if (_tunes > 1) {
		tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "candidate_multiple_tunes",
			"Select an ABC containing only one tune.");
	}
	var _compiled = {};
	var _compiled_ok = false;
	var _ingested = false;
	var _uid = "";
	if (!tune_diagnostics_has_errors(_diag)) {
		try {
			var _headers = abc_parse_headers(_source.text);
			_uid = tune_author_slug(string(_headers[$ "t"] ?? ""));
			if (_uid == "") {
				tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "candidate_title_missing",
					"The ABC needs a usable T: title before it can be accepted as a tune.");
				_uid = "candidate";
			}
			var _result = tune_author_create_from_abc(tune_shadow_read_text(_tune_dir + "raw.abc"),
				_uid, _tune_dir, true, _diag);
			if (_result[$ "write_failed"]) {
				return tune_candidate_import_failure(_revision, "Candidate artifacts could not be written; see debug output.");
			}
			_compiled = is_struct(_result[$ "compiled"]) ? _result[$ "compiled"] : {};
			_compiled_ok = bool(_result[$ "compiled_ok"]);
			_ingested = bool(_result[$ "ok"]);
			_diag = _result[$ "diagnostics"];
		} catch (_error) {
			show_debug_message("[TUNE-WORKBENCH] Candidate ingestion failed: " + string(_error));
			return tune_candidate_import_failure(_revision, "Candidate ingestion failed; see debug output.");
		}
	}
	var _record = {
		revision: _revision,
		layout: "tune",
		source_name: filename_name(_source_path),
		source_hash: _source_hash,
		compiled_ok: _compiled_ok,
		ingested: _ingested,
		diagnostics: _diag
	};
	if (_ingested) {
		_record[$ "compiled_hash"] = tune_candidate_source_hash(_tune_dir + "compiled/" + _uid + ".compiled.json");
		_record[$ "prepared_hash"] = tune_candidate_source_hash(_tune_dir + "prepared.abc");
		_record[$ "manifest_hash"] = tune_candidate_source_hash(_tune_dir + "tune.meta.json");
		if (_record.compiled_hash == "" || _record.prepared_hash == "" || _record.manifest_hash == "") {
			return tune_candidate_import_failure(_revision, "Could not verify candidate artifact identity.");
		}
	} else {
		_record[$ "compiled"] = _compiled;
	}
	if (_source_hash != tune_candidate_source_hash(_tune_dir + "raw.abc")) {
		return tune_candidate_import_failure(_revision, "Candidate source changed during compilation.");
	}
	var _candidate = tune_candidate_load(_record);
	if (_candidate.status != "ready") {
		return tune_candidate_import_failure(_revision, _candidate.message);
	}
	return { ok: true, candidate: _candidate,
		message: _ingested ? "Candidate ingested for review." : "Candidate has ingestion errors; review diagnostics." };
}

/// @function tune_candidate_slot_dir(_revision)
/// @description Resolve only a numbered candidate slot under the writable candidate root.
/// @param {real} _revision Candidate slot number.
/// @returns {string} Candidate directory or an empty string for invalid identity.
/// @reads scr_path("data")
/// @writes none
/// @objects none
/// @callers tune_candidate_discard, tune_candidate_publish
function tune_candidate_slot_dir(_revision) {
	if (!is_real(_revision) || is_nan(_revision) || is_infinity(_revision)
		|| _revision < 1 || floor(_revision) != _revision) return "";
	return scr_path("data") + "tune_candidates/candidate_" + string(_revision) + "/";
}

/// @function tune_candidate_remove_tree(_dir)
/// @description Remove the contents of an already resolved candidate slot, then its directory.
/// @param {string} _dir Candidate directory or descendant ending with '/'.
/// @returns {bool} Whether the directory no longer exists.
/// @reads candidate files and directories
/// @writes candidate files and directories
/// @objects none
/// @callers tune_candidate_discard, tune_candidate_remove_tree
function tune_candidate_remove_tree(_dir) {
	if (!directory_exists(_dir)) return !file_exists(_dir);
	var _dirs = [];
	var _files = [];
	var _name = file_find_first(_dir + "*", fa_directory | fa_hidden | fa_sysfile | fa_readonly | fa_archive);
	while (_name != "") {
		if (_name != "." && _name != "..") {
			if (directory_exists(_dir + _name)) array_push(_dirs, _name);
			else array_push(_files, _name);
		}
		_name = file_find_next();
	}
	file_find_close();
	var _ok = true;
	for (var _i = 0; _i < array_length(_files); _i++) {
		if (!file_delete(_dir + _files[_i])) _ok = false;
	}
	for (var _j = 0; _j < array_length(_dirs); _j++) {
		if (!tune_candidate_remove_tree(_dir + _dirs[_j] + "/")) _ok = false;
	}
	if (_ok) directory_destroy(_dir);
	return _ok && !directory_exists(_dir);
}

/// @function tune_candidate_discard(_revision)
/// @description Delete one known candidate slot without touching the external source.
/// @param {real} _revision Candidate slot number.
/// @returns {bool} Whether the slot is absent.
/// @reads scr_path("data"), candidate files
/// @writes candidate slot files and directories
/// @objects none
/// @callers Tune Workbench
function tune_candidate_discard(_revision) {
	var _dir = tune_candidate_slot_dir(_revision);
	if (_dir == "") return false;
	try {
		return tune_candidate_remove_tree(_dir);
	} catch (_error) {
		show_debug_message("[TUNE-WORKBENCH] Candidate cleanup failed in " + _dir + ": " + string(_error));
		return false;
	}
}

/// @function tune_candidate_copy_score_assets(_candidate, _source, _destination)
/// @description Copy only revalidated score manifests and their listed PNGs.
/// @param {struct} _candidate Candidate and completed render state.
/// @param {string} _source Candidate tune directory.
/// @param {string} _destination Workspace tune directory.
/// @returns {bool} Whether completed runtime assets were copied and verified.
/// @reads candidate score manifests and PNGs
/// @writes workspace score manifests and PNGs
/// @objects none
/// @callers tune_candidate_publish
function tune_candidate_copy_score_assets(_candidate, _source, _destination) {
	var _render = _candidate[$ "render"];
	if (!is_struct(_render) || _render.status != "ready") return true;
	var _bundles = [];
	try {
		if (!is_array(_render.attempts) || array_length(_render.attempts) != array_length(_render.voices)) {
			throw "Completed score group list is invalid.";
		}
		for (var _i = 0; _i < array_length(_render.attempts); _i++) {
			var _voice = _render.attempts[_i].voice;
			if (_voice != _render.voices[_i]) throw "Completed score group identity changed.";
			var _from = _source + "score/" + _voice + "/";
			var _validated = tune_candidate_render_validate(_candidate, _from, _voice);
			if (!_validated.ok) throw _validated.message;
			array_push(_bundles, { voice: _voice, from: _from, images: _validated.images });
		}
		for (var _b = 0; _b < array_length(_bundles); _b++) {
			var _bundle = _bundles[_b];
			var _to = _destination + "score/" + _bundle.voice + "/";
			if (!scr_path_ensure_parent_dir(_to + ".keep")
				|| !tune_candidate_copy_verified(_bundle.from + "score_images.json", _to + "score_images.json")) {
				throw "Cannot copy score manifest for " + _bundle.voice + ".";
			}
			for (var _j = 0; _j < array_length(_bundle.images); _j++) {
				var _name = _bundle.images[_j];
				if (!tune_candidate_copy_verified(_bundle.from + _name, _to + _name)) throw "Cannot copy score image " + _name + ".";
			}
		}
	} catch (_error) {
		tune_candidate_render_fail(_candidate, "Score was not accepted: " + string(_error));
		if (!tune_candidate_remove_tree(_destination + "score/")) {
			show_debug_message("[SCORE-RENDER] Cannot remove incomplete workspace score: " + _destination + "score/");
			return false;
		}
	}
	return true;
}

/// @function tune_candidate_check_identity(_uid)
/// @description Check workspace and built-in manifests for identity, reporting an unavailable root.
/// @param {string} _uid Candidate manifest identity.
/// @returns {struct} Status and user-facing message.
/// @reads workspace and built-in manifests
/// @writes debug output on unavailable roots or invalid manifests
/// @objects none
/// @callers tune_candidate_publish
function tune_candidate_check_identity(_uid) {
	var _roots = [scr_path("tunes"), scr_path("tunes_builtin")];
	var _target = string_lower(string_trim(string(_uid)));
	if (_target == "") return { ok: false, message: "Candidate identity is empty." };
	for (var _r = 0; _r < array_length(_roots); _r++) {
		var _root = _roots[_r];
		if (_root == "" || !directory_exists(_root)) {
			var _library_name = (_r == 0) ? "workspace" : "built-in";
			var _message = "Cannot check " + _library_name + " library; see Output for path.";
			show_debug_message("[TUNE-WORKBENCH] Cannot check tune identities: " + _library_name + " library directory is unavailable: " + _root);
			return { ok: false, message: _message };
		}
		var _manifests = scr_tune_scan_dir(_root);
		for (var _i = 0; _i < array_length(_manifests); _i++) {
			var _path = _manifests[_i];
			var _manifest = undefined;
			try {
				_manifest = tune_manifest_read(scr_tune_library_get_parent_dir(_path));
			} catch (_error) {
				show_debug_message("[TUNE-WORKBENCH] Cannot inspect manifest " + _path + ": " + string(_error));
			}
			if (!is_struct(_manifest) || !is_string(_manifest[$ "tune_uid"])
				|| string_trim(_manifest[$ "tune_uid"]) == "") {
				show_debug_message("[TUNE-WORKBENCH] Missing or invalid tune identity: " + _path);
				return { ok: false, message: "Cannot check tune identities: a manifest is invalid; see debug output." };
			}
			if (string_lower(string_trim(_manifest[$ "tune_uid"])) == _target) {
				return { ok: false, message: "A tune with this identity already exists. Cancel and change the ABC title before importing again." };
			}
		}
	}
	return { ok: true, message: "" };
}

/// @function tune_candidate_publish(_record)
/// @description Publish a validated candidate and only its completed runtime score assets, manifest last.
/// @param {struct} _record Session candidate identity and artifact hashes.
/// @returns {struct} Publication status, message and accepted UID on success.
/// @reads candidate artifacts, render state, score assets, workspace and built-in manifests
/// @writes a new workspace tune folder, render failure state and debug output
/// @objects none
/// @callers Tune Workbench
function tune_candidate_publish(_record) {
	var _render = is_struct(_record) ? _record[$ "render"] : undefined;
	if (is_struct(_render) && (_render.status == "rendering" || _render.status == "cancelling")) {
		return { ok: false, message: "Wait for score rendering to finish before accepting." };
	}
	var _candidate = tune_candidate_load(_record);
	if (string(_candidate[$ "status"] ?? "") != "ready") {
		return { ok: false, message: string(_candidate[$ "message"] ?? "Candidate validation failed.") };
	}
	if (!bool(_candidate[$ "ingested"] ?? false) || !bool(_candidate[$ "compiled_ok"] ?? false)) {
		return { ok: false, message: "Candidate ingestion must succeed before acceptance." };
	}
	var _slot = tune_candidate_slot_dir(_candidate.revision);
	var _source = _slot + "tune/";
	var _manifest = tune_manifest_read(_source);
	var _uid = is_struct(_manifest) ? string(_manifest[$ "tune_uid"] ?? "") : "";
	if (_slot == "" || _uid == "" || tune_author_slug(_uid) != _uid
		|| _uid == "." || _uid == ".." || string_copy(_uid, string_length(_uid), 1) == ".") {
		return { ok: false, message: "Candidate identity cannot be used as a workspace folder." };
	}
	var _compiled_file = tune_candidate_read_source(_source + "compiled/" + _uid + ".compiled.json");
	if (!_compiled_file.ok || !tune_candidate_verify_artifacts(_source, _uid, _candidate.compiled,
		_compiled_file.text, tune_shadow_read_text(_source + "raw.abc"))) {
		return { ok: false, message: "Candidate artifacts are incomplete or invalid." };
	}
	var _collision = tune_candidate_check_identity(_uid);
	if (!_collision.ok) return _collision;
	var _workspace = scr_path("tunes");
	var _destination = _workspace + _uid + "/";
	if (directory_exists(_destination) || file_exists(_workspace + _uid)) {
		return { ok: false, message: "The destination tune folder already exists; nothing was overwritten." };
	}
	if (!scr_path_ensure_parent_dir(_destination + "compiled/.keep")) {
		return { ok: false, message: "Could not create the destination tune folder." };
	}
	var _files = ["raw.abc", "prepared.abc", _uid + ".score_groups.json",
		"compiled/" + _uid + ".compiled.json", "compiled/" + _uid + ".structure.json",
		"compiled/" + _uid + ".beatgrid.json", "compiled/" + _uid + ".events.json",
		"compiled/" + _uid + ".provenance.json"];
	for (var _i = 0; _i < array_length(_files); _i++) {
		if (!tune_candidate_copy_verified(_source + _files[_i], _destination + _files[_i])) {
			show_debug_message("[TUNE-WORKBENCH] Unpublished destination requires cleanup: " + _destination);
			return { ok: false, message: "Could not copy tune artifacts. The unpublished destination requires cleanup; see debug output." };
		}
	}
	if (!tune_candidate_copy_score_assets(_candidate, _source, _destination)) {
		show_debug_message("[TUNE-WORKBENCH] Unpublished destination requires cleanup: " + _destination);
		return { ok: false, message: "Could not verify or copy score assets. The unpublished destination requires cleanup; see debug output." };
	}
	var _temp_manifest = _destination + "tune.meta.json.pending";
	var _final_manifest = _destination + TUNE_MANIFEST_FILENAME;
	_collision = tune_candidate_check_identity(_uid);
	if (!_collision.ok) {
		show_debug_message("[TUNE-WORKBENCH] Unpublished destination requires cleanup: " + _destination);
		return { ok: false, message: _collision.message + " The unpublished destination requires cleanup; see debug output." };
	}
	if (!tune_candidate_copy_verified(_source + TUNE_MANIFEST_FILENAME, _temp_manifest)
		|| file_exists(_final_manifest) || !file_rename(_temp_manifest, _final_manifest)) {
		show_debug_message("[TUNE-WORKBENCH] Could not publish manifest in " + _destination);
		return { ok: false, message: "Could not publish the tune manifest; inspect the destination before retrying." };
	}
	return { ok: true, uid: _uid, message: "Tune accepted." };
}

// Score-image sizing. Ported from ResolveScoreExportImageWidth in the Excel pipeline
// (`scripts/Excel - Parse_ABC.txt`), which sized each measure PNG so its engraved content
// filled the same on-screen slot the timeline would give that measure at default tempo.
// abcjs fills roughly 80% of the canvas with note content; the rest is margin.
#macro SCORE_EXPORT_DEFAULT_VIEW_AHEAD_MS 4500
#macro SCORE_EXPORT_DEFAULT_VIEW_BEHIND_MS 2250
#macro SCORE_EXPORT_DEFAULT_BPM 84
#macro SCORE_EXPORT_DEFAULT_VIEWPORT_PX 800
#macro SCORE_EXPORT_DEFAULT_IMAGE_WIDTH_MIN 360
#macro SCORE_EXPORT_DEFAULT_IMAGE_WIDTH_MAX 1400
#macro SCORE_EXPORT_CONTENT_FILL_RATIO 0.8

/// @function tune_author_slug(_title)
/// @description Turn a tune title into a folder-safe name.
/// @param {string} _title  Tune title
/// @returns {string}  Folder name
function tune_author_slug(_title) {
	var _s = string_trim(string(_title));
	var _bad = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"];
	for (var _i = 0; _i < array_length(_bad); _i++) {
		_s = string_replace_all(_s, _bad[_i], "");
	}
	return string_trim(_s);
}

/// @function tune_author_write_text(_path, _text)
/// @description Write a text file, replacing any existing content.
/// @param {string} _path  Destination path
/// @param {string} _text  File contents
/// @returns {bool}  True on success
function tune_author_write_text(_path, _text) {
	var _f = file_text_open_write(_path);
	if (_f < 0) return false;
	file_text_write_string(_f, string(_text));
	file_text_close(_f);
	return true;
}

/// @function tune_author_score_setting_number(_authored, _key, _default)
/// @description Read a positive numeric score-export override from the manifest authored block.
/// @param {struct} _authored  Manifest `authored` struct, or undefined
/// @param {string} _key       Override key
/// @param {real}   _default   Value used when absent, unparseable or non-positive
/// @returns {real}
function tune_author_score_setting_number(_authored, _key, _default) {
	if (!is_struct(_authored)) return _default;
	if (!variable_struct_exists(_authored, _key)) return _default;

	var _raw = variable_struct_get(_authored, _key);
	if (is_real(_raw)) return (_raw > 0) ? _raw : _default;

	var _s = string_trim(string(_raw));
	if (_s == "") return _default;

	var _v = real(_s);
	return (_v > 0) ? _v : _default;
}

/// @function tune_author_score_setting_bool(_authored, _key)
/// @description Read a boolean score-export override from the manifest authored block.
/// @param {struct} _authored  Manifest `authored` struct, or undefined
/// @param {string} _key       Override key
/// @returns {bool}
function tune_author_score_setting_bool(_authored, _key) {
	if (!is_struct(_authored)) return false;
	if (!variable_struct_exists(_authored, _key)) return false;

	var _raw = variable_struct_get(_authored, _key);
	if (is_real(_raw)) return (_raw != 0);

	var _s = string_lower(string_trim(string(_raw)));
	return (_s == "true" || _s == "1" || _s == "yes");
}

/// @function tune_author_score_canonical_measure_units(_compiled)
/// @description Canonical full-measure length in tune units. Prefers the compiled beat grid;
///              falls back to the longest measure span, since pickups are always shorter.
/// @param {struct} _compiled  Compiled tune
/// @returns {real}  Units per full measure, or 0 when it cannot be determined
function tune_author_score_canonical_measure_units(_compiled) {
	if (!is_struct(_compiled)) return 0;

	var _grid = _compiled[$ "beat_grid"];
	if (is_struct(_grid)) {
		var _upm = real(_grid[$ "units_per_measure"] ?? 0);
		if (_upm > 0) return _upm;
	}

	var _structure = _compiled[$ "structure"];
	if (!is_struct(_structure)) return 0;

	var _measures = _structure[$ "measures"];
	if (!is_array(_measures)) return 0;

	var _longest = 0;
	for (var _i = 0; _i < array_length(_measures); _i++) {
		var _m = _measures[_i];
		var _span = real(_m[$ "end_units"] ?? 0) - real(_m[$ "start_units"] ?? 0);
		if (_span > _longest) _longest = _span;
	}
	return _longest;
}

/// @function tune_author_score_measure_duration_ms(_compiled, _bpm)
/// @description Canonical measure duration in ms, derived from compiled unit space rather than
///              re-parsed ABC timing. The unit length comes from `L:` and the beat from the parsed
///              `Q:` beat unit, so score sizing and playback timing resolve identically for
///              compound and cut-time meters.
/// @param {struct} _compiled  Compiled tune
/// @param {real}   _bpm       Displayed beats per minute
/// @returns {real}  Measure duration in ms, or 0 when it cannot be determined
function tune_author_score_measure_duration_ms(_compiled, _bpm) {
	if (!is_struct(_compiled) || _bpm <= 0) return 0;

	var _duration_units = tune_author_score_canonical_measure_units(_compiled);
	if (_duration_units <= 0) return 0;

	var _unit_fraction = abc_parse_fraction(string(_compiled[$ "unit_note_length"] ?? "1/8"));
	if (_unit_fraction <= 0) _unit_fraction = 0.125;

	var _quarter_bpm = timing_get_effective_quarter_bpm_from_beat_unit(
		_bpm,
		real(_compiled[$ "tempo_beat_unit_fraction"] ?? 0),
		string(_compiled[$ "meter"] ?? "4/4"));
	if (_quarter_bpm <= 0) return 0;

	var _ms_per_unit = (60000 / _quarter_bpm) * (_unit_fraction / 0.25);
	return _duration_units * _ms_per_unit;
}

/// @function tune_author_score_resolve_bpm(_compiled, _authored)
/// @description Resolve the tempo used for score sizing: authored override, then the compiled
///              default, then the export fallback.
/// @param {struct} _compiled  Compiled tune
/// @param {struct} _authored  Manifest `authored` struct, or undefined
/// @returns {real}  Beats per minute
function tune_author_score_resolve_bpm(_compiled, _authored) {
	var _bpm = tune_author_score_setting_number(_authored, "tempo_default", 0);
	if (_bpm > 0) return _bpm;

	if (is_struct(_compiled)) {
		_bpm = real(_compiled[$ "tempo_default"] ?? 0);
		if (_bpm > 0) return _bpm;
	}
	return SCORE_EXPORT_DEFAULT_BPM;
}

/// @function tune_author_score_resolve_image_width(_compiled, _authored)
/// @description Size each measure PNG so its engraved content fills the same on-screen slot the
///              timeline gives that measure. Restores the Excel `ResolveScoreExportImageWidth`
///              algorithm using canonical compiled measure duration.
/// @param {struct} _compiled  Compiled tune
/// @param {struct} _authored  Manifest `authored` struct, or undefined
/// @returns {real}  Image width in pixels
/// @reads   compiled beat grid and structure, manifest authored overrides
/// @writes  none
/// @objects none
/// @callers tune_author_write_score_image_batch
function tune_author_score_resolve_image_width(_compiled, _authored) {
	var _fixed = tune_author_score_setting_number(_authored, "score_image_width", 0);
	if (_fixed > 0) return round(_fixed);

	var _ahead = tune_author_score_setting_number(_authored, "score_viewport_ahead_ms", SCORE_EXPORT_DEFAULT_VIEW_AHEAD_MS);
	var _behind = tune_author_score_setting_number(_authored, "score_viewport_behind_ms", SCORE_EXPORT_DEFAULT_VIEW_BEHIND_MS);
	var _viewport_px = tune_author_score_setting_number(_authored, "score_viewport_px", SCORE_EXPORT_DEFAULT_VIEWPORT_PX);
	var _min = tune_author_score_setting_number(_authored, "score_image_width_min", SCORE_EXPORT_DEFAULT_IMAGE_WIDTH_MIN);
	var _max = tune_author_score_setting_number(_authored, "score_image_width_max", SCORE_EXPORT_DEFAULT_IMAGE_WIDTH_MAX);

	if (_max < _min) {
		var _swap = _min;
		_min = _max;
		_max = _swap;
	}

	var _bpm = tune_author_score_resolve_bpm(_compiled, _authored);
	var _measure_ms = tune_author_score_measure_duration_ms(_compiled, _bpm);

	// Without canonical timing there is nothing to scale against; keep the previous flat width.
	if (_measure_ms <= 0) return round(SCORE_EXPORT_DEFAULT_VIEWPORT_PX);

	var _viewport_ms = _ahead + _behind;
	if (_viewport_ms <= 0) _viewport_ms = SCORE_EXPORT_DEFAULT_VIEW_AHEAD_MS + SCORE_EXPORT_DEFAULT_VIEW_BEHIND_MS;

	var _px_per_ms = _viewport_px / _viewport_ms;
	var _width = (_measure_ms * _px_per_ms) / SCORE_EXPORT_CONTENT_FILL_RATIO;

	if (_width < _min) _width = _min;
	if (_width > _max) _width = _max;
	return round(_width);
}

/// @function tune_author_write_score_settings(_score_dir, _width, _merge_split_bars, _authored, [_part_voice])
/// @description Write the render-intent sidecar consumed by abc_to_png.js as its fourth argument.
///              `image_width` is emitted only when the tune authors an explicit width; omitting it
///              is the signal that the engraver should derive the canvas from engraved content.
/// @param {string} _score_dir         Absolute score output directory, ending with '/'
/// @param {real}   _width             Resolved image width, emitted only as an explicit override
/// @param {bool}   _merge_split_bars  Whether the engraver should merge complementary partial bars
/// @param {struct} [_authored]        Manifest `authored` struct, or undefined
/// @param {string} [_part_voice]       Canonical voice selected for engraving
/// @returns {string}  Written path, or an empty string when writing failed
/// @reads   manifest authored overrides
/// @writes  <tune>/score/abc_to_png_settings.json or per-voice score subdirectory settings
/// @objects none
/// @callers tune_author_write_score_image_batch, tune_candidate_render_next
function tune_author_write_score_settings(_score_dir, _width, _merge_split_bars, _authored = undefined, _part_voice = "") {
	var _path = _score_dir + (string(_part_voice) == "" ? "" : string(_part_voice) + "/") + "abc_to_png_settings.json";
	if (string(_part_voice) != "") {
		var _voice_dir = _score_dir + string(_part_voice) + "/";
		if (!directory_exists(_voice_dir)) directory_create(_voice_dir);
	}

	// Defaults mirror the engraver's own; emitted for explicitness and future configurability.
	var _staff_width = tune_author_score_setting_number(_authored, "staff_width", 300);
	var _staff_ref_units = tune_author_score_setting_number(_authored, "staff_width_reference_units", 8);
	var _staff_min = tune_author_score_setting_number(_authored, "staff_width_min", 120);
	var _staff_max = tune_author_score_setting_number(_authored, "staff_width_max", 1200);

	var _per_measure = true;
	if (is_struct(_authored) && variable_struct_exists(_authored, "staff_width_per_measure")) {
		_per_measure = tune_author_score_setting_bool(_authored, "staff_width_per_measure");
	}

	var _json = "{";
	if (tune_author_score_setting_number(_authored, "score_image_width", 0) > 0) {
		_json += "\"image_width\":" + string(_width) + ",";
	}
	_json += "\"merge_split_bars\":" + (_merge_split_bars ? "true" : "false")
		+ ",\"staff_width\":" + string(_staff_width)
		+ ",\"staff_width_reference_units\":" + string(_staff_ref_units)
		+ ",\"staff_width_min\":" + string(_staff_min)
		+ ",\"staff_width_max\":" + string(_staff_max)
		+ ",\"staff_width_per_measure\":" + (_per_measure ? "true" : "false")
		+ (string(_part_voice) == "" ? "" : ",\"part_voice\":\"" + string(_part_voice) + "\"")
		+ "}";

	if (!tune_author_write_text(_path, _json)) return "";
	return _path;
}

/// @function tune_author_score_image_export_command(_abc_path, _score_dir, _width, _settings_path)
/// @description Build the deterministic external Node engraving command for a new tune's score bundle.
/// @param {string} _abc_path       Absolute ABC path just written by the authoring flow
/// @param {string} _score_dir      Absolute score output directory
/// @param {real}   _width          Resolved image width
/// @param {string} [_settings_path] Render-intent sidecar; omitted from the command when empty
/// @returns {string}  Copyable command line for abc_to_png.js
/// @reads none
/// @writes none
/// @objects none
/// @callers tune_author_write_score_image_batch
function tune_author_score_image_export_command(_abc_path, _score_dir, _width, _settings_path = "") {
	var _cmd = "\"C:\\Program Files\\nodejs\\node.exe\" \"C:\\tools\\abc_to_png.js\" \""
		+ _abc_path + "\" \"" + _score_dir + "\" " + string(_width);
	if (string(_settings_path) != "") _cmd += " \"" + _settings_path + "\"";
	return _cmd;
}

/// @function tune_author_write_score_image_batch(_dir, _folder, _compiled, _manual)
/// @description Write score groups and, for developer ingestion, the manual batch and settings.
/// @param {string} _dir       Newly authored tune directory
/// @param {string} _folder    Tune file stem
/// @param {struct} [_compiled] Compiled tune used to size the images
/// @param {bool} [_manual] Write the developer-only batch and settings.
/// @returns {string} Written batch or groups path, or an empty string on failure.
/// @reads  compiled tune, `<tune>/tune.meta.json` authored overrides
/// @writes score groups, and developer-only batch and per-voice score settings
/// @objects none
/// @callers tune_author_create_from_abc
function tune_author_write_score_image_batch(_dir, _folder, _compiled = undefined, _manual = true) {
	var _score_dir = _dir + "score/";
	var _images_dir = _dir + "images/";
	if (!directory_exists(_score_dir)) directory_create(_score_dir);
	if (!directory_exists(_images_dir)) directory_create(_images_dir);
	if (!directory_exists(_score_dir) || !directory_exists(_images_dir)) return "";

	// Authored overrides survive manifest rebuilds, so an existing manifest is the source here.
	var _manifest = tune_manifest_read(_dir);
	var _authored = (is_struct(_manifest) && is_struct(_manifest[$ "authored"]))
		? _manifest[$ "authored"] : undefined;

	var _width = tune_author_score_resolve_image_width(_compiled, _authored);
	var _merge = tune_author_score_setting_bool(_authored, "score_merge_split_bars");
	// Engraving consumes Prepared ABC, so score images follow the expanded, part-marked source.
	var _abc_path = _dir + "prepared.abc";
	var _batch_path = _score_dir + "render_score_images.bat";
	var _batch = -1;
	if (_manual) {
		_batch = file_text_open_write(_batch_path);
		if (_batch < 0) return "";
		file_text_write_string(_batch, "@echo off\n");
		file_text_write_string(_batch, "set \"PATH=C:\\tools;%PATH%\"\n");
	}
	var _pipe_voices = [];
	var _known_pipe_voices = ["pipes_melody", "pipes_harmony1", "pipes_harmony2", "pipes_harmony3"];
	var _compiled_voices = is_struct(_compiled) ? (_compiled[$ "voices"] ?? []) : [];
	for (var _known_i = 0; _known_i < array_length(_known_pipe_voices); _known_i++) {
		var _known_voice = _known_pipe_voices[_known_i];
		for (var _compiled_i = 0; _compiled_i < array_length(_compiled_voices); _compiled_i++) {
			if (voice_registry_canonicalize_voice_name(_compiled_voices[_compiled_i]) == _known_voice) {
				array_push(_pipe_voices, _known_voice);
				break;
			}
		}
	}
	if (array_length(_pipe_voices) <= 0) _pipe_voices = ["pipes_melody"];
	var _groups_json = "{\n  \"default_group\": \"pipes_melody\",\n  \"groups\": [\n";
	var _group_count = 0;
	for (var _voice_i = 0; _voice_i < array_length(_pipe_voices); _voice_i++) {
		var _voice = _pipe_voices[_voice_i];
		if (_manual) {
			var _voice_dir = _score_dir + _voice + "/";
			if (!directory_exists(_voice_dir)) directory_create(_voice_dir);
			var _voice_settings = tune_author_write_score_settings(_score_dir, _width, _merge, _authored, _voice);
			if (!directory_exists(_voice_dir) || _voice_settings == "") {
				file_text_close(_batch);
				show_debug_message("[SCORE-EXPORT] Could not write settings for " + _voice);
				return "";
			}
			file_text_write_string(_batch,
				tune_author_score_image_export_command(_abc_path, _voice_dir, _width, _voice_settings) + "\n"
				+ "if errorlevel 1 exit /b %errorlevel%\n");
		}
		if (_group_count > 0) _groups_json += ",\n";
		_groups_json += "    {\n"
			+ "      \"group\": \"" + _voice + "\",\n"
			+ "      \"part_voice\": \"" + _voice + "\",\n"
			+ "      \"part_channel\": " + string(2 + _voice_i) + ",\n"
			+ "      \"subdir\": \"" + _voice + "\"\n"
			+ "    }";
		_group_count += 1;
	}
	_groups_json += "\n  ]\n}\n";
	var _groups_path = _dir + _folder + ".score_groups.json";
	if (!tune_author_write_text(_groups_path, _groups_json)) {
		if (_manual) file_text_close(_batch);
		return "";
	}
	if (_manual) {
		file_text_write_string(_batch, "if not exist \"" + _score_dir + "pipes_melody\\score_images.json\" exit /b 1\n");
		file_text_close(_batch);
	}

	show_debug_message("[SCORE-EXPORT] " + _folder + " | width=" + string(_width)
		+ " merge_split_bars=" + string(_merge)
		+ " | pipe score groups=" + string(_group_count));
	return _manual ? _batch_path : _groups_path;
}

/// @function tune_candidate_verify_artifacts(_dir, _folder, _compiled, _compiled_json, _abc_text)
/// @description Verify the normal ingestion and score-group artifacts before publishing a candidate.
/// @param {string} _dir Isolated tune directory.
/// @param {string} _folder Tune identity and artifact stem.
/// @param {struct} _compiled Compiled tune produced by ingestion.
/// @param {string} _compiled_json Exact serialized compiled artifact written by ingestion.
/// @param {string} _abc_text Source text as read by the normal loader.
/// @returns {bool} Whether the artifacts are complete and consistent.
/// @reads candidate tune artifacts
/// @writes none
/// @objects none
/// @callers tune_author_create_from_abc, tune_candidate_publish
function tune_candidate_verify_artifacts(_dir, _folder, _compiled, _compiled_json, _abc_text) {
	var _compiled_name = "compiled/" + _folder + ".compiled.json";
	var _compiled_file = tune_candidate_read_source(_dir + _compiled_name);
	var _prepared_file = tune_candidate_read_source(_dir + "prepared.abc");
	if (!_compiled_file.ok || _compiled_file.text != _compiled_json
		|| !_prepared_file.ok || _prepared_file.text == ""
		|| !tune_provenance_matches(_compiled[$ "provenance"], _abc_text, { annotations: [] })) return false;

	var _manifest = tune_manifest_read(_dir);
	var _source = is_struct(_manifest) ? _manifest[$ "source"] : undefined;
	var _artifacts = is_struct(_manifest) ? _manifest[$ "artifacts"] : undefined;
	if (!is_struct(_source) || !is_struct(_artifacts)
		|| string(_manifest[$ "tune_uid"] ?? "") != _folder
		|| string(_source[$ "abc"] ?? "") != "raw.abc"
		|| string(_artifacts[$ "compiled"] ?? "") != _compiled_name
		|| string(_artifacts[$ "score_dir"] ?? "") != "score/") return false;

	var _levels = ["structure", "beatgrid", "events", "provenance"];
	for (var _i = 0; _i < array_length(_levels); _i++) {
		var _level = _levels[_i];
		var _level_name = "compiled/" + _folder + "." + _level + ".json";
		if (string(_artifacts[$ _level] ?? "") != _level_name) return false;
		var _level_file = tune_candidate_read_source(_dir + _level_name);
		if (!_level_file.ok || _level_file.text == "") return false;
		var _level_data = json_parse(_level_file.text);
		if (!is_struct(_level_data)
			|| string(_level_data[$ "tune_uid"] ?? "") != string(_compiled[$ "tune_uid"] ?? "")) return false;
	}

	var _groups_file = tune_candidate_read_source(_dir + _folder + ".score_groups.json");
	if (!_groups_file.ok || _groups_file.text == "") return false;
	var _groups_data = json_parse(_groups_file.text);
	var _groups = is_struct(_groups_data) ? _groups_data[$ "groups"] : undefined;
	if (!is_array(_groups) || array_length(_groups) == 0) return false;
	var _known_voices = ["pipes_melody", "pipes_harmony1", "pipes_harmony2", "pipes_harmony3"];
	for (var _g = 0; _g < array_length(_groups); _g++) {
		var _group = _groups[_g];
		if (!is_struct(_group)) return false;
		var _voice = string(_group[$ "part_voice"] ?? "");
		var _known = false;
		for (var _v = 0; _v < array_length(_known_voices); _v++) {
			if (_voice == _known_voices[_v]) _known = true;
		}
		if (!_known || string(_group[$ "subdir"] ?? "") != _voice) return false;
	}
	return true;
}

/// @function tune_candidate_render_fail(_candidate, _message)
/// @description Record a derived-score failure without invalidating the ingested candidate.
/// @param {struct} _candidate Session candidate.
/// @param {string} _message Failure details.
/// @returns {undefined}
/// @reads candidate render state
/// @writes candidate render state and debug output
/// @objects none
/// @callers tune_candidate_render_begin, tune_candidate_render_next, tune_candidate_render_poll
function tune_candidate_render_fail(_candidate, _message) {
	_candidate.render.status = "failed";
	_candidate.render.message = _message;
	show_debug_message("[SCORE-RENDER] " + _message);
}

/// @function tune_candidate_render_validate(_candidate, _dir, _voice)
/// @description Validate a complete voice bundle and its physical PNG dimensions.
/// @param {struct} _candidate Current candidate.
/// @param {string} _dir Voice output directory ending with '/'.
/// @param {string} _voice Canonical pipe voice.
/// @returns {struct} Validation status, message and image filenames.
/// @reads rendered score manifest, PNGs and compiled written bars
/// @writes temporary sprites and debug output
/// @objects none
/// @callers tune_candidate_render_poll, tune_candidate_publish
function tune_candidate_render_validate(_candidate, _dir, _voice) {
	var _manifest;
	try {
		_manifest = scr_tune_parse_json_file(_dir + "score_images.json");
	} catch (_error) {
		return { ok: false, message: "Invalid score manifest for " + _voice + ": " + string(_error) };
	}
	var _images = is_struct(_manifest) ? _manifest[$ "images"] : undefined;
	var _meta = is_struct(_manifest) ? _manifest[$ "image_meta"] : undefined;
	var _structure = _candidate.compiled[$ "structure"];
	var _bars = is_struct(_structure) ? _structure[$ "bars"] : undefined;
	if (!is_array(_images) || !is_array(_meta) || !is_array(_bars)
		|| array_length(_images) == 0 || array_length(_images) != array_length(_meta)) {
		return { ok: false, message: "Missing or invalid score images/metadata for " + _voice + "." };
	}
	if (array_length(_images) != array_length(_bars)) {
		return { ok: false, message: "Written mismatch for " + _voice + ": " + string(array_length(_bars))
			+ " spans / " + string(array_length(_images)) + " images." };
	}
	if (string(_manifest[$ "part_voice"] ?? "") != _voice) {
		return { ok: false, message: "Score manifest voice mismatch for " + _voice + "." };
	}
	var _has_pickup = _manifest[$ "has_pickup"];
	if (!is_bool(_has_pickup)
		|| real(_manifest[$ "bar_count"] ?? -1) != array_length(_images) - (_has_pickup ? 1 : 0)
		|| real(_manifest[$ "pickup_image_index"] ?? -2) != (_has_pickup ? 0 : -1)) {
		return { ok: false, message: "Invalid score bar or pickup count for " + _voice + "." };
	}
	var _maps = ["playback_to_image", "measure_map"];
	for (var _m = 0; _m < array_length(_maps); _m++) {
		var _map = _manifest[$ _maps[_m]];
		if (!is_array(_map) || array_length(_map) != real(_manifest[$ "bar_count"] ?? -1)) {
			return { ok: false, message: "Invalid " + _maps[_m] + " count for " + _voice + "." };
		}
		for (var _mi = 0; _mi < array_length(_map); _mi++) {
			var _index = _map[_mi];
			if (!is_real(_index) || floor(_index) != _index || _index < 0 || _index >= array_length(_images)
				|| _index != _mi + (_has_pickup ? 1 : 0)) {
				return { ok: false, message: "Invalid " + _maps[_m] + " image index for " + _voice + "." };
			}
		}
	}
	for (var _i = 0; _i < array_length(_images); _i++) {
		var _name = _images[_i];
		var _item = _meta[_i];
		var _number = string(_i + (_has_pickup ? 0 : 1));
		while (string_length(_number) < 3) _number = "0" + _number;
		if (!is_string(_name) || _name != "m" + _number + ".png"
			|| !is_struct(_item) || string(_item[$ "file"] ?? "") != _name) {
			return { ok: false, message: "Invalid score image order or metadata for " + _voice + "." };
		}
		if (!file_exists(_dir + _name)) return { ok: false, message: "Missing score image " + _name + " for " + _voice + "." };
		var _sprite = sprite_add(_dir + _name, 1, false, false, 0, 0);
		if (!sprite_exists(_sprite)) return { ok: false, message: "Cannot load score image " + _name + " for " + _voice + "." };
		var _width = sprite_get_width(_sprite);
		var _height = sprite_get_height(_sprite);
		sprite_delete(_sprite);
		if (_width != real(_item[$ "width_px"] ?? 0) || _height != real(_item[$ "height_px"] ?? 0)) {
			return { ok: false, message: "Score PNG dimensions differ from metadata for " + _name + "." };
		}
	}
	return { ok: true, images: _images, message: "" };
}

/// @function tune_candidate_render_next(_candidate)
/// @description Start the next voice in a unique candidate-owned attempt.
/// @param {struct} _candidate Current candidate.
/// @returns {bool} Whether a contained renderer job started.
/// @reads candidate artifacts, render state and bundled renderer
/// @writes candidate attempt files, render state and debug output
/// @objects none
/// @callers tune_candidate_render_begin, tune_candidate_render_poll
function tune_candidate_render_next(_candidate) {
	var _render = _candidate.render;
	var _slot = tune_candidate_slot_dir(_candidate.revision);
	var _tune_dir = _slot + "tune/";
	var _root = _slot + "render/";
	if (!scr_path_ensure_parent_dir(_root + ".keep")) {
		tune_candidate_render_fail(_candidate, "Cannot create candidate render workspace.");
		return false;
	}
	var _attempt = score_renderer_attempt_create(_root);
	if (_attempt == "") {
		tune_candidate_render_fail(_candidate, "Cannot create render attempt: " + score_renderer_error());
		return false;
	}
	_attempt += "/";
	var _voice = _render.voices[_render.index];
	var _manifest = tune_manifest_read(_tune_dir);
	var _authored = is_struct(_manifest) ? _manifest[$ "authored"] : undefined;
	var _width = tune_author_score_resolve_image_width(_candidate.compiled, _authored);
	var _merge = tune_author_score_setting_bool(_authored, "score_merge_split_bars");
	var _settings = tune_author_write_score_settings(_attempt, _width, _merge, _authored, _voice);
	if (_settings == "" || !tune_candidate_copy_verified(_settings, _attempt + "settings.json")
		|| !tune_candidate_copy_verified(_tune_dir + "prepared.abc", _attempt + "prepared.abc")) {
		tune_candidate_render_fail(_candidate, "Cannot prepare render attempt for " + _voice + ".");
		return false;
	}
	_render.attempt = _attempt;
	if (score_renderer_start(working_directory + "score_renderer/", _attempt, _width) != 0) {
		tune_candidate_render_fail(_candidate, "Cannot start score rendering: " + score_renderer_error());
		return false;
	}
	_render.status = "rendering";
	_render.message = "Rendering score: " + _voice + ".";
	return true;
}

/// @function tune_candidate_render_begin(_candidate)
/// @description Initialize the candidate's derived-score job and start its first pipe voice.
/// @param {struct} _candidate Successfully ingested candidate.
/// @returns {undefined}
/// @reads candidate score groups and compiled data
/// @writes candidate render state and attempt files
/// @objects none
/// @callers scr_tune_workbench_import_path
function tune_candidate_render_begin(_candidate) {
	_candidate.render = { status: "preparing", message: "", revision: _candidate.revision, index: 0, voices: [], attempts: [], attempt: "" };
	try {
		var _dir = tune_candidate_slot_dir(_candidate.revision) + "tune/";
		var _manifest = tune_manifest_read(_dir);
		var _uid = is_struct(_manifest) ? string(_manifest[$ "tune_uid"] ?? "") : "";
		var _groups = scr_tune_parse_json_file(_dir + _uid + ".score_groups.json");
		var _list = is_struct(_groups) ? _groups[$ "groups"] : undefined;
		if (!is_array(_list) || array_length(_list) == 0) {
			tune_candidate_render_fail(_candidate, "Candidate score groups are missing or invalid.");
			return;
		}
		var _known = ["pipes_melody", "pipes_harmony1", "pipes_harmony2", "pipes_harmony3"];
		for (var _i = 0; _i < array_length(_list); _i++) {
			var _group = _list[_i];
			var _voice = is_struct(_group) ? string(_group[$ "part_voice"] ?? "") : "";
			if (!array_contains(_known, _voice) || array_contains(_candidate.render.voices, _voice)
				|| string(_group[$ "subdir"] ?? "") != _voice) {
				tune_candidate_render_fail(_candidate, "Candidate score group is invalid.");
				return;
			}
			array_push(_candidate.render.voices, _voice);
		}
		tune_candidate_render_next(_candidate);
	} catch (_error) {
		tune_candidate_render_fail(_candidate, "Cannot prepare candidate score: " + string(_error));
	}
}

/// @function tune_candidate_render_poll(_candidate)
/// @description Poll a candidate's contained job, validate every voice, and promote only complete bundles.
/// @param {struct} _candidate Candidate owning the active job.
/// @returns {bool} Whether the render state changed.
/// @reads candidate artifacts, renderer status and attempt output
/// @writes candidate render state, verified score files and debug output
/// @objects none
/// @callers scr_tune_workbench_render_tick
function tune_candidate_render_poll(_candidate) {
	var _render = _candidate.render;
	if (_render.status != "rendering" && _render.status != "cancelling") return false;
	var _status = score_renderer_poll();
	if (_status == -1) return false;
	if (_status == -2) {
		var _message = "Cannot query renderer; candidate files are retained: " + score_renderer_error();
		if (_render.message != _message) {
			_render.message = _message;
			show_debug_message("[SCORE-RENDER] " + _message);
			return true;
		}
		return false;
	}
	if (_status == -3) {
		_render.status = "cancelled";
		_render.message = "Score rendering cancelled.";
		return true;
	}
	var _voice = _render.voices[_render.index];
	if (_status != 0) {
		tune_candidate_render_fail(_candidate, "Score render failed for " + _voice + " (exit " + string(_status)
			+ "); log: " + _render.attempt + "render.log");
		return true;
	}
	try {
		var _current = tune_candidate_load(_candidate);
		if (string(_current[$ "status"] ?? "") != "ready") {
			tune_candidate_render_fail(_candidate, "Candidate changed while rendering: " + string(_current[$ "message"] ?? "validation failed"));
			return true;
		}
		var _validated = tune_candidate_render_validate(_candidate, _render.attempt, _voice);
		if (!_validated.ok) {
			tune_candidate_render_fail(_candidate, _validated.message);
			return true;
		}
		array_push(_render.attempts, { voice: _voice, dir: _render.attempt, images: _validated.images });
		_render.index += 1;
		if (_render.index < array_length(_render.voices)) {
			tune_candidate_render_next(_candidate);
			return true;
		}
		var _score = tune_candidate_slot_dir(_candidate.revision) + "tune/score/";
		for (var _v = 0; _v < array_length(_render.attempts); _v++) {
			var _bundle = _render.attempts[_v];
			var _destination = _score + _bundle.voice + "/";
			if (!scr_path_ensure_parent_dir(_destination + ".keep")
				|| !tune_candidate_copy_verified(_bundle.dir + "score_images.json", _destination + "score_images.json")) {
				throw "Cannot promote score manifest for " + _bundle.voice + ".";
			}
			for (var _i = 0; _i < array_length(_bundle.images); _i++) {
				var _name = _bundle.images[_i];
				if (!tune_candidate_copy_verified(_bundle.dir + _name, _destination + _name)) {
					throw "Cannot promote score image " + _name + ".";
				}
			}
		}
		_render.status = "ready";
		_render.message = "Score rendering complete.";
	} catch (_error) {
		tune_candidate_render_fail(_candidate, "Score validation or promotion failed: " + string(_error));
	}
	return true;
}

/// @function tune_author_index_entry(_compiled, _diag)
/// @description Build the tune_library index row for a compiled tune.
/// @param {struct} _compiled  Compiled tune
/// @param {struct} _diag      Diagnostics from the compile
/// @returns {struct}  Index entry
function tune_author_index_entry(_compiled, _diag) {
	var _structure = _compiled[$ "structure"];
	var _measures = _structure[$ "measures"];
	var _has_pickup = false;
	for (var _i = 0; _i < array_length(_measures); _i++) {
		if (_measures[_i].pickup_role == "pickup_head") { _has_pickup = true; break; }
	}

	var _counts = _diag[$ "counts"];
	return {
		tune_uid: string(_compiled[$ "tune_uid"]),
		title: string(_compiled[$ "title"]),
		composer: string(_compiled[$ "composer"]),
		rhythm_type: string(_compiled[$ "rhythm_type"]),
		meter: string(_compiled[$ "meter"]),
		parts: scr_tune_struct_get(_structure, "parts", []),
		measures_total: array_length(_measures),
		voices: _compiled[$ "voices"],
		has_pickup: _has_pickup,
		tempo_default: real(_compiled[$ "tempo_default"]),
		tags: [],
		compiled_ok: !tune_diagnostics_has_errors(_diag),
		diagnostic_counts: {
			error: real(_counts[$ "error"]),
			warning: real(_counts[$ "warning"]),
			info: real(_counts[$ "info"])
		}
	};
}

/// @function tune_author_log_summary(_compiled)
/// @description Print a human-readable structure summary of a compiled tune.
/// @param {struct} _compiled  Compiled tune
/// @returns {undefined}
function tune_author_log_summary(_compiled) {
	var _structure = _compiled[$ "structure"];
	var _measures = _structure[$ "measures"];
	var _grid = _compiled[$ "beat_grid"];
	var _events = _compiled[$ "events"];

	show_debug_message("[TUNE] \"" + string(_compiled[$ "title"]) + "\""
		+ "  meter=" + string(_compiled[$ "meter"])
		+ "  L=" + string(_compiled[$ "unit_note_length"])
		+ "  Q=" + string(_compiled[$ "tempo_default"]));
	show_debug_message("[TUNE] measures=" + string(array_length(_measures))
		+ "  beats=" + string(array_length(_grid[$ "beats"]))
		+ "  units/beat=" + string(_grid[$ "units_per_beat"]));

	var _voices = variable_struct_get_names(_events);
	for (var _v = 0; _v < array_length(_voices); _v++) {
		var _list = variable_struct_get(_events, _voices[_v]);
		var _orn = 0;
		for (var _i = 0; _i < array_length(_list); _i++) {
			if (_list[_i].has_ornament) _orn += 1;
		}
		show_debug_message("[TUNE]   voice " + _voices[_v]
			+ ": " + string(array_length(_list)) + " notes, "
			+ string(_orn) + " ornamented");
	}

	for (var _i = 0; _i < min(4, array_length(_measures)); _i++) {
		var _m = _measures[_i];
		show_debug_message("[TUNE]   " + _m.measure_uid
			+ "  beats=" + string(_m.actual_beats) + "/" + string(_m.expected_beats)
			+ ((_m.pickup_role != "none") ? ("  " + _m.pickup_role + " <-> " + _m.complement_uid) : ""));
	}
	if (array_length(_measures) > 4) show_debug_message("[TUNE]   …");
}

/// @function tune_author_log_compiled_detail(_compiled)
/// @description Dump the loaded tune's L0 measures, L1 beats and unexpanded L2 voice events.
/// @param {struct} _compiled  Compiled tune envelope
/// @returns {undefined}
/// @reads compiled tune layers
/// @writes debug output only
/// @objects none
/// @callers manual (dev key V)
function tune_author_log_compiled_detail(_compiled) {
	if (!is_struct(_compiled)) {
		show_debug_message("[TUNE-DETAIL] no compiled tune loaded");
		return;
	}

	var _structure = _compiled[$ "structure"];
	var _measures = is_struct(_structure) ? _structure[$ "measures"] : [];
	var _grid = _compiled[$ "beat_grid"];
	var _beats = is_struct(_grid) ? _grid[$ "beats"] : [];
	var _events = _compiled[$ "events"];

	show_debug_message("[TUNE-DETAIL] " + string(_compiled[$ "title"] ?? "")
		+ " uid=" + string(_compiled[$ "tune_uid"] ?? "")
		+ " measures=" + string(array_length(_measures))
		+ " beats=" + string(array_length(_beats)));
	show_debug_message("[TUNE-DETAIL] L0 STRUCTURE");
	for (var _m = 0; _m < array_length(_measures); _m++) {
		var _measure = _measures[_m];
		show_debug_message("[TUNE-DETAIL] M " + string(_measure[$ "measure_uid"])
			+ " start=" + string(_measure[$ "start_units"])
			+ " end=" + string(_measure[$ "end_units"])
			+ " beats=" + string(_measure[$ "actual_beats"]) + "/" + string(_measure[$ "expected_beats"])
			+ " role=" + string(_measure[$ "pickup_role"])
			+ " complement=" + string(_measure[$ "complement_uid"]));
	}

	show_debug_message("[TUNE-DETAIL] L1 BEAT GRID");
	for (var _b = 0; _b < array_length(_beats); _b++) {
		var _beat = _beats[_b];
		show_debug_message("[TUNE-DETAIL] B " + string(_beat[$ "beat_uid"])
			+ " units=" + string(_beat[$ "units_from_start"])
			+ " weight=" + string(_beat[$ "weight"]));
	}

	show_debug_message("[TUNE-DETAIL] L2 VOICE EVENTS");
	if (!is_struct(_events)) return;
	var _voices = variable_struct_get_names(_events);
	for (var _v = 0; _v < array_length(_voices); _v++) {
		var _voice = _voices[_v];
		var _list = variable_struct_get(_events, _voice);
		show_debug_message("[TUNE-DETAIL] VOICE " + _voice + " events=" + string(array_length(_list)));
		for (var _e = 0; _e < array_length(_list); _e++) {
			var _event = _list[_e];
			show_debug_message("[TUNE-DETAIL] E " + string(_event[$ "event_uid"])
				+ " letter=" + string(_event[$ "letter"])
				+ " units=" + string(_event[$ "total_units"])
				+ " duration=" + string(_event[$ "written_units"])
				+ " ornament=" + string(_event[$ "has_ornament"])
				+ (variable_struct_exists(_event, "broken_pair_uid")
					? " broken=" + string(_event[$ "broken_pair_uid"])
						+ "/" + string(_event[$ "broken_role"])
						+ " total=" + string(_event[$ "broken_pair_total_units"])
					: ""));
		}
	}
}

/// @function tune_pipeline_fixture_signature(_compiled, _run_events)
/// @description Build a deterministic structural/run signature for one regression fixture.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {array} _run_events  Projected scheduler events
/// @returns {string} Stable signature excluding compiled_at
function tune_pipeline_fixture_signature(_compiled, _run_events) {
	var _layers = {
		schema_version: _compiled[$ "schema_version"],
		tune_uid: _compiled[$ "tune_uid"],
		meter: _compiled[$ "meter"],
		voices: _compiled[$ "voices"],
		structure: _compiled[$ "structure"],
		beat_grid: _compiled[$ "beat_grid"],
		events: _compiled[$ "events"],
		annotations: _compiled[$ "annotations"]
	};
	return tune_provenance_hash({ layers: _layers, run_events: _run_events });
}

/// @function tune_pipeline_validate_run_events(_events, _diag)
/// @description Validate scheduler ordering and grid identity for a fixture run.
/// @param {array} _events  Scheduler events emitted by run_build
/// @param {struct} _diag  Diagnostics collector
/// @returns {bool} True when the run event contract is satisfied
function tune_pipeline_validate_run_events(_events, _diag) {
	if (!is_array(_events) || array_length(_events) == 0) {
		tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "fixture_run_empty",
			"run_build produced no scheduler events.");
		return false;
	}

	var _previous_time = -1;
	var _previous_rank = -1;
	for (var _i = 0; _i < array_length(_events); _i++) {
		var _event = _events[_i];
		var _time = real(_event[$ "time"] ?? 0);
		var _type = string(_event[$ "type"] ?? "");
		var _rank = (_type == "note_off") ? 0 : ((_type == "marker") ? 1 : 2);
		if (_time < _previous_time || (_time == _previous_time && _rank < _previous_rank)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "fixture_run_order",
				"Scheduler ordering is invalid at event " + string(_i) + ".");
			break;
		}
		if (_type != "marker" && string(_event[$ "event_uid"] ?? "") == "") {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "fixture_grid_ref_missing",
				"Scheduler event " + string(_i) + " has no event_uid.");
			break;
		}
		_previous_time = _time;
		_previous_rank = _rank;
	}
	return !tune_diagnostics_has_errors(_diag);
}

/// @function tune_pipeline_validate_fixtures()
/// @description Validate Q:-aware timing, playback-context event ownership and optional metadata, internal pickups and deterministic greenfield fixture output.
/// @returns {struct} {total, passed, failed}
/// @reads tunes_builtin/_pipeline_fixtures/*.abc, global.emb_library, metronome settings, active set and playback context
/// @writes debug output; temporarily substitutes and restores metronome config, active set, playback context and single-tune settings
/// @objects none
/// @callers manual (dev key P)
function tune_pipeline_validate_fixtures() {
	var _root = scr_path("tunes");
	var _fixture_dir = _root + TUNE_PIPELINE_FIXTURE_FOLDER + "/";
	var _summary = { total: 0, passed: 0, failed: 0 };
	var _files = [];
	var _source_cases = [
		{ names: ["prepared.abc", "raw.abc"], expected: "raw.abc" },
		{ names: ["zeta.abc", "alpha.abc", "prepared.abc"], expected: "alpha.abc" },
		{ names: ["prepared.abc", "Tune.prepared.abc"], expected: "" }
	];

	for (var _case_i = 0; _case_i < array_length(_source_cases); _case_i++) {
		var _case = _source_cases[_case_i];
		var _selected = tune_manifest_select_abc_source(_case[$ "names"]);
		_summary.total += 1;
		if (_selected != _case[$ "expected"]) {
			_summary.failed += 1;
			show_debug_message("[PIPELINE-TEST] FAIL source selection expected="
				+ string(_case[$ "expected"]) + " actual=" + _selected);
		} else {
			_summary.passed += 1;
		}
	}

	var _rhythm_cases = [
		{ entry: { rhythm_type: "Strathspey" }, expected: "strathspey" },
		{ entry: { rhythm: "Jig" }, expected: "jig" },
		{ entry: { title: "No rhythm" }, expected: "unknown" }
	];
	for (var _rhythm_i = 0; _rhythm_i < array_length(_rhythm_cases); _rhythm_i++) {
		var _rhythm_case = _rhythm_cases[_rhythm_i];
		var _actual_rhythm = scr_tune_picker_get_tune_rhythm_key(_rhythm_case[$ "entry"]);
		_summary.total += 1;
		if (_actual_rhythm != _rhythm_case[$ "expected"]) {
			_summary.failed += 1;
			show_debug_message("[PIPELINE-TEST] FAIL rhythm key expected="
				+ string(_rhythm_case[$ "expected"]) + " actual=" + _actual_rhythm);
		} else {
			_summary.passed += 1;
		}
	}

	var _tempo_cases = [
		{ name: "6/8 quarter", meter: "6/8", q: "1/4=120", body: "A6|B6|]", unit: 0.25, bpm: 120, measure_ms: 1500 },
		{ name: "2/2 quarter", meter: "2/2", q: "1/4=120", body: "A8|B8|]", unit: 0.25, bpm: 120, measure_ms: 2000 },
		{ name: "6/8 dotted quarter", meter: "6/8", q: "3/8=120", body: "A6|B6|]", unit: 0.375, bpm: 120, measure_ms: 1000 },
		{ name: "6/8 summed unit", meter: "6/8", q: "1/4 1/4=120", body: "A6|B6|]", unit: 0.5, bpm: 120, measure_ms: 750 },
		{ name: "6/8 bare", meter: "6/8", q: "120", body: "A6|B6|]", unit: 0, bpm: 120, measure_ms: 1000 },
		{ name: "2/2 bare", meter: "2/2", q: "120", body: "A8|B8|]", unit: 0, bpm: 120, measure_ms: 1000 },
		{ name: "6/8 missing Q", meter: "6/8", q: "", body: "A6|B6|]", unit: 0, bpm: 120, measure_ms: 1000 },
		{ name: "6/8 quarter override", meter: "6/8", q: "1/4=120", body: "A6|B6|]", unit: 0.25, bpm: 90, measure_ms: 2000, use_override: true }
	];
	var _saved_metronome_config = global.METRONOME_CONFIG;
	global.METRONOME_CONFIG = variable_clone(_saved_metronome_config);
	global.METRONOME_CONFIG.enabled = true;
	var _click_mode = -1;
	for (var _mode_i = 0; _mode_i < array_length(global.metronome_mode_options); _mode_i++) {
		if (string(global.metronome_mode_options[_mode_i]) == "Click") _click_mode = _mode_i;
	}
	for (var _tempo_i = 0; _tempo_i < array_length(_tempo_cases); _tempo_i++) {
		var _tempo_case = _tempo_cases[_tempo_i];
		var _q_header = (_tempo_case.q != "") ? "Q:" + _tempo_case.q + "\n" : "";
		var _tempo_result = tune_compile("X:1\nT:Tempo fixture\nM:" + _tempo_case.meter
			+ "\nL:1/8\n" + _q_header + "K:HP\n" + _tempo_case.body, {}, "tempo-fixture");
		var _tempo_pass = _tempo_result.ok && _click_mode > 0;
		var _actual_note = -1;
		var _actual_bar = -1;
		var _actual_countin = -1;
		var _actual_metro = -1;
		var _set_ms = -1;
		var _viz_ms = -1;
		if (_tempo_pass) {
			var _tempo_compiled = _tempo_result.compiled;
			var _tempo_unit = real(_tempo_compiled[$ "tempo_beat_unit_fraction"] ?? 0);
			var _run_bpm = bool(_tempo_case[$ "use_override"] ?? false) ? _tempo_case.bpm : undefined;
			var _tempo_run = run_build(_tempo_compiled, { bpm: _run_bpm, pointing_id: "written" });
			var _tempo_meta = { meter: _tempo_case.meter, tempo_default: 120, tempo_beat_unit_fraction: _tempo_unit };
			var _tempo_tune = { tune_data: { tune_metadata: _tempo_meta }, events: _tempo_run };
			var _tempo_settings = { bpm: _tempo_case.bpm, metronome_mode: _click_mode,
				metronome_pattern: 0, metronome_volume: 100 };
			var _countin = metronome_generate_countin_events(_tempo_tune, _tempo_settings, 2);
			var _metro = metronome_generate_events(_tempo_tune, _tempo_settings);
			for (var _ri = 0; _ri < array_length(_tempo_run); _ri++) {
				var _re = _tempo_run[_ri];
				if (string(_re[$ "type"] ?? "") == "note_on" && real(_re[$ "time"] ?? 0) > 0) _actual_note = real(_re[$ "time"]);
				if (string(_re[$ "marker_type"] ?? "") == "bar" && real(_re[$ "time"] ?? 0) > 0) _actual_bar = real(_re[$ "time"]);
			}
			for (var _ci = 0; _ci < array_length(_countin); _ci++) {
				var _ce = _countin[_ci];
				if (string(_ce[$ "marker_type"] ?? "") == "countin_beat"
					&& real(_ce[$ "measure"] ?? 0) == -1 && real(_ce[$ "beat"] ?? 0) == 1
					&& real(_ce[$ "beat_fraction"] ?? 0) == 0) _actual_countin = real(_ce[$ "time"]);
			}
			for (var _mi = 0; _mi < array_length(_metro); _mi++) {
				var _me = _metro[_mi];
				if (string(_me[$ "marker_type"] ?? "") == "beat"
					&& abs(real(_me[$ "time"] ?? 0) - _tempo_case.measure_ms) < 0.01) _actual_metro = real(_me[$ "time"]);
			}
			var _meter_parts = string_split(_tempo_case.meter, "/");
			var _num = real(_meter_parts[0]);
			var _den = real(_meter_parts[1]);
			_set_ms = scr_set_beats_duration_ms(_tempo_case.bpm, _tempo_case.meter, _num, _tempo_unit);
			_viz_ms = gv_measure_ms(_tempo_case.bpm, _num, _den, _tempo_unit);
			_tempo_pass = abs(_tempo_unit - _tempo_case.unit) < 0.0001
				&& abs(_actual_note - _tempo_case.measure_ms) < 0.01
				&& abs(_actual_bar - _tempo_case.measure_ms) < 0.01
				&& abs(_actual_countin - _tempo_case.measure_ms) < 0.01
				&& abs(_actual_metro - _tempo_case.measure_ms) < 0.01
				&& abs(_set_ms - _tempo_case.measure_ms) < 0.01
				&& abs(_viz_ms - _tempo_case.measure_ms) < 0.01;
		}
		_summary.total += 1;
		if (_tempo_pass) _summary.passed += 1; else _summary.failed += 1;
		show_debug_message("[PIPELINE-TEST] " + (_tempo_pass ? "PASS " : "FAIL ") + "tempo " + _tempo_case.name
			+ " expected_ms=" + string(_tempo_case.measure_ms) + " note=" + string(_actual_note)
			+ " bar=" + string(_actual_bar) + " countin=" + string(_actual_countin) + " metro=" + string(_actual_metro)
			+ " set=" + string(_set_ms) + " viz=" + string(_viz_ms));
		if (!_tempo_result.ok) tune_diagnostics_log(_tempo_result.diagnostics, "[PIPELINE-TEST] tempo " + _tempo_case.name);
	}
	global.METRONOME_CONFIG = _saved_metronome_config;

	var _boundary_t1 = tune_compile("X:1\nT:Tempo boundary 1\nM:6/8\nL:1/8\nQ:1/4=120\nK:HP\nA6|B6|]", {}, "tempo-boundary-1");
	var _boundary_t2 = tune_compile("X:1\nT:Tempo boundary 2\nM:6/8\nL:1/8\nQ:3/8=120\nK:HP\nA|B6|c5|]", {}, "tempo-boundary-2");
	var _boundary_pass = _boundary_t1.ok && _boundary_t2.ok;
	var _context_pass = false;
	var _optional_context_pass = false;
	var _boundary_ms = -1;
	if (_boundary_pass) {
		var _saved_active_set = global.active_set;
		var _saved_playback_context = global.playback_context;
		var _saved_current_set = global.current_set;
		var _saved_current_set_item_index = global.current_set_item_index;
		global.active_set = { set_bpm_percent: 0.75 };
		var _boundary_t1_struct = { tune_data: { compiled: _boundary_t1.compiled,
			tune_metadata: { meter: "6/8", tempo_default: 120, tempo_beat_unit_fraction: 0.25 } } };
		var _boundary_t2_struct = { tune_data: { compiled: _boundary_t2.compiled,
			tune_metadata: { meter: "6/8", tempo_default: 120, tempo_beat_unit_fraction: 0.375 } } };
		var _boundary_run = run_build(_boundary_t1.compiled, { bpm: 90, pointing_id: "written" });
		var _boundary = scr_set_compute_boundary_lead_in(_boundary_t1_struct, _boundary_run, _boundary_t2_struct, 90, {});
		_boundary_ms = real(_boundary[$ "duration_ms"] ?? -1);
		_boundary_pass = string(_boundary[$ "error"] ?? "") == ""
			&& abs(_boundary_ms - (2000 - 2000 / 9)) < 0.01;

		_optional_context_pass = scr_playback_context_build_for_tune({ tune_data: { tune_metadata: {} } }, _boundary_run);
		if (_optional_context_pass) {
			var _optional_segment = global.playback_context.segments[0];
			_optional_context_pass = _optional_segment.filename == "" && _optional_segment.title == ""
				&& _optional_segment.bpm == 120 && _optional_segment.meter == "4/4"
				&& _optional_segment.tempo_beat_unit_fraction == 0
				&& abs(_optional_segment.end_ms - 4000) < 0.01;
		}
		var _context_built = scr_playback_context_build_for_tune(_boundary_t1_struct, _boundary_run);
		if (_context_built) {
			global.current_set = [];
			scr_button_sync_single_tune_settings_segment({ bpm: 90, tempo_beat_unit_fraction: 0.375 });
			var _single_segment = global.playback_context.segments[0];
			_context_pass = _single_segment.filename == ""
				&& real(_single_segment[$ "tempo_beat_unit_fraction"] ?? 0) == 0.25
				&& real(_single_segment[$ "bpm"] ?? 0) == 90
				&& abs(real(_single_segment[$ "end_ms"] ?? -1) - 4000) < 0.01
				&& array_length(_single_segment.bar_events) == 12;
			if (_context_pass) {
				_context_pass = abs(real(_single_segment.bar_events[0][$ "time"] ?? -1)) < 0.01
					&& abs(real(_single_segment.bar_events[6][$ "time"] ?? -1) - 2000) < 0.01;
			}
		}
		global.active_set = {
			title: "Tempo fixture",
			score_override_plan: [],
			segments: [{ tune_index: 0, filename: "", title: "", bpm: 90, meter: "6/8",
				tempo_beat_unit_fraction: 0.375, start_ms: 0, content_end_ms: 1, end_ms: 1, bar_events: [] }]
		};
		scr_playback_context_build_for_set();
		_context_pass = _context_pass
			&& real(global.playback_context.segments[0][$ "tempo_beat_unit_fraction"] ?? 0) == 0.375
			&& real(global.playback_context.segments[0][$ "bpm"] ?? 0) == 90;
		global.current_set = _saved_current_set;
		global.current_set_item_index = _saved_current_set_item_index;
		global.playback_context = _saved_playback_context;
		global.active_set = _saved_active_set;
	}
	_summary.total += 1;
	if (_boundary_pass) _summary.passed += 1; else _summary.failed += 1;
	show_debug_message("[PIPELINE-TEST] " + (_boundary_pass ? "PASS " : "FAIL ")
		+ "tempo mixed-unit set pickup at 75% hold_ms=" + string(_boundary_ms));
	_summary.total += 1;
	if (_context_pass) _summary.passed += 1; else _summary.failed += 1;
	show_debug_message("[PIPELINE-TEST] " + (_context_pass ? "PASS " : "FAIL ") + "tempo playback context units");
	_summary.total += 1;
	if (_optional_context_pass) _summary.passed += 1; else _summary.failed += 1;
	show_debug_message("[PIPELINE-TEST] " + (_optional_context_pass ? "PASS " : "FAIL ") + "playback context optional metadata");
	if (!_boundary_t1.ok) tune_diagnostics_log(_boundary_t1.diagnostics, "[PIPELINE-TEST] tempo boundary 1");
	if (!_boundary_t2.ok) tune_diagnostics_log(_boundary_t2.diagnostics, "[PIPELINE-TEST] tempo boundary 2");

	var _pickup_cases = [
		{ name: "7+1", abc: "A|B8|c7|d|e8|f7|]", durations: [1,8,7,1,8,7],
			roles: ["pickup","full","complement","pickup","full","complement"], warnings: 0 },
		{ name: "6+2 immediately after first full bar", abc: "A8|c6|d2|e8|]",
			durations: [8,6,2,8], roles: ["full","complement","pickup","full"], warnings: 0 },
		{ name: "7.5+1 at section close", abc: "A|B8|c15/2||d|e8|f7|]", durations: [1,8,7.5,1,8,7],
			roles: ["pickup","full","complement","complement","full","complement"], warnings: 1 },
		{ name: "unmarked adjacent short bars", abc: "A8|B8|c15/2|d|e8|]", durations: [8,8,7.5,1,8],
			roles: ["full","full","complement","complement","full"], warnings: 0 },
		{ name: "ambiguous short-bar run", abc: "A8|B8|c7||d|e2|f8|]", durations: [8,8,7,1,2,8],
			roles: [], warnings: 0 },
		{ name: "expanded repeat", abc: "|: A8|B8|c7|d|e8:|", durations: [8,8,7,1,8,8,8,7,1,8],
			roles: ["full","full","complement","pickup","full","full","full","complement","pickup","full"], warnings: 0 }
	];
	for (var _pi = 0; _pi < array_length(_pickup_cases); _pi++) {
		var _pickup_case = _pickup_cases[_pi];
		var _pickup_result = tune_compile("X:1\nT:Pickup fixture\nM:4/4\nL:1/8\nK:HP\n"
			+ _pickup_case.abc, {}, "pickup-fixture");
		var _pickup_bars = _pickup_result.compiled.structure[$ "bars"] ?? [];
		var _warnings = 0;
		var _items = _pickup_result.diagnostics.items;
		for (var _di = 0; _di < array_length(_items); _di++) {
			if (_items[_di].code == "internal_pickup_pair_mismatch" && _items[_di].severity == TUNE_DIAG_WARNING) _warnings++;
		}
		var _pass = _pickup_result.ok && _warnings == _pickup_case.warnings
			&& array_length(_pickup_bars) == array_length(_pickup_case.durations);
		var _units = 0;
		for (var _bi = 0; _pass && _bi < array_length(_pickup_bars); _bi++) {
			var _bar = _pickup_bars[_bi];
			var _end = _units + _pickup_case.durations[_bi];
			_pass = _bar.bar_index == _bi && abs(_bar.start_units - _units) <= 0.0001
				&& abs(_bar.end_units - _end) <= 0.0001
				&& (array_length(_pickup_case.roles) == 0 || _bar.role == _pickup_case.roles[_bi]);
			_units = _end;
		}
		_summary.total += 1;
		if (_pass) _summary.passed += 1; else _summary.failed += 1;
		show_debug_message("[PIPELINE-TEST] " + (_pass ? "PASS " : "FAIL ") + _pickup_case.name);
		if (!_pass) tune_diagnostics_log(_pickup_result.diagnostics, "[PIPELINE-TEST] " + _pickup_case.name);
	}

	if (directory_exists(_fixture_dir)) {
		var _file = file_find_first(_fixture_dir + "*.abc", 0);
		while (_file != "") {
			array_push(_files, _file);
			_file = file_find_next();
		}
		file_find_close();
	}
	array_sort(_files, function(a, b) { return string(a) < string(b) ? -1 : (string(a) > string(b) ? 1 : 0); });

	if (array_length(_files) == 0) {
		show_debug_message("[PIPELINE-TEST] FAIL no ABC fixtures found in " + _fixture_dir);
		_summary.total += 1;
		_summary.failed += 1;
	}

	for (var _i = 0; _i < array_length(_files); _i++) {
		var _name = _files[_i];
		var _abc = tune_shadow_read_text(_fixture_dir + _name);
		var _uid = tune_author_slug(string(abc_parse_headers(_abc)[$ "t"] ?? _name));
		var _first = tune_compile(_abc, {}, _uid);
		var _second = tune_compile(_abc, {}, _uid);
		var _diag = _first[$ "diagnostics"];
		_summary.total += 1;

		if (!_first[$ "ok"] || !_second[$ "ok"] || !tune_author_validate_dependencies(_first[$ "compiled"], _fixture_dir, _diag)) {
			tune_diagnostics_log(_diag, "[PIPELINE-TEST] " + _name);
			_summary.failed += 1;
			continue;
		}

		var _run_config = { bpm: 120, base_midi: 55, default_channel: 2,
			gracenote_override_ms: 20, pointing_id: "written", pulse_id: "", grouping_id: "" };
		var _run_first = run_build(_first[$ "compiled"], _run_config);
		var _run_second = run_build(_second[$ "compiled"], _run_config);
		var _signature_first = tune_pipeline_fixture_signature(_first[$ "compiled"], _run_first);
		var _signature_second = tune_pipeline_fixture_signature(_second[$ "compiled"], _run_second);
		if (_signature_first != _signature_second) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "fixture_nondeterministic",
				"Two identical compile/run passes produced different signatures.");
		}
		tune_pipeline_validate_run_events(_run_first, _diag);

		if (tune_diagnostics_has_errors(_diag)) {
			tune_diagnostics_log(_diag, "[PIPELINE-TEST] " + _name);
			_summary.failed += 1;
		} else {
			_summary.passed += 1;
			show_debug_message("[PIPELINE-TEST] PASS " + _name
				+ " signature=" + _signature_first
				+ " run_events=" + string(array_length(_run_first)));
		}
	}

	show_debug_message("[PIPELINE-TEST] SUMMARY total=" + string(_summary.total)
		+ " passed=" + string(_summary.passed) + " failed=" + string(_summary.failed));
	return _summary;
}

// ---------------------------------------------------------------------------
// Ingestion validation — the single source of truth for "can this tune ingest?".
// Every check below accumulates all of its failures instead of stopping at the first, so one
// pass reports every problem the user has to fix. Compile stages still halt on the first error
// (see tune_compile), so a tune blocked at parse time reports that stage's errors only.
// ---------------------------------------------------------------------------

/// @function tune_ingestion_check_structure(_compiled, _diag)
/// @description Accumulate every structural violation in the compiled layers (L0/L1/L2/L4).
/// @param {struct} _compiled  Compiled tune envelope
/// @param {struct} _diag      Diagnostics collector to append to
/// @returns {undefined}
function tune_ingestion_check_structure(_compiled, _diag) {
	tune_diagnostics_merge(_diag, tune_compiled_validate(_compiled));
}

/// @function tune_ingestion_check_voices(_compiled, _diag)
/// @description Accumulate every mismatch between the declared voice list and the L2 event streams.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {struct} _diag      Diagnostics collector to append to
/// @returns {undefined}
function tune_ingestion_check_voices(_compiled, _diag) {
	var _declared = _compiled[$ "voices"];
	if (!is_array(_declared)) _declared = [];
	var _events = _compiled[$ "events"];
	if (!is_struct(_events)) _events = {};

	var _seen = {};
	for (var _i = 0; _i < array_length(_declared); _i++) {
		var _name = string(_declared[_i]);
		if (variable_struct_exists(_seen, _name)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "voice_declared_duplicate",
				"Voice '" + _name + "' is declared more than once.", { token: _name });
			continue;
		}
		variable_struct_set(_seen, _name, true);

		if (!variable_struct_exists(_events, _name)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "voice_events_missing",
				"Voice '" + _name + "' is declared but produced no event stream.", { token: _name });
			continue;
		}

		var _list = variable_struct_get(_events, _name);
		if (!is_array(_list) || array_length(_list) == 0) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "voice_events_empty",
				"Voice '" + _name + "' contains no notes.", { token: _name });
		}
	}

	var _streams = variable_struct_get_names(_events);
	for (var _s = 0; _s < array_length(_streams); _s++) {
		var _stream = string(_streams[_s]);
		if (!variable_struct_exists(_seen, _stream)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "voice_undeclared",
				"Event stream '" + _stream + "' has no matching declared voice.", { token: _stream });
		}
	}
}

/// @function tune_ingestion_check_embellishments(_compiled, _diag)
/// @description Accumulate every ornament attachment that cannot resolve to a library definition,
///              one diagnostic per distinct pattern/target/prior/voice/variant combination.
///              Resolution uses the full key run_build uses, so a tune that passes here cannot
///              fail closed at play time (contract §4 constraint 5).
/// @param {struct} _compiled  Compiled tune envelope
/// @param {struct} _diag      Diagnostics collector to append to
/// @returns {undefined}
function tune_ingestion_check_embellishments(_compiled, _diag) {
	var _events = _compiled[$ "events"];
	if (!is_struct(_events)) return;

	var _missing = {};
	var _order = [];
	var _voices = variable_struct_get_names(_events);
	for (var _v = 0; _v < array_length(_voices); _v++) {
		var _voice = _voices[_v];
		var _list = variable_struct_get(_events, _voice);
		if (!is_array(_list)) continue;

		for (var _e = 0; _e < array_length(_list); _e++) {
			var _event = _list[_e];
			var _attachments = is_struct(_event) ? _event[$ "attachments"] : undefined;
			if (!is_array(_attachments)) continue;

			for (var _a = 0; _a < array_length(_attachments); _a++) {
				var _attachment = _attachments[_a];
				if (!is_struct(_attachment)) continue;

				var _pattern = string(_attachment[$ "pattern"] ?? "");
				var _prior = string(_attachment[$ "prior_note"] ?? "");
				var _variant = string(_attachment[$ "variant_id"] ?? "");
				var _emb_voice = string(_attachment[$ "voice"] ?? embellishment_voice_canonical(_voice));
				var _target = string(_event[$ "letter"] ?? "");
				if (is_struct(find_embellishment(global.emb_library, _pattern, _target,
					0, "", _prior, _emb_voice, _variant))) continue;

				var _key = _emb_voice + "|" + _pattern + "|" + _target + "|" + _prior + "|" + _variant;
				if (!variable_struct_exists(_missing, _key)) {
					variable_struct_set(_missing, _key, {
						pattern: _pattern, target: _target, prior_note: _prior,
						variant_id: _variant, voice: _emb_voice, count: 0,
						measure_uid: string(_event[$ "measure_uid"] ?? ""),
						event_uid: string(_event[$ "event_uid"] ?? "")
					});
					array_push(_order, _key);
				}
				var _row = variable_struct_get(_missing, _key);
				_row[$ "count"] += 1;
			}
		}
	}

	for (var _i = 0; _i < array_length(_order); _i++) {
		var _entry = variable_struct_get(_missing, _order[_i]);
		var _msg = "No embellishment definition for pattern '" + string(_entry[$ "pattern"])
			+ "', target '" + string(_entry[$ "target"]) + "'";
		if (string(_entry[$ "prior_note"]) != "") _msg += ", prior note '" + string(_entry[$ "prior_note"]) + "'";
		if (string(_entry[$ "variant_id"]) != "") _msg += ", variant '" + string(_entry[$ "variant_id"]) + "'";
		_msg += ", voice '" + string(_entry[$ "voice"]) + "' ("
			+ string(_entry[$ "count"]) + " occurrence(s)).";

		tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "emb_definition_missing", _msg, {
			token: string(_entry[$ "pattern"]),
			measure_uid: string(_entry[$ "measure_uid"]),
			event_uid: string(_entry[$ "event_uid"])
		});
	}
}

/// @function tune_ingestion_check_rhythm_profiles(_compiled, _dir, _diag)
/// @description Accumulate every unresolvable pointing/pulse profile for the tune's meter.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {string} _dir       Tune folder used to read authored selections; "" uses defaults
/// @param {struct} _diag      Diagnostics collector to append to
/// @returns {undefined}
function tune_ingestion_check_rhythm_profiles(_compiled, _dir, _diag) {
	var _registry = tune_rhythm_registry_load();
	var _meter_norm = timing_normalize_time_sig(string(_compiled[$ "meter"] ?? ""));
	var _existing = (string(_dir) != "") ? tune_manifest_read(_dir) : undefined;
	var _authored = is_struct(_existing) ? _existing[$ "authored"] : undefined;
	if (!is_struct(_authored)) _authored = {};

	var _pointing_id = string(_authored[$ "pointing_id"] ?? "written");
	if (!is_struct(tune_rhythm_profile_find(_registry[$ "pointing_profiles"], _pointing_id, "pointing_id"))) {
		tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "pointing_profile_missing",
			"Selected pointing profile '" + _pointing_id + "' is not defined.", { token: _pointing_id });
	}

	var _pulse_id = string(_authored[$ "pulse_id"] ?? _authored[$ "pulse_profile_id"] ?? "");
	if (_pulse_id != "") {
		var _pulse = tune_pulse_normalize(
			tune_rhythm_profile_find(_registry[$ "pulse_profiles"], _pulse_id, "pulse_id"), _meter_norm);
		if (!is_struct(_pulse)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "pulse_profile_incompatible",
				"Selected pulse profile '" + _pulse_id + "' is missing or incompatible with meter "
				+ _meter_norm + ".", { token: _pulse_id });
		}
	} else {
		var _defaults = _registry[$ "defaults"];
		var _pulse_defaults = is_struct(_defaults) ? _defaults[$ "pulse_by_meter"] : undefined;
		if (!is_struct(_pulse_defaults) || !variable_struct_exists(_pulse_defaults, _meter_norm)) {
			tune_diagnostics_add(_diag, TUNE_DIAG_WARNING, "meter_pulse_default_missing",
				"No pulse default is defined for meter " + _meter_norm + "; playback will be straight.",
				{ token: _meter_norm });
		}
	}
}

/// @function tune_ingestion_collect(_compiled, _dir, _diag)
/// @description Run every ingestion check and return one structured report. This is the single
///              source of truth for whether a tune can be ingested; callers must not re-implement
///              individual checks. Independent of stage ordering — it only needs a compiled tune.
///              When `_diag` is supplied it is assumed to be tune_compile's collector, which
///              already merged tune_compiled_validate, so the structural gate is not re-run.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {string} [_dir]     Tune folder for authored settings; "" when checking unsaved ABC
/// @param {struct} [_diag]    Compile diagnostics collector to fold in and extend
/// @returns {struct}  {schema_version, tune_uid, title, checked_at, ok, counts, errors, warnings, diagnostics}
/// @reads   global.emb_library, rhythm registry, existing tune manifest
/// @writes  none
/// @objects none
/// @callers tune_author_create_from_abc, tune_author_validate_dependencies, tune UI ingest
function tune_ingestion_collect(_compiled, _dir = "", _diag = undefined) {
	var _d = is_struct(_diag) ? _diag : tune_diagnostics_create();

	if (!is_struct(_compiled)) {
		tune_diagnostics_add(_d, TUNE_DIAG_ERROR, "compiled_missing",
			"No compiled tune was produced; earlier parse errors blocked compilation.");
	} else {
		if (!is_struct(_diag)) tune_ingestion_check_structure(_compiled, _d);
		tune_ingestion_check_voices(_compiled, _d);
		tune_ingestion_check_embellishments(_compiled, _d);
		tune_ingestion_check_rhythm_profiles(_compiled, _dir, _d);
	}

	var _counts = _d[$ "counts"];
	return {
		schema_version: TUNE_PIPELINE_SCHEMA_VERSION,
		tune_uid: is_struct(_compiled) ? string(_compiled[$ "tune_uid"] ?? "") : "",
		title: is_struct(_compiled) ? string(_compiled[$ "title"] ?? "") : "",
		checked_at: tune_provenance_now_iso(),
		ok: !tune_diagnostics_has_errors(_d),
		counts: {
			error: real(_counts[$ "error"] ?? 0),
			warning: real(_counts[$ "warning"] ?? 0),
			info: real(_counts[$ "info"] ?? 0)
		},
		errors: tune_diagnostics_filter(_d, TUNE_DIAG_ERROR),
		warnings: tune_diagnostics_filter(_d, TUNE_DIAG_WARNING),
		diagnostics: _d
	};
}

/// @function tune_ingestion_check_abc(_abc_text, _tune_uid, _dir)
/// @description Compile ABC and collect every ingestion error without writing any artifact.
///              Entry point for a UI preflight on a candidate or unsaved tune.
/// @param {string} _abc_text   Raw ABC source
/// @param {string} [_tune_uid] Stable tune identity
/// @param {string} [_dir]      Existing tune folder, when re-checking an imported tune
/// @returns {struct}  Ingestion report from tune_ingestion_collect
/// @reads   global.emb_library, rhythm registry
/// @writes  none
/// @objects none
/// @callers tune UI ingest, manual validation
function tune_ingestion_check_abc(_abc_text, _tune_uid = "", _dir = "") {
	// No output prefix, so tune_compile emits no Level files and a preflight leaves no trace.
	var _compile = tune_compile(_abc_text, {}, _tune_uid);
	return tune_ingestion_collect(_compile[$ "compiled"], _dir, _compile[$ "diagnostics"]);
}

/// @function tune_ingestion_report_path(_dir)
/// @description Path of the ingestion error report for a tune folder.
/// @param {string} _dir  Tune folder, ending with '/'
/// @returns {string}
function tune_ingestion_report_path(_dir) {
	return string(_dir) + TUNE_INGESTION_REPORT_FILENAME;
}

/// @function tune_ingestion_write_report(_dir, _report)
/// @description Persist an ingestion report beside where the tune source would live, so the user
///              can correct the tune. The raw `diagnostics` collector is dropped; the report
///              already carries every item split by severity.
/// @param {string} _dir     Destination tune folder, ending with '/'
/// @param {struct} _report  Report from tune_ingestion_collect
/// @returns {string}  Written path, or "" on failure
/// @reads   none
/// @writes  <dir>/tune_ingestion_errors.json
/// @objects none
/// @callers tune_author_create_from_abc, tune UI ingest
function tune_ingestion_write_report(_dir, _report) {
	if (string(_dir) == "" || !is_struct(_report)) return "";
	if (!directory_exists(_dir)) directory_create(_dir);
	if (!directory_exists(_dir)) return "";

	var _path = tune_ingestion_report_path(_dir);
	var _payload = {
		schema_version: _report[$ "schema_version"],
		tune_uid: _report[$ "tune_uid"],
		title: _report[$ "title"],
		checked_at: _report[$ "checked_at"],
		ok: _report[$ "ok"],
		counts: _report[$ "counts"],
		errors: _report[$ "errors"],
		warnings: _report[$ "warnings"]
	};
	if (!tune_author_write_text(_path, json_stringify(_payload))) return "";
	return _path;
}

/// @function tune_ingestion_clear_report(_dir)
/// @description Delete a stale ingestion report once a tune ingests cleanly.
/// @param {string} _dir  Tune folder, ending with '/'
/// @returns {undefined}
/// @writes  removes <dir>/tune_ingestion_errors.json
function tune_ingestion_clear_report(_dir) {
	if (string(_dir) == "") return;
	var _path = tune_ingestion_report_path(_dir);
	if (file_exists(_path)) file_delete(_path);
}

/// @function tune_author_validate_dependencies(_compiled, _dir, _diag)
/// @description Thin wrapper over tune_ingestion_collect, kept so existing callers share the one
///              validation path. Prefer tune_ingestion_collect in new code.
/// @param {struct} _compiled  Compiled tune envelope
/// @param {string} _dir  Intended tune folder
/// @param {struct} _diag  Compile diagnostics collector
/// @returns {bool} True when no blocking ingestion errors exist
/// @reads global.emb_library, rhythm registry, existing tune manifest
/// @writes diagnostics collector
/// @objects none
/// @callers tune_pipeline_validate_fixtures
function tune_author_validate_dependencies(_compiled, _dir, _diag) {
	return tune_ingestion_collect(_compiled, _dir, _diag)[$ "ok"];
}

/// @function tune_author_create_from_abc(_abc_text, _title_override, _destination, _source_copied, _initial_diagnostics)
/// @description Create a tune from ABC: make the folder, write the source, compile, write the
///              compiled cache and manifest. An isolated destination verifies complete artifacts.
/// @param {string} _abc_text        Raw ABC source
/// @param {string} [_title_override] Folder name; defaults to the ABC T: title
/// @param {string} [_destination]   Isolated tune directory; empty uses the workspace
/// @param {bool} [_source_copied]   Raw ABC was already copied and verified at the destination
/// @param {struct} [_initial_diagnostics] Preflight diagnostics to include in the ingestion gate
/// @returns {struct}  {ok, compiled_ok, write_failed, tune_uid, folder, compiled, diagnostics, report, report_path, index_entry}
/// @reads   ABC text
/// @writes destination tune artifacts and diagnostics
/// @objects none
/// @callers tune_candidate_import, tune_author_create_from_staged
function tune_author_create_from_abc(_abc_text, _title_override = "", _destination = "", _source_copied = false, _initial_diagnostics = undefined) {
	var _headers = abc_parse_headers(_abc_text);
	var _title = (_title_override != "") ? _title_override : string(_headers[$ "t"] ?? "");
	var _folder = tune_author_slug(_title);

	var _result = {
		ok: false,
		tune_uid: _folder,
		folder: "",
		compiled: undefined,
		compiled_ok: false,
		write_failed: false,
		diagnostics: undefined,
		report: undefined,
		report_path: "",
		index_entry: undefined
	};

	if (_folder == "") {
		show_debug_message("[TUNE] cannot create: ABC has no T: title and no name was given.");
		return _result;
	}

	var _candidate = _destination != "";
	var _dir = _candidate ? _destination : scr_path("tunes") + _folder + "/";
	var _compiled_dir = _dir + "compiled/";

	var _compile_config = _candidate ? { annotations: [] } : {};
	var _compile = tune_compile(_abc_text, _compile_config, _folder, _compiled_dir + _folder);
	var _compiled = _compile[$ "compiled"];
	var _diag = _compile[$ "diagnostics"];
	if (is_struct(_initial_diagnostics)) tune_diagnostics_merge(_diag, _initial_diagnostics);
	var _report = tune_ingestion_collect(_compiled, _dir, _diag);

	_result.compiled = _compiled;
	_result.compiled_ok = _compile[$ "ok"];
	_result.diagnostics = _diag;
	_result.folder = _dir;
	_result.report = _report;
	_result.ok = _report[$ "ok"];

	if (!_candidate || _compile[$ "ok"]) tune_author_log_summary(_compiled);
	tune_diagnostics_log(_diag, "[TUNE] " + _folder);
	if (!_result.ok) {
		// tune_compile() already wrote Level files (structure/beatgrid/events/provenance.json) as a
		// side effect of running its stages, before ingestion validation could reject the tune.
		// Remove them so a rejected folder never looks like a compiled, ingestible one — a folder
		// without tune.meta.json is not a tune (contract §7).
		var _level_suffixes = ["structure.json", "beatgrid.json", "events.json", "provenance.json"];
		for (var _lsi = 0; _lsi < array_length(_level_suffixes); _lsi++) {
			var _level_path = _compiled_dir + _folder + "." + _level_suffixes[_lsi];
			if (file_exists(_level_path)) file_delete(_level_path);
		}
		if (directory_exists(_compiled_dir) && file_find_first(_compiled_dir + "*", 0) == "") {
			directory_destroy(_compiled_dir);
		}
		file_find_close();

		_result.report_path = tune_ingestion_write_report(_dir, _report);
		show_debug_message("[TUNE] REJECTED " + _folder + ": "
			+ string(_report[$ "counts"][$ "error"])
			+ " ingestion error(s); no tune artifacts were written.");
		if (_result.report_path != "") {
			show_debug_message("[TUNE] ingestion errors written to " + _result.report_path);
		} else if (_candidate) {
			show_debug_message("[TUNE-WORKBENCH] Could not write candidate ingestion report.");
			_result.write_failed = true;
		}
		if (_candidate) {
			var _rejected_prepare_diag = tune_diagnostics_create();
			var _rejected_prepared = tune_author_write_prepared(_dir, _folder, _abc_text, _rejected_prepare_diag, true);
			if (_rejected_prepared == "" && !tune_diagnostics_has_errors(_rejected_prepare_diag)) {
				_result.write_failed = true;
			}
			tune_diagnostics_merge(_diag, _rejected_prepare_diag);
		}
		return _result;
	}

	if (!directory_exists(_dir)) directory_create(_dir);
	if (!directory_exists(_compiled_dir)) directory_create(_compiled_dir);
	tune_ingestion_clear_report(_dir);
	var _abc_path = _dir + "raw.abc";
	if (!_source_copied && !tune_author_write_text(_abc_path, _abc_text)) {
		tune_diagnostics_add(_diag, TUNE_DIAG_ERROR, "abc_write_failed",
			"Could not write source ABC " + _abc_path + ".");
		_result.ok = false;
		_result.write_failed = true;
		return _result;
	}

	// Prepared ABC is derived from raw source and is consumed by score engraving, not tune_compile.
	var _prepare_diag = tune_diagnostics_create();
	var _prepared_path = tune_author_write_prepared(_dir, _folder, _abc_text, _prepare_diag, _candidate);
	if (_candidate) {
		tune_diagnostics_merge(_diag, _prepare_diag);
		if (_prepared_path == "") {
			_result.ok = false;
			_result.write_failed = !tune_diagnostics_has_errors(_prepare_diag);
			return _result;
		}
	}

	var _score_batch_path = tune_author_write_score_image_batch(_dir, _folder, _compiled, !_candidate);
	if (_score_batch_path == "") {
		show_debug_message("[SCORE-EXPORT] WARNING could not write score export batch for " + _folder);
		if (_candidate) {
			_result.ok = false;
			_result.write_failed = true;
			return _result;
		}
	} else if (!_candidate) {
		show_debug_message("[SCORE-EXPORT] Run " + _score_batch_path);
	}

	var _compiled_json = json_stringify(_compiled);
	var _compiled_written = tune_author_write_text(_compiled_dir + _folder + ".compiled.json", _compiled_json);
	var _manifest_written = tune_manifest_write(_dir, tune_manifest_build(_dir, _folder, _compiled));
	if (_candidate && (!_compiled_written || !_manifest_written
		|| !tune_candidate_verify_artifacts(_dir, _folder, _compiled, _compiled_json, _abc_text))) {
		show_debug_message("[TUNE-WORKBENCH] Candidate artifacts could not be verified in " + _dir);
		_result.ok = false;
		_result.write_failed = true;
		return _result;
	}

	_result.index_entry = tune_author_index_entry(_compiled, _diag);

	show_debug_message("[TUNE] wrote " + _dir + " (ok=" + string(_result.ok) + ")");

	return _result;
}

/// @function tune_author_create_from_staged()
/// @description Compile every ABC in the staging folder into its tune folder, creating the folder
///              when absent and updating it when present. Only pipeline artifacts are written:
///              legacy `<Tune>.json`, `score/` and snippet files are never touched, so the current
///              runtime keeps playing while the new path is built out.
/// @returns {struct}  {total, created, updated, failed}
/// @reads Tune Workspace _incoming/*.abc
/// @writes Tune Workspace <Tune>/{raw.abc, prepared.abc, compiled/, tune.meta.json, score/, images/}
/// @objects none
/// @callers manual (dev key N)
function tune_author_create_from_staged() {
	var _root = scr_path("tunes");
	var _stage = _root + TUNE_STAGING_FOLDER + "/";
	var _summary = { total: 0, created: 0, updated: 0, failed: 0 };

	if (!directory_exists(_stage)) {
		show_debug_message("[TUNE] staging folder not found: " + _stage);
		return _summary;
	}

	var _files = [];
	var _f = file_find_first(_stage + "*.abc", 0);
	while (_f != "") {
		array_push(_files, _f);
		_f = file_find_next();
	}
	file_find_close();

	for (var _i = 0; _i < array_length(_files); _i++) {
		var _abc = tune_shadow_read_text(_stage + _files[_i]);
		if (_abc == "") continue;

		_summary.total += 1;

		var _headers = abc_parse_headers(_abc);
		var _folder = tune_author_slug(string(_headers[$ "t"] ?? ""));
		var _existed = (_folder != "") && directory_exists(_root + _folder + "/");

		var _r = tune_author_create_from_abc(_abc);
		if (!_r[$ "ok"]) {
			_summary.failed += 1;
		} else if (_existed) {
			_summary.updated += 1;
		} else {
			_summary.created += 1;
		}
	}

	show_debug_message("[TUNE] SUMMARY total=" + string(_summary.total)
		+ " created=" + string(_summary.created)
		+ " updated=" + string(_summary.updated)
		+ " failed=" + string(_summary.failed));
	if (_summary.created > 0 || _summary.updated > 0) {
		scr_tune_picker_populate();
	}
	return _summary;
}

/// @function tune_author_write_prepared(_dir, _folder, _abc_text, _diag, _verify)
/// @description Produce Prepared ABC (L0 -> L1) from raw ABC text and write it into the tune folder.
/// @param {string} _dir       Tune folder, ending with '/'
/// @param {string} _folder    Tune file stem
/// @param {string} _abc_text  Raw ABC source
/// @param {struct} [_diag] Preparation diagnostics collector
/// @param {bool} [_verify] Verify the written text before returning success
/// @returns {string}  Written path, or an empty string when nothing was written
/// @reads   prepared ABC when verification is requested
/// @writes  <tune>/prepared.abc, preparation diagnostics
/// @objects none
/// @callers tune_author_create_from_abc
function tune_author_write_prepared(_dir, _folder, _abc_text, _diag = undefined, _verify = false) {
	var _preparation_diag = is_struct(_diag) ? _diag : tune_diagnostics_create();
	var _prepared = abc_prepare(_abc_text, _preparation_diag);
	tune_diagnostics_log(_preparation_diag, "[PREPARE] " + _folder);

	if (!_prepared[$ "ok"]) {
		show_debug_message("[PREPARE] " + _folder + " | no prepared ABC written");
		return "";
	}

	var _path = _dir + "prepared.abc";
	if (!tune_author_write_text(_path, _prepared[$ "text"])) {
		show_debug_message("[PREPARE] " + _folder + " | write failed: " + _path);
		return "";
	}
	if (_verify) {
		if (!file_exists(_path) || tune_shadow_read_text(_path) != string(_prepared[$ "text"])) {
			show_debug_message("[PREPARE] " + _folder + " | verification failed: " + _path);
			return "";
		}
	}

	var _voices = _prepared[$ "voices"];
	for (var _v = 0; _v < array_length(_voices); _v++) {
		var _report = _voices[_v];
		var _parts = _report[$ "parts"];
		var _bars = 0;
		var _segments_total = 0;
		for (var _p = 0; _p < array_length(_parts); _p++) {
			var _segments = _parts[_p][$ "segments"];
			_segments_total += array_length(_segments);
			for (var _s = 0; _s < array_length(_segments); _s++) {
				_bars += real(_segments[_s][$ "bar_count"]);
			}
		}
		show_debug_message("[PREPARE] " + _folder + " | voice=" + string(_report[$ "voice"])
			+ " parts=" + string(array_length(_parts))
			+ " segments=" + string(_segments_total)
			+ " bars=" + string(_bars));
	}

	show_debug_message("[PREPARE] wrote " + _path);
	return _path;
}
